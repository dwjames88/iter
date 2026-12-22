import Foundation
import Testing
@testable import IterScreens

/// The search prompt (DESIGN 2.1, R7-1): one string at every detent, on every platform, in every locale the screens are drawn in.
@MainActor @Suite struct PanelPromptTests {
    @Test func thePromptIsOneStringInEveryLocaleTheScreensAreDrawnIn() {
        for id in ["en_US", "en_US@hours=h23", "en_GB", "de_DE"] {
            #expect(PanelSearchPrompt.text(locale: Locale(identifier: id)) == "Search or plan a trip", "\(id)")
        }
    }
}
