import Foundation
import IterFeatures
import MapKit

/// What a cluster of trip stops covers, and what that means for the route (DESIGN.md 3.3 point 7, as ruled on 24 December: the principles
/// replace the sentence that every member sits under its capsule, which the clusterer never made true).
///
/// The clusterer groups stops whose pictures would collide at the most zoomed-out scale of a bucket, and it measures that against the
/// WIDEST capsule a cluster can have, so a member can be 130 pt from the seed while the capsule drawn there is 41 or 65 pt wide. Taken as
/// "the leg's end is under the capsule", that drew a leg's first segment from the seed to the road, 127 pt of line no drive makes.
///
/// - **P1.** A leg's end is replaced by a cluster's coordinate only for a stop whose own point is **under** the cluster's picture (inside
///   its capsule, with a few points for the line's casing, at every scale of the bucket). `stopClusters` holds exactly those stops, so
///   nothing else about the route changes: another stop keeps its real end, and a drawn line is its own road or its own dashed segment.
/// - **P2.** A stop whose own pin would not lie on another's is a pin of its own, in the family it came from (the day's departure stop in
///   the active style, `AnnotationFlattener`); the stops whose pins lie on each other are one capsule at the first of them, and capsules
///   that then lie on each other are one. Where that would put a picture on another group's picture, or on something that never clusters,
///   the group stays as the clusterer made it: the no-overlap guarantee is never weaker than before.
/// - **P3.** So a leg is left undrawn only when both its real ends are under the same capsule.
///
/// Worked out once per level, on the main actor, from what the level and the places say; membership therefore depends on the zoom bucket
/// and the places only, never on the viewport, as the clusterer's does. A turned or tilted level is left as the clusterer made it, and
/// reports no stop as under a capsule, so no end is moved there.
extension ClusterEngine {
    /// How far outside a capsule a leg's end may lie and still be under it: half the casing of the leg's line, which the picture covers.
    static let underTolerance = 6.0

    private static let stopFamilies: Set<String> = ["stop", "stop-dim"]

    struct Drawn {
        var box: PinClusterer.Box
        var x: Double
        var y: Double
        /// A stop's pin is a circle and its capsule a stadium (a rectangle with round ends, as high as its ends are wide): two of these
        /// lie on each other when their middle lines are nearer than their radii, not when their corners cross.
        var isStadium = false
    }

    /// Frames may touch or lie on each other by this much (points) before two pictures count as overlapping: the gate of the clusterer
    /// ("no two annotation frames overlap by more than 2 pt", DESIGN P7), which also covers the transparent halo of a bitmap.
    static let overlapTolerance = 2.0

    /// Whether two pictures overlap when the map is `scale` points per map point. The separation in points grows with the scale, so this
    /// is the test at the scale where pictures are closest in the bucket.
    func overlap(_ a: Drawn, _ b: Drawn, scale: Double) -> Bool {
        let dx = (b.x - a.x) * scale, dy = (b.y - a.y) * scale, t = Self.overlapTolerance
        guard a.isStadium, b.isStadium else {
            return a.box.minX < dx + b.box.maxX - t && dx + b.box.minX + t < a.box.maxX && a.box.minY < dy + b.box.maxY - t && dy + b.box.minY + t < a.box.maxY
        }
        // The middle line of a stadium is a horizontal segment; two overlap when the segments are nearer than the sum of the radii.
        let ra = a.box.height / 2, rb = b.box.height / 2
        let ca = (a.box.minX + a.box.maxX) / 2, cb = dx + (b.box.minX + b.box.maxX) / 2
        let la = max(0, (a.box.width - a.box.height) / 2), lb = max(0, (b.box.width - b.box.height) / 2)
        let gap = max(0, abs(cb - ca) - la - lb)
        let ya = (a.box.minY + a.box.maxY) / 2, yb = dy + (b.box.minY + b.box.maxY) / 2
        return hypot(gap, yb - ya) < ra + rb - t
    }

