import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// A model's action is one undo step on the manager the model was given, under one name, whichever manager the library holds: on the
/// Mac the library may hold another window's, on the phone the undo toast's own. The library writes into the step, and into each of its
/// Undos and Redos, and gets its own manager back after. Redo puts the whole step back under the same name.
@MainActor
@Suite struct CostsSettingsStepTests {
    /// Trip Settings' Done with the library on another window's manager: the rename, the new days and the price are one step on the
    /// sheet's manager, named "Trip Settings", and nothing lands on the other window's; one Undo puts all three back, and one Redo
    /// brings all three again, the library still on the other window's manager.
    @Test func doneIsOneStepOnTheSheetsManagerWhateverTheLibraryHolds() throws {
        let other = UndoManager()
        let h = try CostsSettingsHarness(libraryUndo: other)
        let settings = try h.settings()
        settings.setName("Glacier Loop")
        settings.setDayCount(3)
        #expect(settings.setYourPrice("3.199") == .saved)
        settings.done()
        let trip = try #require(h.library.trips.value(id: h.tripID))
        #expect(trip.name == "Glacier Loop" && trip.dayCount == 3 && h.store.tripCosts(h.tripID).gasPrice?.milli == 3199)
        #expect(h.undo.undoActionName == "Trip Settings" && !other.canUndo && h.library.undoManager === other)
        h.undo.undo()
        let back = try #require(h.library.trips.value(id: h.tripID))
        #expect(back.name == "Montana Loop" && back.dayCount == 2 && h.store.tripCosts(h.tripID).gasPrice == nil && !h.undo.canUndo)
        h.undo.redo()
        #expect(h.library.trips.value(id: h.tripID)?.name == "Glacier Loop" && h.store.tripCosts(h.tripID).gasPrice?.milli == 3199)
        #expect(h.undo.undoActionName == "Trip Settings" && h.library.undoManager === other)
    }

    /// A change of Kind with the library on another window's manager: the kind, the dwell and the role are one step on the section's
    /// manager, named "Change Kind"; one Undo puts all three back, and one Redo brings all three again.
    @Test func aKindChangeIsOneStepOnTheSectionsManagerWhateverTheLibraryHolds() throws {
        let other = UndoManager()
        let h = try CostsSettingsHarness(libraryUndo: other)
        let libby = try h.road(h.libby)
        libby.setRole(.photo)
        #expect(h.stop(h.libby)?.kind == .light && h.stop(h.libby)?.dwellMinutes == 0 && h.store.stopCosts(h.libby).role == .photo)
        #expect(h.undo.undoActionName == "Change Kind" && !other.canUndo && h.library.undoManager === other)
        h.undo.undo()
        #expect(h.stop(h.libby)?.kind == .waypoint && h.stop(h.libby)?.dwellMinutes == 15 && h.store.stopCosts(h.libby).role == .fuel)
        #expect(!h.undo.canUndo)
        h.undo.redo()
        #expect(h.stop(h.libby)?.kind == .light && h.stop(h.libby)?.dwellMinutes == 0 && h.store.stopCosts(h.libby).role == .photo)
        #expect(h.undo.undoActionName == "Change Kind" && h.library.undoManager === other)
    }

    /// Another window's history is its own: with the library on window B's manager, window A's Trip Settings step is made, undone and
    /// redone, both halves each time in A under one name, and B's undo and redo stacks are as they were, nothing gained or lost.
    @Test func anotherWindowsHistoryIsUntouchedByThisWindowsStep() throws {
        let other = UndoManager()
        other.groupsByEvent = false
        let h = try CostsSettingsHarness(libraryUndo: other)
        // Window B makes two folders and undoes the second: one step to undo and one to redo, both its own.
        for name in ["Scouting", "Glacier"] {
            other.beginUndoGrouping()
            _ = h.library.folders.create(name: name, kind: .trips)
            other.endUndoGrouping()
        }
        other.undo()
        // From here B groups by event, as a window's manager does: a stray registration would open a group, never stop the run.
        other.groupsByEvent = true
        let undoName = other.undoActionName, redoName = other.redoActionName
        #expect(other.canUndo && other.canRedo)
        let settings = try h.settings()
        settings.setName("Glacier Loop")
        #expect(settings.setYourPrice("3.199") == .saved)
        settings.done()
        h.undo.undo()
        #expect(h.library.trips.value(id: h.tripID)?.name == "Montana Loop" && h.store.tripCosts(h.tripID).gasPrice == nil)
        #expect(h.undo.redoActionName == "Trip Settings")
        h.undo.redo()
        #expect(h.library.trips.value(id: h.tripID)?.name == "Glacier Loop" && h.store.tripCosts(h.tripID).gasPrice?.milli == 3199)
        #expect(h.undo.undoActionName == "Trip Settings" && !h.undo.canRedo)
        // B's stacks as they were: the same names, its Redo still there, and one Undo empties its undo stack.
        #expect(other.canRedo && other.undoActionName == undoName && other.redoActionName == redoName)
        other.undo()
        #expect(!other.canUndo)
    }

