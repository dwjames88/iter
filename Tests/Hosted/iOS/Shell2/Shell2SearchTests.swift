import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterScreens
@testable import Iter

/// The two search-field routes of the iPhone sheet (DESIGN.md overrule 5), driven as a person's actions reach them: focus, typing,
/// clear, Return, Cancel. What each route reports to the Find model and the navigator is the same; where the field is drawn is what the
/// renders judge (build/phase1, k1 and k2).
@MainActor
@Suite(.serialized) struct Shell2SearchTests {
    /// A short description of every view of the window and the presented controllers, for a failure message.
    private func dump(_ h: PanelHarness) -> String {
        func lines(_ view: UIView, _ depth: Int) -> [String] {
            [String(repeating: " ", count: depth) + String(describing: type(of: view))] + (depth < 14 ? view.subviews.flatMap { lines($0, depth + 1) } : [])
        }
        return ([h.window] + h.presented.map(\.view)).flatMap { lines($0, 0) }.joined(separator: "\n")
    }

    /// The four actions of the field (focus, text, clear, Cancel) through the hosted `UISearchBar`. The text-input engine is not running
    /// offscreen, so each is delivered as UIKit delivers it, through the bar's delegate.
    ///
    /// The system route cannot be driven this way: with a real first responder and real typed text (`insertText`) its field holds the text,
    /// but SwiftUI's search binding and focus never move, on iOS 26.5 or 27.2, because a search controller is only activated by a running
    /// scene. Both routes run the same four functions (`SheetSearchField.focus/submit/clear/cancel`), which this test covers, and the
    /// launch of `-IterPanel suggest` (k2-system-*.png) shows the system field focused with its keyboard and its text.
    private func exercise(_ route: String) async throws {
        let h = try PanelHarness(["-IterPanel", "home", "-IterSearchField", route])
        let find = h.shell.models.find, nav = h.navigator
        #expect(await h.wait { h.descendants(UISearchBar.self).count == 1 }, "\(route): one search bar\n\(dump(h))")
        let bar = try #require(h.descendants(UISearchBar.self).first)
        let delegate = try #require(bar.delegate, "\(route): the bar has a delegate")

        delegate.searchBarTextDidBeginEditing?(bar)
        #expect(await h.wait { nav.isSearching && nav.detent == .large }, "\(route): focus shows Suggestions and raises the detent to large")

        bar.text = "arch"
        delegate.searchBar?(bar, textDidChange: "arch")
        #expect(await h.wait { find.text == "arch" }, "\(route): the text reaches the Find model")

        bar.text = ""
        delegate.searchBar?(bar, textDidChange: "")
        #expect(await h.wait { find.text.isEmpty }, "\(route): clearing empties the text")
        #expect(nav.isSearching, "\(route): and stays on Suggestions")

        delegate.searchBarCancelButtonClicked?(bar)
        #expect(await h.wait { nav.path.isEmpty }, "\(route): Cancel goes back to Home")
        #expect(nav.detent == .medium, "\(route): and puts the sheet back where it was")
    }

    @Test func theHostedFieldTakesFocusReportsItsTextAndClears() async throws { try await exercise("hosted") }

    @Test func theSystemFieldIsOneFieldAtTheRootOfTheStack() async throws {
        let h = try PanelHarness(["-IterPanel", "home", "-IterSearchField", "system"])
        #expect(await h.wait { !h.descendants(UISearchTextField.self).isEmpty }, "a search field\n\(dump(h))")
        #expect(h.descendants(UISearchTextField.self).count == 1, "one field, not one per page")
        #expect(h.pages.first?.navigationItem.searchController != nil, "it belongs to the root page's navigation item")
    }

    /// Return and the clear on Results, on the hosted route. The system route's Return reaches `submit()` through SwiftUI's `onSubmit`, which only
    /// the text-input engine's real Return key fires (the bar's delegate, the field's delegate and the field's actions were each tried and
    /// none of them does); both routes call the same `submit()` and `clear()`.
    @Test func returnShowsResultsAndTheirClearGoesHome() async throws {
        let h = try PanelHarness(["-IterPanel", "home", "-IterSearchField", "hosted"])
        let find = h.shell.models.find, nav = h.navigator
        #expect(await h.wait { h.descendants(UISearchBar.self).count == 1 })
        let bar = try #require(h.descendants(UISearchBar.self).first)
        let delegate = try #require(bar.delegate)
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

    @Test func theHostedFieldIsGoneOnAPushedCard() async throws {
        let h = try PanelHarness(["-IterPanel", "home", "-IterSearchField", "hosted"])
        #expect(await h.wait { h.descendants(UISearchBar.self).count == 1 }, "one search bar\n\(dump(h))")
        let place = try #require(h.shell.models.library.homePlaces.first?.id)
        h.navigator.showPlace(place)
        #expect(await h.wait { h.pages.count == 2 })
        let card = try #require(h.pages.last)
        #expect(h.descendants(UISearchBar.self, of: card.view).isEmpty, "the pushed card has no field")
        #expect(!h.descendants(UISearchBar.self, of: try #require(h.pages.first).view).isEmpty, "the root page has it")
    }

    @Test func theSystemFieldIsGoneOnAPushedCard() async throws {
        let h = try PanelHarness(["-IterPanel", "home", "-IterSearchField", "system"])
        #expect(await h.wait { h.pages.count == 1 && h.pages.first?.navigationItem.searchController != nil }, "the root page has the field\n\(dump(h))")
        let place = try #require(h.shell.models.library.homePlaces.first?.id)
        h.navigator.showPlace(place)
        #expect(await h.wait { h.pages.count == 2 })
        #expect(h.pages.last?.navigationItem.searchController == nil, "the pushed card has none")
    }
}
