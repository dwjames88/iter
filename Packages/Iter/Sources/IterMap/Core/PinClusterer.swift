import CoreGraphics
import Foundation
import MapKit

/// The model-side clusterer of DESIGN.md 3.3 point 6 (BUILD-PLAN "Gates", the named fallback; docs/redesign/MAP-PERF.md says why).
/// MapKit's own clustering re-forms clusters while the map slides and, with no overlay on the map, does so about six times as
/// often; at 2,000 result pins that alone held the main thread for most of each frame. This clusterer decides the clusters itself
/// and hands MapKit only finished annotations, none of which MapKit clusters.
///
/// **What it guarantees**
/// - **Pins never pile up.** Two things of one family are grouped when their pictures would collide at the most zoomed-out scale of
///   the zoom bucket, so no two groups of a family overlap anywhere in the bucket. (Different families never merge; MapKit hides
///   the lower `displayPriority` where they collide, as before.)
/// - **Stable while panning.** Membership depends on the zoom bucket and the places' world positions only, never on the viewport,
///   so nothing regroups as the map slides. The viewport decides only which groups are handed to MapKit.
/// - **Deterministic.** Seeds are taken in priority order, then in the order the flattener gives (results by rank), so the same
///   places at the same bucket always make the same groups, and zooming in and back out returns the same clusters.
/// - **Nothing is dropped.** Every place is in exactly one group of every level.
///
/// Pure and `Sendable`, so a level can be worked out off the main thread.
struct PinClusterer: Sendable, Equatable {
    /// One place that clusters: where it is in map points (Web Mercator, `MKMapPoint`), its family, and its index in the spec list.
    struct Item: Sendable, Equatable {
        var index: Int
        var family: String
        var x: Double
        var y: Double
    }

    /// What a picture covers around its anchor, in points (y down, as on screen and in map points).
    struct Box: Sendable, Equatable {
        var minX: Double
        var maxX: Double
        var minY: Double
        var maxY: Double

        var width: Double { maxX - minX }
        var height: Double { maxY - minY }

        func union(_ o: Box) -> Box {
            Box(minX: min(minX, o.minX), maxX: max(maxX, o.maxX), minY: min(minY, o.minY), maxY: max(maxY, o.maxY))
        }
    }

    /// A family's footprint: the union of every look it has around its anchor (a single pin and its cluster), so a test holds
    /// whichever one ends up drawn. Two items of a family collide when their anchors are closer than its width horizontally and its
    /// height vertically.
    typealias Footprint = Box

    /// Something already on the map that clusters must not cover: an annotation that never clusters (the selected pin, a label, a
    /// direction mark, the dropped pin), where its anchor is and what its picture covers.
    struct Obstacle: Sendable, Equatable {
        var x: Double
        var y: Double
        var box: Box
        /// The selected pin keeps every family clear (it is drawn on top of everything). Labels, direction marks and the dropped
        /// pin keep the dense families clear (results and saved places), as do the groups of the other families.
        var keepsEveryFamilyClear = false
    }

    /// A group: its seed (the first, highest-ranked place, where it is drawn) and every member, seed first.
    struct Group: Sendable, Equatable {
        var family: String
        var members: [Int]
        var x: Double
        var y: Double
        var seed: Int { members[0] }
        var count: Int { members.count }
    }

    /// The groups at one zoom bucket.
    struct Level: Sendable {
        var bucket: Int
        var groups: [Group]
    }

    /// The items, sorted for seeding, the footprints by family, the order the families are placed in, the dense families, and the
    /// fixed obstacles.
    let items: [Item]
    let footprints: [String: Footprint]
    let familyOrder: [String]
    let denseFamilies: Set<String>
    let obstacles: [Obstacle]
    /// The union of the footprints: how far from its seed a member of a group can be, in points at the scale of a bucket.
    let largest: Box

    /// `items` must be in seeding order already: the controller sorts by priority, then by the flattener's order. Families are
    /// placed in `familyOrder` (stops, saved places, then results), each keeping clear of the selected pin and of the groups of the
    /// families placed before it. A dense family (results and saved places) also keeps clear of every other obstacle (labels,
    /// direction marks, the dropped pin), so a result cluster never covers a stop, a saved place, a label or the selected pin. Stops
    /// do not: a stop beside a leg label is never absorbed into another stop's group for it.
    init(items: [Item], footprints: [String: Footprint], familyOrder: [String] = ["stop", "saved", "stop-dim", "result"],
         denseFamilies: Set<String> = ["result", "saved"], obstacles: [Obstacle] = []) {
        self.items = items
        self.footprints = footprints
        self.familyOrder = familyOrder
        self.denseFamilies = denseFamilies
        self.obstacles = obstacles
        largest = footprints.values.reduce(Box(minX: -22, maxX: 22, minY: -22, maxY: 22)) { $0.union($1) }
    }

