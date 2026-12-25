import Foundation
import IterFeatures
import IterModel
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// Module 3's reading exactly as `NextLightModule` wrote it before its derivation moved into `NextLightValues` (`PlaceModules.swift`
/// before the move: the members at lines 71-78 and 87, `content`'s lines 90-96 and 114-116, `scoreLine`'s 149-152 and 160-161, `lightEnds` 176, `foot` 183-188, `lightSummary` 216-223),
/// copied as the oracle the move is checked against. A test's copy, never drawn: the Panel references compare pixels with a 0.5%
/// tolerance, which a single wrong digit can pass, so the move is also checked figure by figure.
@MainActor
private struct Module3BeforeTheMove {
    let conditions: ConditionsModel, now: Date, locale: Locale, isNarrow: Bool, isSample: Bool

    var zone: TimeZone { conditions.place.timeZone }
    var today: LocalDay { LocalDay(now, in: zone) }
    var headline: HeadlineScore? { conditions.headline }
    var kind: LightWindowKind? {
        headline?.kind ?? conditions.timeline.windows.first(where: { $0.span.end > now })?.kind ?? conditions.timeline.windows.first?.kind
    }
    var span: TimeSpan? { kind.flatMap { k in conditions.timeline.windows.first { $0.kind == k }?.span } }
    var detail: WindowDetail? { conditions.window(kind) }
    var isLoading: Bool { if case .loading = conditions.status { true } else { false } }
    var terrain: String? { detail.flatMap { PlaceText.terrainLine($0, zone: zone, locale: locale) } }

    func overline(_ kind: LightWindowKind, _ span: TimeSpan) -> String {
        let inProgress = span.start <= now && now < span.end
        let name = LightText.name(kind)
        return inProgress ? String(localized: "\(name) ends in", locale: locale, comment: "Next light: the window is on now")
                          : String(localized: "\(name) in", locale: locale, comment: "Next light: counting to the window's start")
    }

    func countdown(_ span: TimeSpan) -> String {
        let inProgress = span.start <= now && now < span.end
        return TimeText.countdownNumber((inProgress ? span.end : span.start).timeIntervalSince(now), locale: locale)
    }

    func dayLine(_ kind: LightWindowKind) -> String {
        TimeText.dayAndDate(conditions.selectedDay, today: today, isNight: kind == .night, locale: locale)
    }

    var labels: LightBar.Labels {
        isNarrow ? .sunOnly(sunrise: conditions.timeline.sunrise, sunset: conditions.timeline.sunset)
                 : .sun(sunrise: conditions.timeline.sunrise, sunset: conditions.timeline.sunset)
    }

    /// "58 Good · High confidence" as `confidence` joined it, and the bars' level.
    var scoreLine: (String, ConfidenceLevel?)? {
        guard let headline else { return nil }
        let isQuick = headline.isProvisional
        let level = isQuick ? ConfidenceLevel.none : PanelMapping.level(headline.confidence), band = PanelMapping.band(headline.band)
        let score = band.map { NumberText.scoreWithBand(headline.value, band: $0, locale: locale) } ?? NumberText.score(headline.value, locale: locale)
        let word = isQuick ? StatusWord.quickForecast.text(locale: locale) : level.map { String(localized: "\($0.name(locale: locale)) confidence", locale: locale) }
        return ([score, word].compactMap { $0 }.joined(separator: " · "), level)
    }

    var reasons: String? {
        if case .unavailable(let reasons) = conditions.status, !reasons.isEmpty { return reasons.map(ConditionsText.phrase).joined(separator: "; ") }
        return nil
    }

    var lightEnds: String? { detail.map { PlaceText.lightEnds($0, zone: zone, locale: locale) } }

    /// `pastDay`'s `Text("This day has passed")` (orig 210), the same key in the same bundle as a `String`.
    var pastDayTitle: String { String(localized: "This day has passed", locale: locale) }

    var foot: NextLightValues.Foot {
        if let headline, headline.isStale { return .stale(asOf: TimeText.time(conditions.generatedAt ?? now, in: zone, locale: locale)) }
        if headline?.isProvisional == true, let fact = conditions.freshness(for: .forecast) {
            return .quick(PlaceText.quickFoot(sourceName: fact.sourceName, isSample: isSample, locale: locale))
        }
        return .source
    }

