import CoreGraphics
import Foundation
import IterModel
import Testing
@testable import IterFeatures

/// A fit is on its way from the moment it is sent until the map settles ON IT: on the serial of that very command (`CameraChange.commandSerial`),
/// not on any settle (REVIEW-5 R5-M1, found again on the Mac: the stop card at the default window size, 1280 by 820). At launch the inspector's
/// first width is wide, so the first fit's room is narrower than any picture; the host cannot solve it and moves nothing; the map's own layout
/// settles meanwhile, with no command's serial, and the session took that for the fit's settle: a framing that was never applied was "settled", so
/// when the inspector took its real width the selected stop was only panned (rule 5) and the trip was never framed (DESIGN 3.6 rules 5 and 6, R10-6).
@MainActor
@Suite struct MapSessionOnItsWayTests {
    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)
    static let region = GeoRegion(center: moab, latitudeDelta: 0.391, longitudeDelta: 0.25)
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

    /// A ready map with its trip opened and a stop of it selected from the panel: the fit has been sent (`command`) and the host has not run it.
    func opened(selecting: Bool = true) -> (session: MapSession, fit: CameraCommand, stop: StopPin) {
        let s = MapSession()
        s.framingSettleInterval = .zero
        s.viewportChanged(Self.viewport)
        s.cameraSettled(CameraChange(region: Self.firstRegion, heading: 0, byUser: true))
        s.setInsets(MapInsets(mark: .zero, framing: Self.framing))
        let layer = trip()
        s.layers.trip = layer
        s.tripOpened()
        if selecting { s.select(.stop(tripID: layer.tripID, stopID: layer.stops[1].stopID), from: .panel) }
        return (s, s.command!, layer.stops[1])
    }

    @Test func aSettleThatIsNotTheFitsLeavesTheFitOnItsWayAndAnAreaChangeAppliesItAgain() throws {
        let (s, fit, stop) = opened()
        #expect(fit.reason == .tripOpened && fit.isFit && s.framingIsComing(showing: stop.coordinate))
        // The map settles on a layout of its own (no command's serial): the host moved nothing for the fit.
        s.cameraSettled(CameraChange(region: Self.firstRegion, heading: 0, byUser: false))
        #expect(s.framingIsComing(showing: stop.coordinate), "the fit has not settled: its serial has not come back")
        s.setInsets(MapInsets(mark: .zero, framing: Self.moved))
        let again = try #require(s.command)
        #expect(again.reason == .tripOpened && again.isFit && again.serial > fit.serial,
                "the area changed: the trip's framing is applied again, and not a rule 5 pan on a camera it never left: \(again)")
    }

    @Test func onceTheFitHasSettledOnItsOwnSerialItIsNoLongerOnItsWayAndAPinIsPannedToAsBefore() throws {
        let (s, fit, stop) = opened()
        #expect(s.framingIsComing(showing: stop.coordinate))
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false, commandSerial: fit.serial))
        #expect(!s.framingIsComing(showing: stop.coordinate), "settled on its own serial: the camera is the one it left")
        // With the stop selected, a change of the area is rule 5: a pan to uncover it, never a new fit (DESIGN 3.6).
        s.setInsets(MapInsets(mark: .zero, framing: MapEdgeInsets(top: 60, leading: 16, bottom: 640, trailing: 70)))
        let pan = try #require(s.command)
        #expect(pan.reason == .panelChanged && !pan.isFit, "rule 5, as before: \(pan)")
    }

    @Test func aLaterFitIsOnItsWayInItsTurnUntilItToSettles() {
        let (s, fit, stop) = opened(selecting: false)
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false, commandSerial: fit.serial))
        s.setInsets(MapInsets(mark: .zero, framing: Self.moved))   // nothing is selected: the framing is applied to the new area
        let next = s.command!
        #expect(next.isFit && next.serial > fit.serial, "\(next)")
        #expect(s.framingIsComing(showing: stop.coordinate))
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false, commandSerial: next.serial))
        #expect(!s.framingIsComing(showing: stop.coordinate))
    }

    @Test func aSettleOfAnEarlierCommandDoesNotSettleALaterFit() {
        let (s, fit, stop) = opened()
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false, commandSerial: fit.serial - 1))
        #expect(s.framingIsComing(showing: stop.coordinate), "the settle was of an older command")
    }
}
