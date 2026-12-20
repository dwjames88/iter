import CoreGraphics
import Foundation
import IterModel
import Testing
@testable import IterFeatures

/// The camera rules of DESIGN.md 3.6 and the selection of E1, with no map: the session is values only.
@MainActor
@Suite struct MapSessionTests {
    // Moab, a 0.5 degree box, an iPhone-sized view with the sheet up at the small detent.
    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)
    static let region = GeoRegion(center: moab, latitudeDelta: 0.391, longitudeDelta: 0.25)
    static let viewport = MapViewport(width: 400, height: 800)
    static let framing = MapEdgeInsets(top: 60, leading: 16, bottom: 300, trailing: 70)

    /// A session that has been laid out and has settled on `region`, with the sheet's framing.
    func laidOut(region: GeoRegion = region) -> MapSession {
        let s = MapSession()
        s.viewportChanged(Self.viewport)
        s.setInsets(MapInsets(mark: MapEdgeInsets(bottom: 104), framing: Self.framing))
        s.cameraSettled(CameraChange(region: region, heading: 0, byUser: false))
        return s
    }

    /// A session whose map can run commands (it has a size and its insets) but has not settled anywhere.
    func ready() -> MapSession {
        let s = MapSession()
        s.viewportChanged(Self.viewport)
        s.setInsets(MapInsets(mark: .zero, framing: Self.framing))
        return s
    }

    func pin(_ id: UUID = UUID(), at c: Coordinate, rank: Int = 1) -> ResultPin {
        ResultPin(placeID: id, coordinate: c, name: "P", rank: rank, score: 50, window: .goldenEvening)
    }

    /// The coordinate `dx`, `dy` points from the view's centre at `region`.
    func coordinate(dx: Double, dy: Double, region: GeoRegion = region) -> Coordinate {
        MapProjection(region: region, viewport: Self.viewport).coordinate(at: CGPoint(x: 200 + dx, y: 400 + dy))
    }

    func framingRect(_ s: MapSession) -> CGRect { MapProjection(region: Self.region, viewport: Self.viewport).framingRect(s.insets.framing) }

    // MARK: The closed list

    @Test func theClosedListHasThirteenReasonsInOrder() {
        #expect(CameraReason.allCases.map(\.rawValue) == Array(1...13))
    }

    // MARK: Rule 1

    @Test func firstLaunchPrefersTheStoredCamera() {
        let s = ready()
        s.firstLaunch(storedRegion: Self.region, userLocation: Self.moab)
        #expect(s.command?.reason == .firstLaunch)
        #expect(s.command?.action == .setRegion(Self.region))
    }

    @Test func firstLaunchFallsBackToYourLocationAtSixtyKilometres() throws {
        let s = ready()
        s.firstLaunch(storedRegion: nil, userLocation: Self.moab)
        guard case .setRegion(let r)? = s.command?.action else { Issue.record("expected setRegion"); return }
        #expect(r.center == Self.moab)
        #expect(abs(r.spanMeters - 60_000) < 1)
    }

    @Test func firstLaunchWithNothingLeavesTheSystemDefault() {
        let s = ready()
        s.firstLaunch(storedRegion: nil, userLocation: nil)
        #expect(s.command == nil)
    }

    // MARK: Rule 2

    @Test func searchFramesResultsThatAreNotAllVisible() {
        let s = laidOut()
        let far = Coordinate(latitude: 39.4, longitude: -109.5)
        s.layers.results = [pin(at: Self.moab), pin(at: far, rank: 2)]
        s.searchSubmitted()
        #expect(s.command?.reason == .searchSubmitted)
        guard case .fit(let box)? = s.command?.action else { Issue.record("expected fit"); return }
        #expect(box.contains(Self.moab) && box.contains(far))
    }

    @Test func searchIsSkippedWhenEveryResultIsAlreadyVisible() {
        let s = laidOut()
        s.layers.results = [pin(at: coordinate(dx: -50, dy: -100)), pin(at: coordinate(dx: 40, dy: 50), rank: 2)]
        s.searchSubmitted()
        #expect(s.command == nil)
    }

    @Test func aResultUnderTheSheetCountsAsNotVisible() {
        let s = laidOut()
        s.layers.results = [pin(at: coordinate(dx: 0, dy: 330))]   // on screen, but under the sheet
        s.searchSubmitted()
        #expect(s.command?.reason == .searchSubmitted)
    }

    // MARK: Rule 3

    @Test func choosingARowWhosePinIsInsideMovesNothing() {
        let s = laidOut()
        let id = UUID()
        s.layers.results = [pin(id, at: coordinate(dx: 0, dy: -50))]
        s.select(.place(id), from: .panel)
        #expect(s.selection == .place(id))
        #expect(s.command == nil)
    }

    @Test func choosingARowWhosePinIsOutsidePansWithoutChangingTheZoom() {
        let s = laidOut()
        let id = UUID()
        let target = coordinate(dx: 0, dy: 360)   // under the sheet
        s.layers.results = [pin(id, at: target)]
        s.select(.place(id), from: .panel)
        #expect(s.command?.reason == .rowChosen)
        guard case .setCenter(let centre)? = s.command?.action else { Issue.record("expected a pan"); return }
        // After the pan, with the same zoom, the pin and its name are inside the framing area.
        let moved = GeoRegion(center: centre, latitudeDelta: Self.region.latitudeDelta, longitudeDelta: Self.region.longitudeDelta)
        let projection = MapProjection(region: moved, viewport: Self.viewport)
        #expect(projection.contains([target], in: projection.framingRect(s.insets.framing), footprint: s.selectedFootprint))
    }

    @Test func choosingARowZoomsToTwentyKilometresWhenTheMapIsOver200Kilometres() {
        let wide = GeoRegion(center: Self.moab, latitudeDelta: 4.7, longitudeDelta: 3)   // about 260 km wide
        let s = laidOut(region: wide)
        let id = UUID()
        let target = Coordinate(latitude: 40.5, longitude: -109.5)   // outside the wide box's framing
        s.layers.results = [pin(id, at: target)]
        s.select(.place(id), from: .panel)
        guard case .fit(let box)? = s.command?.action else { Issue.record("expected a fit"); return }
        #expect(box.center == target)
        #expect(abs(box.spanMeters - 20_000) < 1)
    }

    @Test func aRowNeverZoomsOut() {
        let s = laidOut()
        let id = UUID()
        s.layers.results = [pin(id, at: Coordinate(latitude: 38.9, longitude: -109.3))]
        s.select(.place(id), from: .panel)
        guard case .setCenter? = s.command?.action else { Issue.record("a pan, not a fit"); return }
    }

    // MARK: Rule 4

    @Test func tappingAPinInsideMovesNothing() {
        let s = laidOut()
        let id = UUID()
        s.layers.results = [pin(id, at: coordinate(dx: 20, dy: -120))]
        s.select(.place(id), from: .map)
        #expect(s.command == nil)
    }

    @Test func tappingAPinUnderTheSheetPansTheSmallestAmountThatUncoversIt() throws {
        let s = laidOut()
        let id = UUID()
        let target = coordinate(dx: 0, dy: 310)
        s.layers.results = [pin(id, at: target)]
        s.select(.place(id), from: .map)
        #expect(s.command?.reason == .pinTapped)
        guard case .setCenter(let centre)? = s.command?.action else { Issue.record("expected a pan"); return }
        let projection = MapProjection(region: Self.region, viewport: Self.viewport)
        let before = projection.point(for: Self.region.center)
        let after = projection.point(for: centre)
        // A pure vertical pan, and by the footprint's overhang below the framing edge (310 + 50 - 500 is inside; the pin was at 710).
        #expect(abs(after.x - before.x) < 0.5)
        #expect(after.y > before.y)
        let moved = GeoRegion(center: centre, latitudeDelta: Self.region.latitudeDelta, longitudeDelta: Self.region.longitudeDelta)
        let p2 = MapProjection(region: moved, viewport: Self.viewport)
        let rect = p2.framingRect(s.insets.framing)
        let y = p2.point(for: target).y + s.selectedFootprint.bottom
        #expect(abs(y - (rect.maxY - MapPicture.spare)) < 1)   // the smallest pan: the name ends 8 pt inside the framing edge
    }

    // MARK: Rule 5

    @Test func raisingTheSheetPansOnlyIfTheSelectedPinWouldBeCovered() {
        let s = laidOut()
        let id = UUID()
        s.layers.results = [pin(id, at: coordinate(dx: 0, dy: 20))]
        s.select(.place(id), from: .map)
        #expect(s.command == nil)
        // Medium detent: the framing's bottom grows from 300 to 480, so it ends at y = 320; the pin's name (at 420 + 50) is now covered.
        s.setInsets(MapInsets(mark: s.insets.mark, framing: MapEdgeInsets(top: 60, leading: 16, bottom: 480, trailing: 70)))
        #expect(s.command?.reason == .panelChanged)
        guard case .setCenter? = s.command?.action else { Issue.record("expected a pan"); return }
    }

    @Test func aChangeOfDetentWithNothingSelectedMovesNothing() {
        let s = laidOut()
        s.setInsets(MapInsets(mark: s.insets.mark, framing: MapEdgeInsets(top: 60, leading: 16, bottom: 480, trailing: 70)))
        #expect(s.command == nil)
    }

    @Test func aChangeOfTheMarkInsetAloneMovesNothing() {
        let s = laidOut()
        let id = UUID()
        s.layers.results = [pin(id, at: coordinate(dx: 0, dy: 20))]
        s.select(.place(id), from: .map)
        s.setInsets(MapInsets(mark: MapEdgeInsets(bottom: 204), framing: s.insets.framing))
        #expect(s.command == nil)
    }

    // MARK: Rules 6 to 8

    func tripLayer() -> TripLayer {
        let trip = UUID()
        let a = StopPin(tripID: trip, stopID: UUID(), coordinate: Self.moab, name: "A", number: 1, day: 0)
        let b = StopPin(tripID: trip, stopID: UUID(), coordinate: Coordinate(latitude: 38.62, longitude: -109.52), name: "B", number: 2, day: 0)
        let c = StopPin(tripID: trip, stopID: UUID(), coordinate: Coordinate(latitude: 37.2, longitude: -112.0), name: "C", number: 1, day: 1)
        let leg0 = LegValue(id: "0", day: 0, path: [a.coordinate, b.coordinate], durationText: "9 min")
        let leg1 = LegValue(id: "1", day: 1, path: [b.coordinate, c.coordinate], durationText: "3 h")
        return TripLayer(tripID: trip, activeDay: 0, stops: [a, b, c], legs: [leg0, leg1])
    }

    @Test func openingATripFitsTheWholeTrip() {
        let s = laidOut()
        s.layers.trip = tripLayer()
        s.tripOpened()
        #expect(s.command?.reason == .tripOpened)
        guard case .fit(let box)? = s.command?.action else { Issue.record("expected a fit"); return }
        for stop in s.layers.trip!.stops { #expect(box.contains(stop.coordinate)) }
    }

    @Test func choosingADayFitsItUnlessItsStopsAreAllVisible() {
        let s = laidOut()
        s.layers.trip = tripLayer()
        s.tripDayChosen(0)   // both day-0 stops are inside the box already
        #expect(s.command == nil)
        s.tripDayChosen(1)
        #expect(s.command?.reason == .tripDayChosen)
    }

    @Test func choosingALegFitsTheLeg() {
        let s = laidOut()
        s.layers.trip = tripLayer()
        s.legChosen("1")
        #expect(s.command?.reason == .legChosen)
        guard case .fit(let box)? = s.command?.action else { Issue.record("expected a fit"); return }
        #expect(box.contains(Coordinate(latitude: 37.2, longitude: -112.0)))
        #expect(s.layers.trip?.selectedLegID == "1")
    }

    // MARK: Rule 9

    @Test func tappingAClusterZoomsToItsMembers() {
        let s = laidOut()
        let m = [MapPinRef(selection: .place(UUID()), coordinate: Self.moab),
                 MapPinRef(selection: .place(UUID()), coordinate: Coordinate(latitude: 38.6, longitude: -109.5))]
        s.clusterTapped(members: m)
        #expect(s.command?.reason == .clusterTapped)
        #expect(s.placesHere == nil)
    }

    @Test func membersWithinThirtyMetresAreListedAndTheCameraStays() {
        let s = laidOut()
        let ids = [UUID(), UUID(), UUID()]
        let m = ids.enumerated().map { i, id in
            MapPinRef(selection: .place(id), coordinate: Coordinate(latitude: 38.5733 + Double(i) * 0.00004, longitude: -109.5498))
        }
        s.clusterTapped(members: m)
        #expect(s.command == nil)
        #expect(s.placesHere?.members.count == 3)
        // Choosing one of them clears the list.
        s.select(.place(ids[0]), from: .panel)
        #expect(s.placesHere == nil)
    }

    // MARK: Rules 10 to 12

    @Test func theLocationButtonCyclesTracking() {
        let s = laidOut()
        s.locationButtonTapped()
        #expect(s.tracking == .follow)
        #expect(s.command?.reason == .locationButton)
        #expect(s.command?.action == .follow(.follow))
        s.locationButtonTapped()
        #expect(s.tracking == (TrackingMode.platformSupportsHeading ? .followWithHeading : .off))
        #expect(TrackingMode.off.next(supportsHeading: false) == .follow)
        #expect(TrackingMode.follow.next(supportsHeading: false) == .off)
        #expect(TrackingMode.off.next(supportsHeading: true) == .follow)
        #expect(TrackingMode.follow.next(supportsHeading: true) == .followWithHeading)
        #expect(TrackingMode.followWithHeading.next(supportsHeading: true) == .off)
    }

    @Test func zoomRotateAndPitchCommands() {
        let s = laidOut()
        s.zoomIn()
        #expect(s.command?.action == .zoom(distanceFactor: 0.5))
        s.zoomOut()
        #expect(s.command?.action == .zoom(distanceFactor: 2))
        s.rotate(to: 40)
        #expect(s.command?.action == .setHeading(40))
        s.resetNorth()
        #expect(s.command?.action == .setHeading(0))
        s.toggle3D()
        #expect(s.command?.action == .setPitch(55))
        s.toggle3D()
        #expect(s.command?.action == .setPitch(0))
        #expect(s.command?.reason == .viewCommand)
    }

    @Test func movePinCentresThePinInTheFramingArea() {
        let s = laidOut()
        let target = coordinate(dx: 120, dy: 200)
        s.movePinStarted(at: target)
        #expect(s.command?.reason == .movePinStarted)
        guard case .setCenter(let centre)? = s.command?.action else { Issue.record("expected a pan"); return }
        let moved = GeoRegion(center: centre, latitudeDelta: Self.region.latitudeDelta, longitudeDelta: Self.region.longitudeDelta)
        let p = MapProjection(region: moved, viewport: Self.viewport)
        let rect = p.framingRect(s.insets.framing)
        let at = p.point(for: target)
        #expect(abs(at.x - rect.midX) < 1 && abs(at.y - rect.midY) < 1)
    }

    // MARK: Rule 13

    @Test func goFramesYouAndTheNextStopAtMostEveryTenSecondsAndOnlyAfterFivePercentOfTheSpan() {
        let s = laidOut()
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        let you = coordinate(dx: 0, dy: 0)
        let next = coordinate(dx: 100, dy: -200)
        s.layers.go = GoLayer(you: you, nextStop: next)
        #expect(s.goPositionChanged(you: you, nextStop: next, now: t0) == false)   // not following yet
        s.goStarted()
        #expect(s.goPositionChanged(you: you, nextStop: next, now: t0))
        #expect(s.command?.reason == .goFollowing)
        let serial = s.command?.serial
        let near = Coordinate(latitude: you.latitude + 0.0005, longitude: you.longitude)
        #expect(s.goPositionChanged(you: near, nextStop: next, now: t0.addingTimeInterval(5)) == false)     // under 10 s
        #expect(s.goPositionChanged(you: near, nextStop: next, now: t0.addingTimeInterval(12)) == false)    // moved far less than 5 %
        #expect(s.command?.serial == serial)
        let moved = Coordinate(latitude: you.latitude + 0.05, longitude: you.longitude)   // about 5.5 km of a 55 km span: 10 %
        #expect(s.goPositionChanged(you: moved, nextStop: next, now: t0.addingTimeInterval(13)))
        #expect(s.command?.serial == (serial ?? 0) + 1)
    }

    @Test func aGestureStopsGoFollowingUntilLocationIsTapped() {
        let s = laidOut()
        s.layers.go = GoLayer(you: Self.moab, nextStop: nil)
        s.goStarted()
        #expect(s.isFollowingGo)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: true))
        #expect(!s.isFollowingGo)
        #expect(s.goPositionChanged(you: Self.moab, nextStop: nil, now: Date()) == false)
        s.locationButtonTapped()
        #expect(s.isFollowingGo)
    }

    // MARK: What never moves the map

    @Test func nothingOnTheNeverMovesListIssuesACommand() {
        let s = laidOut()
        let id = UUID()
        s.layers.results = [pin(id, at: coordinate(dx: 0, dy: -50))]
        s.select(.place(id), from: .panel)
        #expect(s.command == nil)
        // Data arriving: scores, drive times, conditions.
        s.layers.results[0].score = 71
        s.layers.results[0].timeText = "7:24 AM"
        s.layers.results[0].isLowConfidence = true
        // A refresh, a re-sort, a filter chip: the layer is replaced by another order, or a subset.
        s.layers.results = [pin(UUID(), at: coordinate(dx: -80, dy: 100), rank: 1), s.layers.results[0]]
        s.layers.results = [s.layers.results[1]]
        // The Map Modes menu, a modal sheet (nothing the session sees), hover (nothing), the card's day and window (row 14).
        s.mode = .satellite
        s.mode = .driving
        s.satelliteLabels = false
        s.layers.imagery = ImageryChoice(id: "radar", name: "Radar", urlTemplate: "https://example.invalid/{z}/{x}/{y}.png")
        s.layers.lightDirection = LightDirectionLayer(origin: Self.moab, lines: [LightLine(kind: .sunset, bearing: 250, labelText: "x")])
        s.layers.lightDirection = LightDirectionLayer(origin: Self.moab, lines: [LightLine(kind: .sunrise, bearing: 119, labelText: "y")])
        // The viewport, the settled camera, the pitch, the user's own drag with nothing selected.
        s.viewportChanged(MapViewport(width: 420, height: 800))
        s.cameraSettled(CameraChange(region: Self.region, heading: 10, byUser: true))
        s.pitchChanged(30)
        s.trackingChanged(.off)
        s.clearSelection()
        #expect(s.command == nil)
    }

    @Test func draggingTheMapThenAScoreRefreshLeavesTheCameraWhereTheUserPutIt() {
        let s = laidOut()
        let id = UUID()
        s.layers.results = [pin(id, at: Self.moab)]
        s.locationButtonTapped()
        let serial = s.command?.serial
        s.cameraSettled(CameraChange(region: GeoRegion(center: coordinate(dx: 90, dy: 40), latitudeDelta: 0.391, longitudeDelta: 0.25),
                                     heading: 0, byUser: true))
        let region = s.visibleRegion
        s.layers.results[0].score = 12
        #expect(s.command?.serial == serial)
        #expect(s.visibleRegion == region)
    }

    @Test func eachCommandHasANewSerial() {
        let s = laidOut()
        s.zoomIn(); let a = s.command?.serial
        s.zoomIn(); let b = s.command?.serial
        #expect(a != nil && b != nil && a != b)
    }

    // MARK: Selection and lookup

    @Test func aPlaceThatIsAStopOfTheOpenTripResolvesToTheStopsCoordinate() {
        let s = laidOut()
        let place = UUID()
        let trip = UUID()
        let stopCoordinate = Coordinate(latitude: 38.7, longitude: -109.6)
        s.layers.results = [pin(place, at: Self.moab)]
        s.layers.trip = TripLayer(tripID: trip, activeDay: 0, stops: [StopPin(tripID: trip, stopID: UUID(), placeID: place, coordinate: stopCoordinate, name: "S", number: 1, day: 0)])
        #expect(s.coordinate(of: .place(place)) == stopCoordinate)
        #expect(s.coordinate(of: .dropped) == nil)
        s.layers.droppedPin = DroppedPin(coordinate: Self.moab)
        #expect(s.coordinate(of: .dropped) == Self.moab)
        let ref = MapFeatureRef(title: "Park", coordinate: stopCoordinate)
        #expect(s.coordinate(of: .appleFeature(ref)) == stopCoordinate)
    }
}

