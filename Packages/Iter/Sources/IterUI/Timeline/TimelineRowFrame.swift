import SwiftUI

/// The time shown in a row's lane.
public struct TimelineTime: Hashable, Sendable {
    public enum Weight: Sendable, Hashable {
        /// `body` semibold: leave, stop, lodging.
        case strong
        /// `subheadline` secondary: park, walk in, set up, spare.
        case quiet
    }

    /// The time as text, when it was given as text; or nil when it was given as an instant, which is written in the environment's
    /// clock when the row is drawn (so a 12-hour or 24-hour setting reaches it).
    public var text: String?
    public var instant: Date?
    public var zone: TimeZone?
    public var weight: Weight
    /// "about", set small above an estimated time.
    public var prefix: String?
    /// The day word, when the day differs from the row above: "Thu".
    public var dayWord: String?

    public init(_ text: String, weight: Weight = .strong, prefix: String? = nil, dayWord: String? = nil) {
        self.text = text
        self.instant = nil
        self.zone = nil
        self.weight = weight
        self.prefix = prefix
        self.dayWord = dayWord
    }

    /// A clock time in the place's zone, in the locale's clock.
    public init(_ date: Date, zone: TimeZone, locale: Locale, weight: Weight = .strong, prefix: String? = nil, dayWord: String? = nil) {
        self.init(TimeText.time(date, in: zone, locale: locale), weight: weight, prefix: prefix, dayWord: dayWord)
    }

    /// An instant in the place's zone, written in whichever clock the environment's locale uses when the row is drawn.
    public init(instant date: Date, zone: TimeZone, weight: Weight = .strong, prefix: String? = nil, dayWord: String? = nil) {
        self.text = nil
        self.instant = date
        self.zone = zone
        self.weight = weight
        self.prefix = prefix
        self.dayWord = dayWord
    }

    func resolvedText(locale: Locale) -> String {
        if let text { return text }
        guard let instant, let zone else { return "" }
        return TimeText.time(instant, in: zone, locale: locale)
    }
}

/// What a row puts on the spine.
enum TimelineNode: Hashable {
    /// A 10 pt ink dot: a leave.
    case dot
    /// A 7 pt ring: park, walk in, set up, spare.
    case ring
    /// A 22 [18] pt circle with the car: a drive. The spine is dashed through it.
    case car
    /// A 26 [20] pt `accent/emphasis` plate with a number or a symbol.
    case plate(number: Int?, symbol: String?)
    /// A dashed ring with a plus: the Add Stop row's mark, the size of a drive's circle.
    case addStop
    /// A hollow plate in `map/pinInactive` with no number: a skipped stop (R7-4).
    case skipped
    /// Nothing: the spine runs through (a detail opened under a row).
    case none
}

/// Whether the spine continues above and below a row.
public enum TimelineSpine: Sendable, Hashable {
    case through, start, end, alone
}

/// Which halves of a row's spine are dashed (2 on, 4 off): the drive is dashed for the whole stretch from the Leave dot to the Park
/// ring, so the Leave row dashes below its dot, the Drive row all the way, and the Park row above its ring.
struct TimelineDash: OptionSet, Hashable {
    let rawValue: Int
    static let above = TimelineDash(rawValue: 1)
    static let below = TimelineDash(rawValue: 2)
    static let both: TimelineDash = [.above, .below]
}

public extension EnvironmentValues {
    /// True inside a `timelineColumn()`: rows then phase their dashes from the column's top, so a dashed stretch that runs through
    /// several rows is one unbroken pattern.
    @Entry internal var iterInTimelineColumn: Bool = false
}

private let timelineColumnSpace = "iterTimelineColumn"

public extension View {
    /// Marks a stack of timeline rows as one column: the dashed spine of a drive keeps its rhythm across the rows it runs through.
    /// Apply it to the `VStack` or `LazyVStack` that holds the rows.
    func timelineColumn() -> some View {
        coordinateSpace(name: timelineColumnSpace).environment(\.iterInTimelineColumn, true)
    }
}

/// One row of a day: a time lane, the spine with its node, and the content (DESIGN 4.4). Heights are minimums.
struct TimelineRowFrame<Content: View>: View {
    /// Where the time and the node sit: on the content's first line (a leave, a drive, a step), or centred on the row (a
    /// stop, whose module is the row).
    enum Alignment { case firstLine, centre }

