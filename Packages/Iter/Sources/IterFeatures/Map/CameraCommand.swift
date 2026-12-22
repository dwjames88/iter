import Foundation
import IterModel

/// Why the camera moves. This is the closed list of DESIGN.md 3.6: a command exists only for one of these, and the numbers are the
/// rows of that table. Row 14 (a day or window chosen on the place card) moves nothing and has no case; neither does anything on
/// the "what never moves the map" list.
public enum CameraReason: Int, CaseIterable, Sendable {
    /// 1. First launch of a window.
    case firstLaunch = 1
    /// 2. A search is submitted.
    case searchSubmitted
    /// 3. A row is chosen in the panel.
    case rowChosen
    /// 4. A pin is tapped on the map.
    case pinTapped
    /// 5. The panel changes detent, or the Mac card appears.
    case panelChanged
    /// 6. A trip is opened.
    case tripOpened
    /// 7. A trip day is chosen.
    case tripDayChosen
    /// 8. A leg is chosen.
    case legChosen
    /// 9. A cluster is tapped.
    case clusterTapped
    /// 10. The location button, ⌘L.
    case locationButton
    /// 11. Zoom, rotate and pitch commands and keys.
    case viewCommand
    /// 12. Move Pin starts.
    case movePinStarted
    /// 13. Go, while following.
    case goFollowing
}

/// What a framing command asks the host to bring into the framing area (the map less the framing insets, 3.7): "the camera frames what
/// is shown, in the part of the map nothing covers". The host works out the camera itself, because only it knows what is drawn: the
/// pictures as they are at the zoom it ends on (a pin, or the stop cluster or result cluster that holds it, 3.3), and the part of
/// the map MapKit itself measures the camera in (`MapController.visibleArea`).
///
/// After the fit the union of those pictures lies inside the framing area with `MapPicture.fitRoom` (40 pt) to spare on every side,
/// wholly, with no more than about 24 pt to spare beyond that in the dimension that decides the zoom, and centred in the framing area.
public struct CameraFit: Equatable, Sendable {
    /// Coordinates that must lie inside the framing area with the fit's room and have no picture of their own to frame: the
    /// road path of a leg, where you are.
    public var points: [Coordinate]
    /// The coordinates of the places whose pictures must lie wholly inside it: each is the picture of the pin at that coordinate, or
    /// of the cluster the pin is in at the zoom the fit ends on. A coordinate is also a point.
    public var pictures: [Coordinate]
    /// The least ground, in metres across, the fit may zoom in to (a lone place is not the ground under it): a box smaller than this
    /// is grown to it around its centre.
    public var minimumSpanMeters: Double
    /// Frame only when a picture of `pictures` (the `points`, if there are none) is not wholly inside the framing area already, with
    /// `MapPicture.spare` to spare (rule 7: visible, which is less than the room a fit leaves).
    public var onlyIfNeeded: Bool

    public init(points: [Coordinate] = [], pictures: [Coordinate] = [], minimumSpanMeters: Double = CameraFit.defaultMinimumSpanMeters,
                onlyIfNeeded: Bool = false) {
        self.points = points
        self.pictures = pictures
        self.minimumSpanMeters = minimumSpanMeters
        self.onlyIfNeeded = onlyIfNeeded
    }

    /// 0.01 degrees of latitude, about a kilometre.
    public static let defaultMinimumSpanMeters = 1_100.0

    /// Every coordinate the fit frames.
    public var coordinates: [Coordinate] { points + pictures }
}

/// What the host does.
public enum CameraAction: Equatable, Sendable {
    /// Set exactly this region, ignoring the framing insets (rule 1).
    case setRegion(GeoRegion)
    /// Frame this (`CameraFit`) inside the framing area.
    case fit(CameraFit)
    /// Pan so this coordinate is the centre of the view, keeping the zoom (and heading and pitch).
    case setCenter(Coordinate)
    /// `setUserTrackingMode`.
    case follow(TrackingMode)
    /// Scale the camera's distance: 0.5 zooms in by half the distance, 2 zooms out to double.
    case zoom(distanceFactor: Double)
    /// Rotate to this heading; 0 returns to north.
    case setHeading(Double)
    /// Set the pitch in degrees; 0 is the flat map, 55 the 3D one.
    case setPitch(Double)
}

/// One instruction to the camera. `serial` rises with every command, so the host runs each exactly once and a command it already
/// ran is never run again when the map is updated for another reason. A command sent before the map has a size and its insets is
/// held by the session until it has both (`MapSession.isMapReady`), and the latest of each reason is then released.
public struct CameraCommand: Equatable, Sendable {
    public var serial: Int
    public var reason: CameraReason
    public var action: CameraAction

    public init(serial: Int, reason: CameraReason, action: CameraAction) {
        self.serial = serial
        self.reason = reason
        self.action = action
    }

    /// A framing command (`CameraFit`): the camera is kept to it until the user moves the map.
    var isFit: Bool {
        if case .fit = action { return true }
        return false
    }
}

/// What the host reports after the camera settles.
public struct CameraChange: Equatable, Sendable {
    public var region: GeoRegion
    public var heading: Double
    /// True when the user's own gesture (or a system tracking mode) moved it, false when a `CameraCommand` did.
    public var byUser: Bool
    /// The serial of the command that moved it, for a change `byUser == false`.
    public var commandSerial: Int?

    public init(region: GeoRegion, heading: Double, byUser: Bool, commandSerial: Int? = nil) {
        self.region = region
        self.heading = heading
        self.byUser = byUser
        self.commandSerial = commandSerial
    }
}

/// Several places too close to tell apart at the closest zoom, shown by the panel as a list titled "3 places here" (3.3 point 4).
public struct PlacesHere: Equatable, Sendable {
    public var members: [MapSelection]
    public var coordinate: Coordinate

    public init(members: [MapSelection], coordinate: Coordinate) {
        self.members = members
        self.coordinate = coordinate
    }
}

/// A pin as a cluster reports it to the session.
public struct MapPinRef: Equatable, Sendable {
    public var selection: MapSelection
    public var coordinate: Coordinate

    public init(selection: MapSelection, coordinate: Coordinate) {
        self.selection = selection
        self.coordinate = coordinate
    }
}
