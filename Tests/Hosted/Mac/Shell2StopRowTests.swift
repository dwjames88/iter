import AppKit
import SwiftUI
import Testing
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// A tap on a stop's row selects the stop on the map and opens its card (DESIGN 2.5).
@MainActor
@Suite(.serialized) struct Shell2StopRowTests {
    @Test(arguments: [true, false]) func aStopRowsTapSelectsTheStopOnTheMapAndOpensItsCard(_ light: Bool) async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip), session = h.shell.session
        #expect(await h.wait { h.shell.openTrip?.rows.isEmpty == false && h.contentWidth > 0 }, "the trip is open in the content column")
        let model = try #require(h.shell.openTrip)
        let day = try #require(model.selectedDay)
        let onTheDay = model.rows.compactMap { row -> BuildStop? in if case .stop(let s) = row.kind, row.day == day { s } else { nil } }
        let stop = try #require(onTheDay.first { ($0.kind == .light) == light }, "the open day has a \(light ? "light" : "road") stop")
        #expect(await h.wait { session.layers.trip?.stops.contains { $0.stopID == stop.id } == true }, "its pin is on the map")
        #expect(session.selection == nil)

        // What the row's button runs. A tap cannot be synthesised here: an offscreen window builds no accessibility tree.
        h.shell.models.selectStop(trip: trip, stop: stop.id)

        #expect(await h.wait { h.navigator.split.inspector.last == .stop(trip: trip, stop: stop.id) }, "its card is pushed in the content column")
        #expect(await h.wait { h.shell.models.find.card?.place.id == stop.placeID }, "and the card is the stop's place")
        #expect(await h.wait { session.selection == .stop(tripID: trip, stopID: stop.id) }, "the map has the stop selected")
        h.navigator.back(from: .stop(trip: trip, stop: stop.id))
        #expect(await h.wait { session.selection == nil }, "closing the card clears it")
    }
}