    /// A step that wrote only to the library, undone and redone while the library holds another window's manager, is put back whole in
    /// this window: the Redo brings the library's write back, so no Redo that does nothing is ever offered. A rename-only Done, and a
    /// Kind change whose role is already stored (the trip builder made Libby Lodging, overnight).
    @Test func aStepWithNoCostsWriteIsRedoneWholeWhateverTheLibraryHolds() throws {
        let other = UndoManager()
        let h = try CostsSettingsHarness(libraryUndo: other)
        let settings = try h.settings()
        settings.setName("Glacier Loop")
        settings.done()
        #expect(h.store.revision == 0 && h.undo.undoActionName == "Trip Settings")
        h.undo.undo()
        #expect(h.library.trips.value(id: h.tripID)?.name == "Montana Loop" && h.undo.redoActionName == "Trip Settings")
        h.undo.redo()
        #expect(h.library.trips.value(id: h.tripID)?.name == "Glacier Loop" && h.undo.undoActionName == "Trip Settings")
        #expect(!h.undo.canRedo && !other.canUndo && !other.canRedo)

        let record = try #require(h.stopRecord(h.libby))
        h.library.undoManager = nil
        h.library.trips.setKind(record, to: .lodging)
        h.library.trips.setDwell(record, minutes: 0)
        h.library.undoManager = other
        let revision = h.store.revision
        try h.road(h.libby).setRole(.fuel)
        #expect(h.store.revision == revision && h.undo.undoActionName == "Change Kind")
        h.undo.undo()
        #expect(h.stop(h.libby)?.kind == .lodging && h.undo.redoActionName == "Change Kind")
        h.undo.redo()
        #expect(h.stop(h.libby)?.kind == .waypoint && h.stop(h.libby)?.dwellMinutes == 15 && h.undo.undoActionName == "Change Kind")
        #expect(!h.undo.canRedo && !other.canUndo && !other.canRedo)
    }

