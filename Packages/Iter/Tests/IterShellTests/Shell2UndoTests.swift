import Foundation
import Testing
import IterFeatures
import IterModel
@testable import IterShell

/// Undo and Redo of library edits in the new shells (DESIGN section 8, Edit; 2.5 acceptance 6; R14-3): each window gives the library its
/// own undo manager, the key window's is the one an edit registers on, and an edit is undone in the window that made it.
@MainActor
@Suite("Shell2 undo") struct Shell2UndoTests {
    /// A manager that groups only where the code groups (as a window's does not inside a test's run loop).
    static func manager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        return manager
    }

    /// The id of the trip with this name, read from the store itself (the model's list is refreshed by its own edits, not by an undo).
    static func trip(_ shell: Shell2, _ name: String) -> UUID? { shell.models.container.library.trips.all().first { $0.name == name }?.id }

    @Test func aNewShellHasNoUndoManagerOfItsOwn() throws {
        let shell = try ShellFixture.shell()
        #expect(shell.models.library.undoManager == nil, "nothing registers an undo until a window gives the library its manager")
        let id = try #require(shell.models.library.trips.first?.id)
        shell.models.library.renameTrip(id, to: "Edited")
        #expect(Self.trip(shell, "Edited") == id, "the edit itself works, it is only not undoable")
    }

    @Test func undoTakesBackTheEditAndRedoPutsItBack() throws {
        let shell = try ShellFixture.shell()
        let manager = Self.manager()
        shell.adoptUndoManager(manager)
        let id = try #require(shell.models.library.trips.first?.id)
        let before = try #require(shell.models.library.trips.first { $0.id == id }?.name)
        shell.models.library.renameTrip(id, to: "Edited")
        #expect(Self.trip(shell, "Edited") == id)
        #expect(manager.canUndo)
        manager.undo()
        #expect(Self.trip(shell, before) == id && Self.trip(shell, "Edited") == nil, "undone")
        #expect(manager.canRedo)
        manager.redo()
        #expect(Self.trip(shell, "Edited") == id, "and back")
    }

    @Test func twoWindowsOnOneContainerEachUndoTheirOwnEditAndRedoPutsItBack() throws {
        let container = try AppContainer.live(options: ShellFixture.options(), bundleID: "com.dwjames.iter.render", environment: [:])
        let a = Shell2(container: container), b = Shell2(container: container)
        let managerA = Self.manager(), managerB = Self.manager()
        let tripA = try #require(a.models.library.trips.first?.id)
        let tripB = container.library.trips.create(name: "Second Trip", startDay: LocalDay(iso: "2027-03-10")!, dayCount: 2).id
        let originalA = try #require(container.library.trips.trip(id: tripA)?.name)
        func name(_ id: UUID) -> String? { container.library.trips.trip(id: id)?.name }

        // Window A is key and renames its trip; then window B is key and renames its own.
        a.adoptUndoManager(managerA)
        a.models.library.renameTrip(tripA, to: "Renamed in A")
        b.adoptUndoManager(managerB)
        b.models.library.renameTrip(tripB, to: "Renamed in B")
        #expect(managerA.canUndo && managerB.canUndo, "each window's manager holds its own edit")

        // Window A is key again: its Undo takes back its edit and leaves B's, and its Redo puts it back.
        a.adoptUndoManager(managerA)
        managerA.undo()
        #expect(name(tripA) == originalA, "A's edit is undone")
        #expect(name(tripB) == "Renamed in B", "and B's is not")
        #expect(managerA.canRedo)
        managerA.redo()
        #expect(name(tripA) == "Renamed in A", "A's Redo puts it back")

        // Window B is key: its Undo takes back its own.
        b.adoptUndoManager(managerB)
        managerB.undo()
        #expect(name(tripB) == "Second Trip", "B's edit is undone in B")
        #expect(name(tripA) == "Renamed in A", "and A's stays")
        managerB.redo()
        #expect(name(tripB) == "Renamed in B")
    }

    @Test func aWindowWithNoManagerLeavesTheKeyWindowsInPlace() throws {
        let shell = try ShellFixture.shell()
        let manager = Self.manager()
        shell.adoptUndoManager(manager)
        shell.adoptUndoManager(nil)   // a window not in a window yet, or one whose manager is gone
        #expect(shell.models.library.undoManager === manager, "nil never replaces a manager that is there")
    }

    @Test func aWindowsCostModelsKeepThatWindowsManagerWhateverWindowIsKey() throws {
        let container = try AppContainer.live(options: ShellFixture.options(), bundleID: "com.dwjames.iter.render", environment: [:])
        let a = Shell2(container: container), b = Shell2(container: container)
        let managerA = Self.manager(), managerB = Self.manager()
        let tripID = try #require(a.models.library.trips.first?.id)
        let costsA = try #require(a.models.costsModel(for: tripID))
        a.adoptUndoManager(managerA)
        b.adoptUndoManager(managerB)   // B is key now: the library holds B's manager
        #expect(a.models.library.undoManager === managerB)
        #expect(costsA.undoManager === managerA, "A's cost model still undoes in A")
        let costsB = try #require(b.models.costsModel(for: tripID))
        #expect(costsB.undoManager === managerB)
        a.adoptUndoManager(managerA)   // A becomes key again
        #expect(costsA.undoManager === managerA && costsB.undoManager === managerB)
        a.adoptUndoManager(nil)
        #expect(costsA.undoManager === managerA, "a nil never replaces it")
    }
}
