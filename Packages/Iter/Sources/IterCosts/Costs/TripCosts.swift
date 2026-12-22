/// Fuel and trip cost arithmetic, ported from the web planner (SPEC §5.3, §5.4, §5.6; public/js/lib/plan/fuel.js and stats.js).
/// Pure: the same inputs give the same summary, and nothing here formats a number.
///
/// Every figure is rounded to display precision at the leg first, and days and trip are sums of those rounded legs (SPEC §1.2
/// A7), so what is on screen always adds up to what is on screen. A day or trip that depends on an unknown leg is unknown.
public enum TripCosts {
    /// `dayCount` is the trip's own count of days (Iter: `Trip.dayCount`); `days` has at least that many, so a trailing day with no drive
    /// and no lodging is still there to be shown. It grows to cover any leg or lodging that names a later day.
    public static func compute(dayCount: Int = 1, legs: [CostLeg], lodging: [LodgingCost], vehicle: Vehicle?, fuel: FuelSettings) -> TripCostSummary {
        let energy = Energy(vehicle: vehicle, fuel: fuel)
        let legCosts = legs.map(energy.costs(of:))
        let days = min(maxDayIndex + 1, max(dayCount, (legs.map(\.dayIndex) + lodging.map(\.dayIndex)).max().map { $0 + 1 } ?? 1))
        // A day's fuel adds up from 0 once the energy is known, since a leg may bring its own price. Only a trip with no legs at all
        // needs the trip's price to say 0 (web index.js:101, `zero`).
        let emptyDayCents = legs.isEmpty ? energy.zeroCents : energy.zeroEnergy
        let dayCosts = (0..<days).map { index -> DayCosts in
            let own = zip(legs, legCosts).filter { $0.0.dayIndex == index }.map { $0.1 }
            let stays = lodging.filter { $0.dayIndex == index }, prices = stays.compactMap(\.cents)
            return DayCosts(
                tenthsOfMiles: sum(own.map(\.tenthsOfMiles), from: 0), energyTenths: sum(own.map(\.energyTenths), from: energy.zeroEnergy),
                fuelCents: sum(own.map(\.fuelCents), from: emptyDayCents),
                nights: stays.reduce(0) { $0 + $1.nights }, lodgingCents: prices.isEmpty ? nil : prices.reduce(0, +),
                tenthsOfKilometers: sum(own.map(\.tenthsOfKilometers), from: 0))
        }
        let fuelCents = sum(dayCosts.map(\.fuelCents), from: 0)
        let lodgingCents = dayCosts.reduce(0) { $0 + ($1.lodgingCents ?? 0) }
        let totals = TripTotals(
            tenthsOfMiles: sum(dayCosts.map(\.tenthsOfMiles), from: 0), energyTenths: sum(dayCosts.map(\.energyTenths), from: 0),
            fuelCents: fuelCents, lodgingCents: lodgingCents, unpricedNights: lodging.filter { $0.cents == nil }.reduce(0) { $0 + $1.nights },
            totalCents: fuelCents.map { $0 + lodgingCents }, nights: dayCosts.reduce(0) { $0 + $1.nights },
            tenthsOfKilometers: sum(dayCosts.map(\.tenthsOfKilometers), from: 0))
        return TripCostSummary(unit: energy.unit, plugInHybridGasOnly: vehicle?.kind == .plugInHybrid, legs: legCosts, days: dayCosts, totals: totals)
    }
}

/// Integer division rounding half up: floor((2n + d) / 2d) for n >= 0, d > 0. Every division in the cost arithmetic goes through
/// it. Floating point gets exact halves wrong: 33 tenths of a mile at 4.4 mpg is 7.5 gallons-tenths, but 33 / 4.4 is
/// 7.499999999999999, which rounds to 7. The web planner learned this (stats.js `roundDiv`; SPEC §5.4) and so do not "simplify" this
/// into `(Double(n) / Double(d)).rounded()`.
private func roundDiv(_ n: Int, _ d: Int) -> Int {
    (2 * n + d) / (2 * d)
}