    func point(of index: Int) -> MKMapPoint { MKMapPoint(MapKitBridge.coordinate(places[index].coordinate)) }

    private func stopFacts(_ index: Int) -> (number: Int, role: StopPin.Role)? {
        if case .stop(let number, let role, _) = places[index].content.kind { return (number, role) }
        return nil
    }

    /// The capsule of a cluster of `members` of `family`, around its anchor: what is seen of it, without the transparent halo its bitmap
    /// has (a lone stop's box has none), since a halo cannot lie on anything.
    func capsule(_ members: [Int], family: String) -> PinClusterer.Box {
        let label = StopClusterLabel(members: members.compactMap(stopFacts))
        guard let framed = ClusterFootprints.box(of: PinContent(kind: .stopCluster(label, otherDay: family == "stop-dim")), factor: sizeFactor) else {
            return clusterer.footprints[family] ?? PinClusterer.Box(minX: -20, maxX: 20, minY: -16, maxY: 16)
        }
        let halo = max(0, (framed.height - Double(PinMetrics.stopClusterHeight) * sizeFactor) / 2)
        return PinClusterer.Box(minX: framed.minX + halo, maxX: framed.maxX - halo, minY: framed.minY + halo, maxY: framed.maxY - halo)
    }

    func single(of family: String) -> PinClusterer.Box {
        clusterer.singles[family] ?? clusterer.footprints[family] ?? PinClusterer.Box(minX: -18, maxX: 18, minY: -18, maxY: 18)
    }

    /// What a group draws, at its seed.
    func picture(of group: PinClusterer.Group) -> Drawn {
        let box: PinClusterer.Box
        if Self.stopFamilies.contains(group.family) {
            box = group.count > 1 ? capsule(group.members, family: group.family) : single(of: group.family)
        } else {
            box = group.count > 1 ? clusterer.footprints[group.family] ?? single(of: group.family) : single(of: group.family)
        }
        return Drawn(box: box, x: group.x, y: group.y, isStadium: Self.stopFamilies.contains(group.family))
    }

    /// The members of one clusterer group, grouped by what would be drawn. From the first member (the seed) a cluster grows: it takes the
    /// members whose own pins lie on its picture (the seed's pin, then the capsule the members so far make), until no member does; the
    /// next member not taken seeds the next cluster. A stop whose pin lies on nothing is a pin of its own. Clusters whose pictures then lie
    /// on each other (a capsule is wider than a pin) are one. All at `scale`, the closest the pictures come in the bucket, so the grouping
    /// holds for the whole bucket. Every member of a cluster therefore has its own pin on the cluster's capsule: it is beside it, or under it.
    func regrouped(_ group: PinClusterer.Group, scale: Double) -> [PinClusterer.Group] {
        let family = group.family
        let order = group.members
        let singleBox = single(of: family)
        let points = order.map(point(of:))
        func drawn(_ indexes: [Int]) -> Drawn {
            let seed = points[indexes[0]]
            return Drawn(box: indexes.count > 1 ? capsule(indexes.map { order[$0] }, family: family) : singleBox, x: seed.x, y: seed.y, isStadium: true)
        }
        func pin(_ i: Int) -> Drawn { Drawn(box: singleBox, x: points[i].x, y: points[i].y, isStadium: true) }
        var left = Array(order.indices)
        var clusters: [[Int]] = []
        while let seed = left.first {
            var cluster = [seed]
            left.removeFirst()
            var grew = true
            while grew {
                grew = false
                let picture = drawn(cluster)
                for i in left where overlap(picture, pin(i), scale: scale) {
                    cluster.append(i)
                    grew = true
                }
                left.removeAll { cluster.contains($0) }
            }
            clusters.append(cluster)
        }
        // Capsules wider than the pins they replace can lie on each other or on a pin: those are one capsule too.
        merging: while clusters.count > 1 {
            for a in clusters.indices {
                for b in clusters.indices where b > a {
                    if overlap(drawn(clusters[a]), drawn(clusters[b]), scale: scale) {
                        clusters[a] = (clusters[a] + clusters[b]).sorted()
                        clusters.remove(at: b)
                        continue merging
                    }
                }
            }
            break
        }
        return clusters.map { indexes in
            let seed = points[indexes[0]]
            return PinClusterer.Group(family: family, members: indexes.map { order[$0] }, x: seed.x, y: seed.y)
        }
    }

