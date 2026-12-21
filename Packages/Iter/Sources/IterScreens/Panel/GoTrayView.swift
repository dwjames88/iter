import SwiftUI
import IterFeatures
import IterGoActivity
import IterModel
import IterUI

/// The height the Go tray needs at the width it is drawn, capped at `PanelMetrics.goTrayCap`: the small detent is measured from the tray's
/// content, not fixed (DESIGN 7.1). The value is the tray's content height plus the air under the facts (`PanelPresentation.goTrayBottom`),
/// rounded up to a whole point, and 0 until the tray has been measured; a shell reads it with `.onPreferenceChange(GoTrayHeightKey.self)` on
/// the panel and adds its own chrome (the grabber).
public struct GoTrayHeightKey: PreferenceKey {
    public static let defaultValue: CGFloat = 0
    public static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The Go tray (DESIGN 7.1; wireframes 07 and 08): while a trip runs, Go is the root of the panel. The tray is the same at every
/// detent and its first line is the status, above the countdown; the medium detent adds three buttons, the sky at the next stop and the
/// day's light bar, but not for a trip that is paused or finished, whose tray says all there is. Values in: it draws
/// `PanelModels.goSnapshot` (`GoSample` with `-IterGoSample`) at `PanelModels.goNow`, and does nothing else; the large detent's weather,
/// timeline, alerts and freshness lines are the Go worker's (phase 2).
public struct GoTrayView: View {
    let models: PanelModels
    var detent: PanelDetent = .small

    @Environment(\.locale) private var locale
    @Environment(\.panelPresentation) private var presentation
    @State private var trayHeight: CGFloat = 0

    public init(models: PanelModels, detent: PanelDetent = .small) {
        self.models = models
        self.detent = detent
    }

    private var now: Date { models.goNow }

