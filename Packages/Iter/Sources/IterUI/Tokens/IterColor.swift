import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Colours by role. Every value is read from `TokenValues`; nothing here is a literal.
/// Every colour is a concrete First Light token except `backgroundSystemWindow`, which aliases the system window colour.
/// Text colours are `IterInk` so they fall back to the system hierarchy on a selected system-list row.
public enum IterColor {
    // Interface
    public static let accent = make("accent/primary")
    public static let accentText = make("accent/text")
    public static let accentHover = make("accent/hover")
    public static let accentPressed = make("accent/pressed")
    public static let accentDisabled = make("accent/disabled")
    public static let accentEmphasis = make("accent/emphasis")
    public static let accentPrimaryHC = make("accent/primaryHC")
    public static let onAccent = make("accent/onAccent")
    public static let selection = make("selection/fill")
    public static let focusRing = make("focus/ring")
    public static let controlEdge = make("control/edge")
    // Journey
    public static let route = make("route/active")
    public static let routeInactive = make("route/inactive")
    public static let mapPin = make("map/pin")
    public static let mapPinInactive = make("map/pinInactive")
    public static let mapCasing = make("map/casing")
    public static let mapPlate = make("map/plate")
    public static let userLocation = make("map/userLocation")
    // Light moment
    public static let brandDot = make("brand/dot")
    public static let sun = make("map/sun")
    public static let moon = make("map/moon")
    public static let blueHour = make("light/blueHour")
    // Status (always with an icon)
    public static let warning = make("status/warning")
    public static let danger = make("status/danger")
    public static let noForecast = make("status/noForecast")
    // Sky bands for the timeline
    public static let skyNight = make("sky/night")
    public static let skyBlue = make("sky/blueHour")
    public static let skyGolden = make("sky/golden")
    public static let skyDay = make("sky/day")
    // Cloud layers
    public static let cloudLow = make("cloud/low")
    public static let cloudMid = make("cloud/mid")
    public static let cloudHigh = make("cloud/high")
    // Text (IterInk) and surfaces
    public static let textPrimary = IterInk(token: "text/primary", hierarchical: .primary)
    public static let textSecondary = IterInk(token: "text/secondary", hierarchical: .secondary)
    public static let textTertiary = IterInk(token: "text/tertiary", hierarchical: .tertiary)
    public static let textDisabled = IterInk(token: "text/quaternary", hierarchical: .quaternary)
    public static let separator = make("separator/default")
    public static let backgroundWindow = make("background/window")
    public static let backgroundControl = make("background/control")
    public static let backgroundContent = make("background/content")
    public static let backgroundModule = make("background/module")
    public static let backgroundSystemWindow = make("background/systemWindow")
    // Debug overlays
    public static let debugGrid = make("debug/grid")
    public static let debugLane = make("debug/lane")

    /// Fill for a Light Index score (0 to 100, clamped): a continuous ramp from "no light" (white in light appearance,
    /// the dark surface in dark) to the ramp's deepest orange, linear in sRGB between the `light/ramp/*` stops.
    /// A dynamic colour: it resolves per appearance on macOS and iOS.
    public static func ramp(score: Double) -> Color {
        dynamic(light: IterRamp.fill(score: score, dark: false), dark: IterRamp.fill(score: score, dark: true))
    }

    /// Text, score and symbol colour on `ramp(score:)`: ink below the switch score, the inverse from it.
    public static func rampText(score: Double) -> Color {
        dynamic(light: IterRamp.text(score: score, dark: false), dark: IterRamp.text(score: score, dark: true))
    }

    public static func ramp(score: Int) -> Color { rampColors[IterRamp.clamp(score)] }
    public static func rampText(score: Int) -> Color { rampTextColors[IterRamp.clamp(score)] }

    /// Whether a fill at this score needs a separator hairline to read as a shape against the ground.
    public static func rampNeedsHairline(score: Double) -> Bool { score < IterRamp.hairlineBelowScore }
    public static func rampNeedsHairline(score: Int) -> Bool { rampNeedsHairline(score: Double(score)) }

    private static let rampColors: [Color] = (0...100).map { ramp(score: Double($0)) }
    private static let rampTextColors: [Color] = (0...100).map { rampText(score: Double($0)) }

    /// The SwiftUI colour for any registry token.
    public static func make(_ name: String) -> Color { color(for: TokenValues.color(name)) }