    var time: TimelineTime?
    var node: TimelineNode
    var alignment: Alignment = .firstLine
    var spine: TimelineSpine = .through
    var dash: TimelineDash = []
    var minHeight: CGFloat
    /// The text style of the content's first line: its line height sets where the node and the time sit.
    var firstLine: TextStyleName = .subheadline
    /// Above and below the content. A drive with lines under it takes none below its text, and the lines none above: they follow the text
    /// directly, and their height is the lines' own (4.4: 16 [12] for each).
    var topPadding: CGFloat = 4
    var bottomPadding: CGFloat = 4
    /// How a row reads to VoiceOver: one element (`.combine`), or the content's own elements kept (`.contain`), as for the lines under
    /// a drive, where Add Price is a button of its own.
    var children: AccessibilityChildBehavior = .combine
    @ViewBuilder var content: Content

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    @Environment(\.self) private var env
    @Environment(\.iterInTimelineColumn) private var inColumn
    // The nodes grow with the text, so a number or a symbol in them is never larger than its circle.
    @ScaledMetric(relativeTo: .caption) private var plateSize = TimelineMetrics.plate
    @ScaledMetric(relativeTo: .caption) private var carSize = TimelineMetrics.driveNode
    @ScaledMetric(relativeTo: .caption) private var dotSize = TimelineMetrics.dot
    @ScaledMetric(relativeTo: .caption) private var ringSize = TimelineMetrics.ring

    private var collapsed: Bool { typeSize >= TimelineMetrics.collapsesFrom }
    private var lane: CGFloat { collapsed ? 0 : TimelineMetrics.laneWidth(locale: locale, dynamicTypeSize: typeSize) }

    private var nodeSize: CGFloat {
        switch node {
        case .dot: dotSize
        case .ring: ringSize
        case .car: carSize
        case .plate: plateSize
        case .addStop: carSize
        case .skipped: plateSize
        case .none: 0
        }
    }

    /// How far the stop plate (the largest node) has grown past its default size, half of it on each side.
    private var plateGrowth: CGFloat { (plateSize - TimelineMetrics.plate) / 2 }

    /// The spine's centre: the lane plus `timeline/spineGap` (22 [18]), which clears the stop plate from the lane's times by 8 pt, and
    /// more as the plate grows with the text. With the lane gone it is that gap alone. Every row computes the same number, so the
    /// spine is one straight line.
    private var spineX: CGFloat { lane + IterTimelineMetrics.spineGap + plateGrowth }

