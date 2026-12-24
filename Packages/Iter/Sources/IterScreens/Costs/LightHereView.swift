import IterFeatures
import IterModel
import IterUI
import SwiftUI

/// Which of Light here's two forms (DESIGN 4.6): `compact` on a road place's card and on Home, `go` under Go's tray (7.1).
enum LightHereForm: Hashable, Sendable {
    case compact, go
}

/// Light here (DESIGN 4.6, 7.1, R11-7): the light at one place, drawn from module 3's own derivation and nothing else. Every figure and
/// every word is a field of `NextLightValues`, the value the place card's Next light module draws, so the two cannot
/// disagree: the same window, start, countdown, day line, score, end of the light, terrain line, light bar and foot, and the same words
/// while the forecast is loading, quick, stale or missing.
///
/// - Compact: the title with the compact chip trailing; the window's words and its countdown, its start trailing (`headline`); the day
///   line and when the light ends (`subheadline`); the terrain line; the reason when there is no score; the light bar; the foot.
/// - Go: module 3's own order under the title (the countdown as the module's display number, its start beside it, the score line), then
///   whatever `hours` draws under the light bar (Go's strip of the next four hours, `LightHereHours`), then the foot.
///
/// The host chooses "here" and its conditions (7.1: the stop you are at, else your location, else the last stop passed; 2.4: the stop's
/// planned arrival on a road place's card), builds the values in its body with its environment's locale, and redraws each minute as the
/// place card does (`TimelineView(.everyMinute)`). Nothing here reads a clock or a model.
struct LightHereView<Hours: View>: View {
    let light: NextLightValues
    /// "Light at Logan Pass"; nil: "Light here" (your location has no name).
    let place: String?
    let form: LightHereForm
    let hours: Hours

    @Environment(\.locale) private var locale

    init(_ light: NextLightValues, place: String?, form: LightHereForm, @ViewBuilder hours: () -> Hours) {
        self.light = light
        self.place = place
        self.form = form
        self.hours = hours()
    }

    var title: String { place.map(CostsWords.lightAt) ?? CostsWords.lightHere }

    /// The compact chip (4.6): the score of module 3's window, dashed while it is quick or of low confidence, with the clock badge when
    /// stale, an en dash with no forecast, loading while nothing has answered. nil without a window or on a past day.
    var chip: ScoreChip? {
        guard form == .compact, !light.isPastDay, let window = light.window else { return nil }
        return ScoreChip(kind: window.kind, time: window.span.start, zone: light.zone, score: light.shown?.value, size: .compact,
                         state: Self.chipState(light), band: light.score?.band, confidence: light.score?.level)
    }

    static func chipState(_ light: NextLightValues) -> ScoreChip.State {
        var state: ScoreChip.State = []
        if light.isLoading || light.scoreIsWaiting { state.insert(.loading) } else if light.shown == nil { state.insert(.noForecast) }
        if let shown = light.shown {
            if PanelMapping.isDashed(isLowConfidence: light.score?.level == .low, isProvisional: shown.isProvisional) { state.insert(.lowConfidence) }
            if shown.isStale { state.insert(.stale) }
        }
        return state
    }

    var body: some View {
        IterUI.ModuleCard(title: title) {
            if let chip { chip }
        } content: {
            if light.isPastDay {
                Text(light.pastDayTitle).font(IterFont.headline).foregroundStyle(IterText.primary)
            } else if let window = light.window {
                VStack(alignment: .leading, spacing: IterSpace.sm) {
                    switch form {
                    case .compact: compactWindow(window)
                    case .go: goWindow(window)
                    }
                    if let terrain = light.terrain {
                        HStack(alignment: .firstTextBaseline, spacing: IterSpace.xs) {
                            Image(systemName: "mountain.2").font(IterFont.caption2).imageScale(.small).accessibilityHidden(true)
                            Text(terrain).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(IterFont.footnote).foregroundStyle(IterText.primary)
                    }
                    if form == .compact { noScore }
                    LightBar(day: window.bar, windows: [window.span], now: window.barNow, labels: window.labels, summary: window.summary)
                    hours
                    foot
                }
                .redacted(reason: light.isLoading ? .placeholder : [])
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "Sunrise in 13 h 04 min" with "7:24 AM" trailing, then "tomorrow, Tue, Dec 8" with "golden until 8:05 AM" trailing: module 3's
    /// overline, display number, start, day line and end, on two lines.
    private func compactWindow(_ window: NextLightValues.Window) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.xxs) {
            besideOrUnder {
                HStack(alignment: .firstTextBaseline, spacing: IterSpace.xs) {
                    Text(window.overline)
                    Text(window.countdown).monospacedDigit()
                }
                .fixedSize()
            } trailing: {
                Text(window.start).monospacedDigit().fixedSize()
            }
            .font(IterFont.headline).foregroundStyle(IterText.primary)
            besideOrUnder {
                Text(window.dayLine).fixedSize()
            } trailing: {
                if let ends = light.lightEnds { Text(ends).fixedSize() }
            }
            .font(IterFont.subheadline).foregroundStyle(IterText.secondary)
        }
    }

    /// Module 3's own lines: the overline and day line, the countdown as the display number beside the start, the score line or the reason.
    private func goWindow(_ window: NextLightValues.Window) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            besideOrUnder {
                Text(window.overline).fixedSize()
            } trailing: {
                Text(window.dayLine).fixedSize()
            }
            .font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary)
            besideOrUnder {
                Text(window.countdown).font(IterFont.display).monospacedDigit().lineLimit(1).fixedSize()
            } trailing: {
                Text(window.start).font(IterFont.timeLarge.weight(.bold).monospacedDigit()).fixedSize()
            }
            .foregroundStyle(IterText.primary)
            if let score = light.score {
                besideOrUnder {
                    HStack(alignment: .firstTextBaseline, spacing: IterSpace.xs) {
                        if let level = score.level { ConfidenceIndicator(level, showsLabel: false, locale: locale) }
                        Text(score.line).foregroundStyle(IterText.primary)
                    }
                    .fixedSize()
                } trailing: {
                    if let ends = light.lightEnds { Text(ends).foregroundStyle(IterText.secondary).fixedSize() }
                }
                .font(IterFont.footnote)
            } else {
                noScore
            }
        }
    }

    /// Without a score: "No forecast" and the reason, as module 3 says it; nothing while loading (the placeholders say it).
    @ViewBuilder private var noScore: some View {
        if light.score == nil, !light.isLoading, !light.scoreIsWaiting {
            StatusLabel(.noForecast, locale: locale)
            if let reasons = light.reasons { Text(reasons).font(IterFont.footnote).foregroundStyle(IterText.secondary) }
        }
    }

    /// Module 3's foot, one line: "Stale, as of 6:29 AM", the quick foot, or the forecast's source line.
    @ViewBuilder private var foot: some View {
        switch light.foot {
        case .stale(let asOf):
            StatusLabel(.stale(asOf: asOf), size: .footnote, locale: locale)
        case .quick(let text):
            Text(text).font(IterFont.footnote).foregroundStyle(IterText.secondary).lineLimit(1)
        case .source:
            SourceFoot(fact: light.forecast, now: light.now, zone: light.zone)
        }
    }

    /// Two parts on one line, the second trailing, while both fit whole; else the second under the first. Nothing is cut.
    private func besideOrUnder<Leading: View, Trailing: View>(@ViewBuilder _ leading: () -> Leading,
                                                             @ViewBuilder trailing: () -> Trailing) -> some View {
        let first = leading(), second = trailing()
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) { first; Spacer(minLength: IterSpace.sm); second }
            VStack(alignment: .leading, spacing: IterSpace.xxs) { first; second }
        }
    }
}

