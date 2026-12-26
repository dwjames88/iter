#if os(macOS)
import Foundation
import Testing
import IterFeatures
import IterScreens
@testable import IterShell

/// The trip's actions on the Mac window (the lead, 26 Dec): Duplicate, Move to Folder and Delete from the sidebar row's context menu and the Trip menu, acting on the open trip and disabled with
/// none open; after Delete the window shows no trip and Undo brings it back, and it opens with its days. The sidebar's rows are read in the real system list, as `SidebarLibraryTests` does.
@MainActor
@Suite("Mac: a trip's actions (Trip menu, sidebar row)", .serialized, .timeLimit(.minutes(6))) struct TripActionsMacTests {
    private func rig() throws -> (shell: Shell2, trip: UUID, undo: UndoManager) {
        let shell = try ShellFixture.shell(["-IterPanel", "home"])
        let trip = try #require(shell.models.library.trips.first { $0.name == "Canyon Country" } ?? shell.models.library.trips.first).id
        let undo = UndoManager()
        undo.groupsByEvent = false
        shell.models.library.undoManager = undo
        return (shell, trip, undo)
    }

    /// The Trip menu's items act on the open trip and are disabled with none: `nil` is the disabled state (the menu bar's `.disabled(actions == nil)`), as Close Trip's is.
    @Test func theTripMenusActionsAreDisabledWithNoTripOpenAndActOnTheOpenOne() throws {
        let (shell, trip, undo) = try rig()
        defer { shell.navigator.closeTrip() }   // the trip's background work ends with the test
        #expect(Shell2Commands.tripActions(for: shell) == nil, "no trip open: Duplicate, Move to Folder and Delete are disabled")
        shell.select(.trip(trip))
        let actions = try #require(Shell2Commands.tripActions(for: shell), "a trip is open: they are enabled")
        let before = shell.models.library.trips.count
        let copy = try #require(actions.duplicate())
        #expect(shell.models.library.trips.count == before + 1 && undo.undoActionName == "Duplicate Trip")
        #expect(shell.navigator.split.trip == trip && copy != trip, "the copy is filed beside it, and the open trip stays open")
    }

    @Test func movingToAFolderAndNoFolderIsOneStepEach() throws {
        let (shell, trip, undo) = try rig()
        defer { shell.navigator.closeTrip() }
        shell.select(.trip(trip))
        let folder = shell.models.library.createFolder(name: "Road Trips", kind: .trips)
        undo.removeAllActions()
        let actions = try #require(Shell2Commands.tripActions(for: shell))
        #expect(actions.folders.map(\.id).contains(folder) && actions.currentFolder == nil)
        #expect(actions.move(toFolder: folder) && undo.undoActionName == "Move Trips")
        #expect(try #require(Shell2Commands.tripActions(for: shell)).currentFolder == folder, "the menu reads the check from the library")
        #expect(actions.move(toFolder: nil) && actions.currentFolder == nil)
    }

    /// Delete asks, Delete Trip deletes: the open trip closes so the window shows no trip (the content column goes, the sidebar is the library), and its row is out of the sidebar's list.
    /// One Undo brings the row back, and choosing it opens it with its days.
    @Test func deleteThenUndoBringsTheTripBackAndItOpensWithItsDays() async throws {
        let (shell, trip, undo) = try rig()
        defer { shell.navigator.closeTrip() }
        let library = shell.models.library
        let days = try #require(library.tripRow(id: trip)).dayCount
        #expect(days > 1)
        let closed = await SidebarLibraryTests.read(shell)
        shell.select(.trip(trip))
        let open = await SidebarLibraryTests.read(shell)
        #expect(open.rows == closed.rows + days, "the trip's days are under it: \(closed) then \(open)")

        let actions = try #require(Shell2Commands.tripActions(for: shell))
        actions.requestDelete()
        #expect(shell.navigator.tripDeleteRequest == trip && library.tripRow(id: trip) != nil, "Delete asks first and deletes nothing")
        #expect(actions.delete())
        #expect(shell.navigator.split.trip == nil && shell.sidebarSelection == nil && shell.navigator.tripDeleteRequest == nil, "no trip open: the window is the library")
        #expect(Shell2Commands.tripActions(for: shell) == nil, "and the Trip menu's items are disabled again")
        #expect(undo.undoActionName == "Delete Trip", "\(undo.undoActionName)")
        let gone = await SidebarLibraryTests.read(shell)
        #expect(gone.rows == closed.rows - 1, "the row is out of the sidebar: \(closed) then \(gone)")

        undo.undo(); library.refresh()   // Edit ▸ Undo (⌘Z)
        let back = await SidebarLibraryTests.read(shell)
        #expect(library.tripRow(id: trip) != nil && back.rows == closed.rows, "the row is back, closed: \(closed) then \(back)")
        shell.select(.trip(trip))
        let build = shell.models.buildModel(for: trip)
        let opened = await SidebarLibraryTests.read(shell)
        #expect(shell.navigator.split.trip == trip && opened.rows == closed.rows + days, "it opens with its days: \(closed) then \(opened)")
        #expect(build.header != nil && build.dayItems.count == days, "and the trip is found, not \"Trip not found\": \(String(describing: build.header)), \(build.dayItems.count) days")
    }
}
#endif