@Suite struct MapGeometryTests {
    let region = GeoRegion(center: Coordinate(latitude: 38.5733, longitude: -109.5498), latitudeDelta: 0.391, longitudeDelta: 0.25)
    let viewport = MapViewport(width: 400, height: 800)

    @Test func theCentreIsInTheMiddleOfTheView() {
        let p = MapProjection(region: region, viewport: viewport).point(for: region.center)
        #expect(abs(p.x - 200) < 0.01 && abs(p.y - 400) < 0.01)
    }

    @Test func pointAndCoordinateRoundTrip() {
        let projection = MapProjection(region: region, viewport: viewport)
        for (x, y) in [(10.0, 20.0), (390.0, 790.0), (200.0, 5.0)] {
            let c = projection.coordinate(at: CGPoint(x: x, y: y))
            let p = projection.point(for: c)
            #expect(abs(p.x - x) < 0.01 && abs(p.y - y) < 0.01)
        }
    }

    @Test func northIsUpAndEastIsRight() {
        let projection = MapProjection(region: region, viewport: viewport)
        let c = region.center
        #expect(projection.point(for: Coordinate(latitude: c.latitude + 0.1, longitude: c.longitude)).y < 400)
        #expect(projection.point(for: Coordinate(latitude: c.latitude, longitude: c.longitude + 0.05)).x > 200)
    }

