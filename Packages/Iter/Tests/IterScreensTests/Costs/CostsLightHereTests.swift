import Foundation
import IterFeatures
import IterModel
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The kit writes "7:24 AM" with a narrow no-break space and "13 h 04 min" with no-break spaces; a test reads them as plain spaces.
private func plainText(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}

private let english = Locale(identifier: "en_US")

/// Light here's states on the conditions fixture (`ConditionsFixtures`: Mesa Arch on Oct 12, 2026, its report built by the real light
/// engine) in a fake feed at a fixed clock: no network and no clock. Shared by Light here's view, accessibility and reference tests.
@MainActor
enum LightHereConditions {
    enum Case { case ahead, inWindow, after, noForecast, loading, stale, quick, offline, pastDay }

    /// 6:00 AM, before the sunrise window.
    nonisolated static let morning = ConditionsFixtures.now
    /// 9:00 PM, after the day's golden hours.
    nonisolated static let evening = ConditionsFixtures.now.addingTimeInterval(15 * 3600)

    /// The fixture's conditions in `state`, as module 3 and Light here would be given them at `now`. A day that has passed is yesterday
    /// selected, its report with no forecast and every window in the past, as `ConditionsModelTests` builds one.
    static func model(_ state: Case, at now: Date = LightHereConditions.morning) async -> ConditionsModel {
        let feed = FakeConditionsFeed(), day = ConditionsFixtures.today.adding(days: state == .pastDay ? -1 : 0)
        var options = ConditionsFixtures.Options()
        options.fetchedAt = now
        switch state {
        case .noForecast: options.outOfCoverage = true
        case .stale: options.staleAge = .seconds(6 * 3600)
        case .quick: options.tier = .quick
        case .offline: options.offline = true
        case .ahead, .inWindow, .after, .loading, .pastDay: break
        }
        var report = ConditionsFixtures.report(day: day, options: options)
        if state == .pastDay { report.forecast = .none([]) }
        feed.set(state == .loading ? .loading(previous: nil) : .ready(report), day: day)
        let model = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { now }, selectedDay: day)
        // The model applies what the feed holds within `start()` (`ConditionsModel.start` → `track` → `apply`), so the state is read
        // straight after it, with no wait.
        model.start()
        #expect(state == .loading || model.status != .loading, "the fixture's conditions applied at start")
        return model
    }

    /// Every state at the clock that shows it: before the window, inside it (`inside`, from `insideSunrise()`), and the rest at 6:00 AM. The
    /// guards on the shared derivation run over all of them. Not here: `.after`, the evening after the day's light, where module 3 no longer
    /// reads the window that is over but the week's next (its own tests are in `CostsLightHereNextWindowTests`).
    static func everyState(inside: Date) -> [(Case, Date)] {
        [(.ahead, morning), (.inWindow, inside), (.noForecast, morning), (.loading, morning), (.stale, morning),
         (.quick, morning), (.offline, morning), (.pastDay, morning)]
    }

    /// The instant halfway through the fixture's sunrise window, read from the light engine's own timeline.
    static func insideSunrise() async throws -> Date {
        let span = try #require(await model(.ahead).timeline.windows.first { $0.kind == .goldenMorning }?.span)
        return span.start.addingTimeInterval(span.end.timeIntervalSince(span.start) / 2)
    }

    /// Module 3's derivation of `state` at `now`, in en_US.
    static func light(_ state: Case, at now: Date = LightHereConditions.morning, isNarrow: Bool = false) async -> NextLightValues {
        NextLightValues(conditions: await model(state, at: now), now: now, locale: english, isNarrow: isNarrow, isSample: false)
    }
}

