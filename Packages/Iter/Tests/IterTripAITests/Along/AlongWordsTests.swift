import Foundation
import Testing
import IterCosts
@testable import IterTripAI

// Every word of the corridor search, shown and spoken, word for word (en_US).

private let us = Locale(identifier: "en_US")

@Suite struct AlongWordsRows {
    /// "9 min more · 3.9 mi more" routed (never "about"), "about 7 min more" estimated with no distance, "On the way"; never
    /// "0 min". DESIGN 2.3's "about 7 min more · 3.4 mi" is a known slip: a routed figure never says "about".
    @Test func theFigureLine() {
        let routed = Detour(basis: .routed, minutes: 9, tenths: Tenths(miles: 39, kilometers: 64))
        #expect(AlongWords.figureLine(routed, unit: .miles, locale: us) == "9\u{00A0}min more · 3.9 mi more")
        #expect(AlongWords.figureLine(routed, unit: .kilometers, locale: us) == "9\u{00A0}min more · 6.4 km more")
        #expect(AlongWords.figureLineSpoken(routed, unit: .miles) == "9 minutes more, 3.9 miles more")
        let estimated = Detour(basis: .estimated, minutes: 7)
        #expect(AlongWords.figureLine(estimated, unit: .miles, locale: us) == "about 7\u{00A0}min more")
        #expect(AlongWords.figureLineSpoken(estimated, unit: .miles) == "about 7 minutes more")
        #expect(AlongWords.figureLine(Detour(basis: .estimated, minutes: 0), unit: .miles, locale: us) == "On the way")
        #expect(AlongWords.figureLine(Detour(basis: .routed, minutes: -1, tenths: Tenths(miles: -3, kilometers: -5)), unit: .miles, locale: us)
                == "On the way")
        // A routed detour whose distance does not grow shows its minutes alone; one over an hour is hours and minutes.
        #expect(AlongWords.figureLine(Detour(basis: .routed, minutes: 4, tenths: Tenths(miles: -2, kilometers: -3)), unit: .miles, locale: us)
                == "4\u{00A0}min more")
        #expect(AlongWords.figureLine(Detour(basis: .routed, minutes: 65, tenths: Tenths(miles: 412, kilometers: 663)), unit: .miles, locale: us)
                == "1\u{00A0}h 5\u{00A0}min more · 41.2 mi more")
        #expect(AlongWords.figureLineSpoken(Detour(basis: .estimated, minutes: 1), unit: .miles) == "about 1 minute more")
        #expect(AlongWords.figureLineSpoken(Detour(basis: .routed, minutes: 120, tenths: nil), unit: .miles) == "2 hours more")
    }

    @Test func theThirdLineTheChipAndTheSorts() {
        #expect(AlongWords.betweenLine(kind: .fuel, from: "Libby", to: "Sandpoint") == "Fuel · between Libby and Sandpoint")
        #expect(AlongWords.betweenLineSpoken(kind: .fuel, from: "Libby", to: "Sandpoint") == "Fuel, between Libby and Sandpoint")
        #expect(AlongWords.betweenLine(kind: .sights, from: "Great Falls", to: "Augusta") == "Sight · between Great Falls and Augusta")
        #expect(AlongWords.betweenLine(kind: nil, from: "Libby", to: "Sandpoint") == "Between Libby and Sandpoint")
        #expect(AlongWords.area(dayIndex: 1) == "Along Day 2's route" && AlongWords.area(dayIndex: nil) == "Along the trip's route")
        #expect(AlongKind.allCases.map(AlongWords.chip)
                == ["Fuel", "Food", "Lodging", "Sights", "Viewpoints", "Parks", "Rest Areas", "EV Chargers", "Photo Spots"])
        #expect(AlongWords.betweenLine(kind: .evChargers, from: "Libby", to: "Sandpoint") == "EV Charger · between Libby and Sandpoint")
        #expect(AlongOrder.allCases.map(AlongWords.order) == ["Least Detour", "Route Order", "Best Light"])
        #expect(AlongOrder.defaultOrder == .leastDetour)
    }

    /// The straight line from the route belongs to the place card, labelled, as a distance outside a trip (one decimal under
    /// 10, whole above): 3,380 m is 2.1 mi and 3.4 km; 19,312 m is 12 mi and 19 km.
    @Test func theStraightLineFromTheRoute() {
        #expect(AlongWords.straightLineFromRoute == "Straight line from the route")
        #expect(AlongWords.straightLine(meters: 3_380, unit: .miles, locale: us) == "2.1 mi")
        #expect(AlongWords.straightLine(meters: 3_380, unit: .kilometers, locale: us) == "3.4 km")
        #expect(AlongWords.straightLine(meters: 19_312, unit: .miles, locale: us) == "12 mi")
        #expect(AlongWords.straightLine(meters: 19_312, unit: .kilometers, locale: us) == "19 km")
        #expect(AlongWords.straightLineSpoken(meters: 3_380, unit: .miles) == "2.1 miles, straight line from the route")
        // Beyond a million kilometres the cost core calls a distance unknown: shown "–", said "no data", the one word for it.
        #expect(AlongWords.straightLine(meters: 2_000_000_000, unit: .miles, locale: us) == "–")
        #expect(AlongWords.straightLineSpoken(meters: 2_000_000_000, unit: .miles) == "no data, straight line from the route")
    }
}

