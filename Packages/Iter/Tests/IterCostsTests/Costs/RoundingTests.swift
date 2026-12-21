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

    @Test func outOfRangeLegsAreNoResultNotAClampedFigure() {
        // Zero is a distance and a day; one below it, or one past the limit, is not.
        #expect(CostLeg(dayIndex: 0, distanceMeters: 0).hasResult)
        #expect(CostLeg(dayIndex: 9_999, distanceMeters: 1_000_000_000).hasResult)
        for (day, meters) in [(0, -1), (-1, 5_000), (10_000, 5_000), (0, 1_000_000_001), (Int.min, Int.min), (Int.max, Int.max), (0, Int.max)] {
            let leg = CostLeg(dayIndex: day, distanceMeters: meters)
            #expect(!leg.hasResult && leg.distanceMeters == 0, "day \(day), \(meters) m")
            #expect((0...9_999).contains(leg.dayIndex), "day \(day) is kept inside the array, as an unknown leg")
        }
        #expect(!CostLeg(dayIndex: 0, distanceMeters: 5_000, hasResult: false).hasResult)
    }

    @Test func aLegOutsideTheDaysMakesItsDayAndTheTripUnknown() {
        // A leg on day -1 or day 10,000 is not moved to day 0 or day 9,999 as a known 3.1 miles: that day and the trip are dashes.
        let good = CostLeg(dayIndex: 0, distanceMeters: 5_000)
        for bad in [CostLeg(dayIndex: -1, distanceMeters: 5_000), CostLeg(dayIndex: 10_000, distanceMeters: 5_000), CostLeg(dayIndex: 1, distanceMeters: -5_000)] {
            let summary = compute([good, bad])
            #expect(summary.legs[1].tenthsOfMiles == nil && summary.legs[1].fuelCents == nil)
            #expect(summary.totals.tenthsOfMiles == nil && summary.totals.energyTenths == nil && summary.totals.fuelCents == nil && summary.totals.totalCents == nil)
            #expect(summary.days.contains { $0.tenthsOfMiles == nil })
        }
        // Day 0 is only unknown when the stray leg lands on it; a valid day stays known.
        let onTop = compute([good, CostLeg(dayIndex: 10_000, distanceMeters: 5_000)])
        #expect(onTop.days[0].tenthsOfMiles == 31 && onTop.days[9_999].tenthsOfMiles == nil && onTop.days.count == 10_000)
    }

    @Test func outOfRangeStaysAreUnpricedNotClamped() {
        #expect(LodgingCost(dayIndex: 0, nights: 1, cents: 1_000_000_000_000).cents == 1_000_000_000_000)
        #expect(LodgingCost(dayIndex: 0, nights: 1, cents: 1_000_000_000_001).cents == nil)
        #expect(LodgingCost(dayIndex: 0, nights: 1, cents: -1).cents == nil)
        #expect(LodgingCost(dayIndex: 0, nights: 10_000, cents: 5).cents == 5)
        for stay in [LodgingCost(dayIndex: 0, nights: 10_001, cents: 5), LodgingCost(dayIndex: 0, nights: -2, cents: 5),
                     LodgingCost(dayIndex: -1, nights: 1, cents: 5), LodgingCost(dayIndex: 10_000, nights: 1, cents: 5)] {
            #expect(stay.cents == nil && (0...10_000).contains(stay.nights) && (0...9_999).contains(stay.dayIndex))
        }
        #expect(LodgingCost(dayIndex: 0, nights: 10_001, cents: 5).nights == 10_000 && LodgingCost(dayIndex: 0, nights: -2, cents: 5).nights == 0)
        // A priced stay on a bad day cannot add its price to a known total: it is unpriced, and says so.
        let trip = compute([CostLeg(dayIndex: 0, distanceMeters: 5_000)], lodging: [LodgingCost(dayIndex: -1, nights: 1, cents: 90_000)])
        #expect(trip.totals.lodgingCents == 0 && trip.totals.unpricedNights == 1)
    }

    @Test func absurdFiguresAreUnknownInsteadOfTrapping() {
        // Each of these overflowed an Int in the arithmetic before the bounds: 2 x the divisor in roundDiv, miles x the rate,
        // meters x 10,000, a price x the gallons, a sum of cents.
        let hugeMPG = oneLeg(meters: 281_635, vehicle: Vehicle(name: "5e16 mpg", kind: .gas, combinedMPG: 5e16))
        #expect([hugeMPG.energyTenths, hugeMPG.fuelCents] == [nil, nil] && hugeMPG.tenthsOfMiles == 1750)
        let hugeKWh = Vehicle(name: "1e15 kWh", kind: .electric, kWhPer100Miles: 1e15)
        #expect(oneLeg(meters: 281_635, vehicle: hugeKWh, fuel: FuelSettings(electricityPriceMilli: 160)).energyTenths == nil)
        // A million kilometres is 6,213,711.9 tenths of a mile; one meter more is no result.
        #expect(oneLeg(meters: 1_000_000_000).tenthsOfMiles == 6_213_712)
        #expect(oneLeg(meters: 1_000_000_001).tenthsOfMiles == nil && oneLeg(meters: Int.max).tenthsOfMiles == nil)
        #expect(oneLeg(meters: 281_635, fuel: FuelSettings(gasPriceMilli: Int.max)).fuelCents == nil)
        #expect(oneLeg(meters: 281_635, fuel: FuelSettings(gasPriceMilli: -1)).fuelCents == nil)
        // A leg's own absurd price makes that leg's cost unknown: it does not fall back to the trip's price (1704). Only no price does.
        for price in [Int.max, -1, 10_000_001] {
            let leg = oneLeg(meters: 281_635, price: price)
            #expect(leg.fuelCents == nil && leg.priceMilli == nil && leg.energyTenths == 55, "\(price)")
        }
        #expect(oneLeg(meters: 281_635, price: 10_000_000).priceMilli == 10_000_000)
        #expect(oneLeg(meters: 281_635, price: nil).fuelCents == 1704)
        let lodging = LodgingCost(dayIndex: Int.max, nights: Int.max, cents: Int.max)
        #expect(lodging.cents == nil && lodging.nights == 10_000 && lodging.dayIndex == 9_999)
        let huge = compute([CostLeg(dayIndex: Int.max, distanceMeters: 1)], lodging: [lodging], dayCount: Int.max)
        #expect(huge.days.count == 10_000 && huge.totals.fuelCents == nil)
    }

    @Test func metersFromIterAreRoundedToWholeMetersOrNoResult() {
        func leg(_ meters: Double) -> CostLeg { CostLeg(dayIndex: 0, meters: meters) }
        #expect(leg(281_634.6).distanceMeters == 281_635 && leg(281_634.6).hasResult)
        #expect(leg(0.4).distanceMeters == 0 && leg(0.4).hasResult)
        #expect(leg(1_000_000_000).hasResult)
        // The Int initialiser's rules apply: below 0 after rounding, beyond a million kilometres, NaN and infinity are no result; noise
        // that rounds to 0 is still 0.
        #expect(leg(-0.4).hasResult && leg(-0.4).distanceMeters == 0)
        for bad in [-12.7, -0.6, Double.nan, .infinity, -.infinity, 1e12, 1_000_000_000.6, 1_000_000_001] {
            #expect(!leg(bad).hasResult && leg(bad).distanceMeters == 0, "\(bad)")
        }
        #expect(!CostLeg(dayIndex: 0, meters: 5_000, hasResult: false).hasResult)
        // And it is unknown all the way up.
        let summary = compute([leg(.nan), leg(5_000)])
        #expect(summary.legs[0].tenthsOfMiles == nil && summary.legs[1].tenthsOfMiles == 31)
        #expect(summary.totals.tenthsOfMiles == nil)
    }
}
