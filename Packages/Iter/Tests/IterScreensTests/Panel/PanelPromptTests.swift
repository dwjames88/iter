import Foundation
import Testing
@testable import IterScreens

/// The search prompt (DESIGN 2.1, R7-1): one string at every detent and on every platform. No localisation exists yet, so this pins the literal and
/// that no locale changes it; the hosted tests pin where it is drawn.
@MainActor @Suite struct PanelPromptTests {
    @Test func thePromptIsTheOneLiteralWhateverLocaleTheScreenIsDrawnIn() {
        for id in ["en_US", "en_US@hours=h23", "en_GB", "de_DE"] {
            #expect(PanelSearchPrompt.text(locale: Locale(identifier: id)) == "Search or plan a trip", "\(id)")
        }
    }
}
