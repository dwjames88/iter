import Foundation
import Testing
import IterModel
import IterPlan
import IterCosts

/// PLAN 3.2, row by row: IterPlan's layout and IterModel's trip become the arithmetic's inputs in one value, the prices resolved inside it for
/// its own vehicle. The Montana trip is the real thing (Scheduler, TripDays, TripDayLayout), not a hand-built layout. Every price is the trip's
/// own $3.098 unless a test says otherwise, as in the hand-built Montana tests.
@Suite struct TripCostInputsTests {
    let montana = MontanaTrip()
    let en = Locale(identifier: "en_US")
    let diesel = Vehicle(name: "Diesel", kind: .diesel, fuelGrade: .diesel, combinedMPG: 32)

    @Test func montanaThroughTheAdapterIsTheMontanaOfTheHandBuiltInputs() throws {
        let fx = try MontanaFixture.load()
        let (legs, lodging) = try fx.costInputs()
        let byHand = compute(legs, lodging: lodging, vehicle: try fx.gas, fuel: FuelSettings(gasPriceMilli: fx.gasPriceMilli))
        let adapted = montana.summary(tripPrice: tripPrice(3098))
        #expect(adapted == byHand)
        // The figures themselves, so that two wrong things cannot agree: 501.2 mi, 15.7 gal, $48.64, $189.00, $237.64.
        let trip = adapted.totals
        #expect([trip.tenthsOfMiles, trip.energyTenths, trip.fuelCents, trip.lodgingCents, trip.totalCents] == [5012, 157, 4864, 18_900, 23_764] as [Int?])
        #expect(adapted.legs.map(\.tenthsOfMiles) == [1750, 584, 896, 1053, 729] as [Int?])
        #expect(adapted.days.map(\.tenthsOfMiles) == [2334, 2678] as [Int?])
    }

    @Test func oneLegPerDriveInTripOrderOnTheDayItIsDriven() {
        let inputs = montana.inputs(tripPrice: tripPrice(3098))
        #expect(inputs.legs.count == 5 && montana.drives.count == 5 && inputs.prices.count == 5 && inputs.dayCount == 2)
        #expect(inputs.legs.map(\.dayIndex) == [0, 0, 1, 1, 1] as [Int])
        #expect(inputs.legs.map(\.distanceMeters) == [281_635, 93_986, 144_197, 169_464, 117_321] as [Int])
        #expect(inputs.legs.allSatisfy { $0.hasResult })
        #expect(inputs.legs.map(\.priceMilli) == [3098, 3098, 3098, 3098, 3098] as [Int?])
        #expect(montana.drives.map(\.toStopID) == montana.stops.map(\.id))
        #expect(inputs.vehicle == camry && inputs.outside.isEmpty)
        // A gas leg carries its own price and the settings none, so a price the resolver passed over cannot stand in for it.
        #expect(inputs.fuel == FuelSettings())
        // "5 of 5 legs priced", and 2 of the 2 legs of day 1.
        #expect(inputs.legsPriced().priced == 5 && inputs.legsPriced().of == 5 && inputs.legsPriced(onDay: 0).priced == 2 && inputs.legsPriced(onDay: 0).of == 2)
    }

    @Test func aTripWhoseLastDayHasNoDriveAndNoLodgingStillHasThatDay() {
        let trip = MontanaTrip(dayCount: 3)
        let summary = trip.summary(tripPrice: tripPrice(3098))
        #expect(summary.days.count == 3)
        let last = summary.days[2]
        #expect([last.tenthsOfMiles, last.energyTenths, last.fuelCents, last.lodgingCents, last.tenthsOfKilometers] == [0, 0, 0, nil, 0] as [Int?])
        #expect(last.nights == 0)
        // The empty day changes no total.
        #expect(summary.totals == montana.summary(tripPrice: tripPrice(3098)).totals)
    }

