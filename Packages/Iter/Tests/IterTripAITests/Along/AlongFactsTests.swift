import Foundation
import Testing
import IterModel
import IterPlan
@testable import IterTripAI

// Where a place lies and what adding it adds. A drive along 47° N from 112° W to 111° W (76 km); places due north of its middle.

private let west = c(47, -112), middle = c(47, -111.5), east = c(47, -111), further = c(47, -110)
private func north(_ meters: Double) -> Coordinate { c(47 + meters / mpd, -111.5) }

@Suite struct AlongFactsProjection {
    /// c = 3,000 m: kept, half way along (37,917 m of 75,835), estimated at 39·3000/17500 = 6.69 → "about 7 min more".
    @Test func aPlaceThreeKilometresOffTheMiddleOfADrive() throws {
        let line = RouteLine(legs: [routeLeg(west, east, from: "Choteau", to: "Augusta")])
        let facts = try #require(AlongFacts.make(candidate("Cafe", north(3_000)), route: line))
        #expect(facts.crossTrackMeters == 3_000 && facts.alongMeters == 37_917 && facts.legIndex == 0)
        #expect(abs(facts.legFraction - 0.5) < 1e-12)
        #expect(facts.fromName == "Choteau" && facts.toName == "Augusta" && facts.legKey == line.legs[0].key)
        #expect(facts.estimate == Detour(basis: .estimated, minutes: 7))
    }

    /// The 8,000 m bound: 7,999 m is along the route, 8,001 m is not.
    @Test func theHalfWidthKeeps7999AndDrops8001() {
        let line = RouteLine(legs: [routeLeg(west, east)])
        #expect(AlongFacts.make(candidate("In", north(7_999)), route: line)?.crossTrackMeters == 7_999)
        #expect(AlongFacts.make(candidate("Out", north(8_001)), route: line) == nil)
    }

    /// Nearest drive wins; within 1 m of the nearest, the earlier drive in trip order. Near the shared end B: 0.50 m closer to the
    /// second drive stays with the first; 2.0 m closer goes to the second (worked in Python: 1,000.50 / 1,000.00 and 1,002.00 / 1,000.00).
    @Test func aTieWithinOneMetreGoesToTheEarlierDrive() throws {
        let line = RouteLine(legs: [routeLeg(west, east, from: "W", to: "E"), routeLeg(east, further, from: "E", to: "F")])
        let cosLat = cos(47 * Double.pi / 180)
        let halfMetre = c(47 + 1_000 / mpd, -111 + 31.627 / (mpd * cosLat))
        let twoMetres = c(47 + 1_000 / mpd, -111 + 63.28 / (mpd * cosLat))
        #expect(try #require(AlongFacts.make(candidate("Near", halfMetre), route: line)).legIndex == 0)
        let second = try #require(AlongFacts.make(candidate("Past", twoMetres), route: line))
        #expect(second.legIndex == 1 && second.crossTrackMeters == 1_000 && second.fromName == "E")
        // Its along value counts the whole first drive: 75,835 m plus 63 m.
        #expect(second.alongMeters == Int(line.legs[0].lengthMeters.rounded()) + 63)
    }

    @Test func aLineWithNoDrivesPlacesNothing() {
        #expect(AlongFacts.make(candidate("Cafe", middle), route: RouteLine(legs: [])) == nil)
    }
}

