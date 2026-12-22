import Foundation
import IterCosts

/// The undo every `CostsStoring` registers, in one place so every store keeps the same contract (`CostsStoring`): the in-memory store and
/// the saved store alike. A write is kept as its record before and after; undoing it puts back the before-values of exactly the
/// fields it changed, onto the record as it stands then, and its redo (`reversed`) puts back the after-values the same way. So an undo
/// never touches a field another window wrote since, unless this write changed that field too, when the last undo (or redo) wins.
struct CostsRecordWrite<Record: Equatable> {
    let before: Record
    let after: Record
    let fields: [CostsFieldMerge<Record>]

    /// `current` with the before-values of the fields this write changed.
    func undone(onto current: Record) -> Record {
        var record = current
        for field in fields { field.merge(before, after, &record) }
        return record
    }

    /// The redo of this write's undo: the same fields, the after-values.
    var reversed: Self { Self(before: after, after: before, fields: fields) }
}

/// One field of a record, as an undo merges it.
struct CostsFieldMerge<Record> {
    /// So the lists can be checked against the type's stored properties.
    let path: PartialKeyPath<Record>
    /// Sets `onto`'s field to `side`'s value where `side` and `other` differ in it, and leaves it alone where they agree.
    let merge: (_ side: Record, _ other: Record, _ onto: inout Record) -> Void

    static func value<Value: Equatable>(_ path: WritableKeyPath<Record, Value>) -> Self {
        Self(path: path) { side, other, onto in
            if side[keyPath: path] != other[keyPath: path] { onto[keyPath: path] = side[keyPath: path] }
        }
    }

    /// A dictionary each of whose keys is a field of its own (each day's start is its own row, DESIGN 2.13): only the keys the two sides
    /// differ on, a key one side lacks removed or put back.
    static func keyed<Key: Hashable, Value: Equatable>(_ path: WritableKeyPath<Record, [Key: Value]>) -> Self {
        Self(path: path) { side, other, onto in
            for key in Set(side[keyPath: path].keys).union(other[keyPath: path].keys)
            where side[keyPath: path][key] != other[keyPath: path][key] {
                onto[keyPath: path][key] = side[keyPath: path][key]
            }
        }
    }
}

/// A write of the Garage, undone as `CostsRecordWrite` undoes a record, vehicle by vehicle and field by field:
/// - a vehicle it changed gets back the fields it changed, and keeps fields changed since;
/// - a vehicle it added goes, unless it has been changed since, when it stays;
/// - a vehicle it deleted comes back as it was, in its place;
/// - a vehicle another window has deleted since stays deleted.
///
/// The default goes back where the write found it if the write moved it; else it stays where it is now. Exactly one default whenever there
/// are any. `reversed` is the redo, the same rules the other way.
struct CostsGarageWrite {
    let before: [GarageVehicle]
    let after: [GarageVehicle]

    var reversed: Self { Self(before: after, after: before) }

    /// `stamp` is the vehicle's new `updatedAt` where another window has changed it since; a vehicle no one has touched since gets its own
    /// back, so a write and its undo in one window leave the Garage exactly as it was.
    @MainActor func undone(onto current: [GarageVehicle], stamp: Date) -> [GarageVehicle] {
        func record(_ id: UUID, in garage: [GarageVehicle]) -> GarageVehicle? { garage.first { $0.vehicle.id == id } }
        var garage = current, done: Set<UUID> = []
        for id in before.map(\.vehicle.id) + after.map(\.vehicle.id) where !done.contains(id) {
            done.insert(id)
            let old = record(id, in: before), new = record(id, in: after)
            guard old != new else { continue }
            if let index = garage.firstIndex(where: { $0.vehicle.id == id }) {
                if let old, let new {
                    let untouched = garage[index].updatedAt == new.updatedAt
                    garage[index].vehicle = CostsRecordWrite(before: old.vehicle, after: new.vehicle, fields: CostsUndoFields.vehicle)
                        .undone(onto: garage[index].vehicle)
                    if old.updatedAt != new.updatedAt { garage[index].updatedAt = untouched ? old.updatedAt : stamp }
                } else if let new, garage[index].vehicle == new.vehicle {
                    garage.remove(at: index)
                }
            } else if let old, new == nil {
                // Back after the nearest vehicle that came before it and is still here, so the Garage keeps its order.
                let preceding = before.prefix { $0.vehicle.id != id }.last { item in garage.contains { $0.vehicle.id == item.vehicle.id } }
                let index = preceding.flatMap { item in garage.firstIndex { $0.vehicle.id == item.vehicle.id } }.map { $0 + 1 } ?? 0
                garage.insert(old, at: index)
            }
        }
        let wasDefault = before.first { $0.isDefault }?.vehicle.id
        let movedDefault = wasDefault != after.first { $0.isDefault }?.vehicle.id
        let candidates = [movedDefault ? wasDefault : nil, current.first { $0.isDefault }?.vehicle.id, garage.first?.vehicle.id]
        let kept = candidates.compactMap { $0 }.first { id in garage.contains { $0.vehicle.id == id } }
        for index in garage.indices { garage[index].isDefault = garage[index].vehicle.id == kept }
        return garage
    }
}

/// Every stored field of the three records. A field missing here would not be undone: `CostsUndoWindowsTests` checks each list's DISTINCT
/// key paths against its type's stored properties, so a field added to a record must be added here. A dictionary whose keys
/// are each a field of their own is `keyed`; today that is `dayStartOverrides` alone.
@MainActor enum CostsUndoFields {
    static let trip: [CostsFieldMerge<TripCostFields>] = [
        .value(\.vehicleID), .value(\.fuelBasis), .value(\.customMPG), .value(\.fuelGrade), .value(\.gasPrice), .value(\.electricityPriceMilli),
        .value(\.dayStartMinutes), .keyed(\.dayStartOverrides), .value(\.drivingLimitMinutes), .value(\.latestArrivalMinutes),
        .value(\.transferTimingDefault), .value(\.nightlyBudgetCents),
    ]
    static let stop: [CostsFieldMerge<StopCostFields>] = [
        .value(\.role), .value(\.isSkipped), .value(\.stayNights), .value(\.stayTotalCents), .value(\.stayURL), .value(\.stayConfirmation),
        .value(\.stayNotes), .value(\.stayMapItemID), .value(\.fuelPrice),
    ]
    static let vehicle: [CostsFieldMerge<Vehicle>] = [
        .value(\.id), .value(\.name), .value(\.year), .value(\.make), .value(\.model), .value(\.trim), .value(\.kind), .value(\.fuelGrade),
        .value(\.cityMPG), .value(\.highwayMPG), .value(\.combinedMPG), .value(\.kWhPer100Miles), .value(\.rangeMiles), .value(\.tankGallons),
        .value(\.epaID),
    ]
}
