import Observation
import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterScreens
@testable import Iter

/// Set from an observation's `onChange`, which is `@Sendable`.
private final class Flag: @unchecked Sendable { var value = false }

/// The sheet's search field (DESIGN.md overrule 5), driven as a person's actions reach it: focus, typing, clear, Return, Cancel. Where the
/// field is drawn is what the renders judge (build/phase1, k1 and k2). The text-input engine is not running offscreen, so each action is
/// delivered as UIKit delivers it, through the bar's delegate.
@MainActor
@Suite(.serialized) struct Shell2SearchTests {
    private func panel() async throws -> (PanelHarness, UISearchBar, UISearchBarDelegate) {
        let h = try PanelHarness(["-IterPanel", "home"])
        #expect(await h.wait { h.descendants(UISearchBar.self).count == 1 }, "one search bar")
        let bar = try #require(h.descendants(UISearchBar.self).first)
        return (h, bar, try #require(bar.delegate, "the bar has a delegate"))
    }

    @Test func theFieldTakesFocusReportsItsTextAndClears() async throws {
        let (h, bar, delegate) = try await panel()
        let find = h.shell.models.find, nav = h.navigator

        delegate.searchBarTextDidBeginEditing?(bar)
        #expect(await h.wait { nav.isSearching && nav.detent == .large }, "focus shows Suggestions and raises the detent to large")

        bar.text = "arch"
        delegate.searchBar?(bar, textDidChange: "arch")
        #expect(await h.wait { find.text == "arch" }, "the text reaches the Find model")

        bar.text = ""
        delegate.searchBar?(bar, textDidChange: "")
        #expect(await h.wait { find.text.isEmpty }, "clearing empties the text")
        #expect(nav.isSearching, "and stays on Suggestions")

        delegate.searchBarCancelButtonClicked?(bar)
        #expect(await h.wait { nav.path.isEmpty }, "Cancel goes back to Home")
        #expect(nav.detent == .medium, "and puts the sheet back where it was")
    }

    @Test func returnShowsResultsAndTheirClearGoesHome() async throws {
        let (h, bar, delegate) = try await panel()
        let find = h.shell.models.find, nav = h.navigator
        delegate.searchBarTextDidBeginEditing?(bar)
        bar.text = "viewpoints near Canyonlands"
        delegate.searchBar?(bar, textDidChange: "viewpoints near Canyonlands")
        delegate.searchBarSearchButtonClicked?(bar)
        #expect(await h.wait { nav.path == [.results] && nav.detent == .medium }, "Return replaces Suggestions with Results and the sheet goes to medium")
        #expect(await h.wait { find.phase == .finished && find.rows.count == 2 })
        bar.text = ""
        delegate.searchBar?(bar, textDidChange: "")
        #expect(await h.wait { nav.path.isEmpty && find.rows.isEmpty }, "the clear on Results goes back to Home with the results gone")
    }

    @Test func theNavigatorsSearchRequestFocusesTheField() async throws {
        let (h, bar, _) = try await panel()
        h.window.makeKey()
        h.navigator.focusSearch()   // the iPad's Search button and ⌘F
        #expect(await h.wait { bar.isFirstResponder }, "the bar takes focus (what focus then does is the first test's)")
    }

    @Test func theBarsDelegateWritesNothingWhenTheNavigatorIsAlreadyInTheStateItAsksFor() async throws {
        let (h, bar, delegate) = try await panel()
        let nav = h.navigator
        delegate.searchBarTextDidBeginEditing?(bar)
        #expect(await h.wait { nav.isSearching && nav.detent == .large })
        let written = Flag()
        withObservationTracking { _ = nav.path; _ = nav.detent; _ = h.shell.models.find.text } onChange: { written.value = true }
        delegate.searchBarTextDidBeginEditing?(bar)   // focus again while Suggestions are up
        delegate.searchBar?(bar, textDidChange: "")   // an empty field emptied again
        #expect(!written.value, "a second focus and an empty change leave the path, the detent and the text alone")
    }

    /// G-A item 5: the trip page's Share did nothing, so it is not drawn until something answers it (a trip's Share is Send to iPhone and Export…); More is the one trailing item.
    @Test func aTripPageHasOnlyMoreAtItsTrailingEdgeAndNoCloseAndNoDeadShare() async throws {
        let (h, _, _) = try await panel()
        h.navigator.showTrip(try #require(h.shell.models.library.trips.first?.id))
        #expect(await h.wait { h.pages.count == 2 })
        let page = try #require(h.pages.last)
        let items = (page.navigationItem.rightBarButtonItems ?? []) + page.navigationItem.trailingItemGroups.flatMap(\.barButtonItems)
        let titles = items.map { $0.title ?? $0.accessibilityLabel ?? "" }
        #expect(titles.contains("More") && items.count == 1 && !titles.contains("Share") && !titles.contains("Close"), "the More menu alone: \(titles)")
    }

    @Test func theFieldIsOnTheRootPageOnlyAndAPushedCardHasBackAndShareAndNoClose() async throws {
        let (h, _, _) = try await panel()
        let place = try #require(h.shell.models.library.homePlaces.first?.id)
        h.navigator.showPlace(place)
        #expect(await h.wait { h.pages.count == 2 })
        let card = try #require(h.pages.last), root = try #require(h.pages.first)
        #expect(h.descendants(UISearchBar.self, of: card.view).isEmpty, "the pushed card has no field")
        #expect(!h.descendants(UISearchBar.self, of: root.view).isEmpty, "the root page has it")
        // The system's Back is the navigation controller's own; the bar's trailing items are what the page adds.
        let items = (card.navigationItem.rightBarButtonItems ?? []) + card.navigationItem.trailingItemGroups.flatMap(\.barButtonItems)
        let titles = items.map { $0.title ?? $0.accessibilityLabel ?? "" }
        #expect(titles.contains("Share"), "Share is at the trailing edge: \(titles)")
        #expect(!titles.contains("Close"), "and there is no Close: \(titles)")
        #expect(!card.navigationItem.hidesBackButton, "Back is the system's")
    }
}
