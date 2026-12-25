import CoreGraphics
import Foundation
import IterFeatures
import MapKit

/// What a stop is, for the clusterer: the number and role its capsule's label is made of.
struct StopFact: Sendable, Equatable {
    var number: Int
    var role: StopPin.Role
}

/// What a cluster of trip stops covers, and what that means for the route (DESIGN.md 3.3 point 7, as ruled on 24 December: the principles
/// replace the sentence that every member sits under its capsule, which the clusterer never made true).
///
/// The clusterer groups stops whose pictures would collide at the most zoomed-out scale of a bucket, and it measures that against the
/// WIDEST capsule a cluster can have, so a member can be 130 pt from the seed while the capsule drawn there is 41 or 65 pt wide. Taken as
/// "the leg's end is under the capsule", that drew a leg's first segment from the seed to the road: 127 pt of line no drive makes.
///
/// - **P1.** A leg's end is replaced by a cluster's coordinate only for a stop whose own point is **under** the cluster's picture (inside
///   its capsule, with a few points for the line's casing, at every scale of the bucket): `ClusterEngine.stopClusters` holds exactly
///   those stops, so nothing else about the route changes. Another stop keeps its real end.
/// - **P2.** A stop whose own pin would not lie on another's is a pin of its own, in the family it came from (the day's departure stop in
///   the active style, `AnnotationFlattener`). `refinedStopGroups` cuts each group the clusterer made down to that: a cluster grows from
///   its seed by the members whose pins lie on its picture, and capsules that then lie on each other are one. A cut that would put a picture
///   on something already placed is not made, and the group stays as the clusterer made it.
/// - **P3.** So a leg is left undrawn only when both its real ends are under the same capsule.
///
/// Done inside `level`, where each family is placed, so the families placed after the stops (saved places, results) and the labels keep clear
/// of the pictures that are really drawn. Membership depends on the zoom bucket and the places only, never on the viewport.
extension PinClusterer {
    static let stopFamilies: Set<String> = ["stop", "stop-dim"]

    /// Frames may touch or lie on each other by this much (points) before two pictures count as overlapping: the gate of the clusterer
    /// ("no two annotation frames overlap by more than 2 pt", DESIGN P7).
    static let overlapTolerance = 2.0

    /// How far outside a capsule a leg's end may lie and still be under it: half the casing of the leg's line, which the picture covers.
    static let underTolerance = 6.0

    /// A picture that is a pin or a capsule: a stop's pin is a circle and its capsule a stadium (a rectangle with round ends), so two lie on
    /// each other when their middle lines are nearer than their radii, not when their corners cross.
    struct StopPicture {
        var box: Box
        var x: Double
        var y: Double
    }

    static func lie(_ a: StopPicture, _ b: StopPicture, scale: Double, tolerance: Double = overlapTolerance) -> Bool {
        let ra = a.box.height / 2, rb = b.box.height / 2
        let la = max(0, (a.box.width - a.box.height) / 2), lb = max(0, (b.box.width - b.box.height) / 2)
        let dx = (b.x - a.x) * scale + (b.box.minX + b.box.maxX) / 2 - (a.box.minX + a.box.maxX) / 2
        let dy = (b.y - a.y) * scale + (b.box.minY + b.box.maxY) / 2 - (a.box.minY + a.box.maxY) / 2
        return hypot(max(0, abs(dx) - la - lb), dy) < ra + rb - tolerance
    }

    /// The capsule of a cluster of `members` of `family`, around its anchor: what is seen of it, without the transparent halo its bitmap
    /// has (a lone stop's box has none), since a halo cannot lie on anything.
    func capsuleBox(_ members: [Int], family: String) -> Box {
        let label = StopClusterLabel(members: members.compactMap { stopFacts[$0].map { (number: $0.number, role: $0.role) } })
        guard let framed = ClusterFootprints.box(of: PinContent(kind: .stopCluster(label, otherDay: family == "stop-dim")), factor: sizeFactor) else {
            return footprints[family] ?? Box(minX: -20, maxX: 20, minY: -16, maxY: 16)
        }
        let halo = max(0, (framed.height - Double(PinMetrics.stopClusterHeight) * sizeFactor) / 2)
        return Box(minX: framed.minX + halo, maxX: framed.maxX - halo, minY: framed.minY + halo, maxY: framed.maxY - halo)
    }