    func summary(_ kind: LightWindowKind, _ span: TimeSpan) -> String {
        let day = TimeText.longDay(conditions.selectedDay, locale: locale)
        var parts = [String(localized: "Light on \(day).", locale: locale)]
        if let rise = conditions.timeline.sunrise { parts.append(String(localized: "Sunrise \(TimeText.time(rise, in: zone, locale: locale)).", locale: locale)) }
        parts.append(String(localized: "\(LightText.name(kind)) from \(TimeText.time(span.start, in: zone, locale: locale)) until \(TimeText.time(span.end, in: zone, locale: locale)).", locale: locale))
        if let set = conditions.timeline.sunset { parts.append(String(localized: "Sunset \(TimeText.time(set, in: zone, locale: locale)).", locale: locale)) }
        return parts.joined(separator: " ")
    }

    /// Every figure `NextLightValues` gives, compared with the old reading.
    func expectSame(as light: NextLightValues, _ name: String) {
        #expect(light.zone == zone && light.today == today && light.headline == headline && light.detail == detail, "\(name)")
        #expect(light.isLoading == isLoading && light.terrain == terrain && light.lightEnds == lightEnds && light.reasons == reasons, "\(name)")
        #expect(light.isPastDay == { if case .pastDay = conditions.status { true } else { false } }(), "\(name)")
        #expect(light.pastDayTitle == pastDayTitle, "\(name)")
        #expect((light.score == nil) == (scoreLine == nil) && light.score?.line == scoreLine?.0 && light.score?.level == scoreLine?.1, "\(name)")
        #expect(light.foot == foot && light.forecast == conditions.freshness(for: .forecast), "\(name)")
        guard let kind, let span else {
            #expect(light.window == nil, "\(name)")
            return
        }
        guard let window = light.window else {
            Issue.record("\(name): no window where module 3 had one")
            return
        }
        #expect(window.kind == kind && window.span == span && window.overline == overline(kind, span) && window.countdown == countdown(span), "\(name)")
        #expect(window.dayLine == dayLine(kind) && window.start == TimeText.time(span.start, in: zone, locale: locale), "\(name)")
        // What the day line is made from (orig 95-96): the selected day, and a night named as one.
        #expect(window.day == conditions.selectedDay && window.isNight == (kind == .night), "\(name)")
        #expect(window.bar == PanelMapping.lightBarDay(conditions.timeline, zone: zone) && window.labels == labels, "\(name)")
        #expect(window.barNow == (conditions.selectedDay == today ? now : nil) && window.summary == summary(kind, span), "\(name)")
    }
}

