import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterScreens
@testable import Iter

/// The search prompt on the phone (DESIGN 2.1, R7-1): "Search or plan a trip", one string at every detent, never shortened.
@MainActor
@Suite(.serialized) struct Shell2PromptTests {
    /// The sheet's inset pill at the small detent holds the top row in the screen's width less the system's inset on each side: 28 pt,
    /// measured on the iPhone 17 Pro shot of Home at small, iOS 26.5 (the pill is 346 pt of 402).
    static let pillInset: CGFloat = 28

    @Test(arguments: [CGFloat(402), 375]) func thePromptIsOneStringAndFitsTheSmallDetentsPillWhole(_ screen: CGFloat) async throws {
        let h = try Shell2Harness(CGSize(width: screen - 2 * Self.pillInset, height: 120), switches: ["-IterPanel", "home"]) { SheetPanel(shell: $0) }
        #expect(await h.wait { h.descendants(UISearchBar.self).count == 1 }, "one search bar")
        let bar = try #require(h.descendants(UISearchBar.self).first)
        #expect(bar.placeholder == "Search or plan a trip", "one string, at every detent")
        h.window.layoutIfNeeded()
        let field = bar.searchTextField
        let font = try #require(field.font)
        let needed = ("Search or plan a trip" as NSString).size(withAttributes: [.font: font]).width
        let room = field.placeholderRect(forBounds: field.bounds).width
        #expect(needed <= room, "the prompt is \(needed) pt wide and the field leaves \(room) pt: it is not shortened")
    }
}
