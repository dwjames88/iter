import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// The More menu beside the search field (UNWIRED-INVENTORY class 1, row 13): Settings, Sources & Credits and Import… open something, and Score Legend, which has
/// no screen on the iPhone, is not in the menu. What is proved here: Settings and Sources & Credits are each presented as a sheet over the panel, Import… asks for the file importer, and where there is no old
/// shell (the Settings model the existing screens read) the menu has no Settings and no Sources & Credits. What is NOT: a tap on the menu's item (the system draws
/// the menu), Done closing the sheet (the offscreen window keeps the controller), and the file importer's own sheet.
@MainActor
@Suite(.serialized) struct Shell2MoreMenuTests {
    private static let size = CGSize(width: 402, height: 874)

    /// The presenter Shell2Root makes: over the new shell's library, with the old shell made from the same container.
    private func presenter(_ shell: Shell2, withOldShell: Bool = true) -> MoreMenuPresenter {
        MoreMenuPresenter(library: shell.models.library, legacy: withOldShell ? IOSShell(container: shell.models.container) : nil)
    }

    @Test func settingsIsPresentedAsASheetOverThePanel() async throws {
        var made: MoreMenuPresenter?
        let h = try Shell2Harness(Self.size, switches: ["-IterPanel", "home"]) { shell in
            let more = presenter(shell)
            made = more
            return SheetPanel(shell: shell).environment(\.morePresenter, more)
        }
        let more = try #require(made)
        let settings = try #require(more.actions.settings, "the menu has a Settings action where the old shell exists")
        #expect(h.presented.isEmpty && more.sheet == nil)
        settings()   // what the menu's Settings runs
        #expect(more.sheet == .settings)
        #expect(await h.wait { h.presented.count == 1 }, "Settings is presented as a sheet: \(h.presented.count)")
        // Done sets `more.sheet = nil`. Whether the offscreen window then drops the presented controller is NOT asserted: a first run waited five seconds for it and the
        // window still held the sheet, which this harness does not show to be the app (a dismissal animates on a display the offscreen window does not have).
    }

    @Test func sourcesAndCreditsIsItsOwnSheetAndImportAsksForTheFile() async throws {
        var made: MoreMenuPresenter?
        let h = try Shell2Harness(Self.size, switches: ["-IterPanel", "home"]) { shell in
            let more = presenter(shell)
            made = more
            return SheetPanel(shell: shell).environment(\.morePresenter, more)
        }
        let more = try #require(made)
        let sources = try #require(more.actions.sourcesAndCredits, "the menu has a Sources & Credits action where the old shell exists")
        sources()   // what the menu's Sources & Credits runs
        #expect(more.sheet == .sources)
        #expect(await h.wait { h.presented.count == 1 }, "Sources & Credits is presented as a sheet")
        #expect(!more.sharing.showsImporter)
        let importTrips = try #require(more.actions.importTrips, "Import… needs only the library")
        importTrips()   // what the menu's Import… runs
        #expect(more.sharing.showsImporter, "Import… asks the Sharing center for the file importer")
        #expect(more.actions.scoreLegend == nil, "no Score Legend screen exists on the iPhone, so the menu does not offer one")
    }

    @Test func withoutTheOldShellTheMenuHasNoSettingsAndNoSources() throws {
        let h = try Shell2Harness(Self.size, switches: ["-IterPanel", "home"]) { SheetPanel(shell: $0) }
        let more = presenter(h.shell, withOldShell: false)
        #expect(more.actions.settings == nil && more.actions.sourcesAndCredits == nil && more.actions.scoreLegend == nil)
        #expect(more.actions.importTrips != nil && !more.actions.isEmpty, "Import… needs only the library")
    }
}
