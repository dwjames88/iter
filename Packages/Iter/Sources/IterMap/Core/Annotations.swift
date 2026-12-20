import CoreLocation
import Foundation
import IterFeatures
import IterModel
import MapKit

/// The one annotation class for every pin the map draws. What differs between a result, a saved place, a stop and a label is the
/// `AnnotationSpec` it carries, which the view turns into a bitmap; the class itself is only a coordinate and a title that MapKit
/// can hold. An update replaces the spec in place, so the object (and the view MapKit made for it) survives a score arriving.
@MainActor
final class IterAnnotation: NSObject, @preconcurrency MKAnnotation {
    private(set) var spec: AnnotationSpec
    /// Rises whenever the picture or the ranking changes, so a view that already shows this revision has nothing to do.
    private(set) var revision = 0

    /// KVO-compliant, so MapKit moves the view when it changes.
    @objc dynamic var coordinate: CLLocationCoordinate2D

    var title: String? { spec.title.isEmpty ? nil : spec.title }

    init(spec: AnnotationSpec) {
        self.spec = spec
        coordinate = MapKitBridge.coordinate(spec.coordinate)
        super.init()
    }

    var annotationID: String { spec.id }

    /// Takes the new spec. Returns whether the picture or the ranking changed, so the host knows to refresh the view; a move alone
    /// changes `coordinate` and nothing else.
    @discardableResult
    func apply(_ new: AnnotationSpec) -> Bool {
        let old = spec
        spec = new
        if old.coordinate != new.coordinate { coordinate = MapKitBridge.coordinate(new.coordinate) }
        let changed = old.content != new.content || old.title != new.title || old.priority != new.priority
            || old.raisesToFront != new.raisesToFront || old.isDraggable != new.isDraggable || old.isSelectable != new.isSelectable
        if changed { revision += 1 }
        return changed
    }
}

/// What a cluster says to VoiceOver (DESIGN.md 3.2 "Result cluster", 9 "Map"). The clusters are `PinClusterer`'s; MapKit makes none.
@MainActor
enum ClusterSummary {
    private static let withScore = String(localized: "%lld places, best score %lld. Double-tap to zoom.", comment: "VoiceOver label of a map cluster of results: count, best score")
    private static let withoutScore = String(localized: "%lld places. Double-tap to zoom.", comment: "VoiceOver label of a map cluster: count")

    /// "12 places, best score 80. Double-tap to zoom."
    static func accessibilityTitle(for content: PinContent) -> String {
        if case .stopCluster(let label, _) = content.kind { return label.spoken }
        guard case .cluster(_, let count, let best) = content.kind else { return "" }
        if let best { return String.localizedStringWithFormat(withScore, count, best) }
        return String.localizedStringWithFormat(withoutScore, count)
    }
}
