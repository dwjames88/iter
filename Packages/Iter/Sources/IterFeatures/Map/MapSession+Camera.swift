import CoreGraphics
import Foundation
import IterModel

/// The camera rules of DESIGN.md 3.6, one method per event. Each says which row it is. None of them reads a clock: the one rule
/// with a time in it (13) takes `now`.
///
/// **Visible means the whole picture.** Wherever a rule asks whether a pin is visible or inside the framing area (2, 3, 4, 5, 7), it
/// asks about the pin's picture, its `MapPicture` footprint around the coordinate, with `MapPicture.spare` to spare: a coordinate on
/// screen is not a pin on screen. And a fit (6, 7, 8, 9, 13) asks the host to keep the same room free at the edges, so the pictures
/// end where the rules say they are visible.
extension MapSession {
    /// Over this span (metres), choosing a row zooms to `rowZoomMeters` instead of panning (rule 3).
    static let farSpanMeters = 200_000.0
    static let rowZoomMeters = 20_000.0
    /// The span a first launch around your location shows (rule 1).
    static let launchSpanMeters = 60_000.0
    /// Members closer than this at the closest zoom are listed instead (3.3 point 4).
    static let coincidentMeters = 30.0

    /// Rule 1. The window's last camera if one is stored, else your location at a 60 km span, else the system default (no command).
    public func firstLaunch(storedRegion: GeoRegion?, userLocation: Coordinate?) {
        if let storedRegion {
            issue(.firstLaunch, .setRegion(storedRegion))
        } else if let userLocation {
            issue(.firstLaunch, .setRegion(.square(around: userLocation, meters: Self.launchSpanMeters)))
        }
    }

    /// Rule 2. Frame all results inside the framing insets, skipped if every result's picture is already visible. `coordinates`
    /// defaults to the results layer.
    public func searchSubmitted(framing coordinates: [Coordinate]? = nil) {
        let points = coordinates ?? layers.results.map(\.coordinate)
        fitUnlessVisible(points, reason: .searchSubmitted, footprint: MapPicture.result)
    }

    /// Rule 6. Fit the whole trip once: every stop, its picture included, and every leg's path.
    public func tripOpened() {
        guard let trip = layers.trip else { return }
        let points = trip.stops.map(\.coordinate) + trip.legs.flatMap(\.path)
        fit(points, reason: .tripOpened, footprint: MapPicture.stop)
    }

    /// Rule 7. Fit that day, unless the pictures of all of its stops are already visible.
    public func tripDayChosen(_ day: Int) {
        guard let trip = layers.trip else { return }
        let stops = trip.stops.filter { $0.day == day }.map(\.coordinate)
        let paths = trip.legs.filter { $0.day == day }.flatMap(\.path)
        fitUnlessVisible(stops + paths, reason: .tripDayChosen, visibleCheck: stops, footprint: MapPicture.stop)
    }

    /// Rule 8. Fit the leg, with the stops at its ends.
    public func legChosen(_ legID: String) {
        guard let leg = layers.trip?.legs.first(where: { $0.id == legID }) else { return }
        layers.trip?.selectedLegID = legID
        fit(leg.path, reason: .legChosen, footprint: MapPicture.stop)
    }

    /// Rule 9. Zoom to the cluster's members; if they would still collide at the closest zoom (within about 30 m of each other),
    /// the panel lists them instead (`placesHere`) and the camera stays.
    public func clusterTapped(members: [MapPinRef]) {
        guard !members.isEmpty else { return }
        let points = members.map(\.coordinate)
        let centre = GeoRegion.enclosing(points, padding: 0, minimumDelta: 0)?.center ?? points[0]
        let widest = points.map { $0.distance(to: centre) }.max() ?? 0
        if members.count > 1, widest * 2 <= Self.coincidentMeters {
            setPlacesHere(PlacesHere(members: members.map(\.selection), coordinate: centre))
            return
        }
        setPlacesHere(nil)
        fit(points, reason: .clusterTapped, padding: 0.2, footprint: MapPicture.anyPlace)
    }

    /// Rule 10. The location button or ⌘L: Off → Follow → Follow with Heading (Mac: Off → Follow). Tapping it also brings Go's
    /// following back.
    public func locationButtonTapped() {
        tracking = tracking.next(supportsHeading: TrackingMode.platformSupportsHeading)
        if layers.go != nil { setFollowingGo(true); resetGoFrame() }
        issue(.locationButton, .follow(tracking))
    }

