import SwiftUI
import IterAstro
import IterFeatures
import IterModel
import IterSky
import IterUI

// The place card's modules (DESIGN 2.4). Each reads the place's `ConditionsModel` and draws what it holds: a figure the model does not
// have is left out or says why, never a 0. All are `ModuleCard`s (the kit's fill, corner and padding), so they sit on the panel's surface
// and take its width; none has a fixed height.

/// Where a figure came from, as one `footnote` line under the module that shows it (DESIGN 6.1, 6.5): the source, its run, its age; a
/// shield and the origin's own label first when the source is military; a warning symbol and "Stale, as of …" when it is old.
struct SourceFoot: View {
    var fact: FreshnessFact?
    var now: Date
    var zone: TimeZone

    @Environment(\.locale) private var locale

    var body: some View {
        if let fact {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if fact.isMilitary { Image(systemName: "shield.lefthalf.filled").accessibilityHidden(true) }
                if fact.isStale { Image(systemName: "exclamationmark.triangle").foregroundStyle(IterTone.warning).accessibilityHidden(true) }
                Text(PlaceText.sourceLine(fact, now: now, zone: zone, locale: locale).brokenOnlyAtDots)
            }
            .font(IterFont.footnote).foregroundStyle(IterText.secondary)
            .accessibilityElement(children: .combine)
        }
    }
}

extension SourceFoot {
    /// Whether a module of the card shows its source while there is nothing wrong with it. Not on the Mac: Why and Sources have it, and the module keeps
    /// the line only to say that it is stale.
    static var showsRoutineSource: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }
}

extension ConditionsModel {
    /// The detail of the `kind` window of the selected day: its span, score, contributors and notes. One lookup for every module.
    func window(_ kind: LightWindowKind?) -> WindowDetail? { kind.flatMap { k in windows.first { $0.kind == k } } }
    /// The window the header chip names: the headline's.
    var headlineWindow: WindowDetail? { window(headline?.kind) }
}

/// A symbol and its text on one line, the text starting after a slot of one width whatever the symbol, so the status line and the terrain
/// line of Next light start their words at the same place (DESIGN 2.4 module 3).
private struct SlottedLine<Icon: View, Words: View>: View {
    @ViewBuilder var icon: Icon
    @ViewBuilder var words: Words

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            icon.frame(width: PanelMetrics.iconSlot, alignment: .leading)
            words
        }
    }
}

// MARK: - 3. Next light

/// Module 3's reading of the light at a place at `now`, worked out once (DESIGN 2.4): the window it is about, its span and detail, whether it
/// is on, the countdown and the words over it, the day line, the score or the reason there is none, when the light ends, the terrain line,
/// the light bar and the foot. Module 3 draws it and so does Light here (R11-7): one derivation, so the two never disagree.
///
/// **The window** is today's choice (the headline's, else the first not yet over, else the day's first) while that has not ended. Never a
/// window that is over, counted to or named as coming: with nothing chosen on today, a choice that has ended gives way to the week's next
/// window (`WeekCell.isNext`, the one Find's card follows), counted to from now, on its own day, with its own score or none; a window the
/// user or the host's follow chose (`selectedWindow`) is kept, and once over reads as past ("Sunrise 1 h 4 min ago", `TimeText.countdown`).
/// When the module is about the next window, its detail is another day's and not reachable: no "golden until" line, no terrain line and no
/// Why link.
struct NextLightValues: Equatable {
    /// The window and what the module says of it.
    struct Window: Equatable {
        var kind: LightWindowKind
        var span: TimeSpan
        var inProgress: Bool
        /// What the day line is made from: the day it names (the selected day) and whether it names it as a night ("tonight").
        var day: LocalDay
        var isNight: Bool
        var overline: String
        var dayLine: String
        var countdown: String
        var start: String
        var bar: LightBar.Day
        /// The now tick: only when the day is today.
        var barNow: Date?
        var labels: LightBar.Labels
        var summary: String
    }

    /// "58 Good · High confidence": the score, the word after the dot, the bars' level and the band.
    struct Score: Equatable {
        var text: String
        var word: String?
        var level: ConfidenceLevel?
        var band: ScoreBand?

        var line: String { [text, word].compactMap { $0 }.joined(separator: " · ") }
    }

    /// What the score line, the chip and the foot need of a score, whoever's it is: the headline's, or the next window's own.
    struct Shown: Equatable {
        var value: Int
        var band: LightBand
        var confidence: Confidence
        var isProvisional: Bool
        var isStale: Bool
    }

    /// The foot's one line: "Stale, as of 6:29 AM", the quick foot, or the forecast's source line.
    enum Foot: Equatable {
        case stale(asOf: String)
        case quick(String)
        case source
    }

    var now: Date
    var zone: TimeZone
    var today: LocalDay
    var headline: HeadlineScore?
    var detail: WindowDetail?
    var isLoading: Bool
    var isPastDay: Bool
    /// "This day has passed": module 3's words for a day that is over, which Light here draws too.
    var pastDayTitle: String
    var window: Window?
    /// The score of the window module 3 is about, as the score line and the chip draw it: the headline's, or (module 3 about the next
    /// window) that window's own; nil when it has none.
    var shown: Shown?
    /// The score line's words.
    var score: Score?
    /// True while the answer for the window's score has not come (its day is not held yet): the score slot says nothing, and never "No forecast".
    var scoreIsWaiting = false
    /// The score "Why" explains: the headline's, only while the window is the one the headline names.
    var whyScore: Int?
    /// Why there is no score, when the data layer gave reasons.
    var reasons: String?
    var lightEnds: String?
    var terrain: String?
    /// The forecast's source: the foot's source line, which also keeps the foot's height in every state.
    var forecast: FreshnessFact?
    var foot: Foot