    public static func color(for token: ColorToken) -> Color {
        #if canImport(AppKit)
        if let alias = token.systemAlias, let system = systemColor(alias) {
            guard let o = token.aliasOpacity else { return Color(nsColor: system) }
            // A tint of the system colour: resolved in the appearance it is drawn in, so the accent the user sets shows through.
            return Color(nsColor: NSColor(name: nil) { appearance in
                var out = system
                appearance.performAsCurrentDrawingAppearance {
                    let isDark = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]).map { $0 == .darkAqua || $0 == .accessibilityHighContrastDarkAqua } ?? false
                    out = system.withAlphaComponent(isDark ? o.dark : o.light)
                }
                return out
            })
        }
        #elseif canImport(UIKit)
        if let alias = token.systemAlias, let system = systemColor(alias) {
            guard let o = token.aliasOpacity else { return Color(uiColor: system) }
            return Color(uiColor: UIColor { traits in
                system.resolvedColor(with: traits).withAlphaComponent(traits.userInterfaceStyle == .dark ? o.dark : o.light)
            })
        }
        #endif
        return dynamic(light: token.lightRGB, dark: token.darkRGB,
                       highContrastLight: token.highContrast.flatMap { RGB(hex: $0.light) },
                       highContrastDark: token.highContrast.flatMap { RGB(hex: $0.dark) })
    }

    /// A colour that resolves to `light` or `dark` with the appearance (macOS and iOS), and to the high-contrast pair under
    /// Increase Contrast when one is given. Views that read the SwiftUI environment resolve through `IterTone` instead,
    /// which follows `colorSchemeContrast`.
    public static func dynamic(light l: RGB, dark d: RGB, highContrastLight hl: RGB? = nil, highContrastDark hd: RGB? = nil) -> Color {
        #if canImport(AppKit)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let isHigh = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
            let c = isHigh ? ((isDark ? hd : hl) ?? (isDark ? d : l)) : (isDark ? d : l)
            return NSColor(srgbRed: CGFloat(c.red) / 255, green: CGFloat(c.green) / 255, blue: CGFloat(c.blue) / 255, alpha: 1)
        })
        #elseif canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let isHigh = traits.accessibilityContrast == .high
            let c = isHigh ? ((isDark ? hd : hl) ?? (isDark ? d : l)) : (isDark ? d : l)
            return UIColor(red: CGFloat(c.red) / 255, green: CGFloat(c.green) / 255, blue: CGFloat(c.blue) / 255, alpha: 1)
        })
        #else
        return Color(red: Double(l.red) / 255, green: Double(l.green) / 255, blue: Double(l.blue) / 255)
        #endif
    }

    /// The colour of a token in this environment: the appearance, and the Increase Contrast value where the token has one.
    public static func resolve(_ name: String, in environment: EnvironmentValues) -> Color {
        resolve(TokenValues.color(name), in: environment)
    }

    public static func resolve(_ token: ColorToken, in environment: EnvironmentValues) -> Color {
        if token.systemAlias != nil { return color(for: token) }
        let c = token.rgb(dark: environment.colorScheme == .dark, increasedContrast: environment.iterContrast == .increased)
        return Color(.sRGB, red: Double(c.red) / 255, green: Double(c.green) / 255, blue: Double(c.blue) / 255, opacity: 1)
    }

    /// System colour aliases the registry may name. Unknown aliases fall back to the token's hex values.
    public static let supportedSystemAliases: [String] = [
        "labelColor", "secondaryLabelColor", "tertiaryLabelColor", "quaternaryLabelColor",
        "separatorColor", "windowBackgroundColor", "controlBackgroundColor", "textBackgroundColor", "systemBlueColor",
        // The platform accent: on the Mac the accent the user sets in System Settings, on iOS the default tint (the system blue).
        "controlAccentColor",
    ]

    #if canImport(AppKit)
    private static func systemColor(_ alias: String) -> NSColor? {
        switch alias {
        case "labelColor": .labelColor
        case "secondaryLabelColor": .secondaryLabelColor
        case "tertiaryLabelColor": .tertiaryLabelColor
        case "quaternaryLabelColor": .quaternaryLabelColor
        case "separatorColor": .separatorColor
        case "windowBackgroundColor": .windowBackgroundColor
        case "controlBackgroundColor": .controlBackgroundColor
        case "textBackgroundColor": .textBackgroundColor
        case "systemBlueColor": .systemBlue
        case "controlAccentColor": .controlAccentColor
        default: nil
        }
    }
    #elseif canImport(UIKit)
    private static func systemColor(_ alias: String) -> UIColor? {
        switch alias {
        case "labelColor": .label
        case "secondaryLabelColor": .secondaryLabel
        case "tertiaryLabelColor": .tertiaryLabel
        case "quaternaryLabelColor": .quaternaryLabel
        case "separatorColor": .separator
        case "windowBackgroundColor": .systemBackground
        case "controlBackgroundColor": .secondarySystemBackground
        case "textBackgroundColor": .systemBackground
        case "systemBlueColor": .systemBlue
        case "controlAccentColor": .tintColor
        default: nil
        }
    }
    #endif
}

