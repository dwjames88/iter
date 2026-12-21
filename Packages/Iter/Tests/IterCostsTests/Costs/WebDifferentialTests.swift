import Foundation
import Testing
import IterCosts

/// Fixtures/web-differential.json holds 160 seeded random trips that make-web-differential.mjs ran through the web planner's own
/// `planTrip`: unknown legs, no vehicle (24), EVs carrying MPGe (20), plug-in hybrids, multi-night and unpriced lodging, 80 gas-family
/// trips at a fixed price (no leg has a price of its own, so the trip's runs), and 36 in the web's station mode, where each leg has its
/// own price; 13 of those have no trip price at all, and 11 of them still have a known fuel total. Each record has the inputs in this
/// API's terms and every leg, day and trip figure the web code produced; this test must reproduce all of them, nil for null. (The web's
/// minutes and calendar day count are not in the file: Iter has its own, `drivingShownMinutes` and `Trip.dayCount`.)
@Suite struct WebDifferentialTests {
    struct File: Decodable { var cases: [Trip] }

    struct Trip: Decodable {
        struct WebVehicle: Decodable { var kind: String; var city: Double?; var hwy: Double?; var comb: Double?; var kwh: Double? }
        struct WebFuel: Decodable { var basis: String; var custom: Double?; var gas: Int?; var kwh: Int? }
        /// [day, meters, 1 if the leg has a result, the leg's own price in thousandths or null]
        var legs: [[Int?]]
        /// [day, nights, cents or null]
        var lodging: [[Int?]]
        var vehicle: WebVehicle?
        var fuel: WebFuel
        var unit: String?
        var phev: Bool
        var stationMode: Bool
        /// [tenths of a mile, gallon or kWh tenths, cents]
        var legsOut: [[Int?]]
        /// [tenths of a mile, energy tenths, fuel cents, nights, lodging cents]
        var daysOut: [[Int?]]
        /// [tenths of a mile, energy tenths, fuel cents, lodging cents, unpriced nights, total cents, nights]
        var totals: [Int?]
    }

    @Test func everyTripMatchesWhatTheWebPlannerComputed() throws {
        let url = try #require(Bundle.module.resourceURL).appending(path: "Fixtures/web-differential.json")
        let trips = try JSONDecoder().decode(File.self, from: Data(contentsOf: url)).cases
        let station = trips.filter(\.stationMode)
        #expect(trips.count == 160 && station.count == 36)
        #expect(station.filter { $0.fuel.gas == nil }.count == 13 && station.filter { $0.fuel.gas == nil && $0.totals[2] != nil }.count == 11)
        #expect(trips.filter { !$0.stationMode }.allSatisfy { $0.legs.allSatisfy { $0[3] == nil } })
        let kinds: [String: Vehicle.Kind] = ["gas": .gas, "diesel": .diesel, "hybrid": .hybrid, "phev": .plugInHybrid, "ev": .electric]
        for (number, trip) in trips.enumerated() {
            let legs = trip.legs.map { CostLeg(dayIndex: $0[0] ?? 0, distanceMeters: $0[1] ?? 0, priceMilli: $0[3], hasResult: $0[2] == 1) }
            let lodging = trip.lodging.map { LodgingCost(dayIndex: $0[0] ?? 0, nights: $0[1] ?? 0, cents: $0[2]) }
            let vehicle = trip.vehicle.flatMap { web in
                kinds[web.kind].map { Vehicle(name: "web", kind: $0, cityMPG: web.city, highwayMPG: web.hwy, combinedMPG: web.comb, kWhPer100Miles: web.kwh) }
            }
            let basis: FuelSettings.MPGBasis = switch trip.fuel.basis {
            case "hwy": .highway
            case "custom": .custom(trip.fuel.custom)
            default: .combined
            }
            let summary = TripCosts.compute(dayCount: trip.daysOut.count, legs: legs, lodging: lodging, vehicle: vehicle,
                                            fuel: FuelSettings(mpgBasis: basis, gasPriceMilli: trip.fuel.gas, electricityPriceMilli: trip.fuel.kwh))
            let unit: EnergyUnit? = switch trip.unit {
            case "gallons": .gallons
            case "kwh": .kilowattHours
            default: nil
            }
            #expect(summary.unit == unit, "trip \(number)")
            #expect(summary.plugInHybridGasOnly == trip.phev, "trip \(number)")
            #expect(summary.legs.map { [$0.tenthsOfMiles, $0.energyTenths, $0.fuelCents] } == trip.legsOut, "trip \(number): legs")
            #expect(summary.days.map { (day: DayCosts) -> [Int?] in
                [day.tenthsOfMiles, day.energyTenths, day.fuelCents, day.nights, day.lodgingCents]
            } == trip.daysOut, "trip \(number): days")
            let t = summary.totals
            let totals: [Int?] = [t.tenthsOfMiles, t.energyTenths, t.fuelCents, t.lodgingCents, t.unpricedNights, t.totalCents, t.nights]
            #expect(totals == trip.totals, "trip \(number): totals")
        }
    }
}
