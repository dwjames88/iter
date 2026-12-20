import CoreGraphics
import Foundation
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
///   `removeAnnotations` and one `addAnnotations` on the main thread). The levels next to the shown one are worked out ahead, off the
///   main thread, so a zoom normally finds its level ready. A level that is not ready is worked out off the main thread while the
///   old one stays (unless the places are few enough to do it at once); one that arrives after the places changed is thrown away,
///   and one for a bucket the camera has left is kept for later but not shown.
/// - Things that never cluster (the selected pin, labels, direction marks, the dropped pin) are always handed over.
@MainActor
final class ClusterEngine {
    struct Camera {
        var visible: MKMapRect
        var pointsPerMapPoint: Double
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
    /// Up to this many clustering places a missing level is worked out on the main thread at once: measured at well under a
    /// millisecond for 2,000 in Release (MAP-PERF.md). Above it, off the main thread.
    var synchronousLimit = 4_000
    /// Called when a level worked out off the main thread is the one the camera needs.
    var onLevelReady: (() -> Void)?

    private(set) var places: [AnnotationSpec] = []
    private var placeIndex: [String: Int] = [:]
    private var always: [AnnotationSpec] = []
    private var clusterer = PinClusterer(items: [], footprints: [:])
    private var generation = 0
    private var levels: [Int: PinClusterer.Level] = [:]
    private var pending: Set<Int> = []
    private(set) var shownBucket: Int?
    private var wantedBucket: Int?
    private var inner: MKMapRect?
    private var lastCamera: Camera?
    private(set) var statistics = Statistics()

    /// The place spec with this id, for a cluster tap.
    func place(id: String) -> AnnotationSpec? { placeIndex[id].map { places[$0] } }

    // MARK: Inputs