    @MainActor init(conditions: ConditionsModel, now: Date, locale: Locale, isNarrow: Bool, isSample: Bool) {
        let zone = conditions.place.timeZone, today = LocalDay(now, in: zone), headline = conditions.headline
        let windows = conditions.timeline.windows
        // Today's choice, as it has always been made: the headline's window, else the first not yet over, else the day's first.
        let kind = headline?.kind ?? windows.first(where: { $0.span.end > now })?.kind ?? windows.first?.kind
        let span = kind.flatMap { k in windows.first { $0.kind == k }?.span }
        // A window the user chose, or the host's follow did (the model cannot tell them apart), is never replaced. With nothing chosen on
        // today, a choice that is over gives way to the week's next window, the cell Find's card follows (`WeekCell.isNext`).
        let isChosen = conditions.selectedWindow != nil
        let isAbout = !isChosen && conditions.selectedDay == today && (span.map { $0.end <= now } ?? false)
        let next = isAbout ? conditions.week.flatMap(\.cells).first(where: { $0.isNext }) : nil
        let detail = isAbout ? nil : conditions.window(kind)
        self.now = now
        self.zone = zone
        self.today = today
        self.headline = headline
        self.detail = detail
        isLoading = if case .loading = conditions.status { true } else { false }
        isPastDay = if case .pastDay = conditions.status { true } else { false }
        pastDayTitle = String(localized: "This day has passed", locale: locale)

        if isAbout {
            window = next.flatMap { cell in
                cell.span.map { Self.makeWindow(cell.kind, $0, day: cell.day, timeline: conditions.timeline(for: cell.day), today: today, now: now,
                                               zone: zone, locale: locale, isNarrow: isNarrow, isChosen: false) }
            }
        } else if let kind, let span {
            window = Self.makeWindow(kind, span, day: conditions.selectedDay, timeline: conditions.timeline, today: today, now: now, zone: zone,
                                     locale: locale, isNarrow: isNarrow, isChosen: isChosen)
        } else {
            window = nil
        }

        // The score is the window's own: the headline's while the window is the headline's, the next window's cell's when module 3 is about it.
        let shown: Shown? = if isAbout {
            next.flatMap { (cell: WeekCell) -> Shown? in
                guard let value = cell.score, let band = cell.band, let confidence = cell.confidence else { return nil }
                return Shown(value: value, band: band, confidence: confidence, isProvisional: cell.isProvisional, isStale: cell.isStale)
            }
        } else {
            headline.map { Shown(value: $0.value, band: $0.band, confidence: $0.confidence, isProvisional: $0.isProvisional, isStale: $0.isStale) }
        }
        self.shown = shown
        scoreIsWaiting = next.map { $0.load == .loading } ?? false
        whyScore = isAbout ? nil : headline?.value
        if let shown {
            let isQuick = shown.isProvisional
            let level = isQuick ? ConfidenceLevel.none : PanelMapping.level(shown.confidence), band = PanelMapping.band(shown.band)
            let score = band.map { NumberText.scoreWithBand(shown.value, band: $0, locale: locale) } ?? NumberText.score(shown.value, locale: locale)
            let word = isQuick ? StatusWord.quickForecast.text(locale: locale) : level.map { String(localized: "\($0.name(locale: locale)) confidence", locale: locale) }
            self.score = Score(text: score, word: word, level: level, band: band)
        } else {
            score = nil
        }
        if !isAbout, case .unavailable(let reasons) = conditions.status, !reasons.isEmpty {
            self.reasons = reasons.map(ConditionsText.phrase).joined(separator: "; ")
        } else {
            reasons = nil
        }
        lightEnds = detail.map { PlaceText.lightEnds($0, zone: zone, locale: locale) }
        terrain = detail.flatMap { PlaceText.terrainLine($0, zone: zone, locale: locale) }

        let forecast = conditions.freshness(for: .forecast)
        self.forecast = forecast
        if let shown, shown.isStale {
            foot = .stale(asOf: TimeText.time(conditions.generatedAt ?? now, in: zone, locale: locale))
        } else if shown?.isProvisional == true, let fact = forecast {
            foot = .quick(PlaceText.quickFoot(sourceName: fact.sourceName, isSample: isSample, locale: locale))
        } else {
            foot = .source
        }
    }

