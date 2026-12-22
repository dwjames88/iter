import Foundation
import Testing
import IterModel
@testable import IterPlan

// `DetourEstimate` and `Leg.estimates(splitting:at:)`. Every expected figure was worked independently in Python (python3 -I), from
// the projection's formulas, the detour rule and the split as specified, not from this Swift.

private func point(_ latitude: Double, _ longitude: Double) -> Coordinate { Coordinate(latitude: latitude, longitude: longitude) }

/// A degree of latitude in the projection's plane (6,371,000 m · π / 180).
private let metresPerDegree = 6_371_000.0 * .pi / 180

/// The point `fraction` of the way from `a` to `b`, then `meters` to the left of the drive, built in the segment's own plane, so the
/// projection finds it `meters` off the road and `fraction` of the way along.
private func beside(_ a: Coordinate, _ b: Coordinate, fraction: Double, meters: Double) -> Coordinate {
    let cosLat = cos((a.latitude + b.latitude) / 2 * .pi / 180)
    let x = (b.longitude - a.longitude) * .pi / 180 * cosLat * 6_371_000, y = (b.latitude - a.latitude) * .pi / 180 * 6_371_000
    let length = (x * x + y * y).squareRoot()
    let px = fraction * x - meters * y / length, py = fraction * y + meters * x / length
    return point(a.latitude + py / metresPerDegree, a.longitude + px / (metresPerDegree * cosLat))
}

/// Montana's fourth drive, Libby to Sandpoint, as the cost fixture has it (`CostsPreviewData.montana`, `IterFeatures/Costs/
/// CostsPreviewData.swift:67`): 7,260 s and 169,464 m, routed, with no stored path, so its road is not known.
private let libby = point(48.38829, -115.556), sandpoint = point(48.27659, -116.55325)
private let libbyToSandpoint = Leg(from: libby, to: sandpoint, seconds: 7_260, meters: 169_464, isEstimate: false)
/// The same drive with its road drawn as one straight segment between the stops: invented (the fixture stores no path), so that
/// the road is known and the split reads it.
private let libbyToSandpointRoad = Leg(from: libby, to: sandpoint, seconds: 7_260, meters: 169_464, isEstimate: false,
                                       path: [libby, sandpoint])
/// Libby to Sandpoint as the house estimates it with no route: 4,998.137 s and 97,186.0 m.
private let guessed = Leg.estimate(from: libby, to: sandpoint)

@Suite struct DetourEstimateTests {
    /// Out and back, 2 × 1.3 × c at 70 km/h, rounded half up once: 39c ÷ 17,500.
    @Test func minutesAndMetresFromMetresOffTheRoad() {
        #expect([0, 224, 225, 3_000, 7_999, 8_000].map { DetourEstimate.minutes(crossTrackMeters: $0) } == [0, 0, 1, 7, 18, 18])
        #expect(DetourEstimate.meters(crossTrackMeters: 3_000) == 7_800 && DetourEstimate.meters(crossTrackMeters: 0) == 0)
        #expect(DetourEstimate.minutes(crossTrackMeters: -5) == 0)
    }

    /// The one rounding of the distance off the road: half up, to whole metres.
    @Test func theDistanceOffTheRoadIsRoundedOnceHalfUp() {
        #expect(DetourEstimate.wholeMeters(offTheRoad: 224.49) == 224 && DetourEstimate.wholeMeters(offTheRoad: 224.5) == 225)
        #expect(DetourEstimate.wholeMeters(offTheRoad: 0) == 0 && DetourEstimate.wholeMeters(offTheRoad: .nan) == 0)
    }
}

@Suite struct LegSplitTests {
    /// The total is the measured drive plus exactly 60·m s and 2.6·c m, for c = 0 (the two shares and nothing more, still estimates),
    /// 3,000 m (m = 7) and 8,000 m (m = 18), beside the middle of Libby to Sandpoint on its invented straight road.
    @Test(arguments: [(0, 0), (3_000, 7), (8_000, 18)])
    func theTotalIsTheDrivePlusTheRowsDetour(_ c: Int, _ m: Int) {
        let place = beside(libby, sandpoint, fraction: 0.5, meters: Double(c))
        let (first, second) = Leg.estimates(splitting: libbyToSandpointRoad, at: place)
        #expect(first.seconds + second.seconds == libbyToSandpointRoad.seconds + Double(60 * m))
        #expect(first.meters + second.meters == libbyToSandpointRoad.meters + Double(26 * c) / 10)
        #expect(first.isEstimate && second.isEstimate)
        #expect(first.from == libby && first.to == place && first.path == [libby, place])
        #expect(second.from == place && second.to == sandpoint && second.path == [place, sandpoint])
    }