    func singleBox(of family: String) -> Box {
        singles[family] ?? footprints[family] ?? Box(minX: -18, maxX: 18, minY: -18, maxY: 18)
    }

    /// What a group of a stop family draws, at its seed.
    func box(of group: Group) -> Box {
        group.box ?? (group.count > 1 ? capsuleBox(group.members, family: group.family) : singleBox(of: group.family))
    }

    /// The members of one group grouped by what would be drawn (see the type's comment): from the seed a cluster grows by the members whose
    /// own pins lie on its picture until none does, the next member not taken seeds the next cluster, and clusters whose pictures lie on each
    /// other are one. At `scale`, the closest the pictures come in the bucket.
    private func regrouped(_ group: Group, points: [Int: Point], scale: Double) -> [Group] {
        let family = group.family, order = group.members, single = singleBox(of: family)
        func at(_ i: Int) -> Point { points[order[i]] ?? Point(x: group.x, y: group.y) }
        func drawn(_ indexes: [Int]) -> StopPicture {
            StopPicture(box: indexes.count > 1 ? capsuleBox(indexes.map { order[$0] }, family: family) : single, x: at(indexes[0]).x, y: at(indexes[0]).y)
        }
        func pin(_ i: Int) -> StopPicture { StopPicture(box: single, x: at(i).x, y: at(i).y) }
        var left = Array(order.indices), clusters: [[Int]] = []
        while let seed = left.first {
            var cluster = [seed]
            left.removeFirst()
            var grew = true
            while grew {
                grew = false
                let picture = drawn(cluster)
                for i in left where Self.lie(picture, pin(i), scale: scale) {
                    cluster.append(i)
                    grew = true
                }
                left.removeAll { cluster.contains($0) }
            }
            clusters.append(cluster)
        }
        merging: while clusters.count > 1 {
            for a in clusters.indices {
                for b in clusters.indices where b > a && Self.lie(drawn(clusters[a]), drawn(clusters[b]), scale: scale) {
                    clusters[a] = (clusters[a] + clusters[b]).sorted()
                    clusters.remove(at: b)
                    continue merging
                }
            }
            break
        }
        return clusters.map { indexes in
            let seed = at(indexes[0])
            let box = indexes.count > 1 ? capsuleBox(indexes.map { order[$0] }, family: family) : single
            return Group(family: family, members: indexes.map { order[$0] }, x: seed.x, y: seed.y, box: box)
        }
    }

    /// `groups` (one family's, as the clusterer formed them) cut down as described. `placed` are the stop pictures of the families before this
    /// one; `hitsPlaced` says whether a picture at a point lies on something else already placed that stops must keep clear of (the selected
    /// pin, the groups of the other families before this one).
    func refinedStopGroups(_ groups: [Group], points: [Int: Point], scale: Double, placed: [StopPicture], hitsPlaced: (Box, Double, Double) -> Bool) -> [Group] {
        guard !stopFacts.isEmpty else { return groups }
        var result = groups.map { g -> [Group] in [g] }
        func pictures(except skip: Int) -> [StopPicture] {
            result.enumerated().filter { $0.offset != skip }.flatMap(\.element).map { StopPicture(box: box(of: $0), x: $0.x, y: $0.y) }
        }
        for _ in 0..<3 {
            var changed = false
            for gi in result.indices {
                guard result[gi].count == 1, result[gi][0].count > 1 else { continue }
                let original = result[gi][0]
                let proposed = regrouped(original, points: points, scale: scale)
                // The same members: nothing to cut, but the group now knows what it draws (its capsule, not the widest the family can make).
                if proposed.count == 1, proposed[0].members == original.members {
                    result[gi] = proposed
                    continue
                }
                let others = pictures(except: gi)
                let clear = proposed.allSatisfy { g in
                    let picture = StopPicture(box: box(of: g), x: g.x, y: g.y)
                    let a = hitsPlaced(picture.box, g.x, g.y), b = others.contains { Self.lie(picture, $0, scale: scale) }, c = placed.contains { Self.lie(picture, $0, scale: scale) }
                    return !a && !b && !c
                }
                guard clear else { continue }
                result[gi] = proposed
                changed = true
            }
            if !changed { break }
        }
        return result.flatMap { $0 }
    }
}