/// nil as soon as one value is nil; no values add up to `start`.
private func sum(_ values: [Int?], from start: Int?) -> Int? {
    values.reduce(start) { total, value in total.flatMap { running in value.map { running + $0 } } }
}

/// 1 mile is 1,609.344 m exactly: 1,609,344 mm. Every mile in the core comes from meters through it.
let millimetersPerMile = 1_609_344

/// Hundredths of a positive, finite figure (the web's `Math.round(x * 100)`); nil for anything else, which counts as unknown.
func positiveHundredths(_ value: Double?) -> Int? {
    guard let value, value > 0, value <= 10_000, let hundredths = Int(exactly: (value * 100).rounded()), hundredths > 0 else { return nil }
    return hundredths
}

/// A price in thousandths of a dollar, or nil when it is negative or beyond $10,000 a unit.
private func plausible(_ milli: Int?) -> Int? {
    milli.flatMap { (0...maxMilli).contains($0) ? $0 : nil }
}

/// How far the vehicle goes on a unit of energy, and what the trip pays for it (SPEC §5.3 `fuelModel`).
struct Energy {
    let unit: EnergyUnit?
    /// Miles per gallon, or kWh per 100 miles, times 100; nil when unknown.
    let hundredths: Int?
    let priceMilli: Int?

    init(vehicle: Vehicle?, fuel: FuelSettings) {
        var unit: EnergyUnit?, mpgOrKWh: Double?, price: Int?
        if let vehicle, vehicle.kind == .electric {
            // The vehicle's MPGe never enters: it is an efficiency rating, not what the car draws from a charger.
            unit = .kilowattHours
            mpgOrKWh = vehicle.kWhPer100Miles
            price = fuel.electricityPriceMilli
        } else if let vehicle {
            unit = .gallons
            mpgOrKWh = switch fuel.mpgBasis {
            case .combined: vehicle.combinedMPG
            case .highway: vehicle.highwayMPG
            case .custom(let value): value
            }
            price = fuel.gasPriceMilli
        }
        self.unit = unit
        self.hundredths = positiveHundredths(mpgOrKWh)
        self.priceMilli = plausible(price)
    }

    /// What a day with no legs adds up to: 0 where the energy (and for cost, the trip's price) is known, unknown where it is not.
    var zeroEnergy: Int? { hundredths == nil ? nil : 0 }
    var zeroCents: Int? { hundredths == nil || priceMilli == nil ? nil : 0 }

    func costs(of leg: CostLeg) -> LegCosts {
        guard leg.hasResult else { return LegCosts(tenthsOfMiles: nil, energyTenths: nil, fuelCents: nil, priceMilli: nil, tenthsOfKilometers: nil) }
        // 1 mile = 1609.344 m exactly, so meters × 10 / 1609.344 is meters × 10000 / 1609344. This is where a distance becomes tenths
        // of a mile; the gallons and cents below are computed from that rounded figure (RP21). Tenths of a kilometer are meters / 100.
        let miles10 = roundDiv(leg.distanceMeters * 10_000, millimetersPerMile)
        let energy10: Int? = hundredths.map { unit == .gallons ? roundDiv(miles10 * 100, $0) : roundDiv(miles10 * $0, 10_000) }
        // Only a leg with no price of its own takes the trip's; one with an out-of-range price has no price at all.
        let price = unit == .gallons ? (leg.priceMilli == nil ? priceMilli : plausible(leg.priceMilli)) : priceMilli
        return LegCosts(tenthsOfMiles: miles10, energyTenths: energy10,
                        fuelCents: energy10.flatMap { energy in price.map { roundDiv(energy * $0, 100) } }, priceMilli: price,
                        tenthsOfKilometers: roundDiv(leg.distanceMeters, 100))
    }
}
