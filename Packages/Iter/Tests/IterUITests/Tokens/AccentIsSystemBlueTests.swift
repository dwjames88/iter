import Foundation
import SwiftUI
import Testing
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
@testable import IterUI

// The operator's word, 24 Dec: "switch from red to blue for the main color", because the app "missed the mark on following Apple's design".
// The main colour is the system's own blue, in light and dark and under Increase Contrast, drawn by the system where the system draws
// (buttons, toggles, pickers, links, the focus ring) and by these tokens where the app draws (the route, pins, chips, selected states).
// Red stays where it means something: a destructive action is a `role: .destructive` control, which the system draws in its red, and
// `status/danger` is the app's own error colour. This suite pins that, from the platform's own values and not from a copy of them.

private func hex(_ c: (r: Int, g: Int, b: Int)) -> String { String(format: "#%02X%02X%02X", c.r, c.g, c.b) }

/// `NSColor.systemBlue` / `UIColor.systemBlue` as the platform resolves it in an appearance, in sRGB, 0...255.
private func systemBlue(dark: Bool, high: Bool) -> (r: Int, g: Int, b: Int) {
    #if canImport(AppKit)
    let name: NSAppearance.Name = switch (dark, high) {
    case (false, false): .aqua
    case (true, false): .darkAqua
    case (false, true): .accessibilityHighContrastAqua
    case (true, true): .accessibilityHighContrastDarkAqua
    }
    var out = (r: 0, g: 0, b: 0)
    NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
        let c = NSColor.systemBlue.usingColorSpace(.sRGB)!
        out = (Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
    return out
    #else
    let traits = UITraitCollection(traitsFrom: [UITraitCollection(userInterfaceStyle: dark ? .dark : .light),
                                                UITraitCollection(accessibilityContrast: high ? .high : .normal)])
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    UIColor.systemBlue.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
    return (Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    #endif
}

private func near(_ a: String, _ b: (r: Int, g: Int, b: Int), tolerance: Int = 2) -> Bool {
    guard let x = RGB(hex: a) else { return false }
    return abs(x.red - b.r) <= tolerance && abs(x.green - b.g) <= tolerance && abs(x.blue - b.b) <= tolerance
}

/// OKLCH hue and chroma in degrees, from the OKLab matrices (Ottosson), independent of the library.
private func oklch(_ hex: String) -> (hue: Double, chroma: Double) {
    let c = RGB(hex: hex)!
    func lin(_ v: Int) -> Double { let x = Double(v) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    let (r, g, b) = (lin(c.red), lin(c.green), lin(c.blue))
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    let h = atan2(bb, a) * 180 / .pi
    return (h < 0 ? h + 360 : h, (a * a + bb * bb).squareRoot())
}

private func hueDistance(_ x: String, _ y: String) -> Double {
    let d = abs(oklch(x).hue - oklch(y).hue).truncatingRemainder(dividingBy: 360)
    return min(d, 360 - d)
}

private func luminance(_ hex: String) -> Double {
    let rgb = RGB(hex: hex)!
    func lin(_ v: Int) -> Double { let c = Double(v) / 255; return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(rgb.red) + 0.7152 * lin(rgb.green) + 0.0722 * lin(rgb.blue)
}

private func contrast(_ a: String, _ b: String) -> Double {
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

@Suite("The main colour is the system blue")
struct AccentIsSystemBlueTests {
    /// What the app draws in the main colour. The three `*HC` tokens are the Increase Contrast values the map reads as plain colours.
    static let plain = ["accent/primary", "accent/text", "accent/emphasis", "route/active", "map/pin", "brand/dot", "focus/ring"]
    static let highContrast = ["accent/primaryHC", "accent/textHC", "accent/emphasisHC", "route/activeHC"]

    @Test func everyMainColourTokenIsTheSystemBlueAlias() {
        for name in Self.plain + Self.highContrast {
            #expect(TokenValues.color(name).systemAlias == "systemBlueColor", "\(name) is \(TokenValues.color(name).systemAlias ?? "a fixed colour"), not the system blue")
            #expect(TokenValues.color(name).highContrast == nil, "\(name): the system's own Increase Contrast darkening applies, not a pair of ours")
        }
    }

    @Test(arguments: [false, true]) func theReferenceValuesAreWhatThePlatformResolves(dark: Bool) {
        let normal = systemBlue(dark: dark, high: false), high = systemBlue(dark: dark, high: true)
        for name in Self.plain {
            let t = TokenValues.color(name)
            #expect(near(dark ? t.dark : t.light, normal), "\(name) \(dark ? "dark" : "light") is \(dark ? t.dark : t.light); the platform's systemBlue is \(hex(normal))")
        }
        for name in Self.highContrast {
            let t = TokenValues.color(name)
            #expect(near(dark ? t.dark : t.light, high), "\(name) \(dark ? "dark" : "light") is \(dark ? t.dark : t.light); systemBlue under Increase Contrast is \(hex(high))")
        }
    }

    @Test(arguments: [false, true]) func theAppsOwnBlueResolvesToTheSystemBlue(dark: Bool) {
        var env = EnvironmentValues()
        env.colorScheme = dark ? .dark : .light
        let want = systemBlue(dark: dark, high: false)
        for name in ["accent/primary", "accent/text", "route/active", "map/pin"] {
            let c = IterColor.make(name).resolve(in: env)
            let got = (r: Int((c.red * 255).rounded()), g: Int((c.green * 255).rounded()), b: Int((c.blue * 255).rounded()))
            #expect(abs(got.r - want.r) <= 2 && abs(got.g - want.g) <= 2 && abs(got.b - want.b) <= 2,
                    "\(name) \(dark ? "dark" : "light") resolves to \(hex(got)); systemBlue is \(hex(want))")
        }
    }

    /// The fills and tints that are not the system colour itself (a selected row, a custom control's hover, press and disabled states) are blue.
    @Test(arguments: [false, true]) func theTintsAreBlue(dark: Bool) {
        let blue = hex(systemBlue(dark: dark, high: false))
        for name in ["selection/fill", "accent/hover", "accent/pressed", "accent/disabled"] {
            let t = TokenValues.color(name), h = dark ? t.dark : t.light
            #expect(hueDistance(h, blue) <= 20, "\(name) \(dark ? "dark" : "light") \(h) is \(hueDistance(h, blue)) degrees from the system blue")
        }
    }

    /// Red stays where it means something: the error colour is not blue and not the main colour, in both appearances.
    @Test(arguments: [false, true]) func theErrorColourIsStillRedNotBlue(dark: Bool) {
        let blue = hex(systemBlue(dark: dark, high: false))
        let danger = TokenValues.color("status/danger"), h = dark ? danger.dark : danger.light
        #expect(danger.systemAlias == nil)
        #expect(hueDistance(h, blue) >= 90, "status/danger \(h) is only \(hueDistance(h, blue)) degrees from the blue")
        let hue = oklch(h).hue
        #expect(hue >= 330 || hue <= 30, "status/danger hue \(hue) is not in the red to raspberry band")
    }

    @Test func warningAndTheMainColourAreStillTwoColours() {
        for dark in [false, true] {
            let blue = hex(systemBlue(dark: dark, high: false)), warning = TokenValues.color("status/warning")
            let w = dark ? warning.dark : warning.light
            #expect(hueDistance(w, blue) >= 35, "warning \(w) vs system blue \(blue): \(hueDistance(w, blue)) degrees (the warning is violet and carries an icon)")
        }
    }

    /// Small blue text on paper is the platform's own contrast, not DESIGN 5.5's 4.5:1: pinned at the measured value with a floor of 3.0:1
    /// (the bar for large text and control graphics). DESIGN 5.5 is the row the documents round must amend. Dark mode keeps 4.5:1.
    @Test func accentTextKeepsTheFloorTheSystemBlueAllows() {
        for (name, ground) in [("window", "background/window"), ("control", "background/control")] {
            let light = contrast(TokenValues.color("accent/text").light, TokenValues.color(ground).light)
            #expect(light >= 3.0, "accent/text on \(name), light: \(light)")
            let dark = contrast(TokenValues.color("accent/text").dark, TokenValues.color(ground).dark)
            #expect(dark >= 4.5, "accent/text on \(name), dark: \(dark)")
        }
    }

    // MARK: Nothing forces the old colour

    @Test func noAppFileDrawsALiteralOfTheOldColour() throws {
        let old = ["#D9431A", "#B5360F", "#FF8A5C", "#A82E08", "#8A2607", "#FFA883", "#C83D17", "#B23510", "#FF9E78", "#F07A4C", "#FBE6DB", "#36221B", "#EBC3B2", "#5E3426"]
        let root = TokenRoundTripTests.repoRoot
        var offenders: [String] = []
        for folder in ["Packages/Iter/Sources", "Mac/Sources", "iOS/Sources", "Widgets/Sources", "Rig"] {
            guard let walker = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in walker where url.pathExtension == "swift" && url.lastPathComponent != "TokenValues.swift" {
                let text = try String(contentsOf: url, encoding: .utf8)
                for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    // The sun marker is the light moment, not the main colour: it keeps its own coral (and its fallback literal).
                    if line.contains("map/sun") { continue }
                    if let hit = old.first(where: { line.uppercased().contains($0) }) { offenders.append("\(url.path.replacingOccurrences(of: root.path + "/", with: "")):\(n + 1) \(hit)") }
                }
            }
        }
        #expect(offenders.isEmpty, "literals of the old colour: \(offenders)")
    }

    @Test func noAccentColorAssetForcesAColour() throws {
        let root = TokenRoundTripTests.repoRoot
        for catalog in ["Mac/Resources/Assets.xcassets", "iOS/Resources/Assets.xcassets"] {
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(catalog + "/AccentColor.colorset").path), "\(catalog)/AccentColor.colorset still exists")
        }
        for project in ["project.yml", "project-ios.yml"] {
            let text = try String(contentsOf: root.appendingPathComponent(project), encoding: .utf8)
            #expect(!text.contains("ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME"), "\(project) still names a global accent colour")
        }
    }

    @Test func theTokenToolWritesNoAccentColorAsset() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("iter-tokens-\(UUID().uuidString).xcassets")
        defer { try? FileManager.default.removeItem(at: dir) }
        try TokenCodec.writeAssets(.current, to: dir)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("AccentColor.colorset").path))
    }
}
