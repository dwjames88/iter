import Foundation
import Observation
import Testing
@testable import IterFeatures

/// Set from an observation's `onChange`, which is `@Sendable`.
private final class Flag: @unchecked Sendable { var value = false }

/// The panel's stack and detent rules (DESIGN.md 1.2, E13).
@MainActor
@Suite("Panel navigation") struct AppNavigatorPanelTests {
    let place = UUID(), trip = UUID(), stop = UUID()

    @Test func launchesAtHomeInMedium() {
        let n = AppNavigator()
        #expect(n.root == .home && n.path.isEmpty && n.detent == .medium)
        #expect(n.top == nil && !n.canGoBack && !n.isSearching)
    }

    @Test func focusingSearchShowsSuggestionsAndGoesLarge() {
        let n = AppNavigator()
        n.beginSearch()
        n.beginSearch()
        #expect(n.path == [.suggestions] && n.isSearching && n.detent == .large)
    }

    @Test func submittingReplacesSuggestionsWithResultsAndGoesMedium() {
        let n = AppNavigator()
        n.beginSearch()
        n.showResults()
        #expect(n.path == [.results] && n.detent == .medium)
        n.showResults()
        #expect(n.path == [.results], "a second Return does not stack another list")
    }

    @Test func aRowOnResultsOpensThePlaceAndBackReturnsToResults() {
        let n = AppNavigator()
        n.beginSearch(); n.showResults()
        n.detent = .large   // the user dragged up
        n.showPlace(place)
        #expect(n.path == [.results, .place(place)] && n.detent == .medium)
        n.back()
        #expect(n.path == [.results])
    }

    @Test func aPinTapNeverMovesTheSheet() {
        let n = AppNavigator()
        n.detent = .small
        n.showPlace(place, fromPin: true)
        #expect(n.path == [.place(place)] && n.detent == .small)
        n.detent = .large
        n.showPlace(place, fromPin: true)
        #expect(n.path == [.place(place)] && n.detent == .large, "the same card is not pushed twice")
    }

    @Test func choosingAPlaceCompletionReplacesSuggestions() {
        let n = AppNavigator()
        n.beginSearch()
        n.showPlace(place)
        #expect(n.path == [.place(place)] && n.detent == .medium)
        n.back()
        #expect(n.path.isEmpty)
    }

    @Test func clearingSearchGoesHomeWhateverIsOnTopOfTheResults() {
        let n = AppNavigator()
        n.beginSearch(); n.showResults(); n.showPlace(place)
        n.clearSearch()
        #expect(n.path.isEmpty)
        n.beginSearch()
        n.clearSearch()
        #expect(n.path.isEmpty, "Cancel on Suggestions restores Home")
        n.showTrip(trip)
        n.clearSearch()
        #expect(n.path == [.trip(trip)], "nothing to clear: the trip stays")
    }

    // The field's actions: one rule for the Panel's row, the iPhone sheet's field and the Mac sidebar's.

    @Test func returnInTheFieldSearchesAndShowsResults() throws {
        let n = AppNavigator(), rig = try Rig()
        n.beginSearch()
        rig.model.text = "viewpoints near Canyonlands"
        n.submitSearch(rig.model)
        #expect(n.path == [.results] && n.detent == .medium && rig.model.phase != .idle)
    }

    @Test func cancelEndsTheSearchFromSuggestionsAndFromAnythingOverResults() throws {
        let n = AppNavigator(), rig = try Rig()
        n.beginSearch()
        rig.model.text = "arch"
        n.clearSearch(rig.model)
        #expect(n.path.isEmpty && rig.model.text.isEmpty && rig.model.phase == .idle, "the model forgets the text as the panel goes Home")
        n.beginSearch(); rig.model.text = "arch"; n.submitSearch(rig.model); n.showPlace(place)
        n.clearSearch(rig.model)
        #expect(n.path.isEmpty && rig.model.text.isEmpty && rig.model.card == nil, "and the card over the results goes with them")
    }

    @Test func theClearButtonEndsResultsButOnSuggestionsOnlyEmptiesTheText() throws {
        let n = AppNavigator(), rig = try Rig()
        n.beginSearch()
        rig.model.text = "arch"
        n.clearSearchField(rig.model)
        #expect(n.path == [.suggestions] && rig.model.text.isEmpty, "Suggestions stay up for the next try")
        rig.model.text = "arch"
        n.submitSearch(rig.model)
        n.clearSearchField(rig.model)
        #expect(n.path.isEmpty && rig.model.text.isEmpty && rig.model.phase == .idle, "on Results it ends the search")
    }