    /// The window `kind` at `span` on `day`, worked out at `now`: ahead ("Sunrise in 13 h 04 min"), on ("Sunrise ends in 18 min"), or, when
    /// the user chose it and it is over, past: the window's name alone and how long ago it began, in the kit's own past form ("Sunrise
    /// 1 h 5 min ago", DESIGN 1238). The day's bar and sun labels are `timeline`'s, with the now tick only on today's.
    @MainActor private static func makeWindow(_ kind: LightWindowKind, _ span: TimeSpan, day: LocalDay, timeline: LightTimeline, today: LocalDay,
                                              now: Date, zone: TimeZone, locale: Locale, isNarrow: Bool, isChosen: Bool) -> Window {
        let inProgress = span.start <= now && now < span.end
        let name = LightText.name(kind), isNight = kind == .night
        let overline: String, countdown: String
        if isChosen && span.end <= now {
            overline = name
            countdown = TimeText.countdown(-max(60, now.timeIntervalSince(span.start)), locale: locale)
        } else {
            overline = inProgress ? String(localized: "\(name) ends in", locale: locale, comment: "Next light: the window is on now")
                                  : String(localized: "\(name) in", locale: locale, comment: "Next light: counting to the window's start")
            countdown = TimeText.countdownNumber((inProgress ? span.end : span.start).timeIntervalSince(now), locale: locale)
        }
        return Window(kind: kind, span: span, inProgress: inProgress, day: day, isNight: isNight, overline: overline,
                      dayLine: TimeText.dayAndDate(day, today: today, isNight: isNight, locale: locale), countdown: countdown,
                      start: TimeText.time(span.start, in: zone, locale: locale), bar: PanelMapping.lightBarDay(timeline, zone: zone),
                      barNow: day == today ? now : nil,
                      labels: isNarrow ? .sunOnly(sunrise: timeline.sunrise, sunset: timeline.sunset) : .sun(sunrise: timeline.sunrise, sunset: timeline.sunset),
                      summary: lightSummary(kind, span, day: day, timeline: timeline, zone: zone, locale: locale))
    }

    /// "Light on Tuesday, December 8. Sunrise 7:24 AM, golden hour from 7:24 AM until 8:05 AM. Sunset 4:58 PM."
    private static func lightSummary(_ kind: LightWindowKind, _ span: TimeSpan, day: LocalDay, timeline: LightTimeline, zone: TimeZone, locale: Locale) -> String {
        let day = TimeText.longDay(day, locale: locale)
        var parts = [String(localized: "Light on \(day).", locale: locale)]
        if let rise = timeline.sunrise { parts.append(String(localized: "Sunrise \(TimeText.time(rise, in: zone, locale: locale)).", locale: locale)) }
        parts.append(String(localized: "\(LightText.name(kind)) from \(TimeText.time(span.start, in: zone, locale: locale)) until \(TimeText.time(span.end, in: zone, locale: locale)).", locale: locale))
        if let set = timeline.sunset { parts.append(String(localized: "Sunset \(TimeText.time(set, in: zone, locale: locale)).", locale: locale)) }
        return parts.joined(separator: " ")
    }
}

/// The answer: the next window's countdown, its start, its score and how far to trust it, when the light ends and what the skyline takes,
/// the day's light bar with the window outlined, and the source line (on the Mac only a stale or quick one) with the link to Why. Without a score the time and the bar stay
/// (they are computed on the device) and the score is replaced by the reason.
struct NextLightModule: View {
    var conditions: ConditionsModel
    var now: Date
    /// A narrow panel (the docked Mac card, Slide Over): "golden until" has its own line and the light bar keeps only its sun labels.
    var isNarrow: Bool
    /// A sample run: its quick foot names the sample data, which has no further sources loading.
    var isSample: Bool
    /// Whether the foot names the forecast's source while there is nothing wrong with it: the platform's rule, and on for the test that compares the
    /// module with its older form.
    var showsRoutineSource = SourceFoot.showsRoutineSource
    /// Whether the day at the end of the first line is a value of its own, with a capital on the Mac (`asStandaloneValue`): off for the same test, whose older form draws the word as it is.
    var capitalizesDay = true
    @Binding var showsWhy: Bool

    @Environment(\.locale) private var locale

    /// What the module draws: module 3's one derivation (Light here draws the same value).
    var light: NextLightValues { NextLightValues(conditions: conditions, now: now, locale: locale, isNarrow: isNarrow, isSample: isSample) }

    var body: some View {
        let light = self.light
        IterUI.ModuleCard(minHeight: PanelMetrics.nextLightHeight(hasTerrain: light.terrain != nil)) {
            if light.isPastDay { pastDay(light) } else if let window = light.window { content(light, window) }
        }
    }

