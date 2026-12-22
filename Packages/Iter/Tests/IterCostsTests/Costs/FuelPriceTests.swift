import Foundation
import Testing
import IterModel
import IterPlan
import IterCosts

/// PLAN 2.13.4, cases A to J, on the Montana trip at the sample's clock (Sat Jun 12 2027, 7:30 AM MDT): regular gasoline at 32 mpg,
/// 55, 18, 28, 33 and 23 tenths of a gallon on its five legs, and a $189.00 stay. A, C, D and J were also run through the web planner's own
/// `planTrip` (`web-check.mjs` in the work package's folder): the figures here are what it printed.
@Suite struct FuelPriceTests {
    let montana = MontanaTrip()
    let diesel = Vehicle(name: "Diesel", kind: .diesel, fuelGrade: .diesel, combinedMPG: 32)
    let en = Locale(identifier: "en_US")
    /// His $3.199 typed on Libby's card.
    func libbyPrice(grade: Vehicle.FuelGrade? = nil) -> StopPrice {
        StopPrice(stopID: montana.libby.id, name: "Libby", milli: 3199, grade: grade, setAt: MontanaTrip.typedAt)
    }
    func sources(_ prices: [LegPrice]) -> [LegPrice.Source] { prices.map(\.source) }
    func milli(_ prices: [LegPrice]) -> [Int?] { prices.map(\.priceMilli) }
    func legCents(_ summary: TripCostSummary) -> [Int?] { summary.legs.map(\.fuelCents) }

    @Test func caseA_regionalAveragePricesEveryLeg() {
        let inputs = montana.inputs(averages: [rockyMountain3098])
        let prices = inputs.prices
        #expect(milli(prices) == Array(repeating: 3098, count: 5) as [Int?])
        #expect(sources(prices) == Array(repeating: LegPrice.Source.regional(rockyMountain3098, isStale: false), count: 5))
        #expect(prices.allSatisfy { $0.skippedForGrade.isEmpty })
        let summary = inputs.summary
        #expect(legCents(summary) == [1704, 558, 867, 1022, 713] as [Int?])
        #expect(summary.days.map(\.fuelCents) == [2262, 2602] as [Int?])
        #expect([summary.totals.fuelCents, summary.totals.totalCents] == [4864, 23_764] as [Int?])
        #expect(CostsText.sourceText(prices[0].source, now: MontanaTrip.now, timeZone: MontanaTrip.denver, locale: en) == "EIA Rocky Mountain average, week of Jun 7")
        #expect(CostsText.money(cents: summary.totals.totalCents, locale: en) == "$237.64")
    }