    @Test func aDriveWithNoLegYetHasNoResultAndSoDoesItsDayAndTheTrip() {
        let trip = MontanaTrip(unscheduled: [1])
        #expect(trip.drives[1].leg == nil)
        let summary = trip.summary(tripPrice: tripPrice(3098))
        #expect(summary.legs[1] == LegCosts(tenthsOfMiles: nil, energyTenths: nil, fuelCents: nil, priceMilli: nil, tenthsOfKilometers: nil))
        #expect(summary.legs[0].tenthsOfMiles == 1750 && summary.legs[2].tenthsOfMiles == 896)
        // Day 1 holds it: nothing of that day is known, not even the leg before it. Day 2 and the lodging are as they were.
        let day1 = summary.days[0], day2 = summary.days[1]
        #expect([day1.tenthsOfMiles, day1.energyTenths, day1.fuelCents, day1.totalCents] == [nil, nil, nil, nil] as [Int?])
        #expect([day2.tenthsOfMiles, day2.energyTenths, day2.fuelCents] == [2678, 84, 2602] as [Int?])
        #expect(day1.lodgingCents == 18_900)
        let totals = summary.totals
        #expect([totals.tenthsOfMiles, totals.energyTenths, totals.fuelCents, totals.totalCents] == [nil, nil, nil, nil] as [Int?])
        #expect([totals.lodgingCents, totals.nights, totals.unpricedNights] == [18_900, 1, 0] as [Int])
    }

    @Test func aPendingDriveMakesItsDayAndTheTripUnknownAndLeavesTheLodgingAlone() {
        let inputs = montana.inputs(tripPrice: tripPrice(3098), pending: [montana.libby.id])
        let summary = inputs.summary
        #expect(summary.legs[2].tenthsOfMiles == nil)
        #expect(summary.days[0].fuelCents == 2262 && summary.days[1].fuelCents == nil && summary.days[1].tenthsOfMiles == nil)
        #expect([summary.totals.tenthsOfMiles, summary.totals.fuelCents, summary.totals.totalCents] == [nil, nil, nil] as [Int?])
        #expect(summary.totals.lodgingCents == 18_900)
        // The leg is still there, as a drive without a result: its distance is not what is unknown, the route is.
        #expect(!inputs.legs[2].hasResult)
        #expect(inputs.legsPriced(onDay: 1).priced == 2 && inputs.legsPriced(onDay: 1).of == 3)
    }

    @Test func aStraightLineEstimateIsStillCosted() {
        let trip = MontanaTrip(routed: [0, 1, 2, 4])      // leg 4 (Libby to Sandpoint) has no route: the scheduler estimates it
        #expect(trip.drives.map(\.isEstimate) == [false, false, false, true, false] as [Bool])
        let inputs = trip.inputs(tripPrice: tripPrice(3098))
        #expect(inputs.legs[3].hasResult && inputs.legs[3].distanceMeters > 0)
        #expect(inputs.summary.legs[3].tenthsOfMiles != nil)
    }

    @Test func aDriveMadeTheEveningBeforeCountsOnTheEarlierDay() {
        let trip = MontanaTrip(overnight: .waypoint, transfer: .eveningBefore)
        #expect(trip.drives.map(\.drivenOnDay) == [0, 0, 0, 1, 1] as [Int])
        let inputs = trip.inputs(tripPrice: tripPrice(3098))
        #expect(inputs.legs.map(\.dayIndex) == [0, 0, 0, 1, 1] as [Int])
        let summary = inputs.summary
        #expect(summary.days.map(\.tenthsOfMiles) == [3230, 1782] as [Int?])     // 1750 + 584 + 896, then 1053 + 729
        #expect(summary.totals.tenthsOfMiles == 5012)
        // A morning transfer after the lodging is the second day's.
        #expect(summary.days.count == 2 && montana.summary(tripPrice: tripPrice(3098)).days.map(\.tenthsOfMiles) == [2334, 2678] as [Int?])
    }

    @Test func aDistanceThatIsNotANumberIsNoResultAndDoesNotTrap() {
        for bad in [Double.nan, .infinity, -.infinity] {
            let trip = MontanaTrip(meters: [2: bad])
            let inputs = trip.inputs(tripPrice: tripPrice(3098))
            #expect(!inputs.legs[2].hasResult, "\(bad)")
            #expect(inputs.legs[0].hasResult && inputs.legs[3].hasResult)
            #expect(inputs.summary.days[1].tenthsOfMiles == nil && inputs.summary.days[0].tenthsOfMiles == 2334, "\(bad)")
        }
    }

