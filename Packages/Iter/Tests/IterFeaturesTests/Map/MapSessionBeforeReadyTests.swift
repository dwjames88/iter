import CoreGraphics
import Foundation
import IterModel
import Testing
@testable import IterFeatures

/// The shells no longer wait for the map before they change what it shows: the models change in their own order, and the session holds
/// what needs a map until it has a size and its insets. Whatever order a caller uses, the first thing the session runs once both exist is
/// the newest held framing, with the state the held commands set (Go's following, the framing it keeps) still intact.
@MainActor
@Suite struct MapSessionBeforeReadyTests {
    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)
    static let region = GeoRegion(center: moab, latitudeDelta: 0.391, longitudeDelta: 0.25)
    /// The map's first camera, before anything frames it: the whole of the United States, as the system draws an unframed map.
    static let firstRegion = GeoRegion(center: Coordinate(latitude: 45.9, longitude: -95.8), latitudeDelta: 62, longitudeDelta: 61)
    static let viewport = MapViewport(width: 400, height: 800)
    static let framing = MapEdgeInsets(top: 60, leading: 16, bottom: 300, trailing: 70)
    static let moved = MapEdgeInsets(top: 60, leading: 16, bottom: 150, trailing: 70)

    func trip() -> TripLayer {
        let id = UUID()
        let a = StopPin(tripID: id, stopID: UUID(), coordinate: Self.moab, name: "A", number: 1, day: 0)
        let b = StopPin(tripID: id, stopID: UUID(), coordinate: Coordinate(latitude: 38.62, longitude: -109.52), name: "B", number: 2, day: 0)
        return TripLayer(tripID: id, activeDay: 0, stops: [a, b], legs: [LegValue(id: "0", day: 0, path: [a.coordinate, b.coordinate], durationText: "9 min")])
    }

    /// The map's own first layout: it settles on its default camera, and nothing but the layout moved it.
    func firstLayout(_ s: MapSession) {
        s.viewportChanged(Self.viewport)
        s.cameraSettled(CameraChange(region: Self.firstRegion, heading: 0, byUser: true))
    }

    func declareInsets(_ s: MapSession, _ framing: MapEdgeInsets = Self.framing) {
        s.setInsets(MapInsets(mark: .zero, framing: framing))
    }

    /// What the shells do when Go starts at launch (`Shell2Map`): the layers arrive, the next stop is selected from the panel, Go starts and
    /// the first frame of you and the stop is asked for, all before the map has a size.
    func goStarted(_ s: MapSession) -> StopPin {
        let layer = trip()
        let stop = layer.stops[0]
        s.layers.trip = layer
        s.layers.go = GoLayer(you: Coordinate(latitude: 38.4, longitude: -109.9), nextStop: stop.coordinate)
        s.select(.stop(tripID: layer.tripID, stopID: stop.stopID), from: .panel)
        s.goStarted()
        #expect(s.goPositionChanged(you: s.layers.go!.you!, nextStop: stop.coordinate, now: Date(timeIntervalSinceReferenceDate: 1000)))
        return stop
    }

    // MARK: Go

    @Test func goSelectedStartedAndFramedBeforeTheMapIsReadyRunsItsFitAfterTheFirstLayoutAndTheInsets() throws {
        let s = MapSession()
        _ = goStarted(s)
        #expect(s.command == nil && s.releasedCommands.isEmpty, "nothing runs before the map has a size and its insets")
        firstLayout(s)
        #expect(s.isFollowingGo, "the map's own first layout is not a gesture")
        declareInsets(s)
        let command = try #require(s.command)
        #expect(command.reason == .goFollowing, "the newest held framing runs: \(command)")
        guard case .fit = command.action else { Issue.record("expected the Go fit: \(command.action)"); return }
        #expect(s.releasedCommands == [command], "and no pan for the selected stop runs, before it or after it")
        #expect(s.isFollowingGo)
        s.tripOpened()
        #expect(s.command?.serial == command.serial + 1, "no pan was even issued in between: the held framing frames the selected stop")
    }

    @Test func goKeepsFollowingAfterTheFirstLayoutWhateverOrderTheSizeAndInsetsArrive() throws {
        let s = MapSession()
        _ = goStarted(s)
        declareInsets(s)
        #expect(s.command == nil, "the insets alone are not a ready map")
        firstLayout(s)
        #expect(s.command?.reason == .goFollowing && s.isFollowingGo)
    }

    @Test func aSecondInsetChangeWhileTheGoFitIsOnItsWayAppliesTheFramingAgainAndDoesNotPanAroundIt() throws {
        // The phone gives its insets twice within milliseconds (the sheet's frame settles); the host has not run the fit yet, so the
        // session's camera is still the map's default one, and a pan worked out on it would run in the fit's place.
        let s = MapSession()
        s.framingSettleInterval = .zero
        _ = goStarted(s)
        firstLayout(s)
        declareInsets(s)
        let first = try #require(s.command)
        #expect(first.reason == .goFollowing)
        declareInsets(s, Self.moved)
        #expect(s.command?.reason == .goFollowing && (s.command?.serial ?? 0) > first.serial, "the framing is applied to the new area: \(String(describing: s.command))")
        #expect(s.isFollowingGo)
    }

    @Test func onceTheMapHasSettledOnTheFramingAnInsetChangeRevealsASelectedStopAgain() throws {
        let s = MapSession()
        s.framingSettleInterval = .zero
        _ = goStarted(s)
        firstLayout(s)
        declareInsets(s)
        let fit = try #require(s.command)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false, commandSerial: fit.serial))
        let stop = try #require(s.layers.trip?.stops.first)
        let projection = try #require(s.projection)
        let point = projection.point(for: stop.coordinate)
        // The sheet rises over the stop: the new framing area is to the right of it.
        declareInsets(s, MapEdgeInsets(top: 60, leading: Double(point.x) + 80, bottom: 100, trailing: 20))
        #expect(s.command?.reason == .panelChanged, "rule 5 is back: \(String(describing: s.command))")
    }

    @Test func aRealGestureAfterTheMapIsReadyStillEndsGoFollowing() {
        let s = MapSession()
        _ = goStarted(s)
        firstLayout(s)
        declareInsets(s)
        #expect(s.isFollowingGo)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: true))
        #expect(!s.isFollowingGo, "a drag is the user's")
    }

    // MARK: The other framings

    @Test func aTripOpenedBeforeTheMapIsReadyRunsItsFitAndKeepsFramingAfterTheFirstLayout() throws {
        let s = MapSession()
        s.framingSettleInterval = .zero
        s.layers.trip = trip()
        s.tripOpened()
        firstLayout(s)
        declareInsets(s)
        #expect(s.command?.reason == .tripOpened && s.releasedCommands.count == 1)
        // The framing it set is intact: a later change of the framing area applies it again, until the user moves the map.
        let first = try #require(s.command?.serial)
        declareInsets(s, Self.moved)
        #expect(s.command?.reason == .tripOpened && (s.command?.serial ?? 0) > first, "the framing follows the free map")
    }

    @Test func resultsSubmittedBeforeTheMapIsReadyRunTheirFitAfterTheFirstLayout() throws {
        let s = MapSession()
        s.framingSettleInterval = .zero
        let far = Coordinate(latitude: 39.4, longitude: -109.5)
        s.layers.results = [
            ResultPin(placeID: UUID(), coordinate: Self.moab, name: "P", rank: 1, score: 50, window: .goldenEvening),
            ResultPin(placeID: UUID(), coordinate: far, name: "Q", rank: 2, score: 50, window: .goldenEvening),
        ]
        s.searchSubmitted(search: 1)
        firstLayout(s)
        declareInsets(s)
        #expect(s.command?.reason == .searchSubmitted && s.releasedCommands.count == 1)
        let first = try #require(s.command?.serial)
        declareInsets(s, Self.moved)
        #expect(s.command?.reason == .searchSubmitted && (s.command?.serial ?? 0) > first, "the framing follows the free map")
    }

    @Test func aSelectedStopWithNothingFramedIsStillRevealedWhenTheInsetsArrive() throws {
        let s = MapSession()
        let layer = trip()
        s.layers.trip = layer
        s.select(.stop(tripID: layer.tripID, stopID: layer.stops[0].stopID), from: .panel)
        firstLayout(s)
        declareInsets(s)
        #expect(s.command != nil, "no framing was held, so the stop's own pan runs")
        #expect(s.command?.reason == .rowChosen || s.command?.reason == .panelChanged)
    }

    // MARK: Rule 5 on a framed camera

    @Test func anInsetChangeOnAFramedCameraWithASelectedPinStillRevealsIt() throws {
        let s = MapSession()
        let id = UUID()
        s.viewportChanged(Self.viewport)
        declareInsets(s)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false))
        let projection = try #require(s.projection)
        // A pin inside the framing area now (x 16 to 330, y 60 to 500), and under the sheet once the area shrinks to y 60 to 380.
        let pin = projection.coordinate(at: CGPoint(x: 170, y: 440))
        s.layers.results = [ResultPin(placeID: id, coordinate: pin, name: "P", rank: 1, score: 50, window: .goldenEvening)]
        s.select(.place(id), from: .map)
        #expect(s.command == nil, "it is inside the framing area")
        declareInsets(s, MapEdgeInsets(top: 60, leading: 16, bottom: 420, trailing: 70))
        #expect(s.command?.reason == .panelChanged, "the sheet rose over it: the smallest pan uncovers it")
    }
}