    @Test func askingForWhatIsAlreadySoWritesNothing() throws {
        let n = AppNavigator(), rig = try Rig()
        n.beginSearch()
        let written = Flag()
        withObservationTracking { _ = n.path; _ = n.detent; _ = rig.model.text } onChange: { written.value = true }
        n.beginSearch()
        n.clearSearchField(rig.model)
        #expect(!written.value, "a second focus, and a clear of an empty field on Suggestions, change nothing the screens observe")
        n.showResults()
        let again = Flag()
        withObservationTracking { _ = n.path; _ = n.detent } onChange: { again.value = true }
        n.showResults()
        #expect(!again.value, "a second Return does not touch the path or the detent")
    }

    // MARK: Two stacks (R11): a search made while a trip is open is the sidebar's, and each Back pops its own stack

    @Test func aSearchMadeWithATripOpenStaysInTheSidebarsStack() {
        let n = AppNavigator()
        n.showTrip(trip)
        n.beginSearch()
        #expect(n.path == [.trip(trip), .suggestions] && n.isSearching && n.split.sidebar == [.suggestions] && n.split.trip == trip)
        n.showResults()
        #expect(n.path == [.trip(trip), .results] && n.split.sidebar == [.results] && n.split.inspector.isEmpty)
        n.showPlace(place)
        #expect(n.split.sidebar == [.results, .place(place)] && n.split.trip == trip)
        n.showPlace(place)
        #expect(n.path == [.trip(trip), .results, .place(place)], "the same card again is not stacked twice")
    }

    @Test func aStopOpenedOverASearchReplacesTheStopBeforeItAndLeavesTheSearch() {
        let n = AppNavigator()
        n.showTrip(trip)
        n.showStop(trip: trip, stop: stop)
        n.beginSearch()
        let second = UUID()
        n.showStop(trip: trip, stop: second)
        #expect(n.path == [.trip(trip), .suggestions, .stop(trip: trip, stop: second)], "one stop at a time in the inspector's stack")
        #expect(n.isSearching, "and the sidebar is still searching")
        n.showStop(trip: trip, stop: second)
        #expect(n.path == [.trip(trip), .suggestions, .stop(trip: trip, stop: second)])
        n.showResults()
        #expect(n.split.sidebar == [.results] && n.split.inspector == [.stop(trip: trip, stop: second)])
    }

    @Test func clearingTheSearchLeavesTheOpenTripAndItsStops() throws {
        let n = AppNavigator(), rig = try Rig()
        n.showTrip(trip)
        n.showStop(trip: trip, stop: stop)
        n.beginSearch(); n.showResults()
        n.clearSearchField(rig.model)
        #expect(n.path == [.trip(trip), .stop(trip: trip, stop: stop)], "the clear on Results ends the search, not the trip")
        n.beginSearch(); n.showResults(); n.showPlace(place)
        n.clearSearch()
        #expect(n.path == [.trip(trip), .stop(trip: trip, stop: stop)], "and so does Cancel, whatever is over the results")
    }

    @Test func eachBackPopsItsOwnStack() {
        let n = AppNavigator()
        let level = PanelRoute.stop(trip: trip, stop: stop)
        n.path = [.trip(trip), level, .results]
        n.back(from: level)
        #expect(n.path == [.trip(trip), .results], "the inspector's Back on the stop leaves the search in the sidebar")
        n.path = [.trip(trip), level, .results]
        n.back(from: .results)
        #expect(n.path == [.trip(trip), level], "the sidebar's Back on Results leaves the stop in the inspector")
        n.path = [.results, .trip(trip), level]
        n.back(from: .trip(trip))
        #expect(n.path == [.results], "closing the trip removes it and its stops and leaves the sidebar's levels")
    }

    @Test func theSinglePhoneStackBacksAsItDid() {
        let n = AppNavigator()
        n.path = [.results, .place(place)]
        n.back(from: nil)
        #expect(n.path == [.results], "nil is back()")
        n.back(from: .results)
        #expect(n.path.isEmpty, "the top level's own Back is back()")
        n.showTrip(trip)
        n.showStop(trip: trip, stop: stop)
        n.back(from: .stop(trip: trip, stop: stop))
        #expect(n.path == [.trip(trip)])
        n.back(from: .trip(trip))
        #expect(n.path.isEmpty)
        n.back(from: .allTrips)
        n.back(from: nil)
        #expect(n.path.isEmpty, "nothing to remove at the root")
    }

    @Test func withTheSidebarHiddenACardOpensInTheInspectorsStack() {
        let n = AppNavigator()
        n.showTrip(trip)
        n.cardsInInspector = true
        n.showPlace(place)
        #expect(n.split.inspector == [.place(place)] && n.split.sidebar.isEmpty)
        n.showPlace(place)
        #expect(n.path == [.trip(trip), .place(place)])
        n.back(from: .place(place))
        #expect(n.path == [.trip(trip)])
    }

