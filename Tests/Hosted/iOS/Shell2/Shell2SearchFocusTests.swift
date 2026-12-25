import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// The iPhone and iPad sheet's search bar (a hosted `UISearchBar`) against the Mac field's defect, "the search bar cannot be unselected" (the operator, 24 Dec):
/// does a keyboard stay up when a result is chosen or a trip opens? The panel's stack is hosted in an offscreen window; the bar is given the keyboard with
/// `becomeFirstResponder()`, then the navigator does what a tap on a result does. A hosted iOS test runs in the xctest process, with no keyboard drawn: what is
/// read is first-responder status, not the keyboard itself.
@MainActor
@Suite("Search bar focus (iPhone)", .serialized, .timeLimit(.minutes(4))) struct Shell2SearchBarFocusTests {
    static func bar(_ h: PanelHarness) -> UISearchBar? { h.descendants(UISearchBar.self).first }

    static func ready(_ h: PanelHarness) async throws -> UISearchBar {
        #expect(await h.wait { bar(h) != nil }, "the sheet's search bar exists")
        let bar = try #require(bar(h))
        h.window.makeKeyAndVisible()   // the xctest process's own offscreen window: UIKit gives a text input focus only in the key window
        return bar
    }

    static func turns(_ h: PanelHarness, _ count: Int = 40) async {
        for _ in 0..<count { h.window.layoutIfNeeded(); await Task.yield() }
    }

    @Test func theBarTakesFocusAndTheNavigatorFollowsIt() async throws {
        let h = try PanelHarness(["-IterPanel", "home"])
        let bar = try await Self.ready(h)
        let took = bar.becomeFirstResponder()
        await Self.turns(h)
        print("probe[iosfocus] becomeFirstResponder \(took), isFirstResponder \(bar.isFirstResponder), searching \(h.navigator.isSearching), window key \(h.window.isKeyWindow)")
        #expect(bar.isFirstResponder, "control: the hosted bar can hold focus in this window")
        // `searchBarTextDidBeginEditing` (which runs `beginSearch`) is not called in the hosted process: the tests below make that one call themselves.
    }

    @Test func choosingAPlaceFromTheSuggestionsEndsEditing() async throws {
        let h = try PanelHarness(["-IterPanel", "home"])
        let bar = try await Self.ready(h)
        bar.becomeFirstResponder()
        h.navigator.beginSearch()   // what the bar's delegate does when editing begins
        #expect(await h.wait { h.navigator.isSearching })
        guard bar.isFirstResponder else { Issue.record("the bar could not take focus here, so nothing below can be read"); return }
        let place = try #require(h.shell.models.library.homePlaces.first).id
        h.navigator.showPlace(place)
        await Self.turns(h)
        let live = Self.bar(h)
        print("probe[iosfocus] after a place is chosen: original bar first responder \(bar.isFirstResponder), a bar is still in the window \(live != nil), that one first responder \(live?.isFirstResponder ?? false)")
        #expect(!bar.isFirstResponder && !(live?.isFirstResponder ?? false), "a result chosen takes the keyboard away")
    }

    @Test func showingResultsEndsEditing() async throws {
        let h = try PanelHarness(["-IterPanel", "home"])
        let bar = try await Self.ready(h)
        bar.becomeFirstResponder()
        h.navigator.beginSearch()   // what the bar's delegate does when editing begins
        #expect(await h.wait { h.navigator.isSearching })
        guard bar.isFirstResponder else { Issue.record("the bar could not take focus here"); return }
        h.shell.models.find.text = "mesa"
        h.navigator.submitSearch(h.shell.models.find)   // a tap on the Ask row, or a query completion
        await Self.turns(h)
        let live = Self.bar(h)
        print("probe[iosfocus] after Results: original bar first responder \(bar.isFirstResponder), live bar first responder \(live?.isFirstResponder ?? false)")
        // FOUND, NOT FIXED (24 Dec): Results reached through the navigator (a tap on the Ask row, a query completion) leave the hosted bar first responder, in the sheet's own
        // window, original bar and the one on screen alike (iOS 27.2). A release on the isSearching transition in HostedSearchBar.updateUIView was tried and did not release it in three
        // hosted runs, so the cause is not that update, and it was taken out. Return and Cancel resign the bar themselves; a place or a trip opened does let go (the two tests above).
        withKnownIssue("Results shown without the bar's own Return keep the bar first responder; cause not found") {
            #expect(!bar.isFirstResponder && !(live?.isFirstResponder ?? false), "Results is up: the keyboard is gone")
        }
    }

    @Test func openingATripEndsEditing() async throws {
        let h = try PanelHarness(["-IterPanel", "home"])
        let bar = try await Self.ready(h)
        bar.becomeFirstResponder()
        h.navigator.beginSearch()   // what the bar's delegate does when editing begins
        #expect(await h.wait { h.navigator.isSearching })
        guard bar.isFirstResponder else { Issue.record("the bar could not take focus here"); return }
        let trip = try #require(h.shell.models.library.trips.first).id
        h.navigator.showTrip(trip)
        await Self.turns(h)
        let live = Self.bar(h)
        print("probe[iosfocus] after a trip opens: original bar first responder \(bar.isFirstResponder), live bar first responder \(live?.isFirstResponder ?? false)")
        #expect(!bar.isFirstResponder && !(live?.isFirstResponder ?? false), "a trip opened: the keyboard is gone")
    }
}