/// Light here draws module 3's one derivation (R11-7) and nothing else. Each test names its breakage.
extension CostsViewTests {
    /// On the sample's Mesa Arch at its clock (Mon, Dec 7, 2026, 6:20 PM), the module and
    /// Light here are given the same value by the one function, and it reads as 2.4 acceptance 8 does: 7:24 AM, 58, "13 h 04 min".
    /// Breaks if module 3 or Light here computes any figure of its own, or the derivation moves a figure.
    @Test func lightHereUsesModule3sDerivation() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let place = try #require(f.find.card?.place), conditions = f.models.conditionsModel(for: place)
        // The module reads its locale from the environment. Outside a view that default is not the system's (it writes "M12 8" for a date), so the
        // comparison is made in the environment's default, the one the module reads there.
        let module = NextLightModule(conditions: conditions, now: f.models.now, isNarrow: false, isSample: true, showsWhy: .constant(false))
        let derived = NextLightValues(conditions: conditions, now: f.models.now, locale: EnvironmentValues().locale, isNarrow: false, isSample: true)
        #expect(module.light == derived, "module 3 draws the one derivation")
        #expect(LightHereView(derived, place: place.name, form: .compact).light == module.light)
        #expect(LightHereView(derived, place: place.name, form: .go).light == module.light)

