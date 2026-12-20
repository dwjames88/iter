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
                Text(PlaceText.sourceLine(fact, now: now, zone: zone, locale: locale))
            }
            .font(IterFont.footnote).foregroundStyle(IterText.secondary)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - 3. Next light

/// The answer: the next window's countdown, its start, its score and how far to trust it, when the light ends and what the skyline takes,
/// the day's light bar with the window outlined, and the source line with the link to Why. Without a score the time and the bar stay
/// (they are computed on the device) and the score is replaced by the reason.
struct NextLightModule: View {
    var conditions: ConditionsModel
    var now: Date
    @Binding var showsWhy: Bool

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    private var zone: TimeZone { conditions.place.timeZone }
    private var today: LocalDay { LocalDay(now, in: zone) }
    private var headline: HeadlineScore? { conditions.headline }
    private var kind: LightWindowKind? {
        headline?.kind ?? conditions.timeline.windows.first(where: { $0.span.end > now })?.kind ?? conditions.timeline.windows.first?.kind
    }
    private var span: TimeSpan? { kind.flatMap { k in conditions.timeline.windows.first { $0.kind == k }?.span } }
    private var detail: WindowDetail? { kind.flatMap { k in conditions.windows.first { $0.kind == k } } }
    private var isLoading: Bool { if case .loading = conditions.status { true } else { false } }

    var body: some View {
        IterUI.ModuleCard(minHeight: PanelMetrics.nextLightHeight(hasTerrain: terrain != nil)) {
            if case .pastDay = conditions.status { pastDay } else if let kind, let span { content(kind, span) }
        }
    }

    private var terrain: String? { detail.flatMap { PlaceText.terrainLine($0, zone: zone, locale: locale) } }

