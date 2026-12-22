import AppKit
import Testing
import IterFeatures
@testable import Iter

/// New Trip, from Home's button (DESIGN 2.1): the button asks `AppNavigator` for the sheet and the window presents the Library's New Trip
/// sheet. (The harness cannot press the button: an offscreen window builds no accessibility tree. The request below is exactly what its
/// action sends.)
@MainActor
@Suite(.serialized) struct Shell2NewTripTests {
    @Test func theNewTripRequestPresentsASheetOnTheWindowAndDismissingItClearsTheRequest() async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "home"])
        #expect(await h.wait { h.sidebarWidth > 0 })
        #expect(h.window.attachedSheet == nil)
        h.navigator.present(.newTrip(templateID: nil, firstPlace: nil))
        #expect(await h.wait { h.window.attachedSheet != nil }, "the New Trip sheet is on the window")
        h.navigator.sheet = nil
        #expect(await h.wait { h.window.attachedSheet == nil }, "and goes when the request does")
    }
}
