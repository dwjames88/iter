import Testing
import IterCosts

/// The rounding edges the web planner's tests pin (tests/plan/fuel.test.js), ported one for one. All figures are rounded half up,
/// and `roundDiv` does it on integers because floating point does not.
@Suite struct RoundingTests {
    @Test func metersBecomeTenthsOfAMile() {
        // meters × 10 / 1609.344, so 1609 m is 9.998 and 80 m is 0.497.
        for (meters, tenths) in [(281_635, 1750), (1609, 10), (80, 0), (0, 0), (16_012, 99), (16_013, 100)] {
            #expect(oneLeg(meters: meters).tenthsOfMiles == tenths, "\(meters) m")
        }
    }

    @Test func aMileIs1609Point344MetersExactly() {
        // 999,965 m is 6213.494 tenths and 999,966 m is 6213.501: the constant 1609.344 puts the boundary between them.
        #expect(oneLeg(meters: 999_965).tenthsOfMiles == 6213)
        #expect(oneLeg(meters: 999_966).tenthsOfMiles == 6214)
    }

    @Test func anExactHalfRoundsUpWhereFloatingPointRoundsSomeDown() {
        // 5311 m is 33 tenths of a mile; 33 / 4.4 mpg is exactly 7.5 gallon-tenths, so 8. In floating point 33 / 4.4 is 7.499999999999999,
        // and likewise 55 / 4.4 (12.499999999999998) and 270 / 4.32 (62.49999999999999): all three would round down.
        #expect(33 / 4.4 < 7.5 && 55 / 4.4 < 12.5 && 270 / 4.32 < 62.5)
        for (meters, tenths, mpg, gallons) in [(5311, 33, 4.4, 8), (8851, 55, 4.4, 13), (43_452, 270, 4.32, 63)] {
            let leg = oneLeg(meters: meters, vehicle: Vehicle(name: "\(mpg) mpg", kind: .gas, combinedMPG: mpg))
            #expect(leg.tenthsOfMiles == tenths && leg.energyTenths == gallons, "\(tenths) tenths at \(mpg) mpg")
        }
        // 1750 tenths of a mile at 25.8 kWh per 100 miles is exactly 451.5, so 452.
        let thirsty = Vehicle(name: "EV", kind: .electric, kWhPer100Miles: 25.8)
        #expect(oneLeg(meters: 281_635, vehicle: thirsty, fuel: FuelSettings(electricityPriceMilli: 160)).energyTenths == 452)
        // 5 tenths of a mile at 10 mpg is half a gallon-tenth.
        #expect(oneLeg(meters: 805, vehicle: Vehicle(name: "10 mpg", kind: .gas, combinedMPG: 10)).energyTenths == 1)
    }

    @Test func gasCentsAreTheGallonTenthsTimesThePriceRoundedHalfUp() {
        // 55 gallon-tenths: 55 × price / 100.
        for (price, cents) in [(3098, 1704), (3090, 1700), (3089, 1699), (3088, 1698), (0, 0)] {
            // 1703.90, 1699.50 (a half, up), 1698.95, 1698.40, 0
            #expect(oneLeg(meters: 281_635, fuel: FuelSettings(gasPriceMilli: price)).fuelCents == cents, "\(price)")
        }
    }

    @Test func aLegsOwnPriceReplacesTheTripsAndZeroIsAPrice() {
        #expect(oneLeg(meters: 281_635, price: 3129).fuelCents == 1721)    // 55 × 3129 = 172,095 → 1720.95
        #expect(oneLeg(meters: 281_635, price: 3125).fuelCents == 1719)    // 171,875 → 1718.75
        #expect(oneLeg(meters: 281_635, price: 3129).energyTenths == 55)
        #expect(oneLeg(meters: 281_635, price: 0).fuelCents == 0)
        #expect(oneLeg(meters: 281_635, price: 3129).priceMilli == 3129)
        #expect(oneLeg(meters: 281_635).priceMilli == 3098)
        // Its own price is enough when the trip has none.
        let own = oneLeg(meters: 281_635, price: 3129, fuel: FuelSettings())
        #expect([own.energyTenths, own.fuelCents, own.priceMilli] == [55, 1721, 3129])
        #expect(oneLeg(meters: 281_635, fuel: FuelSettings()).fuelCents == nil)
        // A leg's price is a gas price; an electric vehicle charges at the electricity price.
        let ev = oneLeg(meters: 281_635, price: 3129, vehicle: testEV, fuel: FuelSettings(electricityPriceMilli: 160))
        #expect([ev.fuelCents, ev.priceMilli] == [701, 160])
    }

