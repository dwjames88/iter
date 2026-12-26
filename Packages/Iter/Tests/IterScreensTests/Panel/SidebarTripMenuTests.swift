import Foundation
import Testing
@testable import IterFeatures
@testable import IterScreens

/// The Mac sidebar's context menu on a trip row (the lead, 26 Dec: the round More button is gone on the Mac, so a trip had no way to be duplicated, filed or deleted): the iPhone trip More menu's
/// items, in its order, with its words and symbols, and a divider before the destructive one. No new word.
@MainActor @Suite("Sidebar: a trip row's context menu") struct SidebarTripMenuTests {
    private let us = TimelineLines.us
    typealias Entry = SidebarTripMenuEntry

    private func titles(_ entries: [Entry]) -> [String] { entries.map { if case .item(let item) = $0 { item.title } else { "—" } } }

    @Test func theMenuIsTheIPhonesInItsOrderWithADividerBeforeDelete() {
        #expect(titles(Entry.entries(hasTripSettings: true, locale: us)) == ["Trip Settings…", "Duplicate", "Move to Folder", "—", "Delete"])
        #expect(titles(Entry.entries(hasTripSettings: false, locale: us)) == ["Duplicate", "Move to Folder", "—", "Delete"], "where Trip Settings cannot open, the menu holds what answers")
    }

    @Test func eachItemHasTheIPhonesWordAndSymbolAndOnlyDeleteDestroys() {
        let phone = PanelTripMenuItems.items(hasTripSettings: true, locale: us)
        let mac = Entry.entries(hasTripSettings: true, locale: us).compactMap { entry -> PanelTripMenuItems.Item? in if case .item(let item) = entry { item } else { nil } }
        #expect(mac == phone, "the same items: \(mac.map(\.title)) against \(phone.map(\.title))")
        #expect(mac.map(\.symbol) == ["slider.horizontal.3", "plus.square.on.square", "folder", "trash"])
        #expect(mac.filter(\.isDestructive).map(\.title) == ["Delete"])
    }

    @Test func theMenuBarAndTheContextMenuUseTheSameWords() {
        #expect(SidebarTripActions.duplicateTitle == "Duplicate" && SidebarTripActions.moveToFolderTitle == "Move to Folder" && SidebarTripActions.deleteTitle == "Delete"
                && SidebarTripActions.noFolderTitle == "No Folder")
        let phone = PanelTripMenuItems.items(hasTripSettings: false, locale: us).map(\.title)
        #expect(phone == [SidebarTripActions.duplicateTitle, SidebarTripActions.moveToFolderTitle, SidebarTripActions.deleteTitle])
    }

    // MARK: Each action's effect, as one undo step, through the code the menus call

    private func rig() async throws -> (f: PanelFixture, id: UUID, actions: SidebarTripActions, undo: UndoManager) {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let undo = UndoManager()
        undo.groupsByEvent = false
        f.models.library.undoManager = undo
        return (f, id, SidebarTripActions(models: f.models, tripID: id), undo)
    }

    @Test func duplicateMoveAndDeleteEachAreOneUndoStepNamedByTheLibrary() async throws {
        let r = try await rig()
        let library = r.f.models.library
        let before = library.trips.count
        let copy = try #require(r.actions.duplicate())
        #expect(library.trips.count == before + 1 && r.undo.undoActionName == "Duplicate Trip", "\(r.undo.undoActionName)")
        let folder = library.createFolder(name: "Road Trips", kind: .trips)
        r.undo.removeAllActions()
        #expect(r.actions.folders.map(\.name).contains("Road Trips") && r.actions.currentFolder == nil)
        #expect(r.actions.move(toFolder: folder) && r.actions.currentFolder == folder && r.undo.undoActionName == "Move Trips", "\(r.undo.undoActionName)")
        #expect(r.actions.move(toFolder: nil) && r.actions.currentFolder == nil, "No Folder unfiles it")
        r.actions.requestDelete()
        #expect(r.f.navigator.tripDeleteRequest == r.id, "Delete asks first")
        #expect(library.tripRow(id: r.id) != nil, "and deletes nothing yet")
        r.actions.cancelDelete()
        #expect(r.f.navigator.tripDeleteRequest == nil && library.tripRow(id: r.id) != nil, "Cancel leaves the trip")
        r.actions.requestDelete()
        #expect(r.actions.delete() && library.tripRow(id: r.id) == nil && r.undo.undoActionName == "Delete Trip", "\(r.undo.undoActionName)")
        #expect(library.tripRow(id: copy) != nil, "its copy is not touched")
        r.undo.undo(); library.refresh()
        #expect(library.tripRow(id: r.id) != nil, "one Undo brings the trip back")
    }
}
