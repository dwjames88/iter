import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

#if os(macOS)   // Mac only: the suite stages the Mac window's first launch pass, "the Mac's stop card at its default window size (1280 by 820)" with the inspector's first width (`macInsets`), so on the iPhone its set-up (a room 40 wide) does not exist.

/// The Mac's stop card at its default window size (1280 by 820): the map showed all of North America with the trip's pins crowded in a corner
/// (the candidate's `04-stop-card-lodge-1280x820.png`); at 1440 by 900 it was right. The camera trace of the launch (`iter-camera`):
/// the first measure of the window has the inspector 720 wide (the SwiftUI inspector's first pass), so the framing area is 200 pt across and
/// the fit's room 120, narrower than the trip's three pictures (122.8). No zoom fits it, the solver fell back to the coarsest zoom it tried
/// (the whole world), the map settled on that as the fit's own settle, and when the inspector took its real width (440) the selected stop was
/// only panned (rule 5). At 1440 the first room was wide enough, so the same race was harmless. The stop's card and the trip's fit were never
/// the problem: a fit nothing can solve must move nothing and stay on its way.
@MainActor
@Suite(.serialized) struct CameraMacLaunchHostTests {
    typealias Host = CameraFramingHostTests.Host
    let base = CameraFramingHostTests()
    let window = CGSize(width: 1280, height: 820)

    /// The first pass of the window: the inspector as wide as the map would let it, leaving a framing area of 120 pt, the least that counts as
    /// usable, and a room of 40.
    func firstPass() -> MapInsets { base.macInsets(inspector: window.width - 296 - 64 - MapSession.minimumFramingExtent) }
    func settledPass() -> MapInsets { base.macInsets(inspector: 440) }

    func spanKm(_ h: Host) -> Double { h.metersPerPoint * Double(h.controller.mapView.bounds.width) / 1000 }

    @Test func aFitNoZoomCanSolveInItsRoomMovesNothing() {
        let h = Host(size: window, insets: firstPass(), systemSafeArea: .zero)
        defer { h.close() }
        #expect(h.session.isFramingAreaUsable && h.room.width <= 40.01, "setup: the area counts as usable and its room is 40 wide: \(h.room)")
        let before = (centre: h.controller.mapView.centerCoordinate, span: spanKm(h))
        h.session.layers.trip = base.appTrip()
        h.session.tripOpened()
        h.run()
        let after = (centre: h.controller.mapView.centerCoordinate, span: spanKm(h))
        print("camera-mac: a fit with a room 40 wide: span \(Int(before.span)) -> \(Int(after.span)) km")
        #expect(abs(after.span / before.span - 1) < 0.01, "no zoom fits the room, so the camera is where it was: \(Int(before.span)) -> \(Int(after.span)) km across")
        #expect(abs(after.centre.latitude - before.centre.latitude) < 1e-6 && abs(after.centre.longitude - before.centre.longitude) < 1e-6)
    }

    @Test func theLaunchWithAStopsCardOpenFramesTheTripWhenTheInspectorTakesItsWidth() {
        let h = Host(size: window, insets: firstPass(), systemSafeArea: .zero)
        defer { h.close() }
        let trip = base.appTrip()
        let stop = trip.stops[min(2, trip.stops.count - 1)]
        h.session.layers.trip = trip
        h.session.tripOpened()
        h.session.select(stop.selection, from: .panel)
        h.run()
        h.setInsets(settledPass())
        h.run()
        let extent = trip.stops.flatMap { a in trip.stops.map { a.coordinate.distance(to: $0.coordinate) } }.max().map { $0 / 1000 } ?? 0
        print("camera-mac: after the inspector settled: spans \(Int(spanKm(h))) km across for a trip \(Int(extent)) km across; last command \(String(describing: h.session.command?.reason))")
        #expect(spanKm(h) < 8 * extent, "the map is regional, not the continent: \(Int(spanKm(h))) km across for a trip \(Int(extent)) km across")
        base.expectFramed(h, h.pictures(h.isStop), "the trip, after the inspector took its width", fit: h.fitInForce)
    }

    /// At 1440 the inspector's first width leaves a room of 280, which the trip fits: the first fit is solved and settles, and the inspector's
    /// real width is then only a change of the area with a stop selected, which is rule 5, a pan: the zoom stays and the stop stays in sight.
    @Test func theSameLaunchAtTheLargerWindowIsRegionalAndKeepsTheStopInSight() {
        let size = CGSize(width: 1440, height: 900)
        let h = Host(size: size, insets: base.macInsets(inspector: 720), systemSafeArea: .zero)   // the inspector's first width, as the trace has it
        defer { h.close() }
        let trip = base.appTrip()
        let stop = trip.stops[min(2, trip.stops.count - 1)]
        h.session.layers.trip = trip
        h.session.tripOpened()
        h.session.select(stop.selection, from: .panel)
        h.run()
        h.setInsets(settledPass())
        h.run()
        let extent = trip.stops.flatMap { a in trip.stops.map { a.coordinate.distance(to: $0.coordinate) } }.max().map { $0 / 1000 } ?? 0
        #expect(spanKm(h) < 8 * extent, "regional: \(Int(spanKm(h))) km across for a trip \(Int(extent)) km across")
        let area = h.area.insetBy(dx: -0.75, dy: -0.75)
        #expect(area.contains(h.pictures(h.isStop)), "every stop is in the framing area \(h.area): \(h.pictures(h.isStop))")
    }
}

#endif
