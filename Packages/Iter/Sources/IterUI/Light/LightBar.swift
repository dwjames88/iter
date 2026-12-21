import IterModel
import SwiftUI

/// A capsule 12 [10] high showing one local day, midnight to midnight, in the place's zone (DESIGN 4.5).
///
/// Segments, from the engine's sun events: night until civil dawn; blue hour to sunrise; golden hour until the sun is 6° up;
/// day; golden hour from 6° to sunset; blue hour to civil dusk; night. Window outlines: each of the stop's or place's windows
/// as a rounded rectangle 4 pt taller than the bar each side, 1.5 pt ink over a 3.5 pt card-colour casing so it reads on
/// night and day alike. The now tick: 2 pt ink over a 4 pt casing, 5 pt taller than the bar each side, only when the bar's day
/// is today. Labels under it, in `caption2` [`caption`]: the sun form, the hours form, or none. It is drawn in a `Canvas`,
/// never animates, and speaks as one element.
public struct LightBar: View {
    /// What the bar shows: a day and its sun events.
    public struct Day: Sendable, Hashable {
        /// Midnight at the start of the day in `zone`, and the next midnight.
        public var start: Date
        public var end: Date
        public var zone: TimeZone
        public var civilDawn: Date?
        public var sunrise: Date?
        /// The sun 6° up, going up.
        public var goldenMorningEnd: Date?
        /// The sun 6° up, coming down.
        public var goldenEveningStart: Date?
        public var sunset: Date?
        public var civilDusk: Date?
        /// A day with no sunrise or sunset: polar day fills the bar with day, polar night with night.
        public var isPolarDay: Bool

        public init(start: Date, end: Date, zone: TimeZone, civilDawn: Date?, sunrise: Date?, goldenMorningEnd: Date?,
                    goldenEveningStart: Date?, sunset: Date?, civilDusk: Date?, isPolarDay: Bool = false) {
            self.start = start
            self.end = end
            self.zone = zone
            self.civilDawn = civilDawn
            self.sunrise = sunrise
            self.goldenMorningEnd = goldenMorningEnd
            self.goldenEveningStart = goldenEveningStart
            self.sunset = sunset
            self.civilDusk = civilDusk
            self.isPolarDay = isPolarDay
        }
    }

    public enum Labels: Sendable, Hashable {
        /// "12 AM", the sunrise symbol and time under the sunrise, "12 PM", the sunset symbol and time under the sunset, "12 AM".
        /// The times are the events of the stop the label sits above, which need not be the bar's own.
        case sun(sunrise: Date?, sunset: Date?)
        /// A narrow panel: only the sunrise and sunset labels (DESIGN 4.5).
        case sunOnly(sunrise: Date?, sunset: Date?)
        /// Where the sun times are stated elsewhere: "12 AM", "6 AM", "12 PM", "6 PM", "12 AM" ("00", "06", "12", "18", "24").
        case hours
        /// Go, where the tray carries the times.
        case none
    }

    public let day: Day
    public var windows: [TimeSpan]
    /// The instant of the now tick. Drawn only when it falls inside the bar's day.
    public var now: Date?
    public var labels: Labels
    /// The spoken summary, written by the caller from the stop rows.
    public var summary: String

    @Environment(\.self) private var env
    @ScaledMetric(relativeTo: .caption2) private var labelHeight: CGFloat = 16

    public init(day: Day, windows: [TimeSpan] = [], now: Date? = nil, labels: Labels = .hours, summary: String) {
        self.day = day
        self.windows = windows
        self.now = now
        self.labels = labels
        self.summary = summary
    }

    private static let overhang: CGFloat = 5
    private static let labelGap: CGFloat = 4
    /// The least space between two labels.
    private static let labelClearance: CGFloat = 6

    private var barHeight: CGFloat { IterLightBarMetrics.height }

