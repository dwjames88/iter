import Foundation
import Observation
import IterCosts

/// The cost fields in memory: the store of the tests, the previews and the sample container. **It never backs a screen he can reach in
/// a live container**, where his typed prices would vanish at relaunch: `AppContainer.makeCostsStore()` gives a live container none until
/// the saved store takes its place.
///
/// One per container, shared by its windows. Undo is the writing window's, by `CostsStoring`'s contract (`CostsUndoMerge.swift`). A write
/// that changes nothing is not a write: no revision, no undo step. It does not know the library: a stop's or trip's record outlives the stop
/// or trip, so the library's own undo of a delete brings its costs back with it, and an undo of a cost edit made after the delete writes
/// onto that kept record. That is the one sequence in which it differs from the saved store, which writes nothing there.
@MainActor @Observable
public final class InMemoryCostsStore: CostsStoring {
    public private(set) var revision = 0
    @ObservationIgnored public private(set) var vehicles: [GarageVehicle]
    @ObservationIgnored public private(set) var lastPrices: LastPrices
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var trips: [UUID: TripCostFields]
    @ObservationIgnored private var stops: [UUID: StopCostFields]

    public init(now: @escaping @Sendable () -> Date, seed: CostsSeed = .empty) {
        self.now = now
        trips = seed.trips
        stops = seed.stops.mapValues { Self.kept($0) }
        // The Garage's rules hold for any seed: `createdAt` order, exactly one default when there are any, and each grade one its kind takes.
        var garage = seed.vehicles.sorted { $0.createdAt < $1.createdAt }
        let first = garage.firstIndex { $0.isDefault } ?? garage.indices.first
        for index in garage.indices {
            garage[index].isDefault = index == first
            garage[index].vehicle = Self.kept(garage[index].vehicle)
        }
        vehicles = garage
        lastPrices = seed.lastPrices
    }

    /// Everything it holds, as a seed: a store made from it holds the same (the Garage in order, one default). Tests read it to see that
    /// nothing else is kept.
    public var contents: CostsSeed { CostsSeed(trips: trips, stops: stops, vehicles: vehicles, lastPrices: lastPrices) }

    public func tripCosts(_ tripID: UUID) -> TripCostFields { trips[tripID] ?? .empty }

    public func setTripCosts(_ fields: TripCostFields, for tripID: UUID, actionName: String, undoManager: UndoManager?) {
        let old = tripCosts(tripID)
        guard fields != old else { return }
        trips[tripID] = fields
        revision += 1
        registerUndo(of: CostsRecordWrite(before: old, after: fields, fields: CostsUndoFields.trip), trip: tripID, actionName, undoManager)
    }

    public func stopCosts(_ stopID: UUID) -> StopCostFields { stops[stopID] ?? .empty }

    public func setStopCosts(_ fields: StopCostFields, for stopID: UUID, actionName: String, undoManager: UndoManager?) {
        let old = stopCosts(stopID), stored = Self.kept(fields)
        guard stored != old else { return }
        stops[stopID] = stored
        revision += 1
        registerUndo(of: CostsRecordWrite(before: old, after: stored, fields: CostsUndoFields.stop), stop: stopID, actionName, undoManager)
    }

    /// The same vehicle with the same default again is not a write: `updatedAt` moves only with a change.
    public func saveVehicle(_ vehicle: Vehicle, makeDefault: Bool, actionName: String, undoManager: UndoManager?) {
        var garage = vehicles
        let isDefault = makeDefault || !garage.contains { $0.isDefault && $0.vehicle.id != vehicle.id }
        if isDefault { for index in garage.indices { garage[index].isDefault = false } }
        if let index = garage.firstIndex(where: { $0.vehicle.id == vehicle.id }) {
            garage[index].vehicle = Self.kept(vehicle)
            garage[index].isDefault = isDefault
            guard garage != vehicles else { return }
            garage[index].updatedAt = now()
        } else {
            let stamp = now()
            garage.append(GarageVehicle(vehicle: Self.kept(vehicle), isDefault: isDefault, createdAt: stamp, updatedAt: stamp))
        }
        setVehicles(garage, actionName: actionName, undoManager: undoManager)
    }