    @Test func aTripPriceOfAnotherGradeIsNotSmuggledBackByTheSettings() {
        // A diesel vehicle and a regular price: the resolver passes it over, so the legs have none, and the settings carry none to fill in.
        let inputs = montana.inputs(vehicle: diesel, tripPrice: tripPrice(3098, grade: .regular))
        #expect(inputs.legs.map(\.priceMilli) == Array(repeating: nil, count: 5) as [Int?] && inputs.fuel.gasPriceMilli == nil)
        #expect(inputs.summary.totals.fuelCents == nil && inputs.summary.totals.totalCents == nil)
        #expect(montana.inputs(vehicle: diesel, tripPrice: tripPrice(3098, grade: .regular), mpgBasis: .highway).fuel.mpgBasis == .highway)
    }

    @Test func theVehicleThePricesWereResolvedForIsTheVehicleTheCostsAreWorkedFor() {
        // The Camry's regional average, then the electric car on the same trip: the prices are resolved inside, for the car held, so no gallon
        // price is ever charged per kWh (which would read about $388 for Montana) and no electricity price per gallon.
        let averages = [rockyMountain3098]
        #expect(montana.inputs(vehicle: camry, averages: averages).prices.map(\.priceMilli) == Array(repeating: 3098, count: 5) as [Int?])
        let electric = montana.inputs(vehicle: testEV, averages: averages)
        #expect(electric.prices.map(\.priceMilli) == Array(repeating: nil, count: 5) as [Int?] && electric.fuel.electricityPriceMilli == nil)
        #expect(electric.summary.totals.fuelCents == nil && electric.summary.totals.totalCents == nil)
        #expect(electric.summary.legs.map(\.fuelCents) == Array(repeating: nil, count: 5) as [Int?])
        // With an electricity price of his own the electric car is charged it, and still not the average.
        let priced = montana.inputs(vehicle: testEV, tripPrice: tripPrice(160, grade: .electricity), averages: averages)
        #expect(priced.fuel.electricityPriceMilli == 160 && priced.summary.totals.fuelCents == 2005)
        // And a gas car is never charged his electricity price: it is passed over and reported, and the average prices the legs.
        let gas = montana.inputs(vehicle: camry, tripPrice: tripPrice(160, grade: .electricity), averages: averages)
        #expect(gas.prices.map(\.priceMilli) == Array(repeating: 3098, count: 5) as [Int?])
        #expect(gas.prices.allSatisfy { $0.skippedForGrade == [SkippedPrice(origin: .trip, milli: 160, grade: .electricity)] })
        // No vehicle, no price.
        #expect(montana.inputs(vehicle: nil, averages: averages).prices.allSatisfy { $0.priceMilli == nil })
    }

    @Test func anElectricMontanaTripWithAndWithoutItsElectricityPrice() {
        // Through the one entry point: the trip's price goes into the settings, where the core charges an electric vehicle, and the legs carry
        // none. The web planner gives the same figures (web-check.mjs: EV 0.160, EV none).
        let withPrice = montana.inputs(vehicle: testEV, tripPrice: tripPrice(160, grade: .electricity))
        #expect(withPrice.fuel.electricityPriceMilli == 160 && withPrice.fuel.gasPriceMilli == nil)
        #expect(withPrice.legs.map(\.priceMilli) == Array(repeating: nil, count: 5) as [Int?])
        let priced = withPrice.summary
        #expect(priced.unit == .kilowattHours)
        #expect(priced.legs.map(\.energyTenths) == [438, 146, 224, 263, 182] as [Int?])
        #expect(priced.legs.map(\.fuelCents) == [701, 234, 358, 421, 291] as [Int?])
        #expect(priced.days.map(\.fuelCents) == [935, 1070] as [Int?])
        #expect([priced.totals.energyTenths, priced.totals.fuelCents, priced.totals.totalCents] == [1253, 2005, 20_905] as [Int?])
        #expect(CostsText.energy(tenths: priced.totals.energyTenths, unit: priced.unit, locale: en) == "125.3 kWh")
        #expect(CostsText.money(cents: priced.totals.totalCents, locale: en) == "$209.05")
        // No electricity price: the energy is known and every cost is a dash, with the lodging still shown. A gas price is not his.
        for none in [montana.inputs(vehicle: testEV), montana.inputs(vehicle: testEV, tripPrice: tripPrice(3098, grade: .regular))] {
            #expect(none.fuel.electricityPriceMilli == nil)
            let summary = none.summary
            #expect(summary.legs.map(\.energyTenths) == [438, 146, 224, 263, 182] as [Int?])
            #expect(summary.legs.map(\.fuelCents) == Array(repeating: nil, count: 5) as [Int?])
            #expect([summary.days[0].fuelCents, summary.days[1].fuelCents, summary.totals.fuelCents, summary.totals.totalCents] == Array(repeating: nil, count: 4) as [Int?])
            #expect(CostsText.energy(tenths: summary.totals.energyTenths, unit: summary.unit, locale: en) == "125.3 kWh")
            #expect([CostsText.money(cents: summary.totals.fuelCents, locale: en), CostsText.money(cents: summary.totals.totalCents, locale: en)] == ["–", "–"])
            #expect(CostsText.money(cents: summary.totals.lodgingCents, locale: en) == "$189.00")
        }
    }

