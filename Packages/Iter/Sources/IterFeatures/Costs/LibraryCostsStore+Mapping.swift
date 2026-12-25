import Foundation
import IterCosts
import IterModel

/// The saved records as the cost models read them, and back. Reading never fails: an unknown raw value reads as none, a price with no
/// date reads as typed at the epoch. Writing stores only what the typed value changed since it was read, so a raw column this build
/// cannot read is written back as it was (LibraryCostsStore).
extension LibraryCostsStore {
    // MARK: Trip

    static func fields(_ stored: StoredTripCosts) -> TripCostFields {
        TripCostFields(
            vehicleID: stored.vehicleID, fuelBasis: stored.fuelBasisRaw.flatMap(FuelBasis.init(rawValue:)), customMPG: stored.customMPG,
            fuelGrade: stored.fuelGradeRaw.flatMap(Vehicle.FuelGrade.init(rawValue:)),
            gasPrice: price(stored.gasPriceMilli, stored.gasPriceSetAt, stored.gasPriceGradeRaw),
            electricityPriceMilli: stored.electricityPriceMilli, dayStartMinutes: stored.dayStartMinutes,
            dayStartOverrides: stored.dayStartOverrides, drivingLimitMinutes: stored.drivingLimitMinutes,
            latestArrivalMinutes: stored.latestArrivalMinutes,
            transferTimingDefault: stored.transferTimingDefaultRaw.flatMap(TransferTiming.init(rawValue:)),
            nightlyBudgetCents: stored.nightlyBudgetCents, fuelReservePercent: stored.fuelReservePercent,
            avoidTolls: stored.avoidTolls, avoidHighways: stored.avoidHighways)
    }

    /// `base` with the columns of every field of `fields` that differs from `old`, which is what `base` read as.
    static func stored(_ fields: TripCostFields, over base: StoredTripCosts, was old: TripCostFields) -> StoredTripCosts {
        var s = base
        if fields.vehicleID != old.vehicleID { s.vehicleID = fields.vehicleID }
        if fields.fuelBasis != old.fuelBasis { s.fuelBasisRaw = fields.fuelBasis?.rawValue }
        if fields.customMPG != old.customMPG { s.customMPG = fields.customMPG }
        if fields.fuelGrade != old.fuelGrade { s.fuelGradeRaw = fields.fuelGrade?.rawValue }
        if fields.gasPrice != old.gasPrice {
            s.gasPriceMilli = fields.gasPrice?.milli
            s.gasPriceSetAt = fields.gasPrice?.setAt
            s.gasPriceGradeRaw = fields.gasPrice?.grade?.rawValue
        }
        if fields.electricityPriceMilli != old.electricityPriceMilli { s.electricityPriceMilli = fields.electricityPriceMilli }
        if fields.dayStartMinutes != old.dayStartMinutes { s.dayStartMinutes = fields.dayStartMinutes }
        // Each day's start is its own entry: another day's, which this build cannot read or did not change, stays.
        for day in Set(fields.dayStartOverrides.keys).union(old.dayStartOverrides.keys)
        where fields.dayStartOverrides[day] != old.dayStartOverrides[day] {
            s.dayStartOverrides[day] = fields.dayStartOverrides[day]
        }
        if fields.drivingLimitMinutes != old.drivingLimitMinutes { s.drivingLimitMinutes = fields.drivingLimitMinutes }
        if fields.latestArrivalMinutes != old.latestArrivalMinutes { s.latestArrivalMinutes = fields.latestArrivalMinutes }
        if fields.transferTimingDefault != old.transferTimingDefault { s.transferTimingDefaultRaw = fields.transferTimingDefault?.rawValue }
        if fields.nightlyBudgetCents != old.nightlyBudgetCents { s.nightlyBudgetCents = fields.nightlyBudgetCents }
        if fields.fuelReservePercent != old.fuelReservePercent { s.fuelReservePercent = fields.fuelReservePercent }
        if fields.avoidTolls != old.avoidTolls { s.avoidTolls = fields.avoidTolls }
        if fields.avoidHighways != old.avoidHighways { s.avoidHighways = fields.avoidHighways }
        return s
    }

    // MARK: Stop

    static func fields(_ stored: StoredStopCosts) -> StopCostFields {
        StopCostFields(
            role: stored.roleRaw.flatMap(StopRole.init(rawValue:)), isSkipped: stored.isSkipped, stayNights: stored.stayNights,
            stayTotalCents: stored.stayTotalCents, stayURL: stored.stayURL, stayConfirmation: stored.stayConfirmation,
            stayNotes: stored.stayNotes, stayMapItemID: stored.stayMapItemID,
            fuelPrice: price(stored.fuelPriceMilli, stored.fuelPriceSetAt, stored.fuelPriceGradeRaw))
    }

