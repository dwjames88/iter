import AppKit
import Testing
import IterFeatures
import IterShell
@testable import Iter

/// What the new Mac window gives the library and the toolbar (DESIGN 2.10, section 8, Edit): the window's undo manager reaches the library, and
/// the Add menu's New Trip… presents the sheet. (The harness cannot press a menu item: an offscreen window builds no accessibility tree. The
/// request below is exactly what the item's action sends: both read one table, `Shell2Commands`.)
@MainActor
@Suite(.serialized) struct Shell2HostTests {
    @Test func theWindowGivesTheLibraryItsOwnUndoManagerAndAnEditRegistersOnIt() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), [])
        let library = h.shell.models.library
        #expect(await h.wait { library.undoManager != nil }, "the window handed the library its manager when it appeared")
        let manager = try #require(library.undoManager)
        #expect(manager === h.window.undoManager, "and it is the window's own")
        let trip = try #require(library.trips.first)
        let store = h.shell.models.container.library   // read from the store: the model's list is refreshed by its own edits, not by an undo
        #expect(!manager.canUndo)
        library.renameTrip(trip.id, to: "Renamed in the window")
        #expect(manager.canUndo, "the edit registered an undo step on the window's manager")
        manager.undo()
        #expect(store.trips.trip(id: trip.id)?.name == trip.name, "Undo takes it back")
        #expect(manager.canRedo)
        manager.redo()
        #expect(store.trips.trip(id: trip.id)?.name == "Renamed in the window", "and Redo puts it back")
    }

    @Test func theAddMenusNewTripPresentsTheNewTripSheet() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        #expect(await h.wait { h.sidebarWidth > 0 })
        #expect(h.window.attachedSheet == nil)
        let newTrip = try #require(Shell2Commands.add.first { $0.title == "New Trip…" })
        #expect(newTrip.isEnabled)
        newTrip.perform(on: h.navigator)
        #expect(await h.wait { h.window.attachedSheet != nil }, "the New Trip sheet is on the window")
        h.navigator.sheet = nil
        #expect(await h.wait { h.window.attachedSheet == nil })
    }

    @Test func everyOtherToolbarCommandIsDisabledWithItsOwnerNamed() {
        for command in Shell2Commands.add.filter({ $0.title != "New Trip…" }) + Shell2Commands.tripShare {
            #expect(!command.isEnabled && command.owner != nil, "\(command.title)")
        }
    }

    @Test func theWindowsCostModelsUndoInThatWindow() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), [])
        #expect(await h.wait { h.shell.models.undoManager != nil }, "the window handed its models its manager when it appeared")
        let trip = try #require(h.shell.models.library.trips.first)
        let costs = try #require(h.shell.models.costsModel(for: trip.id), "the sample's container has a costs store")
        #expect(costs.undoManager === h.window.undoManager && costs.undoManager != nil, "the cost model's manager is the window's own")
        let manager = try #require(h.window.undoManager)
        #expect(!manager.canUndo)
        #expect(costs.setYourPrice("3.25") == .saved)
        #expect(manager.canUndo, "a cost edit is on this window's Undo")
    }
}
