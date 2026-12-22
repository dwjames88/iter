import AppKit
import Testing
import IterFeatures
@testable import Iter

/// The search prompt on the Mac (DESIGN 2.1, R7-1): the sidebar's field says the phone's words.
@MainActor
@Suite(.serialized) struct Shell2PromptTests {
    @Test func theSidebarsFieldSaysWhatThePhonesSays() async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "home"])
        #expect(await h.wait { h.views.contains { $0 is NSSearchField } }, "the sidebar has its field")
        let field = try #require(h.views.compactMap { $0 as? NSSearchField }.first)
        #expect(await h.wait { (field.placeholderString ?? field.placeholderAttributedString?.string) == "Search or plan a trip" },
                "one string: \(field.placeholderString ?? "nil") / \(field.placeholderAttributedString?.string ?? "nil")")
    }
}
