import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import QuartzCore

/// What the map holds, worked out from every place and the camera: the clusterer's groups at the camera's zoom bucket, near the
/// viewport, as specs MapKit draws without clustering anything itself (DESIGN.md 3.3 point 6; `PinClusterer` says what is
/// guaranteed).
///
/// - **At most `maximumHanded` annotations** (250) go to MapKit. The groups whose drawn position is inside the visible rect grown by
///   half its size on each side are handed over; when that is too many, the margin shrinks, then the clustering coarsens a bucket at
///   a time. No place is dropped: every place is in one group, and the groups near the viewport are all handed over.
/// - **Panning** hands over again only when the viewport has come within a quarter of its size of the window's edge, and then
///   only the groups that entered or left the window change; membership never does.
/// - **Zooming** across a bucket boundary swaps the level in one pass (the clusters out and their members in, or the reverse, in one
///   `removeAnnotations` and one `addAnnotations` on the main thread). The level of the camera's bucket is always the one shown: a
///   level that is missing is worked out at once. The two buckets next to it are worked out ahead, off the main thread, so a zoom
///   normally finds its level ready; one that arrives after the places changed is thrown away.
/// - Things that never cluster (the selected pin, labels, direction marks, the dropped pin) are always handed over.
@MainActor
final class ClusterEngine {
    struct Camera {
        var visible: MKMapRect
        /// The scale pictures are kept apart at: the smallest points per map point anywhere on screen.
        var pointsPerMapPoint: Double
        /// The map is turned or tilted, so a picture's footprint on the ground is not its box (`PinClusterer.level(bucket:turned:)`).
        var turned = false

        var key: PinClusterer.LevelKey { PinClusterer.LevelKey(bucket: PinClusterer.bucket(pointsPerMapPoint: pointsPerMapPoint), turned: turned) }
    }

    struct Statistics: Equatable, Sendable {
        var levelsComputed = 0
        var levelsComputedOnMain = 0
        var lastLevelMilliseconds = 0.0
        var longestMainLevelMilliseconds = 0.0
        var levelsDiscarded = 0
        var handOvers = 0
        var handed = 0
        var places = 0
        var coarsened = 0
    }

    static let maximumHanded = 250
    /// How many buckets (a quarter of a zoom level each) the clustering may coarsen to fit `maximumHanded` in the visible rect.
    static let maximumCoarsening = 16

    private(set) var places: [AnnotationSpec] = []
    private var placeIndex: [String: Int] = [:]
    private var always: [AnnotationSpec] = []
    /// Where each of `always` is in `places`, so a label the level moved can be found.
    private var alwaysIndex: [Int: Int] = [:]
    private(set) var hasStops = false
    private(set) var clusterer = PinClusterer(items: [], footprints: [:])
    private(set) var sizeFactor = 1.0
    /// The stops under a cluster's picture, by level (`refined`).
    private var underByLevel: [PinClusterer.LevelKey: [UUID: StopCluster]] = [:]
    private var generation = 0
    private var levels: [PinClusterer.LevelKey: PinClusterer.Level] = [:]
    private var pending: Set<PinClusterer.LevelKey> = []
    private var wanted: PinClusterer.LevelKey?
    private var inner: MKMapRect?
    private var lastCamera: Camera?
    private(set) var statistics = Statistics()

    /// A cluster of trip stops as the route sees it: where it is drawn, so the legs of the stops in it end there.
    struct StopCluster: Equatable, Sendable {
        var id: String
        var coordinate: Coordinate
    }

    /// The clusters of two or more trip stops at the camera's level, by the stop in them. A leg's end that is one of these lies
    /// under the cluster's picture, not at its own coordinate; a leg whose two ends are in one cluster is not drawn.
    private(set) var stopClusters: [UUID: StopCluster] = [:]

    /// The place spec with this id, for a cluster tap.
    func place(id: String) -> AnnotationSpec? { placeIndex[id].map { places[$0] } }

    // MARK: Inputs

