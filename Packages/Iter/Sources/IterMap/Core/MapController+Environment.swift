import Foundation
import MapKit

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Watching what the pin bitmaps and the camera depend on: the appearance, Increase Contrast, the text size, the screen scale, and
/// the view's size.
extension MapController {
    func startObserving() {
        #if canImport(UIKit)
        mapView.registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self,
                                         UITraitPreferredContentSizeCategory.self, UITraitDisplayScale.self]) { [weak self] (_: MKMapView, _) in
            MainActor.assumeIsolated { self?.environmentChanged() }
        }
        observers.append(mapView.layer.observe(\.bounds, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.sizeChanged() }
        })
        #else
        observers.append(mapView.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.environmentChanged() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.environmentChanged() }
        })
        mapView.postsFrameChangedNotifications = true
        observers.append(NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: mapView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sizeChanged() }
        })
        #endif
    }
}
