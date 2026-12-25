import Foundation
import IterFeatures
import IterModel

/// How MapKit ranks an annotation when two collide (`MKFeatureDisplayPriority`), as a value.
enum AnnotationPriority: Int, Hashable, Sendable {
    case low = 250
    case high = 750
    case required = 1000
}

/// One annotation, as a value: everything the map host needs to make or update an `MKAnnotation` and its view. Specs are computed
/// from the layers and the selection, and diffed by `id`, so an update touches only what changed (DESIGN.md 3.1).
struct AnnotationSpec: Hashable, Sendable {
    var id: String
    var coordinate: Coordinate
    var content: PinContent
    /// What VoiceOver reads ("Mesa Arch, sunrise 7:24 AM tomorrow, score 58, Good"). `annotation.title`; no callout is shown.
    var title: String
    /// What tapping it selects; nil for labels and direction marks, which are not selectable.
    var selection: MapSelection?
    /// The family `PinClusterer` groups it with when pictures would collide ("result", "saved", "stop", "stop-dim"); nil never
    /// clusters. Different families never merge (3.3). MapKit never sees it: MapKit's own clustering is not used.
    var clusterFamily: String?
    var priority: AnnotationPriority
    /// The selected annotation is drawn above everything else.
    var raisesToFront: Bool
    var isDraggable: Bool
    /// For a cluster the clusterer made: the ids of the places in it. A tap zooms to them (3.3 point 4).
    var clusterMembers: [String]? = nil
    /// For a leg label: the leg's path. The label sits at `coordinate`, the middle of the leg, and the clusterer moves it along the
    /// path, or beside it, where something else is drawn at the middle (`PinClusterer.placeLabel`).
    var slidesAlong: [Coordinate]? = nil
    /// For a leg's label and direction mark: the annotation ids of the stops at its ends. When both are in one cluster the leg is not
    /// drawn, and neither are they (`ClusterEngine`).
    var legStops: [UUID]? = nil

    var isSelectable: Bool { selection != nil || clusterMembers != nil }
    var isCluster: Bool { clusterMembers != nil }
}

/// What turning one set of specs into the next involves.
struct AnnotationChanges: Equatable {
    var added: [AnnotationSpec] = []
    var removed: [String] = []
    /// Same id, different spec. `moved` only (a new coordinate) is the cheap case.
    var updated: [AnnotationSpec] = []

    var isEmpty: Bool { added.isEmpty && removed.isEmpty && updated.isEmpty }
}

enum AnnotationDiff {
    /// Added, removed and changed specs between `old` (by id) and `new`. Unchanged specs are not in the result. Linear in the sizes.
    static func changes(from old: [String: AnnotationSpec], to new: [AnnotationSpec]) -> AnnotationChanges {
        var changes = AnnotationChanges()
        var seen = Set<String>()
        seen.reserveCapacity(new.count)
        for spec in new {
            seen.insert(spec.id)
            if let previous = old[spec.id] {
                if previous != spec { changes.updated.append(spec) }
            } else {
                changes.added.append(spec)
            }
        }
        if seen.count != old.count || !old.keys.allSatisfy(seen.contains) {
            changes.removed = old.keys.filter { !seen.contains($0) }.sorted()
        }
        return changes
    }
}

extension AnnotationSpec {
    /// Where the picture lies among pictures that overlap it (`MKAnnotationViewZPriority`, 0 to 1000; MapKit's own default is 500). Fixed by
    /// what the picture is, never by the order MapKit was handed it or by where it is on the map, so two pictures that must lie on each other
    /// (a stop named at its own place beside another's: 25 December, "truth over tidiness") are drawn the same way at every redraw:
    /// - the selected picture, and what always comes to the front, on top of everything (1000);
    /// - the open trip's stops of the selected day (550 down to 510: a stop's number, a tenth less for each, so the earlier stop is on top;
    ///   a capsule has its first stop's number), then the other days' stops (505 down to 501), both above saved places, results and
    ///   everything else on the map (500): a saved place never hides a number of the trip;
    /// - the rest at the default.
    var zOrder: Float {
        if raisesToFront { return 1000 }
        let number: Int, otherDay: Bool
        switch content.kind {
        case .stop(let n, _, let other): (number, otherDay) = (n, other)
        case .stopCluster(let label, let other):
            number = min(label.numbers.first ?? .max, label.bridges.first ?? .max, label.hasStart ? 0 : .max)
            otherDay = other
        default: return 500
        }
        let n = Float(min(max(number == .max ? 0 : number, 0), 400))
        return otherDay ? 505 - 0.01 * n : 550 - 0.1 * n
    }
}