    @Test func caseA_theWeekOfDecember14IsTooOldAtTheSamplesClock() {
        // The real figure of 2026-12-14 is 180 days old on Jun 12 2027: every leg takes the last order, and nothing is summed.
        let december = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: Date(timeIntervalSince1970: 1_797_206_400))
        let inputs = montana.inputs(averages: [december])
        let prices = inputs.prices
        #expect(milli(prices) == Array(repeating: nil, count: 5) as [Int?])
        #expect(sources(prices) == Array(repeating: LegPrice.Source.none, count: 5))
        let summary = inputs.summary
        #expect(legCents(summary) == Array(repeating: nil, count: 5) as [Int?])
        #expect([summary.totals.fuelCents, summary.totals.totalCents] == [nil, nil] as [Int?])
        #expect(summary.totals.lodgingCents == 18_900)
    }

    @Test func caseB_hisTripPriceBeatsTheAverage() {
        let cheaper = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 2999, week: MontanaTrip.week)
        let inputs = montana.inputs(tripPrice: tripPrice(3098), averages: [cheaper])
        let prices = inputs.prices
        #expect(milli(prices) == Array(repeating: 3098, count: 5) as [Int?])
        #expect(sources(prices) == Array(repeating: LegPrice.Source.trip(setAt: MontanaTrip.typedAt), count: 5))
        let summary = inputs.summary
        #expect(legCents(summary) == [1704, 558, 867, 1022, 713] as [Int?])
        #expect([summary.totals.fuelCents, summary.totals.totalCents] == [4864, 23_764] as [Int?])
        #expect(CostsText.sourceText(prices[0].source, now: MontanaTrip.now, timeZone: MontanaTrip.denver, locale: en) == "Your price, entered Jun 11")
    }

    @Test func caseC_aFuelStopPricesEveryLegFromThereOn() {
        let inputs = montana.inputs(stopPrices: [libbyPrice()], tripPrice: tripPrice(3098))
        let prices = inputs.prices
        #expect(milli(prices) == [3098, 3098, 3098, 3199, 3199] as [Int?])
        let stop = LegPrice.Source.fuelStop(stopID: montana.libby.id, name: "Libby", setAt: MontanaTrip.typedAt)
        #expect(sources(prices) == [.trip(setAt: MontanaTrip.typedAt), .trip(setAt: MontanaTrip.typedAt), .trip(setAt: MontanaTrip.typedAt), stop, stop])
        let summary = inputs.summary
        #expect(legCents(summary) == [1704, 558, 867, 1056, 736] as [Int?])
        #expect(summary.days.map(\.fuelCents) == [2262, 2659] as [Int?])
        #expect([summary.totals.fuelCents, summary.totals.totalCents] == [4921, 23_821] as [Int?])
        #expect(CostsText.sourceText(stop, now: MontanaTrip.now, timeZone: MontanaTrip.denver, locale: en) == "Libby, entered Jun 11")
        #expect(CostsText.money(cents: summary.totals.fuelCents, locale: en) == "$49.21")
    }

    @Test func caseD_aDayWithSomeLegsUnpricedIsUnknownNeverAPartialSum() {
        let inputs = montana.inputs(stopPrices: [libbyPrice()])
        let prices = inputs.prices
        #expect(milli(prices) == [nil, nil, nil, 3199, 3199] as [Int?])
        #expect(sources(prices).prefix(3).allSatisfy { $0 == LegPrice.Source.none })
        let summary = inputs.summary
        #expect(legCents(summary) == [nil, nil, nil, 1056, 736] as [Int?])
        #expect(summary.days.map(\.fuelCents) == [nil, nil] as [Int?])
        // Day 2 has three legs and two prices; its gallons still add up.
        let dayTwo = inputs.legsPriced(onDay: 1)
        #expect(CostsText.legsPriced(dayTwo.priced, of: dayTwo.of) == "2 of 3 legs priced")
        #expect(CostsText.legsPriced(inputs.legsPriced().priced, of: inputs.legsPriced().of) == "2 of 5 legs priced")
        #expect(CostsText.energy(tenths: summary.days[1].energyTenths, unit: summary.unit, locale: en) == "8.4 gal")
        #expect([summary.totals.fuelCents, summary.totals.totalCents] == [nil, nil] as [Int?])
        #expect(CostsText.money(cents: summary.totals.totalCents, locale: en) == "–")
        #expect(summary.totals.lodgingCents == 18_900 && CostsText.money(cents: summary.totals.lodgingCents, locale: en) == "$189.00")
    }

    @Test func caseE_aFuelStopPriceForAnotherGradeIsSkippedAndReported() {
        let inputs = montana.inputs(vehicle: diesel, stopPrices: [libbyPrice(grade: .regular)], tripPrice: tripPrice(3098, grade: .diesel))
        let prices = inputs.prices
        #expect(milli(prices) == Array(repeating: 3098, count: 5) as [Int?])
        #expect(sources(prices) == Array(repeating: LegPrice.Source.trip(setAt: MontanaTrip.typedAt), count: 5))
        // Only the legs the stop would have priced report it.
        let skipped = SkippedPrice(origin: .fuelStop(stopID: montana.libby.id, name: "Libby"), milli: 3199, grade: .regular)
        #expect(prices.map(\.skippedForGrade) == [[], [], [], [skipped], [skipped]])
        #expect(CostsText.skippedText(skipped, locale: en) == "$3.199 was for Regular")
        let summary = inputs.summary
        #expect(legCents(summary) == [1704, 558, 867, 1022, 713] as [Int?])
        #expect([summary.totals.fuelCents, summary.totals.totalCents] == [4864, 23_764] as [Int?])
    }

    @Test func caseJ_aTripPriceForAnotherGradeIsSkippedAndReportedAndTheAverageOfTheVehiclesGradeIsUsed() {
        let diesel3599 = RegionalAverage(area: .padd4, grade: .diesel, priceMilli: 3599, week: MontanaTrip.week)
        // The regular average is there too, and never stands in for a diesel one.
        let inputs = montana.inputs(vehicle: diesel, tripPrice: tripPrice(3098, grade: .regular), averages: [rockyMountain3098, diesel3599])
        let prices = inputs.prices
        #expect(milli(prices) == Array(repeating: 3599, count: 5) as [Int?])
        #expect(sources(prices) == Array(repeating: LegPrice.Source.regional(diesel3599, isStale: false), count: 5))
        let skipped = SkippedPrice(origin: .trip, milli: 3098, grade: .regular)
        #expect(prices.allSatisfy { $0.skippedForGrade == [skipped] })
        #expect(CostsText.skippedText(skipped, locale: en) == "Your $3.098 was for Regular")
        let summary = inputs.summary
        #expect(legCents(summary) == [1979, 648, 1008, 1188, 828] as [Int?])
        #expect(summary.days.map(\.fuelCents) == [2627, 3024] as [Int?])
        #expect([summary.totals.fuelCents, summary.totals.totalCents] == [5651, 24_551] as [Int?])
        // Without a diesel average the same diesel vehicle has no price: the regular one is never another grade's.
        let noDiesel = montana.prices(vehicle: diesel, tripPrice: tripPrice(3098, grade: .regular), averages: [rockyMountain3098])
        #expect(milli(noDiesel) == Array(repeating: nil, count: 5) as [Int?])
        #expect(noDiesel.allSatisfy { $0.source == LegPrice.Source.none && $0.skippedForGrade == [skipped] })
    }

    @Test func caseF_anAverageIsLatestAvailableFromDayTenAndNotUsedFromDayThirtySix() {
        // Days are whole days after the week's Monday, 00:00 UTC. EIA publishes on Tuesday, or Wednesday after a Monday holiday: day 9 is
        // still the current figure, and only from day 10 is a newer one overdue.
        let day: TimeInterval = 86_400
        func prices(after age: TimeInterval, isFetching: Bool = false) -> [LegPrice] {
            montana.prices(averages: [rockyMountain3098], isFetching: isFetching, now: MontanaTrip.week.addingTimeInterval(age))
        }
        func marked(_ age: TimeInterval) -> Bool? {
            guard case .regional(_, let isStale) = prices(after: age)[0].source else { return nil }
            return isStale
        }
        #expect([marked(0), marked(9 * day), marked(10 * day - 1)] == [false, false, false] as [Bool?])
        #expect([marked(10 * day), marked(20 * day), marked(35 * day), marked(36 * day - 1)] == [true, true, true, true] as [Bool?])
        // Day 35 is used, at its price; from day 36 the leg takes the last order, or waits while a fetch is on.
        #expect(milli(prices(after: 36 * day - 1)) == Array(repeating: 3098, count: 5) as [Int?])
        #expect([marked(36 * day), marked(180 * day)] == [nil, nil] as [Bool?])
        #expect(milli(prices(after: 36 * day)) == Array(repeating: nil, count: 5) as [Int?])
        #expect(sources(prices(after: 36 * day)).allSatisfy { $0 == LegPrice.Source.none })
        #expect(sources(prices(after: 36 * day, isFetching: true)).allSatisfy { $0 == LegPrice.Source.pending })
        // A week dated after the clock (the clock is behind EIA's) is used and is not late.
        #expect(marked(-day) == false)
        // The same as DESIGN 6.6 dates it, for the sample week of Mon, Jun 7, 2027 (UTC days): usable through Mon, Jul 12 and not from Tue, Jul 13;
        // a newer week (Mon, Jun 14) is due Tuesday, or Wednesday Jun 16 after a Monday holiday, so "latest available" from Thu, Jun 17.
        let monday = MontanaTrip.week.timeIntervalSince1970
        #expect(marked(1_815_436_799 - monday) == true && marked(1_815_436_800 - monday) == nil)       // Jul 12 23:59:59, Jul 13 00:00
        #expect(marked(1_813_190_399 - monday) == false && marked(1_813_190_400 - monday) == true)    // Jun 16 23:59:59, Jun 17 00:00
        #expect(CostsText.sourceText(.regional(rockyMountain3098, isStale: true), now: MontanaTrip.now, timeZone: MontanaTrip.denver, locale: en)
            == "EIA Rocky Mountain average, week of Jun 7, latest available")
    }

    @Test func caseG_aLegStartingOutsideTheUSHasNoRegionalPrice() {
        let us = RegionalAverage(area: .us, grade: .regular, priceMilli: 3393, week: MontanaTrip.week)
        let prices = FuelPriceResolver.resolve(legEnds: [montana.libby.id], legStates: [nil], stopOrder: montana.stops.map(\.id), stopPrices: [],
                                               tripPrice: nil, averages: [us, rockyMountain3098], isFetching: true, vehicle: camry, now: MontanaTrip.now)
        #expect(prices == [LegPrice(priceMilli: nil, source: .none, skippedForGrade: [])])
        #expect(FuelRegions.areas(stateCode: nil, grade: .regular).isEmpty)
    }

    @Test func caseI_anAverageStillLoadingIsPendingNotZero() {
        let inputs = montana.inputs(isFetching: true)
        let prices = inputs.prices
        #expect(milli(prices) == Array(repeating: nil, count: 5) as [Int?])
        #expect(sources(prices) == Array(repeating: LegPrice.Source.pending, count: 5))
        #expect(CostsText.sourceText(.pending, now: MontanaTrip.now, locale: en) == "Finding the regional price…")
        #expect(legCents(inputs.summary) == Array(repeating: nil, count: 5) as [Int?])
        // His own price needs no average, so nothing waits for one.
        #expect(sources(montana.prices(tripPrice: tripPrice(3098), isFetching: true)).allSatisfy { $0 != LegPrice.Source.pending })
    }

    /// This replaces the test that had a leg reach back past a stop priced for another grade to an earlier stop (the 23:21Z ruling): DESIGN 6.6
    /// says a mismatched price is "kept, not deleted, and passed over (the leg takes the next order)".
    @Test func aStopPricedForAnotherGradeIsPassedOverAndTheLegTakesTheNextOrder() {
        // Regular at the first stop, diesel at the second, a regular vehicle.
        let first = StopPrice(stopID: montana.logan.id, name: "Logan Pass", milli: 3050, grade: .regular, setAt: MontanaTrip.typedAt)
        let second = StopPrice(stopID: montana.whitefish.id, name: "Whitefish", milli: 3499, grade: .diesel, setAt: MontanaTrip.typedAt)
        let skipped = SkippedPrice(origin: .fuelStop(stopID: montana.whitefish.id, name: "Whitefish"), milli: 3499, grade: .diesel)
        // Leg 1 leaves from the start place, which has no price; leg 2 leaves from the first stop and sees it; legs 3 to 5 leave from the second
        // or after: its price is passed over and reported, and they do not reach back to the first.
        let alone = montana.prices(stopPrices: [second, first])
        #expect(milli(alone) == [nil, 3050, nil, nil, nil] as [Int?])
        #expect(alone.map(\.skippedForGrade) == [[], [], [skipped], [skipped], [skipped]])
        // They take order 2 when he typed a price for the trip, else order 3.
        let withTrip = montana.prices(stopPrices: [second, first], tripPrice: tripPrice(3098))
        #expect(milli(withTrip) == [3098, 3050, 3098, 3098, 3098] as [Int?])
        #expect(sources(withTrip)[3] == .trip(setAt: MontanaTrip.typedAt))
        let withAverage = montana.prices(stopPrices: [second, first], averages: [rockyMountain3098])
        #expect(milli(withAverage) == [3098, 3050, 3098, 3098, 3098] as [Int?])
        #expect(sources(withAverage)[3] == .regional(rockyMountain3098, isStale: false))
        // Back on a vehicle of that grade, the kept price is used again, and the first stop's is the one passed over.
        let onDiesel = montana.prices(vehicle: diesel, stopPrices: [second, first])
        #expect(milli(onDiesel) == [nil, nil, 3499, 3499, 3499] as [Int?])
        #expect(onDiesel.map(\.skippedForGrade) == [[], [SkippedPrice(origin: .fuelStop(stopID: montana.logan.id, name: "Logan Pass"), milli: 3050, grade: .regular)], [], [], []])
        // A price typed at a stop that is not on the trip (skipped, removed) prices nothing.
        let gone = StopPrice(stopID: UUID(), name: "Gone", milli: 1, grade: nil, setAt: MontanaTrip.typedAt)
        #expect(milli(montana.prices(stopPrices: [gone])) == Array(repeating: nil, count: 5) as [Int?])
    }

    @Test func bothTypedPricesOfAnotherGradeAreReportedNearestFirst() {
        let prices = montana.prices(vehicle: diesel, stopPrices: [libbyPrice(grade: .regular)], tripPrice: tripPrice(3098, grade: .regular))
        let stop = SkippedPrice(origin: .fuelStop(stopID: montana.libby.id, name: "Libby"), milli: 3199, grade: .regular)
        let trip = SkippedPrice(origin: .trip, milli: 3098, grade: .regular)
        #expect(prices.map(\.skippedForGrade) == [[trip], [trip], [trip], [stop, trip], [stop, trip]])
        #expect(milli(prices) == Array(repeating: nil, count: 5) as [Int?])
    }

    @Test func ofTwoWeeksOfOneAreaAndGradeTheNewestIsUsedWhateverTheOrder() {
        let older = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3050, week: MontanaTrip.week.addingTimeInterval(-7 * 86_400))
        for averages in [[older, rockyMountain3098], [rockyMountain3098, older]] {
            let prices = montana.prices(averages: averages)
            #expect(milli(prices) == Array(repeating: 3098, count: 5) as [Int?])
            #expect(sources(prices).allSatisfy { $0 == .regional(rockyMountain3098, isStale: false) })
        }
        // Too old to use, the newest is the one that decides: the older week is older still.
        let tooOld = montana.prices(averages: [older, rockyMountain3098], now: MontanaTrip.week.addingTimeInterval(40 * 86_400))
        #expect(milli(tooOld) == Array(repeating: nil, count: 5) as [Int?])
    }

    /// The price of a leg that starts in `state`, from `averages` alone.
    func startingIn(_ state: String?, _ vehicle: Vehicle = camry, from averages: [RegionalAverage]) -> LegPrice {
        FuelPriceResolver.resolve(legEnds: [montana.libby.id], legStates: [state], stopOrder: montana.stops.map(\.id), stopPrices: [],
                                  tripPrice: nil, averages: averages, isFetching: false, vehicle: vehicle, now: MontanaTrip.now)[0]
    }
    func area(_ state: String?, _ vehicle: Vehicle = camry, from averages: [RegionalAverage]) -> EIAArea? {
        guard case .regional(let average, _) = startingIn(state, vehicle, from: averages).source else { return nil }
        return average.area
    }
    func figure(_ area: EIAArea, _ grade: Vehicle.FuelGrade = .regular, week: Date = MontanaTrip.week) -> RegionalAverage {
        RegionalAverage(area: area, grade: grade, priceMilli: 3000, week: week)
    }

    @Test func caseH_theMostSpecificAreaWithAFigureIsTheOneUsed() {
        #expect(area("MT", from: [figure(.padd4), figure(.us)]) == .padd4)
        #expect(area("ID", from: [figure(.us), figure(.padd4)]) == .padd4)
        #expect(area("CO", from: [figure(.colorado), figure(.padd4), figure(.us)]) == .colorado)
        #expect(area("WA", from: [figure(.washington), figure(.padd5), figure(.us)]) == .washington)
        #expect(area("WA", from: [figure(.padd5), figure(.us)]) == .padd5)
        #expect(area("NV", from: [figure(.westCoastLessCalifornia), figure(.padd5)]) == .westCoastLessCalifornia)
        #expect(area("OR", from: [figure(.padd5), figure(.us)]) == .padd5)
        // Diesel has California's state series and no other: a Washington diesel figure, if one were there, is not Washington's.
        #expect(area("WA", diesel, from: [figure(.washington, .diesel), figure(.padd5, .diesel), figure(.us, .diesel)]) == .padd5)
        #expect(area("CA", diesel, from: [figure(.california, .diesel), figure(.padd5, .diesel)]) == .california)
        // The U.S. is the last resort inside the US, never an answer for a place outside it or for a grade it has no figure for.
        #expect(area("MT", from: [figure(.us)]) == .us)
        #expect(area(nil, from: [figure(.us), figure(.padd4)]) == nil)
        #expect(area("MT", from: [figure(.padd4, .diesel), figure(.us, .premium)]) == nil)
    }

    @Test func aStepWithOnlyAnOlderWeekHasNoFigureThisWeekAndTheChainFallsToTheNextStep() {
        // After a partial failure the source can hold this week's figure for some areas and an older week's for others: "this week" is the newest
        // week of the grade's figures, and an area whose only figure is older has none this week.
        let lastWeek = MontanaTrip.week.addingTimeInterval(-7 * 86_400)
        func words(_ state: String?, _ vehicle: Vehicle = camry, from averages: [RegionalAverage]) -> String? {
            CostsText.sourceText(startingIn(state, vehicle, from: averages).source, now: MontanaTrip.now, timeZone: .gmt, locale: en)
        }
        // Oregon, regular: "West Coast less California" dated last week, the West Coast PADD this week: the PADD, named.
        #expect(words("OR", from: [figure(.westCoastLessCalifornia, week: lastWeek), figure(.padd5), figure(.us)]) == "EIA West Coast average, week of Jun 7")
        #expect(area("OR", from: [figure(.westCoastLessCalifornia, week: lastWeek), figure(.padd5), figure(.us)]) == .padd5)
        // Every regular figure dated last week: nothing is newer, so the older ones stand, "West Coast less California" among them, "latest available".
        #expect(words("OR", from: [figure(.westCoastLessCalifornia, week: lastWeek), figure(.padd5, week: lastWeek), figure(.us, week: lastWeek)])
                == "EIA West Coast less California average, week of May 31, latest available")
        // The newest week may be another area's anywhere: Montana's PADD last week and only the U.S. this week falls to the U.S.
        #expect(words("MT", from: [figure(.padd4, week: lastWeek), figure(.us)]) == "EIA U.S. average, week of Jun 7")
        // Nothing this week for the area or any later step: none, and no price.
        #expect(words("MT", from: [figure(.padd4, week: lastWeek), figure(.colorado)]) == nil)
        // Another grade's newer week is not this grade's this week: a diesel figure of this week leaves the regular ones of last week standing.
        #expect(words("OR", from: [figure(.westCoastLessCalifornia, week: lastWeek), figure(.padd5, .diesel)]) == "EIA West Coast less California average, week of May 31, latest available")
        // The limit still applies to the newest: when it is past day 35 there is nothing, older figures included.
        let old = MontanaTrip.week.addingTimeInterval(-40 * 86_400)
        #expect(words("OR", from: [figure(.westCoastLessCalifornia, week: old.addingTimeInterval(-7 * 86_400)), figure(.padd5, week: old)]) == nil)
    }

    @Test func theNameOnScreenFollowsTheStepUsed() {
        func words(_ state: String?, _ vehicle: Vehicle = camry, from averages: [RegionalAverage]) -> String? {
            CostsText.sourceText(startingIn(state, vehicle, from: averages).source, now: MontanaTrip.now, timeZone: .gmt, locale: en)
        }
        // Oregon, regular: the sub-region's figure, and when it is missing this week the West Coast PADD's, then the U.S.'s, each named as such.
        #expect(words("OR", from: [figure(.westCoastLessCalifornia), figure(.padd5), figure(.us)]) == "EIA West Coast less California average, week of Jun 7")
        #expect(words("OR", from: [figure(.padd5), figure(.us)]) == "EIA West Coast average, week of Jun 7")
        #expect(words("OR", from: [figure(.us)]) == "EIA U.S. average, week of Jun 7")
        #expect(words("OR", from: []) == nil)
        // Never another grade or product: a diesel or premium figure of the same areas is not a step for a regular vehicle.
        #expect(words("OR", from: [figure(.westCoastLessCalifornia, .diesel), figure(.padd5, .premium), figure(.us, .midgrade)]) == nil)
        #expect(words("OR", diesel, from: [figure(.westCoastLessCalifornia, .diesel), figure(.padd5, .diesel)]) == "EIA West Coast less California average, week of Jun 7")
        // The other steps: a state, a sub-region, a PADD.
        #expect(words("WA", from: [figure(.washington), figure(.westCoastLessCalifornia)]) == "EIA Washington average, week of Jun 7")
        #expect(words("MA", from: [figure(.padd1A), figure(.padd1)]) == "EIA New England average, week of Jun 7")
        #expect(words("GA", from: [figure(.padd1)]) == "EIA East Coast average, week of Jun 7")
        #expect(words("MT", from: [figure(.padd4)]) == "EIA Rocky Mountain average, week of Jun 7")
    }

    /// The legs of one day, as `TripCostInputs` puts them there (`drivenOnDay`).
    func level(_ prices: [LegPrice], day: Int) -> [LegPrice] {
        zip(montana.drives, prices).filter { $0.0.drivenOnDay == day }.map(\.1)
    }
    func shared(_ prices: [LegPrice]) -> LegPrice.Source? { FuelPriceResolver.sharedSource(of: prices) }

    @Test func aTripOnOneAverageNamesItOnceForTheTripAndEveryDay() {
        let prices = montana.prices(averages: [rockyMountain3098])
        let average = LegPrice.Source.regional(rockyMountain3098, isStale: false)
        #expect([shared(prices), shared(level(prices, day: 0)), shared(level(prices, day: 1))] == [average, average, average] as [LegPrice.Source?])
        #expect(level(prices, day: 0).count == 2 && level(prices, day: 1).count == 3)
        // The same on his own trip price, whichever legs skipped a price of another grade on the way.
        let typed = montana.prices(stopPrices: [libbyPrice(grade: .diesel)], tripPrice: tripPrice(3098))
        #expect(typed.map(\.skippedForGrade).contains { !$0.isEmpty })
        #expect(shared(typed) == LegPrice.Source.trip(setAt: MontanaTrip.typedAt))
    }

    @Test func aTripWithOneSourcePerDayNamesNoneForTheTripAndOneForEachDay() {
        // His price typed at Whitefish, the night's stop, prices the legs from there on: day 2. Day 1 takes the average.
        let whitefish = StopPrice(stopID: montana.whitefish.id, name: "Whitefish", milli: 3199, grade: nil, setAt: MontanaTrip.typedAt)
        let prices = montana.prices(stopPrices: [whitefish], averages: [rockyMountain3098])
        #expect(milli(prices) == [3098, 3098, 3199, 3199, 3199] as [Int?])
        #expect(shared(prices) == nil)
        #expect(shared(level(prices, day: 0)) == LegPrice.Source.regional(rockyMountain3098, isStale: false))
        #expect(shared(level(prices, day: 1)) == LegPrice.Source.fuelStop(stopID: montana.whitefish.id, name: "Whitefish", setAt: MontanaTrip.typedAt))
    }

    @Test func aDayWithTwoSourcesNamesNone() {
        // Libby's price covers the last two legs of day 2; the leg into Libby is still on the average.
        let prices = montana.prices(stopPrices: [libbyPrice()], averages: [rockyMountain3098])
        #expect(milli(prices) == [3098, 3098, 3098, 3199, 3199] as [Int?])
        #expect([shared(prices), shared(level(prices, day: 1))] == [nil, nil] as [LegPrice.Source?])
        #expect(shared(level(prices, day: 0)) == LegPrice.Source.regional(rockyMountain3098, isStale: false))
    }

    @Test func aSourceIsSharedWhereOneSourceCoversEveryFigureAndAnUnpricedLegHasNone() {
        // DESIGN 6.6, R7-2: "sources are counted among the priced legs": a leg with no price has no fuel figure for a source to cover.
        let none = montana.prices(), pending = montana.prices(isFetching: true)
        #expect([shared(none), shared(pending), shared([])] == [nil, nil, nil] as [LegPrice.Source?])
        let priced = montana.prices(averages: [rockyMountain3098])
        let average = LegPrice.Source.regional(rockyMountain3098, isStale: false)
        for index in priced.indices {
            var some = priced
            some[index] = none[index]
            #expect(shared(some) == average, "leg \(index) unpriced")
        }
        // Two sources among the priced legs: nobody names one.
        var two = priced
        two[0] = LegPrice(priceMilli: 3098, source: .trip(setAt: MontanaTrip.typedAt), skippedForGrade: [])
        #expect(shared(two) == nil)
    }

    @Test func equalSourcesPrintTheSameWordsAndTwoStopsOfOneNameStayDistinct() {
        let stop = LegPrice.Source.fuelStop(stopID: montana.libby.id, name: "Libby", setAt: MontanaTrip.typedAt)
        #expect(stop == .fuelStop(stopID: montana.libby.id, name: "Libby", setAt: MontanaTrip.typedAt))
        #expect(stop != .fuelStop(stopID: montana.libby.id, name: "Libby", setAt: MontanaTrip.week))
        #expect(stop != .fuelStop(stopID: montana.libby.id, name: "Libby Pump", setAt: MontanaTrip.typedAt))
        #expect(LegPrice.Source.trip(setAt: MontanaTrip.typedAt) == .trip(setAt: MontanaTrip.typedAt))
        #expect(LegPrice.Source.trip(setAt: MontanaTrip.typedAt) != .trip(setAt: MontanaTrip.week))
        #expect(LegPrice.Source.trip(setAt: MontanaTrip.typedAt) != stop)
        let sameWords = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: MontanaTrip.week)
        #expect(LegPrice.Source.regional(sameWords, isStale: false) == .regional(rockyMountain3098, isStale: false))
        #expect(Set([LegPrice.Source.regional(sameWords, isStale: false), .regional(rockyMountain3098, isStale: false)]).count == 1)
        let otherWeek = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: MontanaTrip.week.addingTimeInterval(-7 * 86_400))
        let otherArea = RegionalAverage(area: .us, grade: .regular, priceMilli: 3098, week: MontanaTrip.week)
        for other in [otherWeek, otherArea] { #expect(LegPrice.Source.regional(other, isStale: false) != .regional(rockyMountain3098, isStale: false)) }
        // "latest available" is part of the words.
        #expect(LegPrice.Source.regional(sameWords, isStale: true) != .regional(sameWords, isStale: false))
        // Two different stops that print the same words stay distinct: they may price at different figures.
        #expect(LegPrice.Source.fuelStop(stopID: UUID(), name: "Libby", setAt: MontanaTrip.typedAt) != .fuelStop(stopID: UUID(), name: "Libby", setAt: MontanaTrip.typedAt))
    }

    @Test func aTripOnOneAverageIsOneGroupOfAllItsLegs() {
        let groups = FuelPriceResolver.groups(of: montana.prices(averages: [rockyMountain3098]))
        #expect(groups == [SourceLegs(source: .regional(rockyMountain3098, isStale: false), priceMilli: 3098, legs: [1...5])])
        #expect(CostsText.legRanges(groups[0].legs) == "legs 1–5")
    }

    @Test func aTypedStopPriceFromWhitefishMakesTwoGroups() {
        let whitefish = StopPrice(stopID: montana.whitefish.id, name: "Whitefish", milli: 3199, grade: nil, setAt: MontanaTrip.typedAt)
        let groups = FuelPriceResolver.groups(of: montana.prices(stopPrices: [whitefish], averages: [rockyMountain3098]))
        #expect(groups == [SourceLegs(source: .regional(rockyMountain3098, isStale: false), priceMilli: 3098, legs: [1...2]),
                           SourceLegs(source: .fuelStop(stopID: montana.whitefish.id, name: "Whitefish", setAt: MontanaTrip.typedAt), priceMilli: 3199, legs: [3...5])])
        #expect(groups.map { CostsText.legRanges($0.legs) } == ["legs 1–2", "legs 3–5"])
    }

    @Test func aLegWithNoPriceIsInNoGroupAndTheCaptionStillCountsIt() {
        // His price at Logan Pass prices the four legs from there; the first leaves the start place and has none.
        let logan = StopPrice(stopID: montana.logan.id, name: "Logan Pass", milli: 3050, grade: nil, setAt: MontanaTrip.typedAt)
        let inputs = montana.inputs(stopPrices: [logan])
        let prices = inputs.prices
        let groups = FuelPriceResolver.groups(of: prices)
        #expect(groups == [SourceLegs(source: .fuelStop(stopID: montana.logan.id, name: "Logan Pass", setAt: MontanaTrip.typedAt), priceMilli: 3050, legs: [2...5])])
        let priced = groups.flatMap(\.legs).reduce(0) { $0 + $1.count }
        #expect(priced == inputs.summary.legs.filter { $0.fuelCents != nil }.count)
        #expect(CostsText.legsPriced(priced, of: prices.count) == "4 of 5 legs priced")
        // A leg still waiting for its average is in no group either.
        #expect(FuelPriceResolver.groups(of: montana.prices(isFetching: true)).isEmpty)
    }

    @Test func aSourceUsedTwiceKeepsItsPlaceAndBothRanges() {
        func leg(_ source: LegPrice.Source) -> LegPrice { LegPrice(priceMilli: 3098, source: source, skippedForGrade: []) }
        let trip = LegPrice.Source.trip(setAt: MontanaTrip.typedAt), average = LegPrice.Source.regional(rockyMountain3098, isStale: false)
        #expect(FuelPriceResolver.groups(of: [leg(trip), leg(average), leg(trip), leg(trip)])
                == [SourceLegs(source: trip, priceMilli: 3098, legs: [1...1, 3...4]), SourceLegs(source: average, priceMilli: 3098, legs: [2...2])])
    }

    @Test func noVehicleHasNoPrice() {
        let prices = montana.prices(vehicle: nil, stopPrices: [libbyPrice()], tripPrice: tripPrice(3098), averages: [rockyMountain3098])
        #expect(prices == Array(repeating: LegPrice(priceMilli: nil, source: .none, skippedForGrade: []), count: 5))
    }

    @Test func anElectricVehicleHasHisTripPriceOrNothing() {
        // `testEV` keeps the default grade, regular: it is the kind that makes it electricity.
        #expect(testEV.fuelGrade == .regular)
        let kWh = montana.prices(vehicle: testEV, stopPrices: [libbyPrice()], tripPrice: tripPrice(160, grade: .electricity), averages: [rockyMountain3098])
        #expect(milli(kWh) == Array(repeating: 160, count: 5) as [Int?])
        #expect(sources(kWh) == Array(repeating: LegPrice.Source.trip(setAt: MontanaTrip.typedAt), count: 5))
        // A gas price is not an electricity price; no average or fetch stands in for one.
        let skipped = SkippedPrice(origin: .trip, milli: 3098, grade: .regular)
        let gas = montana.prices(vehicle: testEV, tripPrice: tripPrice(3098, grade: .regular), averages: [rockyMountain3098], isFetching: true)
        #expect(gas.allSatisfy { $0.priceMilli == nil && $0.source == LegPrice.Source.none && $0.skippedForGrade == [skipped] })
    }

    @Test func aBadPriceIsPassedOnAndTheArithmeticMakesItUnknown() {
        let inputs = montana.inputs(tripPrice: tripPrice(99_999_999))
        let prices = inputs.prices
        #expect(milli(prices) == Array(repeating: 99_999_999, count: 5) as [Int?])
        let summary = inputs.summary
        #expect(legCents(summary) == Array(repeating: nil, count: 5) as [Int?])
        #expect(summary.totals.fuelCents == nil)
    }
}