    /// A step whose writes all change nothing when undone offers no Redo: a Done that wrote only the nightly budget, whose budget another
    /// window then put back; Undo writes nothing and registers nothing, and nothing is left to redo.
    @Test func anUndoThatChangesNothingOffersNoRedo() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        #expect(settings.setNightlyBudget("200") == .saved)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).nightlyBudgetCents == 20_000 && h.undo.undoActionName == "Trip Settings")
        h.store.setTripCosts(.empty, for: h.tripID, actionName: CostsWords.tripSettings, undoManager: nil)
        let revision = h.store.revision
        h.undo.undo()
        #expect(h.store.revision == revision && !h.undo.canUndo && !h.undo.canRedo)
    }

    /// A change of the Kind row is "Change Kind" whichever store writes it, and Redo is named the same: both stores (Fuel to Photo);
    /// the costs store alone, when the kind stays (Sight to Food, its own 120 minutes kept); the library alone, when the role is stored
    /// already (the trip builder made Libby Lodging, overnight, and Fuel again writes its kind and Fuel's 15 minutes, never "Change Time
    /// at Stop").
    @Test func aKindChangeIsNamedChangeKindWhicheverStoreWrites() throws {
        let h = try CostsSettingsHarness()
        try h.road(h.libby).setRole(.photo)
        #expect(h.undo.undoActionName == "Change Kind")
        h.undo.undo()
        #expect(h.undo.redoActionName == "Change Kind")
        h.undo.redo()
        #expect(h.stop(h.libby)?.kind == .light && h.store.stopCosts(h.libby).role == .photo && h.undo.undoActionName == "Change Kind")
        let library = h.library.revision
        try h.road(h.logan).setRole(.food)
        #expect(h.library.revision == library && h.store.stopCosts(h.logan).role == .food && h.undo.undoActionName == "Change Kind")

        let built = try CostsSettingsHarness()
        let record = try #require(built.stopRecord(built.libby))
        built.act {
            built.library.trips.setKind(record, to: .lodging)
            built.library.trips.setDwell(record, minutes: 0)
        }
        let revision = built.store.revision
        try built.road(built.libby).setRole(.fuel)
        #expect(built.stop(built.libby)?.kind == .waypoint && built.stop(built.libby)?.dwellMinutes == 15 && built.store.revision == revision)
        #expect(built.undo.undoActionName == "Change Kind")
    }

    /// The trip builder's own Kind menu and the road section's Kind row name their step alike, "Change Kind", the house's name for a
    /// change of kind, with the library naming its writes in English as in the app.
    @Test func theTripBuildersKindMenuAndTheRoadSectionNameTheStepAlike() throws {
        let h = try CostsSettingsHarness()
        h.library.actionName = { StoreActionNames.english($0) }
        let build = BuildModel(tripID: h.tripID, library: h.library, conditions: FakeConditions(), packs: nil, routing: FakeRouting(),
                               now: { testNow }, timing: BuildTiming(sleep: { _ in }))
        defer { build.close() }
        h.act { build.setKind(h.logan, .light) }
        #expect(h.stop(h.logan)?.kind == .light && h.undo.undoActionName == "Change Kind")
        try h.road(h.libby).setRole(.photo)
        #expect(h.stop(h.libby)?.kind == .light && h.undo.undoActionName == "Change Kind")
    }

    /// Redo of Trip Settings puts back both stores' writes under the sheet's name: a rename and an emptied Your price.
    @Test func redoOfTripSettingsPutsBackBothStoresUnderItsName() throws {
        let typed = TypedPrice(milli: 3199, setAt: Date(timeIntervalSince1970: 1_812_600_000), grade: .regular)
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(gasPrice: typed) }
        let settings = try h.settings()
        settings.setName("Glacier Loop")
        #expect(settings.setYourPrice("") == .saved)
        settings.done()
        h.undo.undo()
        h.costs.refresh()
        #expect(h.library.trips.value(id: h.tripID)?.name == "Montana Loop" && h.store.tripCosts(h.tripID).gasPrice == typed)
        #expect(h.costs.bar?.fuel.value == "$50.23" && h.undo.redoActionName == "Trip Settings")
        h.undo.redo()
        h.costs.refresh()
        #expect(h.library.trips.value(id: h.tripID)?.name == "Glacier Loop" && h.store.tripCosts(h.tripID).gasPrice == nil)
        #expect(h.costs.bar?.fuel.value == "$48.64" && h.undo.undoActionName == "Trip Settings" && !h.undo.canRedo)
    }

    /// Redo of a stay's edit and of a Fuel stop's price, each under its own name: Remove Booking, then Price here.
    @Test func redoPutsBackAStaysRemovedBookingAndAStopsPrice() throws {
        let h = try CostsSettingsHarness()
        let stay = try h.stay(h.lodge), libby = try h.road(h.libby)
        stay.removeBooking()
        #expect(libby.setPriceHere("3.199") == .saved)
        h.undo.undo()
        h.undo.undo()
        h.costs.refresh()
        #expect(stay.values?.total.text == "$189.00" && stay.values?.confirmation == "WF-2231" && h.store.stopCosts(h.libby).fuelPrice == nil)
        #expect(h.undo.redoActionName == "Remove Booking")
        h.undo.redo()
        #expect(h.undo.redoActionName == "Change Price Here")
        h.undo.redo()
        h.costs.refresh()
        #expect(stay.values?.total.text == nil && stay.values?.confirmation == "" && h.store.stopCosts(h.libby).fuelPrice?.milli == 3199)
        #expect(h.costs.bar?.fuel.value == "$49.21" && h.undo.undoActionName == "Change Price Here" && !h.undo.canRedo)
    }
}
