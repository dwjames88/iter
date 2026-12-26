import Foundation
import IterAstro
import IterFeatures
import IterModel
import IterSky
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

// Module 3 as it was before its derivation moved into `NextLightValues`, kept so the module after the move can be compared with it pixel
// for pixel: lines 43-53 and 57-224 of `Panel/Support/PlaceModules.swift` before the move, copied verbatim; only the type's name
// differs. `SlottedLine` is private to that file, so its copy is here too. Never edit these lines: they are the oracle.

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

/// The answer: the next window's countdown, its start, its score and how far to trust it, when the light ends and what the skyline takes,
/// the day's light bar with the window outlined, and the source line with the link to Why. Without a score the time and the bar stay
/// (they are computed on the device) and the score is replaced by the reason.
struct NextLightModuleBeforeTheMove: View {
    var conditions: ConditionsModel
    var now: Date
    /// A narrow panel (the docked Mac card, Slide Over): "golden until" has its own line and the light bar keeps only its sun labels.
    var isNarrow: Bool
    /// A sample run: its quick foot names the sample data, which has no further sources loading.
    var isSample: Bool
    @Binding var showsWhy: Bool

    @Environment(\.locale) private var locale

    private var zone: TimeZone { conditions.place.timeZone }
    private var today: LocalDay { LocalDay(now, in: zone) }
    private var headline: HeadlineScore? { conditions.headline }
    private var kind: LightWindowKind? {
        headline?.kind ?? conditions.timeline.windows.first(where: { $0.span.end > now })?.kind ?? conditions.timeline.windows.first?.kind
    }
    private var span: TimeSpan? { kind.flatMap { k in conditions.timeline.windows.first { $0.kind == k }?.span } }
    private var detail: WindowDetail? { conditions.window(kind) }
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
        let dayLine = TimeText.dayAndDate(day, today: today, isNight: kind == .night, locale: locale)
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
                // Small, so that it ends 4 pt or more before the words that every line of the module starts at the same place.
                SlottedLine { Image(systemName: "mountain.2").font(IterFont.caption2).imageScale(.small).accessibilityHidden(true) } words: {
                    Text(terrain).fixedSize(horizontal: false, vertical: true)
                }
                .font(IterFont.footnote).foregroundStyle(IterText.primary)
            }
            LightBar(day: PanelMapping.lightBarDay(conditions.timeline, zone: zone), windows: [span], now: day == today ? now : nil,
                     labels: isNarrow ? .sunOnly(sunrise: conditions.timeline.sunrise, sunset: conditions.timeline.sunset) : .sun(sunrise: conditions.timeline.sunrise, sunset: conditions.timeline.sunset),
                     summary: lightSummary(kind, span))
            footRow
        }
        .redacted(reason: isLoading ? .placeholder : [])
    }

    /// The foot and, trailing, the link to Why. The foot is one line, whatever the state. Where the source line and the link do not share a row, the
    /// link has the row under it; the source line, the longer of the two feet, decides that in both states, so nothing moves when the full forecast lands.
    var footRow: some View {
        let why = headline.map { whyButton($0.value) }
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { ZStack(alignment: .leading) { sourceFoot.hidden(); foot }; Spacer(minLength: 8); why }
            VStack(alignment: .leading, spacing: 4) { foot; HStack { Spacer(minLength: 0); why } }
        }
    }

    private var sourceFoot: SourceFoot { SourceFoot(fact: conditions.freshness(for: .forecast), now: now, zone: zone) }

    private func countdown(_ seconds: TimeInterval) -> some View {
        Text(TimeText.countdownNumber(seconds, locale: locale)).font(IterFont.display).foregroundStyle(IterText.primary).lineLimit(1).minimumScaleFactor(1)
            .fixedSize()
    }

    private func startTime(_ span: TimeSpan) -> some View {
        Text(TimeText.time(span.start, in: zone, locale: locale)).font(IterFont.timeLarge.weight(.bold).monospacedDigit()).foregroundStyle(IterText.primary)
            .fixedSize()
    }

    /// "58 Good · High confidence" and, trailing, when the light ends; or the reason there is no score. While the score is a quick forecast
    /// the word after the dot is "Quick forecast" and the bars are at level none: no confidence is claimed beside a dashed chip, and nothing
    /// moves when the full forecast lands (DESIGN 2.4, L1).
    @ViewBuilder private func scoreLine(_ kind: LightWindowKind) -> some View {
        if let headline {
            let isQuick = headline.isProvisional
            let level = isQuick ? ConfidenceLevel.none : PanelMapping.level(headline.confidence), band = PanelMapping.band(headline.band)
            let score = band.map { NumberText.scoreWithBand(headline.value, band: $0, locale: locale) } ?? NumberText.score(headline.value, locale: locale)
            let word = isQuick ? StatusWord.quickForecast.text(locale: locale) : level.map { String(localized: "\($0.name(locale: locale)) confidence", locale: locale) }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { confidence(score, word, level); Spacer(minLength: 8); lightEnds }
                VStack(alignment: .leading, spacing: 2) { confidence(score, word, level); lightEnds }
            }
            .font(IterFont.footnote)
        } else if !isLoading {
            StatusLabel(.noForecast, locale: locale)
            if case .unavailable(let reasons) = conditions.status, !reasons.isEmpty {
                Text(reasons.map(ConditionsText.phrase).joined(separator: "; ")).font(IterFont.footnote).foregroundStyle(IterText.secondary)
            }
        }
    }

    private func confidence(_ score: String, _ word: String?, _ level: ConfidenceLevel?) -> some View {
        SlottedLine {
            if let level { ConfidenceIndicator(level, showsLabel: false, locale: locale) }
        } words: {
            Text([score, word].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(IterText.primary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var lightEnds: some View {
        if let detail { Text(PlaceText.lightEnds(detail, zone: zone, locale: locale)).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true) }
    }

    /// The source line, or while the score is a quick forecast "Quick forecast from MET Norway" ("Quick forecast · Sample data" in a sample run)
    /// in its place; a forecast past its limit is "Stale, as of 6:29 AM". One line in every state, so the module is as tall quick as final
    /// (DESIGN 2.4 States, L3).
    @ViewBuilder private var foot: some View {
        if let headline, headline.isStale {
            StatusLabel(.stale(asOf: TimeText.time(conditions.generatedAt ?? now, in: zone, locale: locale)), size: .footnote, locale: locale)
        } else if headline?.isProvisional == true, let fact = conditions.freshness(for: .forecast) {
            Text(PlaceText.quickFoot(sourceName: fact.sourceName, isSample: isSample, locale: locale)).font(IterFont.footnote).foregroundStyle(IterText.secondary).lineLimit(1)
        } else {
            sourceFoot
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

/// The move's proof by pixels: module 3 after the move draws exactly what it drew before, compared with `CostsSnapshot.assertIdentical` (zero
/// tolerance: every channel of every pixel), on the sample's Mesa Arch (wide and narrow, a sample run and not, light and dark) and on every
/// state of the conditions fixture, a day that has passed and offline included. Breaks on any change to how the moved values are drawn: a
/// swapped text, a lost line, a modifier, the order, the past day's words. The older form names its source at the foot, so the module is asked to
/// (`showsRoutineSource`): on the Mac it no longer does by itself (`PlaceCardSourceLineTests`). It draws the day's word as it is, so the module is asked not to put the Mac's capital on it.
extension CostsViewTests {
    @Test func module3DrawsAsBeforeTheMove() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let sample = f.models.conditionsModel(for: try #require(f.find.card?.place)), now = f.models.now
        for (isNarrow, width) in [(false, PanelSize.inspector), (true, CGFloat(280))] {
            for isSample in [true, false] {
                try await CostsSnapshot.assertIdentical(
                    NextLightModuleBeforeTheMove(conditions: sample, now: now, isNarrow: isNarrow, isSample: isSample, showsWhy: .constant(false)),
                    NextLightModule(conditions: sample, now: now, isNarrow: isNarrow, isSample: isSample, showsRoutineSource: true, capitalizesDay: false, showsWhy: .constant(false)), width: width)
            }
        }
        try await CostsSnapshot.assertIdentical(
            NextLightModuleBeforeTheMove(conditions: sample, now: now, isNarrow: false, isSample: true, showsWhy: .constant(false)),
            NextLightModule(conditions: sample, now: now, isNarrow: false, isSample: true, showsRoutineSource: true, capitalizesDay: false, showsWhy: .constant(false)), variant: .dark)

        let inside = try await LightHereConditions.insideSunrise()
        for (state, at) in LightHereConditions.everyState(inside: inside) {
            let conditions = await LightHereConditions.model(state, at: at)
            try await CostsSnapshot.assertIdentical(
                NextLightModuleBeforeTheMove(conditions: conditions, now: at, isNarrow: false, isSample: false, showsWhy: .constant(false)),
                NextLightModule(conditions: conditions, now: at, isNarrow: false, isSample: false, showsRoutineSource: true, capitalizesDay: false, showsWhy: .constant(false)))
        }
    }
}
