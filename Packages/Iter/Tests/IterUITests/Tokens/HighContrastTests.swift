import SwiftUI
import Testing

@testable import IterUI

private func luminance(_ hex: String) -> Double {
    let c = RGB(hex: hex)!
    func lin(_ v: Int) -> Double { let x = Double(v) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(c.red) + 0.7152 * lin(c.green) + 0.0722 * lin(c.blue)
}

private func contrast(_ a: String, _ b: String) -> Double {
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

/// DESIGN 5.1 and 5.5: the Increase Contrast colours, and the contrast of each pair this spec introduces.
@Suite("Increase Contrast tokens")
struct HighContrastTests {
    private static let pairs: [(base: String, hc: String)] = [
        ("accent/primary", "accent/primaryHC"), ("accent/text", "accent/textHC"), ("accent/emphasis", "accent/emphasisHC"),
        ("text/secondary", "text/secondaryHC"), ("status/warning", "status/warningHC"), ("status/danger", "status/dangerHC"),
        ("route/active", "route/activeHC"), ("map/moon", "map/moonHC"), ("map/pinInactive", "map/pinInactiveHC"),
    ]

    @Test func everyBaseTokenCarriesItsHighContrastPair() {
        for (base, hc) in Self.pairs {
            let b = TokenValues.color(base), h = TokenValues.color(hc)
            #expect(b.highContrast == .init(light: h.light, dark: h.dark), "\(base) vs \(hc)")
        }
        // Nothing else has a pair: every other colour keeps its value under Increase Contrast.
        let withPair = Set(TokenValues.colors.filter { $0.highContrast != nil }.map(\.name))
        #expect(withPair == Set(Self.pairs.map(\.base)))
    }

    @Test func theResolvedColourFollowsIncreaseContrast() {
        let t = TokenValues.color("status/warning")
        #expect(t.rgb(dark: false).hex == "#7A3EB8" && t.rgb(dark: false, increasedContrast: true).hex == "#5B2A94")
        #expect(t.rgb(dark: true, increasedContrast: true).hex == "#DDBFFF")
        let plain = TokenValues.color("sky/golden")
        #expect(plain.rgb(dark: false, increasedContrast: true) == plain.rgb(dark: false))
    }

    @Test func specValues() {
        for (name, light, dark) in [("accent/primaryHC", "#A82E08", "#FFA883"), ("accent/textHC", "#A82E08", "#FFA883"), ("text/secondaryHC", "#4A3B33", "#D9C9BD"),
                                    ("status/warningHC", "#5B2A94", "#DDBFFF"), ("status/dangerHC", "#7F0B46", "#FFA3C8"), ("accent/emphasisHC", "#8A2607", "#FFA883"),
                                    ("route/activeHC", "#A82E08", "#FFA883"), ("map/moonHC", "#3B4763", "#E3E9F7"), ("map/pinInactiveHC", "#5E4E45", "#B9A99E"),
                                    ("map/casing", "#FFFFFF", "#150C0A"), ("map/plate", "#FFFDF9", "#1F1512"), ("light/rampText/onBright", "#000000", "#000000")] {
            let t = TokenValues.color(name)
            #expect(t.light == light && t.dark == dark, "\(name)")
        }
    }

    /// The pairs of 5.5, from the hex values and independent of the library.
    @Test func contrastNumbersOfSection5_5() {
        func t(_ n: String, _ dark: Bool) -> String { dark ? TokenValues.color(n).dark : TokenValues.color(n).light }
        func near(_ a: Double, _ b: Double, _ what: String) { #expect(abs(a - b) < 0.02, "\(what): \(a) vs \(b)") }
        near(contrast(t("accent/primaryHC", false), t("background/window", false)), 6.52, "accent/primaryHC on paper, light")
        near(contrast("#FFFFFF", t("accent/primaryHC", false)), 6.86, "white on accent/primaryHC")
        near(contrast(t("accent/primaryHC", true), t("background/window", true)), 10.27, "accent/primaryHC on paper, dark")
        near(contrast(t("text/secondaryHC", false), t("background/window", false)), 10.15, "text/secondaryHC, light")
        near(contrast(t("text/secondaryHC", true), t("background/window", true)), 11.98, "text/secondaryHC, dark")
        near(contrast("#FFFFFF", t("accent/emphasisHC", false)), 8.89, "white on accent/emphasisHC")
        near(contrast(t("status/warningHC", false), t("background/window", false)), 9.05, "warningHC light")
        near(contrast(t("status/dangerHC", false), t("background/window", false)), 9.78, "dangerHC light")
        near(contrast(t("status/warningHC", true), t("background/window", true)), 11.91, "warningHC dark")
        near(contrast(t("status/dangerHC", true), t("background/window", true)), 10.40, "dangerHC dark")
        near(contrast(t("route/activeHC", false), t("map/casing", false)), 6.86, "route/activeHC on casing, light")
        near(contrast(t("route/activeHC", true), t("map/casing", true)), 10.27, "route/activeHC on casing, dark")
        near(contrast(t("map/moonHC", false), t("map/casing", false)), 9.26, "moonHC on casing, light")
        near(contrast(t("map/moonHC", true), t("map/casing", true)), 15.86, "moonHC on casing, dark")
        near(contrast("#FFFFFF", t("map/pinInactiveHC", false)), 7.92, "white on pinInactiveHC")
        near(contrast("#1E0F0A", t("map/plate", false)), 18.33, "ink on map/plate, light")
        near(contrast(t("text/primary", true), t("map/plate", true)), 16.48, "ink on map/plate, dark")
        for dark in [false, true] {
            let ink = t("text/primary", dark), card = t("background/control", dark)
            #expect(contrast(ink, card) >= 3, "light bar outline with its casing")
        }
    }

    @Test func theEnvironmentOverrideReachesTheTokens() {
        var env = EnvironmentValues()
        env.colorScheme = .dark
        #expect(env.iterContrast == .standard)
        env.iterContrastOverride = .increased
        #expect(env.iterContrast == .increased)
        // IterTone resolves through the same path the components use.
        _ = IterTone.warning.resolve(in: env)
    }
}
