import CoreText
import Foundation
import IterModel
import Synchronization
import SwiftUI
#if canImport(AppKit)
import AppKit
private typealias PlatformFont = NSFont
private typealias PlatformImage = NSImage
#elseif canImport(UIKit)
import UIKit
private typealias PlatformFont = UIFont
private typealias PlatformImage = UIImage
#endif

/// Measured sizes of the score chip (DESIGN 4.1) and the text measurement the timeline lane shares.
///
/// A chip's width is fixed by the clock format and the widest score, not by its own text, so chips in a column stay the same
/// width and their scores share one right edge. `width(size:timeStyle:)` measures the widest time the format can show
/// ("10:40 AM", or "20:40") once per text size and adds the padding, the gap and the score column, which is the width of "100"
/// in the size's score type with tabular digits, right-aligned. Nothing is scaled or squeezed to fit: not the time, not the score.
public enum ScoreChipMetrics {
    /// How a clock time is written, which is what decides the widest time a chip has to hold.
    public enum TimeStyle: Sendable, Hashable, CaseIterable {
        case twelveHour, twentyFourHour

        /// The style a locale's clock uses (`hourCycle`).
        public init(locale: Locale) {
            switch locale.hourCycle {
            case .zeroToEleven, .oneToTwelve: self = .twelveHour
            default: self = .twentyFourHour
            }
        }

        /// A representative locale for measuring: US English for 12-hour, British English for 24-hour.
        var sampleLocale: Locale { self == .twelveHour ? Locale(identifier: "en_US") : Locale(identifier: "en_GB") }
    }

    /// One chip size's geometry for the platform this is compiled for, read from `chip/<size>/<ios|mac>/*`.
    public struct Spec: Sendable, Equatable {
        /// The height at the default text size; the chip grows with Dynamic Type from here.
        public var height: CGFloat
        public var corner: CGFloat
        public var padding: CGFloat
        public var gap: CGFloat
        /// nil for the compact chip, which shows no time.
        public var time: TypographyToken?
        public var symbol: TypographyToken
        public var score: TypographyToken
    }

    public static func spec(_ size: ScoreChip.Size) -> Spec {
        let name = switch size { case .compact: "compact"; case .regular: "regular"; case .large: "large" }
        #if os(macOS)
        let plat = "mac"
        #else
        let plat = "ios"
        #endif
        func d(_ k: String) -> CGFloat { CGFloat(TokenValues.dimension("chip/\(name)/\(plat)/\(k)")) }
        let time: TypographyToken? = size == .compact ? nil : TokenValues.typography("chip/\(name)/time")
        return Spec(height: d("height"), corner: d("corner"), padding: d("padding"), gap: d("gap"), time: time,
                    symbol: size == .compact ? TokenValues.typography("chip/compact/symbol") : time!,
                    score: TokenValues.typography("chip/\(name)/score"))
    }

    /// The widest the chip text scales: Dynamic Type stops growing a chip at `accessibility1`.
    public static let largestTextSize = DynamicTypeSize.accessibility1

    public static func capped(_ size: DynamicTypeSize) -> DynamicTypeSize { min(size, largestTextSize) }

    // MARK: Widths

    /// The width of every chip of this size and clock style at the given text size, in points.
    public static func width(size: ScoreChip.Size, timeStyle: TimeStyle, dynamicTypeSize: DynamicTypeSize = .large) -> CGFloat {
        width(size: size, locale: timeStyle.sampleLocale, dynamicTypeSize: dynamicTypeSize)
    }

    /// The same for a locale's own clock, measuring its widest time.
    public static func width(size: ScoreChip.Size, locale: Locale, dynamicTypeSize: DynamicTypeSize = .large) -> CGFloat {
        let dts = capped(dynamicTypeSize)
        let key = Key(size: size, locale: localeKey(locale), dts: dts)
        return widths.value(for: key) {
            let s = spec(size)
            let column = size == .compact
                ? FontMeasure.symbolWidth(s.symbol, dynamicTypeSize: dts)
                : max(FontMeasure.symbolWidth(s.symbol, dynamicTypeSize: dts), timeWidth(size: size, locale: locale, dynamicTypeSize: dts))
            return ceil(s.padding * 2 + column + s.gap + scoreFieldWidth(size: size, dynamicTypeSize: dts))
        }
    }

    /// The score column: the width of "100" in the size's score type, which has tabular digits, so 8, 58 and 100 end on the same
    /// edge when right-aligned in it, with the same padding after it. The chip is this wide for every score.
    public static func scoreFieldWidth(size: ScoreChip.Size, dynamicTypeSize: DynamicTypeSize = .large) -> CGFloat {
        ceil(FontMeasure.width("100", token: spec(size).score, dynamicTypeSize: capped(dynamicTypeSize)))
    }