    @Test func tripThenStopThenBackOneLevelAtATime() {
        let n = AppNavigator()
        n.detent = .small
        n.showTrip(trip)
        #expect(n.path == [.trip(trip)] && n.detent == .medium)
        n.showStop(trip: trip, stop: stop)
        #expect(n.path == [.trip(trip), .stop(trip: trip, stop: stop)])
        n.showStop(trip: trip, stop: stop)
        #expect(n.path.count == 2, "the same stop is not pushed twice")
        let other = UUID()
        n.showStop(trip: trip, stop: other)
        #expect(n.path == [.trip(trip), .stop(trip: trip, stop: other)], "a stop replaces the stop above its trip")
        n.back()
        #expect(n.path == [.trip(trip)])
        n.back(); n.back()
        #expect(n.path.isEmpty, "Back at the root stays at the root")
    }

    @Test func aStopOpenedFromElsewhereBringsItsTrip() {
        let n = AppNavigator()
        n.showStop(trip: trip, stop: stop)
        #expect(n.path == [.trip(trip), .stop(trip: trip, stop: stop)])
    }

    @Test func seeAllListsPush() {
        let n = AppNavigator()
        n.showAllTrips(); n.back(); n.showAllSavedPlaces()
        #expect(n.path == [.savedPlaces])
    }

    @Test func startingGoMakesTheTrayTheRootAndDropsToSmall() {
        let n = AppNavigator()
        n.showTrip(trip)
        n.startGo()
        #expect(n.root == .go && n.path.isEmpty && n.detent == .small)
        n.showHomeOverGo()
        n.showHomeOverGo()
        #expect(n.path == [.home], "Search pushes Home on top of the tray once")
        n.beginSearch(); n.showResults()
        #expect(n.path == [.home, .results])
        n.clearSearch()
        #expect(n.path == [.home], "clearing returns to the Home level over Go")
        n.back()
        #expect(n.root == .go && n.path.isEmpty)
        n.endGo()
        #expect(n.root == .home && n.path.isEmpty)
    }

    @Test func homeOverGoIsRefusedWithoutGo() {
        let n = AppNavigator()
        n.showHomeOverGo()
        #expect(n.path.isEmpty)
    }

    @Test func theOldShellsMovesLeavePanelStateAlone() {
        let n = AppNavigator()
        n.beginSearch()
        n.open(.allTrips); n.focusSearch(); n.searchHere(); n.addSpot()
        #expect(n.path == [.suggestions] && n.root == .home && n.detent == .large)
        #expect(n.route == .find)
    }

    // MARK: apply(_:)

    @Test func everyPanelStateHasItsStackAndDetent() {
        let n = AppNavigator()
        n.apply(.home); #expect(n.root == .home && n.path.isEmpty && n.detent == .medium)
        n.apply(.suggest); #expect(n.path == [.suggestions] && n.detent == .large)
        n.apply(.results); #expect(n.path == [.results] && n.detent == .medium)
        n.apply(.place, placeID: place); #expect(n.path == [.place(place)] && n.detent == .medium)
        n.apply(.place, hasQuery: true, placeID: place); #expect(n.path == [.results, .place(place)])
        n.apply(.trip, tripID: trip); #expect(n.path == [.trip(trip)] && n.detent == .medium)
        n.apply(.go); #expect(n.root == .go && n.path.isEmpty && n.detent == .small)
    }

    @Test func aStateWithoutItsIDFallsBackToHome() {
        let n = AppNavigator()
        n.showTrip(trip)
        n.apply(.place); #expect(n.path.isEmpty && n.root == .home)
        n.apply(.trip); #expect(n.path.isEmpty)
    }

    @Test func theLaunchDetentOverridesTheStatesOwn() {
        let n = AppNavigator()
        n.apply(.go, detent: .medium); #expect(n.root == .go && n.detent == .medium)
        n.apply(.trip, detent: .large, tripID: trip); #expect(n.detent == .large)
        n.apply(.suggest, detent: .small); #expect(n.detent == .small)
    }

    @Test func anOldRouteComesToItsPanelLevel() {
        let id = UUID()
        #expect(PanelRoute(.find) == nil)
        #expect(PanelRoute(.allTrips) == .allTrips && PanelRoute(.tripFolder(id)) == .allTrips)
        #expect(PanelRoute(.savedPlaces) == .savedPlaces && PanelRoute(.placeFolder(id)) == .savedPlaces)
        #expect(PanelRoute(.trip(id)) == .trip(id) && PanelRoute(.place(id)) == .place(id))
    }

    @Test func routesSurviveEncoding() throws {
        let all: [PanelRoute] = [.home, .suggestions, .results, .place(place), .trip(trip), .stop(trip: trip, stop: stop), .allTrips, .savedPlaces]
        let decoded = try JSONDecoder().decode([PanelRoute].self, from: JSONEncoder().encode(all))
        #expect(decoded == all)
    }

    @Test func detentsOrderBySize() {
        #expect(PanelDetent.small < .medium && PanelDetent.medium < .large)
    }
}