    static func stored(_ fields: StopCostFields, over base: StoredStopCosts, was old: StopCostFields) -> StoredStopCosts {
        var s = base
        if fields.role != old.role { s.roleRaw = fields.role?.rawValue }
        if fields.isSkipped != old.isSkipped { s.isSkipped = fields.isSkipped }
        if fields.stayNights != old.stayNights { s.stayNights = fields.stayNights }
        if fields.stayTotalCents != old.stayTotalCents { s.stayTotalCents = fields.stayTotalCents }
        if fields.stayURL != old.stayURL { s.stayURL = fields.stayURL }
        if fields.stayConfirmation != old.stayConfirmation { s.stayConfirmation = fields.stayConfirmation }
        if fields.stayNotes != old.stayNotes { s.stayNotes = fields.stayNotes }
        if fields.stayMapItemID != old.stayMapItemID {
            s.stayMapItemID = fields.stayMapItemID
        }
        if fields.fuelPrice != old.fuelPrice {
            s.fuelPriceMilli = fields.fuelPrice?.milli
            s.fuelPriceSetAt = fields.fuelPrice?.setAt
            s.fuelPriceGradeRaw = fields.fuelPrice?.grade?.rawValue
        }
        return s
    }

    private static func price(_ milli: Int?, _ setAt: Date?, _ gradeRaw: String?) -> TypedPrice? {
        milli.map { TypedPrice(milli: $0, setAt: setAt ?? Date(timeIntervalSince1970: 0), grade: gradeRaw.flatMap(Vehicle.FuelGrade.init(rawValue:))) }
    }

    // MARK: Vehicle

    /// A vehicle whose kind this build does not know reads as a gas vehicle (`Vehicle.Kind` has no unknown case); a grade it does not know
    /// reads as the kind's first.
    static func garageVehicle(_ stored: StoredVehicle) -> GarageVehicle {
        let kind = Vehicle.Kind(rawValue: stored.kindRaw) ?? .gas
        let grade = Vehicle.FuelGrade(rawValue: stored.fuelGradeRaw) ?? (kind == .electric ? .electricity : (kind.fuelGrades.first ?? .regular))
        let vehicle = Vehicle(id: stored.id, name: stored.name, year: stored.year, make: stored.make, model: stored.model, trim: stored.trim,
                              kind: kind, fuelGrade: grade, cityMPG: stored.cityMPG, highwayMPG: stored.highwayMPG,
                              combinedMPG: stored.combinedMPG, kWhPer100Miles: stored.kWhPer100Miles, rangeMiles: stored.rangeMiles,
                              tankGallons: stored.tankGallons, epaID: stored.epaID)
        return GarageVehicle(vehicle: vehicle, isDefault: stored.isDefault, createdAt: stored.createdAt, updatedAt: stored.updatedAt)
    }

    /// `base` (nil for a new vehicle) with the columns of every field of `item` that differs from `old`, which is what `base` read as.
    static func stored(_ item: GarageVehicle, over base: StoredVehicle?, was old: GarageVehicle?) -> StoredVehicle {
        let v = item.vehicle
        var s = base ?? StoredVehicle(id: v.id, name: v.name, kindRaw: v.kind.rawValue, fuelGradeRaw: v.fuelGrade.rawValue, isDefault: item.isDefault,
                                      createdAt: item.createdAt, updatedAt: item.updatedAt)
        let o = old?.vehicle
        if base == nil || v.name != o?.name { s.name = v.name }
        if base == nil || v.year != o?.year { s.year = v.year }
        if base == nil || v.make != o?.make { s.make = v.make }
        if base == nil || v.model != o?.model { s.model = v.model }
        if base == nil || v.trim != o?.trim { s.trim = v.trim }
        if base == nil || v.kind != o?.kind { s.kindRaw = v.kind.rawValue }
        if base == nil || v.fuelGrade != o?.fuelGrade { s.fuelGradeRaw = v.fuelGrade.rawValue }
        if base == nil || v.cityMPG != o?.cityMPG { s.cityMPG = v.cityMPG }
        if base == nil || v.highwayMPG != o?.highwayMPG { s.highwayMPG = v.highwayMPG }
        if base == nil || v.combinedMPG != o?.combinedMPG { s.combinedMPG = v.combinedMPG }
        if base == nil || v.kWhPer100Miles != o?.kWhPer100Miles { s.kWhPer100Miles = v.kWhPer100Miles }
        if base == nil || v.rangeMiles != o?.rangeMiles { s.rangeMiles = v.rangeMiles }
        if base == nil || v.tankGallons != o?.tankGallons { s.tankGallons = v.tankGallons }
        if base == nil || v.epaID != o?.epaID { s.epaID = v.epaID }
        s.isDefault = item.isDefault
        s.createdAt = item.createdAt
        s.updatedAt = item.updatedAt
        return s
    }
}