    /// The width of "00" in the same type: what the score column was before it was sized for 100 (the chip is one digit wider).
    static func twoDigitFieldWidth(size: ScoreChip.Size, dynamicTypeSize: DynamicTypeSize = .large) -> CGFloat {
        ceil(FontMeasure.width("00", token: spec(size).score, dynamicTypeSize: capped(dynamicTypeSize)))
    }

    /// The widest time a clock can show at this chip size, measured: every hour at :40 in the locale, in UTC.
    public static func timeWidth(size: ScoreChip.Size, locale: Locale, dynamicTypeSize: DynamicTypeSize = .large) -> CGFloat {
        guard let token = spec(size).time else { return 0 }
        return FontMeasure.widestTime(token: token, locale: locale, dynamicTypeSize: capped(dynamicTypeSize))
    }

    // MARK: Optical alignment

    /// How far to move a score to the right so its last digit's ink ends on the same edge as every other score's. Tabular digits
    /// share one advance, but a "1" ink ends well short of its advance and an "8" nearly reaches it; right-aligned in one column
    /// the "31" would sit a few points left of the "58". The shift is that digit's right side bearing less the smallest bearing
    /// of any digit, so no score ever moves left of its column or past the padding.
    public static func opticalShift(score: Int, size: ScoreChip.Size, dynamicTypeSize: DynamicTypeSize = .large) -> CGFloat {
        guard let last = String(score).last, let digit = last.wholeNumberValue else { return 0 }
        let bearings = FontMeasure.digitRightBearings(token: spec(size).score, dynamicTypeSize: capped(dynamicTypeSize))
        return max(0, bearings[digit] - (bearings.min() ?? 0))
    }

    private struct Key: Hashable, Sendable {
        var size: ScoreChip.Size
        var locale: String
        var dts: DynamicTypeSize
    }
    private static let widths = WidthCache<Key>()

    static func localeKey(_ locale: Locale) -> String { "\(locale.identifier)|\(locale.hourCycle)" }
}

/// Text measurement with the platform's own fonts, from a typography token and a Dynamic Type size. On iOS the text style
/// scales with the size category; on the Mac it does not.
enum FontMeasure {
    static func width(_ string: String, token: TypographyToken, dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        NSAttributedString(string: string, attributes: [.font: font(token, dynamicTypeSize)]).size().width
    }

    /// The widest of the times a locale's clock shows, at :40 past each hour, plus one point for rounding.
    static func widestTime(token: TypographyToken, locale: Locale, dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        let key = TimeKey(token: token.name, locale: ScoreChipMetrics.localeKey(locale), dts: dynamicTypeSize)
        return timeWidths.value(for: key) {
            let utc = TimeZone(identifier: "UTC")!
            let midnight = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 00:00 UTC
            let widest = (0..<24).map { hour -> CGFloat in
                let t = midnight.addingTimeInterval(Double(hour) * 3600 + 40 * 60)
                return width(TimeText.time(t, in: utc, locale: locale), token: token, dynamicTypeSize: dynamicTypeSize)
            }.max() ?? 0
            return ceil(widest) + 1
        }
    }

    private struct BearingKey: Hashable, Sendable { var token: String; var dts: DynamicTypeSize }
    private static let bearingCache = Mutex<[BearingKey: [CGFloat]]>([:])

