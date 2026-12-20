import Foundation
import Testing
@testable import IterFeatures

/// The one rule that divides the panel's path between the sidebar and the inspector (DESIGN.md 1.3, 1.4).
@MainActor
@Suite("Panel path split") struct PanelPathSplitTests {
    let place = UUID(), trip = UUID(), stop = UUID()

    @Test func withNoTripEverythingIsTheSidebars() {
        for path: [PanelRoute] in [[], [.suggestions], [.results], [.results, .place(place)], [.allTrips], [.home]] {
            let split = PanelPathSplit(path)
            #expect(split.sidebar == path && split.trip == nil && split.inspector.isEmpty && split.path == path)
        }
    }

    @Test func aTripIsTheInspectorsRootAndTheSidebarKeepsWhatWasBeforeIt() {
        let nav = AppNavigator()
        nav.showTrip(trip)
        let home = nav.split
        #expect(home.sidebar.isEmpty && home.trip == trip && home.inspector.isEmpty)
        let fromResults = PanelPathSplit([.results, .trip(trip)])
        #expect(fromResults.sidebar == [.results] && fromResults.trip == trip && fromResults.inspector.isEmpty)
    }

    @Test func aStopsCardIsPushedInsideTheInspector() {
        let nav = AppNavigator()
        nav.showTrip(trip)
        nav.showStop(trip: trip, stop: stop)
        #expect(nav.path == [.trip(trip), .stop(trip: trip, stop: stop)])
        let split = nav.split
        #expect(split.sidebar.isEmpty && split.trip == trip && split.inspector == [.stop(trip: trip, stop: stop)])
    }

    @Test func thePartsJoinBackIntoTheSamePath() {
        for path: [PanelRoute] in [[], [.results], [.trip(trip)], [.results, .trip(trip), .stop(trip: trip, stop: stop)], [.allTrips, .trip(trip)]] {
            let split = PanelPathSplit(path)
            #expect(split.path == path)
            #expect(PanelPathSplit(sidebar: split.sidebar, trip: split.trip, inspector: split.inspector).path == path)
        }
    }

    @Test func closingTheTripTakesItsStopsToo() {
        var split = PanelPathSplit([.results, .trip(trip), .stop(trip: trip, stop: stop)])
        split.trip = nil
        #expect(split.path == [.results])
    }
}