    private func content(_ kind: LightWindowKind, _ span: TimeSpan) -> some View {
        let inProgress = span.start <= now && now < span.end
        let seconds = (inProgress ? span.end : span.start).timeIntervalSince(now)
        let name = LightText.name(kind)
        let overline = inProgress ? String(localized: "\(name) ends in", locale: locale, comment: "Next light: the window is on now")
                                  : String(localized: "\(name) in", locale: locale, comment: "Next light: counting to the window's start")
        let day = conditions.selectedDay
        let dayLine = "\(TimeText.dayWord(day, today: today, isNight: kind == .night, locale: locale)), \(TimeText.dateLine(day, today: today, locale: locale))"
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(overline); Spacer(minLength: 8); Text(dayLine).multilineTextAlignment(.trailing)
            }
            .font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { countdown(seconds); Spacer(minLength: 8); startTime(span) }
                VStack(alignment: .leading, spacing: 0) { countdown(seconds); startTime(span) }
            }
            scoreLine(kind)
            if let terrain {
                Label { Text(terrain).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "mountain.2") }
                    .font(IterFont.footnote).foregroundStyle(IterText.primary)
            }
            LightBar(day: PanelMapping.lightBarDay(conditions.timeline, zone: zone), windows: [span], now: day == today ? now : nil,
                     labels: .sun(sunrise: conditions.timeline.sunrise, sunset: conditions.timeline.sunset), summary: lightSummary(kind, span))
            HStack(alignment: .firstTextBaseline) {
                SourceFoot(fact: conditions.freshness(for: .forecast), now: now, zone: zone)
                Spacer(minLength: 8)
                if let headline { whyButton(headline.value) }
            }
        }
        .redacted(reason: isLoading ? .placeholder : [])
    }

    private func countdown(_ seconds: TimeInterval) -> some View {
        Text(TimeText.countdownNumber(seconds, locale: locale)).font(IterFont.display).foregroundStyle(IterText.primary).lineLimit(1).minimumScaleFactor(1)
            .fixedSize()
    }

    private func startTime(_ span: TimeSpan) -> some View {
        Text(TimeText.time(span.start, in: zone, locale: locale)).font(IterFont.timeLarge.weight(.bold).monospacedDigit()).foregroundStyle(IterText.primary)
            .fixedSize()
    }

    /// "58 Good · High confidence" and, trailing, when the light ends; or the reason there is no score.
    @ViewBuilder private func scoreLine(_ kind: LightWindowKind) -> some View {
        if let headline {
            let level = PanelMapping.level(headline.confidence), band = PanelMapping.band(headline.band)
            let score = band.map { NumberText.scoreWithBand(headline.value, band: $0, locale: locale) } ?? NumberText.score(headline.value, locale: locale)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { confidence(score, level); Spacer(minLength: 8); lightEnds }
                VStack(alignment: .leading, spacing: 2) { confidence(score, level); lightEnds }
            }
            .font(IterFont.footnote)
            if headline.isStale || headline.tier != .complete { qualityNote(headline) }
        } else if !isLoading {
            StatusLabel(.noForecast, locale: locale)
            if case .unavailable(let reasons) = conditions.status, !reasons.isEmpty {
                Text(reasons.map(ConditionsText.phrase).joined(separator: "; ")).font(IterFont.footnote).foregroundStyle(IterText.secondary)
            }
        }
    }

    private func confidence(_ score: String, _ level: ConfidenceLevel?) -> some View {
        HStack(spacing: 6) {
            if let level { ConfidenceIndicator(level, showsLabel: false, locale: locale) }
            Text(level.map { "\(score) · \(String(localized: "\($0.name(locale: locale)) confidence", locale: locale))" } ?? score).foregroundStyle(IterText.primary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var lightEnds: some View {
        if let detail { Text(PlaceText.lightEnds(detail, zone: zone, locale: locale)).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true) }
    }

    /// A quick forecast still improving, or a forecast past its limit (DESIGN 2.4, "States").
    @ViewBuilder private func qualityNote(_ h: HeadlineScore) -> some View {
        if h.isStale { StatusLabel(.stale(asOf: TimeText.time(conditions.generatedAt ?? now, in: zone, locale: locale)), locale: locale) }
        else { StatusLabel(.quickForecast, locale: locale) }
    }

    private func whyButton(_ score: Int) -> some View {
        Button { showsWhy.toggle() } label: {
            HStack(spacing: 4) {
                Text("Why \(NumberText.score(score, locale: locale))").font(IterFont.subheadline.weight(.semibold))
                Image(systemName: "chevron.right").font(IterFont.caption.weight(.semibold)).rotationEffect(.degrees(showsWhy && !PanelMetrics.whyIsPopover ? 90 : 0))
            }
            .foregroundStyle(IterText.primary)
            .frame(minHeight: PanelMetrics.target).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, -(PanelMetrics.target - 20) / 2)
        .popover(isPresented: Binding(get: { showsWhy && PanelMetrics.whyIsPopover }, set: { showsWhy = $0 })) {
            WhyModule(conditions: conditions, now: now).frame(width: 340).padding(.vertical, 8)
        }
        .accessibilityHint(String(localized: "Shows what moved the score", locale: locale))
    }

    private var pastDay: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This day has passed").font(IterFont.headline)
            Button("Today") { conditions.select(day: today) }.buttonStyle(.bordered)
        }
    }

    /// "Light on Tuesday, December 8. Sunrise 7:24 AM, golden hour from 7:24 AM until 8:05 AM. Sunset 4:58 PM."
    private func lightSummary(_ kind: LightWindowKind, _ span: TimeSpan) -> String {
        let day = TimeText.longDay(conditions.selectedDay, locale: locale)
        var parts = [String(localized: "Light on \(day).", locale: locale)]
        if let rise = conditions.timeline.sunrise { parts.append(String(localized: "Sunrise \(TimeText.time(rise, in: zone, locale: locale)).", locale: locale)) }
        parts.append(String(localized: "\(LightText.name(kind)) from \(TimeText.time(span.start, in: zone, locale: locale)) until \(TimeText.time(span.end, in: zone, locale: locale)).", locale: locale))
        if let set = conditions.timeline.sunset { parts.append(String(localized: "Sunset \(TimeText.time(set, in: zone, locale: locale)).", locale: locale)) }
        return parts.joined(separator: " ")
    }
}

// MARK: - 3a. Why

/// "Why 58": one `FactorRow` per contributor in the engine's order, each note in words, each confidence cause, and the source of every
/// figure that fed a row. The rows are the engine's contributors and are not presented as a sum.
struct WhyModule: View {
    var conditions: ConditionsModel
    var now: Date

