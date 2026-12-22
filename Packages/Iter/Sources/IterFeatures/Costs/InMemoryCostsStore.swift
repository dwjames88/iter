import Foundation
import Observation
import IterCosts

/// The cost fields in memory: the store of the tests, the previews and the sample container. **It never backs a screen he can reach in
/// a live container**, where his typed prices would vanish at relaunch (A20): `AppContainer.makeCostsStore()` gives a live container
/// none until TC7's `LibraryCostsStore`.
///
/// Undo is `LibraryStore`'s: every write registers its inverse on `undoManager` under the caller's action name, and the inverse
/// registers the redo the same way. A write that changes nothing is not a write: no revision, no undo step.
@MainActor @Observable
public final class InMemoryCostsStore: CostsStoring {
    public private(set) var revision = 0
    @ObservationIgnored public private(set) var vehicles: [GarageVehicle]
    @ObservationIgnored public private(set) var lastPrices: LastPrices
    /// The window's undo manager. Held weakly; when nil, writes are simply not undoable.
    @ObservationIgnored public weak var undoManager: UndoManager?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var trips: [UUID: TripCostFields]
    @ObservationIgnored private var stops: [UUID: StopCostFields]

    public init(now: @escaping @Sendable () -> Date, undoManager: UndoManager? = nil, seed: CostsSeed = .empty) {
        self.now = now
        self.undoManager = undoManager
        trips = seed.trips
        stops = seed.stops
        // The Garage's rules hold for any seed: `createdAt` order, and exactly one default when there are any.
        var garage = seed.vehicles.sorted { $0.createdAt < $1.createdAt }
        let first = garage.firstIndex { $0.isDefault } ?? garage.indices.first
        for index in garage.indices { garage[index].isDefault = index == first }
        vehicles = garage
        lastPrices = seed.lastPrices
    }

    /// Everything it holds, as a seed: a store made from it holds the same (the Garage in order, one default). Tests read it to see that
    /// nothing else is kept.
    public var contents: CostsSeed { CostsSeed(trips: trips, stops: stops, vehicles: vehicles, lastPrices: lastPrices) }

    public func tripCosts(_ tripID: UUID) -> TripCostFields { trips[tripID] ?? .empty }

    public func setTripCosts(_ fields: TripCostFields, for tripID: UUID, actionName: String) {
        let old = tripCosts(tripID)
        guard fields != old else { return }
        trips[tripID] = fields
        changed(actionName) { $0.setTripCosts(old, for: tripID, actionName: actionName) }
    }

    public func stopCosts(_ stopID: UUID) -> StopCostFields { stops[stopID] ?? .empty }

    public func setStopCosts(_ fields: StopCostFields, for stopID: UUID, actionName: String) {
        let old = stopCosts(stopID)
        guard fields != old else { return }
        stops[stopID] = fields
        changed(actionName) { $0.setStopCosts(old, for: stopID, actionName: actionName) }
    }

    public func saveVehicle(_ vehicle: Vehicle, makeDefault: Bool, actionName: String) {
        let stamp = now()
        var garage = vehicles
        let isDefault = makeDefault || !garage.contains { $0.isDefault && $0.vehicle.id != vehicle.id }
        if isDefault { for index in garage.indices { garage[index].isDefault = false } }
        if let index = garage.firstIndex(where: { $0.vehicle.id == vehicle.id }) {
            garage[index].vehicle = vehicle
            garage[index].isDefault = isDefault
            garage[index].updatedAt = stamp
        } else {
            garage.append(GarageVehicle(vehicle: vehicle, isDefault: isDefault, createdAt: stamp, updatedAt: stamp))
        }
        setVehicles(garage, actionName: actionName)
    }

    public func deleteVehicle(id: UUID, actionName: String) {
        guard let index = vehicles.firstIndex(where: { $0.vehicle.id == id }) else { return }
        var garage = vehicles
        let deleted = garage.remove(at: index)
        if deleted.isDefault, !garage.isEmpty { garage[0].isDefault = true }
        setVehicles(garage, actionName: actionName)
    }

    public func setLastPrice(milli: Int, for unit: EnergyUnit) {
        var prices = lastPrices
        if unit == .gallons { prices.gasMilli = milli } else { prices.electricityMilli = milli }
        guard prices != lastPrices else { return }
        lastPrices = prices
        revision += 1
    }

    private func setVehicles(_ garage: [GarageVehicle], actionName: String) {
        let old = vehicles
        guard garage != old else { return }
        vehicles = garage
        changed(actionName) { $0.setVehicles(old, actionName: actionName) }
    }

    /// One write: the revision moves once, and Undo runs `undo`, which puts back what was there.
    private func changed(_ actionName: String, undo: @escaping @MainActor @Sendable (InMemoryCostsStore) -> Void) {
        revision += 1
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated { undo(store) }
        }
        undoManager.setActionName(actionName)
    }
}