    private func content(_ light: NextLightValues, _ window: NextLightValues.Window) -> some View {
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.overline); Spacer(minLength: 8); Text(capitalizesDay ? window.dayLine.asStandaloneValue : window.dayLine).multilineTextAlignment(.trailing)
            }
            .font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { countdown(window.countdown); Spacer(minLength: 8); startTime(window.start) }
                VStack(alignment: .leading, spacing: 0) { countdown(window.countdown); startTime(window.start) }
            }
            scoreLine(light)
            if let terrain = light.terrain {
                // Small, so that it ends 4 pt or more before the words that every line of the module starts at the same place.
                SlottedLine { Image(systemName: "mountain.2").font(IterFont.caption2).imageScale(.small).accessibilityHidden(true) } words: {
                    Text(terrain).fixedSize(horizontal: false, vertical: true)
                }
                .font(IterFont.footnote).foregroundStyle(IterText.primary)
            }
            LightBar(day: window.bar, windows: [window.span], now: window.barNow, labels: window.labels, summary: window.summary)
            footRow
        }
        .redacted(reason: light.isLoading ? .placeholder : [])
    }

    /// The foot and, trailing, the link to Why. The foot is one line, whatever the state. Where the source line and the link do not share a row, the
    /// link has the row under it; the source line, the longer of the two feet, decides that in both states, so nothing moves when the full forecast lands.
    /// On the Mac the routine source line is not drawn (`SourceFoot.showsRoutineSource`): the row is the link alone, or a stale or quick foot beside it.
    @ViewBuilder var footRow: some View {
        let light = self.light, why = light.whyScore.map(whyButton)
        if light.foot != .source || showsRoutineSource {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { ZStack(alignment: .leading) { if showsRoutineSource { sourceFoot(light).hidden() }; foot(light) }; Spacer(minLength: 8); why }
                VStack(alignment: .leading, spacing: 4) { foot(light); HStack { Spacer(minLength: 0); why } }
            }
        } else if let why {
            HStack { Spacer(minLength: 0); why }
        }
    }

    private func sourceFoot(_ light: NextLightValues) -> SourceFoot { SourceFoot(fact: light.forecast, now: light.now, zone: light.zone) }

    private func countdown(_ text: String) -> some View {
        Text(text).font(IterFont.display).foregroundStyle(IterText.primary).lineLimit(1).minimumScaleFactor(1)
            .fixedSize()
    }

    private func startTime(_ text: String) -> some View {
        Text(text).font(IterFont.timeLarge.weight(.bold).monospacedDigit()).foregroundStyle(IterText.primary)
            .fixedSize()
    }

    /// "58 Good · High confidence" and, trailing, when the light ends; or the reason there is no score. While the score is a quick forecast
    /// the word after the dot is "Quick forecast" and the bars are at level none: no confidence is claimed beside a dashed chip, and nothing
    /// moves when the full forecast lands (DESIGN 2.4, L1).
    @ViewBuilder private func scoreLine(_ light: NextLightValues) -> some View {
        if let score = light.score {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { confidence(score); Spacer(minLength: 8); lightEnds(light) }
                VStack(alignment: .leading, spacing: 2) { confidence(score); lightEnds(light) }
            }
            .font(IterFont.footnote)
        } else if !light.isLoading && !light.scoreIsWaiting {
            StatusLabel(.noForecast, locale: locale)
            if let reasons = light.reasons {
                Text(reasons).font(IterFont.footnote).foregroundStyle(IterText.secondary)
            }
        }
    }

    private func confidence(_ score: NextLightValues.Score) -> some View {
        SlottedLine {
            if let level = score.level { ConfidenceIndicator(level, showsLabel: false, locale: locale) }
        } words: {
            Text(score.line).foregroundStyle(IterText.primary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func lightEnds(_ light: NextLightValues) -> some View {
        if let ends = light.lightEnds { Text(ends).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true) }
    }

    /// The source line, or while the score is a quick forecast "Quick forecast from MET Norway" ("Quick forecast · Sample data" in a sample run)
    /// in its place; a forecast past its limit is "Stale, as of 6:29 AM". One line in every state, so the module is as tall quick as final
    /// (DESIGN 2.4 States, L3).
    @ViewBuilder private func foot(_ light: NextLightValues) -> some View {
        switch light.foot {
        case .stale(let asOf):
            StatusLabel(.stale(asOf: asOf), size: .footnote, locale: locale)
        case .quick(let text):
            Text(text).font(IterFont.footnote).foregroundStyle(IterText.secondary).lineLimit(1)
        case .source:
            sourceFoot(light)
        }
    }

    private func whyButton(_ score: Int) -> some View {
        Button { showsWhy.toggle() } label: {
            HStack(spacing: 4) {
                Text("Why \(NumberText.score(score, locale: locale))").font(IterFont.subheadline.weight(.semibold))
                Image(systemName: "chevron.right").font(IterFont.caption.weight(.semibold)).rotationEffect(.degrees(showsWhy && !PanelMetrics.whyIsPopover ? 90 : 0))
            }
            .foregroundStyle(IterText.primary)
            .panelHitArea()
        }
        .buttonStyle(.plain)
        .popover(isPresented: Binding(get: { showsWhy && PanelMetrics.whyIsPopover }, set: { showsWhy = $0 })) {
            WhyModule(conditions: conditions, now: now).frame(width: PanelMetrics.whyPopoverWidth).padding(.vertical, 8)
        }
        .accessibilityHint(String(localized: "Shows what moved the score", locale: locale))
    }

    private func pastDay(_ light: NextLightValues) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(light.pastDayTitle).font(IterFont.headline)
            Button("Today") { conditions.select(day: light.today) }.buttonStyle(.bordered)
        }
    }
}

// MARK: - 3a. Why

/// "Why 58": a caption that says what the values measure ("Averages over the window, 7:24 AM to 8:05 AM", the scored window's own start and
/// end as displayed), then one `FactorRow` per contributor in the engine's order, each note in words, each confidence cause, and the source
/// of every figure that fed a row. The rows are the engine's contributors and are not presented as a sum.
struct WhyModule: View {
    var conditions: ConditionsModel
    var now: Date

    @Environment(\.locale) private var locale