    /// The café 3 km off the middle of Montana's Libby drive, on its invented straight road: f = 0.5, c = 3,000 m, m = 7. Each half is 3,630 + 210 = 3,840 s and
    /// 84,732 + 3,900 = 88,632 m; 7,680 s and 177,264 m in all.
    @Test func aCafeBesideTheMiddleOfMontanasLibbyDrive() {
        let cafe = beside(libby, sandpoint, fraction: 0.5, meters: 3_000)
        let (first, second) = Leg.estimates(splitting: libbyToSandpointRoad, at: cafe)
        #expect(abs(first.seconds - 3_840) < 1e-6 && abs(second.seconds - 3_840) < 1e-6)
        #expect(abs(first.meters - 88_632) < 1e-6 && abs(second.meters - 88_632) < 1e-6)
        #expect(first.seconds + second.seconds == 7_680 && first.meters + second.meters == 177_264)
    }

    /// The path is an L of two unequal runs: 30 km east, then 10 km north, routed at 3,000 s and 40,000 m. A place 15 km along the
    /// first run and 1 km south of it is f = 0.375 of the way (m = 2), so the first half is 1,125 + 60 = 1,185 s. A straight-line ratio
    /// from the ends would give 0.447 and 1,401 s.
    @Test func onABentRoadTheFirstHalfIsTheShareAlongThePath() {
        let p0 = point(45, -110), p1 = point(45, -109.61845015639237), p2 = point(45.08993216059187, -109.61845015639237)
        let bent = Leg(from: p0, to: p2, seconds: 3_000, meters: 40_000, isEstimate: false, path: [p0, p1, p2])
        let place = point(44.99100678394081, -109.80922507819619)
        let (first, second) = Leg.estimates(splitting: bent, at: place)
        #expect(abs(first.seconds - 1_185) < 1e-6 && abs(second.seconds - 1_935) < 1e-6)
        #expect(abs(first.seconds - 1_401.29) > 100)
        #expect(first.seconds + second.seconds == 3_120)
    }

    /// The rounding is the row's: for every c from 0 to 8,000 m in steps of 37 m, the split adds exactly 60 × the minutes
    /// `DetourEstimate` gives for the rounded distance, and that distance is the one the place was built at.
    @Test func theSplitAddsSixtyTimesTheRowsMinutesForEveryDistance() {
        for c in stride(from: 0, through: 8_000, by: 37) {
            let place = beside(libby, sandpoint, fraction: 0.5, meters: Double(c))
            let projection = PolylineProjection.project(place, onto: [libby, sandpoint])
            #expect(projection.map { DetourEstimate.wholeMeters(offTheRoad: $0.crossTrackMeters) } == c)
            let (first, second) = Leg.estimates(splitting: libbyToSandpointRoad, at: place)
            #expect(first.seconds + second.seconds - libbyToSandpointRoad.seconds == Double(60 * DetourEstimate.minutes(crossTrackMeters: c)))
        }
        // The edge of the rounding: 224.4 m is 224 (0 min), 224.6 m is 225 (1 min).
        let near = Leg.estimates(splitting: libbyToSandpointRoad, at: beside(libby, sandpoint, fraction: 0.5, meters: 224.4))
        let far = Leg.estimates(splitting: libbyToSandpointRoad, at: beside(libby, sandpoint, fraction: 0.5, meters: 224.6))
        #expect(near.first.seconds + near.second.seconds == 7_260 && far.first.seconds + far.second.seconds == 7_320)
    }

    /// A place 2 km before the start, on the line extended: it projects onto the start (f = 0) 2,000 m off (m = 4), so the first half
    /// is the run alone (120 s, 2,600 m) and the second the run plus the whole (3,120 s, 42,600 m).
    @Test func aPlaceBeyondAnEndProjectsOntoThatEnd() {
        let p0 = point(45, -110), p1 = point(45, -109.61845015639237), p2 = point(45.08993216059187, -109.61845015639237)
        let bent = Leg(from: p0, to: p2, seconds: 3_000, meters: 40_000, isEstimate: false, path: [p0, p1, p2])
        let before = point(45, -110 - 2_000 / (metresPerDegree * cos(45 * Double.pi / 180)))
        let (first, second) = Leg.estimates(splitting: bent, at: before)
        #expect(first.seconds == 120 && first.meters == 2_600 && second.seconds == 3_120 && second.meters == 42_600)
    }
}