    // MARK: Zoom buckets

    /// Buckets are a quarter of a zoom level wide: the scale changes by 19 % across one.
    static let bucketsPerZoomLevel = 4.0

    /// The bucket of a camera whose scale is `pointsPerMapPoint` (the view's width over the visible map rect's width).
    static func bucket(pointsPerMapPoint: Double) -> Int {
        Int((log2(pointsPerMapPoint) * bucketsPerZoomLevel).rounded(.down))
    }

    /// The scale a bucket is clustered at: its lower edge, the most zoomed-out scale in it.
    static func scale(ofBucket bucket: Int) -> Double {
        pow(2, Double(bucket) / bucketsPerZoomLevel)
    }

    // MARK: Clustering

    /// A rect in map points: a box around an anchor at a scale.
    private struct Rect {
        var minX, maxX, minY, maxY: Double
        init(x: Double, y: Double, box: Box, scale: Double) {
            minX = x + box.minX / scale; maxX = x + box.maxX / scale
            minY = y + box.minY / scale; maxY = y + box.maxY / scale
        }
        func intersects(_ o: Rect) -> Bool { minX < o.maxX && o.minX < maxX && minY < o.maxY && o.minY < maxY }
    }

    private struct Cell: Hashable { var i: Int; var j: Int }

    /// The obstacles placed so far, in a grid, each in every cell it covers.
    private struct ObstacleGrid {
        var cw: Double
        var ch: Double
        var cells: [Cell: [Int]] = [:]
        var rects: [Rect] = []

        mutating func insert(_ r: Rect) {
            rects.append(r)
            for i in Int((r.minX / cw).rounded(.down))...Int((r.maxX / cw).rounded(.down)) {
                for j in Int((r.minY / ch).rounded(.down))...Int((r.maxY / ch).rounded(.down)) {
                    cells[Cell(i: i, j: j), default: []].append(rects.count - 1)
                }
            }
        }

        func hits(_ r: Rect) -> Bool {
            for i in Int((r.minX / cw).rounded(.down))...Int((r.maxX / cw).rounded(.down)) {
                for j in Int((r.minY / ch).rounded(.down))...Int((r.maxY / ch).rounded(.down)) {
                    for k in cells[Cell(i: i, j: j)] ?? [] where rects[k].intersects(r) { return true }
                }
            }
            return false
        }
    }

    /// The groups at `bucket`. About linear in the number of items: each family is seeded through a grid whose cells are one
    /// footprint, and checked against the obstacles through another.
    ///
    /// A place whose picture would cover an obstacle does not start a group: it joins the nearest group of its family, which moves
    /// nothing that is drawn. So no group covers an obstacle, no two groups of a family collide, and no place is dropped.
    func level(bucket: Int) -> Level {
        let scale = Self.scale(ofBucket: bucket)
        var groups: [Group] = []
        groups.reserveCapacity(items.count / 2)
        var byFamily: [String: [Item]] = [:]
        var seen: [String] = []
        for item in items {
            if byFamily[item.family] == nil { seen.append(item.family) }
            byFamily[item.family, default: []].append(item)
        }
        let order = familyOrder.filter { byFamily[$0] != nil } + seen.filter { !familyOrder.contains($0) }
        // What the dense families keep clear of (every obstacle and every group placed before them), and what the others keep
        // clear of (the selected pin and the groups placed before them).
        var placed = ObstacleGrid(cw: largest.width / scale, ch: largest.height / scale)
        var prior = ObstacleGrid(cw: largest.width / scale, ch: largest.height / scale)
        for o in obstacles {
            let r = Rect(x: o.x, y: o.y, box: o.box, scale: scale)
            placed.insert(r)
            if o.keepsEveryFamilyClear { prior.insert(r) }
        }

        for family in order {
            guard let members = byFamily[family] else { continue }
            let f = footprints[family] ?? Box(minX: -22, maxX: 22, minY: -22, maxY: 22)
            let cw = f.width / scale, ch = f.height / scale
            var grid: [Cell: [Int]] = [:]
            grid.reserveCapacity(members.count)
            for (k, item) in members.enumerated() {
                grid[Cell(i: Int((item.x / cw).rounded(.down)), j: Int((item.y / ch).rounded(.down))), default: []].append(k)
            }
            var taken = [Bool](repeating: false, count: members.count)
            var familyGroups: [Group] = []
            var blocked = false
            let dense = denseFamilies.contains(family)
            for (k, seed) in members.enumerated() where !taken[k] {
                let r = Rect(x: seed.x, y: seed.y, box: f, scale: scale)
                if dense ? placed.hits(r) : prior.hits(r) { blocked = true; continue }
                taken[k] = true
                let ci = Int((seed.x / cw).rounded(.down)), cj = Int((seed.y / ch).rounded(.down))
                var joined: [Int] = []
                for di in -1...1 {
                    for dj in -1...1 {
                        guard let cell = grid[Cell(i: ci + di, j: cj + dj)] else { continue }
                        for m in cell where !taken[m] {
                            let other = members[m]
                            if abs(other.x - seed.x) < cw, abs(other.y - seed.y) < ch {
                                taken[m] = true
                                joined.append(m)
                            }
                        }
                    }
                }
                // Members in seeding order, so a cluster's content does not depend on the grid's iteration order.
                joined.sort()
                familyGroups.append(Group(family: family, members: [seed.index] + joined.map { members[$0].index }, x: seed.x, y: seed.y))
            }
            if blocked {
                // Places that could not start a group: each joins the nearest group of its family. If the obstacles left the family no
                // group at all, the first of them starts one anyway (it covers an obstacle; nothing else can be done without dropping it).
                for (k, item) in members.enumerated() where !taken[k] {
                    taken[k] = true
                    if familyGroups.isEmpty {
                        familyGroups.append(Group(family: family, members: [item.index], x: item.x, y: item.y))
                        continue
                    }
                    var best = 0, bestD = Double.infinity
                    for (g, group) in familyGroups.enumerated() {
                        let d = (group.x - item.x) * (group.x - item.x) + (group.y - item.y) * (group.y - item.y)
                        if d < bestD { bestD = d; best = g }
                    }
                    familyGroups[best].members.append(item.index)
                }
            }
            for g in familyGroups {
                let r = Rect(x: g.x, y: g.y, box: f, scale: scale)
                placed.insert(r)
                prior.insert(r)
            }
            groups.append(contentsOf: familyGroups)
        }
        return Level(bucket: bucket, groups: groups)
    }

