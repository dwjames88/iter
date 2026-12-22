import Foundation
import Testing
@testable import IterFeatures

/// The one rule that divides the panel's path between the sidebar and the inspector (DESIGN.md 1.3, 1.4, R11): by kind, not by position.
@MainActor
@Suite("Panel path split") struct PanelPathSplitTests {
    let place = UUID(), other = UUID(), trip = UUID(), stop = UUID()
    var stopLevel: PanelRoute { .stop(trip: trip, stop: stop) }

    @Test func withNoTripEverythingIsTheSidebars() {
        for path: [PanelRoute] in [[], [.suggestions], [.results], [.results, .place(place)], [.allTrips], [.home]] {
            let split = PanelPathSplit(path)
            #expect(split.sidebar == path && split.trip == nil && split.inspector.isEmpty && split.path == path)
        }
    }

    @Test func aTripIsTheInspectorsRootAndEverythingElseIsTheSidebars() {
        let nav = AppNavigator()
        nav.showTrip(trip)
        let home = nav.split
        #expect(home.sidebar.isEmpty && home.trip == trip && home.inspector.isEmpty)
        let fromResults = PanelPathSplit([.results, .trip(trip)])
        #expect(fromResults.sidebar == [.results] && fromResults.trip == trip && fromResults.inspector.isEmpty)
    }

    @Test func aSearchOrACardOpenedOverATripIsTheSidebarsAndNotTheInspectors() {
        for path: [PanelRoute] in [[.trip(trip), .suggestions], [.trip(trip), .results], [.trip(trip), .results, .place(place)]] {
            let split = PanelPathSplit(path)
            #expect(split.sidebar == Array(path.dropFirst()) && split.trip == trip && split.inspector.isEmpty, "\(path)")
        }
        let split = PanelPathSplit([.trip(trip), stopLevel, .results, .place(place)])
        #expect(split.sidebar == [.results, .place(place)] && split.inspector == [stopLevel], "a stop's card stays the inspector's whatever came after it")
    }

    @Test func aStopsCardIsPushedInsideTheInspector() {
        let nav = AppNavigator()
        nav.showTrip(trip)
        nav.showStop(trip: trip, stop: stop)
        #expect(nav.path == [.trip(trip), stopLevel])
        let split = nav.split
        #expect(split.sidebar.isEmpty && split.trip == trip && split.inspector == [stopLevel])
    }

    @Test func aPartWritesBackWithoutReorderingOrTouchingTheOther() {
        var split = PanelPathSplit([.trip(trip), .results, stopLevel])
        split.sidebar = [.results, .place(place)]
        #expect(split.path == [.trip(trip), .results, stopLevel, .place(place)], "what a stack adds goes on the end, as the navigator's own moves do")
        split.inspector = []
        #expect(split.path == [.trip(trip), .results, .place(place)], "the stop goes and the sidebar's levels stay in their order")
        split.sidebar = [.results]
        #expect(split.path == [.trip(trip), .results])
        let before = split
        split.sidebar = [.results]
        split.inspector = []
        #expect(split == before, "writing a part unchanged writes nothing")
        split.sidebar = [.suggestions]
        #expect(split.path == [.trip(trip), .suggestions], "a replaced level is removed and the new one appended")
    }

    @Test func closingTheTripTakesItsStopsAndLeavesTheSidebarsLevels() {
        var split = PanelPathSplit([.results, .trip(trip), stopLevel])
        split.closeTrip()
        #expect(split.path == [.results] && split.trip == nil)
        split = PanelPathSplit([.trip(trip), .results, stopLevel, .place(place)])
        split.closeTrip()
        #expect(split.path == [.results, .place(place)], "a search made over the trip survives its closing")
    }

    @Test func withTheSidebarHiddenACardIsTheInspectorsAndNeverTheSidebars() {
        let path: [PanelRoute] = [.trip(trip), .results, .place(place)]
        let shown = PanelPathSplit(path)
        #expect(shown.sidebar == [.results, .place(place)] && shown.inspector.isEmpty)
        var hidden = PanelPathSplit(path, cardsInInspector: true)
        #expect(hidden.sidebar == [.results] && hidden.inspector == [.place(place)])
        hidden.inspector = [stopLevel]
        #expect(hidden.path == [.trip(trip), .results, stopLevel], "the card Back-ed out of the inspector's stack leaves the path")
        let noTrip = PanelPathSplit([.results, .place(place)], cardsInInspector: true)
        #expect(noTrip.sidebar == [.results, .place(place)] && noTrip.inspector.isEmpty, "with no trip there is no inspector for a card to go in")
        var closing = PanelPathSplit([.trip(trip), .place(place)], cardsInInspector: true)
        closing.closeTrip()
        #expect(closing.path == [.place(place)], "closing the inspector gives the card back to the sidebar")
    }

    @Test func backFromALevelPopsItAndWhatIsOverItInItsOwnStackOnly() {
        var split = PanelPathSplit([.trip(trip), stopLevel, .results])
        split.pop(from: stopLevel)
        #expect(split.path == [.trip(trip), .results], "the inspector's Back on the stop leaves the search")
        split = PanelPathSplit([.trip(trip), stopLevel, .results])
        split.pop(from: .results)
        #expect(split.path == [.trip(trip), stopLevel], "the sidebar's Back on Results leaves the stop")
        split = PanelPathSplit([.results, .trip(trip), .place(place), stopLevel, .place(other)])
        split.pop(from: .place(place))
        #expect(split.path == [.results, .trip(trip), stopLevel], "a card and the card over it go, in the sidebar's stack")
        split = PanelPathSplit([.trip(trip), .results, stopLevel, .place(place)])
        split.pop(from: .trip(trip))
        #expect(split.path == [.results, .place(place)], "Back from the trip closes it and its stops")
        let before = split
        split.pop(from: .allTrips)
        #expect(split == before, "a level that is not on the path changes nothing")
    }

    @Test func theSidebarsBackOverACardTheInspectorHoldsPopsTheInspectorsStack() {
        var split = PanelPathSplit([.trip(trip), stopLevel, .place(place)], cardsInInspector: true)
        split.pop(from: .place(place))
        #expect(split.path == [.trip(trip), stopLevel])
    }
}
