import IterModel
import SwiftUI

/// A place in a list: the Home saved places, Results, the Mac sidebar (DESIGN 4.3: "PlaceRow"). Named `PlaceRowView` because
/// IterFeatures has a `PlaceRow` model value, and a file that imports both would not compile.
///
/// **Phone** (iOS): at least 64 high (72 in Results, with the third line). A 36 circle with the category symbol; the name in
/// `headline`; a second line in `subheadline` secondary; the regular chip trailing with the day word under it.
/// **Sidebar** (Mac): 40 high (64 in Results); no circle; the compact chip (regular in Results); the line beside a compact
/// chip says the window, the time and the day ("Sunrise 7:24 AM tomorrow").
///
/// A row is a `Button` with the plain style. Second lines truncate at the tail and put the most useful fact first. From
/// `accessibility1` the chip moves under the text and `factLine` states the same facts as text, which is the large-text
/// alternative for a chip that stops growing there. Text is `IterText`: the system's vibrant styles on glass (a row sits on
/// glass), the First Light text tokens on an opaque ground. Selection is the system list highlight in the sidebar and `selection/fill` in the iPhone sheet.
public struct PlaceRowView: View {
    public enum Style: Sendable, Hashable {
        case phone, sidebar

        /// The style of the platform this is compiled for.
        public static var platform: Style {
            #if os(macOS)
            .sidebar
            #else
            .phone
            #endif
        }
    }

    /// The chip's values, as a row carries them.
    public struct Chip: Hashable, Sendable {
        public var kind: LightWindowKind
        public var time: Date
        public var zone: TimeZone
        public var score: Int?
        public var state: ScoreChip.State
        public var band: ScoreBand?
        public var confidence: ConfidenceLevel?
        /// The day word under the chip when the window's day is not today: "tomorrow", or "tomorrow · PST".
        public var dayCaption: String?

        public init(kind: LightWindowKind, time: Date, zone: TimeZone, score: Int?, state: ScoreChip.State = [], band: ScoreBand? = nil,
                    confidence: ConfidenceLevel? = nil, dayCaption: String? = nil) {
            self.kind = kind
            self.time = time
            self.zone = zone
            self.score = score
            self.state = state
            self.band = band
            self.confidence = confidence
            self.dayCaption = dayCaption
        }

        @MainActor func view(size: ScoreChip.Size) -> ScoreChip {
            ScoreChip(kind: kind, time: time, zone: zone, score: score, size: size, state: state, band: band, confidence: confidence,
                      dayWord: dayCaption)
        }
    }

    public let name: String
    public let subtitle: String
    /// Results only: a third line.
    public var thirdLine: String?
    public let symbol: CategorySymbol
    public var chip: Chip?
    /// The facts of the chip as a line of text ("Sunrise 7:24 AM tomorrow · 58 Good"), shown under the text from
    /// `accessibility1`.
    public var factLine: String?
    public var style: Style
    public var isResults: Bool
    public var isSelected: Bool
    public let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    /// The 36 pt circle grows with the text, so the symbol in it never outgrows it.
    @ScaledMetric(relativeTo: .headline) private var circleSize: CGFloat = 36

    public init(name: String, subtitle: String, thirdLine: String? = nil, symbol: CategorySymbol, chip: Chip? = nil, factLine: String? = nil,
                style: Style = .platform, isResults: Bool = false, isSelected: Bool = false, action: @escaping () -> Void = {}) {
        self.name = name
        self.subtitle = subtitle
        self.thirdLine = thirdLine
        self.symbol = symbol
        self.chip = chip
        self.factLine = factLine
        self.style = style
        self.isResults = isResults
        self.isSelected = isSelected
        self.action = action
    }

    private var stacksChip: Bool { typeSize >= .accessibility1 }

    /// The row's minimum height: 64 on the phone (72 with a third line), 40 in the sidebar (64 in Results).
    public static func minHeight(style: Style, isResults: Bool) -> CGFloat {
        switch style {
        case .phone: isResults ? 72 : 64
        case .sidebar: isResults ? 64 : 40
        }
    }

    public var body: some View {
        Button(action: action) {
            content
                .padding(.vertical, style == .phone ? 8 : 4)
                                .frame(maxWidth: .infinity, minHeight: Self.minHeight(style: style, isResults: isResults), alignment: .leading)
                .background { if isSelected && style == .phone { RoundedRectangle(cornerRadius: IterRadius.card, style: .continuous).fill(IterTone.selection).padding(.horizontal, -12) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var content: some View {
        if stacksChip {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    if style == .phone { circle }
                    texts
                }
                if let chip { chip.view(size: .regular) }
            }
        } else {
            // 12 pt after the circle and at least 12 before the chip, once each: the text gets everything between.
            HStack(alignment: .center, spacing: 0) {
                if style == .phone { circle.padding(.trailing, 12) }
                texts
                Spacer(minLength: 12)
                if let chip { chipColumn(chip) }
            }
        }
    }

    private var circle: some View {
        CategorySymbolImage(symbol)
            .font(IterFont.subheadline)
            .foregroundStyle(IterText.primary)
            .frame(width: circleSize, height: circleSize)
            .background(.fill.tertiary, in: .circle)
            .accessibilityHidden(true)
    }

    /// The text beside the circle. Nothing here is cut off at any size: the name and the lines under it wrap, the drive figure
    /// first and never broken (`keepingLeadWhole`), and the row grows (its height is a minimum).
    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(IterFont.headline).foregroundStyle(IterText.primary)
            SeparatedLine(line: subtitle, font: IterFont.subheadline, style: AnyShapeStyle(IterText.secondary))
            if let thirdLine { SeparatedLine(line: thirdLine, font: IterFont.footnote, style: AnyShapeStyle(IterText.secondary)) }
            if stacksChip, let factLine { Text(factLine).font(IterFont.footnote).foregroundStyle(IterText.secondary) }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func chipColumn(_ chip: Chip) -> some View {
        let size: ScoreChip.Size = style == .phone || isResults ? .regular : .compact
        return VStack(alignment: .trailing, spacing: 2) {
            chip.view(size: size)
            if let caption = chip.dayCaption, style == .phone || isResults {
                Text(caption).font(IterFont.caption2).foregroundStyle(IterText.secondary).fixedSize()
            }
        }
    }

    private var accessibilityText: String {
        var parts = [name, subtitle]
        if let thirdLine { parts.append(thirdLine) }
        if let chip { parts.append(chip.view(size: .regular).accessibilityText(locale: locale)) }
        return parts.joined(separator: ", ")
    }
}
