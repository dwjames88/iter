import Testing
import IterCosts

/// Unknown stays unknown (web tests/plan/plan.test.js "unknown legs" and "fuel unknowns reach the plan as nulls, never as zeros"): a
/// figure that depends on something missing is nil, never a partial sum and never 0.
@Suite struct UnknownInputTests {
    /// Montana's five legs; `missing` holds the 1-based legs that have no result yet (the web's L1...L5).
    func montana(without missing: Set<Int> = [], vehicle: Vehicle? = camry, fuel: FuelSettings = gas3098) throws -> TripCostSummary {
        let (legs, lodging) = try MontanaFixture.load().costInputs()
        let marked = legs.enumerated().map { index, leg in
            CostLeg(dayIndex: leg.dayIndex, distanceMeters: leg.distanceMeters, hasResult: !missing.contains(index + 1))
        }
        return compute(marked, lodging: lodging, vehicle: vehicle, fuel: fuel)
    }

    @Test func aLegWithNoResultIsUnknownAndSoIsEverythingThatSumsIt() throws {
        let summary = try montana(without: [2])
        let blank = summary.legs[1]
        #expect([blank.tenthsOfMiles, blank.energyTenths, blank.fuelCents, blank.priceMilli] == [nil, nil, nil, nil])
        #expect(summary.legs[0].tenthsOfMiles == 1750)
        // Day 1 holds the missing leg: nothing of it is known, not even leg 1's share. Day 2 and the lodging are unharmed.
        let day1 = summary.days[0], day2 = summary.days[1]
        #expect([day1.tenthsOfMiles, day1.energyTenths, day1.fuelCents, day1.totalCents] == [nil, nil, nil, nil])
        #expect([day1.nights, day1.lodgingCents] == [1, 18900])
        #expect([day2.tenthsOfMiles, day2.energyTenths, day2.fuelCents] == [2678, 84, 2602])
        let trip = summary.totals
        #expect([trip.tenthsOfMiles, trip.energyTenths, trip.fuelCents, trip.totalCents] == [nil, nil, nil, nil])
        #expect([trip.lodgingCents, trip.nights, trip.unpricedNights] == [18900, 1, 0])
    }

    @Test func everyLegPositionBreaksOnlyItsOwnDayAndTheTrip() throws {
        for leg in 1...5 {
            let summary = try montana(without: [leg])
            let brokenDay = leg <= 2 ? 0 : 1
            #expect(summary.days[brokenDay].fuelCents == nil, "leg \(leg)")
            #expect(summary.days[1 - brokenDay].fuelCents != nil, "leg \(leg)")
            #expect(summary.totals.fuelCents == nil && summary.totals.totalCents == nil && summary.totals.tenthsOfMiles == nil, "leg \(leg)")
            #expect(summary.legs.filter { $0.fuelCents == nil }.count == 1, "leg \(leg)")
        }
    }

    @Test func noLegHasAResult() throws {
        let summary = try montana(without: [1, 2, 3, 4, 5])
        #expect(summary.days.allSatisfy { $0.tenthsOfMiles == nil && $0.fuelCents == nil })
        #expect([summary.totals.tenthsOfMiles, summary.totals.fuelCents, summary.totals.totalCents] == [nil, nil, nil])
        #expect([summary.totals.lodgingCents, summary.totals.nights] == [18900, 1])
    }

    @Test func noVehicleKeepsDistanceAndTimeAndDropsEverythingElse() throws {
        let summary = try montana(vehicle: nil)
        #expect(summary.unit == nil && !summary.plugInHybridGasOnly)
        #expect(summary.legs.allSatisfy { $0.energyTenths == nil && $0.fuelCents == nil && $0.priceMilli == nil })
        let trip = summary.totals
        #expect([trip.tenthsOfMiles, trip.energyTenths, trip.fuelCents, trip.totalCents] == [5012, nil, nil, nil])
        #expect(trip.lodgingCents == 18900)
    }

    @Test func noGasPriceKeepsTheGallonsAndDropsTheCents() throws {
        let trip = try montana(fuel: FuelSettings()).totals
        #expect([trip.energyTenths, trip.fuelCents, trip.totalCents] == [157, nil, nil])
        #expect(try montana(fuel: FuelSettings(gasPriceMilli: 0)).totals.fuelCents == 0)
    }

    @Test func anElectricVehicleWithoutAKWhPriceOrFigure() throws {
        let noPrice = try montana(vehicle: testEV, fuel: FuelSettings(gasPriceMilli: 3098)).totals
        #expect([noPrice.energyTenths, noPrice.fuelCents, noPrice.totalCents] == [1253, nil, nil])
        var noFigure = testEV
        noFigure.kWhPer100Miles = nil
        let trip = try montana(vehicle: noFigure, fuel: FuelSettings(electricityPriceMilli: 160)).totals
        #expect([trip.energyTenths, trip.fuelCents, trip.tenthsOfMiles] == [nil, nil, 5012])
    }

    @Test func aGasVehicleWithoutTheChosenMPG() throws {
        let noHighway = Vehicle(name: "no highway", kind: .gas, cityMPG: 28, combinedMPG: 32)
        #expect(try montana(vehicle: noHighway, fuel: FuelSettings(mpgBasis: .highway, gasPriceMilli: 3098)).totals.energyTenths == nil)
        #expect(try montana(vehicle: noHighway).totals.energyTenths == 157)
        #expect(try montana(fuel: FuelSettings(mpgBasis: .custom(nil), gasPriceMilli: 3098)).totals.fuelCents == nil)
    }

