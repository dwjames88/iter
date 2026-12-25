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
    /// The region the whole map view shows, as the host last reported it when the camera settled (the view fills the window, under the
    /// sidebar and the sheet, so this is more than the part nothing covers: `MapProjection` puts it on `viewport`). Read it for "has the
    /// map moved off the searched area"; do not read it from a representable's update pass, or the write-back will re-run it.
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

    /// How long the framing area must hold still before the latest framing is applied to it again: the shell's inset follows a sheet
    /// being dragged continuously, and the camera moves once, when the drag has stopped (a quarter of a second, `reframe`).
    @ObservationIgnored public var framingSettleInterval: Duration = .milliseconds(250)
    /// A framing area narrower or lower than this frames nothing: a fit waits until the area is usable and is then applied to it,
    /// instead of zooming out to nothing (the sheet pulled to large with no framing kept for it).
    public static let minimumFramingExtent = 120.0

    @ObservationIgnored private var nextSerial = 1
    /// The framing the camera is still where it put it for: the latest fit, until the user pans, zooms or rotates the map or another
    /// command moves it. Applied again when the framing area changes (`reframe`). A results framing is set here when it is asked for
    /// and sent when the settle is over (`searchSubmitted`).
    @ObservationIgnored private var framed: (reason: CameraReason, action: CameraAction)?
    /// The results the latest results framing was for, pending or sent, kept when the user's gesture ends it (`searchSubmitted`), and the
    /// search they belonged to.
    @ObservationIgnored private var framedResults: Set<Coordinate> = []
    @ObservationIgnored private var framedSearch: Int?
    /// The serial the next command had when the results framing was asked for: a command held from before that is older than the
    /// framing, and releasing it does not end it (`releaseHeldCommands`).
    @ObservationIgnored private var framingAskedAt = 0
    /// Rule 1 runs once per window: set by the first `firstLaunch`, whether it sent a camera, held one or had none to send.
    @ObservationIgnored private var firstLaunchClaimed = false
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    /// Commands sent before the map could run them, the latest of each reason.
    @ObservationIgnored private var held: [CameraReason: CameraCommand] = [:]
    /// The newest command serial the map has settled on (`CameraChange.commandSerial`). A fit with a higher serial has not been run, or has
    /// moved nothing: it is still on its way, whatever else the map has settled on meanwhile (its own layout, a resize).
    @ObservationIgnored private var lastSettledSerial = 0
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

    /// The map view's size, or what MapKit leaves out of its visible area, changed.
    public func viewportChanged(_ new: MapViewport) {
        if viewport != new {
            let hadASize = !viewport.isEmpty
            viewport = new
            if hadASize, !new.isEmpty { framingAreaChanged() }
        }
        releaseHeldCommands()
    }

    /// The camera settled (the end of a gesture or of an animation). A user's gesture stops Go following, and ends the framing: the
    /// camera is where the user put it, and no change of the framing area moves it.
    public func cameraSettled(_ change: CameraChange) {
        visibleRegion = change.region
        if heading != change.heading { heading = change.heading }
        // The map's own first layout settles it on its default camera, before it has a size and its insets or just after, and the host
        // cannot tell that from a drag: nothing the user did has moved a map that has never settled. It is not a move anyone asked for, so
        // it must not end Go's following or the framing a held command is about to set, and it is not the camera a framing leaves.
        let isFirstLayout = lastCameraChange == nil && change.byUser
        lastCameraChange = change
        if let serial = change.commandSerial { lastSettledSerial = max(lastSettledSerial, serial) }
        if isMapReady && !isFirstLayout {
            if change.byUser {
                isFollowingGo = false
                framed = nil
                settleTask?.cancel()
            }
        }
    }

    /// The pitch changed (the host reads it from the camera when it settles).
    public func pitchChanged(_ degrees: Double) {
        if pitch != degrees { pitch = degrees }
    }

    /// MapKit changed the tracking mode itself (the user dragged the map, or tracking was refused). No command.
    public func trackingChanged(_ new: TrackingMode) {
        if tracking != new { tracking = new }
    }

    // MARK: Insets (rule 5) and the framing area

    /// The surfaces over the map changed. If the framing area changed (`framingAreaChanged`): with a pin selected, rule 5, the smallest
    /// pan that uncovers it, never a zoom and never a new fit; with nothing selected, the latest framing is applied to the new area.
    public func setInsets(_ new: MapInsets) {
        insetsDeclared = true
        defer { releaseHeldCommands() }
        guard new != insets else { return }
        let framingChanged = new.framing != insets.framing
        insets = new
        if framingChanged { framingAreaChanged() }
    }

    /// The insets the camera frames inside: the shell's framing insets, and at least what MapKit leaves out of its visible area
    /// (`MapViewport.free`), so a system column the shell did not count (the iPad's inspector) is not framed under.
    public var framingInsets: MapEdgeInsets {
        let f = insets.framing, free = viewport.free
        return MapEdgeInsets(top: max(f.top, free.top), leading: max(f.leading, free.leading), bottom: max(f.bottom, free.bottom),
                             trailing: max(f.trailing, free.trailing))
    }

    /// The part of the view the camera frames in: where it wants things to be.
    var framingArea: CGRect {
        let f = framingInsets
        return CGRect(x: f.leading, y: f.top, width: viewport.width - f.leading - f.trailing, height: viewport.height - f.top - f.bottom)
    }

    /// Whether the framing area can hold a picture at all: at least `minimumFramingExtent` across and high.
    public var isFramingAreaUsable: Bool {
        framingArea.width >= Self.minimumFramingExtent && framingArea.height >= Self.minimumFramingExtent
    }

    /// The framing area or the map's size changed. A selected pin is revealed by the smallest pan if it is covered (rule 5). With
    /// nothing selected the latest framing, if the camera is still where it put it, is applied to the new area, once the area has held
    /// still for `framingSettleInterval`; what is not framed (the first launch's camera, the map after a gesture) stays where it is.
    private func framingAreaChanged() {
        if let selection, let coordinate = coordinate(of: selection), !framingIsComing(showing: coordinate) {
            reveal(coordinate, reason: .panelChanged, mayZoomIn: false)
            return
        }
        settleThenReframe()
    }

    /// A framing that will show `coordinate` is held (asked for before the map could run it) or on its way (issued, and the map has not
    /// settled on its serial yet, so the session's camera is still the one the map started on, not the one the framing leaves). A pan to reveal the coordinate now would be worked out on the old
    /// camera and run in the framing's place; the framing runs as the insets arrive, or is applied again to the new area once that holds
    /// still, and frames the selected stop with it.
    func framingIsComing(showing coordinate: Coordinate) -> Bool {
        let onItsWay = command.flatMap { $0.isFit && $0.serial > lastSettledSerial ? $0 : nil }
        return (Array(held.values) + (onItsWay.map { [$0] } ?? [])).contains {
            if case .fit(let fit) = $0.action { fit.coordinates.contains(coordinate) } else { false }
        }
    }

    /// Whether this is the window's first `firstLaunch` (the one that may set the first camera); every later call is not.
    func claimFirstLaunch() -> Bool {
        defer { firstLaunchClaimed = true }
        return !firstLaunchClaimed
    }

    /// The results on screen belong to `search`, and are not framed: Go is running or has just ended, or a trip opened in the same change.
    /// Data arriving never moves the map (3.6), so the search is only remembered as seen: its next change frames nothing it has not framed.
    func noteResults(_ pictures: [Coordinate], search: Int) {
        guard !pictures.isEmpty else { return }
        framedSearch = search
        framedResults = Set(pictures)
    }

    /// Rule 2: asks for the framing of these results, which belong to `search`. It is sent when the settle is over (`settleThenReframe`), so
    /// results that arrive one at a time, each with its call, give one move that frames them all. What a call does depends on whether the
    /// search is the one last framed, and on whether a results framing holds (the camera is where it put it, or is about to be):
    /// - another search (its identity differs from the one last framed): its results are framed, whatever they contain;
    /// - the same search, a framing that holds: the same results again change nothing, any other results frame again;
    /// - the same search, and no framing that holds (the user or another command moved the map): results that only add to those last
    ///   framed (a late result, the same ones again) move nothing; results that do not contain them (a filter that narrowed them) frame.
    /// No results frames nothing and forgets what was framed.
    func askForResultsFraming(_ pictures: [Coordinate], search: Int) {
        let results = Set(pictures)
        guard !results.isEmpty else {
            framedResults = []
            framedSearch = nil
            return
        }
        let holds = framed?.reason == .searchSubmitted
        let another = framedSearch != search
        framedSearch = search
        if holds ? results == framedResults : !another && !framedResults.isEmpty && results.isSuperset(of: framedResults) { return }
        framedResults = results
        framed = (.searchSubmitted, .fit(CameraFit(pictures: pictures)))
        framingAskedAt = nextSerial
        settleThenReframe()
    }

    /// Applies the latest framing, once nothing that bears on it (the framing area, the results) has changed for `framingSettleInterval`:
    /// one move however many changes came in that time. The one timer, for the area and for the content.
    private func settleThenReframe() {
        guard framed != nil else { return }
        settleTask?.cancel()
        if framingSettleInterval <= .zero {
            reframe()
            return
        }
        let interval = framingSettleInterval
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            self?.reframe()
        }
    }

    /// Returns when the framing area has held still and the framing has been applied to it (or there was nothing to apply): what a test
    /// waits for instead of the clock.
    func framingSettled() async { await settleTask?.value }

    /// Applies the latest framing again, unless what it framed is no longer shown (a closed trip, a new search): then there is nothing
    /// to frame and the camera stays.
    func reframe() {
        guard let framed, case .fit(let fit) = framed.action else { return }
        guard fit.pictures.allSatisfy(isShown) else {
            self.framed = nil
            return
        }
        issue(framed.reason, framed.action)
    }

    private func isShown(_ c: Coordinate) -> Bool {
        layers.trip?.stops.contains { $0.coordinate == c } == true || layers.results.contains { $0.coordinate == c }
            || layers.saved.contains { $0.coordinate == c } || layers.go?.nextStop == c || layers.droppedPin?.coordinate == c
    }

    // MARK: Internals shared with the rules

    /// Whether the map can run a command: it has a size, and its shell has said what covers it (`setInsets`, with zero insets if
    /// nothing does). A fit run before either lands on the wrong region, so until then commands are held; a fit is also held while the
    /// framing area is too small to hold a picture (`isFramingAreaUsable`).
    public var isMapReady: Bool { !viewport.isEmpty && insetsDeclared }

    /// Sends a command: to the host at once when the map can run it, else held, and a command of the same reason sent meanwhile
    /// replaces it. A fit that is sent is the framing the camera is kept to; any other command, which moves the camera on its own,
    /// ends it.
    func issue(_ reason: CameraReason, _ action: CameraAction) {
        let new = CameraCommand(serial: nextSerial, reason: reason, action: action)
        nextSerial += 1
        settleTask?.cancel()
        if isMapReady && (isFramingAreaUsable || !new.isFit) {
            command = new
            releasedCommands = [new]
            framed = new.isFit ? (new.reason, new.action) : nil
        } else {
            held[reason] = new
        }
    }

    /// The map became ready (or its framing area usable): the latest command of each reason goes to the host, oldest first. One that a
    /// later whole-camera command (a region or a fit) would undo is dropped: the camera it left is the camera the later one sets. Fits
    /// stay held while the framing area is too small.
    private func releaseHeldCommands() {
        guard isMapReady, !held.isEmpty else { return }
        let usable = isFramingAreaUsable
        let ready = held.values.filter { usable || !$0.isFit }.sorted { $0.serial < $1.serial }
        guard !ready.isEmpty else { return }
        for c in ready { held[c.reason] = nil }
        func setsWholeCamera(_ c: CameraCommand) -> Bool {
            switch c.action {
            case .setRegion, .fit: true
            default: false
            }
        }
        let lastWhole = ready.last(where: setsWholeCamera)?.serial ?? 0
        let batch = ready.filter { $0.serial >= lastWhole }
        command = batch.last
        releasedCommands = batch
        if let last = batch.last, !last.isFit, last.serial < framingAskedAt, framed?.reason == .searchSubmitted {
            // The map became ready while a results framing waited out its settle (the launch with a query: the first camera was asked for
            // first and held, the results came in before the map had a size). The held camera is older than the framing: it runs, and the
            // framing, which is still to be sent, follows it and is not ended by it.
        } else {
            framed = batch.last.flatMap { $0.isFit ? ($0.reason, $0.action) : nil }
        }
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
