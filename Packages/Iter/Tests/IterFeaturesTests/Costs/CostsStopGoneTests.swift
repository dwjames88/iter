import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// A stop's cost modules once the stop or its trip is gone, deleted in another window while a field here was being typed: every write
/// does nothing (no record, no revision, no undo step), and a field's result is `.saved`, so the view, which is going
/// too, shows no message.
@MainActor
@Suite struct CostsStopGoneTests {
    @Test func everyStayWriteAfterItsStopIsRemovedWritesNothing() throws {
        let h = try CostsSettingsHarness()
        let stay = try h.stay(h.lodge)
        try h.removeStopElsewhere(h.lodge)
        let held = h.store.contents, revision = h.store.revision, library = h.library.revision
        #expect(stay.values == nil)
        stay.setNights(3)
        #expect(stay.setTotal("212") == .saved && stay.setTotal("abc") == .saved && stay.setTotal("") == .saved)
        stay.setConfirmation("WF-9999")
        stay.setBookingURL("booking.com/abc")
        stay.setNotes("Late check-in")
        stay.removeBooking()
        #expect(h.store.contents == held && h.store.revision == revision && h.library.revision == library && !h.undo.canUndo)
    }

    @Test func everyRoadWriteAfterItsStopIsRemovedWritesNothing() throws {
        let h = try CostsSettingsHarness { seed, montana in
            seed.stops[montana.stopIDs[2]]?.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        }
        let road = try h.road(h.libby)
        try h.removeStopElsewhere(h.libby)
        let held = h.store.contents, revision = h.store.revision, library = h.library.revision
        #expect(road.values == nil)
        road.setRole(.rest)
        road.setSkipped(true)
        #expect(road.setPriceHere("3.299") == .saved && road.setPriceHere("35") == .saved && road.setPriceHere("") == .saved)
        road.clearPriceHere()
        #expect(h.store.contents == held && h.store.revision == revision && h.library.revision == library && !h.undo.canUndo)
    }

    @Test func afterTheTripIsDeletedNoStopWriteWrites() throws {
        let h = try CostsSettingsHarness()
        let stay = try h.stay(h.lodge), road = try h.road(h.libby)
        try h.deleteTripElsewhere()
        let held = h.store.contents, revision = h.store.revision, library = h.library.revision
        #expect(stay.values == nil && road.values == nil)
        stay.setNights(2)
        #expect(stay.setTotal("250") == .saved)
        stay.setNotes("Late check-in")
        stay.removeBooking()
        road.setRole(.rest)
        road.setSkipped(true)
        #expect(road.setPriceHere("3.299") == .saved)
        road.clearPriceHere()
        #expect(h.store.contents == held && h.store.revision == revision && h.library.revision == library && !h.undo.canUndo)
        // A module asked for again is not made.
        #expect(StayModel(tripID: h.tripID, stopID: h.lodge, library: h.library, store: h.store, costs: h.costs, now: h.clock,
                          timeZone: h.denver, locale: h.locale) == nil)
    }

    /// PINS THE IN-MEMORY STORE'S LIMITATION, NOT THE RULE. Do not port this test to the saved-data store as a requirement.
    ///
    /// The rule, for the saved-data store: the undo of a write to a stop that is gone does nothing and registers no redo, as the store's
    /// undo does for a vehicle another window deleted; there the stop's cost fields live on the stop's own record and go
    /// with it, so there is nothing to write to.
    ///
    /// What the in-memory store (the sample's and the previews' only) does instead: it knows nothing of stops and keeps a deleted stop's
    /// record, which is how the costs come back when the library's Undo re-creates the stop with the same id; and the undo is the store's
    /// own inverse, which the model never runs and cannot refuse. So the undo puts back, on that kept record, the fields its write changed:
    /// the earlier price for a later edit, no price for the first (the record as it was before it: Fuel, no price). No trip field changes,
    /// and nothing the cost model reads moves, because no drive or stay of the stop exists any more.
    @Test func inMemoryStoreLimitationAnUndoAfterTheStopIsGoneRewritesOnlyTheRecordItKeeps() throws {
        // Libby as the sample stores it: Fuel, no price.
        let h = try CostsSettingsHarness()
        let road = try h.road(h.libby)
        #expect(road.setPriceHere("3.199") == .saved)
        #expect(road.setPriceHere("3.299") == .saved)
        try h.removeStopElsewhere(h.libby)
        // The trip as it now stands, which the app's cost model is given: no drive into or out of Libby.
        let trip = try #require(h.library.trips.value(id: h.tripID))
        h.costs.update(CostsSettingsHarness.estimatedBasis(trip, names: h.montana.stopNames))
        let bar = h.costs.bar, summary = h.costs.summary, days = h.costs.days, fields = h.store.tripCosts(h.tripID)
        #expect(h.undo.undoActionName == "Change Price Here")
        h.undo.undo()
        #expect(h.store.stopCosts(h.libby).fuelPrice?.milli == 3199)
        h.undo.undo()
        #expect(h.store.stopCosts(h.libby) == StopCostFields(role: .fuel) && !h.undo.canUndo)
        h.costs.refresh()
        #expect(h.store.tripCosts(h.tripID) == fields && h.costs.bar == bar && h.costs.summary == summary && h.costs.days == days)
    }
}
