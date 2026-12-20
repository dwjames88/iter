import CoreGraphics
import Foundation
import IterModel
import Observation

/// The one owner of what the map shows and where it looks, per window (DESIGN.md 1.6 E1, section 3). The panel, the shells and the
/// models write to it; the map host reads it and applies it as diffs, and writes back what only the map can know: the visible
/// region, the heading, the user's gestures and taps.
///
/// Value types only, and no MapKit import: everything here, the camera rules included, is testable without a map.
///
/// **The camera.** The session sends a `CameraCommand` only for one of the events of the closed list in 3.6 (`CameraReason`).
/// Nothing else moves the map: assigning `layers` (scores, drive times and conditions arriving, a refresh, re-sorting, a filter),
/// `mode`, or a timer tick issues no command. The methods below are named for the events, so a call site reads as the rule it
/// invokes.
@MainActor
@Observable
public final class MapSession {
    // MARK: What the window shows

    /// The one selection. Change it with `select(_:from:)` so the camera rules run; `clearSelection()` moves nothing.
    public private(set) var selection: MapSelection?
    /// Everything the map draws. Assigning it never moves the camera.
    public var layers: MapLayers = .empty
    public var mode: MapMode = .explore
    /// Show Labels, for Satellite.
    public var satelliteLabels = true
    public var tracking: TrackingMode = .off

    // MARK: Camera

    /// The latest command released to the host. The host runs a command once, by `serial`.
    public private(set) var command: CameraCommand?
    /// The commands the host has not seen yet, oldest first: one, or, when the map first became ready, the latest of each reason that
    /// was sent before. `command` is the last of them. The host runs those with a serial it has not run.
    public private(set) var releasedCommands: [CameraCommand] = []
    /// Written by the host when the camera settles. Read it for "has the map moved off the searched area"; do not read it from a
    /// representable's update pass, or the write-back will re-run it.
    public private(set) var visibleRegion: GeoRegion?
    public private(set) var heading: Double = 0
    public private(set) var pitch: Double = 0
    public private(set) var lastCameraChange: CameraChange?
    public private(set) var viewport: MapViewport = .zero
    /// The two inset sets of 3.7. Set them with `setInsets(_:)`.
    public private(set) var insets: MapInsets = .zero
    /// Several places that cannot be told apart at the closest zoom, for the panel to list; nil otherwise.
    public private(set) var placesHere: PlacesHere?
    /// Go is following you and the next stop (rule 13). A gesture stops it until Location is tapped.
    public private(set) var isFollowingGo = false

    /// What a selected pin and its name occupy around its coordinate, so "inside the framing area" means the whole of it (3.7,
    /// acceptance 2). The defaults cover the widest selected plate with a two-line name under it (`IterMapTests` hold them to the
    /// drawn picture), and over it while light direction is drawn.
    public var selectedFootprint = MapSession.defaultSelectedFootprint
    public static let defaultSelectedFootprint = MapEdgeInsets(top: 46, leading: 88, bottom: 50, trailing: 88)
    /// The same while the light-direction rays are drawn: the name is above the plate then, so the room is above.
    public static let nameAboveSelectedFootprint = MapEdgeInsets(top: 78, leading: 88, bottom: 50, trailing: 88)

    /// Where the map host keeps its one map for this session, so that however often SwiftUI rebuilds the representable the window
    /// still has exactly one `MKMapView` (DESIGN.md 3.7 acceptance 1). Opaque here: this type imports no MapKit.
    @ObservationIgnored public var hostStorage: AnyObject?

    @ObservationIgnored private var nextSerial = 1
    /// Commands sent before the map could run them, the latest of each reason.
    @ObservationIgnored private var held: [CameraReason: CameraCommand] = [:]
    @ObservationIgnored private var insetsDeclared = false
    @ObservationIgnored private var goLastFrame: (at: Date, you: Coordinate)?

    public init(mode: MapMode = .explore) {
        self.mode = mode
    }

    // MARK: Selection

    /// Selects, then runs rule 3 (a row chosen in the panel) or rule 4 (a pin tapped on the map).
    public func select(_ new: MapSelection, from source: SelectionSource) {
        selection = new
        placesHere = nil
        guard let coordinate = coordinate(of: new) else { return }
        switch source {
        case .panel: reveal(coordinate, reason: .rowChosen, mayZoomIn: true)
        case .map: reveal(coordinate, reason: .pinTapped, mayZoomIn: false)
        }
    }