    /// Rule 11. Zoom in by half the distance.
    public func zoomIn() { issue(.viewCommand, .zoom(distanceFactor: 0.5)) }
    /// Rule 11. Zoom out to double the distance.
    public func zoomOut() { issue(.viewCommand, .zoom(distanceFactor: 2)) }
    /// Rule 11. Rotate to a heading; 0 returns to north (the compass tap).
    public func rotate(to heading: Double) { issue(.viewCommand, .setHeading(heading)) }
    public func resetNorth() { rotate(to: 0) }
    /// Rule 11. 2D/3D: the flat map, or a pitch of 55 degrees.
    public func toggle3D() {
        let target: Double = pitch > 1 ? 0 : 55
        setPitch(target)
        issue(.viewCommand, .setPitch(target))
    }

    /// Rule 12. Move Pin starts: centre the pin in the visible map (the framing area).
    public func movePinStarted(at coordinate: Coordinate) {
        guard let projection else { issue(.movePinStarted, .setCenter(coordinate)); return }
        let rect = projection.framingRect(insets.framing)
        issue(.movePinStarted, .setCenter(projection.centerPutting(coordinate, atCenterOf: rect)))
    }

    /// Rule 13. Go starts following.
    public func goStarted() {
        setFollowingGo(true)
        resetGoFrame()
    }

    /// Rule 13. Go ends: following stops.
    public func goEnded() {
        setFollowingGo(false)
        resetGoFrame()
    }

    /// Rule 13. A new position while Go is following: keep you and the next stop framed, re-framed at most every 10 s and only when
    /// you have moved 5 % of the span since the last frame. Returns whether it issued a command.
    @discardableResult
    public func goPositionChanged(you: Coordinate, nextStop: Coordinate?, now: Date) -> Bool {
        guard isFollowingGo else { return false }
        if let last = lastGoFrame {
            guard now.timeIntervalSince(last.at) >= 10 else { return false }
            if let span = visibleRegion?.spanMeters, you.distance(to: last.you) < 0.05 * span { return false }
        }
        recordGoFrame(at: now, you: you)
        fit([you] + (nextStop.map { [$0] } ?? []), reason: .goFollowing, footprint: MapPicture.stop)
        return true
    }

    // Row 14 (a day or window chosen on the place card) and everything on the "never moves" list have no method: they issue no
    // command. `Tests/IterFeaturesTests/Map/MapSessionTests.swift` asserts it for each.

    // MARK: Shared steps

    /// Rules 3, 4 and 5: bring the pin and its name inside the framing area, with the room to spare.
    func reveal(_ coordinate: Coordinate, reason: CameraReason, mayZoomIn: Bool) {
        guard let projection else {
            if reason == .rowChosen { issue(reason, .setCenter(coordinate)) }
            return
        }
        let rect = projection.framingRect(insets.framing)
        let named = layers.lightDirection == nil ? selectedFootprint : MapPicture.union([selectedFootprint, Self.nameAboveSelectedFootprint])
        let footprint = MapPicture.withSpare(named)
        if projection.contains([coordinate], in: rect, footprint: footprint) { return }
        if mayZoomIn, let region = visibleRegion, region.spanMeters > Self.farSpanMeters {
            issue(reason, .fit(.square(around: coordinate, meters: Self.rowZoomMeters)))
            return
        }
        if let centre = projection.centerAfterSmallestPan(revealing: coordinate, footprint: footprint, in: rect) {
            issue(reason, .setCenter(centre))
        }
    }

    /// Fits the box round `points`, and asks the host to keep `footprint` and the room to spare free beyond the framing insets, so
    /// the pictures at the edges end inside the framing area.
    func fit(_ points: [Coordinate], reason: CameraReason, padding: Double = 0.1, footprint: MapEdgeInsets = .zero) {
        guard let region = GeoRegion.enclosing(points, padding: padding, minimumDelta: 0.01) else { return }
        issue(reason, .fit(region), margin: MapPicture.withSpare(footprint))
    }

    /// Fits unless the pictures of every one of `visibleCheck` (default `points`) are already inside the framing area.
    func fitUnlessVisible(_ points: [Coordinate], reason: CameraReason, visibleCheck: [Coordinate]? = nil, footprint: MapEdgeInsets) {
        guard !points.isEmpty else { return }
        if let projection {
            let rect = projection.framingRect(insets.framing)
            let check = visibleCheck ?? points
            if !check.isEmpty, projection.contains(check, in: rect, footprint: MapPicture.withSpare(footprint)) { return }
        }
        fit(points, reason: reason, footprint: footprint)
    }
}
