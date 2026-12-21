import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterScreens
import IterShell
@testable import Iter
@testable import IterScreens

/// The iPad layout (DESIGN.md 1.3). A split view is not laid out in an offscreen window, even on an iPad simulator (it keeps only its detail
/// column), so what is tested are the rules the layout is built from, with the same values the views use; the renders in build/phase1
/// (k5-ipad-trip-*, k3-ipad-find) show the result.
@MainActor
@Suite struct Shell2PadTests {
    static let sample = ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                         "-IterNow", "2026-12-07T18:20:00-07:00", "-IterShell", "new"]

    func shell(_ switches: [String]) throws -> Shell2 {
        Shell2(container: try AppContainer.live(options: LaunchOptions(arguments: Self.sample + switches), bundleID: "com.dwjames.iter.render", environment: [:]))
    }

    @Test func aTripOpensInTheInspectorOnceAndTheSidebarKeepsTheLibrary() throws {
        let shell = try shell(["-IterPanel", "trip"])
        let split = shell.navigator.split
        #expect(split.trip != nil && split.sidebar.isEmpty, "the trip is the inspector's, and none of it is the sidebar's")
        // The sidebar's stack draws its part of the path: the root page is Home, and the Library marks the open trip as selected.
        let level = PanelStack<EmptyView>.rootLevel(split.sidebar)
        #expect(level == nil && IterScreens.PanelRoot(models: shell.models, level: level).screen == .home)
        #expect(split.path == shell.navigator.path, "the two stacks together are the navigator's path, with nothing drawn twice")
    }

    @Test func aStopsCardIsPushedInsideTheInspectorAndNotTheSidebar() throws {
        let shell = try shell(["-IterPanel", "trip"])
        let trip = try #require(shell.navigator.split.trip)
        let stop = try #require(shell.models.buildModel(for: trip).stopIDs.first)
        shell.navigator.showStop(trip: trip, stop: stop)
        let split = shell.navigator.split
        #expect(split.sidebar.isEmpty && split.inspector == [.stop(trip: trip, stop: stop)])
        #expect(PanelStack<EmptyView>.rootLevel(split.sidebar) == nil, "the sidebar still shows the Library")
    }

    @Test func aCardOverResultsIsPushedInTheSidebarWhileATripIsOpen() throws {
        let shell = try shell(["-IterPanel", "trip"])
        let place = UUID()
        shell.navigator.path = [.results, .place(place), .trip(try #require(shell.navigator.split.trip))]
        let split = shell.navigator.split
        #expect(split.sidebar == [.results, .place(place)] && split.inspector.isEmpty)
        #expect(PanelStack<EmptyView>.rootLevel(split.sidebar) == .results && PanelStack<EmptyView>.inPlace(split.sidebar) == 1,
                "Results is the sidebar's root page and the card is pushed over it")
    }

    @Test func underElevenEightyTheSidebarStepsAsideWhileATripIsOpen() {
        #expect(PadShell2.sidebarVisibility(hasTrip: true, windowWidth: 1032) == .detailOnly, "the 13-inch iPad in portrait")
        #expect(PadShell2.sidebarVisibility(hasTrip: true, windowWidth: 1179) == .detailOnly)
        #expect(PadShell2.sidebarVisibility(hasTrip: true, windowWidth: 1180) == .all)
        #expect(PadShell2.sidebarVisibility(hasTrip: true, windowWidth: 1376) == .all, "landscape: sidebar and inspector together")
        #expect(PadShell2.sidebarVisibility(hasTrip: false, windowWidth: 1032) == .all, "with no trip the sidebar is the panel")
    }
}