    public func deleteVehicle(id: UUID, actionName: String, undoManager: UndoManager?) {
        guard let index = vehicles.firstIndex(where: { $0.vehicle.id == id }) else { return }
        var garage = vehicles
        let deleted = garage.remove(at: index)
        if deleted.isDefault, !garage.isEmpty { garage[0].isDefault = true }
        setVehicles(garage, actionName: actionName, undoManager: undoManager)
    }

    public func setLastPrice(milli: Int, for unit: EnergyUnit) {
        var prices = lastPrices
        if unit == .gallons { prices.gasMilli = milli } else { prices.electricityMilli = milli }
        guard prices != lastPrices else { return }
        lastPrices = prices
        revision += 1
    }

    private func setVehicles(_ garage: [GarageVehicle], actionName: String, undoManager: UndoManager?) {
        let old = vehicles
        guard garage != old else { return }
        vehicles = garage
        revision += 1
        registerUndo(of: CostsGarageWrite(before: old, after: garage), actionName, undoManager)
    }

    // MARK: Undo

    /// Registers `write`'s undo on the writing window's manager: it puts back what the write changed onto the trip as it stands, and
    /// registers its redo (`reversed`) the same way. An undo or redo that would change nothing writes nothing and registers nothing.
    /// The handler runs on the main actor (the SDK's `registerUndo` takes a `@MainActor` handler); the manager is held weakly, as the
    /// window holds it.
    private func registerUndo(of write: CostsRecordWrite<TripCostFields>, trip tripID: UUID, _ actionName: String, _ manager: UndoManager?) {
        guard let manager else { return }
        manager.registerUndo(withTarget: self) { [weak manager] store in
            let current = store.tripCosts(tripID), undone = write.undone(onto: current)
            guard let manager, undone != current else { return }
            store.trips[tripID] = undone
            store.revision += 1
            store.registerUndo(of: write.reversed, trip: tripID, actionName, manager)
        }
        manager.setActionName(actionName)
    }

    private func registerUndo(of write: CostsRecordWrite<StopCostFields>, stop stopID: UUID, _ actionName: String, _ manager: UndoManager?) {
        guard let manager else { return }
        manager.registerUndo(withTarget: self) { [weak manager] store in
            let current = store.stopCosts(stopID), undone = Self.kept(write.undone(onto: current))
            guard let manager, undone != current else { return }
            store.stops[stopID] = undone
            store.revision += 1
            store.registerUndo(of: write.reversed, stop: stopID, actionName, manager)
        }
        manager.setActionName(actionName)
    }

    /// A stop's record as it may be stored: a Charge stop holds no typed price. Every write of a stop's record, and every undo and redo of
    /// one, goes through here, so no writer and no undo across two windows can leave a price on a stop that no price can be typed at.
    private static func kept(_ fields: StopCostFields) -> StopCostFields {
        guard fields.role == .charge else { return fields }
        var kept = fields
        kept.fuelPrice = nil
        return kept
    }

    /// A vehicle as it may be stored: its grade is one its kind takes, else the kind's first (electricity for an electric vehicle). Every
    /// write of a vehicle, and every undo and redo of one, goes through here, so no Save or undo across two windows leaves a vehicle on a
    /// grade it cannot be costed at. Only a kind and a grade this build knows are changed.
    private static func kept(_ vehicle: Vehicle) -> Vehicle {
        let takes: [Vehicle.FuelGrade] = vehicle.kind == .electric ? [.electricity] : vehicle.kind.fuelGrades
        guard Vehicle.Kind.allCases.contains(vehicle.kind), Vehicle.FuelGrade.allCases.contains(vehicle.fuelGrade), let first = takes.first,
              !takes.contains(vehicle.fuelGrade) else { return vehicle }
        var kept = vehicle
        kept.fuelGrade = first
        return kept
    }

    private func registerUndo(of write: CostsGarageWrite, _ actionName: String, _ manager: UndoManager?) {
        guard let manager else { return }
        manager.registerUndo(withTarget: self) { [weak manager] store in
            let undone = write.undone(onto: store.vehicles, stamp: store.now(), as: { Self.kept($0) })
            guard let manager, undone != store.vehicles else { return }
            store.vehicles = undone
            store.revision += 1
            store.registerUndo(of: write.reversed, actionName, manager)
        }
        manager.setActionName(actionName)
    }
}