    @Environment(\.locale) private var locale

    private var detail: WindowDetail? {
        conditions.headline.flatMap { h in conditions.windows.first { $0.kind == h.kind } }
    }

    var body: some View {
        if let detail, let score = detail.score {
            IterUI.ModuleCard(title: String(localized: "Why \(NumberText.score(score, locale: locale))", locale: locale)) {
                VStack(alignment: .leading, spacing: 8) {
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
                    ForEach(sources(detail)) { SourceFoot(fact: $0, now: now, zone: conditions.place.timeZone) }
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
/// A provisional cell (a score from an earlier forecast tier) keeps its number and is drawn dashed, as a low-confidence one is
/// (`PanelMapping.weekCell`); `WeekGrid.Cell` has no flag of its own for it.
struct WeekModule: View {
    var conditions: ConditionsModel
    var isNarrow: Bool

    @Environment(\.locale) private var locale

    var body: some View {
        let week = conditions.week
        if let first = week.first {
            WeekGridModule(title: String(localized: "Light This Week", locale: locale), legend: String(localized: "Dashed outline: low confidence", locale: locale),
                           columns: first.cells.map(column), rows: week.map { WeekGrid.Row(kind: $0.kind, cells: $0.cells.map(PanelMapping.weekCell)) }, isNarrow: isNarrow,
                           selection: Binding(get: { selection(week) }, set: { choose($0, in: week) }))
        }
    }

    private func column(_ c: WeekCell) -> WeekGrid.Column {
        WeekGrid.Column(id: c.dayOffset, weekday: TimeText.weekday(c.day, locale: locale), date: TimeText.dayNumber(c.day, locale: locale),
                        longWeekday: c.day.noon(in: .gmt).formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.wide)))
    }

    private func selection(_ week: [WeekRow]) -> WeekGrid.Selection? {
        for row in week { if let i = row.cells.firstIndex(where: \.isSelected) { return WeekGrid.Selection(column: i, kind: row.kind) } }
        return nil
    }

    private func choose(_ s: WeekGrid.Selection?, in week: [WeekRow]) {
        guard let s, let row = week.first(where: { $0.kind == s.kind }), row.cells.indices.contains(s.column) else { return }
        conditions.select(row.cells[s.column])
    }
}

// MARK: - 6. Sky at the window

/// The sky at the window's hour: a summary built on the device from the two strongest contributors, cloud by height on the left and
/// visibility, wind, rain and temperature on the right, then the source and whether the second forecast agrees.
struct SkyAtWindowModule: View {
    var conditions: ConditionsModel
    var now: Date

    @Environment(\.locale) private var locale

    private var zone: TimeZone { conditions.place.timeZone }
    private var detail: WindowDetail? { conditions.headline.flatMap { h in conditions.windows.first { $0.kind == h.kind } } }
    private var hour: HourRow? {
        guard let start = detail?.span.start else { return nil }
        return conditions.hours.last { $0.time <= start } ?? conditions.hours.first
    }

    var body: some View {
        if let detail, let hour {
            let when = TimeText.timeWithDay(hour.time, in: zone, now: now, locale: locale)
            IterUI.ModuleCard(title: String(localized: "Sky at \(LightText.name(detail.kind)) · \(when)", locale: locale), minHeight: PanelMetrics.skyHeight) {
                VStack(alignment: .leading, spacing: 8) {
                    if let summary = PlaceText.skySummary(detail, locale: locale) { Text(summary).font(IterFont.subheadline).foregroundStyle(IterText.primary) }
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 16) { clouds(hour).frame(minWidth: 170, maxWidth: .infinity); values(hour).fixedSize() }
                        VStack(alignment: .leading, spacing: 12) { clouds(hour); values(hour) }
                    }
                    SourceFoot(fact: conditions.freshness(for: .cloudLayers) ?? conditions.freshness(for: .forecast), now: now, zone: zone)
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
        HStack(alignment: .firstTextBaseline, spacing: 12) {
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

/// One column per hour of the selected day: time, a cloud glyph, temperature and wind; the hours inside the selected window are shaded.
struct HoursModule: View {
    var conditions: ConditionsModel

    @Environment(\.locale) private var locale

    private var zone: TimeZone { conditions.place.timeZone }

    var body: some View {
        if !conditions.hours.isEmpty {
            let window = conditions.headline.flatMap { h in conditions.windows.first { $0.kind == h.kind }?.span }
            // The strip opens at the hour before the window, so the hours that matter are the first on screen.
            let first = window.flatMap { w in conditions.hours.last { $0.time <= w.start.addingTimeInterval(-3600) } }?.time
            IterUI.ModuleCard(title: String(localized: "Hour by Hour", locale: locale), minHeight: 96) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(conditions.hours) { h in
                                let inside = window.map { $0.start < h.time.addingTimeInterval(3600) && h.time < $0.end } ?? false
                                VStack(spacing: 4) {
                                    Text(TimeText.time(h.time, in: zone, locale: locale)).font(IterFont.caption).foregroundStyle(IterText.secondary)
                                    Image(systemName: cloudSymbol(h)).font(IterFont.subheadline).foregroundStyle(IterText.primary).accessibilityHidden(true)
                                    Text(h.tempC.map { NumberText.temperature(celsius: $0, locale: locale) } ?? "–").font(IterFont.footnote.weight(.semibold).monospacedDigit())
                                    Text(h.windMs.map { NumberText.wind(metersPerSecond: $0, locale: locale) } ?? "–").font(IterFont.caption.monospacedDigit()).foregroundStyle(IterText.secondary)
                                }
                                .padding(.vertical, 6).padding(.horizontal, 6)
                                .background(inside ? AnyShapeStyle(ControlFill()) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
                                .accessibilityElement(children: .combine)
                                .id(h.time)
                            }
                        }
                    }
                    .onAppear { if let first { proxy.scrollTo(first, anchor: .leading) } }
                }
            }
        }
    }

    private func cloudSymbol(_ h: HourRow) -> String {
        switch h.cloudTotal ?? 0 {
        case ..<0.25: "sun.max"
        case ..<0.6: "cloud.sun"
        default: "cloud"
        }
    }
}

// MARK: - 5. Sun and moon

/// The events themselves (6.4): sunrise, sunset and moon with their bearings; at night the Milky Way core. "On Map" will draw the light
/// direction (3.4); it is the map's, so here it is a switch that holds its place.
struct SunMoonModule: View {
    var conditions: ConditionsModel

    @Environment(\.locale) private var locale
    @State private var onMap = false

    private var zone: TimeZone { conditions.place.timeZone }
    private var day: CompassDay { conditions.compassDay }

    var body: some View {
        IterUI.ModuleCard(title: String(localized: "Sun and Moon", locale: locale), minHeight: PanelMetrics.sunMoonHeight, accessory: {
            Toggle(String(localized: "On Map", locale: locale), isOn: $onMap).font(IterFont.footnote).toggleStyle(.switch).fixedSize()
        }) {
            VStack(alignment: .leading, spacing: 8) {
                event(String(localized: "Sunrise", locale: locale), day.sunrise)
                event(String(localized: "Sunset", locale: locale), day.sunset)
                moon
                if let core = day.milkyWay, core.isVisible, let best = core.bestWindow {
                    line(String(localized: "Milky Way core", locale: locale),
                         String(localized: "best \(TimeText.timeRange(best, in: zone, locale: locale)) · \(NumberText.bearing(core.peakAzimuth, locale: locale))", locale: locale))
                }
            }
        }
    }

    private func event(_ name: String, _ e: EventPoint?) -> some View {
        line(name, e.map { "\(TimeText.time($0.time, in: zone, locale: locale)) · \(NumberText.bearing($0.azimuth, locale: locale))" } ?? "–")
    }

    private var moon: some View {
        let lit = NumberText.percent(day.moonIllumination, locale: locale)
        let word = PlaceText.moonWord(day.moonPhaseName, locale: locale)
        let rise = day.moonrise.map { String(localized: "rises \(TimeText.time($0.time, in: zone, locale: locale)) · \(NumberText.bearing($0.azimuth, locale: locale))", locale: locale) }
        return line(String(localized: "Moon", locale: locale), [String(localized: "\(lit), \(word)", locale: locale), rise].compactMap { $0 }.joined(separator: " · "))
    }

    private func line(_ label: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { Text(label).foregroundStyle(IterText.primary); Spacer(minLength: 8); valueText(value) }
            VStack(alignment: .leading, spacing: 0) { Text(label).foregroundStyle(IterText.primary); valueText(value) }
        }
        .font(IterFont.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func valueText(_ v: String) -> some View {
        Text(v).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary).multilineTextAlignment(.trailing)
    }
}

// MARK: - 8. Now

/// The nearest station's report, only when it is under 90 minutes old (DESIGN 2.4): cloud, visibility, wind and temperature, and where
/// it came from. A military airfield carries the shield and the engine's own origin label.
struct StationNowModule: View {
    var conditions: ConditionsModel
    var now: Date

    @Environment(\.locale) private var locale

    var body: some View {
        if let o = conditions.observation, !o.isOld {
            let zone = conditions.place.timeZone
            IterUI.ModuleCard(title: String(localized: "Now", locale: locale)) {
                VStack(alignment: .leading, spacing: 8) {
                    FactPairs([.init(String(localized: "Cloud", locale: locale), o.conditions.cloudTotal.map { NumberText.percent($0, locale: locale) } ?? "–"),
                               .init(String(localized: "Visibility", locale: locale), o.conditions.visibilityKm.map { TimeText.distance(kilometers: $0, locale: locale) } ?? "–"),
                               .init(String(localized: "Wind", locale: locale), o.conditions.windMs.map { NumberText.wind(metersPerSecond: $0, locale: locale) } ?? "–")])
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
/// coordinates and MGRS and declination, the horizon, the walk in, and the user's notes. Rows are at least 44 [28] high.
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
                    note: readout.mgrs.map { "MGRS \($0)" })
                if let d = readout.declinationText { row(String(localized: "Declination", locale: locale), d, note: readout.declinationSource) }
                ForEach(conditions.horizon.shortened, id: \.kind) { s in
                    row(LightText.name(s.kind), PlaceText.horizonLine(s, zone: conditions.place.timeZone, locale: locale))
                }
                if let walk = card.place.walkInMinutes, walk > 0 { row(String(localized: "Walk in", locale: locale), TimeText.shortDuration(TimeInterval(walk) * 60, locale: locale)) }
                if !card.place.notes.isEmpty { row(String(localized: "Notes", locale: locale), card.place.notes) }
            }
        }
    }

    private func row(_ label: String, _ value: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label).font(IterFont.subheadline).foregroundStyle(IterText.secondary)
                Spacer(minLength: 8)
                Text(value).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary).multilineTextAlignment(.trailing)
            }
            if let note { Text(note).font(IterFont.caption).foregroundStyle(IterText.secondary).frame(maxWidth: .infinity, alignment: .trailing).multilineTextAlignment(.trailing) }
        }
        .frame(minHeight: PanelMetrics.target)
        .accessibilityElement(children: .combine)
    }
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

/// One source line per figure, grouped by origin in tier order, military first, each with its run and age; then the attributions.
struct SourcesModule: View {
    var conditions: ConditionsModel
    var now: Date

    @Environment(\.locale) private var locale

    private func label(_ f: FreshnessFact) -> some View { Text(f.label).font(IterFont.footnote).foregroundStyle(IterText.primary) }

    var body: some View {
        let groups = conditions.freshnessGroups
        if !groups.isEmpty {
            IterUI.ModuleCard(title: String(localized: "Sources", locale: locale)) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.tier.map { DataText.name($0) } ?? String(localized: "Other", locale: locale)).font(IterFont.footnoteSemibold).foregroundStyle(IterText.primary)
                            ForEach(g.facts) { f in
                                ViewThatFits(in: .horizontal) {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) { label(f); Spacer(minLength: 8); SourceFoot(fact: f, now: now, zone: conditions.place.timeZone).fixedSize() }
                                    VStack(alignment: .leading, spacing: 0) { label(f); SourceFoot(fact: f, now: now, zone: conditions.place.timeZone) }
                                }
                            }
                        }
                    }
                    ForEach(conditions.attributions, id: \.key) { a in Text(a.short).font(IterFont.caption).foregroundStyle(IterText.secondary) }
                }
            }
        }
    }
}
