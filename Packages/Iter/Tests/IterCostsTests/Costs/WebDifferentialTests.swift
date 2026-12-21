import Foundation
import Testing
import IterCosts

/// Fixtures/web-differential.json holds 160 seeded random trips that make-web-differential.mjs ran through the web planner's own
/// `planTrip`: unknown legs, no vehicle, missing prices and MPG, EVs carrying MPGe, plug-in hybrids, multi-night and unpriced lodging,
/// and 43 trips in the web's station mode, where each leg has its own price. Each record has the inputs in this API's terms and every
/// leg, day and trip figure the web code produced; this test must reproduce all of them, nil for null, and the number of days.
///
/// Two columns of the fixture are not compared: minutes (the web's `min` and `driveMin`; Iter shows its own `drivingShownMinutes`,
/// so IterCosts has no minutes) and the trip's `days` (Iter shows `Trip.dayCount`).
@Suite struct WebDifferentialTests {
    struct File: Decodable { var cases: [Trip] }

    struct Trip: Decodable {
        struct WebVehicle: Decodable { var kind: String; var city: Double?; var hwy: Double?; var comb: Double?; var kwh: Double? }
        struct WebFuel: Decodable { var basis: String; var custom: Double?; var gas: Int?; var kwh: Int? }
        /// [day, meters, seconds, 1 if the leg has a result, the leg's own price in thousandths or null]
        var legs: [[Int?]]
        /// [day, nights, cents or null]
        var lodging: [[Int?]]
        var vehicle: WebVehicle?
        var fuel: WebFuel
        var unit: String?
        var phev: Bool
        var stationMode: Bool
        /// [tenths of a mile, minutes, gallon or kWh tenths, cents]
        var legsOut: [[Int?]]
        /// [tenths of a mile, minutes, energy tenths, fuel cents, nights, lodging cents]
        var daysOut: [[Int?]]
        /// [tenths of a mile, minutes, energy tenths, fuel cents, lodging cents, unpriced nights, total cents, days, nights]
        var totals: [Int?]
    }

    /// A fixture row without the columns this API does not have.
    static func without(_ row: [Int?], _ columns: Set<Int>) -> [Int?] {
        row.enumerated().filter { !columns.contains($0.offset) }.map(\.element)
    }

    @Test func everyTripMatchesWhatTheWebPlannerComputed() throws {
        let url = try #require(Bundle.module.resourceURL).appending(path: "Fixtures/web-differential.json")
        let trips = try JSONDecoder().decode(File.self, from: Data(contentsOf: url)).cases
        #expect(trips.count == 160 && trips.filter(\.stationMode).count == 43)
        let kinds: [String: Vehicle.Kind] = ["gas": .gas, "diesel": .diesel, "hybrid": .hybrid, "phev": .plugInHybrid, "ev": .electric]
        for (number, trip) in trips.enumerated() {
            let legs = trip.legs.map { CostLeg(dayIndex: $0[0] ?? 0, distanceMeters: $0[1] ?? 0, priceMilli: $0[4], hasResult: $0[3] == 1) }
            let lodging = trip.lodging.map { LodgingCost(dayIndex: $0[0] ?? 0, nights: $0[1] ?? 0, cents: $0[2]) }
            let vehicle = trip.vehicle.flatMap { web in
                kinds[web.kind].map { Vehicle(name: "web", kind: $0, cityMPG: web.city, highwayMPG: web.hwy, combinedMPG: web.comb, kWhPer100Miles: web.kwh) }
            }
            let basis: FuelSettings.MPGBasis = switch trip.fuel.basis {
            case "hwy": .highway
            case "custom": .custom(trip.fuel.custom)
            default: .combined
            }
            let summary = TripCosts.compute(legs: legs, lodging: lodging, vehicle: vehicle,
                                            fuel: FuelSettings(mpgBasis: basis, gasPriceMilli: trip.fuel.gas, electricityPriceMilli: trip.fuel.kwh))
            let unit: EnergyUnit? = switch trip.unit {
            case "gallons": .gallons
            case "kwh": .kilowattHours
            default: nil
            }
            #expect(summary.unit == unit, "trip \(number)")
            #expect(summary.plugInHybridGasOnly == trip.phev, "trip \(number)")
            #expect(summary.legs.map { [$0.tenthsOfMiles, $0.energyTenths, $0.fuelCents] } == trip.legsOut.map { Self.without($0, [1]) }, "trip \(number): legs")
            #expect(summary.days.map { (day: DayCosts) -> [Int?] in
                [day.tenthsOfMiles, day.energyTenths, day.fuelCents, day.nights, day.lodgingCents]
            } == trip.daysOut.map { Self.without($0, [1]) }, "trip \(number): days")
            let t = summary.totals
            let totals: [Int?] = [t.tenthsOfMiles, t.energyTenths, t.fuelCents, t.lodgingCents, t.unpricedNights, t.totalCents, t.nights]
            #expect(totals == Self.without(trip.totals, [1, 7]), "trip \(number): totals")
        }
    }
}
