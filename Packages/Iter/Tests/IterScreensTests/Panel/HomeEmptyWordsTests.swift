import Foundation
import Testing
@testable import IterScreens

/// The empty library's sentence (REVIEW-12 finding 21): the phone's gesture is not on the Mac.
@Suite("Empty library words") struct HomeEmptyWordsTests {
    let us = Locale(identifier: "en_US")

    @Test func aTouchDeviceKeepsTheSentenceWithTheGesture() {
        #expect(HomeEmptyWords.description(touch: true, locale: us) == "Plan a trip, search for a place, or touch and hold the map to drop a pin.")
    }

    @Test func theMacSaysOnlyWhatItCanDo() {
        let words = HomeEmptyWords.description(touch: false, locale: us)
        #expect(words == "Plan a trip or search for a place.")
        #expect(!words.localizedCaseInsensitiveContains("touch") && !words.localizedCaseInsensitiveContains("hold") && !words.localizedCaseInsensitiveContains("pin"))
    }

    @Test func theDeviceChoosesByPlatform() {
        #if os(macOS)
        #expect(!HomeEmptyWords.deviceHasTouch)
        #else
        #expect(HomeEmptyWords.deviceHasTouch)
        #endif
    }
}
