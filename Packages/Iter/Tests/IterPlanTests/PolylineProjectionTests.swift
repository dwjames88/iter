import Testing
import IterModel
@testable import IterPlan

// The projection moved out of `OfflineETA` into `PolylineProjection.project`, unchanged. The pinned figures were computed outside
// Swift (a Python port of the loop as it stood in OfflineETA.swift, lines 37 to 60), so a projection that
// is "cleaned up" (one frame for the whole path, `<=` for `<`) fails here even though it would pass most of OfflineETATests.

private func c(_ lat: Double, _ lon: Double = -110) -> Coordinate { Coordinate(latitude: lat, longitude: lon) }

/// OfflineETATests' line: 22 km due north in two segments, planned at 20 minutes and 20 km.
private let routeLeg = Leg(from: c(40), to: c(40.2), seconds: 1200, meters: 20_000, isEstimate: false, path: [c(40), c(40.1), c(40.2)])

@Suite struct PolylineProjectionTests {
    /// The parity proof: on every position OfflineETATests uses, `OfflineETA` and `PolylineProjection` give the same
    /// cross-track distance and the same fraction remaining, and `OfflineETA` is nil exactly where the 2 km cap or a degenerate
    /// path says so.
    @Test func offlineETAAndThePolylineProjectionAgreeOnEveryExistingVector() throws {
        let positions = [c(40), c(40.1), c(40.2), c(39.999), c(40.2005), c(40.05, -109.995), c(40.05, -109.9)]
        for position in positions {
            let projection = try #require(PolylineProjection.project(position, onto: routeLeg.path))
            let fraction = min(1, max(0, projection.remainingMeters / projection.lengthMeters))
            if let estimate = OfflineETA.estimate(from: position, along: routeLeg) {
                #expect(estimate.crossTrackMeters == projection.crossTrackMeters)
                #expect(estimate.fractionRemaining == fraction)
            } else {
                #expect(projection.crossTrackMeters > OfflineETA.maxCrossTrackMeters)
            }
        }
        for degenerate in [[c(40)], [], [c(40), c(40)]] {
            #expect(PolylineProjection.project(c(40), onto: degenerate) == nil)
            var leg = routeLeg
            leg.path = degenerate
            #expect(OfflineETA.estimate(from: c(40), along: leg) == nil)
        }
    }

    /// The figures the old loop gave, computed in Python: 425.5892488596381 m and 0.7500000000000178 (each segment in its own
    /// frame). One frame for the whole path would move the cross-track by about 0.3 m.
    @Test func theOldFiguresArePinnedToTheMetre() throws {
        let p = try #require(PolylineProjection.project(c(40.05, -109.995), onto: routeLeg.path))
        #expect(abs(p.crossTrackMeters - 425.5892488596381) < 1e-6)
        #expect(abs(p.remainingMeters / p.lengthMeters - 0.7500000000000178) < 1e-12)
        #expect(abs(p.lengthMeters - 22_238.98532891206) < 1e-6)
        #expect(p.segmentIndex == 0)
    }

    /// No cap: 8.5 km off is still a projection (the corridor needs 8 km); `OfflineETA` keeps refusing it.
    @Test func thereIsNoCapInTheGeometry() throws {
        let p = try #require(PolylineProjection.project(c(40.05, -109.9), onto: routeLeg.path))
        #expect(abs(p.crossTrackMeters - 8_511.784977200019) < 1e-6)
        #expect(OfflineETA.estimate(from: c(40.05, -109.9), along: routeLeg) == nil)
    }

    /// An exact tie (out and back on the same road, binary-exact latitudes): the first segment wins, so the point is a quarter of
    /// the way along, not three quarters. `<=` in place of `<` fails this.
    @Test func theFirstSegmentWinsAnExactTie() throws {
        let outAndBack = [c(40.0), c(40.5), c(40.0)]
        let p = try #require(PolylineProjection.project(c(40.25, -109.99), onto: outAndBack))
        #expect(p.segmentIndex == 0)
        #expect(p.segmentFraction == 0.5)
        #expect(abs(p.alongMeters - 27_798.731661139685) < 1e-6)
        #expect(abs(p.crossTrackMeters - 848.6757849025711) < 1e-6)
    }

    @Test func alongAndRemainingMakeTheLength() throws {
        let p = try #require(PolylineProjection.project(c(40.15, -109.999), onto: routeLeg.path))
        #expect(abs(p.alongMeters + p.remainingMeters - p.lengthMeters) < 1e-6)
        #expect(p.segmentIndex == 1 && p.alongMeters > 11_119)
    }
}
