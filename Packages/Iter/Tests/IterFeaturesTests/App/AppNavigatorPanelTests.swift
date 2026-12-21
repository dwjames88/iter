import Foundation
import Testing
@testable import IterFeatures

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
