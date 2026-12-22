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
    /// What UIKit shows of the form: it is a `NavigationStack` of its own (Cancel, Create) over the panel's, so a second navigation controller.
    private func stacks(_ h: PhoneHarness) -> Int { h.controllers(UINavigationController.self).count }

    @Test func theNewTripRequestFillsThePanelsSheetWithTheFormAndClearingItGivesThePanelBack() async throws {
        let h = try PhoneHarness(["-IterPanel", "home", "-IterSheetDetent", "small"])
        #expect(await h.wait { h.presented.count == 1 }, "the panel's own sheet is up: \(h.presented.count)")
        let before = stacks(h)
        h.navigator.present(.newTrip(templateID: nil, firstPlace: nil))
        #expect(h.navigator.detent == .large, "the sheet goes large for the form")
        #expect(await h.wait { stacks(h) > before }, "the form's own navigation stack is in the sheet: \(before) stacks before, \(stacks(h)) after")
        h.navigator.sheet = nil
        #expect(await h.wait { stacks(h) == before }, "and the panel is back when the request goes: \(stacks(h))")
    }

    @Test func aPlaceCardsNewTripAsksForTheSameForm() async throws {
        let h = try PhoneHarness(["-IterPanel", "home"])
        #expect(await h.wait { h.presented.count == 1 })
        let before = stacks(h)
        let place = try #require(h.shell.models.library.homePlaces.first)
        h.navigator.present(.newTrip(templateID: nil, firstPlace: place.id))
        #expect(await h.wait { stacks(h) > before }, "the form, with a first stop")
    }

    /// The iPad presents it as a sheet from its split view, as the modifier does over any view.
    @Test func theModifierPresentsOverAPlainView() async throws {
        let h = try Shell2Harness(CGSize(width: 1180, height: 820), switches: ["-IterPanel", "home"]) { shell in Color.clear.shell2Sheets(shell) }
        h.navigator.present(.newTrip(templateID: nil, firstPlace: nil))
        #expect(await h.wait { h.presented.count == 1 }, "the modifier presents the sheet")
        h.navigator.sheet = nil
    }
}
