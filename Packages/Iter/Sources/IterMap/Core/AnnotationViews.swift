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
    /// Rises when the appearance, contrast or text size changes, so views know their image is stale.
    var environmentVersion: Int { get }
}

/// Every annotation view is this one `MKAnnotationView` subclass whose `image` is a cached bitmap (DESIGN.md 3.2). Views are
/// dequeued by the reuse identifier of their family, so a result pin's view is only ever reused for another result pin.
/// It draws nothing itself and carries no SwiftUI view.
@MainActor
final class IterAnnotationView: MKAnnotationView {
    /// Counts the views MapKit had to make, against `PinReuseStatistics.requests`: the gap is what reuse saved.
    static var created = 0

    weak var source: (any PinImageSource)?

    /// What this view last showed, so MapKit re-displaying it for the same annotation costs nothing.
    private var shown: Shown?
    private struct Shown: Equatable {
        var annotation: ObjectIdentifier
        var revision: Int
        var environment: Int
        var cluster: PinContent?
    }

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        Self.created += 1
        canShowCallout = false
        #if os(macOS)
        // MapKit moves every annotation view on every frame with `setFrameOrigin`. Inside SwiftUI's representable host, a view that
        // translates its autoresizing mask turns each move into an Auto Layout constraint change, and the host answers each one with
        // a SwiftUI layout pass: measured at 2,000 pins, 255 of the main thread's 779 ms a second went to the constraints and 185 to
        // SwiftUI (docs/redesign/MAP-PERF.md). MapKit places these views by frame alone; no constraint ever names them.
        translatesAutoresizingMaskIntoConstraints = false
        // Nothing observes an annotation view's frame, and AppKit posts a notification for every move (24 ms a second at 2,000 pins).
        postsFrameChangedNotifications = false
        postsBoundsChangedNotifications = false
        #endif
    }

    required init?(coder: NSCoder) { fatalError("IterAnnotationView is made in code") }

    override func prepareForDisplay() {
        super.prepareForDisplay()
        configure()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        image = nil
        shown = nil
    }

    /// Reads the annotation and sets everything MapKit looks at: the image and its anchor, the clustering identifier, the
    /// priority, the layer order and the accessibility label.
    func configure() {
        guard let source else { return }
        if let pin = annotation as? IterAnnotation {
            let token = Shown(annotation: ObjectIdentifier(pin), revision: pin.revision, environment: source.environmentVersion, cluster: nil)
            guard token != shown else { return }
            shown = token
            let spec = pin.spec
            apply(source.renderedPin(for: spec.content), content: spec.content)
            // Every property below is a call into MapKit: set only what differs.
            if clusteringIdentifier != spec.clusteringIdentifier { clusteringIdentifier = spec.clusteringIdentifier }
            let priority = MKFeatureDisplayPriority(rawValue: Float(spec.priority.rawValue))
            if displayPriority != priority { displayPriority = priority }
            let z: MKAnnotationViewZPriority = spec.raisesToFront ? .max : .defaultUnselected
            if zPriority != z { zPriority = z }
            if isDraggable != spec.isDraggable { isDraggable = spec.isDraggable }
            if isEnabled != spec.isSelectable { isEnabled = spec.isSelectable }
            setAccessibility(label: spec.title, isElement: spec.isSelectable || !spec.title.isEmpty)
        } else if let cluster = annotation as? MKClusterAnnotation {
            guard let content = ClusterSummary.content(for: cluster.memberAnnotations) else { return }
            let token = Shown(annotation: ObjectIdentifier(cluster), revision: 0, environment: source.environmentVersion, cluster: content)
            guard token != shown else { return }
            shown = token
            apply(source.renderedPin(for: content), content: content)
            // A cluster is never itself clustered, and sits below the pins it replaces only by priority.
            if clusteringIdentifier != nil { clusteringIdentifier = nil }
            if displayPriority != .required { displayPriority = .required }
            if zPriority != .defaultUnselected { zPriority = .defaultUnselected }
            if isDraggable { isDraggable = false }
            if !isEnabled { isEnabled = true }
            setAccessibility(label: ClusterSummary.accessibilityTitle(for: content), isElement: true)
        }
    }

    private func apply(_ rendered: RenderedPin, content: PinContent) {
        if image !== rendered.image { image = rendered.image }
        if centerOffset != rendered.centerOffset { centerOffset = rendered.centerOffset }
        let mode: MKAnnotationView.CollisionMode
        switch content.kind {
        case .saved, .dropped, .stop, .legDirection, .cluster(.saved, _, _), .cluster(.stop, _, _), .cluster(.stopOtherDay, _, _):
            mode = .circle
        default:
            mode = .rectangle
        }
        if collisionMode != mode { collisionMode = mode }
    }

    private func setAccessibility(label: String, isElement: Bool) {
        #if canImport(UIKit)
        if isAccessibilityElement != isElement { isAccessibilityElement = isElement }
        if accessibilityLabel != label { accessibilityLabel = label }
        if accessibilityTraits != .button { accessibilityTraits = .button }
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
