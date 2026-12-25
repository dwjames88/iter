import Foundation
import Testing
import IterFeatures
@testable import IterShell

/// The Mac toolbar's menus (DESIGN 2.10, section 8): no command that does nothing. New Trip… asks for the sheet; every command nobody has
/// wired yet is disabled, not hidden, and names who wires it.
@MainActor
@Suite("Shell2 commands") struct Shell2CommandsTests {
    @Test func theAddMenuHasTheDesignsThreeInOrder() {
        #expect(Shell2Commands.add.map(\.title) == ["New Trip…", "New Folder", "Drop Pin"])
    }

    @Test func newTripAsksForTheNewTripSheet() throws {
        let navigator = AppNavigator()
        let newTrip = try #require(Shell2Commands.add.first { $0.title == "New Trip…" })
        #expect(newTrip.isEnabled)
        newTrip.perform(on: navigator)
        #expect(navigator.sheet == .newTrip(templateID: nil, firstPlace: nil))
    }

    @Test func everyOtherCommandIsDisabledAndDoesNothingAndNamesItsOwner() {
        let navigator = AppNavigator()
        let untouched = AppNavigator()   // what a navigator no command has touched looks like
        let others = Shell2Commands.add.filter { $0.title != "New Trip…" } + Shell2Commands.tripShare
        #expect(others.map(\.title) == ["New Folder", "Drop Pin", "Send to iPhone…", "Export…"])
        for command in others {
            #expect(!command.isEnabled, "\(command.title)")
            #expect(command.owner?.isEmpty == false, "\(command.title) says who wires it")
            command.perform(on: navigator)
            #expect(navigator.sheet == nil && navigator.route == untouched.route && navigator.path == untouched.path, "\(command.title) did nothing")
        }
    }

    @Test func theTripShareMenuHasSendAndExportInOrder() {
        #expect(Shell2Commands.tripShare.map(\.title) == ["Send to iPhone…", "Export…"])
    }

    /// File ▸ Close Trip: disabled with no trip open; with one open it does what the sidebar's triangle does and closes it.
    @Test func closeTripIsDisabledWithNoTripOpenAndClosesTheOpenOne() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "home"])
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        #expect(Shell2Commands.closeTrip(for: shell) == nil, "no trip open: the menu item is disabled")
        let trip = try #require(shell.models.library.trips.first).id
        shell.select(.trip(trip))
        #expect(shell.navigator.split.trip == trip)
        let close = try #require(Shell2Commands.closeTrip(for: shell), "a trip is open: the menu item is enabled")
        close()
        #expect(shell.navigator.split.trip == nil, "the trip is closed")
        #expect(Shell2Commands.closeTrip(for: shell) == nil, "and the item is disabled again")
    }
}