    /// New places (or a new pin size): a new generation, every cached level and every level in flight forgotten. `box` says what an
    /// annotation that never clusters covers (the controller measures its bitmap), so clusters keep off it.
    func setPlaces(_ specs: [AnnotationSpec], sizeFactor: Double, box: (AnnotationSpec) -> PinClusterer.Box? = { _ in nil }) {
        places = specs
        placeIndex = Dictionary(specs.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        always = specs.filter { $0.clusterFamily == nil }
        // Seeding order: `.required` first, then `.high`, then the rest, each in the flattener's order (results by rank).
        let clustering = specs.indices.filter { specs[$0].clusterFamily != nil }
            .sorted { (specs[$0].priority.rawValue, -$0) > (specs[$1].priority.rawValue, -$1) }
        let items = clustering.map { i in
            PinClusterer.Item(index: i, family: specs[i].clusterFamily!, coordinate: MapKitBridge.coordinate(specs[i].coordinate))
        }
        let obstacles = always.compactMap { spec -> PinClusterer.Obstacle? in
            guard let b = box(spec) else { return nil }
            let p = MKMapPoint(MapKitBridge.coordinate(spec.coordinate))
            return PinClusterer.Obstacle(x: p.x, y: p.y, box: b, keepsEveryFamilyClear: spec.raisesToFront)
        }
        clusterer = PinClusterer(items: items, footprints: ClusterFootprints.all(factor: sizeFactor), obstacles: obstacles)
        generation += 1
        levels = [:]
        pending = []
        shownBucket = nil
        wantedBucket = nil
        inner = nil
        statistics.places = specs.count
    }

    /// Whether the camera has moved far enough, or across a bucket, for the map to need a new hand-over.
    func needsHandOver(_ camera: Camera?) -> Bool {
        guard let camera else { return lastCamera != nil }
        guard !clusterer.items.isEmpty else { return lastCamera == nil }
        let bucket = PinClusterer.bucket(pointsPerMapPoint: camera.pointsPerMapPoint)
        if bucket != shownBucket {
            // Waiting for that level off the main thread: nothing to do until it arrives, unless the viewport has also moved away.
            if bucket == wantedBucket, pending.contains(bucket), let inner, inner.contains(camera.visible) { return false }
            return true
        }
        guard let inner else { return true }
        return !inner.contains(camera.visible)
    }

    // MARK: Hand-over

    /// The specs MapKit should hold for this camera. With no camera (the map has no size yet) nothing clusters and every place is
    /// handed over; MapKit makes views only for what is visible, so nothing is drawn until the size arrives.
    func handOver(_ camera: Camera?) -> [AnnotationSpec] {
        statistics.handOvers += 1
        lastCamera = camera
        guard let camera, !clusterer.items.isEmpty else {
            shownBucket = nil
            inner = nil
            statistics.handed = places.count
            return places
        }
        let wanted = PinClusterer.bucket(pointsPerMapPoint: camera.pointsPerMapPoint)
        wantedBucket = wanted
        var level: PinClusterer.Level
        if let ready = levels[wanted] {
            level = ready
        } else if clusterer.items.count <= synchronousLimit || shownBucket == nil {
            level = computeOnMain(wanted)
        } else if let shown = shownBucket, let old = levels[shown] {
            request(wanted)
            level = old
        } else {
            level = computeOnMain(wanted)
        }

        let size = camera.visible.size
        var chosen: [PinClusterer.Group] = []
        var margin = 0.5
        while true {
            let window = camera.visible.insetBy(dx: -size.width * margin, dy: -size.height * margin)
            chosen = PinClusterer.groups(of: level, in: window)
            if chosen.count + always.count <= Self.maximumHanded { break }
            if margin > 0 { margin = margin > 0.25 ? 0.25 : 0; continue }
            // Even the visible rect holds too many groups: cluster more coarsely (larger footprints in map space), never drop.
            let coarser = level.bucket - 1
            statistics.coarsened += 1
            level = levels[coarser] ?? computeOnMain(coarser)
            if level.groups.count <= 1 { chosen = PinClusterer.groups(of: level, in: window); break }
        }
        shownBucket = level.bucket
        // Hand over again when the viewport comes within half the margin of the window's edge.
        inner = camera.visible.insetBy(dx: -size.width * margin / 2, dy: -size.height * margin / 2)
        prefetch(around: level.bucket)

        var out = always
        out.reserveCapacity(always.count + chosen.count)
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

    /// A cluster as a spec: drawn where its first (highest-ranked) member is, with the count and the best score, and the ids of
    /// its members for a tap. Its id is its first member's, so a cluster that only gains or loses members is updated in place.
    private func clusterSpec(_ group: PinClusterer.Group) -> AnnotationSpec {
        let seed = places[group.seed]
        var best: Int?
        for m in group.members {
            if case .result(let r) = places[m].content.kind, let s = r.score { best = max(best ?? s, s) }
        }
        let family: PinContent.ClusterFamily = switch group.family {
        case "saved": .saved
        case "stop": .stop
        case "stop-dim": .stopOtherDay
        default: .result
        }
        let content = PinContent(kind: .cluster(family, count: group.count, bestScore: best))
        return AnnotationSpec(id: "cluster:\(seed.id)", coordinate: seed.coordinate, content: content,
                              title: ClusterSummary.accessibilityTitle(for: content), selection: nil, clusterFamily: nil,
                              priority: .required, raisesToFront: false, isDraggable: false,
                              clusterMembers: group.members.map { places[$0].id })
    }

    // MARK: Levels

    private func computeOnMain(_ bucket: Int) -> PinClusterer.Level {
        let started = CACurrentMediaTime()
        let level = MapSignposts.measure("map.cluster.level") { clusterer.level(bucket: bucket) }
        let ms = (CACurrentMediaTime() - started) * 1000
        statistics.levelsComputed += 1
        statistics.levelsComputedOnMain += 1
        statistics.lastLevelMilliseconds = ms
        statistics.longestMainLevelMilliseconds = max(statistics.longestMainLevelMilliseconds, ms)
        store(level)
        return level
    }

    /// Works a level out off the main thread. It is kept only if the places have not changed meanwhile; it is shown only if the
    /// camera still wants it.
    private func request(_ bucket: Int) {
        guard levels[bucket] == nil, !pending.contains(bucket) else { return }
        pending.insert(bucket)
        let clusterer = self.clusterer
        let generation = self.generation
        Task.detached(priority: .userInitiated) {
            let started = CACurrentMediaTime()
            let level = clusterer.level(bucket: bucket)
            let ms = (CACurrentMediaTime() - started) * 1000
            await MainActor.run { [weak self] in self?.arrived(level, generation: generation, milliseconds: ms) }
        }
    }

    private func arrived(_ level: PinClusterer.Level, generation: Int, milliseconds: Double) {
        guard generation == self.generation else {
            statistics.levelsDiscarded += 1
            return
        }
        pending.remove(level.bucket)
        statistics.levelsComputed += 1
        statistics.lastLevelMilliseconds = milliseconds
        store(level)
        if level.bucket == wantedBucket, level.bucket != shownBucket { onLevelReady?() }
    }

    private func prefetch(around bucket: Int) {
        for b in [bucket - 1, bucket + 1] where levels[b] == nil { request(b) }
    }

    /// Keeps the levels near the shown one; a zoom far away works them out again.
    private func store(_ level: PinClusterer.Level) {
        levels[level.bucket] = level
        if levels.count > 9, let centre = shownBucket ?? wantedBucket {
            for b in levels.keys where abs(b - centre) > 4 { levels[b] = nil }
        }
    }
}
