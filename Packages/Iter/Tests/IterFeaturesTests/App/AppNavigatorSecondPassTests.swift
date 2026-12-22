import Foundation
import Testing
@testable import IterFeatures

/// The shells' second pass over the navigator (REVIEW-5): the field's clear over a card, one trip open at a time, a floating card as one
/// slot, a trip opened from Suggestions, and the inspector's hide kept apart from close.
@MainActor
@Suite("Panel navigation, second pass") struct AppNavigatorSecondPassTests {
    let place = UUID(), other = UUID(), trip = UUID(), second = UUID(), stop = UUID()

    // MARK: R5-M5: the field's clear over a card

    @Test func theFieldsClearOverACardEndsTheSearchTheResultsAndTheCard() throws {
        let n = AppNavigator(), rig = try Rig()
        n.beginSearch()
        rig.model.text = "arch"
        n.submitSearch(rig.model)
        n.showPlace(place)
        #expect(n.path == [.results, .place(place)])
        rig.model.text = ""   // the Mac's binding has already emptied the text when the shell calls the rule
        n.clearSearchField(rig.model)
        #expect(n.path.isEmpty && rig.model.text.isEmpty && rig.model.phase == .idle, "the search, its results and the card go")
    }

    // MARK: R5-M4: one trip is open at a time

    @Test func aSecondTripReplacesTheFirstAndTheSameTripComesBackToItsRoot() {
        let n = AppNavigator()
        n.beginSearch(); n.showResults()
        n.showTrip(trip)
        n.showStop(trip: trip, stop: stop)
        #expect(n.path == [.results, .trip(trip), .stop(trip: trip, stop: stop)])
        n.showTrip(second)
        #expect(n.path == [.results, .trip(second)], "the first trip and its stop are closed, the search stays")
        n.showTrip(second)
        n.showTrip(second)
        #expect(n.path == [.results, .trip(second)], "the same trip again does not stack")
        n.showStop(trip: second, stop: stop)
        n.showTrip(second)
        #expect(n.path == [.results, .trip(second)] && n.split.inspector.isEmpty, "and pops the inspector to its root")
        n.showStop(trip: trip, stop: stop)
        #expect(n.split.trip == trip && n.path.filter { if case .trip = $0 { true } else { false } }.count == 1, "a stop of another trip brings that trip, alone")
    }

    @Test func openingATripShowsTheInspectorAgainAndCloseLeavesTheSidebarAlone() {
        let n = AppNavigator()
        n.showResults()
        n.showTrip(trip)
        n.inspectorHidden = true
        #expect(n.split.trip == trip, "hiding is not closing: the trip stays open")
        n.showTrip(trip)
        #expect(!n.inspectorHidden, "the same trip again shows the inspector")
        n.showStop(trip: trip, stop: stop)
        n.closeTrip()
        #expect(n.path == [.results] && n.split.trip == nil, "close takes the trip and its stops, not the sidebar's levels")
    }

    @Test func aTripOpenedFromSuggestionsTakesSuggestionsOffThePath() {
        let n = AppNavigator()
        n.beginSearch()
        n.showTrip(trip)
        #expect(n.path == [.trip(trip)] && !n.isSearching)
    }

    // MARK: R5-M3: a floating card is one slot

    @Test func whileCardsFloatASecondCardReplacesTheFirstAndAListClosesIt() {
        let n = AppNavigator()
        n.setCardsFloat(true)
        n.beginSearch(); n.showResults()
        n.showPlace(place)
        n.showPlace(other)
        #expect(n.split.sidebar == [.results, .place(other)], "the card is replaced, never stacked under the second")
        n.showPlace(other)
        #expect(n.split.sidebar == [.results, .place(other)])
        n.showAllSavedPlaces()
        #expect(n.split.sidebar == [.results, .savedPlaces], "a list pushed over the card closes it")
        n.back()
        n.showPlace(place)
        n.back(from: .place(place))
        #expect(n.split.sidebar == [.results], "Close returns to the list")
    }

    @Test func whereCardsAreStackLevelsTheyStack() {
        let n = AppNavigator()
        n.showResults()
        n.showPlace(place)
        n.showPlace(other)
        #expect(n.split.sidebar == [.results, .place(place), .place(other)], "the phone's and the iPad's stacks are unchanged")
    }

    @Test func aCardThatCannotFloatIsStillPushedInTheInspectorWhenTheSidebarIsHidden() {
        let n = AppNavigator()
        n.setCardsFloat(true)
        n.cardsInInspector = true
        n.showTrip(trip)
        n.showPlace(place)
        #expect(n.split.inspector == [.place(place)] && n.split.sidebar.isEmpty)
    }

    // MARK: RV2-M1, RV2-S5

    @Test func focusingTheFieldOverAFloatingCardClosesItAndSubmittingShowsOneResultsPage() throws {
        let n = AppNavigator(), rig = try Rig()
        n.setCardsFloat(true)
        n.beginSearch(); n.showResults()
        n.showPlace(place)
        #expect(n.split.sidebar == [.results, .place(place)])
        n.beginSearch()   // a click in the field, or ⌘F
        #expect(n.split.sidebar == [.results, .suggestions], "the floating card is closed, not pushed under Suggestions: \(n.split.sidebar)")
        rig.model.text = "arches"
        n.submitSearch(rig.model)
        #expect(n.split.sidebar == [.results], "Return shows the one Results page: \(n.split.sidebar)")
        n.back()
        #expect(n.path.isEmpty, "and Back leaves the search, with no old card to come back to")
    }

    @Test func theFieldsRowOfAFloatingCardStillSubmitsFromResultsWithoutAnotherSuggestions() throws {
        let n = AppNavigator()
        n.setCardsFloat(true)
        n.showResults()
        n.showPlace(place)
        n.showResults()   // Return in the field with a card up and no focus change in between
        #expect(n.split.sidebar == [.results])
    }

    @Test func whenCardsStartToFloatTheStackedCardsCollapseToTheLastOne() {
        let n = AppNavigator()
        n.showResults()
        n.showPlace(place); n.showPlace(other)   // docked: a stack
        #expect(n.split.sidebar == [.results, .place(place), .place(other)])
        n.setCardsFloat(true)   // the window widened
        #expect(n.split.sidebar == [.results, .place(other)], "one slot: no second copy of the card under it: \(n.split.sidebar)")
        n.setCardsFloat(false)   // and narrowed again: nothing comes back
        #expect(n.split.sidebar == [.results, .place(other)])
        n.setCardsFloat(true)
        #expect(n.split.sidebar == [.results, .place(other)])
    }
}