    /// The right side bearing of each digit 0 to 9 at the token's size and weight: the advance less where the ink ends.
    static func digitRightBearings(token: TypographyToken, dynamicTypeSize: DynamicTypeSize) -> [CGFloat] {
        let key = BearingKey(token: token.name, dts: dynamicTypeSize)
        if let hit = bearingCache.withLock({ $0[key] }) { return hit }
        let ctFont = font(token, dynamicTypeSize) as CTFont
        // Shaped as a line, so the tabular alternates the font's feature settings select are the glyphs measured; a lookup by
        // character would find the proportional "1".
        let out = (0...9).map { d -> CGFloat in
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(d), attributes: [kCTFontAttributeName as NSAttributedString.Key: ctFont]))
            let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
            let ink = CTLineGetImageBounds(line, nil)
            return max(0, CGFloat(advance) - ink.maxX)
        }
        bearingCache.withLock { $0[key] = out }
        return out
    }

    /// The height of one line of a text style at a text size: where a row puts the centre of its first line.
    static func lineHeight(_ style: TextStyleName, dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        let token = TypographyToken("line/\(style.rawValue)", style, .regular, .standard, monoDigits: false, mac: .init(style, .regular), "")
        let f = font(token, dynamicTypeSize)
        #if canImport(AppKit)
        return ceil(NSLayoutManager().defaultLineHeight(for: f))
        #else
        return ceil(f.lineHeight)
        #endif
    }

    /// The widest of the five window symbols at the token's size.
    static func symbolWidth(_ token: TypographyToken, dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        let key = TimeKey(token: "symbol:" + token.name, locale: "", dts: dynamicTypeSize)
        return timeWidths.value(for: key) {
            let f = font(token, dynamicTypeSize)
            return ceil(LightWindowKind.allCases.map { kind -> CGFloat in
                #if canImport(AppKit)
                let cfg = NSImage.SymbolConfiguration(pointSize: f.pointSize, weight: nsWeight(token))
                return NSImage(systemSymbolName: LightText.symbol(kind), accessibilityDescription: nil)?.withSymbolConfiguration(cfg)?.size.width ?? f.pointSize
                #else
                let cfg = UIImage.SymbolConfiguration(pointSize: f.pointSize, weight: uiWeight(token))
                return UIImage(systemName: LightText.symbol(kind), withConfiguration: cfg)?.size.width ?? f.pointSize
                #endif
            }.max() ?? f.pointSize)
        }
    }

    private struct TimeKey: Hashable, Sendable { var token: String; var locale: String; var dts: DynamicTypeSize }
    private static let timeWidths = WidthCache<TimeKey>()

    private static func style(_ token: TypographyToken) -> (TextStyleName, FontWeightName) {
        #if os(macOS)
        (token.macStyle, token.macWeight)
        #else
        (token.style, token.weight)
        #endif
    }

    #if canImport(AppKit)
    private static func nsWeight(_ token: TypographyToken) -> NSFont.Weight { weight(style(token).1) }

    static func font(_ token: TypographyToken, _ dts: DynamicTypeSize) -> NSFont {
        let (s, w) = style(token)
        let size = NSFont.preferredFont(forTextStyle: textStyle(s)).pointSize
        return token.monospacedDigits ? .monospacedDigitSystemFont(ofSize: size, weight: weight(w)) : .systemFont(ofSize: size, weight: weight(w))
    }

    private static func textStyle(_ s: TextStyleName) -> NSFont.TextStyle {
        switch s {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        }
    }

    private static func weight(_ w: FontWeightName) -> NSFont.Weight {
        switch w {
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
    #else
    private static func uiWeight(_ token: TypographyToken) -> UIImage.SymbolWeight {
        switch style(token).1 {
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

    static func font(_ token: TypographyToken, _ dts: DynamicTypeSize) -> UIFont {
        let (s, w) = style(token)
        let traits = UITraitCollection(preferredContentSizeCategory: category(dts))
        let size = UIFont.preferredFont(forTextStyle: textStyle(s), compatibleWith: traits).pointSize
        let base = UIFont.systemFont(ofSize: size, weight: weight(w))
        guard token.monospacedDigits else { return base }
        let descriptor = base.fontDescriptor.addingAttributes([
            .featureSettings: [[UIFontDescriptor.FeatureKey.type: kNumberSpacingType, UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector]],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    private static func textStyle(_ s: TextStyleName) -> UIFont.TextStyle {
        switch s {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        }
    }

    private static func weight(_ w: FontWeightName) -> UIFont.Weight {
        switch w {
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

    private static func category(_ s: DynamicTypeSize) -> UIContentSizeCategory {
        switch s {
        case .xSmall: .extraSmall
        case .small: .small
        case .medium: .medium
        case .large: .large
        case .xLarge: .extraLarge
        case .xxLarge: .extraExtraLarge
        case .xxxLarge: .extraExtraExtraLarge
        case .accessibility1: .accessibilityMedium
        case .accessibility2: .accessibilityLarge
        case .accessibility3: .accessibilityExtraLarge
        case .accessibility4: .accessibilityExtraExtraLarge
        case .accessibility5: .accessibilityExtraExtraExtraLarge
        @unknown default: .large
        }
    }
    #endif
}

/// A small thread-safe cache for measured widths.
final class WidthCache<Key: Hashable & Sendable>: Sendable {
    private let storage = Mutex<[Key: CGFloat]>([:])
    func value(for key: Key, _ compute: () -> CGFloat) -> CGFloat {
        if let hit = storage.withLock({ $0[key] }) { return hit }
        let v = compute()
        storage.withLock { $0[key] = v }
        return v
    }
}