@Suite struct AlongDetours {
    /// A row's estimate is what the split adds. On a routed drive with its road, the house's detour rule for the distance off it:
    /// 30 and 224 m are "On the way" (224 m is 0.4992 min, 225 m is 0.5014), 225 m is 1 min, 3,000 m is 7, 7,999 m is 18. On the
    /// same line as a straight-line estimate the road is not known, so it is the straight-line excess: 3,000 m adds 14.594 s, "On
    /// the way"; 7,999 m adds 108.275 s, 1.805 min, "about 2 min more" (worked in Python).
    @Test func theRowsEstimateIsWhatTheSplitAdds() throws {
        let routed = RouteLine(legs: [routeLeg(west, east)])
        let guessed = RouteLine(legs: [routeLeg(west, east, estimate: true)])
        for (meters, minutes) in [(30.0, 0), (224, 0), (225, 1), (3_000, 7), (7_999, 18)] {
            let facts = try #require(AlongFacts.make(candidate("P", north(meters)), route: routed))
            #expect(facts.estimate == Detour(basis: .estimated, minutes: minutes), "routed, \(meters) m")
        }
        for (meters, minutes) in [(3_000.0, 0), (7_999, 2)] {
            let facts = try #require(AlongFacts.make(candidate("P", north(meters)), route: guessed))
            #expect(facts.estimate == Detour(basis: .estimated, minutes: minutes), "estimated, \(meters) m")
        }
        #expect(try #require(AlongFacts.make(candidate("P", north(30)), route: routed)).estimate.isOnTheWay)
    }

    /// A routed row's figure, built so the subtraction must use the rounded legs: A→B 105.26 mi (169,400 m) in 111.6 min,
    /// A→X 48.24 mi (77,635 m) in 51.4 min, X→B 61.04 mi (98,234 m) in 70.4 min. Shown: 48.2 + 61.0 − 105.3 = 3.9 mi and
    /// 51 + 70 − 112 = 9 min. Unrounded it would be 4.0 mi (6,469 m) and 10 min (612 s).
    @Test func theRoutedDetourSubtractsTheShownLegs() throws {
        let a = c(48.0, -112.0), b = c(48.0, -110.0)
        let baseline = routeLeg(a, b, seconds: 6_696, meters: 169_400)
        #expect(baseline.tenths == Tenths(miles: 1_053, kilometers: 1_694) && baseline.shownMinutes == 112)
        let detour = try #require(DetourMath.routed(toCandidate: Route(seconds: 3_084, meters: 77_635),
                                                    fromCandidate: Route(seconds: 4_224, meters: 98_234), baseline: baseline))
        #expect(detour.basis == .routed && detour.minutes == 9)
        #expect(detour.tenths == Tenths(miles: 39, kilometers: 64))
    }

    /// The second vector: 50.0 + 55.0 − 105.3 = −0.3 mi and 50 + 61 − 112 = −1 min: "On the way".
    @Test func aShorterRoutedDetourIsOnTheWay() throws {
        let baseline = routeLeg(c(48, -112), c(48, -110), seconds: 6_720, meters: 169_464)
        let detour = try #require(DetourMath.routed(toCandidate: Route(seconds: 3_000, meters: 80_467),
                                                    fromCandidate: Route(seconds: 3_660, meters: 88_514), baseline: baseline))
        #expect(detour.minutes == -1 && detour.isOnTheWay && detour.shownMinutes == 0)
        #expect(detour.tenths?.miles == -3)
    }

    /// An estimate anywhere keeps the house estimate: no routed detour.
    @Test func anEstimateOnEitherSideHasNoRoutedDetour() {
        let routed = routeLeg(c(48, -112), c(48, -110), seconds: 6_720, meters: 169_464)
        let guessed = routeLeg(c(48, -112), c(48, -110), seconds: 6_720, meters: 169_464, estimate: true)
        let out = Route(seconds: 3_000, meters: 80_467), back = Route(seconds: 3_660, meters: 88_514)
        #expect(DetourMath.routed(toCandidate: out, fromCandidate: back, baseline: guessed) == nil)
        #expect(DetourMath.routed(toCandidate: Route(seconds: 3_000, meters: 80_467, isEstimate: true), fromCandidate: back, baseline: routed) == nil)
        #expect(DetourMath.routed(toCandidate: out, fromCandidate: Route(seconds: 3_660, meters: 88_514, isEstimate: true), baseline: routed) == nil)
    }
}
