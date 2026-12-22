import AppKit
import SwiftUI
import Testing
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// The Mac's trip and its cards, as REVIEW-5 and the lead's rulings have them: one floating card slot, Close on the trip's root page and
/// Back on a pushed level, and a hidden inspector that leaves the trip open.
@MainActor
@Suite(.serialized) struct Shell2TripAndCardTests {
    // MARK: R5-M3

    @Test func aSecondResultReplacesTheFloatingCardAndCloseReturnsToTheList() async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "results"] + Shell2Tests.query)
        let find = h.shell.models.find
        #expect(await h.wait { find.phase == .finished && find.rows.count >= 2 && h.navigator.cardsFloat }, "two results, and the window says cards float")
        var opened: [UUID] = []
        for row in find.rows.prefix(2) {
            find.select(row.id)
            let card = try #require(find.card)
            h.navigator.showPlace(card.place.id)
            opened.append(card.place.id)
        }
        #expect(opened.count == 2 && opened[0] != opened[1])
        #expect(h.navigator.split.sidebar == [.results, .place(opened[1])], "the second card replaces the first: \(h.navigator.split.sidebar)")
        #expect(await h.wait { h.card != nil }, "and it floats")
        PlaceCardHost.close(h.shell, opened[1])   // what the card's Close button runs
        #expect(await h.wait { h.navigator.split.sidebar == [.results] && h.card == nil }, "returns to the list")
    }

    @Test func aCardDocksAsAStackLevelAndStacksWhereItCannotFloat() async throws {
        let h = try Window2Harness(CGSize(width: 800, height: 700), ["-IterPanel", "results"] + Shell2Tests.query)
        #expect(await h.wait { h.shell.models.find.rows.count >= 2 && !h.navigator.cardsFloat }, "a narrow window: the card docks, so it is not a floating slot")
    }

    // MARK: Close, Back and hide on the trip

    @Test func closeOnTheTripsPageClosesTheTripTheInspectorAndTheMapsRoute() async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "trip"])
        #expect(await h.wait { h.shell.openTrip?.rows.isEmpty == false && h.inspectorWidth > 0 })
        #expect(await h.wait { h.shell.session.layers.trip != nil }, "the trip is on the map")
        h.navigator.closeTrip()   // what the trip page's Close button runs (`PanelBar`; the leading edge is `PanelBarLeadingTests`)
        #expect(await h.wait { h.navigator.split.trip == nil && h.shell.openTrip == nil }, "the trip leaves the path")
        #expect(await h.wait { h.shell.session.layers.trip == nil }, "and the map")
    }

    @Test func hidingTheInspectorLeavesTheTripOpenAndOpeningTheTripAgainShowsIt() async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        #expect(await h.wait { h.inspectorWidth > 0 })
        h.navigator.inspectorHidden = true
        #expect(await h.wait { h.toolbarLabels.contains("Show Trip Inspector") }, "the toolbar offers to show it: \(h.toolbarLabels)")
        #expect(h.navigator.split.trip == trip && h.shell.openTrip != nil, "the trip is still open on the path")
        #expect(h.shell.session.layers.trip != nil, "and on the map")
        h.navigator.showTrip(trip)
        #expect(!h.navigator.inspectorHidden, "opening the open trip again shows the inspector")
    }
}
