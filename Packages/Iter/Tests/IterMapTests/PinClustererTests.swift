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
        PinClusterer(items: items, footprints: footprints, obstacles: obstacles)
    }

    /// Where a group's picture is, in points from the tests' origin: its family's footprint around the seed.
    func rect(_ g: PinClusterer.Group) -> CGRect {
        let f = footprints[g.family]!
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