    @Test func aTripWithNoDriveCostsNothingAndADriveStillLoadingIsUnknown() {
        // One stop and no start place: no drive at all, and a priced lodging. Nothing driven costs nothing, whatever the price: Fuel $0.00 and a
        // Total equal to the lodging (the settings carry a price of 0 so that the core, which mirrors the web planner, can say so).
        let lone = MontanaTrip(first: .lodging, stopCount: 1, startPlace: false)
        #expect(lone.drives.isEmpty)
        for vehicle in [camry, testEV] {
            let summary = lone.inputs(vehicle: vehicle, stayAt: 0, stay: 18_900).summary
            #expect([summary.totals.fuelCents, summary.totals.lodgingCents, summary.totals.totalCents] == [0, 18_900, 18_900] as [Int?])
            #expect(CostsText.money(cents: summary.totals.fuelCents, locale: en) == "$0.00" && CostsText.money(cents: summary.days[0].totalCents, locale: en) == "$189.00")
        }
        // Still unknown where the energy is: no vehicle, or a custom economy not typed yet.
        #expect(lone.inputs(vehicle: nil, stayAt: 0).summary.totals.fuelCents == nil)
        #expect(lone.inputs(stayAt: 0, mpgBasis: .custom(nil)).summary.totals.fuelCents == nil)
        // Two stops with the drive between them still loading: a leg with no result, so "–", not $0.00.
        let two = MontanaTrip(stopCount: 2, startPlace: false)
        #expect(two.drives.count == 1)
        let loading = two.inputs(pending: [two.whitefish.id]).summary
        #expect([loading.totals.fuelCents, loading.totals.totalCents] == [nil, nil] as [Int?])
        // And one with no route at all (no schedule entry): also unknown.
        let unrouted = MontanaTrip(unscheduled: [1], stopCount: 2, startPlace: false).inputs().summary
        #expect(unrouted.totals.fuelCents == nil)
    }

    @Test func aStayIsOnTheDayWhoseDriveEndedAtIt() {
        #expect(montana.inputs(tripPrice: tripPrice(3098)).lodging == [LodgingCost(dayIndex: 0, nights: 1, cents: 18_900)])
        #expect(montana.inputs(tripPrice: tripPrice(3098), stay: nil).lodging == [LodgingCost(dayIndex: 0, nights: 1, cents: nil)])
        // Figures for a stop that is not lodging are not stays.
        #expect(montana.inputs(stayAt: 2, nights: 3, stay: 9_000).lodging == [LodgingCost(dayIndex: 0, nights: 1, cents: nil)])
        #expect(MontanaTrip(overnight: .waypoint).inputs().lodging.isEmpty)
    }