public extension EnvironmentValues {
    /// Increase Contrast for a render the system cannot set: previews and snapshot tests (SwiftUI's own
    /// `colorSchemeContrast` is read-only, and on the Mac it does not follow a window's appearance). nil follows the system.
    @Entry var iterContrastOverride: ColorSchemeContrast?

    /// Increase Contrast as the components read it: the override when there is one, else the system's.
    var iterContrast: ColorSchemeContrast { iterContrastOverride ?? colorSchemeContrast }
}

/// A text colour that is the concrete First Light ink normally, and the system hierarchical style on a selected
/// system-list row (`backgroundProminence == .increased`, where the system fills the row with the accent).
public struct IterInk: ShapeStyle {
    public let token: String
    let hierarchical: HierarchicalShapeStyle

    init(token: String, hierarchical: HierarchicalShapeStyle) {
        self.token = token
        self.hierarchical = hierarchical
    }

    /// The plain colour, for Canvas, GraphicsContext and APIs that need a `Color`.
    public var color: Color { IterColor.make(token) }

    /// `color` with an opacity, for tints.
    public func opacity(_ opacity: Double) -> Color { color.opacity(opacity) }

    public func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        environment.backgroundProminence == .increased ? AnyShapeStyle(hierarchical) : AnyShapeStyle(IterColor.resolve(token, in: environment))
    }
}

/// The text colours of the kit's components: the system's vibrant `.primary` and `.secondary` on glass (`isOnGlass`, DESIGN 5.1),
/// and the First Light tokens `text/primary` and `text/secondary` (with the Increase Contrast value) on an opaque ground.
public struct IterText: ShapeStyle, Sendable {
    enum Level: Sendable { case primary, secondary, tertiary }
    let level: Level

    public static let primary = IterText(level: .primary)
    public static let secondary = IterText(level: .secondary)
    /// Decoration and disabled labels only; never information.
    public static let tertiary = IterText(level: .tertiary)

    public func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        if environment.isOnGlass {
            #if os(macOS)
            // The secondary label is under 4.5:1 on the system's grounds, where First Light's own ink was 5.6:1 or more on its own: the label colour with an opacity is that again.
            // The trip's column, an opaque ground: 3.9:1 in light, 5.4:1 at 70%; in dark `.secondary` is 5.5:1 and stays. A card in the sidebar, whose material takes a translucent colour down: 3.8:1 in
            // light, 5.2:1 at 85%; 4.4:1 in dark, 7.4:1 at 80%.
            if level == .secondary, environment.usesSecondaryLabelColor || environment.usesOpaqueSystemFills {
                let isDark = environment.colorScheme == .dark
                let opacity: Double? = environment.usesOpaqueSystemFills ? (isDark ? nil : 0.7) : (isDark ? 0.8 : 0.85)
                if let opacity { return AnyShapeStyle(Color(nsColor: .labelColor).opacity(opacity)) }
            }
            #endif
            switch level {
            case .primary: return AnyShapeStyle(HierarchicalShapeStyle.primary)
            case .secondary: return AnyShapeStyle(HierarchicalShapeStyle.secondary)
            case .tertiary: return AnyShapeStyle(HierarchicalShapeStyle.tertiary)
            }
        }
        let token = switch level { case .primary: "text/primary"; case .secondary: "text/secondary"; case .tertiary: "text/tertiary" }
        return AnyShapeStyle(IterColor.resolve(token, in: environment))
    }
}

/// A token as a `ShapeStyle` that reads the environment: the appearance and Increase Contrast. Components use it for every
/// colour that has an Increase Contrast value (`status/warning`, `status/danger`, `accent/emphasis`) and for the rest, so
/// one path resolves them all.
public struct IterTone: ShapeStyle, Hashable, Sendable {
    public let token: String

    public init(_ token: String) { self.token = token }

    public static let ink = IterTone("text/primary")
    public static let secondary = IterTone("text/secondary")
    public static let warning = IterTone("status/warning")
    public static let danger = IterTone("status/danger")
    public static let noForecast = IterTone("status/noForecast")
    public static let accentEmphasis = IterTone("accent/emphasis")
    public static let onAccent = IterTone("accent/onAccent")
    public static let separator = IterTone("separator/default")
    public static let card = IterTone("background/control")
    public static let module = IterTone("background/module")
    public static let selection = IterTone("selection/fill")
    public static let casing = IterTone("map/casing")

    public func resolve(in environment: EnvironmentValues) -> Color { IterColor.resolve(token, in: environment) }
}
