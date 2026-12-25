import SwiftUI

/// Semantic fonts. System text styles only, so Dynamic Type applies on iOS (macOS does not scale). A token names its
/// style and weight; where the Mac differs from the iPhone the token carries a Mac override and `font(for:)` picks it at
/// compile time. New York is used only by `name` and `nameSmall`, through the serif design.
public enum IterFont {
    /// The one display number of a module (34 iOS, 26 Mac).
    public static let display = make("type/display")
    /// Place and trip names on their own card (title bold on iOS, title2 semibold on the Mac).
    public static let name = make("type/name")
    /// The Next Trip card's name.
    public static let nameSmall = make("type/nameSmall")
    /// A clock time beside a display number.
    public static let timeLarge = make("type/timeLarge")
    public static let headline = make("type/headline")
    public static let body = make("type/body")
    public static let subheadline = make("type/subheadline")
    public static let footnote = make("type/footnote")
    public static let caption = make("type/caption")
    public static let caption2 = make("type/caption2")
    /// A pair's value (FactPairs): subheadline semibold on iOS, title3 semibold (15) on the Mac.
    public static let value = make("type/value")
    /// A pair's label (FactPairs): caption on iOS, subheadline (11) on the Mac.
    public static let label = make("type/label")

    /// A time in the timeline's lane: body, semibold, tabular digits.
    public static let timelineTime = body.weight(.semibold).monospacedDigit()
    /// A module's title: footnote semibold. The caller sets secondary colour; titles are never upper-cased.
    public static let footnoteSemibold = footnote.weight(.semibold)

    public static func make(_ name: String) -> Font { font(for: TokenValues.typography(name)) }

    public static func font(for token: TypographyToken) -> Font {
        #if os(macOS)
        let (style, weight) = (token.macStyle, token.macWeight)
        #else
        let (style, weight) = (token.style, token.weight)
        #endif
        var font = Font.system(style.textStyle, design: token.design.swiftUI, weight: weight.swiftUI)
        if token.monospacedDigits { font = font.monospacedDigit() }
        return font
    }
}

extension TextStyleName {
    var textStyle: Font.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption
        case .caption2: .caption2
        }
    }
}

extension FontWeightName {
    var swiftUI: Font.Weight {
        switch self {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        }
    }
}

extension FontDesignName {
    var swiftUI: Font.Design {
        switch self {
        case .standard: .default
        case .serif: .serif
        case .rounded: .rounded
        case .monospaced: .monospaced
        }
    }
}
