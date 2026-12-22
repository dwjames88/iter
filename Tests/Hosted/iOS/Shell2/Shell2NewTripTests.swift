import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// New Trip, from Home's button (DESIGN 2.1): the button asks `AppNavigator` for the sheet and the shell presents the Library's New Trip
/// sheet over the panel's own. (The harness cannot press the button: SwiftUI builds no accessibility tree in an offscreen window. The
/// request below is exactly what its action sends.)
@MainActor
@Suite(.serialized) struct Shell2NewTripTests {
    @Test func theNewTripRequestPresentsASheetOverThePanelAndDismissingItClearsTheRequest() async throws {
        let h = try PhoneHarness(["-IterPanel", "home"])
        #expect(await h.wait { h.presented.count == 1 }, "the panel's own sheet is the only one: \(h.presented.count)")
        h.navigator.present(.newTrip(templateID: nil, firstPlace: nil))
        #expect(await h.wait { h.presented.count == 2 }, "the New Trip sheet is presented over it: \(h.presented.count)")
        h.navigator.sheet = nil
        #expect(await h.wait { h.presented.count == 1 }, "and goes when the request does")
    }

    @Test func aPlaceCardsNewTripAsksForTheSameSheet() async throws {
        let h = try PhoneHarness(["-IterPanel", "home"])
        let place = try #require(h.shell.models.library.homePlaces.first)
        h.navigator.present(.newTrip(templateID: nil, firstPlace: place.id))
        #expect(await h.wait { h.presented.count == 2 }, "the sheet, with a first stop")
    }
}
