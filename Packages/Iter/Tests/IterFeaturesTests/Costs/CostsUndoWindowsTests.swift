import Testing
import IterCosts
@testable import IterFeatures

/// One costs store per container, undo per window: the undo contract's every check on
/// `InMemoryCostsStore`, and the field lists every store's undo shares, checked against their types.
@MainActor
@Suite struct CostsUndoWindowsTests {
    @Test(arguments: CostsUndoContract.Check.allCases)
    func inMemoryStore(_ check: CostsUndoContract.Check) throws {
        try CostsUndoContract { CostsModelFixture.store($0) }.run(check)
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
