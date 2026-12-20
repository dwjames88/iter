import CoreGraphics
import Foundation
import MapKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// What a pin bitmap depends on besides its content: the colour scheme, Increase Contrast, the size bucket and the screen scale
/// (DESIGN.md 3.2). The map configuration is *not* keyed by the colour scheme; the pins are.
struct PinEnvironment: Hashable, Sendable {
    enum Scheme: Hashable, Sendable { case light, dark }
    enum SizeBucket: Hashable, Sendable {
        case standard
        /// `accessibility1` and up: pins render at 1.25 times.
        case large

        var factor: CGFloat { self == .large ? PinMetrics.largeBucketFactor : 1 }
    }

    var scheme: Scheme
    var increasedContrast: Bool
    var sizeBucket: SizeBucket
    /// Pixels per point.
    var scale: CGFloat

    static let `default` = PinEnvironment(scheme: .light, increasedContrast: false, sizeBucket: .standard, scale: 2)

    /// The environment of a map view as it is now.
    @MainActor
    static func current(of mapView: MKMapView) -> PinEnvironment {
        #if canImport(UIKit)
        let traits = mapView.traitCollection
        return PinEnvironment(scheme: traits.userInterfaceStyle == .dark ? .dark : .light,
                              increasedContrast: traits.accessibilityContrast == .high,
                              sizeBucket: traits.preferredContentSizeCategory.isAccessibilityCategory ? .large : .standard,
                              scale: max(1, traits.displayScale))
        #else
        let isDark = mapView.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return PinEnvironment(scheme: isDark ? .dark : .light,
                              increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
                              sizeBucket: .standard,
                              scale: max(1, mapView.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2))
        #endif
    }
}

/// The accessibility switches the host reads when it runs a command.
enum PlatformAccessibility {
    /// A test sets it so the commands it sends run unanimated, and the camera has moved when the call returns.
    @MainActor static var reduceMotionOverride: Bool?

    @MainActor
    static var reduceMotion: Bool {
        if let reduceMotionOverride { return reduceMotionOverride }
        #if canImport(UIKit)
        return UIAccessibility.isReduceMotionEnabled
        #else
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
    }
}
