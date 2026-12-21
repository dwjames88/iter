import Foundation
import Testing
import IterCosts

/// The web planner's tests/plan/fixtures/montana.json (SPEC §5.10), copied unchanged, read the way the web tests read it: the legs'
/// meters, the cars' MPG and kWh, and the price all come from the file. Only the day each leg belongs to, and the lodging
/// after it, are worked out here, from the stops' order and Overnights: the job the Iter adapter will do from its own trip.
struct MontanaFixture: Decodable {
    struct Trip: Decodable {
        struct Gas: Decodable { var usdPerGal: Double }
        struct Fuel: Decodable { var gas: Gas? }
        struct Lodging: Decodable { var priceCents: Int? }
        struct Overnight: Decodable { var nights: Int; var lodging: Lodging? }
        struct Stop: Decodable {
            var type: String
            var skipped: Bool
            var lat: Double
            var lng: Double
            var overnight: Overnight?
        }
        var fuel: Fuel
        var stops: [Stop]
    }
    struct Car: Decodable {
        struct MPG: Decodable { var city: Double?; var hwy: Double?; var comb: Double? }
        var kind: String
        var mpg: MPG
        var kwh100: Double?
    }
    struct Leg: Decodable {
        var distanceMeters: Int
    }
    var trip: Trip
    var car: Car
    var evCar: Car
    var legs: [String: Leg]

    static func load() throws -> MontanaFixture {
        let url = try #require(Bundle.module.resourceURL).appending(path: "Fixtures/montana.json")
        return try JSONDecoder().decode(MontanaFixture.self, from: Data(contentsOf: url))
    }

    /// The web's `legKey`: coordinates to 5 places, from;to.
    private static func key(_ a: Trip.Stop, _ b: Trip.Stop) -> String {
        String(format: "%.5f,%.5f;%.5f,%.5f", a.lat, a.lng, b.lat, b.lng)
    }

    /// One CostLeg per hop between consecutive non-skipped stops (skipped stops are bridged). A day ends at each Overnight.
    func costInputs() throws -> (legs: [CostLeg], lodging: [LodgingCost]) {
        let live = trip.stops.filter { !$0.skipped }
        var day = 0, legs: [CostLeg] = [], lodging: [LodgingCost] = []
        for (from, to) in zip(live, live.dropFirst()) {
            let leg = try #require(self.legs[Self.key(from, to)])
            legs.append(CostLeg(dayIndex: day, distanceMeters: leg.distanceMeters))
            if to.type == "overnight", let night = to.overnight {
                lodging.append(LodgingCost(dayIndex: day, nights: night.nights, cents: night.lodging?.priceCents))
                day += 1
            }
        }
        return (legs, lodging)
    }

    /// A manual vehicle from the fixture's car document.
    func vehicle(_ car: Car) throws -> Vehicle {
        let kind: Vehicle.Kind = try #require(["gas": .gas, "diesel": .diesel, "hybrid": .hybrid, "phev": .plugInHybrid, "ev": .electric][car.kind])
        return Vehicle(name: "fixture", kind: kind, cityMPG: car.mpg.city, highwayMPG: car.mpg.hwy, combinedMPG: car.mpg.comb,
                       kWhPer100Miles: car.kwh100)
    }

    var gas: Vehicle { get throws { try vehicle(car) } }
    var electric: Vehicle { get throws { try vehicle(evCar) } }
    var gasPriceMilli: Int? { trip.fuel.gas.flatMap { FuelSettings.milli(fromDollars: $0.usdPerGal) } }
}
