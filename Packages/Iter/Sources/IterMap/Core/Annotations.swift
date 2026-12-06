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
        return old.content != new.content || old.title != new.title || old.clusteringIdentifier != new.clusteringIdentifier
            || old.priority != new.priority || old.raisesToFront != new.raisesToFront || old.isDraggable != new.isDraggable
    }
}

extension MKClusterAnnotation {
    /// The pin specs of a cluster's members.
    @MainActor
    var memberSpecs: [AnnotationSpec] {
        memberAnnotations.compactMap { ($0 as? IterAnnotation)?.spec }
    }
}

/// What a cluster looks like and says, from its members (DESIGN.md 3.2 "Result cluster", 9 "Map").
enum ClusterSummary {
    static func content(for members: [AnnotationSpec]) -> PinContent? {
        guard let first = members.first else { return nil }
        let family: PinContent.ClusterFamily
        switch first.content.kind {
        case .result: family = .result
        case .saved: family = .saved
        case .stop(_, _, let otherDay): family = otherDay ? .stopOtherDay : .stop
        default: return nil
        }
        let best = members.compactMap { spec -> Int? in
            if case .result(let r) = spec.content.kind { return r.score }
            return nil
        }.max()
        return PinContent(kind: .cluster(family, count: members.count, bestScore: best))
    }

    /// "12 places, best score 80. Double-tap to zoom."
    static func accessibilityTitle(for members: [AnnotationSpec], content: PinContent) -> String {
        guard case .cluster(_, let count, let best) = content.kind else { return "" }
        if let best {
            return String(localized: "\(count) places, best score \(best). Double-tap to zoom.", comment: "VoiceOver label of a map cluster of results")
        }
        return String(localized: "\(count) places. Double-tap to zoom.", comment: "VoiceOver label of a map cluster")
    }
}
