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

        /// The farthest a corner is from the anchor: the radius of the circle that holds the picture however the map is turned.
        var reach: Double { hypot(max(abs(minX), abs(maxX)), max(abs(minY), abs(maxY))) }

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
        /// The selected pin keeps every family clear (it is drawn on top of everything). Direction marks, light labels and the
        /// dropped pin keep the dense families clear (results and saved places), as do the groups of the other families.
        var keepsEveryFamilyClear = false
        /// A direction mark or a light label (`.high`): a leg label may be drawn over it, and MapKit then hides it, as it always did.
        var yieldsToLabels = false
    }

    /// A point in map points.
    struct Point: Sendable, Equatable {
        var x: Double
        var y: Double
    }

    /// A label that sits on a path and slides along it, or off it, to keep clear of what is drawn (a leg's duration label): the
    /// path in map points, where it sits when nothing is in the way (the middle of the leg), and what its picture covers.
    struct Label: Sendable, Equatable {
        var index: Int
        var preferred: Point
        var path: [Point]
        var box: Box
    }

    /// Where a label was put at a bucket.
    struct Placement: Sendable, Equatable {
        var index: Int
        var x: Double
        var y: Double
    }

    /// A group: its seed (the first, highest-ranked place, where it is drawn) and every member, seed first.
    struct Group: Sendable, Equatable {
        var family: String
        var members: [Int]
        var x: Double
        var y: Double
        /// What the group draws, where the clusterer knows it (a stop cluster cut down by `refinedStopGroups`); nil: the family's footprint.
        var box: Box? = nil
        var seed: Int { members[0] }
        var count: Int { members.count }
    }

    /// Which level: the zoom bucket, and whether the map is turned or tilted (below).
    struct LevelKey: Hashable, Sendable {
        var bucket: Int
        var turned: Bool
    }

    /// The groups at one zoom bucket.
    struct Level: Sendable {
        var key: LevelKey
        var groups: [Group]
        var labels: [Placement] = []
        var bucket: Int { key.bucket }
    }

    /// The items, sorted for seeding, the footprints by family, the order the families are placed in, the dense families, the fixed
    /// obstacles, and the labels that slide.
    let items: [Item]
    let footprints: [String: Footprint]
    let familyOrder: [String]
    let denseFamilies: Set<String>
    let obstacles: [Obstacle]
    let labels: [Label]
    /// What a group of one place covers, by family, where it is less than the family's footprint (a stop is a circle 36, its cluster
    /// a capsule up to 120 wide): the footprint decides which places group and keeps groups apart, this keeps labels and what is
    /// placed after from standing off a lone stop by the width of a capsule it is not drawn as.
    let singles: [String: Footprint]
    /// What a stop's capsule label is made of, by item index: with it the stop families are cut down to what is drawn (`refinedStopGroups`).
    let stopFacts: [Int: StopFact]
    let sizeFactor: Double
    /// The union of the footprints: how far from its seed a member of a group can be, in points at the scale of a bucket.
    let largest: Box
    /// Nothing to place: no item clusters and no label slides.
    var isEmpty: Bool { items.isEmpty && labels.isEmpty }

    /// `items` must be in seeding order already: the controller sorts by priority, then by the flattener's order. Families are
    /// placed in `familyOrder` (stops, saved places, then results), each keeping clear of the selected pin and of the groups of the
    /// families placed before it. A dense family (results and saved places) also keeps clear of every other obstacle (direction
    /// marks, the dropped pin), so a result cluster never covers a stop, a saved place or the selected pin. The labels are placed
    /// after the stops, the saved places and the other-day stops, each keeping clear of them and of the obstacles and the labels
    /// before it (`placeLabel`); the results come after the labels and keep clear of those too. So nothing is ever absorbed into a
    /// group for a label's sake: the label moves.
    init(items: [Item], footprints: [String: Footprint], familyOrder: [String] = ["stop", "saved", "stop-dim", "result"],
         denseFamilies: Set<String> = ["result", "saved"], obstacles: [Obstacle] = [], labels: [Label] = [], singles: [String: Footprint] = [:],
         stopFacts: [Int: StopFact] = [:], sizeFactor: Double = 1) {
        self.items = items
        self.footprints = footprints
        self.familyOrder = familyOrder
        self.denseFamilies = denseFamilies
        self.obstacles = obstacles
        self.labels = labels
        self.singles = singles
        self.stopFacts = stopFacts
        self.sizeFactor = sizeFactor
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
        /// A picture that may lie any way on screen: the square around its anchor that holds the circle through its corners.
        init(x: Double, y: Double, reach: Double, scale: Double) {
            let half = reach / scale
            minX = x - half; maxX = x + half; minY = y - half; maxY = y + half
        }
        func intersects(_ o: Rect) -> Bool { minX < o.maxX && o.minX < maxX && minY < o.maxY && o.minY < maxY }
    }

    /// What a picture covers in map points, at `scale`. For a map that is north up and flat, the box itself. For one that is turned or
    /// tilted, a picture's footprint on the ground is a parallelogram that changes with the heading and with where it is on the screen
    /// (measured: a result chip needs up to 1.9 times its height of ground when turned 45 degrees, and 2.7 times at the 60 degree
    /// pitch the map allows), so every picture is taken as the circle through its corners, which holds it however it lies, and
    /// `scale` is the smallest the map has anywhere on screen (the smallest singular value of the projection).
    private func rect(_ x: Double, _ y: Double, _ box: Box, scale: Double, turned: Bool) -> Rect {
        turned ? Rect(x: x, y: y, reach: box.reach, scale: scale) : Rect(x: x, y: y, box: box, scale: scale)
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

        /// How much of `r` is covered by what is in the grid: the sum of the overlaps with each rect it touches (a rect is counted once).
        func overlap(_ r: Rect) -> Double {
            var seen = Set<Int>()
            var area = 0.0
            for i in Int((r.minX / cw).rounded(.down))...Int((r.maxX / cw).rounded(.down)) {
                for j in Int((r.minY / ch).rounded(.down))...Int((r.maxY / ch).rounded(.down)) {
                    for k in cells[Cell(i: i, j: j)] ?? [] where seen.insert(k).inserted {
                        let o = rects[k]
                        area += max(0, min(r.maxX, o.maxX) - max(r.minX, o.minX)) * max(0, min(r.maxY, o.maxY) - max(r.minY, o.minY))
                    }
                }
            }
            return area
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
    func level(bucket: Int, turned: Bool = false) -> Level {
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
        let cw = turned ? 2 * largest.reach / scale : largest.width / scale
        let ch = turned ? cw : largest.height / scale
        var placed = ObstacleGrid(cw: cw, ch: ch)
        var prior = ObstacleGrid(cw: cw, ch: ch)
        // What the stop families keep clear of, apart from each other: the selected pin and the groups of the other families placed before.
        // The stop pictures themselves are kept in `stopPictures` and compared as circles and stadiums (`refinedStopGroups`).
        var priorNotStops = ObstacleGrid(cw: cw, ch: ch)
        var stopPictures: [StopPicture] = []
        // What a label keeps clear of: everything that is drawn and does not yield to it, and the labels placed before it.
        var solid = ObstacleGrid(cw: cw, ch: ch)
        for o in obstacles {
            let r = rect(o.x, o.y, o.box, scale: scale, turned: turned)
            placed.insert(r)
            if o.keepsEveryFamilyClear { prior.insert(r); priorNotStops.insert(r) }
            if !o.yieldsToLabels { solid.insert(r) }
        }
        var placements: [Placement] = []
        func placeLabels() {
            for label in labels {
                let at = placeLabel(label, scale: scale, turned: turned, solid: solid)
                let r = rect(at.x, at.y, label.box, scale: scale, turned: turned)
                placed.insert(r)
                solid.insert(r)
                placements.append(at)
            }
        }

        for family in order {
            if placements.isEmpty, !Self.groundFamilies.contains(family) { placeLabels() }
            guard let members = byFamily[family] else { continue }
            let f = footprints[family] ?? Box(minX: -22, maxX: 22, minY: -22, maxY: 22)
            // Two of a family collide when their anchors are closer than the footprint in each direction; turned, closer than the
            // diagonal of the footprint in both (the farthest apart two anchors can be on screen with the pictures touching).
            let fw = turned ? hypot(f.width, f.height) / scale : f.width / scale
            let fh = turned ? fw : f.height / scale
            var grid: [Cell: [Int]] = [:]
            grid.reserveCapacity(members.count)
            for (k, item) in members.enumerated() {
                grid[Cell(i: Int((item.x / fw).rounded(.down)), j: Int((item.y / fh).rounded(.down))), default: []].append(k)
            }
            var taken = [Bool](repeating: false, count: members.count)
            var familyGroups: [Group] = []
            var blocked = false
            let dense = denseFamilies.contains(family)
            for (k, seed) in members.enumerated() where !taken[k] {
                let r = rect(seed.x, seed.y, f, scale: scale, turned: turned)
                if dense ? placed.hits(r) : prior.hits(r) { blocked = true; continue }
                taken[k] = true
                let ci = Int((seed.x / fw).rounded(.down)), cj = Int((seed.y / fh).rounded(.down))
                var joined: [Int] = []
                for di in -1...1 {
                    for dj in -1...1 {
                        guard let cell = grid[Cell(i: ci + di, j: cj + dj)] else { continue }
                        for m in cell where !taken[m] {
                            let other = members[m]
                            if abs(other.x - seed.x) < fw, abs(other.y - seed.y) < fh {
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
            if !turned, Self.stopFamilies.contains(family), !stopFacts.isEmpty, familyGroups.contains(where: { $0.count > 1 }) {
                var points: [Int: Point] = [:]
                for item in members { points[item.index] = Point(x: item.x, y: item.y) }
                familyGroups = refinedStopGroups(familyGroups, points: points, scale: scale, placed: stopPictures) { box, x, y in
                    priorNotStops.hits(rect(x, y, box, scale: scale, turned: false))
                }
            }
            for g in familyGroups {
                let r = rect(g.x, g.y, g.box ?? (g.count == 1 ? singles[family] ?? f : f), scale: scale, turned: turned)
                placed.insert(r)
                prior.insert(r)
                solid.insert(r)
                if Self.stopFamilies.contains(family) {
                    stopPictures.append(StopPicture(box: g.box ?? (g.count == 1 ? singles[family] ?? f : f), x: g.x, y: g.y))
                } else {
                    priorNotStops.insert(r)
                }
            }
            groups.append(contentsOf: familyGroups)
        }
        if placements.isEmpty { placeLabels() }
        return Level(key: LevelKey(bucket: bucket, turned: turned), groups: groups, labels: placements)
    }

    /// The families a label keeps clear of: they are placed before the labels, and the others (results) after.
    private static let groundFamilies: Set<String> = ["stop", "saved", "stop-dim"]

    /// Where `label` goes at `scale`: where it prefers (the middle of its leg) if nothing solid is under it, else the nearest
    /// point along the leg, either way from the middle, that is clear, else the nearest clear point beside the leg (a leg shorter
    /// on screen than its label and the two stops at its ends has no room on it), else, where nothing near is clear, the place it
    /// covers least.
    private func placeLabel(_ label: Label, scale: Double, turned: Bool, solid: ObstacleGrid) -> Placement {
        let preferred = Placement(index: label.index, x: label.preferred.x, y: label.preferred.y)
        func covered(_ x: Double, _ y: Double) -> Double { solid.overlap(rect(x, y, label.box, scale: scale, turned: turned)) }
        var best = (area: covered(preferred.x, preferred.y), at: preferred)
        guard best.area > 0, label.path.count >= 2 else { return preferred }
        // Arclength along the path, and the arclength of the point nearest the middle of the leg.
        var along = [0.0]
        for i in 1..<label.path.count { along.append(along[i - 1] + hypot(label.path[i].x - label.path[i - 1].x, label.path[i].y - label.path[i - 1].y)) }
        let total = along[along.count - 1]
        guard total > 0 else { return preferred }
        func at(_ s: Double) -> (x: Double, y: Double, tx: Double, ty: Double) {
            let s = min(max(s, 0), total)
            var i = 1
            while i < along.count - 1, along[i] < s { i += 1 }
            let a = label.path[i - 1], b = label.path[i]
            let len = max(along[i] - along[i - 1], .leastNonzeroMagnitude), t = (s - along[i - 1]) / len
            return (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, (b.x - a.x) / len, (b.y - a.y) / len)
        }
        var middle = 0.0, nearest = Double.infinity
        for i in 1..<label.path.count {
            let a = label.path[i - 1], b = label.path[i], dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
            let t = l2 > 0 ? min(max(((label.preferred.x - a.x) * dx + (label.preferred.y - a.y) * dy) / l2, 0), 1) : 0
            let d = hypot(a.x + dx * t - label.preferred.x, a.y + dy * t - label.preferred.y)
            if d < nearest { nearest = d; middle = along[i - 1] + t * (along[i] - along[i - 1]) }
        }
        /// Tries a place; true when it is clear, and so the one to take.
        func tries(_ x: Double, _ y: Double) -> Bool {
            let area = covered(x, y)
            if area < best.area { best = (area, Placement(index: label.index, x: x, y: y)) }
            return area == 0
        }
        // Along the leg, from the middle outwards, every `step` points, to either end.
        let step = Self.labelStep / scale
        let steps = min(Int((total / step).rounded(.up)), Self.labelSearchLimit)
        for k in stride(from: 1, through: steps, by: 1) {
            for sign in [1.0, -1.0] {
                let s = middle + sign * Double(k) * step
                guard s >= 0, s <= total else { continue }
                let p = at(s)
                if tries(p.x, p.y) { return best.at }
            }
        }
        // Beside the leg: farther out a step at a time, either side, sliding a little along it.
        let m = at(middle)
        let slide = min(steps, Self.labelSlideSteps)
        for d in stride(from: Self.labelStep, through: Self.labelBesideLimit, by: Self.labelStep) {
            for k in 0...slide {
                for sign in [1.0, -1.0] {
                    let p = at(middle + sign * Double(k) * step)
                    for side in [1.0, -1.0] where tries(p.x - side * m.ty * d / scale, p.y + side * m.tx * d / scale) { return best.at }
                }
            }
        }
        return best.at
    }

    /// How far apart the places a label tries are, how far off its leg it may go, and how many steps it slides along while it does.
    private static let labelStep = 6.0
    private static let labelBesideLimit = 240.0
    private static let labelSlideSteps = 20
    private static let labelSearchLimit = 400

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

    /// A trip stop and its cluster, a capsule 32 high that is as wide as its numbers: the widest label's (`StopClusterLabel.widest`),
    /// through the same `PinContent` the artwork is sized from, so the footprint is never narrower than a capsule that is drawn.
    private static func stopFootprint(otherDay: Bool, factor: Double) -> PinClusterer.Footprint {
        footprint(of: [PinContent(kind: .stop(number: 1, role: .stop, otherDay: otherDay)),
                       PinContent(kind: .stopCluster(StopClusterLabel.widest, otherDay: otherDay))], factor: factor)
    }

    /// What a lone place of each family covers (its own picture, not its cluster's): the circle of a stop, the plate of a result.
    static func singles(factor: Double) -> [String: PinClusterer.Footprint] {
        let result = PinContent.Result(score: 100, window: nil, timeText: nil, lowConfidence: false, saved: true)
        return [
            "result": footprint(of: [PinContent(kind: .result(result))], factor: factor),
            "saved": footprint(of: [PinContent(kind: .saved(symbol: "mappin", ownSpot: false))], factor: factor),
            "stop": footprint(of: [PinContent(kind: .stop(number: 1, role: .stop, otherDay: false))], factor: factor),
            "stop-dim": footprint(of: [PinContent(kind: .stop(number: 1, role: .stop, otherDay: true))], factor: factor),
        ]
    }

    /// Every family the flattener names, and what its members and its cluster look like (unselected: a selected place never clusters).
    static func all(factor: Double) -> [String: PinClusterer.Footprint] {
        let result = PinContent.Result(score: 100, window: nil, timeText: nil, lowConfidence: false, saved: true)
        return [
            "result": footprint(of: [PinContent(kind: .result(result)), PinContent(kind: .cluster(.result, count: 2, bestScore: 100))], factor: factor),
            "saved": footprint(of: [PinContent(kind: .saved(symbol: "mappin", ownSpot: false)), PinContent(kind: .cluster(.saved, count: 2, bestScore: nil))], factor: factor),
            "stop": stopFootprint(otherDay: false, factor: factor),
            "stop-dim": stopFootprint(otherDay: true, factor: factor),
        ]
    }
}
