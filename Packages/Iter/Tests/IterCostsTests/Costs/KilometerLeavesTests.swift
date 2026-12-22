import Testing
import IterCosts

/// DESIGN 6.1: inside a trip a metric region shows tenths of a kilometer. Each leg's tenths are its meters / 100 rounded half up once (RP21);
/// days and the trip add the rounded legs; a leg with no result is unknown, and so is every sum over it. Fuel is still worked from the miles.
@Suite struct KilometerLeavesTests {
    func leaf(_ meters: Int) -> Int? { oneLeg(meters: meters).tenthsOfKilometers }

    @Test func aLegIsItsMetersOverOneHundredRoundedHalfUpOnce() {
        for (meters, tenths) in [(0, 0), (49, 0), (50, 1), (99, 1), (100, 1), (149, 1), (150, 2), (281_635, 2816), (93_986, 940), (144_197, 1442),
                                 (169_464, 1695), (117_321, 1173), (1_000_000_000, 10_000_000)] {
            #expect(leaf(meters) == tenths, "\(meters) m")
        }
    }

    @Test func daysAndTheTripAddTheRoundedLegs() {
        let meters = [281_635, 93_986, 144_197, 169_464, 117_321]
        let legs = meters.enumerated().map { CostLeg(dayIndex: $0.offset < 2 ? 0 : 1, distanceMeters: $0.element) }
        let summary = compute(legs, dayCount: 2)
        #expect(summary.legs.map(\.tenthsOfKilometers) == [2816, 940, 1442, 1695, 1173] as [Int?])
        #expect(summary.days.map(\.tenthsOfKilometers) == [3756, 4310] as [Int?])
        #expect(summary.totals.tenthsOfKilometers == 8066)
        // The sum of the rounded legs, not the rounded sum: the exact total is 806.603 km, and both give 806.6.
        #expect(summary.totals.tenthsOfKilometers == summary.legs.compactMap(\.tenthsOfKilometers).reduce(0, +))
        // The miles beside them are untouched.
        #expect(summary.totals.tenthsOfMiles == 5012 && summary.days.map(\.tenthsOfMiles) == [2334, 2678] as [Int?])
    }

    @Test func aLegWithNoResultMakesItsDayAndTheTripUnknown() {
        let legs = [CostLeg(dayIndex: 0, distanceMeters: 281_635), CostLeg(dayIndex: 0, distanceMeters: 93_986, hasResult: false),
                    CostLeg(dayIndex: 1, distanceMeters: 144_197), CostLeg(dayIndex: 1, distanceMeters: -5)]
        let summary = compute(legs, dayCount: 2)
        #expect(summary.legs.map(\.tenthsOfKilometers) == [2816, nil, 1442, nil] as [Int?])
        #expect(summary.days.map(\.tenthsOfKilometers) == [nil, nil] as [Int?] && summary.totals.tenthsOfKilometers == nil)
        // No legs at all: a day of no driving is 0 km, as it is 0 mi.
        #expect(compute([], dayCount: 2).days.map(\.tenthsOfKilometers) == [0, 0] as [Int?])
    }

    @Test func aDayIsTheSumOfItsRoundedLegsNotTheRoundedSumOfItsMeters() {
        // Two legs of 50 m are 0.1 km each as shown, so 0.2 km together; the rounded sum of their meters, 100 m, would be 0.1 km (RP21: days add the legs as shown).
        let two = compute([CostLeg(dayIndex: 0, distanceMeters: 50), CostLeg(dayIndex: 0, distanceMeters: 50)])
        #expect(two.legs.map(\.tenthsOfKilometers) == [1, 1] as [Int?])
        #expect(two.days[0].tenthsOfKilometers == 2 && two.totals.tenthsOfKilometers == 2)
        // Three of 149 m: 1 + 1 + 1 = 3, where 447 m would round to 4.
        #expect(compute((0..<3).map { _ in CostLeg(dayIndex: 0, distanceMeters: 149) }).days[0].tenthsOfKilometers == 3)
        // The trip adds its days: two days of one 50 m leg each are 0.2 km, not the 0.1 km of 100 m.
        let split = compute([CostLeg(dayIndex: 0, distanceMeters: 50), CostLeg(dayIndex: 1, distanceMeters: 50)], dayCount: 2)
        #expect(split.days.map(\.tenthsOfKilometers) == [1, 1] as [Int?] && split.totals.tenthsOfKilometers == 2)
    }
}