    var body: some View {
        if let detail = conditions.headlineWindow, let score = detail.score {
            let zone = conditions.place.timeZone
            IterUI.ModuleCard(title: String(localized: "Why \(NumberText.score(score, locale: locale))", locale: locale)) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(PlaceText.whyCaption(detail, zone: zone, locale: locale)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                    let scale = max(30, Double(detail.contributors.map { abs($0.points) }.max() ?? 0))
                    ForEach(detail.contributors) { c in
                        let f = PlaceText.factor(c, locale: locale)
                        FactorRow(name: f.name, symbol: f.symbol, valueText: f.value.isEmpty ? nil : f.value, contribution: .points(c.points), scaleMax: scale, locale: locale)
                    }
                    ForEach(Array(detail.notes.enumerated()), id: \.offset) { _, n in
                        Text(PlaceText.note(n, kind: detail.kind, locale: locale)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                    }
                    ForEach(Array(detail.causes.enumerated()), id: \.offset) { _, c in
                        Text(ConditionsText.phrase(c)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                    }
                    ForEach(sources(detail)) { SourceFoot(fact: $0, now: now, zone: zone) }
                }
            }
        }
    }

    /// The facts behind the rows, once each.
    private func sources(_ detail: WindowDetail) -> [FreshnessFact] {
        var seen = Set<FreshnessFact.Subject>()
        return detail.contributors.compactMap { conditions.freshness(forFactor: $0.factor) }.filter { seen.insert($0.subject).inserted }
    }
}

// MARK: - 4. Light this week

/// The week grid in its module. A cell chooses a day and a window together: the model selects the day, scrubs to the window, and
/// modules 3, 5 and 6 follow. A cell with no score is an en dash, a cell still loading is the loading chip; the model says which.
///
/// The selected cell is the one for the selected day and the window the card shows (the chosen cell's, else the headline's): read from
/// those two values, so it is outlined whether or not the model has flagged the cell.
///
/// A provisional cell (a score from an earlier forecast tier) keeps its number and is drawn dashed, as a low-confidence one is
/// (`PanelMapping.weekCell`); `WeekGrid.Cell` has no flag of its own for it, and the legend says what a dash means.
struct WeekModule: View {
    var conditions: ConditionsModel
    var isNarrow: Bool

    @Environment(\.locale) private var locale

    var body: some View {
        let week = conditions.week
        if let first = week.first {
            WeekGridModule(title: String(localized: "Light This Week", locale: locale), legend: String(localized: "Dashed: low confidence or quick forecast", locale: locale),
                           columns: first.cells.map(column), rows: week.map { WeekGrid.Row(kind: $0.kind, cells: $0.cells.map(PanelMapping.weekCell)) }, isNarrow: isNarrow,
                           selection: Binding(get: { selection(week) }, set: { choose($0, in: week) }))
        }
    }

    private func column(_ c: WeekCell) -> WeekGrid.Column {
        WeekGrid.Column(id: c.dayOffset, weekday: TimeText.weekday(c.day, locale: locale), date: TimeText.dayNumber(c.day, locale: locale),
                        longWeekday: c.day.noon(in: .gmt).formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.wide)))
    }

    /// A grid column is named by its cell's `dayOffset` (`WeekGrid.Column.id`), not by its place in the row.
    func selection(_ week: [WeekRow]) -> WeekGrid.Selection? {
        guard let kind = conditions.selectedWindow ?? conditions.headline?.kind, let row = week.first(where: { $0.kind == kind }),
              let cell = row.cells.first(where: { $0.day == conditions.selectedDay }) else { return nil }
        return WeekGrid.Selection(column: cell.dayOffset, kind: kind)
    }

    private func choose(_ s: WeekGrid.Selection?, in week: [WeekRow]) {
        guard let s, let cell = week.first(where: { $0.kind == s.kind })?.cells.first(where: { $0.dayOffset == s.column }) else { return }
        conditions.select(cell)
    }
}

// MARK: - 6. Sky at the window

/// The sky at the window's hour: a summary built on the device from the two strongest contributors, cloud by height on the left and
/// visibility, wind, rain and temperature on the right, then the source (on the Mac only when it is stale) and whether the second forecast agrees. Two columns while the
/// cloud bars have `cloudBarsMinWidth` beside the values, else one.
struct SkyAtWindowModule: View {
    var conditions: ConditionsModel
    var now: Date

    @Environment(\.locale) private var locale

    private var zone: TimeZone { conditions.place.timeZone }
    private var hour: HourRow? {
        guard let start = conditions.headlineWindow?.span.start else { return nil }
        return conditions.hours.last { $0.time <= start } ?? conditions.hours.first
    }

    var body: some View {
        if let detail = conditions.headlineWindow, let hour {
            let when = TimeText.timeWithDay(hour.time, in: zone, now: now, locale: locale)
            IterUI.ModuleCard(title: String(localized: "Sky at \(LightText.name(detail.kind)) · \(when)", locale: locale), minHeight: PanelMetrics.skyHeight) {
                VStack(alignment: .leading, spacing: 8) {
                    if let summary = PlaceText.skySummary(detail, locale: locale) { Text(summary).font(IterFont.subheadline).foregroundStyle(IterText.primary) }
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: PanelMetrics.columnGap) { clouds(hour).frame(minWidth: PanelMetrics.cloudBarsMinWidth); values(hour).fixedSize() }
                        VStack(alignment: .leading, spacing: 12) { clouds(hour); values(hour) }
                    }
                    let source = conditions.freshness(for: .cloudLayers) ?? conditions.freshness(for: .forecast)
                    if SourceFoot.showsRoutineSource || source?.isStale == true { SourceFoot(fact: source, now: now, zone: zone) }
                    if let c = conditions.comparison { Text(comparison(c)).font(IterFont.footnote).foregroundStyle(IterText.secondary) }
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    private func clouds(_ h: HourRow) -> some View { CloudBars(high: h.cloudHigh, mid: h.cloudMid, low: h.cloudLow) }

    private func values(_ h: HourRow) -> some View {
        VStack(spacing: 4) {
            row(String(localized: "Visibility", locale: locale), h.visibilityKm.map { TimeText.distance(kilometers: $0, locale: locale) })
            row(String(localized: "Wind", locale: locale), h.windMs.map { NumberText.wind(metersPerSecond: $0, fromDegrees: h.windDirDeg, locale: locale) })
            row(String(localized: "Rain", locale: locale), h.precipChance.map { NumberText.percent($0, locale: locale) })
            row(String(localized: "Temperature", locale: locale), h.tempC.map { NumberText.temperature(celsius: $0, locale: locale) })
        }
    }

    private func row(_ label: String, _ value: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).font(IterFont.footnote).foregroundStyle(IterText.secondary)
            Spacer(minLength: 0)
            Text(value ?? "–").font(IterFont.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary)
        }
        .accessibilityElement(children: .combine)
    }

