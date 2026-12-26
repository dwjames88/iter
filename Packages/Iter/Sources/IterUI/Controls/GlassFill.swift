import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

extension EnvironmentValues {
    /// True for content on a Liquid Glass panel: the Mac's floating map card, the iPad's Explore column and the phone's
    /// sheet. Cards and cells there take a translucent system fill instead of an opaque paper colour, so the glass reads
    /// through them, as Maps' and Find My's cells do. Set it on every glass surface.
    @Entry public var isOnGlass = false

    /// True for content on an opaque standard ground: the Mac inspector's trip, whose content is the document and not navigation (Apple: content
    /// takes standard materials, glass is for controls and navigation). Module, control and content boxes there are opaque system fills, so
    /// nothing takes its colour from the map behind the inspector. Text keeps the system's label colours (`isOnGlass` stays as the surface sets it); on the Mac, in light, its secondary text is
    /// the label colour at 70%, because the secondary label is 3.9:1 there (`IterText`).
    @Entry public var usesOpaqueSystemFills = false

    /// True for a card of text on glass (a place's, in the Mac's sidebar): its secondary text is a label colour of the system's, not the vibrant `.secondary`, which the sidebar's material takes
    /// down to 3.2:1 on the card's boxes (`IterText`). Read on the Mac only.
    @Entry public var usesSecondaryLabelColor = false
}

extension ShapeStyle where Self == Color {
    /// The opaque standard fill of a box on the window's own background: the system's control background, composited over the window background (the
    /// system colour is translucent on the Mac, so a box drawn with it alone shows what is behind it).
    static var opaqueBox: Color { IterColor.opaqueSystem(.controlBackground) }

    /// The opaque standard fill of a text area or list on that background.
    static var opaqueContent: Color { IterColor.opaqueSystem(.textBackground) }
}

public extension IterColor {
    /// The system background colours that content on a standard ground uses.
    enum SystemGround: Sendable {
        case windowBackground, controlBackground, textBackground
    }

    /// The window's own background, opaque: the ground of the Mac inspector's trip.
    static var windowGround: Color { opaqueSystem(.windowBackground) }

    /// A system fill made opaque: composited over the window background in the appearance it is drawn in. On macOS the box fills are the system's tertiary
    /// and quaternary fills (translucent); iOS's system backgrounds are opaque already.
    static func opaqueSystem(_ ground: SystemGround) -> Color {
        #if canImport(AppKit)
        func srgb(_ c: NSColor) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
            let x = c.usingColorSpace(.sRGB) ?? c
            return (x.redComponent, x.greenComponent, x.blueComponent, x.alphaComponent)
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            var out = NSColor.windowBackgroundColor
            appearance.performAsCurrentDrawingAppearance {
                let window = srgb(.windowBackgroundColor)
                let c: (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat)
                switch ground {
                case .windowBackground: c = (window.r, window.g, window.b, 1)
                // The same fills a box on glass takes (`.fill.tertiary`, `.fill.quaternary`), composited over the window's ground so they are opaque: the
                // system's control and text backgrounds are white, which on a white ground (macOS 27's window in light) leaves a box with no edge.
                case .controlBackground: c = srgb(.tertiarySystemFill)
                case .textBackground: c = srgb(.quaternarySystemFill)
                }
                let a = min(max(c.a, 0), 1)
                out = NSColor(srgbRed: c.r * a + window.r * (1 - a), green: c.g * a + window.g * (1 - a), blue: c.b * a + window.b * (1 - a), alpha: 1)
            }
            return out
        })
        #else
        switch ground {
        case .windowBackground: return Color(uiColor: .systemGroupedBackground)
        case .controlBackground: return Color(uiColor: .secondarySystemGroupedBackground)
        case .textBackground: return Color(uiColor: .systemBackground)
        }
        #endif
    }
}

/// The hairline between contents: `separator/default` on First Light's paper; the system's own separator where the ground and the boxes are the system's, which on the Mac is the trip's
/// column (`usesOpaqueSystemFills`) and the sidebar (`isOnGlass`). The iPhone and the iPad keep the token everywhere.
public struct SeparatorFill: ShapeStyle {
    public init() {}
    public func resolve(in environment: EnvironmentValues) -> Color {
        #if os(macOS)
        if environment.usesOpaqueSystemFills || environment.isOnGlass { return Color(nsColor: .separatorColor) }
        #endif
        return IterTone.separator.resolve(in: environment)
    }
}

/// The module fill (`background/module`) on paper; a translucent system fill on glass.
public struct ModuleFill: ShapeStyle {
    public init() {}
    public func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        if environment.usesOpaqueSystemFills { return AnyShapeStyle(Color.opaqueBox) }
        return environment.isOnGlass ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(IterColor.backgroundModule)
    }
}

/// The control fill (`background/control`) on paper; a translucent system fill on glass.
public struct ControlFill: ShapeStyle {
    public init() {}
    public func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        if environment.usesOpaqueSystemFills { return AnyShapeStyle(Color.opaqueBox) }
        return environment.isOnGlass ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(IterColor.backgroundControl)
    }
}

/// The content fill (`background/content`) on paper; a lighter translucent system fill on glass.
public struct ContentFill: ShapeStyle {
    public init() {}
    public func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        if environment.usesOpaqueSystemFills { return AnyShapeStyle(Color.opaqueContent) }
        return environment.isOnGlass ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(IterColor.backgroundContent)
    }
}
