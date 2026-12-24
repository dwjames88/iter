import CoreGraphics
import Foundation
import IterModel
import Testing
@testable import IterFeatures

/// A stop chosen in the panel at the same time as its trip opens, as on a launch with a stop's card open (`-IterOpenStop`), is revealed by
/// the trip's own fit, which holds that stop: it must not be revealed a second time, by a zoom or a centre that is worked out on the
/// camera the map has not yet left and that replaces or follows the fit (DESIGN.md 3.6 rule 3: "pan until it is inside", and "a framing on its
/// way is never replaced by this pan", R10-6). The camera of the trip with the card open was MapKit's default one, continental, in the pictures
/// of the stop's card at the large detent (`trip-stop3.png`, `key-stop-montana-light.png`).
@MainActor
@Suite struct MapSessionStopCardTests {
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

    func firstLayout(_ s: MapSession) {
        s.viewportChanged(Self.viewport)
        s.cameraSettled(CameraChange(region: Self.firstRegion, heading: 0, byUser: true))
    }

    func declareInsets(_ s: MapSession, _ framing: MapEdgeInsets = Self.framing) {
        s.setInsets(MapInsets(mark: .zero, framing: framing))
    }

    /// What the shell does on a launch with the card open: the trip's layers arrive and it opens, and the stop the panel has open is selected.
    func openTripAndStop(_ s: MapSession) -> StopPin {
        let layer = trip()
        let stop = layer.stops[1]
        s.layers.trip = layer
        s.tripOpened()
        s.select(.stop(tripID: layer.tripID, stopID: stop.stopID), from: .panel)
        return stop
    }

    @Test func aStopChosenAfterTheTripOpenedAndBeforeTheMapIsReadyLeavesTheTripsFitAlone() throws {
        let s = MapSession()
        let stop = openTripAndStop(s)
        #expect(s.selection == .stop(tripID: stop.tripID, stopID: stop.stopID))
        firstLayout(s)
        declareInsets(s)
        // The batch the host runs, in order: a fit, then a centre on the stop, ran back to back; the second animated change of the camera
        // takes the first one's place (the default zoom, centred on the stop) and, run flat, leaves the trip off its framing.
        #expect(s.releasedCommands.map(\.reason) == [.tripOpened], "released \(s.releasedCommands.map(\.reason))")
        let fit = try #require(s.command)
        #expect(fit.reason == .tripOpened && fit.isFit)
        // The framing is kept: it is applied again to the area the sheet leaves when that changes, and the selected stop is shown by it.
        s.framingSettleInterval = .zero
        declareInsets(s, Self.moved)
        let again = try #require(s.command)
        #expect(again.reason == .tripOpened && again.serial > fit.serial, "the area changed: the framing is applied again, not a pan: \(again)")
    }

    @Test func aStopChosenAfterTheTripOpenedOnAReadyMapDoesNotReplaceTheFitWithAZoomToTheStop() throws {
        let s = MapSession()
        firstLayout(s)
        declareInsets(s)
        let stop = openTripAndStop(s)
        // The map has not moved yet: its camera is still the default one, 2,600 km across, which made the stop "far" and sent a zoom to 20 km
        // that took the trip fit's place before the host ran either.
        let command = try #require(s.command)
        #expect(command.reason == .tripOpened && command.isFit, "the command is \(command.reason): the trip's fit stays")
        #expect(s.releasedCommands.map(\.reason) == [.tripOpened])
        #expect(s.selection == .stop(tripID: stop.tripID, stopID: stop.stopID))
    }

    @Test func aStopChosenBeforeTheTripOpensIsStillOnlyOneFit() {
        let s = MapSession()
        let layer = trip()
        let stop = layer.stops[1]
        s.layers.trip = layer
        s.select(.stop(tripID: layer.tripID, stopID: stop.stopID), from: .panel)   // the row first: a centre is held
        s.tripOpened()                                                              // the trip's fit after it replaces what a centre set
        firstLayout(s)
        declareInsets(s)
        #expect(s.releasedCommands.map(\.reason) == [.tripOpened])
    }

    @Test func onceTheFitHasSettledARowChosenOutsideTheAreaIsPannedToAsBefore() throws {
        let s = MapSession()
        firstLayout(s)
        declareInsets(s)
        _ = openTripAndStop(s)
        let fit = try #require(s.command)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false, commandSerial: fit.serial))
        // A result 0.2 degrees north of the middle: outside the framing area. Nothing frames it now, so rule 3's pan is the move.
        let far = ResultPin(placeID: UUID(), coordinate: Coordinate(latitude: Self.moab.latitude + 0.2, longitude: Self.moab.longitude), name: "P", rank: 1,
                            score: 50, window: .goldenEvening)
        s.layers.results = [far]
        s.select(.place(far.placeID), from: .panel)
        let command = try #require(s.command)
        #expect(command.reason == .rowChosen && command.serial > fit.serial, "\(command)")
    }

    @Test func aPinThatIsNotInTheHeldFitIsStillRevealedOnceTheMapIsReady() throws {
        let s = MapSession()
        let layer = trip()
        s.layers.trip = layer
        s.tripOpened()
        let other = ResultPin(placeID: UUID(), coordinate: Coordinate(latitude: 40.0, longitude: -108.0), name: "P", rank: 1, score: 50, window: .goldenEvening)
        s.layers.results = [other]
        s.select(.place(other.placeID), from: .panel)
        firstLayout(s)
        declareInsets(s)
        #expect(s.releasedCommands.map(\.reason).contains(.rowChosen), "a pin the trip's fit does not hold keeps its own reveal: \(s.releasedCommands.map(\.reason))")
    }
}