/// Where the road is not known: the whole plus the straight-line excess, in the proportion of the straight-line pair.
@Suite struct LegSplitOffTheRoadTests {
    /// An estimated drive gives exactly the straight-line pair (a, b), to the last bit: the timeline's own two unrouted drives.
    @Test(arguments: [0.0, 3_000.0, 8_000.0])
    func anEstimatedWholeGivesExactlyThePlainPair(_ meters: Double) {
        let place = beside(libby, sandpoint, fraction: 0.5, meters: meters)
        let (first, second) = Leg.estimates(splitting: guessed, at: place)
        #expect(first == Leg.estimate(from: libby, to: place) && second == Leg.estimate(from: place, to: sandpoint))
    }

    /// A routed drive with no path keeps its 7,260 s and 169,464 m and gains the straight-line excess: 0.028, 17.435 and 116.713 s
    /// at 0, 3,000 and 8,000 m off its middle (0.542, 339.015 and 2,269.425 m), shared as a is to b. To 1e-6: one unit in the last
    /// place passes, a formula error does not.
    @Test(arguments: [(0.0, 0.027_882_956, 0.542_168_598), (3_000.0, 17.435_054_046, 339.014_939_774),
                      (8_000.0, 116.713_302_498, 2_269.425_326_351)])
    func aRoutedWholeWithNoPathKeepsItsTimeAndAddsTheExcess(_ meters: Double, _ excessSeconds: Double, _ excessMeters: Double) {
        let place = beside(libby, sandpoint, fraction: 0.5, meters: meters)
        let (first, second) = Leg.estimates(splitting: libbyToSandpoint, at: place)
        let a = Leg.estimate(from: libby, to: place), b = Leg.estimate(from: place, to: sandpoint)
        #expect(abs(first.seconds + second.seconds - (7_260 + excessSeconds)) < 1e-6)
        #expect(abs(first.meters + second.meters - (169_464 + excessMeters)) < 1e-6)
        #expect(abs(first.seconds / second.seconds - a.seconds / b.seconds) < 1e-12)
        #expect(first.isEstimate && second.isEstimate && first.path == [libby, place] && second.path == [place, sandpoint])
    }

    /// A place on the straight line of an estimated drive adds only what the two straight lines add, 0.028 s here (0.027882956 s):
    /// under half a minute, so it reads "On the way".
    @Test func aPlaceOnTheLineOfAnEstimatedDriveAddsNothingYouWouldSee() {
        let place = beside(libby, sandpoint, fraction: 0.5, meters: 0)
        let (first, second) = Leg.estimates(splitting: guessed, at: place)
        let added = first.seconds + second.seconds - guessed.seconds
        #expect(abs(added - 0.027_882_956) < 1e-6)
    }

    /// A place 8 km off the middle of the estimated drive: a = 2,556.003 s and b = 2,558.847 s against 4,998.137 s, so the split
    /// adds 116.713 s, 1.945 min, which reads "about 2 min more". The road's rule would have said 18.
    @Test func aPlaceEightKilometresOffAnEstimatedDriveAddsItsExcess() {
        let place = beside(libby, sandpoint, fraction: 0.5, meters: 8_000)
        let (first, second) = Leg.estimates(splitting: guessed, at: place)
        #expect(abs(first.seconds - 2_556.003_213_433) < 1e-6 && abs(second.seconds - 2_558.847_167_371) < 1e-6)
        #expect(abs(first.seconds + second.seconds - guessed.seconds - 116.713_302_498) < 1e-6)
        #expect(abs(guessed.seconds - 4_998.137_078_306) < 1e-6)
    }

    /// A drive of no length (Libby to Libby, 60 s, routed with no path, and again with a path of no length) via the café 3 km
    /// away: the straight-line excess is the whole way out and back, 2 × 2,506.442 s, so each half is 30 + 2,506.442 s.
    @Test func aDriveOfNoLengthGainsTheWayOutAndBack() {
        let cafe = beside(libby, sandpoint, fraction: 0.5, meters: 3_000)
        for still in [Leg(from: libby, to: libby, seconds: 60, meters: 0, isEstimate: false),
                      Leg(from: libby, to: libby, seconds: 60, meters: 0, isEstimate: false, path: [libby, libby])] {
            let (first, second) = Leg.estimates(splitting: still, at: cafe)
            #expect(abs(first.seconds - 2_536.442_239_938) < 1e-6 && abs(second.seconds - 2_536.442_239_938) < 1e-6)
            #expect(abs(first.meters - 48_736.376_887_685) < 1e-6 && abs(second.meters - 48_736.376_887_685) < 1e-6)
        }
    }
}