    /// "MET Norway agrees" or "MET Norway differs by 30% cloud".
    private func comparison(_ c: ComparisonInfo) -> String {
        guard c.disagrees, let d = c.maxCloudDifference else { return String(localized: "\(c.sourceName) agrees", locale: locale) }
        return String(localized: "\(c.sourceName) differs by \(NumberText.percent(d, locale: locale)) cloud", locale: locale)
    }
}

// MARK: - 7. Hour by hour

/// One hour as Hour by hour draws it (DESIGN 2.4 module 7): its time, cloud glyph, temperature and wind. Module 7 and Light here's strip of
/// the next four hours (DESIGN 4.6, 7.1) both take their columns from here: one reading of the hours.
struct HourByHourColumn: Equatable, Identifiable {
    var id: Date
    var time: String
    var symbol: String
    var temperature: String
    var wind: String

    init(_ h: HourRow, zone: TimeZone, locale: Locale) {
        id = h.time
        time = TimeText.time(h.time, in: zone, locale: locale)
        symbol = Self.cloudSymbol(h)
        temperature = h.tempC.map { NumberText.temperature(celsius: $0, locale: locale) } ?? "–"
        wind = h.windMs.map { NumberText.wind(metersPerSecond: $0, locale: locale) } ?? "–"
    }

    private static func cloudSymbol(_ h: HourRow) -> String {
        switch h.cloudTotal ?? 0 {
        case ..<0.25: "sun.max"
        case ..<0.6: "cloud.sun"
        default: "cloud"
        }
    }
}

/// One column per hour of the selected day: time, a cloud glyph, temperature and wind; the hours inside the selected window are shaded.
/// The strip opens at the hour before the window, its first column on the module's content edge with nothing of the column before it beside
/// it; it runs on to the module's trailing edge and is cut there (not at its padding).
struct HoursModule: View {
    var conditions: ConditionsModel

    @Environment(\.locale) private var locale
    @State private var position: Date?

    private var zone: TimeZone { conditions.place.timeZone }

    var body: some View {
        if !conditions.hours.isEmpty {
            let window = conditions.headlineWindow?.span
            let first = window.flatMap { w in conditions.hours.last { $0.time <= w.start.addingTimeInterval(-3600) } }?.time
            IterUI.ModuleCard(title: String(localized: "Hour by Hour", locale: locale), minHeight: PanelMetrics.hoursHeight) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(conditions.hours) { h in
                            let inside = window.map { $0.start < h.time.addingTimeInterval(3600) && h.time < $0.end } ?? false
                            let column = HourByHourColumn(h, zone: zone, locale: locale)
                            VStack(spacing: 4) {
                                Text(column.time).font(IterFont.caption).foregroundStyle(IterText.secondary)
                                Image(systemName: column.symbol).font(IterFont.subheadline).foregroundStyle(IterText.primary).accessibilityHidden(true)
                                Text(column.temperature).font(IterFont.footnote.weight(.semibold).monospacedDigit())
                                Text(column.wind).font(IterFont.caption.monospacedDigit()).foregroundStyle(IterText.secondary)
                            }
                            .padding(PanelMetrics.hourColumnInset)
                            .background(inside ? AnyShapeStyle(ControlFill()) : AnyShapeStyle(.clear), in: .rect(cornerRadius: PanelMetrics.hourColumnCorner))
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .scrollTargetLayout()
                }
                // The module pads its content; the strip takes the trailing padding back as scroll margin, so it is clipped at the module's edge.
                .contentMargins(.trailing, IterModuleMetrics.padding, for: .scrollContent)
                .padding(.trailing, -IterModuleMetrics.padding)
                .scrollPosition(id: $position, anchor: .leading)
                .onAppear { position = first }
            }
        }
    }
}

// MARK: - 5. Sun and moon

/// The events themselves (6.4): sunrise, sunset and moon with their bearings, on three aligned columns (the event, its time, its bearing);
/// at night the Milky Way core. "On Map" will draw the light direction (3.4); it is the map's, so here it is a switch that holds its place,
/// in the title row.
struct SunMoonModule: View {
    var conditions: ConditionsModel

    @Environment(\.locale) private var locale
    @State private var onMap = false

    private var zone: TimeZone { conditions.place.timeZone }
    private var day: CompassDay { conditions.compassDay }

