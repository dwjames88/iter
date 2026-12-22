import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// New Trip (DESIGN 2.1): Home's button and the place card's "New Trip…" ask `AppNavigator` for the sheet and the shell presents the
/// Library's New Trip sheet. What is proved here is the modifier over a plain view (the iPad's split view is such a view). What is NOT: the
/// iPhone, where the sheet is presented from inside the panel's own always-presented sheet; the hosted harness does not show that
/// presentation, and no simulator run has yet.
@MainActor
@Suite(.serialized) struct Shell2NewTripTests {
    /// The modifier presents the sheet over any view and takes the request with it; the iPad's split view is such a view.
    @Test func theModifierPresentsOverAPlainView() async throws {
        let h = try Shell2Harness(CGSize(width: 1180, height: 820), switches: ["-IterPanel", "home"]) { shell in Color.clear.shell2Sheets(shell) }
        h.navigator.present(.newTrip(templateID: nil, firstPlace: nil))
        #expect(await h.wait { h.presented.count == 1 }, "the modifier presents the sheet")
    }
}
