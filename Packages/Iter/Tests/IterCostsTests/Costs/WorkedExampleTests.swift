import Testing
import IterCosts

/// SPEC §5.10, the Montana trip, from the fixture's own meters, MPG and price. The expected numbers are the spec's, each
/// re-derived here by exact rational arithmetic (round half up) before being trusted; the unrounded value is beside it where rounding matters.
@Suite struct WorkedExampleTests {
    @Test func gasLegs() throws {
        let fx = try MontanaFixture.load()
        let (legs, lodging) = try fx.costInputs()
        #expect(fx.gasPriceMilli == 3098)
        let summary = compute(legs, lodging: lodging, vehicle: try fx.gas, fuel: FuelSettings(gasPriceMilli: fx.gasPriceMilli))
        #expect(summary.unit == .gallons)
        #expect(!summary.plugInHybridGasOnly)
        // meters × 10 / 1609.344: 1749.9988, 584.0019, 895.9986, 1053.0005, 728.9989
        #expect(summary.legs.map(\.tenthsOfMiles) == [1750, 584, 896, 1053, 729])
        // mi10 / 32 mpg: 54.6875, 18.25, 28.0, 32.90625, 22.78125
        #expect(summary.legs.map(\.energyTenths) == [55, 18, 28, 33, 23])
        // gal10 × 3098 / 100: 1703.9, 557.64, 867.44, 1022.34, 712.54
        #expect(summary.legs.map(\.fuelCents) == [1704, 558, 867, 1022, 713])
        #expect(summary.legs.map(\.priceMilli) == Array(repeating: 3098, count: 5))
    }

    @Test func gasDaysAndTrip() throws {
        let fx = try MontanaFixture.load()
        let (legs, lodging) = try fx.costInputs()
        let summary = compute(legs, lodging: lodging, vehicle: try fx.gas, fuel: FuelSettings(gasPriceMilli: fx.gasPriceMilli))
        #expect(summary.days.count == 2)
        // Day 1: 1750 + 584, 55 + 18, 1704 + 558, one night at 18900.
        let day1 = summary.days[0], day2 = summary.days[1]
        #expect([day1.tenthsOfMiles, day1.energyTenths, day1.fuelCents] == [2334, 73, 2262])
        #expect([day1.nights, day1.lodgingCents, day1.totalCents] == [1, 18900, 2262 + 18900])
        // Day 2: 896 + 1053 + 729, 28 + 33 + 23, 867 + 1022 + 713; no lodging after the last stop.
        #expect([day2.tenthsOfMiles, day2.energyTenths, day2.fuelCents] == [2678, 84, 2602])
        #expect([day2.nights, day2.lodgingCents, day2.totalCents] == [0, nil, 2602])
        // Trip: 2334 + 2678, 73 + 84, 2262 + 2602, and 4864 + 18900.
        let trip = summary.totals
        #expect([trip.tenthsOfMiles, trip.energyTenths, trip.fuelCents] == [5012, 157, 4864])
        #expect([trip.lodgingCents, trip.totalCents, trip.nights, trip.unpricedNights] == [18900, 23764, 1, 0])
    }

    @Test func electricVariant() throws {
        let fx = try MontanaFixture.load()
        let (legs, lodging) = try fx.costInputs()
        #expect(FuelSettings.milli(fromDollars: 0.16) == 160)
        // The trip has a gas price too: an EV does not use it.
        let summary = compute(legs, lodging: lodging, vehicle: try fx.electric, fuel: FuelSettings(gasPriceMilli: 3098, electricityPriceMilli: 160))
        #expect(summary.unit == .kilowattHours)
        #expect(summary.legs.map(\.energyTenths) == [438, 146, 224, 263, 182])      // mi10 × 25 / 100: 437.5, 146.0, 224.0, 263.25, 182.25
        #expect(summary.legs.map(\.fuelCents) == [701, 234, 358, 421, 291])         // kwh10 × 160 / 100: 700.8, 233.6, 358.4, 420.8, 291.2
        #expect(summary.legs.map(\.priceMilli) == Array(repeating: 160, count: 5))
        #expect(summary.days.map(\.energyTenths) == [584, 669])
        #expect(summary.days.map(\.fuelCents) == [935, 1070])
        #expect([summary.totals.energyTenths, summary.totals.fuelCents, summary.totals.totalCents] == [1253, 2005, 2005 + 18900])
        #expect(compute(legs, lodging: lodging, vehicle: try fx.electric, fuel: FuelSettings(electricityPriceMilli: 160)) == summary)
    }

