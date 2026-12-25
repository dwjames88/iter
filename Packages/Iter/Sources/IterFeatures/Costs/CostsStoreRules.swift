import Foundation
import IterCosts

/// What every `CostsStoring` stores a record as, in one place so the in-memory store and the saved store keep the same rules.
enum CostsStoreRules {
    /// A stop's record as it may be stored: a Charge stop holds no typed price. Every write of a stop's record, and every undo and redo of
    /// one, goes through here, so no writer and no undo across two windows can leave a price on a stop that no price can be typed at.
    static func kept(_ fields: StopCostFields) -> StopCostFields {
        guard fields.role == .charge else { return fields }
        var kept = fields
        kept.fuelPrice = nil
        return kept
    }

    /// A vehicle as it may be stored: its grade is one its kind takes, else the kind's first (electricity for an electric vehicle). Every
    /// write of a vehicle, and every undo and redo of one, goes through here, so no Save or undo across two windows leaves a vehicle on a
    /// grade it cannot be costed at. Only a kind and a grade this build knows are changed.
    static func kept(_ vehicle: Vehicle) -> Vehicle {
        let takes: [Vehicle.FuelGrade] = vehicle.kind == .electric ? [.electricity] : vehicle.kind.fuelGrades
        guard Vehicle.Kind.allCases.contains(vehicle.kind), Vehicle.FuelGrade.allCases.contains(vehicle.fuelGrade), let first = takes.first,
              !takes.contains(vehicle.fuelGrade) else { return vehicle }
        var kept = vehicle
        kept.fuelGrade = first
        return kept
    }
}
