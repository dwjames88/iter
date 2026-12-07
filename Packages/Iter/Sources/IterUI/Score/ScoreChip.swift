import IterModel
import SwiftUI

/// The score chip: a light window's symbol, its start time and its score as one rounded rectangle on the Light Index ramp
/// (DESIGN 4.1). It is content, never glass.
///
/// Three sizes. **Compact**: symbol and score in a row, no time (the line beside it says the window, the time and the day).
/// **Regular** and **large**: the symbol over the time at the leading side, the score trailing.
///
/// The width is fixed by the clock format and the text size, not by the chip's own text (`ScoreChipMetrics`), so chips in a
/// column stay one width and their scores line up. The text colour is chosen from the fill's luminance, in both
/// appearances (`IterRamp.textTone`). The chip scales with Dynamic Type up to `accessibility1` and no further; at larger
/// sizes the row beside it states the same facts as text. The day word is not inside the chip: it sits under it.
///
/// The clock format comes from the environment's locale (`\.locale`), which is how a Settings override reaches it.
public struct ScoreChip: View {
    public enum Size: Sendable, CaseIterable, Hashable {
        case compact, regular, large

        /// The old name of `regular`.
        public static let small = Size.regular
        /// The old name of the chip drawn on a map pin: a compact chip.
        public static let pin = Size.compact
    }

    /// What the chip is showing besides a score. Normal is the empty set.
    public struct State: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        /// Symbol and time, "–" for the score.
        public static let loading = State(rawValue: 1 << 0)
        /// Card fill, a hairline, an en dash at regular weight where the score goes.
        public static let noForecast = State(rawValue: 1 << 1)
        /// A 1 pt dashed ink outline (dash 3 2). No fading.
        public static let lowConfidence = State(rawValue: 1 << 2)
        /// A 12 pt clock badge on the top-trailing corner.
        public static let stale = State(rawValue: 1 << 3)
        /// A 1.5 pt ink outline (in a grid).
        public static let selected = State(rawValue: 1 << 4)