    @Test func aLodgingOpeningADayAfterAnEveningBeforeDriveSleepsTheNightBefore() {
        // Libby is the lodging and the first stop of day 2, and the drive into it is made on the evening of day 1: that night is day 1's.
        let evening = MontanaTrip(overnight: .waypoint, libby: .lodging, transfer: .eveningBefore)
        #expect(evening.libby.dayIndex == 1 && evening.drives[2].drivenOnDay == 0)
        let inputs = evening.inputs(tripPrice: tripPrice(3098), stayAt: 2, stay: 12_000)
        #expect(inputs.lodging == [LodgingCost(dayIndex: 0, nights: 1, cents: 12_000)])
        #expect(inputs.summary.days.map(\.lodgingCents) == [12_000, nil] as [Int?])
        #expect(inputs.calendarNights == 1 && inputs.daysWithoutStay.isEmpty && inputs.outside.isEmpty)
        // After a morning drive it is the last day's own night, and a night of the trip all the same.
        let morning = MontanaTrip(overnight: .waypoint, libby: .lodging, transfer: .morning)
        #expect(morning.libby.dayIndex == 1 && morning.drives[2].drivenOnDay == 1)
        let late = morning.inputs(tripPrice: tripPrice(3098), stayAt: 2, stay: 12_000)
        #expect(late.lodging == [LodgingCost(dayIndex: 1, nights: 1, cents: 12_000)] && late.outside.isEmpty)
    }

    @Test func everyDayHasANightTheLastIncludedWhenAStayCoversIt() {
        // A lodging stop on the last day: its night is in the Lodging sum, the nights count and the last day's pane; the nights pair counts it.
        let morning = MontanaTrip(overnight: .waypoint, libby: .lodging, transfer: .morning)
        let priced = morning.inputs(tripPrice: tripPrice(3098), stayAt: 2, stay: 12_000)
        let summary = priced.summary
        #expect(summary.days.map(\.lodgingCents) == [nil, 12_000] as [Int?] && summary.days.map(\.nights) == [0, 1] as [Int])
        #expect([summary.totals.lodgingCents, summary.totals.nights, summary.totals.unpricedNights] == [12_000, 1, 0] as [Int])
        #expect(priced.calendarNights == 2)                // 2 days less 1, and one more for the last day's night
        #expect(priced.daysWithoutStay == [0] as [Int])    // Whitefish is a waypoint: day 1's night has no stay
        // Unpriced, it is in the unpriced count.
        let unpriced = morning.inputs(tripPrice: tripPrice(3098), stayAt: 2, stay: nil)
        #expect([unpriced.summary.totals.nights, unpriced.summary.totals.unpricedNights] == [1, 1] as [Int])
    }

    @Test func aTripEndingAtHomeHasNoStayOnItsLastNightAndNothingIsFlagged() {
        // Montana: Whitefish on day 1's night, Spokane a rest stop. "2 · 1 night"; the last day's pane reads "–" and raises nothing.
        let inputs = montana.inputs(tripPrice: tripPrice(3098))
        #expect(inputs.dayCount == 2 && inputs.calendarNights == 1 && inputs.daysWithoutStay.isEmpty)
        #expect(inputs.summary.days.map(\.lodgingCents) == [18_900, nil] as [Int?])
        // No lodging at all: the nights before the last day are flagged, the last never is, however many days.
        #expect(MontanaTrip(overnight: .waypoint).inputs().daysWithoutStay == [0] as [Int])
        let four = MontanaTrip(dayCount: 4, overnight: .waypoint).inputs()
        #expect(four.daysWithoutStay == [0, 1, 2] as [Int] && four.calendarNights == 3)
        // A stay on the first night leaves the second and third flagged, and never the fourth day, whose night is the last.
        let flagged = MontanaTrip(dayCount: 4, overnight: .lodging).inputs()
        #expect(flagged.daysWithoutStay == [1, 2] as [Int] && flagged.calendarNights == 3)
    }