extension CostsViewTests {
    /// The shared derivation's proof, figure by figure: on the sample's Mesa Arch (wide and narrow, sample and not, 12- and 24-hour) and on every state
    /// of the conditions fixture, a day that has passed and offline included, the moved derivation gives exactly what module 3 computed
    /// before the move. Breaks on any change to a moved line: an order of reads that gives another window, a word (the past day's
    /// included), a format, the now tick, the labels or the foot. How module 3 draws them is the pixel proof's (`module3DrawsAsBeforeTheMove`).
    @Test func theMovedDerivationIsModule3sOldReading() async throws {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        let sample = f.models.conditionsModel(for: try #require(f.find.card?.place))
        for locale in [Locale(identifier: "en_US"), Locale(identifier: "en_US@hours=h23")] {
            for isNarrow in [false, true] {
                for isSample in [true, false] {
                    let old = Module3BeforeTheMove(conditions: sample, now: f.models.now, locale: locale, isNarrow: isNarrow, isSample: isSample)
                    old.expectSame(as: NextLightValues(conditions: sample, now: f.models.now, locale: locale, isNarrow: isNarrow, isSample: isSample),
                                   "sample \(locale.identifier) narrow \(isNarrow) sample \(isSample)")
                }
            }
        }
        let english = Locale(identifier: "en_US"), inside = try await LightHereConditions.insideSunrise()
        for (state, now) in LightHereConditions.everyState(inside: inside) {
            let conditions = await LightHereConditions.model(state, at: now)
            if state == .pastDay { #expect(conditions.status == .pastDay, "the past-day state reaches module 3's past-day branch") }
            Module3BeforeTheMove(conditions: conditions, now: now, locale: english, isNarrow: false, isSample: false)
                .expectSame(as: NextLightValues(conditions: conditions, now: now, locale: english, isNarrow: false, isSample: false), "\(state)")
        }
    }
}

extension CostsViewTests {
    /// The day line is made from the two fields the derivation stores (one derivation, not a second beside it): `dayLine` opens with
    /// `TimeText.dayWord` of `day` and `isNight`, `day` is the selected day, and `isNight` is the window's being a night; so today's night is
    /// "tonight", any window tomorrow "tomorrow", any other window today "today". Read on the conditions fixture: sunrise, golden hour and
    /// night chosen as the week grid chooses them, today and tomorrow; and with no score, where module 3's window is the first not yet over,
    /// every ten minutes of today (which brings each kind in its turn, the blue hours included) and tomorrow at 6:00 AM. Breaks if the line
    /// and the two fields are worked out apart, or a kind is named by another day word than the card's.
    @Test func theDayLineIsMadeFromItsDayAndIsNight() throws {
        let english = Locale(identifier: "en_US"), today = ConditionsFixtures.today, tomorrow = today.adding(days: 1)
        var seen: Set<LightWindowKind> = []
        // The model's clock is the one the derivation is handed (the week's next window is read on it).
        let clock = MovingClock(ConditionsFixtures.now)
        func check(_ model: ConditionsModel, at now: Date, _ name: String) throws {
            clock.now = now
            let light = NextLightValues(conditions: model, now: now, locale: english, isNarrow: false, isSample: false)
            let window = try #require(light.window, "\(name)")
            seen.insert(window.kind)
            let word = TimeText.dayWord(window.day, today: light.today, isNight: window.isNight, locale: english)
            // With nothing chosen on today and every window of today over, module 3 is about the week's next window, on tomorrow.
            let nextDay = model.selectedWindow == nil && model.selectedDay == light.today && model.timeline.windows.allSatisfy { $0.span.end <= now }
            #expect(window.day == (nextDay ? model.selectedDay.adding(days: 1) : model.selectedDay) && window.isNight == (window.kind == .night), "\(name): \(window.kind)")
            #expect(window.dayLine.hasPrefix(word + ","), "\(name): \(window.dayLine)")
            let expected = window.day == tomorrow ? "tomorrow" : window.kind == .night ? "tonight" : "today"
            #expect(word == expected, "\(name): \(window.kind) is \(word)")
        }
        func fixture(outOfCoverage: Bool) -> ConditionsModel {
            let feed = FakeConditionsFeed()
            var options = ConditionsFixtures.Options()
            options.outOfCoverage = outOfCoverage
            for day in [today, tomorrow] { feed.set(.ready(ConditionsFixtures.report(day: day, options: options)), day: day) }
            let model = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { clock.now })
            // The model applies what the feed holds within `start()` and `select` (`track` → `apply`, `dayChanged` → `apply`), so each
            // state is read straight after the call, with no wait.
            model.start()
            return model
        }

        let graded = fixture(outOfCoverage: false)
        for kind in [LightWindowKind.goldenMorning, .goldenEvening, .night] {
            for day in [today, tomorrow] {
                let cell = try #require(graded.week.first { $0.kind == kind }?.cells.first { $0.day == day }, "\(kind) on \(day)")
                graded.select(cell)
                try check(graded, at: ConditionsFixtures.now, "\(kind) chosen on \(day)")
                #expect(graded.headline?.kind == kind, "\(kind) on \(day) is the headline")
            }
        }

        let ungraded = fixture(outOfCoverage: true)
        let midnight = today.start(in: ConditionsFixtures.zone)
        for step in 0..<(24 * 6) { try check(ungraded, at: midnight.addingTimeInterval(Double(step) * 600), "no score, today +\(step * 10) min") }
        ungraded.select(day: tomorrow)
        try check(ungraded, at: ConditionsFixtures.now, "no score, tomorrow")
        #expect(seen == Set(LightWindowKind.allCases), "every kind was read: \(seen)")
    }
}
