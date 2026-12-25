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
    /// Where the picture lies among pictures that overlap it (`MKAnnotationViewZPriority`, 0 to 1000): the selected one, and what always
    /// comes to the front, above everything; the rest at MapKit's default, in the order MapKit is handed them.
    var zOrder: Float { raisesToFront ? 1000 : 500 }
}
