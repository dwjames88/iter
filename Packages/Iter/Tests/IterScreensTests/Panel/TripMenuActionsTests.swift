import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// G-A item 5 (wave 1, 25 Dec): the trip's More menu. Duplicate, Move to Folder and Delete with its confirmation do what they say, each one undo step named by the library
// ("Duplicate Trip", "Move Trips", "Delete Trip"); Delete closes the trip first so the panel shows Home, and one Undo brings the trip back whole, its costs too. Rename, Change
// Dates and Set Start Place are Trip Settings' and are not offered where nothing answers them. The words are the lead's rulings of 25 Dec.

@MainActor @Suite("Trip: the More menu's Duplicate, Move to Folder and Delete (G-A item 5)", .serialized) struct TripMenuActionsTests {
    private let us = TimelineLines.us
    typealias Words = TripMenuActions.Words

    private func rig() async throws -> (f: PanelFixture, id: UUID, actions: TripMenuActions, undo: UndoManager) {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        f.navigator.apply(.trip, detent: .large, tripID: id)
        let undo = UndoManager()
        undo.groupsByEvent = false
        f.models.library.undoManager = undo
        return (f, id, TripMenuActions(models: f.models, tripID: id), undo)
    }

    // An undo changes the store; the library's rows follow it by an observation hop that has not run in a test, so each undo and redo here is followed by `refresh()`, which is what the hop calls.

    // MARK: The words and the items

    @Test func theWordsAreTheRulings() {
        #expect(Words.duplicate == "Duplicate" && Words.moveToFolder == "Move to Folder" && Words.delete == "Delete" && Words.noFolder == "No Folder")
        #expect(Words.deleteTrip == "Delete Trip" && Words.deleteTitle("Canyon Country") == "Delete “Canyon Country”?")
        #expect([Words.duplicateStep, Words.moveStep, Words.deleteStep] == ["Duplicate Trip", "Move Trips", "Delete Trip"])
    }

    @Test func theMenuHoldsOnlyWhatAnswers() {
        #expect(PanelTripMenuItems.items(hasTripSettings: true, locale: us).map(\.title) == ["Trip Settings…", "Duplicate", "Move to Folder", "Delete"])
        #expect(PanelTripMenuItems.items(hasTripSettings: false, locale: us).map(\.title) == ["Duplicate", "Move to Folder", "Delete"], "no Rename, Change Dates or Set Start Place where Trip Settings cannot open")
    }

    // MARK: Duplicate

    @Test func duplicateMakesACopyOfTheTripAsOneStepAndUndoTakesItOut() async throws {
        let r = try await rig()
        let library = r.f.models.library
        let before = library.trips.count, stops = try #require(library.trip(id: r.id)).stops.count
        let copy = try #require(r.actions.duplicate())
        #expect(library.trips.count == before + 1 && copy != r.id)
        #expect(library.trip(id: copy)?.stops.count == stops, "the copy has the trip's stops")
        #expect(library.tripRow(id: copy)?.name.hasPrefix("Canyon Country") == true, "\(String(describing: library.tripRow(id: copy)?.name))")
        #expect(r.undo.undoActionName == "Duplicate Trip", "\(r.undo.undoActionName)")
        r.undo.undo(); r.f.models.library.refresh()
        #expect(library.trips.count == before && library.tripRow(id: copy) == nil, "one Undo takes the copy out")
        r.undo.redo(); r.f.models.library.refresh()
        #expect(library.trips.count == before + 1)
        #expect(TripMenuActions(models: r.f.models, tripID: UUID()).duplicate() == nil, "a trip that is not in the library has none")
    }

    // MARK: Move to Folder

    @Test func moveToFolderFilesTheTripAndNoFolderUnfilesItEachAsOneStep() async throws {
        let r = try await rig()
        let library = r.f.models.library
        let folder = library.createFolder(name: "Road Trips", kind: .trips)
        r.undo.removeAllActions()
        #expect(r.actions.folders.contains { $0.id == folder && $0.name == "Road Trips" } && r.actions.currentFolder == nil)
        #expect(r.actions.move(toFolder: folder))
        #expect(r.actions.currentFolder == folder && library.tripRow(id: r.id)?.folderID == folder)
        #expect(r.undo.undoActionName == "Move Trips", "\(r.undo.undoActionName)")
        #expect(!r.actions.move(toFolder: folder), "already there: no edit")
        #expect(!r.actions.move(toFolder: UUID()), "a folder the library does not have is refused")
        #expect(r.actions.move(toFolder: nil) && r.actions.currentFolder == nil, "No Folder files it nowhere")
        r.undo.undo(); r.f.models.library.refresh()
        #expect(r.actions.currentFolder == folder, "Undo puts it back in the folder")
        r.undo.undo(); r.f.models.library.refresh()
        #expect(r.actions.currentFolder == nil)
        r.undo.redo(); r.f.models.library.refresh()
        #expect(r.actions.currentFolder == folder)
    }

    // MARK: Delete

    @Test func deleteAsksFirstAndCancelDeletesNothing() async throws {
        let r = try await rig()
        r.actions.requestDelete()
        #expect(r.f.navigator.tripDeleteRequest == r.id, "the panel is asked to confirm")
        #expect(r.f.models.library.tripRow(id: r.id) != nil, "nothing is deleted by asking")
        r.actions.cancelDelete()
        #expect(r.f.navigator.tripDeleteRequest == nil && r.f.models.library.tripRow(id: r.id) != nil && r.f.navigator.split.trip == r.id, "cancelled: the trip is as it was and still open")
        #expect(!r.undo.canUndo)
    }

    @Test func confirmingDeletesTheTripClosesItToHomeAndOneUndoBringsItBack() async throws {
        let r = try await rig()
        let library = r.f.models.library
        let stops = try #require(library.trip(id: r.id)).stops.map(\.id)
        let days = r.f.models.buildModel(for: r.id).dayFacts.map { [$0.arrive, $0.leave] }
        r.actions.requestDelete()
        #expect(r.actions.delete())
        #expect(library.tripRow(id: r.id) == nil, "the trip is gone")
        #expect(r.f.navigator.tripDeleteRequest == nil && r.f.navigator.split.trip == nil && r.f.navigator.path.isEmpty, "answered, and the panel is on Home: \(r.f.navigator.path)")
        #expect(PanelScreen(root: r.f.navigator.root, top: r.f.navigator.top) == .home, "Home, not a page for a trip that is gone")
        #expect(r.undo.undoActionName == "Delete Trip", "\(r.undo.undoActionName)")
        r.undo.undo(); r.f.models.library.refresh()
        #expect(library.tripRow(id: r.id) != nil && library.trip(id: r.id)?.stops.map(\.id) == stops, "one Undo brings the trip and every stop back")
        let model = r.f.models.buildModel(for: r.id)
        model.open()
        #expect(await PanelFixture.wait(.seconds(60)) { !model.rows.isEmpty && !model.isLoadingDrives })
        #expect(model.dayFacts.map { [$0.arrive, $0.leave] } == days, "and every day reads as it did")
        r.undo.redo(); r.f.models.library.refresh()
        #expect(library.tripRow(id: r.id) == nil, "Redo deletes it again")
        #expect(!r.actions.delete(), "a trip that is gone is not deleted twice")
    }

    /// The trip with its costs, as the Montana sample has them (a vehicle, a stay's price, a skipped stop): Delete and Undo leave every figure as it was.
    @Test func undoingADeleteBringsBackTheStaysAndPricesToo() async throws {
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let undo = UndoManager()
        undo.groupsByEvent = false
        m.models.library.undoManager = undo
        func figures() async throws -> [String] {
            let build = m.models.buildModel(for: m.id)
            build.open()
            #expect(await PanelFixture.wait(.seconds(60)) { !build.rows.isEmpty && !build.isLoadingDrives })
            let costs = try #require(m.models.costsModel(for: m.id))
            costs.open()
            #expect(await PanelFixture.wait(.seconds(60)) { costs.bar != nil && costs.summary != nil })
            return ["\(String(describing: costs.bar))", "\(costs.days)", "\(String(describing: costs.summary))", "\(build.dayFacts.map { [$0.arrive, $0.leave] })",
                    "\(build.stops.map { [$0.id.uuidString, "\(String(describing: $0.time))", "\($0.isSkipped)"] })"]
        }
        let before = try await figures()
        #expect(before.allSatisfy { !$0.isEmpty } && before[0] != "nil")
        let actions = TripMenuActions(models: m.models, tripID: m.id)
        actions.requestDelete()
        #expect(actions.delete())
        #expect(m.models.library.tripRow(id: m.id) == nil)
        undo.undo(); m.models.library.refresh()
        #expect(m.models.library.tripRow(id: m.id) != nil)
        let after = try await figures()
        #expect(after == before, "every figure is as it was: \(zip(before, after).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset))")
    }

    /// The confirmation is the trip's own page's: it is shown for the trip that was asked about and for no other.
    @Test func onlyTheTripsOwnPageShowsTheConfirmation() async throws {
        let r = try await rig()
        typealias C = TripDeleteConfirmation
        #expect(!C.isAsked(request: r.f.navigator.tripDeleteRequest, trip: r.id), "nothing asked")
        r.actions.requestDelete()
        #expect(C.isAsked(request: r.f.navigator.tripDeleteRequest, trip: r.id), "this trip")
        #expect(!C.isAsked(request: r.f.navigator.tripDeleteRequest, trip: UUID()), "no other trip's page")
        r.actions.cancelDelete()
        #expect(!C.isAsked(request: r.f.navigator.tripDeleteRequest, trip: r.id))
    }
}
