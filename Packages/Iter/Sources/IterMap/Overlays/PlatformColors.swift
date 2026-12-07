import Foundation

#if canImport(UIKit)
import UIKit
typealias PlatformColor = UIColor
#else
import AppKit
typealias PlatformColor = NSColor
#endif

/// An `OverlayColor` as the platform's colour, for the renderers that take one (`MKPolygonRenderer`, `MKTileOverlayRenderer`).
enum PlatformColors {
    static func color(_ c: OverlayColor) -> PlatformColor {
        PlatformColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha)
    }
}