    @Test func aTripWithNoLegsIsOneDayOfNothingDriven() {
        // One stop: 1 day, 0 nights, 0.0 miles, and fuel 0 when there is a vehicle and a price to say so.
        let known = compute([])
        #expect(known.legs.isEmpty && known.days.count == 1)
        let day = known.days[0]
        #expect([day.tenthsOfMiles, day.energyTenths, day.fuelCents] == [0, 0, 0])
        let trip = known.totals
        #expect([trip.tenthsOfMiles, trip.energyTenths, trip.fuelCents, trip.totalCents] == [0, 0, 0, 0])
        #expect([trip.lodgingCents, trip.nights, trip.unpricedNights] == [0, 0, 0])
        // Without a vehicle or a price its fuel is unknown, not 0.
        #expect(compute([], vehicle: nil).totals.fuelCents == nil)
        #expect(compute([], vehicle: nil).totals.tenthsOfMiles == 0)
        #expect(compute([], fuel: FuelSettings()).totals.fuelCents == nil)
        #expect(compute([], fuel: FuelSettings()).totals.energyTenths == 0)
        #expect(compute([], vehicle: testEV).totals.fuelCents == nil)
        let ev = compute([], vehicle: testEV, fuel: FuelSettings(electricityPriceMilli: 160))
        #expect([ev.totals.energyTenths, ev.totals.fuelCents] == [0, 0])
        #expect(ev.unit == .kilowattHours)
    }

    @Test func nightsAreCountedPricedAndUnpriced() {
        let leg = CostLeg(dayIndex: 0, distanceMeters: 1000)
        // No lodging price: the nights are unpriced and add nothing. A price of 0 is a price.
        let unpriced = compute([leg], lodging: [LodgingCost(dayIndex: 0, nights: 2, cents: nil)]).totals
        #expect([unpriced.unpricedNights, unpriced.lodgingCents, unpriced.nights] == [2, 0, 2])
        #expect(unpriced.totalCents == compute([leg]).totals.totalCents)
        let free = compute([leg], lodging: [LodgingCost(dayIndex: 0, nights: 1, cents: 0)])
        #expect([free.totals.unpricedNights, free.totals.lodgingCents] == [0, 0])
        #expect(free.days[0].lodgingCents == 0)
    }

    @Test func twoOvernightsInARow() {
        let legs = (0..<3).map { CostLeg(dayIndex: $0, distanceMeters: 100_000) }
        let lodging = [LodgingCost(dayIndex: 0, nights: 1, cents: 18900), LodgingCost(dayIndex: 1, nights: 2, cents: nil)]
        let summary = compute(legs, lodging: lodging)
        #expect(summary.days.map(\.nights) == [1, 2, 0])
        #expect(summary.days.map(\.lodgingCents) == [18900, nil, nil])
        let trip = summary.totals
        #expect([trip.nights, trip.unpricedNights, trip.lodgingCents] == [3, 2, 18900])
        #expect(trip.totalCents == trip.fuelCents.map { $0 + 18900 })
    }

    @Test func daysRunFromZeroToTheLastDayAnythingNames() {
        let leg = CostLeg(dayIndex: 2, distanceMeters: 100_000)
        let summary = compute([leg], lodging: [LodgingCost(dayIndex: 4, nights: 1, cents: 5000)])
        #expect(summary.days.count == 5)
        #expect(summary.days.map(\.tenthsOfMiles) == [0, 0, 621, 0, 0])
        #expect(summary.totals.tenthsOfMiles == 621)
        #expect(summary.totals.nights == 1 && summary.days[4].lodgingCents == 5000)
    }

    @Test func legsWithTheirOwnPricesNeedNoTripPrice() {
        // Station prices (SPEC §11.6): every leg priced on its own, and no trip price. The empty day between adds up to 0, not unknown.
        let legs = [CostLeg(dayIndex: 0, distanceMeters: 281_635, priceMilli: 3129), CostLeg(dayIndex: 2, distanceMeters: 281_635, priceMilli: 3125)]
        let summary = compute(legs, fuel: FuelSettings())
        #expect(summary.days.map(\.fuelCents) == [1721, 0, 1719])      // 55 x 3129 / 100 = 1720.95; 55 x 3125 / 100 = 1718.75
        #expect(summary.totals.fuelCents == 3440)
        // One leg with no price of its own and no trip price to fall back on still makes the day, and the trip, unknown.
        let mixed = compute(legs + [CostLeg(dayIndex: 0, distanceMeters: 1_000)], fuel: FuelSettings())
        #expect(mixed.days[0].fuelCents == nil && mixed.totals.fuelCents == nil)
    }

    @Test func theTripsOwnDayCountIsKept() {
        // A 3-day trip with drives on days 0 and 1 only: day 2 is there, empty, and costs 0.
        let legs = [CostLeg(dayIndex: 0, distanceMeters: 100_000), CostLeg(dayIndex: 1, distanceMeters: 100_000)]
        let summary = compute(legs, dayCount: 3)
        #expect(summary.days.count == 3)
        #expect(summary.days.map(\.tenthsOfMiles) == [621, 621, 0])
        #expect(summary.days.map(\.fuelCents) == [589, 589, 0] && summary.totals.fuelCents == 1178)     // 621 / 32 = 19 gallon-tenths; 19 x 3098 / 100 = 588.62
        // It only ever adds days: legs that name a later day, or a count of 0, change nothing.
        #expect(compute(legs, dayCount: 1).days.count == 2)
        #expect(compute(legs, dayCount: 0).days.count == 2)
        #expect(compute([], dayCount: -4).days.count == 1)
    }
}
