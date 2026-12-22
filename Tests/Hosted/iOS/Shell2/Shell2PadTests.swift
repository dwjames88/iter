import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterMap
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
        let level = PanelStackPath.rootLevel(split.sidebar)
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
        #expect(PanelStackPath.rootLevel(split.sidebar) == nil, "the sidebar still shows the Library")
    }

    @Test func aCardOverResultsIsPushedInTheSidebarWhileATripIsOpen() throws {
        let shell = try shell(["-IterPanel", "trip"])
        let place = UUID()
        shell.navigator.path = [.results, .place(place), .trip(try #require(shell.navigator.split.trip))]
        let split = shell.navigator.split
        #expect(split.sidebar == [.results, .place(place)] && split.inspector.isEmpty)
        #expect(PanelStackPath.rootLevel(split.sidebar) == .results && PanelStackPath.inPlace(split.sidebar) == 1,
                "Results is the sidebar's root page and the card is pushed over it")
    }

    @Test func aSearchMadeWithATripOpenIsTheSidebarsAndTheTripStaysTheInspectors() throws {
        let shell = try shell(["-IterPanel", "trip"])
        let trip = try #require(shell.navigator.split.trip)
        shell.navigator.beginSearch()
        shell.navigator.showResults()
        let place = UUID()
        shell.navigator.showPlace(place)
        let split = shell.navigator.split
        #expect(split.sidebar == [.results, .place(place)] && split.trip == trip && split.inspector.isEmpty)
        #expect(PanelStackPath.rootLevel(split.sidebar) == .results && PanelStackPath.inPlace(split.sidebar) == 1)
    }

    @Test func withTheSidebarHiddenACardIsTheInspectorsAndNotTheHiddenSidebars() throws {
        let shell = try shell(["-IterPanel", "trip"])
        shell.navigator.cardsInInspector = true   // what PadShell2 sets while its sidebar is `.detailOnly`
        let place = UUID()
        shell.navigator.showPlace(place)
        let split = shell.navigator.split
        #expect(split.inspector == [.place(place)] && split.sidebar.isEmpty)
    }

    @Test func theInspectorsOverlapWithTheMapIsTheMapsTrailingFramingInset() {
        // The measured layout: the 13-inch iPad in portrait, the map 0 to 1032 and the inspector 632 to 1032.
        let overlap = Shell2Layout.inspectorOverlap(mapMaxX: 1032, inspectorMinX: 632)
        #expect(overlap == 400)
        let framing = MapInsetsPolicy.pad(sidebarWidth: 0, inspectorWidth: overlap).framing
        #expect(framing.trailing == overlap + MapInsetsPolicy.framingMargin + MapInsetsPolicy.controlColumn(cell: MapInsetsPolicy.platformCell),
                "the camera frames the free map, not what the inspector covers")
        #expect(MapInsetsPolicy.pad(sidebarWidth: 370, inspectorWidth: overlap).framing.leading == 370 + MapInsetsPolicy.framingMargin)
        #expect(Shell2Layout.inspectorOverlap(mapMaxX: 1032, inspectorMinX: 1032) == 0 && Shell2Layout.inspectorOverlap(mapMaxX: 1032, inspectorMinX: 1100) == 0,
                "an inspector beside the map, or closed, covers nothing")
    }

    @Test func underElevenEightyTheSidebarStepsAsideWhileATripIsOpen() {
        #expect(PadShell2.sidebarVisibility(hasTrip: true, windowWidth: 1032) == .detailOnly, "the 13-inch iPad in portrait")
        #expect(PadShell2.sidebarVisibility(hasTrip: true, windowWidth: 1179) == .detailOnly)
        #expect(PadShell2.sidebarVisibility(hasTrip: true, windowWidth: 1180) == .all)
        #expect(PadShell2.sidebarVisibility(hasTrip: true, windowWidth: 1376) == .all, "landscape: sidebar and inspector together")
        #expect(PadShell2.sidebarVisibility(hasTrip: false, windowWidth: 1032) == .all, "with no trip the sidebar is the panel")
    }
}

/// The iPad's sidebar stack on its own, in the window (the split view is not laid out offscreen, a navigation stack is): the stack draws
/// the sidebar's part of the path, so a search over an open trip is there and the trip is not.
@MainActor
@Suite(.serialized) struct Shell2PadSidebarTests {
    typealias Harness = Shell2Harness<PanelStack<IterScreens.PanelRoot>>

    @Test func aSearchAndACardOverAnOpenTripArePagesOfTheSidebarsStackAndTheTripIsNot() async throws {
        let h = try Harness(CGSize(width: 402, height: 874), switches: ["-IterPanel", "trip"]) { shell in
            PanelStack(shell: shell, path: shell.levels(\.sidebar)) { page, _ in page }
        }
        #expect(await h.wait { h.pages.count == 1 }, "the trip is the inspector's: the sidebar's stack is Home alone")
        h.navigator.beginSearch()
        h.navigator.showResults()
        try await Task.sleep(for: .milliseconds(300))
        #expect(h.pages.count == 1, "Results are the root page drawn in place")
        h.navigator.showPlace(try #require(h.shell.models.library.homePlaces.first?.id))
        #expect(await h.wait { h.pages.count == 2 }, "a card over them is pushed in the sidebar's stack")
        let trip = try #require(h.navigator.split.trip)
        #expect(h.navigator.path.first == .trip(trip), "the trip is on the path, and not in the sidebar's stack")
        h.navigation?.popViewController(animated: false)
        #expect(await h.wait { h.navigator.path.count == 2 && h.navigator.split.sidebar == [.results] }, "the sidebar's Back pops its card and leaves the trip")
    }
}