    @Test func anElectricVehicleNeverUsesItsMPGe() {
        let leg = CostLeg(dayIndex: 0, distanceMeters: 281_635)
        for basis in [FuelSettings.MPGBasis.combined, .highway, .custom(50)] {
            let result = compute([leg], vehicle: testEV, fuel: FuelSettings(mpgBasis: basis, gasPriceMilli: 3098, electricityPriceMilli: 160)).legs[0]
            #expect(result.energyTenths == 438, "\(basis)")
        }
        // With no kWh figure there is nothing to cost, however good the MPGe looks.
        var noKWh = testEV
        noKWh.kWhPer100Miles = nil
        let unknown = compute([leg], vehicle: noKWh, fuel: FuelSettings(gasPriceMilli: 3098, electricityPriceMilli: 160)).legs[0]
        #expect([unknown.energyTenths, unknown.fuelCents] == [nil, nil])
    }

    @Test func highwayAndCustomBases() throws {
        let fx = try MontanaFixture.load()
        let (legs, lodging) = try fx.costInputs()
        let car = try fx.gas
        // mi10 / 39: 44.87, 14.97, 22.97, 27.0 exactly, 18.69
        let highway = compute(legs, lodging: lodging, vehicle: car, fuel: FuelSettings(mpgBasis: .highway, gasPriceMilli: 3098))
        #expect(highway.legs.map(\.energyTenths) == [45, 15, 23, 27, 19])
        // mi10 / 27.5: 63.64, 21.24, 32.58, 38.29, 26.51; then × 3098 / 100: 1982.72, 650.58, 1022.34, 1177.24, 836.46
        let custom = compute(legs, lodging: lodging, vehicle: car, fuel: FuelSettings(mpgBasis: .custom(27.5), gasPriceMilli: 3098))
        #expect(custom.legs.map(\.energyTenths) == [64, 21, 33, 38, 27])
        #expect(custom.legs.map(\.fuelCents) == [1983, 651, 1022, 1177, 836])
        #expect([custom.totals.energyTenths, custom.totals.fuelCents, custom.totals.totalCents] == [183, 5669, 5669 + 18900])
        // A custom figure needs nothing from the vehicle, and "custom, nothing typed yet" is unknown rather than a fall back to combined.
        let bare = Vehicle(name: "no MPG on file", kind: .gas)
        #expect(compute(legs, lodging: lodging, vehicle: bare, fuel: FuelSettings(mpgBasis: .custom(27.5), gasPriceMilli: 3098)).legs == custom.legs)
        #expect(compute(legs, lodging: lodging, vehicle: car, fuel: FuelSettings(mpgBasis: .custom(nil), gasPriceMilli: 3098)).totals.energyTenths == nil)
    }

    @Test func aPlugInHybridIsCostedOnItsGasMPGAndSaysSo() throws {
        let fx = try MontanaFixture.load()
        let (legs, lodging) = try fx.costInputs()
        var phev = try fx.gas
        phev.kind = .plugInHybrid
        phev.kWhPer100Miles = 30
        let summary = compute(legs, lodging: lodging, vehicle: phev, fuel: FuelSettings(gasPriceMilli: 3098, electricityPriceMilli: 160))
        #expect(summary.plugInHybridGasOnly)
        #expect(summary.unit == .gallons)
        #expect([summary.totals.energyTenths, summary.totals.fuelCents] == [157, 4864])
        #expect(!compute(legs, lodging: lodging, vehicle: try fx.gas).plugInHybridGasOnly)
        for kind in [Vehicle.Kind.hybrid, .diesel] {
            var other = try fx.gas
            other.kind = kind
            #expect(compute(legs, lodging: lodging, vehicle: other).unit == .gallons)
            #expect(!compute(legs, lodging: lodging, vehicle: other).plugInHybridGasOnly)
        }
    }
}
