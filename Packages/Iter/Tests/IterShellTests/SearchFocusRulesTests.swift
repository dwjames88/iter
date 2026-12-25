import Foundation
import Testing
import IterFeatures
import IterScreens
@testable import IterShell

/// The Mac sidebar field's focus rules without a window (the operator, 24 Dec: "the search bar cannot be unselected"): what Escape does, and which
/// changes of the open trip and card take the keyboard from the field. Window behaviour is `SearchFocusCoordinatorTests` and the hosted Mac suite.
@MainActor
@Suite("Search focus rules") struct SearchFocusRulesTests {
    @Test func escapeWithTextClearsItAndWithNoneEndsEditing() {
        #expect(SearchEscapeAction.forText(isEmpty: false) == .clearText)
        #expect(SearchEscapeAction.forText(isEmpty: true) == .endEditing, "with none, or a second Escape, the editing and the search end")
    }

    @Test func aTripOrACardThatOpensTakesTheKeyboardAndOneThatClosesDoesNot() {
        let trip = UUID(), other = UUID(), card = UUID(), card2 = UUID()
        let nothing = SearchFocusRelease(trip: nil, card: nil)
        func opened(_ a: SearchFocusRelease, _ b: SearchFocusRelease) -> Bool { SearchFocusRelease.opened(from: a, to: b) }
        #expect(opened(nothing, SearchFocusRelease(trip: trip, card: nil)), "a trip opens")
        #expect(opened(nothing, SearchFocusRelease(trip: nil, card: card)), "a result chosen: a card opens")
        #expect(opened(SearchFocusRelease(trip: trip, card: nil), SearchFocusRelease(trip: trip, card: card)), "a card over the open trip")
        #expect(opened(SearchFocusRelease(trip: nil, card: card), SearchFocusRelease(trip: nil, card: card2)), "another place replaces the card")
        #expect(opened(SearchFocusRelease(trip: trip, card: nil), SearchFocusRelease(trip: other, card: nil)), "another trip")
        #expect(!opened(SearchFocusRelease(trip: nil, card: card), nothing), "a card that closes: focusing the field closes a floating card, and must not end its own editing")
        #expect(!opened(SearchFocusRelease(trip: trip, card: nil), nothing), "a trip that closes")
        #expect(!opened(nothing, nothing))
        #expect(!opened(SearchFocusRelease(trip: trip, card: card), SearchFocusRelease(trip: trip, card: card)), "nothing changed")
    }

    @Test func theReleaseIsReadFromTheNavigatorsOpenTripAndTopCard() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "trip"])
        let trip = try #require(shell.navigator.split.trip)
        #expect(SearchFocusRelease(shell.navigator) == SearchFocusRelease(trip: trip, card: nil))
        let stop = try #require(shell.openTrip?.stops.first)
        shell.navigator.showStop(trip: trip, stop: stop.id)
        #expect(SearchFocusRelease(shell.navigator) == SearchFocusRelease(trip: trip, card: stop.id), "a stop's card is the top card")
        let home = try ShellFixture.shell(["-IterPanel", "home"])
        #expect(SearchFocusRelease(home.navigator) == SearchFocusRelease(trip: nil, card: nil))
        let place = try #require(home.models.library.homePlaces.first).id
        home.navigator.showPlace(place)
        #expect(SearchFocusRelease(home.navigator) == SearchFocusRelease(trip: nil, card: place), "a place card")
    }

    // MARK: The menu bar's two commands for this window

    @Test func searchAsksTheWindowToFocusItsField() throws {
        let shell = try ShellFixture.shell()
        let before = shell.navigator.searchFocusRequest
        Shell2Commands.search(on: shell)
        #expect(shell.navigator.searchFocusRequest == before + 1, "⌘F: the sidebar's field answers the request")
    }

    @Test func tripSettingsIsEnabledOnlyForAnOpenTripWithACostsStore() throws {
        let noTrip = try ShellFixture.shell(["-IterPanel", "home"])
        #expect(Shell2Commands.tripSettings(for: noTrip) == nil, "no trip open: the menu item is disabled")

        let shell = try ShellFixture.shell(["-IterPanel", "trip"])
        let trip = try #require(shell.navigator.split.trip)
        let open = try #require(Shell2Commands.tripSettings(for: shell), "a trip is open in a container with a costs store")
        #expect(shell.navigator.panelSheet == nil)
        open()
        #expect(shell.navigator.panelSheet == .tripSettings(tripID: trip), "Trip ▸ Trip Settings… opens Trip Settings for the open trip")

        let live = try RoadTripSheetsTests.live(["-IterPanel", "trip"])
        #expect(live.navigator.split.trip != nil && live.models.container.costsStore == nil)
        #expect(Shell2Commands.tripSettings(for: live) == nil, "a live container has no store: nothing to open, the item stays disabled")
    }

    @Test func theMenuAndTheMoreMenuShareOneRule() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "trip"])
        let trip = try #require(shell.navigator.split.trip)
        #expect((Shell2Commands.tripSettings(for: shell) != nil) == (PanelTripMenuItems.opener(models: shell.models, trip: trip) != nil))
        shell.navigator.hasCostsStore = false
        #expect(Shell2Commands.tripSettings(for: shell) == nil && PanelTripMenuItems.opener(models: shell.models, trip: trip) == nil)
    }
}
