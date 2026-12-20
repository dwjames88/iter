import CoreGraphics
import Foundation
import IterModel
import Testing
@testable import IterFeatures

/// F3 and F6 of the map's follow-up: "visible" means the whole picture inside the framing area with 8 pt to spare (3.6 rules 2 to 7),
/// the fits keep that room free, and a command sent before the map can run it is held and then sent.
@MainActor
@Suite struct MapSessionFramingTests {
    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)
    static let region = GeoRegion(center: moab, latitudeDelta: 0.391, longitudeDelta: 0.25)
    static let viewport = MapViewport(width: 400, height: 800)
    /// The sheet at its small detent under the map, the status bar over it, and the control column on the right: the framing area is
    /// x 16 to 330 and y 60 to 500.
    static let framing = MapEdgeInsets(top: 60, leading: 16, bottom: 300, trailing: 70)

    func laidOut() -> MapSession {
        let s = MapSession()
        s.viewportChanged(Self.viewport)
        s.setInsets(MapInsets(mark: MapEdgeInsets(bottom: 104), framing: Self.framing))
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false))
        return s
    }

    /// The coordinate `x`, `y` points from the view's top-leading corner.
    func at(_ x: Double, _ y: Double) -> Coordinate {
        MapProjection(region: Self.region, viewport: Self.viewport).coordinate(at: CGPoint(x: x, y: y))
    }

    func result(_ c: Coordinate, rank: Int = 1) -> ResultPin {
        ResultPin(placeID: UUID(), coordinate: c, name: "P", rank: rank, score: 50, window: .goldenEvening)
    }

    // MARK: F3: a coordinate on screen is not a pin on screen

    @Test func aResultWhoseCoordinateIsInsideButWhosePlateCrossesTheEdgeIsNotVisible() {
        let s = laidOut()
        // The left edge of the framing area is x = 16; a plate reaches 36 to the left of its coordinate, and 8 must be spare.
        s.layers.results = [result(at(16 + 30, 200)), result(at(200, 200), rank: 2)]
        s.searchSubmitted()
        #expect(s.command?.reason == .searchSubmitted, "the plate at the edge was taken for visible")
        #expect(s.command?.pictureMargin == MapPicture.withSpare(MapPicture.result), "the fit keeps the pictures' room free")
        // 36 + 8 inside the edge it is visible.
        let s2 = laidOut()
        s2.layers.results = [result(at(16 + 44 + 1, 200)), result(at(200, 200), rank: 2)]
        s2.searchSubmitted()
        #expect(s2.command == nil)
    }

    @Test func aResultUnderTheSheetsInsetIsNotVisibleUntilItsWholePlateIsAbove() {
        let s = laidOut()
        let bottom = 800.0 - Self.framing.bottom   // 500
        // The plate's anchor is its bottom, 18 with the halo (the cluster capsule it may be in is centred on the coordinate).
        s.layers.results = [result(at(200, bottom - 10)), result(at(210, 150), rank: 2)]
        s.searchSubmitted()
        #expect(s.command?.reason == .searchSubmitted)
        let s2 = laidOut()
        s2.layers.results = [result(at(200, bottom - 18 - 8 - 1)), result(at(210, 150), rank: 2)]
        s2.searchSubmitted()
        #expect(s2.command == nil)
    }

    @Test func aResultUnderTheControlClusterIsNotVisible() {
        let s = laidOut()
        let right = 400.0 - Self.framing.trailing   // 330: the control column's edge is in the framing inset
        s.layers.results = [result(at(right - 20, 200)), result(at(200, 150), rank: 2)]
        s.searchSubmitted()
        #expect(s.command?.reason == .searchSubmitted)
        let s2 = laidOut()
        s2.layers.results = [result(at(right - 36 - 8 - 1, 200)), result(at(200, 150), rank: 2)]
        s2.searchSubmitted()
        #expect(s2.command == nil)
    }

    @Test func theTopAndTheTailAreNotTheSameDistance() {
        // A plate reaches 38 above its coordinate and 18 below: a result 30 below the top edge is cut, one 30 above the bottom is not.
        let top = laidOut()
        top.layers.results = [result(at(200, 60 + 30)), result(at(210, 300), rank: 2)]
        top.searchSubmitted()
        #expect(top.command != nil)
        let bottom = laidOut()
        bottom.layers.results = [result(at(200, 500 - 30)), result(at(210, 300), rank: 2)]
        bottom.searchSubmitted()
        #expect(bottom.command == nil)
    }

    @Test func aSelectedPinMustBeInsideWithTheRoomToSpare() {
        let s = laidOut()
        let id = UUID()
        // The selected footprint's trailing room is 80: 8 more makes 88, so a pin 85 from the framing's right edge is panned.
        s.layers.results = [ResultPin(placeID: id, coordinate: at(330 - 85, 250), name: "P", rank: 1, score: 50, window: .goldenEvening)]
        s.select(.place(id), from: .map)
        #expect(s.command?.reason == .pinTapped)
        let s2 = laidOut()
        s2.layers.results = [ResultPin(placeID: id, coordinate: at(330 - 89, 250), name: "P", rank: 1, score: 50, window: .goldenEvening)]
        s2.select(.place(id), from: .map)
        #expect(s2.command == nil)
    }

    @Test func choosingADayRefitsWhenAStopsPictureIsCutEvenIfItsCoordinateIsVisible() {
        let s = laidOut()
        let trip = UUID()
        // A stop 20 inside the right edge of the framing area: its picture (a cluster capsule is 46 each side) crosses the edge.
        let a = StopPin(tripID: trip, stopID: UUID(), coordinate: at(330 - 20, 200), name: "A", number: 1, day: 0)
        let b = StopPin(tripID: trip, stopID: UUID(), coordinate: at(100, 300), name: "B", number: 2, day: 0)
        s.layers.trip = TripLayer(tripID: trip, activeDay: 0, stops: [a, b], legs: [LegValue(id: "0", day: 0, path: [a.coordinate, b.coordinate], durationText: "9 min")])
        s.tripDayChosen(0)
        #expect(s.command?.reason == .tripDayChosen)
        #expect(s.command?.pictureMargin == MapPicture.withSpare(MapPicture.stop))
        let inside = laidOut()
        inside.layers.trip = TripLayer(tripID: trip, activeDay: 0, stops: [
            StopPin(tripID: trip, stopID: UUID(), coordinate: at(330 - 55, 200), name: "A", number: 1, day: 0), b])
        inside.tripDayChosen(0)
        #expect(inside.command == nil)
    }

    // MARK: Rule 6: opening a trip frames every stop's picture

    @Test func openingATripAsksTheHostForRoomForEveryStopsPicture() throws {
        let s = laidOut()
        let trip = UUID()
        let stops = [StopPin(tripID: trip, stopID: UUID(), coordinate: Self.moab, name: "A", number: 1, day: 0),
                     StopPin(tripID: trip, stopID: UUID(), coordinate: Coordinate(latitude: 38.62, longitude: -109.52), name: "B", number: 2, day: 0)]
        s.layers.trip = TripLayer(tripID: trip, activeDay: 0, stops: stops)
        s.tripOpened()
        let command = try #require(s.command)
        #expect(command.reason == .tripOpened)
        // The host's edge padding is the framing insets plus this: the stops' pictures plus the room to spare, on every side.
        #expect(command.pictureMargin == MapEdgeInsets(top: 28, leading: 54, bottom: 28, trailing: 54))
    }

    // MARK: F6: a command waits for a map that can run it

    func trip() -> TripLayer {
        let id = UUID()
        let a = StopPin(tripID: id, stopID: UUID(), coordinate: Self.moab, name: "A", number: 1, day: 0)
        let b = StopPin(tripID: id, stopID: UUID(), coordinate: Coordinate(latitude: 38.62, longitude: -109.52), name: "B", number: 2, day: 0)
        return TripLayer(tripID: id, activeDay: 0, stops: [a, b], legs: [LegValue(id: "0", day: 0, path: [a.coordinate, b.coordinate], durationText: "9 min")])
    }

    @Test func aFitSentBeforeTheFirstLayoutLandsAfterIt() throws {
        let s = MapSession()
        s.layers.trip = trip()
        s.tripOpened()
        #expect(s.command == nil && s.releasedCommands.isEmpty && !s.isMapReady, "nothing can run before the map has a size")
        s.viewportChanged(Self.viewport)
        #expect(s.command == nil, "a size is not enough: the insets decide where the trip is framed")
        s.setInsets(MapInsets(mark: .zero, framing: Self.framing))
        #expect(s.isMapReady)
        let command = try #require(s.command)
        #expect(command.reason == .tripOpened)
        guard case .fit(let box) = command.action else { Issue.record("expected a fit"); return }
        for stop in s.layers.trip!.stops { #expect(box.contains(stop.coordinate)) }
        #expect(s.releasedCommands == [command])
    }

    @Test func theInsetsFirstAndThenTheSizeAlsoReleases() throws {
        let s = MapSession()
        s.layers.trip = trip()
        s.tripOpened()
        s.setInsets(MapInsets(mark: .zero, framing: Self.framing))
        #expect(s.command == nil)
        s.viewportChanged(Self.viewport)
        #expect(s.command?.reason == .tripOpened)
    }

    @Test func noInsetsAtAllIsDeclaredWithZeroInsets() {
        // A map with nothing over it still says so: `setInsets(.zero)` is the declaration, and it releases.
        let s = MapSession()
        s.firstLaunch(storedRegion: Self.region, userLocation: nil)
        s.viewportChanged(Self.viewport)
        #expect(s.command == nil)
        s.setInsets(.zero)
        #expect(s.command?.reason == .firstLaunch)
    }

    @Test func aSecondCommandOfTheSameReasonSentMeanwhileReplacesTheFirst() throws {
        let s = MapSession()
        let first = trip()
        s.layers.trip = first
        s.tripOpened()
        var second = trip()
        second.stops[1].coordinate = Coordinate(latitude: 38.9, longitude: -109.2)
        s.layers.trip = second
        s.tripOpened()
        s.viewportChanged(Self.viewport)
        s.setInsets(MapInsets(mark: .zero, framing: Self.framing))
        #expect(s.releasedCommands.count == 1, "the first was replaced, not run as well")
        guard case .fit(let box)? = s.command?.action else { Issue.record("expected a fit"); return }
        #expect(box.contains(Coordinate(latitude: 38.9, longitude: -109.2)), "it is the second command that runs")
    }

    @Test func zoomsSentMeanwhileCollapseToTheLatest() {
        let s = MapSession()
        s.zoomIn()
        s.zoomOut()
        s.viewportChanged(Self.viewport)
        s.setInsets(.zero)
        #expect(s.releasedCommands.map(\.action) == [.zoom(distanceFactor: 2)])
    }

    @Test func commandsOfDifferentReasonsAreReleasedInOrderAndAWholeCameraCommandUndoesTheEarlierOnes() {
        let s = MapSession()
        s.firstLaunch(storedRegion: Self.region, userLocation: nil)   // a whole camera
        s.zoomIn()                                                    // relative to a camera a later fit replaces
        s.layers.trip = trip()
        s.tripOpened()                                                // a whole camera
        s.rotate(to: 90)                                              // relative: kept, after the fit
        s.viewportChanged(Self.viewport)
        s.setInsets(.zero)
        #expect(s.releasedCommands.map(\.reason) == [.tripOpened, .viewCommand])
        #expect(s.releasedCommands.map(\.serial) == s.releasedCommands.map(\.serial).sorted())
        #expect(s.command == s.releasedCommands.last)
    }

    @Test func onceTheMapIsReadyACommandGoesStraightOut() {
        let s = laidOut()
        s.zoomIn()
        #expect(s.command?.action == .zoom(distanceFactor: 0.5))
        #expect(s.releasedCommands == [s.command!])
    }
}
