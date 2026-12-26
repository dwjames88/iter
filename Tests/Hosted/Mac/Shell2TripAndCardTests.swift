import AppKit
import SwiftUI
import Testing
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// The Mac's trip and its cards, as REVIEW-5, REVIEW-12 and the lead's rulings have them: a found place's card is the sidebar's top level (Back returns to the list it came from), a field's focus over it
/// closes it, and Close Trip leaves the content column and the map's route.
@MainActor
@Suite(.serialized) struct Shell2TripAndCardTests {
    // MARK: R5-M3

    @Test func aResultsCardOpensInTheSidebarAndBackReturnsToTheList() async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "results"] + Shell2Tests.query)
        let find = h.shell.models.find
        #expect(await h.wait { find.phase == .finished && find.rows.count >= 2 && h.navigator.split.sidebar == [.results] },
                "two results, in the sidebar: phase \(find.phase), \(find.rows.count) rows, sidebar \(h.navigator.split.sidebar), path \(h.navigator.path)")
        find.select(try #require(find.rows.first).id)
        let card = try #require(find.card)
        h.navigator.showPlace(card.place.id)
        #expect(h.navigator.split.sidebar == [.results, .place(card.place.id)], "the card is the next level of the sidebar's stack: \(h.navigator.split.sidebar)")
        #expect(!h.navigator.cardsFloat, "and nothing floats over the map")
        #expect(find.card?.place.id == card.place.id)
        h.shell.models.find.deselect()
        h.navigator.back(from: .place(card.place.id))   // what the card's Back runs
        #expect(await h.wait { h.navigator.split.sidebar == [.results] }, "returns to the list")
    }

    /// RV2-M1: the field's focus (a click, or ⌘F) over a card in the sidebar closes the card instead of pushing it under Suggestions, and Return
    /// then shows one Results page. The sidebar's field calls exactly these (`SidebarSearch`: closeCardForSearch, beginSearch, submitSearch).
    @Test func focusingTheFieldOverACardClosesItAndReturnShowsOneResultsPage() async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "results"] + Shell2Tests.query)
        let find = h.shell.models.find
        #expect(await h.wait(15) { find.phase == .finished && find.rows.count >= 2 && h.navigator.split.sidebar == [.results] },
                "phase \(find.phase), \(find.rows.count) rows, sidebar \(h.navigator.split.sidebar), path \(h.navigator.path)")
        find.select(try #require(find.rows.first).id)
        let card = try #require(find.card)
        h.navigator.showPlace(card.place.id)
        #expect(h.navigator.split.sidebar == [.results, .place(card.place.id)], "the card is open in the sidebar")
        h.shell.closeCardForSearch()
        h.navigator.beginSearch()
        #expect(await h.wait { h.navigator.split.sidebar == [.results, .suggestions] }, "closed, not pushed under Suggestions: \(h.navigator.split.sidebar)")
        h.navigator.submitSearch(find)
        #expect(await h.wait { h.navigator.split.sidebar == [.results] }, "one Results page: \(h.navigator.split.sidebar)")
    }

    @Test func cardsAreLevelsOfTheSidebarsStackAndStack() async throws {
        let h = try Window2Harness(CGSize(width: 800, height: 700), ["-IterPanel", "results"] + Shell2Tests.query)
        let find = h.shell.models.find
        #expect(await h.wait(15) { find.phase == .finished && find.rows.count >= 2 && !h.navigator.cardsFloat }, "nothing floats")
        var ids: [UUID] = []
        for row in find.rows.prefix(2) {
            find.select(row.id)
            let card = try #require(find.card)
            h.navigator.showPlace(card.place.id)
            ids.append(card.place.id)
        }
        #expect(ids.count == 2 && ids[0] != ids[1])
        #expect(h.navigator.split.sidebar == [.results, .place(ids[0]), .place(ids[1])], "cards are levels of a stack: \(h.navigator.split.sidebar)")
    }

    // MARK: Close, Back and hide on the trip

    @Test func closingTheTripClosesTheContentColumnAndTheMapsRoute() async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "trip"])
        #expect(await h.wait { h.shell.openTrip?.rows.isEmpty == false && h.contentWidth > 0 })
        #expect(await h.wait { h.shell.session.layers.trip != nil }, "the trip is on the map")
        h.navigator.closeTrip()   // what the sidebar's triangle on the open trip, and the Trip menu's Close Trip, run
        #expect(await h.wait { h.navigator.split.trip == nil && h.shell.openTrip == nil }, "the trip leaves the path")
        #expect(await h.wait { h.contentWidth == 0 }, "the column goes")
        #expect(await h.wait { h.shell.session.layers.trip == nil }, "and the map's route")
    }

    @Test func choosingTheOpenTripAgainBringsItsOverviewBack() async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        #expect(await h.wait { h.contentWidth > 0 })
        h.shell.select(.day(trip: trip, day: 1))
        #expect(h.shell.tripPage == .day)
        h.shell.select(.trip(trip))
        #expect(h.shell.tripPage == .overview && h.navigator.split.trip == trip, "the trip row is the trip's overview, and the trip stays open")
    }
}
