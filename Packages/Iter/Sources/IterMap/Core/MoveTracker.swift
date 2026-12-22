import CoreGraphics
import Foundation

/// Tells the map's own camera moves (a `CameraCommand` the host ran) from the user's. A command registers itself before it calls
/// MapKit; the first `regionWillChange` after that belongs to it. Anything else, while no tracking mode is on, is the user's
/// gesture. No private API and no gesture recognizers are needed: the host knows what it asked for.
///
/// A command that changes nothing (the map is already there) produces no delegate call, so a registration expires after
/// `lifetime` seconds instead of waiting for one.
struct ProgrammaticMoveTracker: Equatable {
    static let lifetime: TimeInterval = 1.5

    private var pending = 0
    private var expires: TimeInterval = 0
    private(set) var current: Int?

    /// Call just before running a command.
    mutating func began(serial: Int, now: TimeInterval) {
        pending += 1
        expires = now + Self.lifetime
        current = serial
    }

    /// Call from `regionWillChange`. True when this change is a command's.
    mutating func willChange(now: TimeInterval) -> Bool {
        if pending > 0, now <= expires { return true }
        pending = 0
        current = nil
        return false
    }

    /// Call from `regionDidChange`, with whether the matching `willChange` was a command's. Returns the serial it ran.
    mutating func didChange(wasProgrammatic: Bool) -> Int? {
        guard wasProgrammatic else { return nil }
        let serial = current
        if pending > 0 { pending -= 1 }
        if pending == 0 { current = nil }
        return serial
    }
}

/// What the host reads of the camera each time it settles, to tell a settle that no gesture made from the user's.
///
/// A map view that changes size (a window resized, an iPad turned, Split View, Stage Manager) reports a region change that no command
/// made, and the tracker above cannot tell it from a drag: it was reported as the user's move, which ended the framing and Go's
/// following instead of applying the framing again (DESIGN.md 3.6 "A framing holds", "Before the map is ready", R10-6; REVIEW-5 R5-M2).
/// A change of size leaves four things where they were: MapKit keeps the coordinate at the middle of the view and the zoom, and shows
/// more or less round them, and the heading and the pitch are the camera's own. A gesture moves one of them: a pan moves the middle,
/// a pinch changes the scale, a rotation the heading, a tilt the pitch. So a settle after which all four are where they were at the
/// last settle was not a gesture, whatever else changed, and one that moved any of them is the user's, even if it lands in the same turn
/// as a change of size.
///
/// The middle is read two ways, because MapKit reports the region change from inside the resize and what is current at that moment
/// differs by platform (measured: on macOS `bounds` still has the old size, so the middle of the view reads wrong, and
/// `centerCoordinate`, the middle of the visible area, is right; on iOS a turned phone's safe area changes with the size, so
/// `centerCoordinate` moves and the middle of the view does not). Either one where it was is the same camera: a pan moves both.
struct SettledCamera: Equatable {
    /// The map point at the middle of the view (`bounds`).
    var viewMiddle: CGPoint
    /// The map point at the middle of the visible area (`MKMapView.centerCoordinate`).
    var areaMiddle: CGPoint
    /// Points of the view for one map point, along the view's own x axis.
    var pointsPerMapPoint: Double
    var heading: Double
    var pitch: Double

    /// How far a middle may have moved, in points, for the camera to be the same: float noise, not a drag.
    static let middleTolerance = 1.0
    /// How far the scale may differ, as a fraction: float noise, not a pinch.
    static let scaleTolerance = 1e-3
    /// Degrees of heading or pitch: noise, not a rotation or a tilt.
    static let angleTolerance = 0.01

    /// Whether `later` is the same camera: the same middle (of the view, or of the visible area), scale, heading and pitch.
    func isUnchanged(in later: SettledCamera) -> Bool {
        guard pointsPerMapPoint > 0, later.pointsPerMapPoint > 0 else { return false }
        var turn = abs(heading - later.heading).truncatingRemainder(dividingBy: 360)
        if turn > 180 { turn = 360 - turn }
        guard turn <= Self.angleTolerance, abs(pitch - later.pitch) <= Self.angleTolerance else { return false }
        guard abs(pointsPerMapPoint / later.pointsPerMapPoint - 1) <= Self.scaleTolerance else { return false }
        func moved(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(b.x - a.x, b.y - a.y) * later.pointsPerMapPoint }
        return moved(viewMiddle, later.viewMiddle) <= Self.middleTolerance || moved(areaMiddle, later.areaMiddle) <= Self.middleTolerance
    }
}