    @Test func dollarsRoundToThousandthsAndDoNotTruncate() {
        // 1.005 × 1000 is 1004.9999999999999 in floating point, so truncating gives 1004.
        #expect(FuelSettings.milli(fromDollars: 1.005) == 1005)
        #expect(FuelSettings.milli(fromDollars: 1.015) == 1015)
        #expect(FuelSettings.milli(fromDollars: 0.145) == 145)
        #expect(FuelSettings.milli(fromDollars: 3.098) == 3098)
        #expect(FuelSettings.milli(fromDollars: 0.16) == 160)
        #expect(FuelSettings.milli(fromDollars: 2) == 2000)
        #expect(FuelSettings.milli(fromDollars: 0) == 0)
        #expect(FuelSettings.milli(fromDollars: -0.5) == nil)
        #expect(FuelSettings.milli(fromDollars: .nan) == nil)
        #expect(FuelSettings.milli(fromDollars: .infinity) == nil)
        #expect(FuelSettings.milli(fromDollars: 1e30) == nil)
    }

    @Test func aFigureThatIsNotPositiveIsUnknownNotAnError() {
        for mpg in [0, -5, .nan, .infinity, 0.001] as [Double] {
            let car = Vehicle(name: "bad", kind: .gas, combinedMPG: mpg)
            let leg = oneLeg(meters: 281_635, vehicle: car)
            #expect([leg.energyTenths, leg.fuelCents] == [nil, nil], "\(mpg) mpg")
            #expect(leg.tenthsOfMiles == 1750)
        }
        let flat = Vehicle(name: "bad", kind: .electric, kWhPer100Miles: 0)
        #expect(oneLeg(meters: 281_635, vehicle: flat, fuel: FuelSettings(electricityPriceMilli: 160)).energyTenths == nil)
    }

    @Test func negativeInputsCountAsZero() {
        let leg = CostLeg(dayIndex: -3, distanceMeters: -10)
        #expect([leg.dayIndex, leg.distanceMeters] == [0, 0])
        #expect(LodgingCost(dayIndex: -1, nights: -2, cents: 5).nights == 0)
        #expect(LodgingCost(dayIndex: -1, nights: -2, cents: -5).cents == nil)
    }

    @Test func absurdFiguresAreUnknownOrClampedInsteadOfTrapping() {
        // Each of these overflowed an Int in the arithmetic before the bounds: 2 x the divisor in roundDiv, miles x the rate,
        // meters x 10,000, a price x the gallons, a sum of cents.
        let hugeMPG = oneLeg(meters: 281_635, vehicle: Vehicle(name: "5e16 mpg", kind: .gas, combinedMPG: 5e16))
        #expect([hugeMPG.energyTenths, hugeMPG.fuelCents] == [nil, nil] && hugeMPG.tenthsOfMiles == 1750)
        let hugeKWh = Vehicle(name: "1e15 kWh", kind: .electric, kWhPer100Miles: 1e15)
        #expect(oneLeg(meters: 281_635, vehicle: hugeKWh, fuel: FuelSettings(electricityPriceMilli: 160)).energyTenths == nil)
        #expect(oneLeg(meters: Int.max).tenthsOfMiles == oneLeg(meters: 1_000_000_000).tenthsOfMiles)
        #expect(oneLeg(meters: 281_635, fuel: FuelSettings(gasPriceMilli: Int.max)).fuelCents == nil)
        #expect(oneLeg(meters: 281_635, fuel: FuelSettings(gasPriceMilli: -1)).fuelCents == nil)
        // A leg's own absurd price is no price of its own: the trip's applies.
        #expect(oneLeg(meters: 281_635, price: Int.max).fuelCents == 1704)
        let lodging = LodgingCost(dayIndex: Int.max, nights: Int.max, cents: Int.max)
        #expect(lodging.cents == nil && lodging.nights == 10_000 && lodging.dayIndex == 9_999)
        let huge = compute([CostLeg(dayIndex: Int.max, distanceMeters: 1)], lodging: [lodging], dayCount: Int.max)
        #expect(huge.days.count == 10_000)
    }

    @Test func metersFromIterAreRoundedToWholeMetersOrNoResult() {
        func leg(_ meters: Double) -> CostLeg { CostLeg(dayIndex: 0, meters: meters) }
        #expect(leg(281_634.6).distanceMeters == 281_635 && leg(281_634.6).hasResult)
        #expect(leg(0.4).distanceMeters == 0 && leg(0.4).hasResult)
        #expect(leg(1_000_000_000).hasResult)
        // Negative counts as 0, as for the Int initialiser; not finite or beyond a million kilometres is no result.
        #expect(leg(-12.7).distanceMeters == 0 && leg(-12.7).hasResult)
        for bad in [Double.nan, .infinity, -.infinity, 1e12, 1_000_000_001] {
            #expect(!leg(bad).hasResult && leg(bad).distanceMeters == 0, "\(bad)")
        }
        #expect(!CostLeg(dayIndex: 0, meters: 5_000, hasResult: false).hasResult)
        // And it is unknown all the way up.
        let summary = compute([leg(.nan), leg(5_000)])
        #expect(summary.legs[0].tenthsOfMiles == nil && summary.legs[1].tenthsOfMiles == 31)
        #expect(summary.totals.tenthsOfMiles == nil)
    }
}
