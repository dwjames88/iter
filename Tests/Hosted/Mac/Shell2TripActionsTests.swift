import AppKit
import Testing
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// A trip's actions in the Mac window (the lead, 26 Dec: with the round More button gone, the window had no way to duplicate, file or delete a trip). The sidebar row's context menu and the Trip
/// menu both run `SidebarTripActions`; Delete asks in the window's own confirmation, whether or not the sidebar shows the trip. A hosted window cannot press a menu item or right-click (it builds no
/// accessibility tree and takes no clicks): what is pressed here is what the items call.
@MainActor
@Suite("Mac window: a trip's actions", .serialized) struct Shell2TripActionsTests {
    private static let size = CGSize(width: 1280, height: 820)

    /// Delete asks in a sheet of the window for a trip that is not open (a sidebar row's menu), and Cancel closes it and deletes nothing.
    @Test func deleteFromARowAsksInTheWindowAndCancelDeletesNothing() async throws {
        let h = try Window2Harness(Self.size, ["-IterPanel", "home"])
        let trip = try #require(h.shell.models.library.trips.first).id
        #expect(h.navigator.split.trip == nil && h.window.attachedSheet == nil)
        let actions = SidebarTripActions(models: h.shell.models, tripID: trip)
        actions.requestDelete()
        #expect(await h.wait { h.window.attachedSheet != nil }, "the confirmation is a sheet of the window, with no trip open and the request for a trip that is not")
        actions.cancelDelete()
        #expect(await h.wait { h.window.attachedSheet == nil }, "Cancel closes it")
        #expect(h.shell.models.library.tripRow(id: trip) != nil && h.navigator.tripDeleteRequest == nil, "and deletes nothing")
    }

    /// Delete on the open trip: the window shows no trip (the content column is 0 wide, the sidebar is the library); Edit ▸ Undo, the window's own manager, brings the row back, and choosing it
    /// opens the column with its days.
    @Test func deletingTheOpenTripShowsNoTripAndUndoBringsItBackToOpen() async throws {
        let h = try Window2Harness(Self.size, ["-IterPanel", "trip"])
        let library = h.shell.models.library
        let trip = try #require(h.navigator.split.trip)
        #expect(await h.wait { h.contentWidth > 0 && h.sidebarWidth > 0 }, "the trip is open: the sidebar and the content column")
        let manager = try #require(await h.wait { library.undoManager != nil } ? library.undoManager : nil, "the window gave the library its manager")
        #expect(manager === h.window.undoManager)

        let actions = try #require(Shell2Commands.tripActions(for: h.shell))
        actions.requestDelete()
        #expect(await h.wait { h.window.attachedSheet != nil }, "Delete asks in a sheet of the window")
        #expect(actions.delete())
        #expect(await h.wait { h.window.attachedSheet == nil }, "the confirmation is answered")
        #expect(await h.wait { h.contentWidth == 0 && h.sidebarWidth > 0 }, "no trip: the content column is gone and the sidebar is the library: content \(h.contentWidth), sidebar \(h.sidebarWidth)")
        #expect(h.navigator.split.trip == nil && library.tripRow(id: trip) == nil)
        #expect(manager.undoActionName == "Delete Trip", "\(manager.undoActionName)")

        manager.undo()   // Edit ▸ Undo
        library.refresh()
        #expect(await h.wait { library.tripRow(id: trip) != nil }, "Undo brings the trip back")
        #expect(h.navigator.split.trip == nil, "closed, as the library has it")
        h.shell.select(.trip(trip))
        #expect(await h.wait { h.contentWidth > 0 }, "choosing it opens the content column")
        let build = h.shell.models.buildModel(for: trip)
        #expect(await h.wait { build.header != nil && !build.dayItems.isEmpty }, "with its days, not \"Trip not found\": \(String(describing: build.header)) \(build.dayItems.count)")
    }
}
