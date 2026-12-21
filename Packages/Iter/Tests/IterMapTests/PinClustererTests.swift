import CoreGraphics
import Foundation
import MapKit
import Testing
@testable import IterMap

/// The grouping of DESIGN.md 3.3 with no map: what clusters with what, and what a group may cover. Positions are in points at the
/// tests' zoom (`Camera`), where a result pin is 72 x 42 around its anchor.
@Suite struct PinClustererTests {
    let footprints = ClusterFootprints.all(factor: 1)
    let scale = PinClusterer.scale(ofBucket: Camera.bucket)

    func item(_ index: Int, _ dx: Double, _ dy: Double, family: String = "result") -> PinClusterer.Item {
        let p = Camera.point(dx, dy)
        return PinClusterer.Item(index: index, family: family, x: p.x, y: p.y)
    }

    func scatter(_ n: Int, families: [String] = ["result"], width: Double = 1280, height: Double = 820) -> [PinClusterer.Item] {
        var rng = SplitMix64(seed: 0x17E2_2026)
        return (0..<n).map { i in
            item(i, (Double.unit(&rng) - 0.5) * width, (Double.unit(&rng) - 0.5) * height, family: families[i % families.count])
        }
    }

    func clusterer(_ items: [PinClusterer.Item], obstacles: [PinClusterer.Obstacle] = []) -> PinClusterer {
        PinClusterer(items: items, footprints: footprints, obstacles: obstacles, singles: ClusterFootprints.singles(factor: 1))
    }

    /// Where a group's picture is, in points from the tests' origin: its family's footprint around the seed (a lone place's own picture).
    func rect(_ g: PinClusterer.Group) -> CGRect {
        let f = (g.count == 1 ? ClusterFootprints.singles(factor: 1)[g.family] : nil) ?? footprints[g.family]!
        return CGRect(x: (g.x - Camera.centre.x) / Camera.mapPointsPerPoint + f.minX, y: (g.y - Camera.centre.y) / Camera.mapPointsPerPoint + f.minY,
                      width: f.width, height: f.height)
    }

    func obstacle(_ dx: Double, _ dy: Double, width: Double = 36, height: Double = 36, selected: Bool = false) -> PinClusterer.Obstacle {
        let p = Camera.point(dx, dy)
        return PinClusterer.Obstacle(x: p.x, y: p.y, box: PinClusterer.Box(minX: -width / 2, maxX: width / 2, minY: -height / 2, maxY: height / 2),
                                     keepsEveryFamilyClear: selected)
    }

    // MARK: The rules

    @Test func placesWhosePicturesWouldCollideShareAGroupAndFarOnesDoNot() {
        let level = clusterer([item(0, 0, 0), item(1, 10, 5), item(2, 500, 400)]).level(bucket: Camera.bucket)
        #expect(level.groups.count == 2)
        #expect(level.groups[0].members == [0, 1])
        #expect(level.groups[1].members == [2])
    }

    @Test func aGroupIsDrawnWhereItsFirstPlaceIs() {
        // The first of the items is the highest ranked (the caller sorts), so a cluster sits on the best place.
        let level = clusterer([item(7, 30, 30), item(3, 31, 33), item(9, 32, 35)]).level(bucket: Camera.bucket)
        #expect(level.groups.count == 1)
        #expect(level.groups[0].seed == 7)
        #expect(level.groups[0].x == Camera.point(30, 30).x && level.groups[0].y == Camera.point(30, 30).y)
        #expect(Set(level.groups[0].members) == [7, 3, 9])
    }

