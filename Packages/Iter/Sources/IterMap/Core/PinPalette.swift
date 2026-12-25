import Foundation
import IterModel
import IterUI
import SwiftUI

/// The colours a pin bitmap uses, resolved for one colour scheme and contrast setting from the tokens. Bitmaps are drawn with
/// explicit colours, not dynamic ones, because a cached image is for one scheme (DESIGN.md 3.2).
///
/// The design adds tokens (`map/casing`, `map/plate`, and the `HC` variants of 5.1) that land with the UI kit. Until a token is in
/// `tokens.json` its DESIGN.md 5.1 value is used here; when it lands, the token wins and the fallback is never read.
struct PinPalette: Equatable {
    var ink: Color
    var casing: Color
    var plate: Color
    var accent: Color
    var inactive: Color
    var onAccent: Color
    var warning: Color
    var danger: Color
    var blueHour: Color
    var hairline: Color
    var increasedContrast: Bool
    var isDark: Bool

    private static let tokens: [String: ColorToken] = Dictionary(TokenValues.colors.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })

    /// The token's RGB in this scheme, or the design's value when the token is not there yet.
    static func rgb(_ name: String, dark: Bool, fallbackLight: String, fallbackDark: String) -> RGB {
        if let token = tokens[name] { return dark ? token.darkRGB : token.lightRGB }
        return RGB(hex: dark ? fallbackDark : fallbackLight) ?? RGB(red: 128, green: 128, blue: 128)
    }

    static func color(_ rgb: RGB) -> Color {
        Color(.sRGB, red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255)
    }

    init(environment: PinEnvironment) {
        let dark = environment.scheme == .dark
        let hc = environment.increasedContrast
        func token(_ name: String, _ light: String, _ darkHex: String) -> Color {
            Self.color(Self.rgb(name, dark: dark, fallbackLight: light, fallbackDark: darkHex))
        }
        ink = token("text/primary", "#1E0F0A", "#FFF4E8")
        casing = token("map/casing", "#FFFFFF", "#150C0A")
        plate = token("map/plate", "#FFFDF9", "#1F1512")
        accent = hc ? token("accent/emphasisHC", "#0040DD", "#409CFF") : token("accent/emphasis", "#0088FF", "#0091FF")
        inactive = hc ? token("map/pinInactiveHC", "#5E4E45", "#B9A99E") : token("map/pinInactive", "#857369", "#8F7D73")
        onAccent = token("accent/onAccent", "#FFFFFF", "#150C0A")
        warning = token("status/warning", "#7A3EB8", "#C79BFF")
        danger = token("status/danger", "#A3115C", "#FF77AE")
        blueHour = token("light/blueHour", "#3A4FA0", "#8FA4E8")
        hairline = ink.opacity(0.35)
        increasedContrast = hc
        isDark = dark
    }

    /// The ramp fill for a score and the text on it. The text is whichever of ink and white contrasts more with the fill.
    func rampFill(score: Int) -> (fill: Color, text: Color, rgb: RGB) {
        let rgb = IterRamp.fill(score: score, dark: isDark)
        let fill = Self.color(rgb)
        return (fill, readableText(on: rgb), rgb)
    }

    func readableText(on rgb: RGB) -> Color {
        let inkRGB = Self.rgb("text/primary", dark: isDark, fallbackLight: "#1E0F0A", fallbackDark: "#FFF4E8")
        let white = RGB(red: 255, green: 255, blue: 255)
        func ratio(_ a: RGB, _ b: RGB) -> Double {
            let (l1, l2) = (max(a.relativeLuminance, b.relativeLuminance), min(a.relativeLuminance, b.relativeLuminance))
            return (l1 + 0.05) / (l2 + 0.05)
        }
        // In the dark scheme the ink is the warm cream; on a dark ramp stop white is the design's choice, so prefer it on ties.
        return ratio(white, rgb) >= ratio(inkRGB, rgb) ? Color.white : ink
    }
}