extension LightHereView where Hours == EmptyView {
    /// Either form with nothing under the light bar: the compact form, and Go's before its hours are known.
    init(_ light: NextLightValues, place: String?, form: LightHereForm) {
        self.init(light, place: place, form: form) { EmptyView() }
    }
}

/// Light here's own words (one package uses them).
extension CostsWords {
    /// "Light at Logan Pass" (4.6).
    static func lightAt(_ place: String) -> String { "Light at \(place)" }
    /// Light where the place has no name: your location (2.1's line label).
    static let lightHere = "Light here"
}

#Preview("Compact: Mesa Arch, sunrise tomorrow") {
    LightHerePreview(form: .compact)
}

#Preview("Go: Mesa Arch, sunrise tomorrow") {
    LightHerePreview(form: .go)
}

#Preview("Compact: in golden hour") {
    LightHerePreview(form: .compact, state: .inWindow)
}

#Preview("Compact: after golden hour") {
    LightHerePreview(form: .compact, state: .after)
}

#Preview("Compact: no forecast") {
    LightHerePreview(form: .compact, state: .noForecast)
}

#Preview("Compact: loading") {
    LightHerePreview(form: .compact, state: .loading)
}

#Preview("Compact: stale") {
    LightHerePreview(form: .compact, state: .stale)
}

#Preview("Compact: quick forecast") {
    LightHerePreview(form: .compact, state: .quick)
}

/// A preview's conditions: the place fixture's Mesa Arch (`ConditionsFixtures`, Oct 12, 2026), its report set in a fake feed, at a clock
/// chosen for the state. No network and no clock.
@MainActor
private struct LightHerePreview: View {
    enum Sample { case ahead, inWindow, after, noForecast, loading, stale, quick }
    let form: LightHereForm
    var state: Sample = .ahead
    @State private var conditions: ConditionsModel?
    @Environment(\.locale) private var locale

    var body: some View {
        Group {
            if let conditions {
                LightHereView(NextLightValues(conditions: conditions, now: clock, locale: locale, isNarrow: false, isSample: false),
                              place: ConditionsFixtures.place.name, form: form)
            }
        }
        .padding()
        .frame(width: 440)
        .task { conditions = make() }
    }

    /// 6:00 AM before the sunrise window; inside it; the evening after golden hour.
    private var clock: Date {
        switch state {
        case .inWindow: ConditionsFixtures.now.addingTimeInterval(90 * 60)
        case .after: ConditionsFixtures.now.addingTimeInterval(13 * 3600)
        default: ConditionsFixtures.now
        }
    }

    private func make() -> ConditionsModel {
        let feed = FakeConditionsFeed(), day = ConditionsFixtures.today, now = clock
        var options = ConditionsFixtures.Options()
        options.fetchedAt = now
        switch state {
        case .noForecast: options.outOfCoverage = true
        case .stale: options.staleAge = .seconds(6 * 3600)
        case .quick: options.tier = .quick
        default: break
        }
        feed.set(state == .loading ? .loading(previous: nil) : .ready(ConditionsFixtures.report(day: day, options: options)), day: day)
        let model = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { now })
        model.start()
        return model
    }
}
