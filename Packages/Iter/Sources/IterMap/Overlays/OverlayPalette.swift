import CoreGraphics
import Foundation
import IterUI

/// A colour a renderer draws with: plain numbers, so a renderer (which MapKit calls off the main thread) holds no UI object.
struct OverlayColor: Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double = 1

    init(_ rgb: RGB, alpha: Double = 1) {
        red = Double(rgb.red) / 255
        green = Double(rgb.green) / 255
        blue = Double(rgb.blue) / 255
        self.alpha = alpha
    }

    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

    func withAlpha(_ a: Double) -> OverlayColor {
        var c = self
        c.alpha = a
        return c
    }
}

/// The colours the overlays use, resolved for one colour scheme and contrast setting (DESIGN.md 3.4 and 5.1). Overlays are drawn
/// with explicit colours, not dynamic ones, so a renderer is for exactly one scheme and contrast: the providers put the scheme and
/// contrast into every revision, and a change of either makes the registry put the overlays back.
///
/// Like `PinPalette`, a token that has not landed in `tokens.json` yet falls back to its DESIGN.md 5.1 value.
struct OverlayPalette: Equatable, Sendable {
    var casing: OverlayColor
    var routeActive: OverlayColor
    var routeInactive: OverlayColor
    var ink: OverlayColor
    var sun: OverlayColor
    var moon: OverlayColor
    var night: OverlayColor

    init(environment: PinEnvironment) {
        let dark = environment.scheme == .dark
        let hc = environment.increasedContrast
        func color(_ name: String, _ light: String, _ darkHex: String) -> OverlayColor {
            OverlayColor(PinPalette.rgb(name, dark: dark, fallbackLight: light, fallbackDark: darkHex))
        }
        casing = color("map/casing", "#FFFFFF", "#150C0A")
        routeActive = hc ? color("route/activeHC", "#0040DD", "#409CFF") : color("route/active", "#0088FF", "#0091FF")
        routeInactive = color("route/inactive", "#9C7B70", "#8F6E62")
        ink = color("text/primary", "#1E0F0A", "#FFF4E8")
        sun = color("map/sun", "#D9431A", "#FF8A5C")
        moon = hc ? color("map/moonHC", "#3B4763", "#E3E9F7") : color("map/moon", "#5B6B8C", "#C8D2EA")
        night = color("sky/night", "#0B1530", "#070D1F")
    }

    /// What a revision holds so that a scheme or contrast change redraws, and nothing else (the scale is the pins' business).
    struct Key: Hashable, Sendable {
        var dark: Bool
        var increasedContrast: Bool
    }

    static func key(for environment: PinEnvironment) -> Key {
        Key(dark: environment.scheme == .dark, increasedContrast: environment.increasedContrast)
    }
}