    /// New places (or a new pin size). If what decides the groups changed (which places cluster, where, the pin size, what is in the
    /// way), a new generation: every cached level and every level in flight is forgotten. A score arriving, or a name, changes only
    /// the pictures, and keeps the levels. `box` says what an annotation that never clusters covers (the controller measures its
    /// bitmap), so clusters keep off it.
    func setPlaces(_ specs: [AnnotationSpec], sizeFactor: Double, box: (AnnotationSpec) -> PinClusterer.Box? = { _ in nil }) {
        places = specs
        placeIndex = Dictionary(specs.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let alwaysIndices = specs.indices.filter { specs[$0].clusterFamily == nil }
        hasStops = specs.contains { $0.clusterFamily == "stop" || $0.clusterFamily == "stop-dim" }
        always = alwaysIndices.map { specs[$0] }
        alwaysIndex = Dictionary(uniqueKeysWithValues: alwaysIndices.enumerated().map { ($0.element, $0.offset) })
        // Seeding order: `.required` first, then `.high`, then the rest, each in the flattener's order (results by rank).
        let clustering = specs.indices.filter { specs[$0].clusterFamily != nil }
            .sorted { (specs[$0].priority.rawValue, -$0) > (specs[$1].priority.rawValue, -$1) }
        let items = clustering.map { i in
            PinClusterer.Item(index: i, family: specs[i].clusterFamily!, coordinate: MapKitBridge.coordinate(specs[i].coordinate))
        }
        var obstacles: [PinClusterer.Obstacle] = []
        var labels: [PinClusterer.Label] = []
        for i in alwaysIndices {
            let spec = specs[i]
            guard let b = box(spec) else { continue }
            let p = MKMapPoint(MapKitBridge.coordinate(spec.coordinate))
            if let path = spec.slidesAlong {
                labels.append(PinClusterer.Label(index: i, preferred: .init(x: p.x, y: p.y), path: path.map {
                    let q = MKMapPoint(MapKitBridge.coordinate($0))
                    return .init(x: q.x, y: q.y)
                }, box: b))
            } else {
                obstacles.append(PinClusterer.Obstacle(x: p.x, y: p.y, box: b, keepsEveryFamilyClear: spec.raisesToFront,
                                                       yieldsToLabels: spec.priority != .required))
            }
        }
        statistics.places = specs.count
        self.sizeFactor = sizeFactor
        var stopFacts: [Int: StopFact] = [:]
        for item in items where PinClusterer.stopFamilies.contains(item.family) {
            if case .stop(let number, let role, _) = specs[item.index].content.kind { stopFacts[item.index] = StopFact(number: number, role: role) }
        }
        let next = PinClusterer(items: items, footprints: ClusterFootprints.all(factor: sizeFactor), obstacles: obstacles, labels: labels,
                                singles: ClusterFootprints.singles(factor: sizeFactor), stopFacts: stopFacts, sizeFactor: sizeFactor)
        guard next != clusterer else { return }
        clusterer = next
        generation += 1
        levels = [:]
        underByLevel = [:]
        pending = []
        wanted = nil
        inner = nil
    }

    /// Whether the camera has moved far enough, or across a bucket, for the map to need a new hand-over.
    func needsHandOver(_ camera: Camera?) -> Bool {
        guard let camera else { return lastCamera != nil }
        guard !clusterer.isEmpty else { return lastCamera == nil }
        guard camera.key == wanted, let inner else { return true }
        return !inner.contains(camera.visible)
    }

    // MARK: Hand-over

    /// The specs MapKit should hold for this camera. With no camera (the map has no size yet) only what never clusters is handed
    /// over: nothing can be drawn until the size arrives, and the size arriving hands over again.
    func handOver(_ camera: Camera?) -> [AnnotationSpec] {
        statistics.handOvers += 1
        lastCamera = camera
        guard let camera, !clusterer.isEmpty else {
            wanted = nil
            inner = nil
            stopClusters = [:]
            statistics.handed = always.count
            return always
        }
        wanted = camera.key
        var level = levels[camera.key] ?? computeOnMain(camera.key)

        let size = camera.visible.size
        var chosen: [PinClusterer.Group] = []
        var margin = 0.5
        var coarsened = 0
        var padding = MKMapSize()
        while true {
            // The window is the visible rect grown by the margin, and at least by how far a member can be from the seed its group is
            // drawn at, so a place in view is never in a group drawn off the window.
            let scale = PinClusterer.scale(ofBucket: level.bucket)
            let reach = camera.turned ? 2 * clusterer.largest.reach : nil
            padding = MKMapSize(width: max(size.width * margin, (reach ?? clusterer.largest.width) / scale),
                                height: max(size.height * margin, (reach ?? clusterer.largest.height) / scale))
            let window = camera.visible.insetBy(dx: -padding.width, dy: -padding.height)
            chosen = PinClusterer.groups(of: level, in: window)
            if chosen.count + always.count <= Self.maximumHanded || coarsened == Self.maximumCoarsening { break }
            if margin > 0 { margin = margin > 0.25 ? 0.25 : 0; continue }
            // Even the visible rect holds too many groups: cluster more coarsely (larger footprints in map space), never drop.
            coarsened += 1
            statistics.coarsened += 1
            let coarser = PinClusterer.LevelKey(bucket: level.bucket - 1, turned: camera.turned)
            level = levels[coarser] ?? computeOnMain(coarser)
        }
        // Hand over again when the viewport comes within half the margin of the window's edge.
        inner = camera.visible.insetBy(dx: -padding.width / 2, dy: -padding.height / 2)
        for b in [level.bucket - 1, level.bucket + 1] {
            let next = PinClusterer.LevelKey(bucket: b, turned: camera.turned)
            if levels[next] == nil { request(next) }
        }

        stopClusters = underByLevel[level.key] ?? [:]
        var out = always
        out.reserveCapacity(always.count + chosen.count)
        for label in level.labels {
            if let slot = alwaysIndex[label.index] { out[slot].coordinate = MapKitBridge.coordinate(MKMapPoint(x: label.x, y: label.y).coordinate) }
        }
        // A leg between two stops of one cluster is not drawn, so neither are its label and its direction mark.
        out.removeAll { spec in
            guard let ends = spec.legStops, ends.count == 2, let a = stopClusters[ends[0]], let b = stopClusters[ends[1]] else { return false }
            return a.id == b.id
        }
        for group in chosen {
            if group.count == 1 {
                // `.required`: the clusterer has already kept it clear of everything it must not cover, and MapKit hides a
                // lower-priority view that comes within several points of a `.required` one even when the two do not touch (measured
                // in the probe: hidden views 1 to 14 pt clear of their neighbours). A place MapKit hid would be a place dropped.
                var single = places[group.seed]
                single.priority = .required
                out.append(single)
            } else {
                out.append(clusterSpec(group))
            }
        }
        statistics.handed = out.count
        return out
    }

    /// One picture of the camera at a zoom bucket: where it is drawn (map points), what it looks like, and which of the coordinates it
    /// was asked for it stands for.
    struct Picture {
        var point: MKMapPoint
        var content: PinContent
        var covers: [Coordinate]
    }

    /// The pictures the camera draws at `bucket` for the places at `coordinates` (`MapController.fitTarget`): one for each group that
    /// holds one of them, a lone place being its own, and one for each annotation that never clusters (the selected pin). The level is
    /// the one the map would draw at that zoom, worked out now if it is not at hand.
    func pictures(bucket: Int, turned: Bool, at coordinates: Set<Coordinate>) -> [Picture] {
        var out: [Picture] = []
        let level = levels[PinClusterer.LevelKey(bucket: bucket, turned: turned)] ?? computeOnMain(PinClusterer.LevelKey(bucket: bucket, turned: turned))
        for group in level.groups {
            let covered = group.members.map { places[$0].coordinate }.filter(coordinates.contains)
            guard !covered.isEmpty else { continue }
            let spec = group.count == 1 ? places[group.seed] : clusterSpec(group)
            out.append(Picture(point: MKMapPoint(x: group.x, y: group.y), content: spec.content, covers: covered))
        }
        for spec in always where coordinates.contains(spec.coordinate) && spec.clusterFamily == nil && spec.slidesAlong == nil {
            out.append(Picture(point: MKMapPoint(MapKitBridge.coordinate(spec.coordinate)), content: spec.content, covers: [spec.coordinate]))
        }
        return out
    }

    /// A cluster as a spec: drawn where its first (highest-ranked) member is, with the count and the best score, and the ids of
    /// its members for a tap. Its id is its first member's, so a cluster that only gains or loses members is updated in place.
    func clusterSpec(_ group: PinClusterer.Group) -> AnnotationSpec {
        let seed = places[group.seed]
        var best: Int?
        for m in group.members {
            if case .result(let r) = places[m].content.kind, let s = r.score { best = max(best ?? s, s) }
        }
        let content: PinContent
        switch group.family {
        case "stop", "stop-dim":
            // The numbers of its stops, not how many (3.3): a count would read as a stop's own number.
            let members = group.members.compactMap { m -> (number: Int, role: StopPin.Role)? in
                if case .stop(let number, let role, _) = places[m].content.kind { return (number, role) }
                return nil
            }
            content = PinContent(kind: .stopCluster(StopClusterLabel(members: members), otherDay: group.family == "stop-dim"))
        case "saved": content = PinContent(kind: .cluster(.saved, count: group.count, bestScore: best))
        default: content = PinContent(kind: .cluster(.result, count: group.count, bestScore: best))
        }
        return AnnotationSpec(id: "cluster:\(seed.id)", coordinate: seed.coordinate, content: content,
                              title: ClusterSummary.accessibilityTitle(for: content), selection: nil, clusterFamily: nil,
                              priority: .required, raisesToFront: false, isDraggable: false,
                              clusterMembers: group.members.map { places[$0].id })
    }

    // MARK: Levels

    private func computeOnMain(_ key: PinClusterer.LevelKey) -> PinClusterer.Level {
        let started = CACurrentMediaTime()
        let raw = MapSignposts.measure("map.cluster.level") { clusterer.level(bucket: key.bucket, turned: key.turned) }
        let ms = (CACurrentMediaTime() - started) * 1000
        statistics.levelsComputed += 1
        statistics.levelsComputedOnMain += 1
        statistics.lastLevelMilliseconds = ms
        statistics.longestMainLevelMilliseconds = max(statistics.longestMainLevelMilliseconds, ms)
        return store(raw)
    }

    /// Works a level out off the main thread, to be there when the camera crosses into its bucket. It is kept only if the places
    /// have not changed meanwhile.
    private func request(_ key: PinClusterer.LevelKey) {
        guard !pending.contains(key) else { return }
        pending.insert(key)
        let clusterer = self.clusterer
        let generation = self.generation
        Task.detached(priority: .userInitiated) {
            let started = CACurrentMediaTime()
            let level = clusterer.level(bucket: key.bucket, turned: key.turned)
            let ms = (CACurrentMediaTime() - started) * 1000
            await MainActor.run { [weak self] in self?.arrived(level, generation: generation, milliseconds: ms) }
        }
    }

    private func arrived(_ level: PinClusterer.Level, generation: Int, milliseconds: Double) {
        guard generation == self.generation else {
            statistics.levelsDiscarded += 1
            return
        }
        pending.remove(level.key)
        statistics.levelsComputed += 1
        statistics.lastLevelMilliseconds = milliseconds
        store(level)
    }

    /// Keeps the levels near the camera's, in the camera's mode; a zoom far away, or a turn, works them out again.
    @discardableResult
    private func store(_ level: PinClusterer.Level) -> PinClusterer.Level {
        levels[level.key] = level
        underByLevel[level.key] = underCapsules(of: level)
        if levels.count > 9, let wanted {
            for key in levels.keys where key.turned != wanted.turned || abs(key.bucket - wanted.bucket) > 4 {
                levels[key] = nil
                underByLevel[key] = nil
            }
        }
        return level
    }
}

extension ClusterEngine.Camera {
    /// The camera for a map view `size` points across, from the map's own projection (`coordinate` is `convert(_:toCoordinateFrom:)`)
    /// and the heading and pitch it reports. Not from `visibleMapRect` alone: on the iPhone that is 18 % narrower than what is drawn
    /// (measured), and under pitch it is a bounding box of a trapezoid.
    ///
    /// - North up and flat: the rect is the bounds of the four corners, and the scale is the smallest of their edges' (points per map
    ///   point), so the same everywhere on screen.
    /// - Turned or tilted: the scale is the smallest the projection has anywhere on screen, taken at nine points of the view as the
    ///   smallest singular value of the map point per screen point matrix (at 60 degrees of pitch it is a third of the scale at the
    ///   centre, at the far edge), and `turned` makes the clusterer take every picture as the circle through its corners, which
    ///   holds it however the map is turned, so no picture lies on another wherever it is drawn. The heading does not change the
    ///   scale, so the clusters do not regroup as the map turns; the pitch does, a bucket at a time.
    /// - A corner with no coordinate (above the horizon of a steeply tilted map, where MapKit answers the pole): the rect is
    ///   `visibleMapRect`, which MapKit keeps to what it draws, and the scale is the smallest of the points that have one.
    init?(size: CGSize, heading: Double, pitch: Double, visibleMapRect: MKMapRect, coordinate: (CGPoint) -> CLLocationCoordinate2D) {
        guard size.width > 0, size.height > 0 else { return nil }
        func map(_ p: CGPoint) -> MKMapPoint? {
            let c = coordinate(p)
            // Above the horizon of a steeply tilted map MapKit answers the pole (latitude 90, measured at 75 degrees of pitch), not an
            // invalid coordinate; nothing the projection draws is beyond Web Mercator's 85.05 degrees.
            guard CLLocationCoordinate2DIsValid(c), abs(c.latitude) < 85 else { return nil }
            let m = MKMapPoint(c)
            return m.x.isFinite && m.y.isFinite ? m : nil
        }
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: size.width, y: 0), CGPoint(x: size.width, y: size.height), CGPoint(x: 0, y: size.height)].map(map)
        let turned = abs(heading.remainder(dividingBy: 360)) > 0.5 || pitch > 0.5
        var rect = visibleMapRect
        if corners.allSatisfy({ $0 != nil }) {
            // Corners across the antimeridian come back a world apart: put them on the first one's side.
            let world = MKMapSize.world.width
            let first = corners[0]!
            let xs = corners.map { c in c!.x < first.x - world / 2 ? c!.x + world : (c!.x > first.x + world / 2 ? c!.x - world : c!.x) }
            let ys = corners.map { $0!.y }
            if let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max(), maxX > minX, maxY > minY {
                rect = MKMapRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            }
        }
        var scale = Double.infinity
        if !turned, corners.allSatisfy({ $0 != nil }) {
            let xs = corners.map { $0!.x }, ys = corners.map { $0!.y }
            let edges = [(hypot(xs[1] - xs[0], ys[1] - ys[0]), size.width), (hypot(xs[2] - xs[1], ys[2] - ys[1]), size.height),
                         (hypot(xs[3] - xs[2], ys[3] - ys[2]), size.width), (hypot(xs[0] - xs[3], ys[0] - ys[3]), size.height)]
            scale = edges.map { Double($0.1) / $0.0 }.min() ?? .infinity
        } else {
            // The map points one screen point moves, along each screen axis, at nine points of the view; the larger singular value
            // of that matrix is the most ground a point covers there, so its inverse is the least scale.
            let h = 8.0
            for gx in 0...2 {
                for gy in 0...2 {
                    let p = CGPoint(x: size.width * Double(gx) / 2, y: size.height * Double(gy) / 2)
                    let dx = p.x < size.width / 2 ? h : -h, dy = p.y < size.height / 2 ? h : -h
                    guard let a = map(p), let b = map(CGPoint(x: p.x + dx, y: p.y)), let c = map(CGPoint(x: p.x, y: p.y + dy)) else { continue }
                    let (m00, m10, m01, m11) = ((b.x - a.x) / dx, (b.y - a.y) / dx, (c.x - a.x) / dy, (c.y - a.y) / dy)
                    let trace = m00 * m00 + m10 * m10 + m01 * m01 + m11 * m11, det = m00 * m11 - m01 * m10
                    let largest = ((trace + max(trace * trace - 4 * det * det, 0).squareRoot()) / 2).squareRoot()
                    if largest > 0 { scale = min(scale, 1 / largest) }
                }
            }
        }
        if !scale.isFinite {
            // Nothing could be projected: the visible rect's own width is the only scale left.
            guard rect.size.width > 0, rect.size.width.isFinite else { return nil }
            scale = Double(size.width) / rect.size.width
        }
        guard scale > 0, !rect.isNull, rect.size.width > 0 else { return nil }
        self.init(visible: rect, pointsPerMapPoint: scale, turned: turned)
    }
}
