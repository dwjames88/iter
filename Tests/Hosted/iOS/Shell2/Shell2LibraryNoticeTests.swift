import Foundation
import Testing
import IterFeatures
@testable import Iter

/// Share Library on the phone says what the file holds before he sends it (R18-8). The button is a row of the Trips toolbar's More menu, so the
/// line is the inert row directly under it; a menu cannot be opened headless, so how it looks is a hand-check, not run.
@MainActor
@Suite("Library notice (iPhone)") struct Shell2LibraryNoticeTests {
    @Test func shareLibraryCarriesTheLineAndTheLineIsTheOneInIterFeatures() {
        #expect(ShareLibraryButton.notice == "Includes booking links, confirmation numbers and stay notes.")
        #expect(ShareLibraryButton.notice == LibraryFileNotice.text, "one string in one place")
    }
}