@Suite struct AlongWordsFoot {
    @Test func theFootLines() {
        #expect(AlongWords.searched(areas: 8, dayIndex: 1, sources: ["Apple Maps"]) == "Searched 8 areas along Day 2's route · Apple Maps")
        #expect(AlongWords.searched(areas: 1, dayIndex: nil, sources: []) == "Searched 1 area along the trip's route")
        #expect(AlongWords.searchedSpoken(areas: 8, dayIndex: 1, sources: ["Apple Maps"]) == "Searched 8 areas along Day 2's route, Apple Maps")
        #expect(AlongWords.searchedSpoken(areas: 1, dayIndex: nil, sources: []) == "Searched 1 area along the trip's route")
        #expect(AlongWords.searchedOpenSources(areas: 4, sources: 5) == "Searched 4 areas with 5 sources")
        #expect(AlongWords.showing(8, of: 23) == "Showing 8 of 23")
        #expect(AlongWords.alreadyInTrip(1) == "1 already in this trip")
        #expect(AlongWords.noRatings == "No ratings, hours or prices here; Apple's place card has them")
    }

    /// A partial search, an estimate: whole units and "about", "Searched about the first 179 mi".
    @Test func aPartialSearchSaysHowFarItReached() {
        let covered = WholeUnits(miles: 179, kilometers: 288)
        #expect(AlongWords.searchedFirst(covered, unit: .miles, dayIndex: 1, locale: us) == "Searched about the first 179 mi of Day 2's route")
        #expect(AlongWords.searchedFirst(covered, unit: .kilometers, dayIndex: nil, locale: us) == "Searched about the first 288 km of the trip's route")
        #expect(AlongWords.searchedFirstSpoken(covered, unit: .miles, dayIndex: 1) == "Searched about the first 179 miles of Day 2's route")
        #expect(AlongWords.searchedFirst(WholeUnits(miles: 1_412, kilometers: 2_272), unit: .miles, dayIndex: 1, locale: us)
                == "Searched about the first 1,412 mi of Day 2's route")
        #expect(AlongWords.searchedFirst(WholeUnits(miles: nil, kilometers: nil), unit: .miles, dayIndex: 1, locale: us) == nil)
    }

    /// When some or every drive searched is a straight-line estimate.
    /// A distance in words has one form, the cost core's `CostsText.distanceSpoken`: the detour's distance, the straight line from
    /// the route and a partial search say 1,050 miles exactly as the core does, grouped as the screen shows it, as the cost screens'
    /// `CostsWords.spokenDistance` does in IterFeaturesTests (this target cannot see that module). 1,690,000 m is 1,050.1 mi, whole
    /// 1,050; 10,503 tenths is 1,050.3 mi (worked in Python, check/spoken_distance.py).
    @Test func everySpokenDistanceIsTheCostCoresOne() {
        let core = CostsText.distanceSpoken(whole: 1_050, unit: .miles)
        #expect(core == "1,050 miles")
        #expect(AlongWords.searchedFirstSpoken(WholeUnits(miles: 1_050, kilometers: 1_690), unit: .miles, dayIndex: 1)
                == "Searched about the first \(core) of Day 2's route")
        #expect(AlongWords.straightLineSpoken(meters: 1_690_000, unit: .miles) == "\(core), straight line from the route")
        let detour = Detour(basis: .routed, minutes: 20, tenths: Tenths(miles: 10_503, kilometers: 16_903))
        #expect(AlongWords.figureLineSpoken(detour, unit: .miles)
                == "20 minutes more, \(CostsText.distanceSpoken(tenths: 10_503, unit: .miles)) more")
        #expect(AlongWords.figureLineSpoken(detour, unit: .miles) == "20 minutes more, 1,050.3 miles more")
        #expect(AlongWords.straightLineSpoken(meters: 3_380, unit: .miles)
                == "\(CostsText.distanceSpoken(tenths: 21, unit: .miles)), straight line from the route")
    }

    @Test func theEstimateLine() {
        #expect(AlongWords.estimateFoot(dayIndex: 1, allEstimated: true)
                == "Day 2's drive is a straight-line estimate, so places along the real road may be missed and every detour is rough.")
        #expect(AlongWords.estimateFoot(dayIndex: nil, allEstimated: true)
                == "The trip's drive is a straight-line estimate, so places along the real road may be missed and every detour is rough.")
        #expect(AlongWords.estimateFoot(dayIndex: 1, allEstimated: false)
                == "Part of Day 2's drive is a straight-line estimate, so places along the real road may be missed there and detours on it are rough.")
    }
}