    // MARK: Hand-over

    /// The world is this many map points wide; a visible rect that crosses the antimeridian runs past it.
    static let worldWidth = MKMapSize.world.width

    /// Whether a point is inside a rect, allowing for the rect running across the antimeridian.
    static func contains(_ rect: MKMapRect, x: Double, y: Double) -> Bool {
        guard y >= rect.minY, y <= rect.maxY else { return false }
        for shift in [0, worldWidth, -worldWidth] where x + shift >= rect.minX && x + shift <= rect.maxX { return true }
        return false
    }

    /// The groups of `level` whose drawn position is inside `window`, in level order.
    static func groups(of level: Level, in window: MKMapRect) -> [Group] {
        level.groups.filter { contains(window, x: $0.x, y: $0.y) }
    }
}

/// Where a place is in map points.
extension PinClusterer.Item {
    init(index: Int, family: String, coordinate: CLLocationCoordinate2D) {
        let p = MKMapPoint(coordinate)
        self.init(index: index, family: family, x: p.x, y: p.y)
    }
}

/// The footprints of the families the flattener makes, from the pin metrics, so the clusterer and the artwork agree.
enum ClusterFootprints {
    /// What `content` covers around its anchor, in points at the standard size, times `factor`; nil where the text decides the width.
    static func box(of content: PinContent, factor: Double) -> PinClusterer.Box? {
        guard let canvas = content.canvas, let anchor = content.anchor else { return nil }
        return PinClusterer.Box(minX: -Double(anchor.x) * factor, maxX: Double(canvas.width - anchor.x) * factor,
                                minY: -Double(anchor.y) * factor, maxY: Double(canvas.height - anchor.y) * factor)
    }

    /// The union of the boxes of `looks`.
    static func footprint(of looks: [PinContent], factor: Double) -> PinClusterer.Footprint {
        looks.compactMap { box(of: $0, factor: factor) }.reduce(PinClusterer.Box(minX: 0, maxX: 0, minY: 0, maxY: 0)) { $0.union($1) }
    }

    /// Every family the flattener names, and what its members and its cluster look like (unselected: a selected place never clusters).
    static func all(factor: Double) -> [String: PinClusterer.Footprint] {
        let result = PinContent.Result(score: 100, window: nil, timeText: nil, lowConfidence: false, saved: true)
        return [
            "result": footprint(of: [PinContent(kind: .result(result)), PinContent(kind: .cluster(.result, count: 2, bestScore: 100))], factor: factor),
            "saved": footprint(of: [PinContent(kind: .saved(symbol: "mappin", ownSpot: false)), PinContent(kind: .cluster(.saved, count: 2, bestScore: nil))], factor: factor),
            "stop": footprint(of: [PinContent(kind: .stop(number: 1, role: .stop, otherDay: false)), PinContent(kind: .cluster(.stop, count: 2, bestScore: nil))], factor: factor),
            "stop-dim": footprint(of: [PinContent(kind: .stop(number: 1, role: .stop, otherDay: true)), PinContent(kind: .cluster(.stopOtherDay, count: 2, bestScore: nil))], factor: factor),
        ]
    }
}
