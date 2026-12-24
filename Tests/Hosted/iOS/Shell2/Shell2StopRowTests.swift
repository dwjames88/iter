import MapKit
import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterMap
import IterModel
import IterScreens
import IterShell
@testable import Iter

/// A tap on a stop's row selects the stop on the map and opens its card (DESIGN 2.5).
@MainActor
@Suite(.serialized) struct Shell2StopRowTests {
    // MARK: A stop row's tap

    private func stopHarness() throws -> Shell2Harness<ZStack<TupleView<(Shell2Map, SheetPanel)>>> {
        try Shell2Harness(CGSize(width: 402, height: 874), switches: ["-IterPanel", "trip"]) { shell in
            ZStack { Shell2Map(shell: shell); SheetPanel(shell: shell) }
        }
    }

    @Test(arguments: [true, false]) func aStopRowsTapSelectsTheStopOnTheMapAndOpensItsCard(_ light: Bool) async throws {
        let h = try stopHarness()
        let session = h.shell.session
        #expect(await h.wait { h.shell.openTrip?.rows.isEmpty == false && h.pages.count == 2 }, "the trip is open")
        let model = try #require(h.shell.openTrip)
        let day = try #require(model.selectedDay)
        let onTheDay = model.rows.compactMap { row -> BuildStop? in if case .stop(let s) = row.kind, row.day == day { s } else { nil } }
        let stop = try #require(onTheDay.first { ($0.kind == .light) == light }, "the open day has a \(light ? "light" : "road") stop")
        #expect(await h.wait { session.layers.trip?.stops.contains { $0.stopID == stop.id } == true }, "its pin is on the map")
        #expect(session.selection == nil)

        // What the row's button runs. A tap cannot be synthesised here: SwiftUI builds no accessibility tree in an offscreen window.
        h.shell.models.selectStop(trip: model.tripID, stop: stop.id)

        let selected = MapSelection.stop(tripID: model.tripID, stopID: stop.id)
        #expect(await h.wait { h.navigator.split.inspector.last == .stop(trip: model.tripID, stop: stop.id) }, "its card is pushed")
        #expect(await h.wait { h.shell.models.find.card?.place.id == stop.placeID }, "and the card is the stop's place")
        #expect(await h.wait { session.selection == selected }, "the map has the stop selected")

        h.navigator.back(from: .stop(trip: model.tripID, stop: stop.id))
        #expect(await h.wait { session.selection == nil }, "closing the card clears it")
    }
}
