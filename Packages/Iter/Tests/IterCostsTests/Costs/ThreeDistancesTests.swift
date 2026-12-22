import Foundation
import Testing
import IterModel
import IterPlan
import IterCosts

/// R17, the three distances of a stop (web SPEC §5.6 and §5.10: "Prev 105.3 · Day 194.9 · Trip 428.3 mi" on Sandpoint). The web planner's
/// own `dist` of every Montana stop is in `web-check.mjs`; these are its figures, in tenths of a mile.
@Suite struct ThreeDistancesTests {
    let en = Locale(identifier: "en_US")

    func distances(_ trip: MontanaTrip, unit: DistanceUnit = .miles) -> [UUID: ThreeDistances] {
        ThreeDistances.make(layout: trip.layout, legs: trip.summary(tripPrice: tripPrice(3098)).legs, unit: unit)
    }
    func figures(_ d: ThreeDistances?) -> [Int?] { [d?.fromPrevious, d?.today, d?.fromStart] }

    @Test func montanaStopByStop() throws {
        let montana = MontanaTrip()
        let all = distances(montana)
        let expected: [[Int?]] = [[1750, 1750, 1750], [584, 2334, 2334], [896, 896, 3230], [1053, 1949, 4283], [729, 2678, 5012]]
        #expect(montana.stops.map { figures(all[$0.id]) } == expected)
        #expect(all.count == 5)
        // "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls"
        let sandpoint = try #require(all[montana.sandpoint.id])
        #expect(CostsText.threeDistances(sandpoint, locale: en) == "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls")
        let logan = try #require(all[montana.logan.id])
        #expect(CostsText.threeDistances(logan, locale: en) == "175.0 mi from Great Falls · 175.0 mi today · 175.0 mi from Great Falls")
    }

    @Test func inAMetricRegionTheSameStopsAreInTenthsOfAKilometer() throws {
        let montana = MontanaTrip()
        let all = distances(montana, unit: .kilometers)
        // The kilometer leaves are 2816, 940, 1442, 1695 and 1173: each rounded once from its meters, then added.
        let expected: [[Int?]] = [[2816, 2816, 2816], [940, 3756, 3756], [1442, 1442, 5198], [1695, 3137, 6893], [1173, 4310, 8066]]
        #expect(montana.stops.map { figures(all[$0.id]) } == expected)
        let sandpoint = try #require(all[montana.sandpoint.id])
        #expect(CostsText.threeDistances(sandpoint, locale: en) == "169.5 km from Libby · 313.7 km today · 689.3 km from Great Falls")
    }

    @Test func theLastStopOfADaySumsToTheDaysTotal() {
        let montana = MontanaTrip()
        let summary = montana.summary(tripPrice: tripPrice(3098))
        let all = distances(montana)
        #expect(all[montana.whitefish.id]?.today == summary.days[0].tenthsOfMiles)
        #expect(all[montana.stops[4].id]?.today == summary.days[1].tenthsOfMiles)
        #expect(all[montana.stops[4].id]?.fromStart == summary.totals.tenthsOfMiles)
    }

    @Test func aLegWithNoResultIsUnknownFromThereOnForTheTripAndForItsDayOnly() throws {
        // The web planner on Montana with the second leg missing: Whitefish nil·nil·nil, Libby 896·896·nil, Sandpoint 1053·1949·nil.
        let montana = MontanaTrip(unscheduled: [1])
        let all = distances(montana)
        #expect(figures(all[montana.logan.id]) == [1750, 1750, 1750] as [Int?])
        #expect(figures(all[montana.whitefish.id]) == [nil, nil, nil] as [Int?])
        #expect(figures(all[montana.libby.id]) == [896, 896, nil] as [Int?])
        #expect(figures(all[montana.sandpoint.id]) == [1053, 1949, nil] as [Int?])
        let whitefish = try #require(all[montana.whitefish.id])
        #expect(CostsText.threeDistances(whitefish, locale: en) == "– from Logan Pass · – today · – from Great Falls")
    }

    @Test func driveCostsNotMadeYetAreUnknownNotZero() {
        // Only the first two drives have costs: Libby and Sandpoint, whose drives have none, are unknown, not "0.0 mi today".
        let montana = MontanaTrip()
        let legs = Array(montana.summary(tripPrice: tripPrice(3098)).legs.prefix(2))
        let all = ThreeDistances.make(layout: montana.layout, legs: legs, unit: .miles)
        #expect(figures(all[montana.whitefish.id]) == [584, 2334, 2334] as [Int?])
        #expect(figures(all[montana.libby.id]) == [nil, nil, nil] as [Int?])
        #expect(figures(all[montana.sandpoint.id]) == [nil, nil, nil] as [Int?])
    }

    @Test func aDriveMadeTheEveningBeforeIsNotToday() {
        let montana = MontanaTrip(overnight: .waypoint, transfer: .eveningBefore)
        let all = distances(montana)
        // Libby's drive (896) was made on day 1, the evening before: day 2 has not been driven at Libby, and the trip has.
        #expect(figures(all[montana.libby.id]) == [896, 0, 3230] as [Int?])
        #expect(figures(all[montana.sandpoint.id]) == [1053, 1053, 4283] as [Int?])
    }

    @Test func aTripWithNoStartPlaceBeginsAtItsFirstStop() throws {
        let montana = MontanaTrip(startPlace: false)
        #expect(montana.drives.count == 4)
        let all = distances(montana)
        // The first stop has no drive in: nothing before it, nothing driven, and nowhere to measure from.
        let origin = try #require(all[montana.logan.id])
        #expect(origin == ThreeDistances(fromPrevious: nil, today: 0, fromStart: 0, unit: .miles, previousName: nil, startName: nil))
        #expect(CostsText.threeDistances(origin, locale: en) == "0.0 mi today")
        // Its first drive is measured from it: 58.4 mi, all of the day's driving so far and all of the trip's.
        let whitefish = try #require(all[montana.whitefish.id])
        #expect(CostsText.threeDistances(whitefish, locale: en) == "58.4 mi from Logan Pass · 58.4 mi today")
        #expect(figures(all[montana.sandpoint.id]) == [1053, 1949, 2533] as [Int?])
    }
}