        public static let normal: State = []
    }

    public let kind: LightWindowKind
    public let time: Date
    public let zone: TimeZone
    public let score: Int?
    public var size: Size
    public var state: State
    /// For VoiceOver only: the band word, the confidence and the day word ("tomorrow") that stand beside the chip.
    public var band: ScoreBand?
    public var confidence: ConfidenceLevel?
    public var dayWord: String?

    @Environment(\.self) private var env

    public init(kind: LightWindowKind, time: Date, zone: TimeZone = .autoupdatingCurrent, score: Int?, size: Size = .regular,
                state: State = .normal, band: ScoreBand? = nil, confidence: ConfidenceLevel? = nil, dayWord: String? = nil) {
        self.kind = kind
        self.time = time
        self.zone = zone
        self.score = score.map { IterRamp.clamp($0) }
        self.size = size
        self.state = state
        self.band = band
        self.confidence = confidence
        self.dayWord = dayWord
    }

    // MARK: Body

    public var body: some View {
        let spec = ScoreChipMetrics.spec(size)
        let shape = RoundedRectangle(cornerRadius: spec.corner, style: .continuous)
        let width = ScoreChipMetrics.width(size: size, locale: locale, dynamicTypeSize: typeSize)
        let field = ScoreChipMetrics.scoreFieldWidth(size: size, dynamicTypeSize: typeSize)
        let textColor = foreground
        return HStack(spacing: 0) {
            if size == .compact {
                HStack(spacing: spec.gap) {
                    symbol(spec).foregroundStyle(textColor)
                    Spacer(minLength: 0)
                    scoreText(spec, field: field, color: textColor)
                }
            } else {
                VStack(spacing: 0) {
                    symbol(spec).foregroundStyle(textColor)
                    Text(timeString)
                        .font(IterFont.font(for: spec.time!))
                        .foregroundStyle(textColor)
                        .lineLimit(1)
                        .fixedSize()
                }
                Spacer(minLength: 0)
                scoreText(spec, field: field, color: textColor)
            }
        }
        .padding(.horizontal, spec.padding)
        .padding(.vertical, 3)
        .frame(width: width)
        .frame(minHeight: spec.height * heightScale)
        .background(fill, in: shape)
        .overlay { outline(shape) }
        .overlay(alignment: .topTrailing) { if state.contains(.stale) { StaleBadge().offset(x: 4, y: -4) } }
        .dynamicTypeSize(...ScoreChipMetrics.largestTextSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .help(accessibilityText)
    }

    // MARK: Pieces

    private func symbol(_ spec: ScoreChipMetrics.Spec) -> some View {
        Image(systemName: LightText.symbol(kind))
            .symbolRenderingMode(.monochrome)
            .font(IterFont.font(for: spec.symbol))
            .imageScale(.medium)
    }

    @ViewBuilder
    private func scoreText(_ spec: ScoreChipMetrics.Spec, field: CGFloat, color: Color) -> some View {
        let font = IterFont.font(for: spec.score)
        let three = (score ?? 0) >= 100 && !isUnscored
        Group {
            if let score, !isUnscored {
                Text(score, format: .number.locale(locale)).font(font).foregroundStyle(color)
                    .fixedSize()
                    // A score of 100 is one digit wider than the field. It takes the gap and most of the trailing padding, and is
                    // scaled only as far as that needs, never below the platform's smallest text (11 pt iOS, 10 pt Mac). Nothing
                    // else is ever reduced to fit, and it is never truncated.
                    .scaleEffect(three ? threeDigitScale(spec, field: field) : 1, anchor: .trailing)
                    .offset(x: three ? max(spec.padding - 2, 0) : 0)
            } else if state.contains(.noForecast) {
                Text("–").font(font.weight(.regular)).foregroundStyle(color)
            } else {
                Text("–").font(font).foregroundStyle(color)
            }
        }
        .lineLimit(1)
        .frame(width: field + max(spec.gap - 2, 0), alignment: .trailing)
        .padding(.leading, min(spec.gap, 2))
    }

    /// The scale that fits "100" into the field, the gap and the trailing padding, floored at the platform's smallest text.
    private func threeDigitScale(_ spec: ScoreChipMetrics.Spec, field: CGFloat) -> CGFloat {
        #if os(macOS)
        let smallest: CGFloat = 10
        #else
        let smallest: CGFloat = 11
        #endif
        let dts = ScoreChipMetrics.capped(typeSize)
        let natural = FontMeasure.width("100", token: spec.score, dynamicTypeSize: dts)
        // The field, the gap less 3 pt (so the time is never touched) and the trailing padding less 2 pt (so the edge never is).
        let available = field + max(spec.gap - 3, 0) + max(spec.padding - 2, 0)
        let base = FontMeasure.font(spec.score, dts).pointSize
        return min(1, max(available / max(natural, 1), smallest / max(base, 1)))
    }

    private var isUnscored: Bool { state.contains(.loading) || state.contains(.noForecast) || score == nil }

    private var locale: Locale { env.locale }
    private var typeSize: DynamicTypeSize { env.dynamicTypeSize }
    private var contrast: ColorSchemeContrast { env.iterContrast }
    private var dark: Bool { env.colorScheme == .dark }

    private var timeString: String { TimeText.time(time, in: zone, locale: locale) }

    /// The fill: the ramp at the score; the card colour with no score.
    private var fill: Color {
        if let score, !isUnscored { return rgbColor(IterRamp.fill(score: score, dark: dark)) }
        return IterColor.resolve("background/control", in: env)
    }

    private var foreground: Color {
        if let score, !isUnscored { return rgbColor(IterRamp.text(score: score, dark: dark)) }
        return IterColor.resolve(state.contains(.loading) ? "text/secondary" : "text/primary", in: env)
    }

    private func rgbColor(_ c: RGB) -> Color {
        Color(.sRGB, red: Double(c.red) / 255, green: Double(c.green) / 255, blue: Double(c.blue) / 255, opacity: 1)
    }

    private var heightScale: CGFloat {
        // The chip's minimum height follows the text up to the cap.
        let capped = ScoreChipMetrics.capped(typeSize)
        return ScoreChip.heightScales[capped] ?? 1
    }

    private static let heightScales: [DynamicTypeSize: CGFloat] = [
        .xSmall: 0.92, .small: 0.96, .medium: 1, .large: 1, .xLarge: 1.05, .xxLarge: 1.1, .xxxLarge: 1.15, .accessibility1: 1.3,
    ]

    // MARK: Outline

    @ViewBuilder
    private func outline(_ shape: RoundedRectangle) -> some View {
        let ink = IterColor.resolve("text/primary", in: env)
        let hairline = IterColor.resolve("separator/default", in: env)
        let needsHairline = score.map { Double($0) < IterEvent.hairlineBelowScore } ?? true
        ZStack {
            if state.contains(.selected) {
                shape.strokeBorder(ink, lineWidth: IterStroke.regular)
            } else if !state.contains(.lowConfidence) && contrast == .increased {
                shape.strokeBorder(ink, lineWidth: IterStroke.thin)
            } else if needsHairline && !state.contains(.lowConfidence) {
                shape.strokeBorder(hairline, lineWidth: IterStroke.hairline)
            }
            if state.contains(.lowConfidence) {
                shape.inset(by: state.contains(.selected) ? 2.5 : 0.5)
                    .stroke(ink, style: StrokeStyle(lineWidth: IterStroke.thin, dash: [3, 2]))
            }
        }
    }

    // MARK: Words

    /// "Sunrise, 7:24 AM tomorrow, score 58, Good, high confidence".
    public var accessibilityText: String { accessibilityText(locale: locale) }

    /// The same sentence in a given locale (the clock follows it).
    public func accessibilityText(locale: Locale) -> String {
        var parts: [String] = []
        let name = LightText.name(kind)
        let clock = TimeText.time(time, in: zone, locale: locale)
        parts.append(dayWord.map { String(localized: "\(name), \(clock) \($0)", bundle: .module, locale: locale,
                                           comment: "VoiceOver: a window, its time and its day word, e.g. Sunrise, 7:24 AM tomorrow") }
                     ?? String(localized: "\(name), \(clock)", bundle: .module, locale: locale, comment: "VoiceOver: a window with its time"))
        if state.contains(.loading) {
            parts.append(String(localized: "loading the score", bundle: .module, locale: locale, comment: "VoiceOver: the chip's score is loading"))
        } else if state.contains(.noForecast) || score == nil {
            parts.append(String(localized: "No forecast", bundle: .module, locale: locale, comment: "Status word: nothing could score the window"))
        } else if let score {
            let n = score.formatted(.number.locale(locale))
            parts.append(String(localized: "score \(n)", bundle: .module, locale: locale, comment: "VoiceOver: the chip's score"))
            if let band { parts.append(band.word(locale: locale)) }
            if let confidence { parts.append(confidence.name(locale: locale).lowercased() + " " + String(localized: "confidence", bundle: .module, locale: locale, comment: "VoiceOver: word after Low, Medium, High")) }
            else if state.contains(.lowConfidence) { parts.append(String(localized: "low confidence", bundle: .module, locale: locale, comment: "VoiceOver: appended confidence")) }
        }
        if state.contains(.stale) { parts.append(String(localized: "stale", bundle: .module, locale: locale, comment: "VoiceOver: the forecast is out of date")) }
        return parts.joined(separator: ", ")
    }
}

/// The 12 pt clock badge on a stale chip's top-trailing corner: a disc in the card colour, an ink ring and two hands.
struct StaleBadge: View {
    @Environment(\.self) private var env

    var body: some View {
        let ink = IterColor.resolve("text/primary", in: env)
        let card = IterColor.resolve("background/control", in: env)
        ZStack {
            Circle().fill(card)
            Circle().strokeBorder(ink, lineWidth: 1)
            Path { p in
                p.move(to: CGPoint(x: 6, y: 3)); p.addLine(to: CGPoint(x: 6, y: 6)); p.addLine(to: CGPoint(x: 8, y: 7.5))
            }
            .stroke(ink, style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 12, height: 12)
        .accessibilityHidden(true)
    }
}