    private struct Line: Identifiable {
        var name: String, time: String, bearing: String
        var id: String { name }
    }

    private var lines: [Line] {
        let none = "–"
        func event(_ name: String, _ e: EventPoint?) -> Line {
            Line(name: name, time: e.map { TimeText.time($0.time, in: zone, locale: locale) } ?? none, bearing: e.map { NumberText.bearing($0.azimuth, locale: locale) } ?? none)
        }
        let lit = NumberText.percent(day.moonIllumination, locale: locale)
        let word = PlaceText.moonWord(day.moonPhaseName, locale: locale)
        let rise = day.moonrise.map { String(localized: "rises \(TimeText.time($0.time, in: zone, locale: locale))", locale: locale) }
        var out = [event(String(localized: "Sunrise", locale: locale), day.sunrise), event(String(localized: "Sunset", locale: locale), day.sunset),
                   Line(name: String(localized: "Moon \(lit), \(word)", locale: locale), time: rise ?? none, bearing: day.moonrise.map { NumberText.bearing($0.azimuth, locale: locale) } ?? none)]
        if let core = day.milkyWay, core.isVisible, let best = core.bestWindow {
            out.append(Line(name: String(localized: "Milky Way core", locale: locale), time: String(localized: "best \(TimeText.timeRange(best, in: zone, locale: locale))", locale: locale),
                            bearing: NumberText.bearing(core.peakAzimuth, locale: locale)))
        }
        return out
    }

    var body: some View {
        IterUI.ModuleCard(minHeight: PanelMetrics.sunMoonHeight) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    Text("Sun and Moon").font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Toggle(String(localized: "On Map", locale: locale), isOn: $onMap).font(IterFont.footnote).toggleStyle(.switch).fixedSize()
                }
                ViewThatFits(in: .horizontal) {
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: PanelMetrics.columnGap, verticalSpacing: 4) {
                        ForEach(lines) { l in
                            GridRow {
                                Text(l.name).font(IterFont.subheadline).foregroundStyle(IterText.primary).frame(maxWidth: .infinity, alignment: .leading)
                                    .gridColumnAlignment(.leading)
                                value(l.time).gridColumnAlignment(.trailing)
                                value(l.bearing).gridColumnAlignment(.trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(lines) { l in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(l.name).font(IterFont.subheadline).foregroundStyle(IterText.primary)
                                value("\(l.time) · \(l.bearing)")
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }

    private func value(_ v: String) -> some View {
        Text(v).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary)
    }
}

#if os(macOS)
// MARK: - More About This Place

/// The Mac card's one disclosure, closed, last on a place's card: the system's own, over the modules that say what the place is and where the
/// figures come from. Its whole row opens it, a target of 28: on the Mac only the triangle would, so the label is a plain button that toggles it
/// too (as the trip Summary's By Leg does).
struct MoreAboutPlace<Content: View>: View {
    @Binding var isOpen: Bool
    @ViewBuilder var content: Content

    @Environment(\.locale) private var locale

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(alignment: .leading, spacing: PanelMetrics.margin) { content }.padding(.top, IterSpace.sm)
        } label: {
            Button { isOpen.toggle() } label: {
                Text(String(localized: "More About This Place", locale: locale)).font(IterFont.headline).foregroundStyle(IterText.primary)
                    .frame(maxWidth: .infinity, minHeight: PanelMetrics.target, alignment: .leading)
                    .iterFocusRing(cornerRadius: IterRadius.control)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .iterProbe("card.moreRow")
        }
    }
}
#endif

// MARK: - 8. Now

/// The nearest station's report, only when it is under 90 minutes old (DESIGN 2.4): the live score beside the forecast score when there is
/// a live reading, then cloud, visibility and wind with its direction, and where it came from. A military airfield carries the shield and
/// the engine's own origin label.
struct StationNowModule: View {
    var conditions: ConditionsModel
    var now: Date

    @Environment(\.locale) private var locale

    var body: some View {
        if let o = conditions.observation, !o.isOld {
            let zone = conditions.place.timeZone
            IterUI.ModuleCard(title: String(localized: "Now", locale: locale)) {
                VStack(alignment: .leading, spacing: 8) {
                    if let reading = conditions.live?.reading, let live = reading.score {
                        FactPairs([.init(String(localized: "Live", locale: locale), NumberText.score(live, locale: locale)),
                                   .init(String(localized: "Forecast", locale: locale), NumberText.score(reading.forecastScore, locale: locale))], columns: 2)
                    }
                    FactPairs([.init(String(localized: "Cloud", locale: locale), o.conditions.cloudTotal.map { NumberText.percent($0, locale: locale) } ?? "–"),
                               .init(String(localized: "Visibility", locale: locale), o.conditions.visibilityKm.map { TimeText.distance(kilometers: $0, locale: locale) } ?? "–"),
                               .init(String(localized: "Wind", locale: locale), o.conditions.windMs.map { NumberText.wind(metersPerSecond: $0, fromDegrees: o.conditions.windDirDeg, locale: locale) } ?? "–")])
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if o.isMilitary { Image(systemName: "shield.lefthalf.filled").accessibilityHidden(true) }
                        Text(PlaceText.stationLine(o, now: now, zone: zone, locale: locale))
                    }
                    .font(IterFont.footnote).foregroundStyle(IterText.secondary)
                }
            }
        }
    }
}

// MARK: - 9. Worth knowing

/// What else matters at the place, each with its origin: the drive from here in full, the time zone when it is a guess, elevation,
/// coordinates and MGRS and declination, the horizon, the walk in, and the user's notes. Rows are at least 44 [28] high; a value that does
/// not fit beside its label goes under it, whole, and a note (the user's, an origin) runs the full width, left-aligned. On the Mac the notes
/// of Coordinates and Declination are their rows' tooltips.
struct WorthKnowingModule: View {
    var card: PlaceCard
    var score: FindScore?
    var conditions: ConditionsModel
    var readout: PositionReadout