    @Test func aStaysTotalIsSplitOverItsNightsWithTheRemainderOneCentEachToTheEarliest() {
        let long = MontanaTrip(dayCount: 4)
        // 37,901 over 2 nights, a stay wholly inside the 4-day trip: 18,951 and 18,950 (DESIGN 2.5), each on the day whose night it is, summing to
        // the typed total exactly although it does not divide.
        let two = long.inputs(tripPrice: tripPrice(3098), nights: 2, stay: 37_901)
        #expect(two.lodging == [LodgingCost(dayIndex: 0, nights: 1, cents: 18_951), LodgingCost(dayIndex: 1, nights: 1, cents: 18_950)])
        #expect(two.lodging.compactMap(\.cents).reduce(0, +) == 37_901 && two.outside.isEmpty)
        let summary = two.summary
        #expect(summary.days.map(\.lodgingCents) == [18_951, 18_950, nil, nil] as [Int?])
        #expect(summary.days.map(\.totalCents) == [2262 + 18_951, 2602 + 18_950, 0, 0] as [Int?])
        #expect([summary.totals.lodgingCents, summary.totals.nights, summary.totals.unpricedNights, summary.totals.totalCents] == [37_901, 2, 0, 4864 + 37_901] as [Int?])
        // 10,001 over 3: the remainder of 2 goes one cent each to the first two nights, so the shares sum to the total.
        let three = long.inputs(tripPrice: tripPrice(3098), nights: 3, stay: 10_001)
        #expect(three.lodging.map(\.cents) == [3334, 3334, 3333] as [Int?] && three.lodging.map(\.dayIndex) == [0, 1, 2] as [Int])
        #expect(three.lodging.compactMap(\.cents).reduce(0, +) == 10_001 && three.outside.isEmpty)
        // DESIGN 2.5's own example: $500.00 over 3 nights is $166.67, $166.67, $166.66.
        let five = long.inputs(tripPrice: tripPrice(3098), nights: 3, stay: 50_000)
        #expect(five.lodging.map(\.cents) == [16_667, 16_667, 16_666] as [Int?] && five.lodging.compactMap(\.cents).reduce(0, +) == 50_000)
        #expect(five.lodging.map { CostsText.money(cents: $0.cents, locale: en) } == ["$166.67", "$166.67", "$166.66"])
        // No price: unpriced nights on each of its days.
        let unpriced = long.inputs(tripPrice: tripPrice(3098), nights: 3, stay: nil).summary
        #expect(unpriced.days.map(\.lodgingCents) == [nil, nil, nil, nil] as [Int?] && unpriced.days.map(\.nights) == [1, 1, 1, 0] as [Int])
        #expect([unpriced.totals.nights, unpriced.totals.unpricedNights, unpriced.totals.lodgingCents] == [3, 3, 0] as [Int])
        // A price that is out of range is unknown, not a smaller plausible share of it.
        #expect(long.inputs(nights: 2, stay: 2_000_000_000_000).lodging.map(\.cents) == [nil, nil] as [Int?])
    }

    @Test func nightsAfterTheTripsLastDayBelongToNoDayAndAreReported() {
        // A 3-night stay at Whitefish from day 1 of the 2-day trip: two nights inside (days 1 and 2, the last included), one after the trip,
        // which is in no day and no total. "2 of 3 nights in this trip".
        let inputs = montana.inputs(tripPrice: tripPrice(3098), nights: 3, stay: 30_001)
        #expect(inputs.lodging == [LodgingCost(dayIndex: 0, nights: 1, cents: 10_001), LodgingCost(dayIndex: 1, nights: 1, cents: 10_000)])
        #expect(inputs.outside[montana.whitefish.id]?.nights == 1 && inputs.outside[montana.whitefish.id]?.cents == 10_000)
        #expect(3 - (inputs.outside[montana.whitefish.id]?.nights ?? 0) == 2)
        let totals = inputs.summary.totals
        #expect([totals.lodgingCents, totals.nights, totals.unpricedNights] == [20_001, 2, 0] as [Int])
        #expect(inputs.calendarNights == 2)
        // An unpriced stay has outside nights and no outside cents: unknown, not 0.
        #expect(montana.inputs(nights: 3, stay: nil).outside[montana.whitefish.id]?.nights == 1)
        #expect(montana.inputs(nights: 3, stay: nil).outside[montana.whitefish.id]?.cents == nil)
        // Whatever the stay, no night is given to a day beyond the trip's, so the core never grows the days.
        for nights in [1, 2, 3, 30, 10_001] {
            let all = montana.inputs(tripPrice: tripPrice(3098), nights: nights, stay: 1_000)
            #expect(all.lodging.allSatisfy { $0.dayIndex < all.dayCount } && all.summary.days.count == 2, "\(nights)")
            #expect(all.lodging.count + (all.outside[montana.whitefish.id]?.nights ?? 0) == min(nights, 10_000), "\(nights)")
            #expect(all.lodging.count == min(nights, 2), "\(nights)")
        }
    }

