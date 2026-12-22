import Testing
import IterCosts
@testable import IterFeatures

/// One costs store per container, undo per window: the undo contract's every check on
/// `InMemoryCostsStore`, and the field lists every store's undo shares, checked against their types.
@MainActor
@Suite struct CostsUndoWindowsTests {
    /// This store does not know the library, so it has no trip or stop to delete: their records outlive them (its doc comment).
    func contract() -> CostsUndoContract {
        CostsUndoContract(makeStore: { CostsModelFixture.store($0) }, deleteTripOrStop: { _, _ in })
    }

    @Test(arguments: CostsUndoContract.Check.allCases.filter { $0 != .anUndoWhoseTripOrStopIsGoneDoesNothing })
    func inMemoryStore(_ check: CostsUndoContract.Check) throws {
        try contract().run(check)
    }

    /// The one check this store does not keep, by design: an undo made after its trip or stop is gone writes onto the record it kept.
    /// Shown as a known issue on every run, never skipped; it fails once the store keeps the check, and then this test goes.
    @Test func inMemoryStoreWritesOntoAGoneTripsOrStopsRecord() {
        withKnownIssue("the in-memory store keeps a trip's or stop's record after it is gone") {
            try contract().run(.anUndoWhoseTripOrStopIsGoneDoesNothing)
        }
    }

    /// Each list names every stored field of its type exactly once: a field missing would not be undone, and a field listed twice would
    /// hide one missing from a count.
    @Test func eachFieldListNamesEveryStoredFieldOnce() {
        let trip = CostsUndoFields.trip.map(\.path), stop = CostsUndoFields.stop.map(\.path), vehicle = CostsUndoFields.vehicle.map(\.path)
        #expect(Set(trip).count == trip.count && trip.count == Mirror(reflecting: TripCostFields()).children.count)
        #expect(Set(stop).count == stop.count && stop.count == Mirror(reflecting: StopCostFields()).children.count)
        #expect(Set(vehicle).count == vehicle.count && vehicle.count == Mirror(reflecting: Vehicle(name: "", kind: .gas)).children.count)
    }
}
