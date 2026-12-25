import Foundation
import Testing
import IterModel
import IterPlan
@testable import IterTripAI

// Tiles, coverage, the request budget and MapKit's radius. Figures worked in Python.

@Suite struct AlongCorridorTiles {
    /// A 300 km drive gives 8 tiles: Δ = 40 km, centres at 20, 60, …, 300 km, half-side r = w + Δ/2 = 28 km.
    @Test func a300KilometreDriveGivesEightTilesOf56Kilometres() {
        let plan = Corridor.plan(northLine(meters: 300_000), groups: 1)
        #expect(plan.tiles.map(\.alongMeters) == [20_000, 60_000, 100_000, 140_000, 180_000, 220_000, 260_000, 300_000])
        #expect(plan.spacingMeters == 40_000 && plan.halfSideMeters == 28_000 && plan.halfWidthMeters == 8_000)
        #expect(plan.requestCount == 8 && plan.limit == .none && plan.coveredMeters == 300_000)
        // 2r·1.01 / 111,194.93 m = 0.508656300307634°; the longitude span widens by 1/cos φ at the tile's centre.
        let first = plan.tiles[0]
        #expect(abs(first.region.latitudeDelta - 0.508656300307634) < 1e-12)
        #expect(abs(first.region.longitudeDelta - 0.508656300307634 / cos(first.center.latitude * .pi / 180)) < 1e-12)
        #expect(abs(first.center.latitude - (45 + 20_000 / mpd)) < 1e-9 && first.center.longitude == -110)
    }

    /// The coverage rule r = w + Δ/2: a place 7.9 km behind the start of the line is within w of it (its nearest point is the start)
    /// and 27.9 km from the first centre, so a tile of half-side Δ/2 = 20 km would miss it.
    @Test func theFirstTileHoldsAPlaceBehindTheStart() throws {
        let line = northLine(meters: 300_000)
        let behind = c(45 - 7_900 / mpd, -110)
        #expect(try #require(AlongFacts.make(candidate("Behind", behind), route: line)).crossTrackMeters == 7_900)
        let plan = Corridor.plan(line, groups: 1)
        #expect(plan.tiles[0].region.contains(behind))
        #expect(plan.tiles.dropFirst().allSatisfy { !$0.region.contains(behind) })
    }

    /// The covering property on a zig-zag line (four turns, 203 km): 315 points at 0, ±4 and ±7.9 km either side of each drive, at
    /// every twentieth of it, are each inside some tile (the Python check finds 0 misses with the same grid).
    @Test func everyPointWithinTheHalfWidthOfAZigZagIsInATile() {
        let path = [c(45, -110), c(45.5, -109.5), c(46, -110), c(46.5, -109.5)]
        let line = RouteLine(legs: zip(path, path.dropFirst()).map { routeLeg($0.0, $0.1) })
        let plan = Corridor.plan(line, groups: 1)
        #expect(line.lengthMeters == 203_384 && plan.tiles.count == 6)
        var misses = 0, points = 0
        for (a, b) in zip(path, path.dropFirst()) {
            for k in 0...20 {
                for side in [-7_900.0, -4_000, 0, 4_000, 7_900] {
                    let point = offset(from: a, to: b, fraction: Double(k) / 20, meters: side)
                    points += 1
                    if !plan.tiles.contains(where: { $0.region.contains(point) }) { misses += 1 }
                }
            }
        }
        #expect(points == 315 && misses == 0)
    }

    /// A short drive is one tile at its end, which holds all of it.
    @Test func aShortDriveIsOneTile() {
        let plan = Corridor.plan(northLine(meters: 5_000), groups: 2)
        #expect(plan.tiles.map(\.alongMeters) == [5_000] && plan.requestCount == 2 && plan.openSourceTileIndexes == [0])
    }

    @Test func anEmptyLineOrNoGroupsSearchesNothing() {
        #expect(Corridor.plan(RouteLine(legs: []), groups: 3).tiles.isEmpty)
        #expect(Corridor.plan(northLine(meters: 300_000), groups: 0).tiles.isEmpty)
        #expect(Corridor.plan(northLine(meters: 300_000), groups: 0).requestCount == 0)
    }
}

