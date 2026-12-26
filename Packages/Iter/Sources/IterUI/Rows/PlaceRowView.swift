import IterModel
import SwiftUI

/// A place in a list: Home's saved places and Results, on the iPhone, in the iPad sidebar and (Results) in the Mac sidebar (DESIGN 4.3:
/// "PlaceRow"). Named `PlaceRowView` because IterFeatures has a `PlaceRow` model value, and a file that imports both would not compile.
///
/// **Layout.** A 36 pt circle with the category symbol, 12, the text column, 10, then the **regular** chip with its day word under it,
/// the pair centred on the row's height. (Mac: no circle, the Mac regular chip.) The text column is the row's width less 48, 10 and
/// the chip: 193 pt on a 402 pt phone and 166 on a 375 with a 12-hour clock.
///
/// **Three text lines at most.**
/// 1. *Name*, `headline`: up to two lines, then shortened at the tail.
/// 2. *Figure*, `subheadline` secondary: **one line, always whole**, chosen by `ViewThatFits`: "38 min drive · 28 mi" when both parts fit,
///    otherwise "38 min drive". Absent with no location.
/// 3. *Detail*, `footnote` secondary: one line, shortened at the tail, **dropped when the name takes two lines**. A saved place's locality;
///    a result's "Arch · 1 source", led by "Low confidence · " when that applies and by an 11 pt `bookmark.fill` when it is saved.
///
/// A row is at least 76 high with three lines and 64 with two [Mac 64 and 48]. The row carries nothing else: "Confirmed", "Single
/// source" and "Saved" belong to the place card. The chip is always the regular chip. VoiceOver reads every value whole, whatever is
/// shortened. From `accessibility1` the chip moves under the text and the row states the chip's facts as a line of text.
///
/// A row is a `Button` with the plain style. Text is `IterText`: the system's vibrant styles on glass, the text tokens on an opaque ground.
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
        /// The caption under the chip (`caption2`): the day word, the zone's abbreviation when the offsets differ, or an estimated zone's
        /// offset ("tomorrow · GMT−7").
        public var caption: ChipCaption?

        public init(kind: LightWindowKind, time: Date, zone: TimeZone, score: Int?, state: ScoreChip.State = [], band: ScoreBand? = nil,
                    confidence: ConfidenceLevel? = nil, caption: ChipCaption? = nil) {
            self.kind = kind
            self.time = time
            self.zone = zone
            self.score = score
            self.state = state
            self.band = band
            self.confidence = confidence
            self.caption = caption
        }

        /// "Sunrise 7:24 AM tomorrow · 58 Good": the chip's facts as a line of text, for the sizes at which the chip leaves the row's side.
        public func factLine(locale: Locale = .current) -> String {
            var when = "\(LightText.name(kind)) \(TimeText.time(time, in: zone, locale: locale))"
            if let text = caption?.text { when += " " + text }
            guard let score else { return when }
            let n = NumberText.score(score, locale: locale)
            let value = band.map { NumberText.scoreWithBand(score, band: $0, locale: locale) } ?? n
            return String(localized: "\(when) · \(value)", bundle: .module, locale: locale, comment: "A chip's facts as a line of text, e.g. Sunrise 7:24 AM tomorrow · 58 Good")
        }

        @MainActor func view(size: ScoreChip.Size) -> ScoreChip {
            ScoreChip(kind: kind, time: time, zone: zone, score: score, size: size, state: state, band: band, confidence: confidence,
                      dayWord: caption?.dayWord, zoneIsEstimate: caption?.zoneIsEstimate ?? false)
        }
    }

    /// Line 2, built from a drive (DESIGN 4.3, 6.1). **Routed** (a router answered, and did not call its route an estimate): "38 min drive ·
    /// 28 mi", or "38 min drive" when both do not fit whole. **Anything else is a guess and says so**: "about 38 min drive", with no
    /// distance: a straight-line estimate before the router answers, a route that failed, or a route flagged as an estimate (every drive in
    /// sample mode). Never "0 min" (a drive under a minute reads 1 min). With no drive, pass no figure and the line is absent.
    ///
    /// Plain values: IterUI does not know `DriveTime`. The mapping is `DriveTime.basis.isRouted` to `isRouted`, `DriveTime.isEstimate` to
    /// `isEstimate`, `DriveTime.seconds ?? Double(minutes * 60)` to `seconds` and `DriveTime.meters` to `meters`.
    public struct Figure: Hashable, Sendable {
        public var seconds: TimeInterval
        /// The route's road distance in metres: nil before a router has answered.
        public var meters: Double?
        /// `FindDriveBasis.isRouted`: `.typicalTraffic`, `.liveTraffic` (and `.drive`); false for `.straightLine`.
        public var isRouted: Bool
        /// `DriveTime.isEstimate`: the router itself said the route is a straight-line guess.
        public var isEstimate: Bool

        public init(seconds: TimeInterval, meters: Double? = nil, isRouted: Bool, isEstimate: Bool = false) {
            self.seconds = seconds
            self.meters = meters
            self.isRouted = isRouted
            self.isEstimate = isEstimate
        }

        /// `DriveTime.isRoadRoute`.
        public var isRoadRoute: Bool { isRouted && !isEstimate }

        /// "38 min drive" or "about 38 min drive".
        func drive(locale: Locale) -> String { RowText.driveFigure(seconds: max(seconds, 60), isEstimate: !isRoadRoute, locale: locale) }

        /// "38 min drive · 28 mi": only for a routed drive with a distance.
        func full(locale: Locale) -> String? {
            guard isRoadRoute, let meters else { return nil }
            let d = drive(locale: locale), m = TimeText.roadDistance(meters: meters, locale: locale)
            return String(localized: "\(d) · \(m)", bundle: .module, locale: locale, comment: "A drive: duration and distance, e.g. 38 min · 28 mi")
        }
    }

    /// Line 3.
    public struct Detail: Hashable, Sendable {
        /// A saved place's locality, or a result's "Arch · 1 source" (`RowText.resultDetail`).
        public var text: String
        /// The place is in the library: an 11 pt `bookmark.fill` leads the line (accessibility label "Saved").
        public var isSaved: Bool
        /// The score is low confidence: "Low confidence · " leads the text.
        public var isLowConfidence: Bool

        public init(_ text: String, isSaved: Bool = false, isLowConfidence: Bool = false) {
            self.text = text
            self.isSaved = isSaved
            self.isLowConfidence = isLowConfidence
        }
    }

    public let name: String
    public var figure: Figure?
    public var detail: Detail?
    public let symbol: CategorySymbol
    public var chip: Chip?
    /// The facts of the chip as a line of text ("Sunrise 7:24 AM tomorrow · 58 Good"), shown under the text from `accessibility1`.
    public var factLine: String?
    public var style: Style
    public var isSelected: Bool
    /// The chip's caption says its day ("tomorrow"). A list whose own filter already says that day turns it off; VoiceOver reads the day either way.
    public var showsDayWord: Bool
    public let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    /// The 36 pt circle grows with the text, so the symbol in it never outgrows it.
    @ScaledMetric(relativeTo: .headline) private var circleSize: CGFloat = 36

    public init(name: String, figure: Figure? = nil, detail: Detail? = nil, symbol: CategorySymbol, chip: Chip? = nil, factLine: String? = nil,
                style: Style = .platform, isSelected: Bool = false, showsDayWord: Bool = true, action: @escaping () -> Void = {}) {
        self.name = name
        self.figure = figure
        self.detail = detail
        self.symbol = symbol
        self.chip = chip
        self.factLine = factLine
        self.style = style
        self.isSelected = isSelected
        self.showsDayWord = showsDayWord
        self.action = action
    }

    private var stacksChip: Bool { typeSize >= .accessibility1 }
    /// The phone row's circle is a decoration: from `accessibility1` it stops growing, and from `accessibility3` it goes, so the figure line
    /// ("about 16 h 32 min drive", 4.3: whole, never wrapped) has the width of the row.
    private var showsCircle: Bool { style == .phone && typeSize < .accessibility3 }

    /// Where a row's text starts, from the row's leading edge: after the circle and its 12 pt gap. From `accessibility1` the circle stops growing (36), and
    /// from `accessibility3` it goes, so the text starts at the edge. A divider between rows starts here (DESIGN 4.3); `circle` is the scaled 36.
    public static func textInset(style: Style, typeSize: DynamicTypeSize, circle: CGFloat) -> CGFloat {
        guard style == .phone, typeSize < .accessibility3 else { return 0 }
        return (typeSize >= .accessibility1 ? 36 : circle) + 12
    }

    /// The text's minimum height: it makes the row 76 high with three lines and 64 with two [Mac: 64 and 48], with 8 pt above and below.
    static func minTextHeight(style: Style, hasDetail: Bool) -> CGFloat {
        switch style {
        case .phone: hasDetail ? 60 : 48
        case .sidebar: hasDetail ? 48 : 32
        }
    }

    /// The row's minimum height with its third line shown (76) or dropped (64) [Mac 64 and 48].
    public static func minHeight(style: Style, hasDetail: Bool) -> CGFloat { minTextHeight(style: style, hasDetail: hasDetail) + 16 }

    /// How far a sidebar row's selection reaches past the row's content on each side.
    public static let selectionOutset: CGFloat = 6

    public var body: some View {
        Button(action: action) {
            content
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .iterProbe("row")
                .background { if isSelected && style == .phone { RoundedRectangle(cornerRadius: IterRadius.card, style: .continuous).fill(IterTone.selection).padding(.horizontal, -12) } }
                #if os(macOS)
                .background {
                    if isSelected && style == .sidebar {
                        // The system's own selection of a sidebar without the keyboard's focus.
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .unemphasizedSelectedContentBackgroundColor)).padding(.horizontal, -Self.selectionOutset)
                    }
                }
                #endif
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var content: some View {
        if stacksChip {
            // The chip moves under the text, on the text's leading edge, and the row states the chip's facts as a line of text.
            HStack(alignment: .top, spacing: 0) {
                if showsCircle { circle.padding(.trailing, 12) }
                VStack(alignment: .leading, spacing: 8) {
                    textColumn
                    if let chip {
                        chip.view(size: .regular)
                        Text(factLine ?? chip.factLine(locale: locale)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        } else {
            // 12 pt after the circle and 10 before the chip, once each: the text gets everything between.
            HStack(alignment: .center, spacing: 0) {
                if showsCircle { circle.padding(.trailing, 12) }
                textColumn.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, chip == nil ? 0 : 10)
                if let chip { chipColumn(chip) }
            }
        }
    }

    /// A decoration does not need to scale with the text: from `accessibility1` the circle stays at its default size, and the room it would
    /// take goes to the figure line, which is never to wrap (4.3).
    private var circle: some View {
        CategorySymbolImage(symbol)
            .font(IterFont.subheadline)
            .dynamicTypeSize(...(stacksChip ? DynamicTypeSize.large : DynamicTypeSize.accessibility5))
            .foregroundStyle(IterText.primary)
            .frame(width: stacksChip ? 36 : circleSize, height: stacksChip ? 36 : circleSize)
            .background(.fill.tertiary, in: .circle)
            .iterProbe("circle")
            .accessibilityHidden(true)
    }

    private var textColumn: some View {
        PlaceRowTextLayout(minHeight: Self.minTextHeight(style: style, hasDetail: detail != nil)) {
            Text(name)
                .font(IterFont.headline).foregroundStyle(IterText.primary)
                .lineLimit(2).truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .iterProbe("name")
                .layoutValue(key: PlaceRowRoleKey.self, value: .name)
            if let figure {
                figureLine(figure).iterProbe("figure").layoutValue(key: PlaceRowRoleKey.self, value: .figure)
            }
            if let detail {
                detailLine(detail).iterProbe("detail").layoutValue(key: PlaceRowRoleKey.self, value: .detail)
            }
        }
        .clipped()
        .iterProbe("text")
    }

    /// Line 2: whole or not at all. The drive and the distance when both fit the column; else the drive. Never wrapped and never
    /// shortened, until the text is so large that the drive alone is wider than the column (then it wraps at its words, last resort).
    @ViewBuilder private func figureLine(_ figure: Figure) -> some View {
        let font = IterFont.subheadline
        ViewThatFits(in: .horizontal) {
            if let full = figure.full(locale: locale) {
                Text(full).font(font).foregroundStyle(IterText.secondary).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }
            Text(figure.drive(locale: locale)).font(font).foregroundStyle(IterText.secondary).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            Text(figure.drive(locale: locale)).font(font).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Line 3: one line, shortened at the tail.
    private func detailLine(_ detail: Detail) -> some View {
        HStack(spacing: 4) {
            if detail.isSaved {
                Image(systemName: "bookmark.fill").font(IterFont.caption2).foregroundStyle(IterText.secondary)
                    .accessibilityLabel(String(localized: "Saved", bundle: .module, locale: locale, comment: "A place in the library"))
            }
            Text((detail.isLowConfidence ? RowText.lowConfidenceLead(locale: locale) : "") + detail.text)
                .font(IterFont.footnote).foregroundStyle(IterText.secondary)
                .lineLimit(1).truncationMode(.tail)
        }
    }

    /// The chip with the day word under it.
    private func chipColumn(_ chip: Chip) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            chip.view(size: .regular)
            if let caption = caption(of: chip) {
                Text(caption).font(IterFont.caption2).foregroundStyle(IterText.secondary).lineLimit(1).fixedSize()
            }
        }
        .iterProbe("chip")
    }

    /// What is printed under the chip: the caption, or only its zone where the day word is off.
    public func caption(of chip: Chip) -> String? {
        guard !showsDayWord, var caption = chip.caption else { return chip.caption?.text }
        caption.dayWord = nil
        return caption.text
    }

    private var accessibilityText: String {
        var parts = [name]
        if let figure { parts.append(figure.full(locale: locale) ?? figure.drive(locale: locale)) }
        if let detail {
            var d = detail.text
            if detail.isLowConfidence { d = RowText.lowConfidenceLead(locale: locale) + d }
            if detail.isSaved { d = String(localized: "Saved", bundle: .module, locale: locale, comment: "A place in the library") + ", " + d }
            parts.append(d)
        }
        if let chip { parts.append(chip.view(size: .regular).accessibilityText(locale: locale)) }
        return parts.joined(separator: ", ")
    }
}

enum PlaceRowRole: Sendable { case name, figure, detail }

struct PlaceRowRoleKey: LayoutValueKey { static let defaultValue: PlaceRowRole = .name }

/// The text column: the name (up to two lines), the figure (one whole line) and the detail (one line). The detail is dropped when the
/// name takes two lines, which only a layout can know: it asks the name for its height at the column's width and compares it with one
/// line. A dropped detail is placed out of sight (the column clips). The column is at least `minHeight` tall and centres its lines.
struct PlaceRowTextLayout: Layout {
    var minHeight: CGFloat
    /// The lines sit as the text styles' own leading sets them: headline 22, subheadline 20, footnote 18 make the 60 pt text of a
    /// 76 pt row.
    var spacing: CGFloat = 0

    private struct Parts {
        var name: LayoutSubview?
        var figure: LayoutSubview?
        var detail: LayoutSubview?
    }

    private func parts(_ subviews: Subviews) -> Parts {
        var p = Parts()
        for s in subviews {
            switch s[PlaceRowRoleKey.self] {
            case .name: p.name = s
            case .figure: p.figure = s
            case .detail: p.detail = s
            }
        }
        return p
    }

    private struct Measured {
        var nameHeight: CGFloat
        var figureHeight: CGFloat
        var detailHeight: CGFloat
        var showsDetail: Bool
        var height: CGFloat
    }

    private func measure(_ parts: Parts, width: CGFloat) -> Measured {
        let proposal = ProposedViewSize(width: width, height: nil)
        let nameH = parts.name?.sizeThatFits(proposal).height ?? 0
        let oneLine = parts.name?.sizeThatFits(.unspecified).height ?? 0
        let twoLines = nameH > oneLine + 1
        let figureH = parts.figure?.sizeThatFits(proposal).height ?? 0
        let detailH = parts.detail?.sizeThatFits(proposal).height ?? 0
        let showsDetail = parts.detail != nil && !twoLines
        var h = nameH
        if parts.figure != nil { h += spacing + figureH }
        if showsDetail { h += spacing + detailH }
        return Measured(nameHeight: nameH, figureHeight: figureH, detailHeight: detailH, showsDetail: showsDetail, height: h)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let p = parts(subviews)
        let width = proposal.width ?? max(subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0, 0)
        let m = measure(p, width: width)
        return CGSize(width: width, height: max(m.height, minHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = parts(subviews)
        let m = measure(p, width: bounds.width)
        var y = bounds.minY + (bounds.height - m.height) / 2
        let w = ProposedViewSize(width: bounds.width, height: nil)
        if let name = p.name {
            name.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: m.nameHeight))
            y += m.nameHeight
        }
        if let figure = p.figure {
            y += spacing
            figure.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: w)
            y += m.figureHeight
        }
        if let detail = p.detail {
            if m.showsDetail {
                y += spacing
                detail.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: w)
            } else {
                // Dropped: out of sight, below the clipped column.
                detail.place(at: CGPoint(x: bounds.minX, y: bounds.maxY + 1000), anchor: .topLeading, proposal: w)
            }
        }
    }
}
