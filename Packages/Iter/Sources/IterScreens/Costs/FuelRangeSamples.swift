import IterCosts
import IterFeatures
import IterModel
import SwiftUI

/// The fuel range check's states for previews and the Mac references (DESIGN 6.7, 2.13), each one input away from the Montana sample, so
/// every figure on show is one the app's models gave. The Camry's 15.8 gal is Toyota's figure for the front-wheel-drive 2023 car: EPA's data
/// carries no tank size, so he types it.
extension CostsSettingsSample {
    /// The check on at `reserve`, the Camry with its tank: Reserve "15%" and the foot.
    static func fuelRangeOn(reserve: Int = FuelRangeRowValue.firstReserve) -> Self {
        Self { montana, seed in
            seed.vehicles[0].vehicle.tankGallons = 15.8
            seed.trips[montana.trip.id] = TripCostFields(fuelReservePercent: reserve)
        }
    }

    /// The check on, the Camry as the catalogue gives it, with no tank: "Needs the vehicle's tank size".
    static func fuelRangeNeedsTank() -> Self {
        Self { montana, seed in seed.trips[montana.trip.id] = TripCostFields(fuelReservePercent: FuelRangeRowValue.firstReserve) }
    }

    /// The check on, the Camry with its tank but saved with no highway figure, the trip on Highway: "Needs the vehicle's economy".
    static func fuelRangeNeedsEconomy() -> Self {
        Self { montana, seed in
            seed.vehicles[0].vehicle.tankGallons = 15.8
            seed.vehicles[0].vehicle.highwayMPG = nil
            seed.trips[montana.trip.id] = TripCostFields(fuelBasis: .highway, fuelReservePercent: FuelRangeRowValue.firstReserve)
        }
    }

    /// An electric vehicle with its range alone in the Garage, the check on: "Assumes a full charge…", nothing gas-shaped.
    static func fuelRangeElectric(rangeMiles: Int? = 272) -> Self {
        Self { montana, seed in
            let car = Vehicle(name: "2024 Hyundai Ioniq 6", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.5, rangeMiles: rangeMiles)
            seed.vehicles = [GarageVehicle(vehicle: car, isDefault: true, createdAt: montana.typedAt, updatedAt: montana.typedAt)]
            seed.trips[montana.trip.id] = TripCostFields(fuelReservePercent: FuelRangeRowValue.firstReserve)
        }
    }
}

extension CostsPreviewValues {
    /// Montana with Libby kept as a Sight stop (no Fuel stop on the trip), the Camry's 15.8 gal, the check at 15%, a 4 h driving limit and a
    /// noon latest arrival: one stretch of 501.2 mi against about 429 mi (15.8 × 32 × 0.85 = 429.76) runs out on the drive into Spokane, so
    /// day 2 carries "No fuel stop for 501.2 mi · range about 429 mi" between "Over 4 h of driving" (it drives 5 h 3 min) and "Arrives after
    /// 12:00 PM" (it arrives about 12:18 PM PDT). The schedule's two flags are given in the reverse of DESIGN's order: the pane orders them.
    static let fuelRange: Sample = fuelRangeSample(tankGallons: 15.8)

    /// The same with the tank at `tankGallons`: the reference's bite proof draws 15.7 gal, "about 427 mi".
    static func fuelRangeSample(tankGallons: Double) -> Sample {
        let limit = 240, latest = LocalTime(hour: 12, minute: 0)
        let sample = montanaSample { base, seed in
            seed.vehicles[0].vehicle.tankGallons = tankGallons
            seed.stops[base.stopIDs[2]]?.role = .sight
            seed.trips[base.trip.id] = TripCostFields(drivingLimitMinutes: limit, latestArrivalMinutes: latest.minutesSinceMidnight,
                                                      fuelReservePercent: FuelRangeRowValue.firstReserve)
        }
        var schedule = sample.schedule
        schedule[1].flags = [.arrivesAfterLatest(latest), .overDrivingLimit(minutes: limit)]
        return Sample(bar: sample.bar, days: sample.days, schedule: schedule, driveFuel: sample.driveFuel, summary: sample.summary,
                      today: sample.today)
    }
}

#Preview("Fuel range check on, Route shown") {
    NavigationStack { TripSettingsPage(model: CostsSettingsSample.fuelRangeOn().settings(), showsRoute: true) }
}

#Preview("Fuel range check needs the tank size") {
    NavigationStack { TripSettingsPage(model: CostsSettingsSample.fuelRangeNeedsTank().settings(), onEditVehicle: { _ in }) }
}

#Preview("Day 2: no fuel stop for 501.2 mi") {
    CostsPreviewValues.fuelRange.pane(1).padding().frame(width: 402)
}
