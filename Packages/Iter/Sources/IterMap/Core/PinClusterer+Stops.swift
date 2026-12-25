import CoreGraphics
import Foundation
import IterFeatures
import MapKit

/// What a stop is, for the clusterer: the number and role its capsule's label is made of.
struct StopFact: Sendable, Equatable {
    var number: Int
    var role: StopPin.Role
}

/// What a cluster of trip stops covers, and what that means for the route and the pins (DESIGN.md 3.3 point 7, as ruled on 24 and 25
/// December: the principles replace the sentence that every member sits under its capsule, which the clusterer never made true).
///
/// The clusterer groups the other families by the WIDEST capsule a cluster can have, so a member can be 130 pt from the seed while the
/// capsule drawn there is 41 or 65 pt wide. For stops that named a stop where it is not: a capsule "1 house" at Great Falls that also named
/// Logan Pass, 100 pt away. The rule for stops, **truth over tidiness**:
///
/// - **a.** A pin or capsule stands within touching distance of EVERY stop it names: a stop is in a capsule only when its own pin would lie
///   on that capsule.
/// - **b.** A stop that no capsule covers has a pin of its own at its own place, and lies on another picture if it must.
/// - **c.** So a drive's line, which ends at its stop's place (or under the capsule that stop is under: P1, `ClusterEngine+Coverage`), ends
///   at a picture that names that stop.
/// - **P3.** A leg is left undrawn only when both its real ends are under the same capsule.
///
/// Done inside `level` for each stop family over the whole family (not group by group), at the scale of the bucket where pictures lie
/// closest, so a stop that is a pin of its own here and a capsule's member there cannot depend on the order the clusterer met them in.
/// Membership depends on the zoom bucket and the places only, never on the viewport. Pictures that must lie on each other (two pins 23 pt
/// apart that no capsule may hold) do: the order they are drawn in is fixed by `AnnotationSpec.zPriority`.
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

    /// Whether two pictures lie on each other, `scale` points per map point. A map that is turned or tilted has no axes to measure along:
    /// there each picture is the circle through its corners, which holds it however it lies.
    static func lie(_ a: StopPicture, _ b: StopPicture, scale: Double, tolerance: Double = overlapTolerance, turned: Bool = false) -> Bool {
        if turned {
            return hypot((b.x - a.x) * scale, (b.y - a.y) * scale) < a.box.reach + b.box.reach - tolerance
        }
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

    /// The groups of one stop family, made from what is drawn (see the type's comment), `members` in seeding order. From the seed a cluster
    /// grows by the stops whose own pins lie on its picture until none does; the first stop not taken seeds the next cluster. Clusters whose
    /// pictures lie on each other are one when that stays true to every stop in it, and otherwise stay two that lie on each other.
    func stopGroups(of members: [Item], family: String, scale: Double, turned: Bool) -> [Group] {
        let single = singleBox(of: family)
        func capsule(_ indexes: [Int]) -> Box { capsuleBox(indexes.map { members[$0].index }, family: family) }
        func drawn(_ indexes: [Int]) -> StopPicture {
            StopPicture(box: indexes.count > 1 ? capsule(indexes) : single, x: members[indexes[0]].x, y: members[indexes[0]].y)
        }
        func pin(_ i: Int) -> StopPicture { StopPicture(box: single, x: members[i].x, y: members[i].y) }
        func lies(_ a: StopPicture, _ b: StopPicture) -> Bool { Self.lie(a, b, scale: scale, turned: turned) }
        var left = Array(members.indices), clusters: [[Int]] = []
        while let seed = left.first {
            var cluster = [seed]
            left.removeFirst()
            var grew = true
            while grew, !left.isEmpty {
                grew = false
                let picture = drawn(cluster)
                for i in left where lies(picture, pin(i)) {
                    cluster.append(i)
                    grew = true
                }
                left.removeAll { cluster.contains($0) }
            }
            clusters.append(cluster)
        }
        // Two clusters that lie on each other are one capsule, unless a stop of one would then be named from where its pin does not touch.
        merging: while clusters.count > 1 {
            for a in clusters.indices {
                for b in clusters.indices where b > a && lies(drawn(clusters[a]), drawn(clusters[b])) {
                    let merged = (clusters[a] + clusters[b]).sorted()
                    let picture = drawn(merged)
                    guard merged.dropFirst().allSatisfy({ lies(picture, pin($0)) }) else { continue }
                    clusters[a] = merged
                    clusters.remove(at: b)
                    continue merging
                }
            }
            break
        }
        return clusters.map { indexes in
            let seed = members[indexes[0]]
            return Group(family: family, members: indexes.map { members[$0].index }, x: seed.x, y: seed.y,
                         box: indexes.count > 1 ? capsule(indexes) : single)
        }
    }
}
