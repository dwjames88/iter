import SwiftUI

/// How far a Sky Index can be trusted (BLUEPRINT §8.1). A plain value so the UI kit does not depend on `IterSky`. `none` claims nothing yet:
/// a quick forecast's score, which the full forecast will replace (DESIGN 4.6, ConfidenceBars). Not the same as an absent level (`nil`),
/// which draws no mark at all.
public enum ConfidenceLevel: Int, CaseIterable, Sendable, Hashable, Comparable {
    case none, low, medium, high

    public static func < (a: ConfidenceLevel, b: ConfidenceLevel) -> Bool { a.rawValue < b.rawValue }

    /// "None", "Low", "Medium", "High".
    public func name(locale: Locale = .current) -> String {
        switch self {
        case .none: String(localized: "None", bundle: .module, locale: locale, comment: "Confidence level: not claimed yet")
        case .low: String(localized: "Low", bundle: .module, locale: locale, comment: "Confidence level")
        case .medium: String(localized: "Medium", bundle: .module, locale: locale, comment: "Confidence level")
        case .high: String(localized: "High", bundle: .module, locale: locale, comment: "Confidence level")
        }
    }

    /// "Low Confidence", "Medium Confidence", "High Confidence": the VoiceOver and long label.
    public func phrase(locale: Locale = .current) -> String {
        switch self {
        case .none: String(localized: "No Confidence Yet", bundle: .module, locale: locale, comment: "Confidence phrase: a quick forecast claims none")
        case .low: String(localized: "Low Confidence", bundle: .module, locale: locale, comment: "Confidence phrase")
        case .medium: String(localized: "Medium Confidence", bundle: .module, locale: locale, comment: "Confidence phrase")
        case .high: String(localized: "High Confidence", bundle: .module, locale: locale, comment: "Confidence phrase")
        }
    }
}

/// A small mark for confidence plus an optional word. The level reads from the mark's shape, not its colour: three signal bars,
/// one solid for low, two for medium, three for high, the rest drawn as outlines (ink on every level); none is all three outlined.
/// Conditions component (new, not yet drawn in Figma); built to `size/confidenceMark`.
public struct ConfidenceIndicator: View {
    public let level: ConfidenceLevel
    public let showsLabel: Bool
    public let locale: Locale

    public init(_ level: ConfidenceLevel, showsLabel: Bool = true, locale: Locale = .current) {
        self.level = level
        self.showsLabel = showsLabel
        self.locale = locale
    }

    public var body: some View {
        HStack(spacing: IterSpace.xs) {
            ConfidenceMark(level: level)
            if showsLabel {
                Text(verbatim: level.name(locale: locale))
                    .font(IterFont.caption)
                    .foregroundStyle(IterColor.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: level.phrase(locale: locale)))
    }
}

/// The mark alone: three bars of rising height inside `size/confidenceMark`, as many solid as the level (`rawValue`: none has none), the
/// rest outlined.
struct ConfidenceMark: View {
    let level: ConfidenceLevel

    var body: some View {
        let d = IterSize.confidenceMark
        let width = d / 4, gap = (d - 3 * width) / 2
        HStack(alignment: .bottom, spacing: gap) {
            ForEach(0..<3, id: \.self) { i in
                let bar = RoundedRectangle(cornerRadius: width / 3, style: .continuous)
                let height = d * (0.4 + 0.3 * CGFloat(i))
                if i < level.rawValue {
                    bar.fill(IterColor.textSecondary).frame(width: width, height: height)
                } else {
                    bar.strokeBorder(IterColor.textSecondary, lineWidth: IterStroke.thin).frame(width: width, height: height)
                }
            }
        }
        .frame(width: d, height: d, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

#Preview("Confidence") {
    VStack(alignment: .leading, spacing: 8) {
        ForEach(ConfidenceLevel.allCases, id: \.self) { ConfidenceIndicator($0) }
    }
    .padding()
}
