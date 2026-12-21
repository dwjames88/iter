import Foundation
import Testing
import IterCosts

/// Several hundred seeded random trips. Each leg is checked against an independent oracle (exact decimal arithmetic, rounded half up),
/// then days against their legs and the trip against its days: the "parts sum to totals" guarantee of SPEC §1.2 A7, with unknown
/// propagating exactly as the web's `sum` does.
@Suite struct PropertyTests {
    /// SplitMix64: small, seeded and the same on every machine.
    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// A trip together with what the oracle needs to cost it: the rate in hundredths and the prices actually in force.
    struct Case {
        var legs: [CostLeg]
        var lodging: [LodgingCost]
        var vehicle: Vehicle?
        var fuel: FuelSettings
        var unit: EnergyUnit?
        var rate: Int?
        var tripPrice: Int?
        var dayCount: Int
    }

    static func makeCase(_ rng: inout Seeded) -> Case {
        func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &rng) < percent }
        func asDouble(_ hundredths: Int) -> Double { Double(hundredths) / 100 }

        // The vehicle: none, electric (with MPGe that must be ignored), or one of the four gasoline kinds.
        var vehicle: Vehicle?
        var unit: EnergyUnit?, rate: Int?
        var fuel = FuelSettings(
            gasPriceMilli: chance(15) ? nil : Int.random(in: 0...6000, using: &rng),
            electricityPriceMilli: chance(15) ? nil : Int.random(in: 0...600, using: &rng))
        let roll = Int.random(in: 0..<100, using: &rng)
        if roll < 10 {
            // no vehicle
        } else if roll < 30 {
            let kwh = chance(10) ? nil : Int.random(in: 1500...6000, using: &rng)
            vehicle = Vehicle(name: "ev", kind: .electric, cityMPG: 138, highwayMPG: 126, combinedMPG: 132, kWhPer100Miles: kwh.map(asDouble))
            unit = .kilowattHours
            rate = kwh
        } else {
            let mpgs = (0..<3).map { _ in chance(10) ? nil : Int.random(in: 300...9000, using: &rng) }
            let kind = [Vehicle.Kind.gas, .diesel, .hybrid, .plugInHybrid].randomElement(using: &rng) ?? .gas
            vehicle = Vehicle(name: "gas", kind: kind, cityMPG: mpgs[0].map(asDouble), highwayMPG: mpgs[1].map(asDouble),
                              combinedMPG: mpgs[2].map(asDouble), kWhPer100Miles: kind == .plugInHybrid ? 26 : nil)
            let custom = chance(10) ? nil : Int.random(in: 300...9000, using: &rng)
            switch Int.random(in: 0..<3, using: &rng) {
            case 0:
                fuel.mpgBasis = .combined
                rate = mpgs[2]
            case 1:
                fuel.mpgBasis = .highway
                rate = mpgs[1]
            default:
                fuel.mpgBasis = .custom(custom.map(asDouble))
                rate = custom
            }
            unit = .gallons
        }

        // Legs fall on non-decreasing days, some without a result, some with a price of their own; the odd distance sits on a boundary.
        var legs: [CostLeg] = [], day = 0
        for _ in 0..<Int.random(in: 0...12, using: &rng) {
            if chance(30) { day += Int.random(in: 1...2, using: &rng) }
            let meters = chance(10) ? [999_965, 999_966, 5311, 805, 0].randomElement(using: &rng) ?? 0 : Int.random(in: 0...1_500_000, using: &rng)
            legs.append(CostLeg(dayIndex: day, distanceMeters: meters,
                                priceMilli: chance(25) ? Int.random(in: 0...6000, using: &rng) : nil, hasResult: !chance(10)))
        }
        let lodging = (0...day).compactMap { index in
            chance(40) ? LodgingCost(dayIndex: index, nights: Int.random(in: 1...3, using: &rng),
                                     cents: chance(30) ? nil : Int.random(in: 0...50_000, using: &rng)) : nil
        }
        let tripPrice = unit == .gallons ? fuel.gasPriceMilli : fuel.electricityPriceMilli
        return Case(legs: legs, lodging: lodging, vehicle: vehicle, fuel: fuel, unit: unit, rate: rate, tripPrice: unit == nil ? nil : tripPrice,
                    dayCount: Int.random(in: 1...(day + 3), using: &rng))
    }

    // MARK: the oracle

    /// Round half up in exact decimal arithmetic.
    static func halfUp(_ x: Decimal) -> Int {
        var input = x, output = Decimal()
        NSDecimalRound(&output, &input, 0, .plain)
        return NSDecimalNumber(decimal: output).intValue
    }

    static func hundredths(_ h: Int) -> Decimal { Decimal(sign: .plus, exponent: -2, significand: Decimal(h)) }

    /// What one leg must come to, from the decimal definitions in SPEC §5.4.
    struct Expected: Equatable {
        var miles: Int?, energy: Int?, cents: Int?, price: Int?
    }

    static func expected(_ leg: CostLeg, _ c: Case) -> Expected {
        guard leg.hasResult else { return Expected() }
        let metersPerMile = Decimal(sign: .plus, exponent: -3, significand: 1_609_344)
        let miles = halfUp(Decimal(leg.distanceMeters) * 10 / metersPerMile)
        let energy: Int? = c.rate.map { rate in
            c.unit == .gallons ? halfUp(Decimal(miles) / hundredths(rate)) : halfUp(Decimal(miles) * hundredths(rate) / 100)
        }
        let price = c.unit == .gallons ? leg.priceMilli ?? c.tripPrice : c.tripPrice
        return Expected(miles: miles, energy: energy,
                        cents: energy.flatMap { e in price.map { halfUp(Decimal(e) * Decimal($0) / 100) } }, price: c.unit == nil ? nil : price)
    }

    /// nil as soon as one value is nil, written without `TripCosts`'s helper.
    static func total(_ values: [Int?], start: Int?) -> Int? {
        guard let start, !values.contains(where: { $0 == nil }) else { return nil }
        return values.compactMap { $0 }.reduce(start, +)
    }

    @Test func randomTripsAddUpAndMatchTheOracle() {
        var rng = Seeded(state: 20_261_221)
        var withUnknowns = 0, fullyKnown = 0
        for number in 0..<600 {
            let c = Self.makeCase(&rng)
            let summary = TripCosts.compute(dayCount: c.dayCount, legs: c.legs, lodging: c.lodging, vehicle: c.vehicle, fuel: c.fuel)
            let at = "trip \(number)"
            #expect(summary.unit == c.unit, "\(at)")
            #expect(summary.plugInHybridGasOnly == (c.vehicle?.kind == .plugInHybrid), "\(at)")

            // Legs against the oracle.
            let want = c.legs.map { Self.expected($0, c) }
            let got = summary.legs.map { Expected(miles: $0.tenthsOfMiles, energy: $0.energyTenths, cents: $0.fuelCents, price: $0.priceMilli) }
            #expect(got == want, "\(at): legs")

            // Days against their legs. A day with no legs adds up to 0 where the energy (and, for cost, the trip's price) is known.
            let dayCount = max(c.dayCount, ((c.legs.map(\.dayIndex) + c.lodging.map(\.dayIndex)).max() ?? 0) + 1)
            #expect(summary.days.count == dayCount, "\(at)")
            var dayFigures: [(miles: Int?, energy: Int?, cents: Int?)] = []
            for (index, day) in summary.days.enumerated() {
                let own = c.legs.indices.filter { c.legs[$0].dayIndex == index }.map { want[$0] }
                let figures = (miles: Self.total(own.map(\.miles), start: 0),
                               energy: Self.total(own.map(\.energy), start: c.rate == nil ? nil : 0),
                               // A day's fuel adds up from 0 once the energy is known (a leg may bring its own price); only a trip with no legs at all
                               // needs the trip's price to say 0.
                               cents: Self.total(own.map(\.cents), start: c.rate == nil || (c.legs.isEmpty && c.tripPrice == nil) ? nil : 0))
                dayFigures.append(figures)
                #expect([day.tenthsOfMiles, day.energyTenths, day.fuelCents] == [figures.miles, figures.energy, figures.cents], "\(at): day \(index)")
                let stays = c.lodging.filter { $0.dayIndex == index }, priced = stays.compactMap(\.cents)
                #expect(day.nights == stays.reduce(0) { $0 + $1.nights }, "\(at): day \(index) nights")
                #expect(day.lodgingCents == (priced.isEmpty ? nil : priced.reduce(0, +)), "\(at): day \(index) lodging")
                #expect(day.totalCents == figures.cents.map { $0 + (day.lodgingCents ?? 0) }, "\(at): day \(index) total")
            }

            // The trip against its days.
            let trip = summary.totals
            let nights = c.lodging.reduce(0) { $0 + $1.nights }
            let fuel = Self.total(dayFigures.map { $0.cents }, start: 0)
            let lodging = summary.days.reduce(0) { $0 + ($1.lodgingCents ?? 0) }
            #expect([trip.tenthsOfMiles, trip.energyTenths, trip.fuelCents] ==
                    [Self.total(dayFigures.map { $0.miles }, start: 0),
                     Self.total(dayFigures.map { $0.energy }, start: 0), fuel], "\(at): totals")
            let counted: [Int] = [trip.lodgingCents, trip.nights]
            #expect(counted == [lodging, nights], "\(at): lodging")
            #expect(trip.unpricedNights == summary.days.filter { $0.lodgingCents == nil }.reduce(0) { $0 + $1.nights }, "\(at)")
            #expect(trip.totalCents == fuel.map { $0 + lodging }, "\(at): total")

            // And the legs straight to the trip, with no day in between, when everything they add is known (a trip with no legs is the
            // no-leg-day rule, tested on its own).
            if c.legs.allSatisfy(\.hasResult) {
                #expect(trip.tenthsOfMiles == want.reduce(0) { $0 + ($1.miles ?? 0) }, "\(at): miles")
                if !want.isEmpty, !want.contains(where: { $0.energy == nil }) { #expect(trip.energyTenths == want.reduce(0) { $0 + ($1.energy ?? 0) }, "\(at): energy") }
                if !want.isEmpty, c.tripPrice != nil, !want.contains(where: { $0.cents == nil }) { #expect(trip.fuelCents == want.reduce(0) { $0 + ($1.cents ?? 0) }, "\(at): fuel") }
            }
            if trip.totalCents == nil { withUnknowns += 1 } else { fullyKnown += 1 }
        }
        // The generator must reach both sides, or the properties above prove little.
        #expect(withUnknowns > 100 && fullyKnown > 100, "unknown \(withUnknowns), known \(fullyKnown)")
    }
}