    /// Clears the selection. Never moves the camera.
    public func clearSelection() {
        if selection != nil { selection = nil }
    }

    /// Where a selection is on the map, from the layers.
    public func coordinate(of selection: MapSelection) -> Coordinate? {
        switch selection {
        case .place(let id):
            if let stop = layers.trip?.stops.first(where: { $0.placeID == id }) { return stop.coordinate }
            if let result = layers.results.first(where: { $0.placeID == id }) { return result.coordinate }
            return layers.saved.first(where: { $0.placeID == id })?.coordinate
        case .stop(let tripID, let stopID):
            guard let trip = layers.trip, trip.tripID == tripID else { return nil }
            return trip.stops.first(where: { $0.stopID == stopID })?.coordinate
        case .dropped:
            return layers.droppedPin?.coordinate
        case .appleFeature(let ref):
            return ref.coordinate
        }
    }

    // MARK: What the host writes back

    /// The map view's size changed.
    public func viewportChanged(_ new: MapViewport) {
        if viewport != new { viewport = new }
        releaseHeldCommands()
    }

    /// The camera settled (the end of a gesture or of an animation). A user's gesture stops Go following.
    public func cameraSettled(_ change: CameraChange) {
        visibleRegion = change.region
        if heading != change.heading { heading = change.heading }
        lastCameraChange = change
        if change.byUser { isFollowingGo = false }
    }

    /// The pitch changed (the host reads it from the camera when it settles).
    public func pitchChanged(_ degrees: Double) {
        if pitch != degrees { pitch = degrees }
    }

    /// MapKit changed the tracking mode itself (the user dragged the map, or tracking was refused). No command.
    public func trackingChanged(_ new: TrackingMode) {
        if tracking != new { tracking = new }
    }

    // MARK: Insets (rule 5)

    /// The surfaces over the map changed. If the framing area changed and a pin is selected, runs rule 5: the smallest pan that
    /// uncovers it. Nothing moves when nothing is selected, or when the pin is still inside.
    public func setInsets(_ new: MapInsets) {
        insetsDeclared = true
        defer { releaseHeldCommands() }
        guard new != insets else { return }
        let framingChanged = new.framing != insets.framing
        insets = new
        guard framingChanged, let selection, let coordinate = coordinate(of: selection) else { return }
        reveal(coordinate, reason: .panelChanged, mayZoomIn: false)
    }

    // MARK: Internals shared with the rules

    /// Whether the map can run a command: it has a size, and its shell has said what covers it (`setInsets`, with zero insets if
    /// nothing does). A fit run before either lands on the wrong region, so until then commands are held.
    public var isMapReady: Bool { !viewport.isEmpty && insetsDeclared }

    /// Sends a command: to the host at once when the map is ready, else held, and a command of the same reason sent meanwhile
    /// replaces it.
    func issue(_ reason: CameraReason, _ action: CameraAction, margin: MapEdgeInsets = .zero) {
        let new = CameraCommand(serial: nextSerial, reason: reason, action: action, pictureMargin: margin)
        nextSerial += 1
        if isMapReady {
            command = new
            releasedCommands = [new]
        } else {
            held[reason] = new
        }
    }

    /// The map became ready: the latest command of each reason goes to the host, oldest first. One that a later whole-camera command
    /// (a region or a fit) would undo is dropped: the camera it left is the camera the later one sets.
    private func releaseHeldCommands() {
        guard isMapReady, !held.isEmpty else { return }
        let all = held.values.sorted { $0.serial < $1.serial }
        held = [:]
        func setsWholeCamera(_ c: CameraCommand) -> Bool {
            switch c.action {
            case .setRegion, .fit: true
            default: false
            }
        }
        let lastWhole = all.last(where: setsWholeCamera)?.serial ?? 0
        let batch = all.filter { $0.serial >= lastWhole }
        command = batch.last
        releasedCommands = batch
    }

    var projection: MapProjection? {
        guard let visibleRegion, !viewport.isEmpty else { return nil }
        return MapProjection(region: visibleRegion, viewport: viewport)
    }

    func resetGoFrame() { goLastFrame = nil }
    func recordGoFrame(at: Date, you: Coordinate) { goLastFrame = (at, you) }
    var lastGoFrame: (at: Date, you: Coordinate)? { goLastFrame }
    func setFollowingGo(_ on: Bool) { isFollowingGo = on }
    func setPlacesHere(_ value: PlacesHere?) { placesHere = value }
    func setPitch(_ degrees: Double) { pitch = degrees }
}
