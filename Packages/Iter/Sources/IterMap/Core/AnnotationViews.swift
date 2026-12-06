import Foundation
import IterFeatures
import MapKit

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Where an annotation view gets its image: the controller's cache.
@MainActor
protocol PinImageSource: AnyObject {
    func renderedPin(for content: PinContent) -> RenderedPin
}

/// Every annotation view is this one `MKAnnotationView` subclass whose `image` is a cached bitmap (DESIGN.md 3.2). Views are
/// dequeued by the reuse identifier of their family, so a result pin's view is only ever reused for another result pin.
/// It draws nothing itself and carries no SwiftUI view.
@MainActor
final class IterAnnotationView: MKAnnotationView {
    /// Counts the views MapKit had to make, against `PinReuseStatistics.requests`: the gap is what reuse saved.
    static var created = 0

    weak var source: (any PinImageSource)?

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        Self.created += 1
        canShowCallout = false
    }

    required init?(coder: NSCoder) { fatalError("IterAnnotationView is made in code") }

    override func prepareForDisplay() {
        super.prepareForDisplay()
        configure()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        image = nil
    }

    /// Reads the annotation and sets everything MapKit looks at: the image and its anchor, the clustering identifier, the
    /// priority, the layer order and the accessibility label.
    func configure() {
        guard let source else { return }
        if let pin = annotation as? IterAnnotation {
            let spec = pin.spec
            apply(source.renderedPin(for: spec.content), content: spec.content)
            clusteringIdentifier = spec.clusteringIdentifier
            displayPriority = MKFeatureDisplayPriority(rawValue: Float(spec.priority.rawValue))
            zPriority = spec.raisesToFront ? .max : .defaultUnselected
            isDraggable = spec.isDraggable
            isEnabled = spec.isSelectable
            setAccessibility(label: spec.title, isElement: spec.isSelectable || !spec.title.isEmpty)
        } else if let cluster = annotation as? MKClusterAnnotation {
            let members = cluster.memberSpecs
            guard let content = ClusterSummary.content(for: members) else { return }
            apply(source.renderedPin(for: content), content: content)
            // A cluster is never itself clustered, and sits below the pins it replaces only by priority.
            clusteringIdentifier = nil
            displayPriority = .required
            zPriority = .defaultUnselected
            isDraggable = false
            isEnabled = true
            setAccessibility(label: ClusterSummary.accessibilityTitle(for: members, content: content), isElement: true)
        }
    }

    private func apply(_ rendered: RenderedPin, content: PinContent) {
        image = rendered.image
        centerOffset = rendered.centerOffset
        switch content.kind {
        case .saved, .dropped, .stop, .legDirection, .cluster(.saved, _, _), .cluster(.stop, _, _), .cluster(.stopOtherDay, _, _):
            collisionMode = .circle
        default:
            collisionMode = .rectangle
        }
    }

    private func setAccessibility(label: String, isElement: Bool) {
        #if canImport(UIKit)
        isAccessibilityElement = isElement
        accessibilityLabel = label
        accessibilityTraits = .button
        #else
        setAccessibilityElement(isElement)
        setAccessibilityLabel(label)
        setAccessibilityRole(.button)
        #endif
    }

    #if canImport(UIKit)
    /// iOS touch targets are at least 44 × 44 with the bitmap centred (A1): the view's bounds stay the bitmap's, and the area that
    /// answers a touch grows to 44 on each side that is smaller.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let b = bounds
        let dx = max(0, (PinMetrics.touchTarget - b.width) / 2)
        let dy = max(0, (PinMetrics.touchTarget - b.height) / 2)
        return b.insetBy(dx: -dx, dy: -dy).contains(point)
    }
    #endif
}