    @Test func differentFamiliesNeverShareAGroup() {
        let items = scatter(2000, families: ["result", "saved", "stop", "stop-dim"], width: 600, height: 400)
        let level = clusterer(items).level(bucket: Camera.bucket)
        let family = Dictionary(uniqueKeysWithValues: items.map { ($0.index, $0.family) })
        for g in level.groups { #expect(g.members.allSatisfy { family[$0] == g.family }) }
        // Two places at one spot, of two families: two groups.
        let two = clusterer([item(0, 0, 0, family: "saved"), item(1, 0, 0, family: "result")]).level(bucket: Camera.bucket)
        #expect(two.groups.count == 2)
    }

    @Test func noTwoGroupsOfAFamilyCollideAnywhereInTheBucket() {
        let items = scatter(2000, width: 2000, height: 1200)
        for bucket in [Camera.bucket - 4, Camera.bucket, Camera.bucket + 4] {
            let groups = clusterer(items).level(bucket: bucket).groups
            let s = PinClusterer.scale(ofBucket: bucket)
            let f = footprints["result"]!
            var worst = 0
            for i in groups.indices {
                for j in groups.indices where j > i {
                    // Same size boxes collide when the anchors are closer than the box in both directions.
                    if abs(groups[i].x - groups[j].x) < f.width / s, abs(groups[i].y - groups[j].y) < f.height / s { worst += 1 }
                }
            }
            #expect(worst == 0, "bucket \(bucket): \(worst) colliding pairs among \(groups.count) groups")
        }
    }

    @Test func everyPlaceIsInExactlyOneGroupAtEveryLevel() {
        for n in [2_000, 10_000] {
            let items = scatter(n, families: ["result", "result", "result", "saved", "stop"], width: 3000, height: 2000)
            for bucket in [Camera.bucket - 12, Camera.bucket - 4, Camera.bucket, Camera.bucket + 8] {
                let groups = clusterer(items).level(bucket: bucket).groups
                let all = groups.flatMap(\.members).sorted()
                #expect(all == Array(0..<n), "\(n) places at bucket \(bucket)")
            }
        }
    }

    @Test func aResultClusterNeverCoversASavedPlaceOrAStop() {
        var items = scatter(1500, width: 500, height: 400)
        items.insert(item(1500, 0, 0, family: "saved"), at: 0)
        items.insert(item(1501, 40, 10, family: "stop"), at: 0)
        let level = clusterer(items).level(bucket: Camera.bucket)
        let fixed = level.groups.filter { $0.family != "result" }.map(rect)
        #expect(fixed.count == 2)
        for g in level.groups where g.family == "result" {
            #expect(fixed.allSatisfy { !$0.intersects(rect(g)) }, "a result group at \(rect(g)) covers a saved place or a stop")
        }
        // Nothing was dropped, and the saved place is its own group, not a member of anything else.
        #expect(level.groups.flatMap(\.members).count == 1502)
        #expect(level.groups.first { $0.members.contains(1500) }?.members == [1500])
    }

    @Test func aSelectedPinAndTheLabelsAreNeverCoveredByResultsOrSavedPlaces() {
        let items = scatter(1500, families: Array(repeating: "result", count: 8) + ["saved"], width: 1000, height: 700)
        let selected = obstacle(0, 0, width: 128, height: 52, selected: true)
        let label = obstacle(100, 60, width: 60, height: 22)
        let level = clusterer(items, obstacles: [selected, label]).level(bucket: Camera.bucket)
        let fixed = [CGRect(x: -64, y: -26, width: 128, height: 52), CGRect(x: 70, y: 49, width: 60, height: 22)]
        for g in level.groups {
            #expect(fixed.allSatisfy { !$0.intersects(rect(g)) }, "a \(g.family) group of \(g.count) at \(rect(g)) covers the selected pin or a label (\(level.groups.filter { $0.family == g.family }.count) groups of the family)")
        }
        #expect(level.groups.flatMap(\.members).count == 1500)
    }

    // MARK: Labels

    /// A leg `length` points long at the tests' zoom, east from `dx`, `dy`, with a label `width` x 30 points that prefers its middle.
    func label(_ index: Int, from dx: Double, _ dy: Double, length: Double, width: Double = 80) -> PinClusterer.Label {
        let a = Camera.point(dx, dy), b = Camera.point(dx + length, dy), m = Camera.point(dx + length / 2, dy)
        return PinClusterer.Label(index: index, preferred: .init(x: m.x, y: m.y), path: [.init(x: a.x, y: a.y), .init(x: b.x, y: b.y)],
                                  box: PinClusterer.Box(minX: -width / 2, maxX: width / 2, minY: -15, maxY: 15))
    }

    /// Where a placed label is, in points from the tests' origin, and what it covers.
    func rect(_ p: PinClusterer.Placement, width: Double = 80) -> CGRect {
        CGRect(x: (p.x - Camera.centre.x) / Camera.mapPointsPerPoint - width / 2, y: (p.y - Camera.centre.y) / Camera.mapPointsPerPoint - 15, width: width, height: 30)
    }

    func placed(_ labels: [PinClusterer.Label], items: [PinClusterer.Item] = [], obstacles: [PinClusterer.Obstacle] = []) -> PinClusterer.Level {
        PinClusterer(items: items, footprints: footprints, obstacles: obstacles, labels: labels, singles: ClusterFootprints.singles(factor: 1))
            .level(bucket: Camera.bucket)
    }

    @Test func aLabelStaysAtTheMiddleOfItsLegWhenNothingIsInTheWay() {
        let leg = label(100, from: -200, 0, length: 400)
        let level = placed([leg], items: [item(0, -200, 0, family: "stop"), item(1, 200, 0, family: "stop")])
        #expect(level.labels == [.init(index: 100, x: leg.preferred.x, y: leg.preferred.y)])
    }

    @Test func aLabelSlidesAlongItsLegToTheNearestClearGround() {
        // A stop sits where the label would be: it moves along the leg, to the nearer side, clear of the stop.
        let leg = label(100, from: -200, 0, length: 400)
        let level = placed([leg], items: [item(0, 10, 0, family: "stop")])
        let at = try! #require(level.labels.first)
        let stop = CGRect(x: 10 - 18, y: -18, width: 36, height: 36)   // a lone stop is a circle 28 and its halo
        #expect(!rect(at).intersects(stop), "the label at \(rect(at)) covers the stop at \(stop)")
        #expect(abs(at.y - leg.preferred.y) < 1, "it stays on the leg")
        #expect(abs(at.x - leg.preferred.x) / Camera.mapPointsPerPoint < 80, "and does not go farther than it must")
    }

    @Test func aLabelOnALegTooShortForItGoesBesideIt() {
        // Two stops 60 points apart and a label 80 wide: no point on the leg is clear, so it sits beside it, clear of both.
        let leg = label(100, from: -30, 0, length: 60)
        let stops = [item(0, -30, 0, family: "stop"), item(1, 30, 0, family: "stop")]
        let level = placed([leg], items: stops)
        let at = try! #require(level.labels.first)
        let covered = [(-30.0, 0.0), (30.0, 0.0)].map { CGRect(x: $0.0 - 18, y: $0.1 - 18, width: 36, height: 36) }
        #expect(covered.allSatisfy { !rect(at).intersects($0) }, "the label at \(rect(at)) covers a stop")
        #expect(abs(at.y - leg.preferred.y) / Camera.mapPointsPerPoint > 20, "it is beside the leg, not on it")
        #expect(abs(at.y - leg.preferred.y) / Camera.mapPointsPerPoint < 120, "and near it")
    }

    @Test func labelsKeepClearOfEachOtherOfTheSelectedPinAndOfSavedPlaces() {
        let saved = item(0, 0, 0, family: "saved")
        let selected = obstacle(0, 40, width: 128, height: 52, selected: true)
        let legs = [label(100, from: -100, 0, length: 200), label(101, from: -100, 5, length: 200)]
        let level = placed(legs, items: [saved], obstacles: [selected])
        let at = level.labels.map { rect($0) }
        #expect(at.count == 2 && !at[0].intersects(at[1]))
        #expect(at.allSatisfy { !$0.intersects(CGRect(x: -64, y: 14, width: 128, height: 52)) })
        #expect(at.allSatisfy { !$0.intersects(CGRect(x: -18, y: -18, width: 36, height: 36)) })
    }

    @Test func aLabelMayCoverADirectionMarkAndResultsKeepClearOfTheLabel() {
        let leg = label(100, from: -200, 0, length: 400)
        var mark = obstacle(0, 0, width: 28, height: 28)   // a direction mark yields: the label stays where it prefers
        mark.yieldsToLabels = true
        let results = scatter(600, width: 500, height: 300)
        let level = PinClusterer(items: results, footprints: footprints, obstacles: [mark], labels: [leg], singles: ClusterFootprints.singles(factor: 1))
            .level(bucket: Camera.bucket)
        #expect(level.labels.first.map { $0.x == leg.preferred.x && $0.y == leg.preferred.y } == true)
        let at = rect(level.labels[0])
        for g in level.groups { #expect(!rect(g).intersects(at), "a result group at \(rect(g)) covers the label") }
        #expect(level.groups.flatMap(\.members).count == 600)
    }

    // MARK: Turned or tilted

    @Test func aTurnedMapGroupsEveryPlaceAndKeepsPicturesApartWhicheverWayTheyLie() {
        let items = scatter(2000, width: 1400, height: 900)
        let flat = clusterer(items).level(bucket: Camera.bucket)
        let turned = clusterer(items).level(bucket: Camera.bucket, turned: true)
        #expect(turned.groups.flatMap(\.members).sorted() == Array(0..<2000))
        #expect(turned.groups.count < flat.groups.count, "pictures that may lie any way need more room: \(turned.groups.count) groups against \(flat.groups.count)")
        // Any two groups are farther apart than the diagonal of a picture, in at least one direction.
        let f = footprints["result"]!
        let diagonal = hypot(f.width, f.height) / PinClusterer.scale(ofBucket: Camera.bucket)
        var tooClose = 0
        for i in turned.groups.indices {
            for j in turned.groups.indices where j > i {
                if abs(turned.groups[i].x - turned.groups[j].x) < diagonal, abs(turned.groups[i].y - turned.groups[j].y) < diagonal { tooClose += 1 }
            }
        }
        #expect(tooClose == 0)
    }

    @Test func aTurnedMapsLevelsAreTheSameForEveryHeading() {
        // Which level is a function of the scale and `turned` only, never of the heading: clusters do not regroup as the map turns.
        let items = scatter(500, width: 800, height: 500)
        let c = clusterer(items)
        #expect(c.level(bucket: Camera.bucket, turned: true).groups == c.level(bucket: Camera.bucket, turned: true).groups)
        #expect(c.level(bucket: Camera.bucket, turned: true).groups != c.level(bucket: Camera.bucket).groups)
    }

    // MARK: Stable and deterministic

    @Test func theSamePlacesAtTheSameBucketMakeTheSameGroupsAndZoomingBackReturnsThem() {
        let items = scatter(2000, width: 2000, height: 1200)
        let c = clusterer(items)
        let first = c.level(bucket: Camera.bucket).groups
        let finer = c.level(bucket: Camera.bucket + 8).groups
        let coarser = c.level(bucket: Camera.bucket - 8).groups
        #expect(c.level(bucket: Camera.bucket).groups == first)
        #expect(clusterer(items).level(bucket: Camera.bucket).groups == first)
        #expect(finer.count > first.count && first.count > coarser.count, "zooming in splits, zooming out merges: \(coarser.count), \(first.count), \(finer.count)")
    }

    @Test func clustersSplitIntoMoreGroupsAsYouZoomIn() {
        let c = clusterer(scatter(2000, width: 2000, height: 1200))
        let counts = stride(from: -16, through: 16, by: 4).map { c.level(bucket: Camera.bucket + $0).groups.count }
        print("map-measure: groups of 2,000 results over 2,000 x 1,200 pt, two zoom levels apart: \(counts)")
        #expect(counts == counts.sorted())
        #expect(counts.first! < 20 && counts.last! > 1500)
    }

    @Test func buckets() {
        #expect(PinClusterer.bucket(pointsPerMapPoint: PinClusterer.scale(ofBucket: Camera.bucket)) == Camera.bucket)
        #expect(PinClusterer.bucket(pointsPerMapPoint: PinClusterer.scale(ofBucket: Camera.bucket) * 1.1) == Camera.bucket)
        #expect(PinClusterer.bucket(pointsPerMapPoint: PinClusterer.scale(ofBucket: Camera.bucket) * 0.9) == Camera.bucket - 1)
        // One zoom level is four buckets.
        #expect(PinClusterer.bucket(pointsPerMapPoint: 2 * PinClusterer.scale(ofBucket: Camera.bucket)) == Camera.bucket + 4)
    }

    // MARK: Time

    /// 2,000 and 10,000 places, at a coarse bucket (mostly clusters) and a fine one (mostly singles, the slower case). The limits are
    /// for a Debug test build on a loaded machine: 2,000 places within half a second, 10,000 within two and a half (measured 30 to
    /// 150 ms and 25 to 570 ms). The Release figures, a level in about 1 to 4 ms at 2,000, are in docs/redesign/MAP-PERF.md.
    @Test func twoThousandAndTenThousandPlacesAreGroupedWithinTheStatedTime() {
        for (n, limit) in [(2_000, 500.0), (10_000, 2_500.0)] {
            let c = clusterer(scatter(n, families: ["result", "result", "result", "saved"], width: 4000, height: 3000))
            for bucket in [Camera.bucket - 8, Camera.bucket, Camera.bucket + 12] {
                let started = CFAbsoluteTimeGetCurrent()
                let level = c.level(bucket: bucket)
                let ms = (CFAbsoluteTimeGetCurrent() - started) * 1000
                print("map-measure: clustering \(n) places at bucket \(bucket - Camera.bucket) from the tests' zoom: \(level.groups.count) groups in \(String(format: "%.1f", ms)) ms (\(BuildKind.name) test build)")
                #expect(ms < limit)
            }
        }
    }
}