    /// The level with each stop cluster cut down to the stops whose pins lie on each other (a stop whose pin would touch nothing is a pin),
    /// and the stops that are under a capsule. A group stays as the clusterer made it where the cut would put a picture on another group's
    /// picture or on something that never clusters, so the no-overlap guarantee is never weaker than before.
    func refined(_ level: PinClusterer.Level) -> (level: PinClusterer.Level, under: [UUID: StopCluster]) {
        guard hasStops, !level.key.turned else { return (level, [:]) }
        let coarse = PinClusterer.scale(ofBucket: level.bucket)
        // What a stop's picture must keep clear of: what is drawn over everything and never clusters (the selected pin, the dropped pin).
        // A leg's direction mark and its label are lower in priority than a stop (`.required`): where one lies on a stop, MapKit hides it, as
        // it did when the stop was inside a cluster.
        let fixed: [Drawn] = clusterer.obstacles.filter(\.keepsEveryFamilyClear).map { Drawn(box: $0.box, x: $0.x, y: $0.y) }
        var groups = level.groups.map { [$0] }
        var pictures = level.groups.map { [picture(of: $0)] }
        // A group refined can make room for another that was refused: go over them again, while one changes.
        for _ in 0..<3 {
            var changed = false
            for gi in groups.indices {
                let original = groups[gi].count == 1 ? groups[gi][0] : nil
                guard let original, Self.stopFamilies.contains(original.family), original.count > 1 else { continue }
                let proposed = regrouped(original, scale: coarse)
                guard proposed.count > 1 || proposed[0].members != original.members else { continue }
                let drawn = proposed.map(picture(of:))
                let others = pictures.enumerated().filter { $0.offset != gi }.flatMap(\.element) + fixed
                if drawn.contains(where: { d in others.contains { overlap(d, $0, scale: coarse) } }) { continue }
                groups[gi] = proposed
                pictures[gi] = drawn
                changed = true
            }
            if !changed { break }
        }
        var refinedLevel = level
        refinedLevel.groups = groups.flatMap { $0 }
        return (refinedLevel, underCapsules(of: refinedLevel.groups, scale: PinClusterer.scale(ofBucket: level.bucket + 1)))
    }

    /// The stops of clusters that lie under their cluster's picture at `scale` (the most zoomed-in scale of the bucket, where a member is
    /// farthest from the seed in points), by the stop.
    private func underCapsules(of groups: [PinClusterer.Group], scale: Double) -> [UUID: StopCluster] {
        var found: [UUID: StopCluster] = [:]
        for group in groups where group.count > 1 && Self.stopFamilies.contains(group.family) {
            let seed = places[group.seed]
            let cluster = StopCluster(id: "cluster:\(seed.id)", coordinate: seed.coordinate)
            let box = capsule(group.members, family: group.family)
            let at = point(of: group.seed)
            for member in group.members {
                let p = point(of: member)
                let dx = (p.x - at.x) * scale, dy = (p.y - at.y) * scale
                let under = dx >= box.minX - Self.underTolerance && dx <= box.maxX + Self.underTolerance
                    && dy >= box.minY - Self.underTolerance && dy <= box.maxY + Self.underTolerance
                guard under, let id = UUID(uuidString: String(places[member].id.dropFirst("stop:".count))) else { continue }
                found[id] = cluster
            }
        }
        return found
    }
}