    public var body: some View {
        let height = Self.overhang * 2 + barHeight + (labels == .none ? 0 : Self.labelGap + labelHeight)
        let colors = Palette(env)
        Canvas { context, size in
            draw(&context, size: size, colors: colors)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(summary)
    }

    // MARK: Colours

    struct Palette {
        let night, blue, golden, dayColor, ink, card, casing, secondary, hairline: Color
        let high: Bool
        init(_ env: EnvironmentValues) {
            night = IterColor.resolve("sky/night", in: env)
            blue = IterColor.resolve("sky/blueHour", in: env)
            golden = IterColor.resolve("sky/golden", in: env)
            dayColor = IterColor.resolve("sky/day", in: env)
            ink = IterColor.resolve("text/primary", in: env)
            card = IterColor.resolve("background/control", in: env)
            casing = IterColor.resolve("map/casing", in: env)
            secondary = IterColor.resolve("text/secondary", in: env)
            hairline = IterColor.resolve("separator/default", in: env)
            high = env.iterContrast == .increased
        }
    }

    // MARK: Geometry

    private func x(_ t: Date, _ width: CGFloat) -> CGFloat {
        let span = day.end.timeIntervalSince(day.start)
        guard span > 0 else { return 0 }
        return CGFloat(min(max(t.timeIntervalSince(day.start) / span, 0), 1)) * width
    }

    /// Segment boundaries in order, each with the colour that runs up to it. A missing event collapses its segment.
    private func segments(_ c: Palette) -> [(until: Date, color: Color)] {
        if day.sunrise == nil && day.sunset == nil { return [(day.end, day.isPolarDay ? c.dayColor : c.night)] }
        var out: [(Date, Color)] = []
        var cursor = day.start
        func add(_ t: Date?, _ color: Color) {
            let t = min(max(t ?? cursor, cursor), day.end)
            out.append((t, color))
            cursor = t
        }
        add(day.civilDawn ?? day.sunrise, c.night)
        add(day.sunrise, c.blue)
        add(day.goldenMorningEnd ?? day.sunrise, c.golden)
        add(day.goldenEveningStart ?? day.sunset, c.dayColor)
        add(day.sunset, c.golden)
        add(day.civilDusk ?? day.sunset, c.blue)
        out.append((day.end, c.night))
        return out
    }

    // MARK: Drawing

    private func draw(_ context: inout GraphicsContext, size: CGSize, colors c: Palette) {
        let width = size.width
        let top = Self.overhang
        let barRect = CGRect(x: 0, y: top, width: width, height: barHeight)
        let capsule = Path(roundedRect: barRect, cornerRadius: barHeight / 2, style: .continuous)

        // The segments, clipped to the capsule.
        var inner = context
        inner.clip(to: capsule)
        var left: CGFloat = 0
        let segs = segments(c)
        for seg in segs {
            let right = x(seg.until, width)
            if right > left { inner.fill(Path(CGRect(x: left, y: top, width: right - left, height: barHeight)), with: .color(seg.color)) }
            left = max(left, right)
        }
        // The night segment is nearly the dark window's own colour (1.1 : 1): in dark the capsule gets a 1 pt casing in the secondary text
        // colour, so the night reads as a shape and the bar as running the whole day; in light a hairline is enough.
        if !c.high {
            if env.colorScheme == .dark { context.stroke(capsule, with: .color(c.secondary), lineWidth: 1) }
            else { context.stroke(capsule, with: .color(c.hairline), lineWidth: IterStroke.hairline) }
        }
        if c.high {
            // Increase Contrast: a casing-colour divider at each segment boundary, and a 1 pt ink outline.
            for seg in segs.dropLast() {
                let bx = x(seg.until, width)
                inner.stroke(Path { $0.move(to: CGPoint(x: bx, y: top)); $0.addLine(to: CGPoint(x: bx, y: top + barHeight)) },
                             with: .color(c.casing), lineWidth: 1)
            }
            context.stroke(capsule, with: .color(c.ink), lineWidth: 1)
        }

        // Window outlines: 4 pt taller than the bar each side, 1.5 pt ink over a 3.5 pt casing.
        for w in windows {
            let x0 = x(w.start, width), x1 = x(w.end, width)
            let minWidth = IterSize.windowMinWidth + IterStroke.regular
            let rect = CGRect(x: x0 - max(0, (minWidth - (x1 - x0)) / 2), y: top - 4, width: max(x1 - x0, minWidth), height: barHeight + 8)
            let outline = Path(roundedRect: rect, cornerRadius: 4, style: .continuous)
            context.stroke(outline, with: .color(c.card), lineWidth: 3.5)
            context.stroke(outline, with: .color(c.ink), lineWidth: IterStroke.regular)
        }

        // Now: 2 pt ink over a 4 pt casing, 5 pt taller than the bar each side. Only when the bar's day is today.
        if let now, now >= day.start, now < day.end {
            let nx = x(now, width)
            let tick = Path { $0.move(to: CGPoint(x: nx, y: top - 5)); $0.addLine(to: CGPoint(x: nx, y: top + barHeight + 5)) }
            context.stroke(tick, with: .color(c.card), style: StrokeStyle(lineWidth: 4, lineCap: .butt))
            context.stroke(tick, with: .color(c.ink), style: StrokeStyle(lineWidth: 2, lineCap: .butt))
        }

        drawLabels(&context, size: size, top: top, colors: c)
    }

    private func drawLabels(_ context: inout GraphicsContext, size: CGSize, top: CGFloat, colors c: Palette) {
        let y = top + barHeight + Self.overhang + Self.labelGap
        var placed: [CGRect] = []
        func measure(_ text: Text) -> (resolved: GraphicsContext.ResolvedText, size: CGSize) {
            let resolved = context.resolve(text)
            return (resolved, resolved.measure(in: CGSize(width: size.width, height: .infinity)))
        }
        /// Draws a label with its left edge at `x0` (kept inside the bar), unless it would touch one already placed.
        func draw(_ m: (resolved: GraphicsContext.ResolvedText, size: CGSize), at x0: CGFloat) {
            let x0 = min(max(x0, 0), max(size.width - m.size.width, 0))
            let rect = CGRect(x: x0, y: y, width: m.size.width, height: m.size.height)
            if placed.contains(where: { $0.insetBy(dx: -Self.labelClearance, dy: 0).intersects(rect) }) { return }
            context.draw(m.resolved, at: CGPoint(x: rect.minX, y: rect.minY), anchor: .topLeading)
            placed.append(rect)
        }
        func place(_ text: Text, centre cx: CGFloat, anchor: UnitPoint = .center) {
            let m = measure(text)
            draw(m, at: anchor == .leading ? 0 : anchor == .trailing ? size.width - m.size.width : cx - m.size.width / 2)
        }
        let hourFont = IterFont.caption2
        let hourStyle = c.secondary
        let sunFont = IterFont.caption2.weight(.semibold).monospacedDigit()

        /// The sun labels first: they are the facts. At a large text size they are wide enough to meet, and the pair moves apart about
        /// the middle of the two events rather than lose the sunset.
        func placeSun(_ sunrise: Date?, _ sunset: Date?) {
            let r = sunrise.map { (time: $0, label: measure(sunLabel(kind: .goldenMorning, time: $0, font: sunFont, color: c.ink))) }
            let s = sunset.map { (time: $0, label: measure(sunLabel(kind: .goldenEvening, time: $0, font: sunFont, color: c.ink))) }
            var rx = r.map { x($0.time, size.width) - $0.label.size.width / 2 }
            var sx = s.map { x($0.time, size.width) - $0.label.size.width / 2 }
            if let r, let s, let a = rx, let b = sx {
                let overlap = a + r.label.size.width + Self.labelClearance - b
                if overlap > 0 { rx = a - overlap / 2; sx = b + overlap / 2 }
                // A label pushed against an edge gives its share to the other, so the pair keeps its gap while the two fit side by side.
                if let a = rx, a < 0 { rx = 0; sx = (sx ?? 0) - a }
                if let b = sx, b + s.label.size.width > size.width { let over = b + s.label.size.width - size.width; sx = size.width - s.label.size.width; rx = (rx ?? 0) - over }
            }
            if let r, let rx { draw(r.label, at: rx) }
            if let s, let sx { draw(s.label, at: sx) }
        }

        switch labels {
        case .none: break
        case .sunOnly(let sunrise, let sunset): placeSun(sunrise, sunset)
        case .sun(let sunrise, let sunset):
            placeSun(sunrise, sunset)
            // The hour labels fill what room is left, and go first.
            for (i, label) in hourLabels(step: 12).enumerated() {
                let t = Text(label).font(hourFont).foregroundStyle(hourStyle)
                place(t, centre: size.width * CGFloat(i) / 2, anchor: i == 0 ? .leading : (i == 2 ? .trailing : .center))
            }
        case .hours:
            for (i, label) in hourLabels(step: 6).enumerated() {
                let t = Text(label).font(hourFont).foregroundStyle(hourStyle)
                place(t, centre: size.width * CGFloat(i) / 4, anchor: i == 0 ? .leading : (i == 4 ? .trailing : .center))
            }
        }
    }

    private func sunLabel(kind: LightWindowKind, time: Date, font: Font, color: Color) -> Text {
        let t = TimeText.time(time, in: day.zone, locale: env.locale)
        return Text("\(Image(systemName: LightText.symbol(kind))) \(t)").font(font).foregroundStyle(color)
    }

    /// "12 AM", "12 PM", "12 AM" (step 12) or with "6 AM", "6 PM" between (step 6); "00", "12", "24" with a 24-hour clock.
    private func hourLabels(step: Int) -> [String] {
        let hours = Array(stride(from: 0, through: 24, by: step))
        let twelve = env.locale.usesTwelveHourClock
        let utc = TimeZone(identifier: "UTC")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        let base = LocalDay(year: 2026, month: 1, day: 1).start(in: utc)
        return hours.map { h in
            if !twelve { return h == 24 ? "24" : String(format: "%02d", h) }
            let d = base.addingTimeInterval(Double(h % 24) * 3600)
            return d.formatted(Date.FormatStyle(locale: env.locale, calendar: cal, timeZone: utc).hour(.defaultDigits(amPM: .abbreviated)))
        }
    }
}
