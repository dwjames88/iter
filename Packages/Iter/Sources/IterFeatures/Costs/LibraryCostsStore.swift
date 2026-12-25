import Foundation
import Observation
import IterCosts
import IterModel
import IterStore

/// The cost fields of DESIGN 1.7 in the saved library: what `AppContainer.makeCostsStore()` returns for every container whose library is
/// not the sample's in-memory one, so a price he types, a vehicle he adds and a trip's settings are there at the next launch.
///
/// It is `CostsRepository`'s one caller (the repository reads and writes the V6 columns of the trip and stop records and the Garage's
/// records) and keeps `CostsStoring`'s whole contract: one store per container shared by its windows, undo each window's (`CostsUndoMerge`),
/// a write that changes nothing writes and registers nothing. The library's own undo of a delete or an edit brings a record's costs back
/// with the record, field by field, and never writes a cost it did not change (`LibraryStore.restore`); `revision` follows the library's,
/// so a model that watches this store also sees that undo, an import or a merge change a trip's costs.
///
/// **Raw columns.** Every enum column is a string in the record, and a value this build does not know reads as none and is written back
/// unchanged by any write that did not change that field (DESIGN 1.7, "An unknown raw value is kept, never erased"): a write stores only
/// the typed fields that differ from what the record read as just before it. One limit: a vehicle whose kind this build does not know
/// reads as a gas vehicle, because `Vehicle.Kind` has no unknown case; its stored kind is not touched unless he changes the kind.
///
/// No typed price is kept on a Charge stop, whoever writes it and whichever undo or redo lands on it (`CostsStoreRules.kept`).
@MainActor @Observable
public final class LibraryCostsStore: CostsStoring {
    @ObservationIgnored let library: LibraryStore
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let now: @Sendable () -> Date
    /// Last prices live in `Preferences`, which the library does not see: each change of one counts here.
    private var lastPriceWrites = 0

    public init(library: LibraryStore, preferences: Preferences, now: @escaping @Sendable () -> Date) {
        self.library = library
        self.preferences = preferences
        self.now = now
    }

    /// The library's revision (every change of it, a cost write, an undo, an import included) plus the last-price writes.
    public var revision: Int { library.revision + lastPriceWrites }

    // MARK: Trips and stops

    public func tripCosts(_ tripID: UUID) -> TripCostFields {
        library.costs.trip(tripID).map(Self.fields) ?? .empty
    }

    public func setTripCosts(_ fields: TripCostFields, for tripID: UUID, actionName: String, undoManager: UndoManager?) {
        guard let stored = library.costs.trip(tripID) else { return }
        let old = Self.fields(stored)
        guard fields != old, writeTrip(fields, over: stored, was: old, for: tripID) else { return }
        registerUndo(of: CostsRecordWrite(before: old, after: fields, fields: CostsUndoFields.trip), trip: tripID, actionName, undoManager)
    }

    public func stopCosts(_ stopID: UUID) -> StopCostFields {
        library.costs.stop(stopID).map(Self.fields) ?? .empty
    }

    public func setStopCosts(_ fields: StopCostFields, for stopID: UUID, actionName: String, undoManager: UndoManager?) {
        guard let stored = library.costs.stop(stopID) else { return }
        let old = Self.fields(stored), kept = CostsStoreRules.kept(fields)
        guard kept != old, writeStop(kept, over: stored, was: old, for: stopID) else { return }
        registerUndo(of: CostsRecordWrite(before: old, after: kept, fields: CostsUndoFields.stop), stop: stopID, actionName, undoManager)
    }

    private func writeTrip(_ fields: TripCostFields, over stored: StoredTripCosts, was old: TripCostFields, for tripID: UUID) -> Bool {
        library.costs.setTrip(Self.stored(fields, over: stored, was: old), for: tripID)
    }

    private func writeStop(_ fields: StopCostFields, over stored: StoredStopCosts, was old: StopCostFields, for stopID: UUID) -> Bool {
        library.costs.setStop(Self.stored(fields, over: stored, was: old), for: stopID)
    }

    // MARK: Garage

    public var vehicles: [GarageVehicle] { library.costs.vehicles().map(Self.garageVehicle) }