    @Test func theSpecsWorkedExampleAStayThatRunsPastTheTrip() {
        // DESIGN 2.12 (R8-2): the Lodge at Whitefish Lake for 3 nights from day 1 at $567.00 on the 2-day Montana trip: $189.00 a night, the nights of
        // Jun 12 and Jun 13 inside ($378.00; Jun 13 is the last day's night, covered by the stay), the night of Jun 14 outside.
        let inputs = montana.inputs(tripPrice: tripPrice(3098), nights: 3, stay: 56_700)
        #expect(inputs.lodging == [LodgingCost(dayIndex: 0, nights: 1, cents: 18_900), LodgingCost(dayIndex: 1, nights: 1, cents: 18_900)])
        #expect(inputs.outside[montana.whitefish.id]?.nights == 1 && inputs.outside[montana.whitefish.id]?.cents == 18_900)
        let summary = inputs.summary
        // The header: Days "2 · 2 nights". The Costs bar: Lodging "$378.00" ("2 nights"), Total "$426.64" ($48.64 + $378.00).
        #expect(inputs.dayCount == 2 && inputs.calendarNights == 2)
        #expect(CostsText.money(cents: summary.totals.lodgingCents, locale: en) == "$378.00")
        #expect(CostsText.lodgingCaption(nights: inputs.nightsWithAStay, unpriced: summary.totals.unpricedNights) == "2 nights")
        #expect(CostsText.money(cents: summary.totals.fuelCents, locale: en) == "$48.64")
        #expect(CostsText.money(cents: summary.totals.totalCents, locale: en) == "$426.64")
        // Day 1's Lodging "$189.00" (Day total $211.62), Day 2's "$189.00" (Day total $215.02); the two day totals sum to $426.64.
        #expect(summary.days.map { CostsText.money(cents: $0.lodgingCents, locale: en) } == ["$189.00", "$189.00"])
        #expect(summary.days.map { CostsText.money(cents: $0.totalCents, locale: en) } == ["$211.62", "$215.02"])
        #expect(summary.days.compactMap(\.totalCents).reduce(0, +) == 42_664)
        // Summary's Lodging row: its figure is the amount counted, with "2 of 3 nights in this trip" under it.
        let counted = inputs.lodging.compactMap(\.cents).reduce(0, +)
        #expect(CostsText.money(cents: counted, locale: en) == "$378.00")
        #expect(CostsText.nightsInTrip(3 - (inputs.outside[montana.whitefish.id]?.nights ?? 0), of: 3) == "2 of 3 nights in this trip")
    }

    @Test func aNightCoveredByAnEarlierStayIsNotFlaggedNoPlaceToStay() {
        // A 2-night stay on day 1 of a 3-day trip covers day 2's night as well: "No place to stay" is not raised on the second night of a stay.
        let three = MontanaTrip(dayCount: 3)
        let covered = three.inputs(tripPrice: tripPrice(3098), nights: 2, stay: 37_901)
        #expect(covered.lodging.map(\.dayIndex) == [0, 1] as [Int] && covered.daysWithoutStay.isEmpty && covered.calendarNights == 2)
        // One night leaves the second night, and only that one, flagged: the last day's night is never flagged.
        #expect(three.inputs(tripPrice: tripPrice(3098), nights: 1).daysWithoutStay == [1] as [Int])
        // Three nights reach the last day's night: it is in the trip and the pair counts it.
        let reaching = three.inputs(tripPrice: tripPrice(3098), nights: 3, stay: 50_000)
        #expect(reaching.daysWithoutStay.isEmpty && reaching.calendarNights == 3 && reaching.outside.isEmpty)
    }

