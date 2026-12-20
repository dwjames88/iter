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
///   `removeAnnotations` and one `addAnnotations` on the main thread). The level of the camera's bucket is always the one shown: a
///   level that is missing is worked out at once. The two buckets next to it are worked out ahead, off the main thread, so a zoom
///   normally finds its level ready; one that arrives after the places changed is thrown away.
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
    /// How many buckets (a quarter of a zoom level each) the clustering may coarsen to fit `maximumHanded` in the visible rect.
    static let maximumCoarsening = 16

    private(set) var places: [AnnotationSpec] = []
    private var placeIndex: [String: Int] = [:]
    private var always: [AnnotationSpec] = []
    private var clusterer = PinClusterer(items: [], footprints: [:])
    private var generation = 0
    private var levels: [Int: PinClusterer.Level] = [:]
    private var pending: Set<Int> = []
    private var wantedBucket: Int?
    private var inner: MKMapRect?
    private var lastCamera: Camera?
    private(set) var statistics = Statistics()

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
        statistics.places = specs.count
        let next = PinClusterer(items: items, footprints: ClusterFootprints.all(factor: sizeFactor), obstacles: obstacles)
        guard next != clusterer else { return }
        clusterer = next
        generation += 1
        levels = [:]
        pending = []
        wantedBucket = nil
        inner = nil
    }

    /// Whether the camera has moved far enough, or across a bucket, for the map to need a new hand-over.
    func needsHandOver(_ camera: Camera?) -> Bool {
        guard let camera else { return lastCamera != nil }
        guard !clusterer.items.isEmpty else { return lastCamera == nil }
        guard PinClusterer.bucket(pointsPerMapPoint: camera.pointsPerMapPoint) == wantedBucket, let inner else { return true }
        return !inner.contains(camera.visible)
    }

    // MARK: Hand-over

    /// The specs MapKit should hold for this camera. With no camera (the map has no size yet) only what never clusters is handed
    /// over: nothing can be drawn until the size arrives, and the size arriving hands over again.
    func handOver(_ camera: Camera?) -> [AnnotationSpec] {
        statistics.handOvers += 1
        lastCamera = camera
        guard let camera, !clusterer.items.isEmpty else {
            wantedBucket = nil
            inner = nil
            statistics.handed = always.count
            return always
        }
        let wanted = PinClusterer.bucket(pointsPerMapPoint: camera.pointsPerMapPoint)
        wantedBucket = wanted
        var level = levels[wanted] ?? computeOnMain(wanted)

        let size = camera.visible.size
        var chosen: [PinClusterer.Group] = []
        var margin = 0.5
        var coarsened = 0
        var padding = MKMapSize()
        while true {
            // The window is the visible rect grown by the margin, and at least by how far a member can be from the seed its group is
            // drawn at, so a place in view is never in a group drawn off the window.
            let scale = PinClusterer.scale(ofBucket: level.bucket)
            padding = MKMapSize(width: max(size.width * margin, clusterer.largest.width / scale),
                                height: max(size.height * margin, clusterer.largest.height / scale))
            let window = camera.visible.insetBy(dx: -padding.width, dy: -padding.height)
            chosen = PinClusterer.groups(of: level, in: window)
            if chosen.count + always.count <= Self.maximumHanded || coarsened == Self.maximumCoarsening { break }
            if margin > 0 { margin = margin > 0.25 ? 0.25 : 0; continue }
            // Even the visible rect holds too many groups: cluster more coarsely (larger footprints in map space), never drop.
            coarsened += 1
            statistics.coarsened += 1
            level = levels[level.bucket - 1] ?? computeOnMain(level.bucket - 1)
        }
        // Hand over again when the viewport comes within half the margin of the window's edge.
        inner = camera.visible.insetBy(dx: -padding.width / 2, dy: -padding.height / 2)
        for b in [level.bucket - 1, level.bucket + 1] where levels[b] == nil { request(b) }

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

    /// Works a level out off the main thread, to be there when the camera crosses into its bucket. It is kept only if the places
    /// have not changed meanwhile.
    private func request(_ bucket: Int) {
        guard !pending.contains(bucket) else { return }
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
    }

    /// Keeps the levels near the camera's; a zoom far away works them out again.
    private func store(_ level: PinClusterer.Level) {
        levels[level.bucket] = level
        if levels.count > 9, let centre = wantedBucket {
            for b in levels.keys where abs(b - centre) > 4 { levels[b] = nil }
        }
    }
}