    /// The same vehicle with the same default again is not a write: `updatedAt` moves only with a change.
    public func saveVehicle(_ vehicle: Vehicle, makeDefault: Bool, actionName: String, undoManager: UndoManager?) {
        var garage = vehicles
        let current = garage
        let isDefault = makeDefault || !garage.contains { $0.isDefault && $0.vehicle.id != vehicle.id }
        if isDefault { for index in garage.indices { garage[index].isDefault = false } }
        if let index = garage.firstIndex(where: { $0.vehicle.id == vehicle.id }) {
            garage[index].vehicle = CostsStoreRules.kept(vehicle)
            garage[index].isDefault = isDefault
            guard garage != current else { return }
            garage[index].updatedAt = now()
        } else {
            let stamp = now()
            garage.append(GarageVehicle(vehicle: CostsStoreRules.kept(vehicle), isDefault: isDefault, createdAt: stamp, updatedAt: stamp))
        }
        setVehicles(garage, actionName: actionName, undoManager: undoManager)
    }

    public func deleteVehicle(id: UUID, actionName: String, undoManager: UndoManager?) {
        var garage = vehicles
        guard let index = garage.firstIndex(where: { $0.vehicle.id == id }) else { return }
        let deleted = garage.remove(at: index)
        if deleted.isDefault, !garage.isEmpty { garage[0].isDefault = true }
        setVehicles(garage, actionName: actionName, undoManager: undoManager)
    }

    /// Writes the Garage as `garage`, keeping the stored columns of every vehicle field that did not change; false, with nothing written
    /// and nothing registered, when it is already so or the repository cannot write (a Garage it cannot read).
    @discardableResult
    private func writeVehicles(_ garage: [GarageVehicle]) -> Bool {
        let existing = Dictionary(library.costs.vehicles().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let stored = garage.map { item in
            Self.stored(item, over: existing[item.vehicle.id], was: existing[item.vehicle.id].map(Self.garageVehicle))
        }
        return library.costs.setVehicles(stored)
    }

    private func setVehicles(_ garage: [GarageVehicle], actionName: String, undoManager: UndoManager?) {
        let old = vehicles
        guard garage != old, writeVehicles(garage) else { return }
        registerUndo(of: CostsGarageWrite(before: old, after: garage), actionName, undoManager)
    }

    // MARK: Last prices

    public var lastPrices: LastPrices {
        LastPrices(gasMilli: preferences.lastGasPriceMilli, electricityMilli: preferences.lastElectricityPriceMilli)
    }

    public func setLastPrice(milli: Int, for unit: EnergyUnit) {
        var prices = lastPrices
        if unit == .gallons { prices.gasMilli = milli } else { prices.electricityMilli = milli }
        guard prices != lastPrices else { return }
        if unit == .gallons { preferences.lastGasPriceMilli = milli } else { preferences.lastElectricityPriceMilli = milli }
        lastPriceWrites += 1
    }

    // MARK: Undo

    /// Registers `write`'s undo on the writing window's manager (the same as `InMemoryCostsStore`): it puts back what the write changed
    /// onto the record as it stands, and registers its redo (`reversed`). An undo or redo that would change nothing, or whose trip or
    /// stop is gone, writes nothing and registers nothing. The manager is held weakly, as the window holds it.
    private func registerUndo(of write: CostsRecordWrite<TripCostFields>, trip tripID: UUID, _ actionName: String, _ manager: UndoManager?) {
        guard let manager else { return }
        manager.registerUndo(withTarget: self) { [weak manager] store in
            guard let manager, let stored = store.library.costs.trip(tripID) else { return }
            let current = Self.fields(stored), undone = write.undone(onto: current)
            guard undone != current, store.writeTrip(undone, over: stored, was: current, for: tripID) else { return }
            store.registerUndo(of: write.reversed, trip: tripID, actionName, manager)
        }
        manager.setActionName(actionName)
    }

    private func registerUndo(of write: CostsRecordWrite<StopCostFields>, stop stopID: UUID, _ actionName: String, _ manager: UndoManager?) {
        guard let manager else { return }
        manager.registerUndo(withTarget: self) { [weak manager] store in
            guard let manager, let stored = store.library.costs.stop(stopID) else { return }
            let current = Self.fields(stored), undone = CostsStoreRules.kept(write.undone(onto: current))
            guard undone != current, store.writeStop(undone, over: stored, was: current, for: stopID) else { return }
            store.registerUndo(of: write.reversed, stop: stopID, actionName, manager)
        }
        manager.setActionName(actionName)
    }

    private func registerUndo(of write: CostsGarageWrite, _ actionName: String, _ manager: UndoManager?) {
        guard let manager else { return }
        manager.registerUndo(withTarget: self) { [weak manager] store in
            let current = store.vehicles
            let undone = write.undone(onto: current, stamp: store.now(), as: { CostsStoreRules.kept($0) })
            guard let manager, undone != current, store.writeVehicles(undone) else { return }
            store.registerUndo(of: write.reversed, actionName, manager)
        }
        manager.setActionName(actionName)
    }
}
