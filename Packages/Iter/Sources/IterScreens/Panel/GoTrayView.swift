import SwiftUI
import IterAstro
import IterFeatures
import IterGoActivity
import IterModel
import IterUI

/// The Go tray (DESIGN 7.1; wireframes 07 and 08): while a trip runs, Go is the root of the panel. The tray is the same at every
/// detent and its first line is the status, above the countdown; the medium detent adds three buttons, the sky at the next stop and the
/// day's light bar. Values in: it draws `PanelModels.goSnapshot` (`GoSample` with `-IterGoSample`) at `PanelModels.goNow`, and does
/// nothing else; the large detent's weather, timeline, alerts and freshness lines are the Go worker's (phase 2).
public struct GoTrayView: View {
    let models: PanelModels
    var detent: PanelDetent = .small

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(models: PanelModels, detent: PanelDetent = .small) {
        self.models = models
        self.detent = detent
    }

    private var now: Date { models.goNow }

    public var body: some View {
        if let s = models.goSnapshot, s.phase != .idle {
            let lines = GoTrayText.lines(s, now: now, locale: locale)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if models.isSample || s.isSampleData == true { SampleRow().padding(.horizontal, -PanelMetrics.margin) }
                    tray(s, lines)
                    if detent != .small { medium(s) }
                }
                .padding(.horizontal, PanelMetrics.margin)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        } else {
            ContentUnavailableView(String(localized: "No trip running", locale: locale), systemImage: "car")
        }
    }

    // MARK: The tray

    private func tray(_ s: GoSnapshot, _ l: GoTrayLines) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                if let status = l.status { StatusLabel(status, size: .headline, locale: locale) }
                Spacer(minLength: 8)
                if let sky = s.sky, sky.displayScore != nil { liveSky(sky, s) }
            }
            if !l.overline.isEmpty { Text(l.overline).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary) }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) { display(l); Spacer(minLength: 8); button(l.action) }
                VStack(alignment: .leading, spacing: 8) { display(l); button(l.action) }
            }
            Text(l.line).font(IterFont.headline).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true)
            if !l.facts.isEmpty { FactPairs(l.facts).padding(.top, 4) }
            if let alternative = l.alternative { Text(alternative).font(IterFont.footnote).foregroundStyle(IterText.secondary).padding(.top, 4) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(GoTrayText.spoken(l, locale: locale))
    }

    @ViewBuilder private func display(_ l: GoTrayLines) -> some View {
        if !l.display.isEmpty { Text(l.display).font(IterFont.display).foregroundStyle(IterText.primary).lineLimit(1).fixedSize() }
    }

    private func button(_ action: GoTrayLines.Action) -> some View {
        let title: String
        switch action {
        case .navigate: title = String(localized: "Navigate", locale: locale)
        case .doneHere: title = String(localized: "Done Here", locale: locale)
        case .resume: title = String(localized: "Resume", locale: locale)
        case .close: title = String(localized: "Close", locale: locale)
        }
        return Button {} label: {
            Group {
                if action == .navigate { Label(title, systemImage: "location.fill") } else { Text(title) }
            }
            .font(IterFont.headline).frame(minWidth: 124 - 32, minHeight: PanelMetrics.target)
        }
        .buttonBorderShape(.capsule)
        .modifier(TrayButtonStyle(isProminent: action != .doneHere))
    }

    /// "Live sky" and the compact chip with its score: "Forecast" instead while the number is a forecast.
    private func liveSky(_ sky: GoSkyInfo, _ s: GoSnapshot) -> some View {
        let isLive = sky.liveScore != nil
        return HStack(spacing: 8) {
            Text(isLive ? String(localized: "Live sky", locale: locale) : String(localized: "Forecast", locale: locale)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
            skyChip(sky, s, size: .compact)
        }
        .accessibilityElement(children: .combine)
    }

    private func skyChip(_ sky: GoSkyInfo, _ s: GoSnapshot, size: ScoreChip.Size) -> some View {
        let zone = GoTrayText.zone(s)
        let kind = sky.windowKind ?? s.next?.windowKind ?? .goldenMorning
        let score = sky.displayScore
        var state: ScoreChip.State = []
        if score == nil { state.insert(.loading) }
        if sky.confidence == .low, score != nil { state.insert(.lowConfidence) }
        if sky.isStale, score != nil { state.insert(.stale) }
        return ScoreChip(kind: kind, time: sky.windowStart ?? now, zone: zone, score: score, size: size, state: state,
                         band: sky.band.flatMap { ScoreBand(rawValue: GoBandOrder.rank($0)) }, confidence: ConfidenceLevel(rawValue: GoBandOrder.rank(sky.confidence)))
    }

    // MARK: Medium

    @ViewBuilder private func medium(_ s: GoSnapshot) -> some View {
        let driving = s.phase == .driving
        HStack(spacing: 8) {
            ForEach([driving ? String(localized: "I'm Here", locale: locale) : String(localized: "Leave Now", locale: locale),
                     String(localized: "Skip Stop", locale: locale), String(localized: "End Trip", locale: locale)], id: \.self) { title in
                Button {} label: { Text(title).font(IterFont.body).frame(maxWidth: .infinity, minHeight: PanelMetrics.target) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
            }
        }
        if let sky = s.sky { skyModule(sky, s) }
        today(s)
    }

    /// "Sky at Mesa Arch": the live score with its band and trend, the window's chip, and Forecast, Station and Confidence on three columns.
    private func skyModule(_ sky: GoSkyInfo, _ s: GoSnapshot) -> some View {
        let name = (s.phase == .atStop ? s.current : s.next)?.name ?? ""
        let station = s.weather.first { $0.basis == .observation }
        var facts: [FactPairs.Fact] = []
        if sky.liveScore != nil, let f = sky.forecastScore { facts.append(.init(String(localized: "Forecast", locale: locale), NumberText.score(f, locale: locale))) }
        if let station, let id = station.stationName?.split(separator: " ").first {
            facts.append(.init(String(localized: "Station \(String(id))", locale: locale), DataText.sourceAge(of: station.asOf, now: now, in: GoTrayText.zone(s), locale: locale)))
        }
        facts.append(.init(String(localized: "Confidence", locale: locale), ConfidenceLevel(rawValue: GoBandOrder.rank(sky.confidence))?.name(locale: locale) ?? "–"))
        return IterUI.ModuleCard(title: String(localized: "Sky at \(name)", locale: locale)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    Text(skyHeadline(sky)).font(IterFont.headline).foregroundStyle(IterText.primary)
                    Spacer(minLength: 8)
                    skyChip(sky, s, size: .regular)
                }
                FactPairs(facts)
            }
        }
    }

    /// "Live 64 Good, steady" while there is a live reading; "Forecast 71" for a later window's forecast alone.
    private func skyHeadline(_ sky: GoSkyInfo) -> String {
        let band = sky.band.flatMap { ScoreBand(rawValue: GoBandOrder.rank($0)) }?.word(locale: locale)
        let trend = GoBandOrder.trendWord(sky.trend, locale: locale)
        let score = NumberText.score(sky.displayScore, locale: locale)
        let head = sky.liveScore != nil ? String(localized: "Live \(score)", locale: locale) : String(localized: "Forecast \(score)", locale: locale)
        return [[head, band].compactMap { $0 }.joined(separator: " "), trend].compactMap { $0 }.joined(separator: ", ")
    }

    /// "Today" and how many stops are left, over the day's light bar with the now tick and no labels (the tray carries the times).
    private func today(_ s: GoSnapshot) -> some View {
        let zone = GoTrayText.zone(s)
        let stop = s.next ?? s.current
        let day = LocalDay(now, in: zone)
        let left = s.remainingCount + (s.next == nil ? 0 : 1)
        let events = stop.map { Astronomy().sunEvents(on: day, at: $0.coordinate, in: zone) }
        let windows = (s.schedule ?? []).compactMap { item -> TimeSpan? in
            guard let a = item.stop.windowStart, let b = item.stop.windowEnd, LocalDay(a, in: zone) == day else { return nil }
            return TimeSpan(start: a, end: b)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today").font(IterFont.headline).foregroundStyle(IterText.primary).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(String(localized: "\(InflectedCount.stops(left, locale: locale)) left today", locale: locale)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
            }
            if let events {
                LightBar(day: LightBar.Day(start: day.start(in: zone), end: day.adding(days: 1).start(in: zone), zone: zone, civilDawn: events.civilDawn, sunrise: events.sunrise,
                                           goldenMorningEnd: events.goldenMorningEnd, goldenEveningStart: events.goldenEveningStart, sunset: events.sunset, civilDusk: events.civilDusk),
                         windows: windows, now: now, labels: .none,
                         summary: String(localized: "Light today. \(InflectedCount.stops(left, locale: locale)) left.", locale: locale))
            }
        }
    }
}

/// The tray's button: prominent for the one action, bordered for Done Here (DESIGN 7.1). Content on the panel, never glass.
private struct TrayButtonStyle: ViewModifier {
    var isProminent: Bool

    func body(content: Content) -> some View {
        if isProminent { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
    }
}

/// `GoBand`, `GoConfidence` and `GoTrend` mirror IterSky's enums by raw name; the kit's `ScoreBand` and `ConfidenceLevel` are ordered the same
/// way, so a rank is the mapping.
enum GoBandOrder {
    static func rank(_ b: GoBand) -> Int { GoBand.allCases.firstIndex(of: b) ?? 0 }
    static func rank(_ c: GoConfidence) -> Int { GoConfidence.allCases.firstIndex(of: c) ?? 0 }

    static func trendWord(_ t: GoTrend, locale: Locale) -> String? {
        switch t {
        case .rising: String(localized: "rising", locale: locale)
        case .steady: String(localized: "steady", locale: locale)
        case .falling: String(localized: "falling", locale: locale)
        case .unknown: nil
        }
    }
}