    @Environment(\.locale) private var locale

    var body: some View {
        IterUI.ModuleCard(title: String(localized: "Worth Knowing", locale: locale)) {
            VStack(alignment: .leading, spacing: 0) {
                if let drive = PlaceText.driveInFull(card.drive, locale: locale) { row(String(localized: "Drive from here", locale: locale), drive) }
                if let score, score.zoneIsEstimate {
                    row(String(localized: "Time zone", locale: locale),
                        String(localized: "Shown in \(TimeText.gmtOffset(score.timeZone, at: score.start)) · estimated from longitude", locale: locale))
                }
                if let m = card.place.elevationMeters { row(String(localized: "Elevation", locale: locale), PlaceText.elevation(m, locale: locale)) }
                row(String(localized: "Coordinates", locale: locale), NumberText.coordinates(latitude: card.coordinate.latitude, longitude: card.coordinate.longitude, locale: locale),
                    note: readout.mgrs.map { String(localized: "MGRS \($0) · military-origin standard, computed on device", locale: locale) })
                if let d = readout.declinationText {
                    row(String(localized: "Declination", locale: locale), d, note: String(localized: "World Magnetic Model (NGA and UK DGC) · computed on device", locale: locale))
                }
                ForEach(conditions.horizon.shortened, id: \.kind) { s in
                    row(LightText.name(s.kind), PlaceText.horizonLine(s, zone: conditions.place.timeZone, locale: locale))
                }
                if let walk = card.place.walkInMinutes, walk > 0 { row(String(localized: "Walk in", locale: locale), TimeText.shortDuration(TimeInterval(walk) * 60, locale: locale)) }
                if !card.place.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Notes").font(IterFont.subheadline).foregroundStyle(IterText.secondary)
                        Text(card.place.notes).font(IterFont.subheadline).foregroundStyle(IterText.primary)
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder private func row(_ label: String, _ value: String, note: String? = nil) -> some View {
        #if os(macOS)
        if let note { line(label, value).contentShape(.rect).help(note) } else { line(label, value) }
        #else
        line(label, value, note: note)
        #endif
    }

    private func line(_ label: String, _ value: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Beside its label when it fits whole; else under it. A phrase is never broken to fit.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) { labelText(label); Spacer(minLength: 8); valueText(value).fixedSize() }
                VStack(alignment: .leading, spacing: 0) { labelText(label); valueText(value) }
            }
            if let note { Text(note).font(IterFont.caption).foregroundStyle(IterText.secondary) }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: PanelMetrics.target, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func labelText(_ t: String) -> some View { Text(t).font(IterFont.subheadline).foregroundStyle(IterText.secondary) }
    private func valueText(_ t: String) -> some View { Text(t).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary) }
}

// MARK: - 11. Why this place, 12. Sources

/// The reason line, with who wrote it, and the citations as links.
struct WhyPlaceModule: View {
    var card: PlaceCard

    @Environment(\.locale) private var locale

    var body: some View {
        if let why = card.why {
            IterUI.ModuleCard(title: String(localized: "Why This Place", locale: locale)) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(why).font(IterFont.subheadline).foregroundStyle(IterText.primary)
                    if card.whyIsModelWritten {
                        Text("Written on this device by Apple Intelligence").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                    }
                    ForEach(card.citations) { c in
                        if let url = c.url { Link(c.title, destination: url).font(IterFont.footnote) } else { Text(c.title).font(IterFont.footnote).foregroundStyle(IterText.secondary) }
                    }
                }
            }
        }
    }
}

/// One row per distinct source, grouped by origin in tier order, military first: its source line (name, run, age) and under it what it supplies.
/// A sample run is one row over everything it supplies. Then the attributions.
struct SourcesModule: View {
    var conditions: ConditionsModel
    var now: Date

    @Environment(\.locale) private var locale

    var body: some View {
        let groups = conditions.freshnessGroups
        if !groups.isEmpty {
            let zone = conditions.place.timeZone
            IterUI.ModuleCard(title: String(localized: "Sources", locale: locale)) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(g.tier.map { DataText.name($0) } ?? String(localized: "Other", locale: locale)).font(IterFont.footnoteSemibold).foregroundStyle(IterText.primary)
                            ForEach(PlaceText.sourceRows(g.facts), id: \.fact.id) { row in
                                VStack(alignment: .leading, spacing: 2) {
                                    SourceFoot(fact: row.fact, now: now, zone: zone)
                                    Text(row.supplies.joined(separator: ", ")).font(IterFont.footnote).foregroundStyle(IterText.primary)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    ForEach(conditions.attributions, id: \.key) { a in Text(a.short).font(IterFont.caption).foregroundStyle(IterText.secondary) }
                }
            }
        }
    }
}