    /// **One content edge** for every row at every text size: the plate's radius plus 8 [7] after the spine's centre
    /// (`timeline/contentGap`, 21 [17], plus the plate's growth). Every row's text and the stop module's leading edge start here, whatever
    /// its node, and with the lane collapsed so does a row's time.
    private var contentEdge: CGFloat { spineX + IterTimelineMetrics.contentGap + plateGrowth }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: contentEdge, height: 0)
            VStack(alignment: .leading, spacing: 2) {
                if collapsed, let time { timeText(time, alignment: .leading).iterProbe("time") }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .iterProbe("content")
            .padding(.top, topPadding)
            .padding(.bottom, bottomPadding)
        }
        .frame(minHeight: minHeight, alignment: .top)
        .background { Color.clear.iterProbe("row") }
        .background(alignment: .topLeading) { spineAndLane }
        // A row reads as one line: the time, then what happens at it.
        .accessibilityElement(children: children)
    }

    private func mid(_ height: CGFloat) -> CGFloat {
        switch alignment {
        case .centre: height / 2
        case .firstLine: FontMeasure.lineHeight(firstLine, dynamicTypeSize: typeSize) / 2 + 4
        }
    }

    private var spineAndLane: some View {
        GeometryReader { g in
            let h = g.size.height
            let y = mid(h)
            let columnY = inColumn ? g.frame(in: .named(timelineColumnSpace)).minY : 0
            ZStack(alignment: .topLeading) {
                spineLine(height: h, mid: y, columnY: columnY).accessibilityHidden(true)
                nodeView.iterProbe("node").position(x: spineX, y: y).accessibilityHidden(true)
                if !collapsed, let time {
                    timeText(time, alignment: .trailing)
                        .iterProbe("time")
                        .frame(width: lane, alignment: .trailing)
                        .position(x: lane / 2, y: y)
                }
            }
        }
    }

    // MARK: Spine

    /// The Mac's trip column (`usesOpaqueSystemFills`): the ground is the system's, so the rail and the badges it runs into are too.
    private var isOnSystemGround: Bool {
        #if os(macOS)
        env.usesOpaqueSystemFills
        #else
        false
        #endif
    }

    /// The spine's colour, and the edge of a drive's badge on it: `separator/default` on First Light's paper; the system's secondary label on the system's ground, where the separator is 1.3:1
    /// and the tertiary label 1.9:1 in light, too faint for a line that carries the order of the day.
    private var rail: Color {
        #if os(macOS)
        if isOnSystemGround { return Color(nsColor: .secondaryLabelColor) }
        #endif
        return IterColor.resolve("separator/default", in: env)
    }

    /// What a badge on the spine (a drive's, Add Stop's) is filled with, to hide the spine behind it.
    private var badgeFill: Color { isOnSystemGround ? IterColor.windowGround : IterColor.resolve("background/control", in: env) }

    private func spineLine(height: CGFloat, mid: CGFloat, columnY: CGFloat) -> some View {
        let top: CGFloat = (spine == .start || spine == .alone) ? mid : 0
        let bottom: CGFloat = (spine == .end || spine == .alone) ? mid : height
        let color: Color = env.iterContrast == .increased ? IterColor.resolve("text/primary", in: env) : rail
        // Two halves, split at the node, so either can be dashed; the node covers the join.
        let pieces: [(from: CGFloat, to: CGFloat, dashed: Bool)] = [(top, min(mid, bottom), dash.contains(.above)), (max(mid, top), bottom, dash.contains(.below))]
            .filter { $0.to > $0.from }
        return ZStack {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                Path { p in
                    p.move(to: CGPoint(x: spineX, y: piece.from))
                    p.addLine(to: CGPoint(x: spineX, y: piece.to))
                }
                .stroke(color, style: piece.dashed
                        // 2 on, 4 off, phased from the column's top so the pattern runs unbroken through the rows of a drive.
                        ? StrokeStyle(lineWidth: TimelineMetrics.spineWidth, lineCap: .butt, dash: [2, 4], dashPhase: (columnY + piece.from).truncatingRemainder(dividingBy: 6))
                        : StrokeStyle(lineWidth: TimelineMetrics.spineWidth, lineCap: .butt))
            }
        }
    }

    // MARK: Nodes

    @ViewBuilder private var nodeView: some View {
        let ink = IterColor.resolve("text/primary", in: env)
        let card = IterColor.resolve("background/control", in: env)
        switch node {
        case .dot:
            Circle().fill(ink).frame(width: dotSize, height: dotSize)
        case .ring:
            Circle().fill(card).overlay(Circle().strokeBorder(ink, lineWidth: IterStroke.regular))
                .frame(width: ringSize, height: ringSize)
        case .car:
            Circle().fill(badgeFill)
                .overlay(Circle().strokeBorder(rail, lineWidth: IterStroke.thin))
                .overlay(Image(systemName: "car").font(IterFont.caption2).foregroundStyle(IterText.secondary).imageScale(.small))
                .frame(width: carSize, height: carSize)
        case .plate(let number, let symbol):
            Circle().fill(IterTone.accentEmphasis)
                .overlay {
                    if let number {
                        Text(number, format: .number.locale(locale)).font(IterFont.caption.weight(.bold).monospacedDigit()).foregroundStyle(IterTone.onAccent)
                    } else if let symbol {
                        Image(systemName: symbol).font(IterFont.caption2.weight(.semibold)).foregroundStyle(IterTone.onAccent)
                    }
                }
                .frame(width: plateSize, height: plateSize)
        case .none:
            EmptyView()
        case .skipped:
            // Hollow: the panel shows through the ring, and the dashed spine of the bridging leg stops at it.
            Circle().fill(card)
                .overlay(Circle().strokeBorder(IterColor.resolve("map/pinInactive", in: env), lineWidth: IterStroke.regular))
                .frame(width: plateSize, height: plateSize)
        case .addStop:
            Circle().fill(badgeFill)
                .overlay(Circle().strokeBorder(IterText.secondary, style: StrokeStyle(lineWidth: IterStroke.regular, dash: [3, 2])))
                .overlay(Image(systemName: "plus").font(IterFont.caption2.weight(.semibold)).foregroundStyle(IterText.secondary))
                .frame(width: carSize, height: carSize)
        }
    }

    // MARK: Time

    @ScaledMetric(relativeTo: .caption2) private var smallLine: CGFloat = 13

    private func timeText(_ t: TimelineTime, alignment: HorizontalAlignment) -> some View {
        let frameAlignment: SwiftUI.Alignment = alignment == .leading ? .leading : .trailing
        let shown = t.resolvedText(locale: locale)
        let label = collapsed ? [t.prefix, shown, t.dayWord].compactMap { $0 }.joined(separator: " ") : shown
        let main = Text(label)
            .font(t.weight == .strong ? IterFont.timelineTime : IterFont.subheadline.monospacedDigit())
            .foregroundStyle(t.weight == .strong ? AnyShapeStyle(IterText.primary) : AnyShapeStyle(IterText.secondary))
            .lineLimit(1)
            .fixedSize()
        return main
            .overlay(alignment: frameAlignment == .leading ? .topLeading : .topTrailing) {
                if let prefix = t.prefix, !collapsed { Text(prefix).font(IterFont.caption2).foregroundStyle(IterText.secondary).fixedSize().offset(y: -smallLine) }
            }
            .overlay(alignment: frameAlignment == .leading ? .bottomLeading : .bottomTrailing) {
                if let day = t.dayWord, !collapsed { Text(day).font(IterFont.caption2).foregroundStyle(IterText.secondary).fixedSize().offset(y: smallLine) }
            }
    }
}