    @Test func aPinInsideNeedsNoPan() {
        let projection = MapProjection(region: region, viewport: viewport)
        let rect = projection.framingRect(MapEdgeInsets(top: 60, leading: 16, bottom: 300, trailing: 70))
        #expect(projection.centerAfterSmallestPan(revealing: region.center, footprint: .zero, in: rect) == nil)
    }

    @Test func aFootprintLargerThanTheRectIsCentred() {
        let projection = MapProjection(region: region, viewport: viewport)
        let rect = CGRect(x: 100, y: 100, width: 50, height: 50)
        let centre = projection.centerAfterSmallestPan(revealing: region.center, footprint: MapEdgeInsets(top: 100, leading: 100, bottom: 100, trailing: 100), in: rect)
        #expect(centre != nil)
    }

    @Test func spanMetersOfASquareOfSides() {
        let r = GeoRegion.square(around: region.center, meters: 20_000)
        #expect(abs(r.spanMeters - 20_000) < 1)
    }

    @Test func theMidpointOfAnOutAndBackPathIsHalfwayByDistance() throws {
        let a = Coordinate(latitude: 38, longitude: -109)
        let b = Coordinate(latitude: 38, longitude: -108)
        let c = Coordinate(latitude: 38.5, longitude: -108)
        let mid = try #require(PathGeometry.midpoint(of: [a, b, c]))
        let total = a.distance(to: b) + b.distance(to: c)
        let toMid = a.distance(to: mid.coordinate)
        #expect(abs(toMid - total / 2) < total * 0.01)
        let lone = PathGeometry.midpoint(of: [a])
        #expect(lone == nil)
    }

    @Test func destinationIsTheRightDistanceAndBearing() {
        let a = Coordinate(latitude: 38.5733, longitude: -109.5498)
        let d = PathGeometry.destination(from: a, bearing: 119, meters: 10_000)
        #expect(abs(a.distance(to: d) - 10_000) < 5)
        #expect(abs(a.bearing(to: d) - 119) < 0.1)
    }
}
