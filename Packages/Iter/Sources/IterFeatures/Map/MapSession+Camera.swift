import CoreGraphics
import Foundation
import IterModel

/// The camera rules of DESIGN.md 3.6, one method per event. Each says which row it is. None of them reads a clock: the one rule
/// with a time in it (13) takes `now`.
///
/// **Visible means the whole picture.** A fit (2, 6, 7, 8, 9, 13) is a `CameraFit`: the coordinates and the pictures to bring inside the
/// framing area, which the host solves against the pictures as they are drawn at the zoom it ends on, leaving `MapPicture.fitRoom` all
/// round (a coordinate on screen is not a pin on screen). A rule that only pans to reveal the selected pin (3, 4, 5) asks that its
/// picture, `selectedFootprint`, be inside with `MapPicture.spare`, and the skip in rule 7 is judged on the same 8 pt.
extension MapSession {
    /// Over this span (metres), choosing a row zooms to `rowZoomMeters` instead of panning (rule 3).
    static let farSpanMeters = 200_000.0
    static let rowZoomMeters = 20_000.0
    /// The span a first launch around your location shows (rule 1).
    static let launchSpanMeters = 60_000.0
    /// Members closer than this at the closest zoom are listed instead (3.3 point 4).
    static let coincidentMeters = 30.0

    /// Rule 1. The window's last camera if one is stored, else your location at a 60 km span, else the system default (no command). Once
    /// per window: the first call decides, whatever it sent, so a map view that is made again (the iPad's size class changing) leaves the
    /// camera where it is, and a location that arrives later does not move a map the user has been using.
    public func firstLaunch(storedRegion: GeoRegion?, userLocation: Coordinate?) {
        guard claimFirstLaunch() else { return }
        if let storedRegion {
            issue(.firstLaunch, .setRegion(storedRegion))
        } else if let userLocation {
            issue(.firstLaunch, .setRegion(.square(around: userLocation, meters: Self.launchSpanMeters)))
        }
    }

    /// Rule 2. Frame all results inside the framing area, always: what the user searched for is what they are shown, whether or not it
    /// happened to be on screen. The shells call this for every change of the results, which arrive one at a time, so the move is
    /// made once the results have held still for `framingSettleInterval`, one move for all of them (`askForResultsFraming`).
    /// `search` is the search's identity (`FindModel.searchIdentity`) and is required: every query is a new one, whatever its results
    /// contain, and the calls of one query (its results arriving, a late one, the same ones again) share it. The results are the results
    /// layer's.
    public func searchSubmitted(search: Int) {
        askForResultsFraming(layers.results.map(\.coordinate), search: search)
    }

    /// The results layer holds results of `search` that are not to be framed (Go is running or has just ended, a trip opened in the same
    /// change): data arriving never moves the map (3.6). The search is remembered, so when Go ends nothing frames it.
    public func searchNoted(search: Int) {
        noteResults(layers.results.map(\.coordinate), search: search)
    }

    /// Rule 6. Fit the whole trip once: every stop, its picture included, and every leg's path.
    public func tripOpened() {
        guard let trip = layers.trip else { return }
        frame(CameraFit(points: trip.legs.flatMap(\.path), pictures: trip.stops.map(\.coordinate)), reason: .tripOpened)
    }

    /// Rule 7. Fit that day, unless the pictures of all of its stops are already visible.
    public func tripDayChosen(_ day: Int) {
        guard let trip = layers.trip else { return }
        frame(CameraFit(points: trip.legs.filter { $0.day == day }.flatMap(\.path), pictures: trip.stops.filter { $0.day == day }.map(\.coordinate),
                        onlyIfNeeded: true), reason: .tripDayChosen)
    }

    /// Rule 8. Fit the leg, with the stops at its ends.
    public func legChosen(_ legID: String) {
        guard let trip = layers.trip, let leg = trip.legs.first(where: { $0.id == legID }) else { return }
        layers.trip?.selectedLegID = legID
        let ends = trip.endStops(of: leg).map { [$0.from.coordinate, $0.to.coordinate] } ?? []
        frame(CameraFit(points: leg.path, pictures: ends), reason: .legChosen)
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
        frame(CameraFit(pictures: points), reason: .clusterTapped)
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
        let rect = projection.framingRect(framingInsets)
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
        frame(CameraFit(points: [you], pictures: nextStop.map { [$0] } ?? []), reason: .goFollowing)
        return true
    }

    // Row 14 (a day or window chosen on the place card) and everything on the "never moves" list have no method: they issue no
    // command. `Tests/IterFeaturesTests/Map/MapSessionTests.swift` asserts it for each.

    // MARK: Shared steps

    /// Rules 3, 4 and 5: bring the pin and its name inside the framing area, with the room to spare.
    func reveal(_ coordinate: Coordinate, reason: CameraReason, mayZoomIn: Bool) {
        // A framing that shows the pin is held, or issued and not yet run: it reveals the pin, and a zoom or a centre worked out on the
        // camera the map has not yet left would replace it or follow it (R10-6, as in rule 5). A stop chosen in the turn its trip opens (a
        // launch with the stop's card open) is the case: the trip's fit holds the stop.
        if framingIsComing(showing: coordinate) { return }
        guard let projection else {
            if reason == .rowChosen { issue(reason, .setCenter(coordinate)) }
            return
        }
        let rect = projection.framingRect(framingInsets)
        let named = layers.lightDirection == nil ? selectedFootprint : MapPicture.union([selectedFootprint, Self.nameAboveSelectedFootprint])
        let footprint = MapPicture.withSpare(named)
        if projection.contains([coordinate], in: rect, footprint: footprint) { return }
        if mayZoomIn, let region = visibleRegion, region.spanMeters > Self.farSpanMeters {
            frame(CameraFit(pictures: [coordinate], minimumSpanMeters: Self.rowZoomMeters), reason: reason)
            return
        }
        if let centre = projection.centerAfterSmallestPan(revealing: coordinate, footprint: footprint, in: rect) {
            issue(reason, .setCenter(centre))
        }
    }

    /// Sends a framing command: the host brings `fit` inside the framing area (`CameraFit`). Nothing to frame, nothing sent.
    func frame(_ fit: CameraFit, reason: CameraReason) {
        guard !fit.coordinates.isEmpty else { return }
        issue(reason, .fit(fit))
    }
}