    @Test func twoStaysSharingANightAreBothPaidAndTheNightIsCountedOnce() {
        // Logan Pass and Whitefish are both lodging on day 1's night. Both are paid, so both are in the Lodging sum; the caption counts the night
        // once ("nights with a stay"), and the unpriced count is the stays' nights with no price.
        let two = MontanaTrip(first: .lodging)
        func inputs(_ cents: [UUID: Int]) -> TripCostInputs {
            TripCostInputs(layout: two.layout, trip: two.trip, vehicle: camry, legStates: two.legStates, tripPrice: tripPrice(3098), now: MontanaTrip.now, cents: cents)
        }
        let oneUnpriced = inputs([two.logan.id: 9_000])
        #expect(oneUnpriced.lodging == [LodgingCost(dayIndex: 0, nights: 1, cents: 9_000), LodgingCost(dayIndex: 0, nights: 1, cents: nil)])
        let totals = oneUnpriced.summary.totals
        #expect([totals.lodgingCents, totals.nights, totals.unpricedNights] == [9_000, 2, 1] as [Int])
        #expect(oneUnpriced.nightsWithAStay == 1 && oneUnpriced.calendarNights == 1)
        #expect(CostsText.lodgingCaption(nights: oneUnpriced.nightsWithAStay, unpriced: totals.unpricedNights) == "1 night · 1 unpriced")
        let bothPriced = inputs([two.logan.id: 9_000, two.whitefish.id: 18_900])
        #expect(bothPriced.summary.totals.lodgingCents == 27_900 && bothPriced.summary.totals.unpricedNights == 0 && bothPriced.nightsWithAStay == 1)
        #expect(CostsText.lodgingCaption(nights: bothPriced.nightsWithAStay, unpriced: 0) == "1 night")
    }

    /// Spokane moved to day 0 but left last in the array, and Libby (day 1) a priced Fuel stop. The scheduler drives Logan
    /// Pass, Whitefish, Spokane, then Libby and Sandpoint; Libby's price is for the legs after it only (6.6), so the drive into Spokane,
    /// made the day before, takes the trip's price. Read in array order, Spokane came after Libby and took $3.199.
    @Test func aStopMovedToAnEarlierDayIsInTheSchedulersOrder() {
        let base = MontanaTrip(overnight: .waypoint)
        var trip = base.trip
        trip.stops[4].dayIndex = 0
        let byDay = [base.start] + [0, 1, 4, 2, 3].map { trip.stops[$0].place }
        let ids = [base.start.id] + [0, 1, 4, 2, 3].map { trip.stops[$0].id }
        var legs: [LegKey: Leg] = [:]
        for index in 0..<5 {
            legs[LegKey(ids[index], ids[index + 1])] = Leg(from: byDay[index].coordinate, to: byDay[index + 1].coordinate, seconds: 3600,
                                                           meters: 100_000, isEstimate: false)
        }
        let schedule = Scheduler().schedule(trip: trip, start: base.start, windows: [:], legs: legs)
        let layout = TripDayLayout.make(trip: trip, start: base.start, schedule: schedule, lights: [:], suggestions: [])
        let libbyPrice = StopPrice(stopID: base.libby.id, name: "Libby", milli: 3199, grade: .regular, setAt: MontanaTrip.typedAt)
        let inputs = TripCostInputs(layout: layout, trip: trip, vehicle: camry, legStates: ["MT", "MT", "MT", "WA", "MT"],
                                    stopPrices: [libbyPrice], tripPrice: tripPrice(3098), now: MontanaTrip.now)
        #expect(TripCostInputs.drives(layout).map(\.toStopID) == Array(ids.dropFirst()))
        #expect(inputs.prices.map(\.priceMilli) == [3098, 3098, 3098, 3098, 3199] as [Int?])
    }

    @Test func unpricedNightsAreCountedForTheCaption() {
        let long = MontanaTrip(dayCount: 4)
        // "2 nights · 2 unpriced"
        let unpricedInputs = long.inputs(tripPrice: tripPrice(3098), nights: 2, stay: nil)
        let unpriced = unpricedInputs.summary.totals
        #expect([unpriced.nights, unpriced.unpricedNights, unpriced.lodgingCents] == [2, 2, 0] as [Int])
        #expect(CostsText.lodgingCaption(nights: unpricedInputs.nightsWithAStay, unpriced: unpriced.unpricedNights) == "2 nights · 2 unpriced")
        // The stay's price makes the nights priced, and the total is the fuel and the stay.
        let pricedInputs = long.inputs(tripPrice: tripPrice(3098), nights: 2, stay: 37_901)
        let priced = pricedInputs.summary.totals
        #expect([priced.nights, priced.unpricedNights, priced.lodgingCents, priced.totalCents] == [2, 0, 37_901, 4864 + 37_901] as [Int?])
        #expect(CostsText.lodgingCaption(nights: pricedInputs.nightsWithAStay, unpriced: priced.unpricedNights) == "2 nights")
    }
}