        let light = NextLightValues(conditions: conditions, now: f.models.now, locale: english, isNarrow: false, isSample: true)
        let window = try #require(light.window), score = try #require(light.score)
        #expect(window.kind == .goldenMorning && !window.inProgress && window.barNow == nil, "tomorrow's sunrise: no now tick")
        #expect(plainText(window.start) == "7:24 AM" && plainText(window.countdown) == "13 h 04 min" && light.headline?.value == 58)
        #expect(window.overline == "Sunrise in" && plainText(window.dayLine) == "tomorrow, Tue, Dec 8")
        #expect(score.line == "58 Good · High confidence" && score.level == .high)
        #expect(light.lightEnds.map(plainText) == "golden until 8:05 AM")
        #expect(light.terrain.map(plainText) == "Sun clears the ridge at 7:32 AM, 8 min after sunrise")
        #expect(light.foot == .source && light.forecast != nil)
    }

    /// 4.6: "Light at Logan Pass"; your location, which has no name, "Light here". Breaks if the title is spelled in the view.
    @Test func lightHereTitleNamesThePlace() async {
        let light = await LightHereConditions.light(.ahead)
        #expect(LightHereView(light, place: "Logan Pass", form: .compact).title == "Light at Logan Pass")
        #expect(LightHereView(light, place: nil, form: .go).title == "Light here")
    }

    /// The compact chip is module 3's score: 4.6's chip on a road place's card, none in Go's form (the score line says it there). Breaks if
    /// the chip takes another score or Go draws a second one.
    @Test func lightHereChipIsTheHeadlinesScore() async throws {
        let light = await LightHereConditions.light(.ahead)
        let chip = try #require(LightHereView(light, place: "Mesa Arch", form: .compact).chip)
        #expect(chip.score == light.headline?.value && chip.kind == light.window?.kind && chip.size == .compact)
        #expect(chip.state == LightHereView<EmptyView>.chipState(light))
        #expect(LightHereView(light, place: "Mesa Arch", form: .go).chip == nil)
    }

    /// In the window: module 3's "Sunrise ends in", counting to its end, and today's bar with the now tick. Breaks if Light here counts to
    /// the start or drops the tick.
    @Test func lightHereInTheWindowCountsToItsEnd() async throws {
        let now = try await LightHereConditions.insideSunrise()
        let light = await LightHereConditions.light(.inWindow, at: now)
        let window = try #require(light.window)
        #expect(window.inProgress && window.overline == "Sunrise ends in" && window.barNow == now)
        #expect(window.countdown == TimeText.countdownNumber(window.span.end.timeIntervalSince(now), locale: english))
    }

    /// After the good light the module still names a window (never a blank that reads as "no good light"), and the chip with it: the
    /// week's next one, tomorrow's sunrise, 10 h 26 min from 9 PM. Breaks if Light here goes empty where module 3 does not, or names the
    /// window that is over.
    @Test func lightHereAfterTheLightStillNamesAWindow() async throws {
        let light = await LightHereConditions.light(.after, at: LightHereConditions.evening)
        let window = try #require(light.window)
        #expect(!light.isPastDay && window.span.start > LightHereConditions.evening && window.dayLine == "tomorrow, Tue, Oct 13")
        #expect(LightHereView(light, place: "Mesa Arch", form: .compact).chip != nil)
    }

    /// A day that has passed: module 3's own words from the derivation, no chip, nothing else. Breaks if Light here words it itself or
    /// shows a figure for a day that is over.
    @Test func lightHereOnAPastDaySaysSo() async {
        let light = await LightHereConditions.light(.pastDay)
        #expect(light.isPastDay && light.pastDayTitle == "This day has passed")
        #expect(LightHereView(light, place: "Mesa Arch", form: .compact).chip == nil)
        #expect(LightHereView(light, place: "Mesa Arch", form: .go).chip == nil)
    }

    /// No forecast (2.4 States): the time and the bar stay, the score is "No forecast", the chip an en dash. Breaks if the
    /// window goes with the score or the chip shows a number.
    @Test func lightHereWithNoForecastKeepsTheLight() async throws {
        let light = await LightHereConditions.light(.noForecast)
        #expect(light.window != nil && light.score == nil && !light.isLoading, "sun and windows still shown")
        let chip = try #require(LightHereView(light, place: "Mesa Arch", form: .compact).chip)
        #expect(chip.state.contains(.noForecast) && chip.score == nil)
    }

    /// Loading: the placeholders and the loading chip, never "No forecast". Breaks if a loading module claims there is no forecast.
    @Test func lightHereWhileLoading() async {
        let light = await LightHereConditions.light(.loading)
        #expect(light.isLoading && light.score == nil)
        let state = LightHereView<EmptyView>.chipState(light)
        #expect(state.contains(.loading) && !state.contains(.noForecast))
    }

    /// A quick forecast is labelled as one, as module 3 labels it: the dashed chip, "Quick forecast" after the score with the bars at none,
    /// and the quick foot. Breaks if Light here drops the label.
    @Test func lightHereQuickForecastSaysSo() async throws {
        let light = await LightHereConditions.light(.quick)
        let score = try #require(light.score)
        #expect(score.word == "Quick forecast" && score.level == ConfidenceLevel.none)
        if case .quick(let foot) = light.foot { #expect(plainText(foot).hasPrefix("Quick forecast"), "\(foot)") } else { Issue.record("the foot is \(light.foot)") }
        #expect(LightHereView<EmptyView>.chipState(light).contains(.lowConfidence))
    }

    /// A stale forecast says "as of" wherever module 3 does: the clock badge exactly when the headline is stale, and the same foot. Breaks
    /// if Light here's chip or foot disagrees with module 3's rule.
    @Test func lightHereStaleSaysAsOf() async throws {
        let light = await LightHereConditions.light(.stale)
        let headline = try #require(light.headline)
        #expect(LightHereView<EmptyView>.chipState(light).contains(.stale) == headline.isStale)
        if headline.isStale {
            if case .stale = light.foot {} else { Issue.record("a stale score's foot is \(light.foot), not \"Stale, as of …\"") }
        }
    }
}

/// Light here is one element (DESIGN 9: Go's three modules are three elements) with no control of its own; its words are module 3's,
/// and its light bar reads module 3's sentence.
extension CostsAccessibilityTests {
    /// The bar's sentence is module 3's ("Light on Tuesday, December 8. Sunrise 7:24 AM. …"). Breaks if Light here writes its own.
    @Test func lightHereReadsModule3sBarSentence() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let conditions = f.models.conditionsModel(for: try #require(f.find.card?.place))
        let light = NextLightValues(conditions: conditions, now: f.models.now, locale: english, isNarrow: false, isSample: true)
        let summary = plainText(try #require(light.window?.summary))
        #expect(summary.hasPrefix("Light on Tuesday, December 8.") && summary.contains("Sunrise from 7:24 AM until 8:05 AM."), "\(summary)")
    }
}