@Suite struct AlongCorridorBudget {
    /// n·g = 48 > 36: n is cut to ⌊36/6⌋ = 6 and Δ widened to ⌈300 km / 6⌉ = 50 km, so r = 33 km and exactly 36 requests.
    @Test func sixGroupsOn300KilometresWidenTheTiles() {
        let plan = Corridor.plan(northLine(meters: 300_000), groups: 6)
        #expect(plan.tiles.map(\.alongMeters) == [25_000, 75_000, 125_000, 175_000, 225_000, 275_000])
        #expect(plan.spacingMeters == 50_000 && plan.halfSideMeters == 33_000 && plan.requestCount == 36)
    }

    /// Δ = ⌈L·g/36⌉ would give 40 requests for 1,000 km and five groups (Δ = 138,889 m, n = 8). The cap per group, ⌊36/5⌋ = 7,
    /// gives Δ = ⌈1,000,000 / 7⌉ = 142,858 m and 35 requests.
    @Test func fiveGroupsOn1000KilometresStayUnderTheCap() {
        let plan = Corridor.plan(northLine(meters: 1_000_000), groups: 5)
        #expect(plan.tiles.count == 7 && plan.spacingMeters == 142_858 && plan.halfSideMeters == 79_429 && plan.requestCount == 35)
        #expect(plan.tiles.map(\.alongMeters) == [71_429, 214_287, 357_145, 500_003, 642_861, 785_719, 928_577])
    }

    /// The 36-request cap holds for every group count and every length from 1 km to 3,000 km in steps of 61 km.
    @Test func noRunAsksAppleMoreThan36Times() {
        for groups in 1...8 {
            for length in stride(from: 1_000, through: 3_000_000, by: 61_000) {
                let plan = Corridor.plan(northLine(meters: Double(length)), groups: groups)
                #expect(plan.requestCount <= Corridor.requestCap && plan.requestCount == plan.tiles.count * groups)
                #expect(plan.limit == .none && plan.coveredMeters == plan.lengthMeters)
            }
        }
    }

    /// MapKit's radius under r: tiles of half-side 20 km, Δ = 2(20 − 8) = 24 km, and 36 requests over three groups reach 12 tiles,
    /// the first 288 km of 1,000: "Searched about the first 179 mi".
    @Test func aSmallMapKitRadiusSearchesOnlyTheFirstPart() throws {
        let plan = Corridor.plan(northLine(meters: 1_000_000), groups: 3, maxRadiusMeters: 20_000)
        #expect(plan.halfSideMeters == 20_000 && plan.spacingMeters == 24_000 && plan.tiles.count == 12 && plan.requestCount == 36)
        #expect(plan.limit == .partial && plan.coveredMeters == 288_000)
        // A proportion, so whole units, half up: 288,000 m is 178.95 mi, "about the first 179 mi", and 288 km.
        let covered = try #require(plan.coveredWhole)
        #expect(covered.miles == 179 && covered.kilometers == 288)
    }

    @Test func aLargeEnoughRadiusChangesNothingAndOneUnderTheHalfWidthSearchesNothing() {
        #expect(Corridor.plan(northLine(meters: 300_000), groups: 2, maxRadiusMeters: 28_000) == Corridor.plan(northLine(meters: 300_000), groups: 2))
        let tooSmall = Corridor.plan(northLine(meters: 300_000), groups: 2, maxRadiusMeters: 8_000)
        #expect(tooSmall.tiles.isEmpty && tooSmall.limit == .radiusTooSmall)
    }

    /// Find's open sources run on at most 4 tiles, ⌊(k + ½)·n/4⌋, without repeats.
    @Test func theOpenSourcesRunOnFourSpreadTiles() {
        #expect(Corridor.plan(northLine(meters: 300_000), groups: 1).openSourceTileIndexes == [1, 3, 5, 7])
        #expect(Corridor.plan(northLine(meters: 70_000), groups: 1).openSourceTileIndexes == [0, 1])
        #expect(Corridor.plan(northLine(meters: 110_000), groups: 1).openSourceTileIndexes == [0, 1, 2])
    }
}
