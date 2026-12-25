import Foundation
import Testing
import IterFeatures
@testable import IterShell

/// The Mac window's title and where its Garage lives (REVIEW-12 findings 17 and 9).
@MainActor
@Suite("Window title and Garage place") struct Shell2WindowTitleTests {
    @Test func withNoTripOpenTheTitleIsSearchNeverFind() {
        let us = Locale(identifier: "en_US")
        #expect(Shell2WindowTitle.text(tripName: nil, locale: us) == "Search", "DESIGN 2.10: the title is the context, \"Search\"; 0.1 retires \"Find\"")
        #expect(Shell2WindowTitle.text(tripName: "Montana Loop", locale: us) == "Montana Loop", "an open trip's own name")
        #expect(Shell2WindowTitle.text(tripName: nil, locale: us) != "Find")
    }

    @Test func theMacKeepsItsGarageInSettingsAndThePhoneInThePanel() throws {
        let shell = try ShellFixture.shell()
        #if os(macOS)
        #expect(shell.navigator.garageLivesInSettings)
        #else
        #expect(!shell.navigator.garageLivesInSettings)
        #endif
    }

    @Test func aLaunchAtTheGarageOnTheMacOpensNoLevel() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "garage"])
        #if os(macOS)
        #expect(shell.navigator.path.isEmpty && shell.navigator.settingsGarageRequest == 1, "the window asks for Settings ▸ Garage")
        #else
        #expect(shell.navigator.path == [.garage])
        #endif
    }
}