    public var body: some View {
        if let s = models.goSnapshot, s.phase != .idle {
            let lines = GoTrayText.lines(s, now: now, device: models.deviceZone, locale: locale)
            ScrollView {
                VStack(alignment: .leading, spacing: PanelMetrics.margin) {
                    tray(s, lines)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { trayHeight = $0 }
                    if detent != .small, s.phase != .paused, s.phase != .finished { medium(s) }
                }
                .padding(.horizontal, PanelMetrics.margin)
                .padding(.bottom, presentation.goTrayBottom)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Nothing is published until the tray has a height, so a shell never reads the first, unmeasured layout as a real one. Rounded
            // up, so the content never overflows the detent by a fraction and shows the scroll view's edge.
            .preference(key: GoTrayHeightKey.self, value: trayHeight > 0 ? min(ceil(trayHeight + presentation.goTrayBottom), PanelMetrics.goTrayCap) : 0)
        } else {
            ContentUnavailableView(String(localized: "No trip running", locale: locale), systemImage: "car")
        }
    }

    // MARK: The tray

    private func tray(_ s: GoSnapshot, _ l: GoTrayLines) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // The status is the one word that says whether to move, so it keeps its line: the sky word goes first ("sky" before "Sample", which is
            // the only sample mark the tray has), then the status may wrap.
            let word = skyWord(s)
            ViewThatFits(in: .horizontal) {
                statusRow(l, s, skyWord: word.full, wraps: false)
                if let short = word.short { statusRow(l, s, skyWord: short, wraps: false) }
                statusRow(l, s, skyWord: nil, wraps: false)
                statusRow(l, s, skyWord: nil, wraps: true)
            }
            if !l.overline.isEmpty { Text(l.overline).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary) }
            if l.display.isEmpty {
                // Nothing to count: the line and its button share a row (paused, finished).
                HStack(alignment: .center, spacing: 8) { line(l.line); Spacer(minLength: 8); button(l.action) }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 8) { display(l); Spacer(minLength: 8); button(l.action) }
                    VStack(alignment: .leading, spacing: 8) { display(l); button(l.action) }
                }
                line(l.line)
            }
            if !l.facts.isEmpty { FactPairs(l.facts).padding(.top, 4) }
            if let alternative = l.alternative { Text(alternative).font(IterFont.footnote).foregroundStyle(IterText.secondary).padding(.top, 4) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(GoTrayText.spoken(l, locale: locale))
    }

    private func statusRow(_ l: GoTrayLines, _ s: GoSnapshot, skyWord: String?, wraps: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Group {
                if let status = l.status { StatusLabel(status, size: .headline, locale: locale) }
                if let info = l.info { Label(info, systemImage: "info.circle").font(IterFont.headline).foregroundStyle(IterText.secondary) }
            }
            .fixedSize(horizontal: !wraps, vertical: true)
            Spacer(minLength: 8)
            if let sky = s.sky, sky.displayScore != nil { liveSky(sky, s, word: skyWord) }
        }
    }

    @ViewBuilder private func display(_ l: GoTrayLines) -> some View {
        Text(l.display).font(IterFont.display).foregroundStyle(IterText.primary).lineLimit(1).fixedSize()
    }

    /// Line 4: one line. It breaks only between its parts, and drops its window part when it does not fit (7.1); only past that does it wrap.
    private func line(_ line: GoTrayLine) -> some View {
        ViewThatFits(in: .horizontal) {
            Text(line.drawn).fixedSize(horizontal: true, vertical: false)
            if line.window != nil { Text(line.withoutWindow.drawn).fixedSize(horizontal: true, vertical: false) }
            Text(line.withoutWindow.drawn).fixedSize(horizontal: false, vertical: true)
        }
        .font(IterFont.headline).foregroundStyle(IterText.primary)
    }

    /// Navigate, Resume and Close are the prominent action, 124 × 44; Done Here is the quiet one (DESIGN 7.1).
    private func button(_ action: GoTrayLines.Action) -> some View {
        let title: String
        switch action {
        case .navigate: title = String(localized: "Navigate", locale: locale)
        case .doneHere: title = String(localized: "Done Here", locale: locale)
        case .resume: title = String(localized: "Resume", locale: locale)
        case .close: title = String(localized: "Close", locale: locale)
        }
        return Button {} label: {
            if action == .navigate { Label(title, systemImage: "location.fill").font(IterFont.headline) } else { Text(title).font(IterFont.headline) }
        }
        .buttonStyle(PanelCapsuleStyle(isProminent: action != .doneHere, width: PanelMetrics.trayButtonWidth))
    }

    /// The word beside the sky chip: "Live sky" ("Sample sky" in a sample run, which can shorten to "Sample"), and "Forecast" while the number
    /// is a forecast.
    private func skyWord(_ s: GoSnapshot) -> (full: String, short: String?) {
        guard let sky = s.sky else { return ("", nil) }
        if sky.liveScore == nil { return (String(localized: "Forecast", locale: locale), nil) }
        if models.isSample || s.isSampleData == true { return (String(localized: "Sample sky", locale: locale), String(localized: "Sample", locale: locale)) }
        return (String(localized: "Live sky", locale: locale), nil)
    }

    private func liveSky(_ sky: GoSkyInfo, _ s: GoSnapshot, word: String?) -> some View {
        HStack(spacing: 8) {
            if let word { Text(word).font(IterFont.footnote).foregroundStyle(IterText.secondary) }
            skyChip(sky, s, size: .compact)
        }
        .accessibilityElement(children: .combine)
    }

    private func skyChip(_ sky: GoSkyInfo, _ s: GoSnapshot, size: ScoreChip.Size) -> some View {
        let kind = sky.windowKind ?? s.next?.windowKind ?? .goldenMorning
        var state: ScoreChip.State = []
        if sky.displayScore == nil { state.insert(.loading) }
        else {
            if sky.confidence == .low { state.insert(.lowConfidence) }
            if sky.isStale { state.insert(.stale) }
        }
        return ScoreChip(kind: kind, time: sky.windowStart ?? now, zone: GoTrayText.zone(s, device: models.deviceZone), score: sky.displayScore, size: size, state: state,
                         band: PanelMapping.band(sky.band), confidence: PanelMapping.level(sky.confidence))
    }

    // MARK: Medium

    @ViewBuilder private func medium(_ s: GoSnapshot) -> some View {
        let driving = s.phase == .driving
        HStack(spacing: 8) {
            ForEach([driving ? String(localized: "I'm Here", locale: locale) : String(localized: "Leave Now", locale: locale),
                     String(localized: "Skip Stop", locale: locale), String(localized: "End Trip", locale: locale)], id: \.self) { title in
                Button {} label: { Text(title).font(IterFont.body) }.buttonStyle(PanelCapsuleStyle(fills: true))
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
        if let station {
            facts.append(.init(GoTrayText.stationID(station.stationName).map { String(localized: "Station \($0)", locale: locale) } ?? String(localized: "Station", locale: locale),
                               DataText.sourceAge(of: station.asOf, now: now, in: GoTrayText.zone(s, device: models.deviceZone), locale: locale)))
        }
        facts.append(.init(String(localized: "Confidence", locale: locale), PanelMapping.level(sky.confidence).name(locale: locale)))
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
        let band = PanelMapping.band(sky.band)?.word(locale: locale)
        let trend: String? = switch sky.trend {
        case .rising: String(localized: "rising", locale: locale)
        case .steady: String(localized: "steady", locale: locale)
        case .falling: String(localized: "falling", locale: locale)
        case .unknown: nil
        }
        let score = NumberText.score(sky.displayScore, locale: locale)
        let head = sky.liveScore != nil ? String(localized: "Live \(score)", locale: locale) : String(localized: "Forecast \(score)", locale: locale)
        return [[head, band].compactMap { $0 }.joined(separator: " "), trend].compactMap { $0 }.joined(separator: ", ")
    }

    /// "Today" and how many stops are left, over the day's light bar with the now tick and no labels (the tray carries the times).
    @ViewBuilder private func today(_ s: GoSnapshot) -> some View {
        if let today = GoTrayText.today(s, now: now, device: models.deviceZone) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Today").font(IterFont.headline).foregroundStyle(IterText.primary).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if today.stopsLeft > 0 {
                        Text(String(localized: "\(InflectedCount.stops(today.stopsLeft, locale: locale)) left today", locale: locale)).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                    }
                }
                LightBar(day: today.day, windows: today.windows, now: now, labels: .none,
                         summary: String(localized: "Light today. \(InflectedCount.stops(today.stopsLeft, locale: locale)) left.", locale: locale))
            }
        }
    }
}
