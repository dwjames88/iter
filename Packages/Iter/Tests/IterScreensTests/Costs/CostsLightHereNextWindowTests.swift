import Foundation
import IterConditions
import IterModel
import IterUI
import SwiftUI
import Testing
@testable import IterFeatures
@testable import IterScreens

private func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}

private let english = Locale(identifier: "en_US")

/// A clock the tests move: the model reads it on every `week` and the derivation is handed the same instant.
final class MovingClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

/// The conditions fixture (Mesa Arch, a sunrise place, Mon, Oct 12, 2026; sunrise window 7:25 to 8:01 AM, golden hour 6:09 to 6:45 PM, night
/// 8:13 to 11:13 PM) for module 3 when its window is over: today's report always held, tomorrow's held, not held, or held with no forecast.
@MainActor
enum NextWindowConditions {
    enum Tomorrow { case held, notHeld, noForecast }

    static let midnight = ConditionsFixtures.today.start(in: ConditionsFixtures.zone)
    /// `hours` after Monday's midnight in Denver.
    static func at(_ hours: Double) -> Date { midnight.addingTimeInterval(hours * 3600) }

    static func model(clock: MovingClock, tomorrow: Tomorrow, place: Place = ConditionsFixtures.place, selected: LocalDay? = nil) -> ConditionsModel {
        let feed = FakeConditionsFeed(), today = ConditionsFixtures.today
        var fresh = ConditionsFixtures.Options()
        fresh.fetchedAt = clock.now
        feed.set(.ready(ConditionsFixtures.report(day: today, options: fresh, place: place)), place: place.id, day: today)
        var options = fresh
        options.cloudShift = -0.45
        switch tomorrow {
        case .held: break
        case .noForecast: options.outOfCoverage = true
        case .notHeld: break
        }
        if tomorrow != .notHeld {
            let next = today.adding(days: 1)
            feed.set(.ready(ConditionsFixtures.report(day: next, options: options, place: place)), place: place.id, day: next)
        }
        let model = ConditionsModel(place: place, feed: feed, now: { clock.now }, selectedDay: selected)
        model.start()
        return model
    }

    static func light(_ model: ConditionsModel, at now: Date) -> NextLightValues {
        NextLightValues(conditions: model, now: now, locale: english, isNarrow: false, isSample: false)
    }

    /// The model's cell of `kind` on its selected day, chosen the way the week grid does.
    static func choose(_ kind: LightWindowKind, on model: ConditionsModel) throws {
        let cell = try #require(model.week.flatMap(\.cells).first { $0.day == model.selectedDay && $0.kind == kind })
        model.select(cell)
    }

    static var nightPlace: Place {
        var place = ConditionsFixtures.place
        place.bestLight = [.night]
        return place
    }
}

/// Module 3 and Light here count to a window that is not over (DESIGN 2.4 module 3, 1238): the module's window is the one today's choice
/// makes while that window has not ended, and the week's next window when it has; a window the user (or the host's follow) chose is kept, and
/// once over reads as past. Each test names its breakage.
extension CostsViewTests {
    typealias Fixture = NextWindowConditions

    /// 10:00 PM, nothing chosen, Tuesday held: the sunrise window of today is over, so the module is about the week's next window, Tuesday's
    /// sunrise: a positive countdown, "tomorrow, Tue, Oct 13", the window's own score, Tuesday's bar with no now tick, no "golden until" and no
    /// terrain line (their detail is another day's), and no Why link. Breaks if module 3 counts to a window that is over, says "now", or names
    /// today's headline beside tomorrow's window.
    @Test func atTenPMTheModuleIsAboutTomorrowsSunrise() throws {
        let clock = MovingClock(Fixture.at(22)), model = Fixture.model(clock: clock, tomorrow: .held)
        let light = Fixture.light(model, at: clock.now)
        let window = try #require(light.window)
        #expect(window.kind == .goldenMorning && !window.inProgress && window.day == ConditionsFixtures.today.adding(days: 1))
        #expect(window.overline == "Sunrise in" && plain(window.countdown) == "9 h 27 min" && plain(window.start) == "7:26 AM")
        #expect(window.dayLine == "tomorrow, Tue, Oct 13" && !window.isNight)
        #expect(window.barNow == nil, "no now tick on another day's bar")
        #expect(window.bar.start == ConditionsFixtures.today.adding(days: 1).start(in: ConditionsFixtures.zone), "Tuesday's bar")
        #expect(window.bar.sunrise == model.timeline(for: ConditionsFixtures.today.adding(days: 1)).sunrise)
        let cell = try #require(model.week.flatMap(\.cells).first { $0.isNext })
        #expect(cell.score != nil && cell.score != 0 && cell.span == window.span, "the fixture gives Tuesday a real score")
        #expect(light.shown?.value == cell.score && light.shown?.value != light.headline?.value, "the window's own, not today's headline's")
        #expect(light.score?.line.hasPrefix("\(cell.score ?? -1) ") == true && !light.scoreIsWaiting)
        #expect(light.lightEnds == nil && light.terrain == nil && light.whyScore == nil && light.reasons == nil)
        #expect(!light.isPastDay && !light.isLoading)
    }

    /// The same with Tuesday not held: the window's span is astronomy, so the countdown is drawn and is true; the score slot says nothing (it
    /// is waiting, and the chip is loading, not "No forecast"). Breaks if the countdown goes missing without a forecast, or a score is
    /// borrowed from today.
    @Test func withTomorrowNotHeldTheCountdownStandsAndNoScoreIsSaid() throws {
        let clock = MovingClock(Fixture.at(22)), model = Fixture.model(clock: clock, tomorrow: .notHeld)
        let light = Fixture.light(model, at: clock.now)
        let window = try #require(light.window)
        #expect(window.kind == .goldenMorning && window.overline == "Sunrise in" && plain(window.countdown) == "9 h 27 min")
        #expect(window.dayLine == "tomorrow, Tue, Oct 13" && plain(window.start) == "7:26 AM" && window.barNow == nil)
        #expect(light.shown == nil && light.score == nil && light.scoreIsWaiting && light.whyScore == nil)
        let state = LightHereView<EmptyView>.chipState(light)
        #expect(state.contains(.loading) && !state.contains(.noForecast), "the chip waits")
        #expect(window.bar.start == ConditionsFixtures.today.adding(days: 1).start(in: ConditionsFixtures.zone) && window.bar.sunrise != nil, "astronomy fills the bar")
    }

    /// Tuesday held with no forecast (the answer came and there is none): "No forecast" is allowed, the countdown is the same. Breaks if a
    /// finished empty answer is drawn as loading.
    @Test func withTomorrowsAnswerEmptyTheModuleSaysNoForecast() throws {
        let clock = MovingClock(Fixture.at(22)), model = Fixture.model(clock: clock, tomorrow: .noForecast)
        let light = Fixture.light(model, at: clock.now)
        let window = try #require(light.window)
        #expect(plain(window.countdown) == "9 h 27 min" && light.shown == nil && light.score == nil && !light.scoreIsWaiting)
        let state = LightHereView<EmptyView>.chipState(light)
        #expect(state.contains(.noForecast) && !state.contains(.loading))
    }

    /// 8:30 AM, nothing chosen: the sunrise window ended at 8:01, so the module reads tomorrow's sunrise, 22 h 56 min away, as Find's card
    /// does; the evening's golden hour is not what it names. Breaks if it counts to a window that is over or skips to the evening.
    @Test func atEightThirtyItIsTomorrowsSunriseToo() throws {
        let clock = MovingClock(Fixture.at(8.5)), model = Fixture.model(clock: clock, tomorrow: .held)
        let window = try #require(Fixture.light(model, at: clock.now).window)
        #expect(window.kind == .goldenMorning && window.overline == "Sunrise in" && plain(window.countdown) == "22 h 57 min")
        #expect(window.dayLine == "tomorrow, Tue, Oct 13" && plain(window.start) == "7:26 AM")
    }

    /// 6:55 AM: the sunrise window is ahead, so nothing changes: today's headline, its score, "golden until", the terrain line, Why.
    /// Breaks if a window that has not ended is replaced by the next one.
    @Test func beforeTheWindowNothingChanges() throws {
        let clock = MovingClock(Fixture.at(6 + 55.0 / 60)), model = Fixture.model(clock: clock, tomorrow: .held)
        let light = Fixture.light(model, at: clock.now)
        let window = try #require(light.window)
        #expect(window.kind == .goldenMorning && window.overline == "Sunrise in" && plain(window.countdown) == "31 min")
        #expect(window.dayLine == "today, Mon, Oct 12" && plain(window.start) == "7:25 AM" && window.barNow == clock.now)
        #expect(light.shown?.value == 53 && light.whyScore == 53 && plain(light.lightEnds ?? "") == "golden until 8:01 AM" && light.terrain != nil)
    }

    /// A night place at 10:00 PM: its own kind of window is the night, in progress until 11:13 PM, so it is not over and nothing changes.
    /// Breaks if a place whose window is on is sent to tomorrow.
    @Test func aNightPlacesNightInProgressIsKept() throws {
        let clock = MovingClock(Fixture.at(22)), model = Fixture.model(clock: clock, tomorrow: .held, place: Fixture.nightPlace)
        let window = try #require(Fixture.light(model, at: clock.now).window)
        #expect(window.kind == .night && window.inProgress && window.overline == "Night ends in" && plain(window.countdown) == "1 h 13 min")
        #expect(window.dayLine == "tonight, Mon, Oct 12" && window.barNow == clock.now)
    }

    /// No forecast at 6:00 AM: the first window not over is the blue hour, "Blue hour in 59 min", exactly as before. Breaks if the module's
    /// own fallback for a place with no score is lost.
    @Test func withNoForecastTheBlueHourIsStillNamed() async throws {
        let model = await LightHereConditions.model(.noForecast), now = LightHereConditions.morning
        let window = try #require(Fixture.light(model, at: now).window)
        #expect(window.kind == .blueMorning && window.overline == "Blue hour in" && plain(window.countdown) == "59 min")
    }

    /// The sunrise window chosen (the user's tap or the host's follow) and over at 8:30 AM is kept, as past: the window's name alone and how
    /// long ago it began in the kit's own form, its start, its day, its own score, its "golden until" and Why; while it is on it reads as
    /// before. Breaks if a chosen window is replaced, read as coming, or "now".
    @Test func aChosenWindowThatIsOverReadsAsPast() throws {
        let clock = MovingClock(Fixture.at(6)), model = Fixture.model(clock: clock, tomorrow: .held)
        try Fixture.choose(.goldenMorning, on: model)
        clock.now = Fixture.at(8.5)
        let light = Fixture.light(model, at: clock.now)
        let window = try #require(light.window)
        #expect(window.kind == .goldenMorning && !window.inProgress && window.overline == "Sunrise" && plain(window.countdown) == "1 h 4 min ago")
        #expect(window.dayLine == "today, Mon, Oct 12" && plain(window.start) == "7:25 AM" && window.barNow == clock.now)
        #expect(light.shown?.value == 53 && light.whyScore == 53 && plain(light.lightEnds ?? "") == "golden until 8:01 AM")
        clock.now = Fixture.at(7.75)
        let on = try #require(Fixture.light(model, at: clock.now).window)
        #expect(on.inProgress && on.overline == "Sunrise ends in" && plain(on.countdown).hasSuffix(" min"), "while it is on: \(on.overline) \(on.countdown)")
    }

    /// A later selected day is unchanged: Tuesday selected at 10:00 PM counts to Tuesday's sunrise with the headline's own score, its
    /// "golden until" and its terrain line, and Why. Breaks if the new rule reaches a day that is not today.
    @Test func aLaterSelectedDayCountsToItsOwnHeadlineWindow() throws {
        let clock = MovingClock(Fixture.at(22)), tomorrow = ConditionsFixtures.today.adding(days: 1)
        let model = Fixture.model(clock: clock, tomorrow: .held, selected: tomorrow)
        let light = Fixture.light(model, at: clock.now)
        let window = try #require(light.window)
        #expect(window.kind == model.headline?.kind && plain(window.countdown) == "9 h 27 min" && window.dayLine == "tomorrow, Tue, Oct 13")
        #expect(light.whyScore == light.headline?.value && light.lightEnds != nil && window.barNow == nil)
    }

    /// The compact chip is the window's own score: Tuesday's at 10:00 PM, not today's 53. Breaks if the chip draws the headline.
    @Test func theCompactChipCarriesTheWindowsOwnScore() throws {
        let clock = MovingClock(Fixture.at(22)), model = Fixture.model(clock: clock, tomorrow: .held)
        let light = Fixture.light(model, at: clock.now)
        let chip = try #require(LightHereView(light, place: "Mesa Arch", form: .compact).chip)
        #expect(chip.score == light.shown?.value && chip.score != 53 && chip.score != nil)
    }

    /// A whole day in ten-minute steps, once with nothing chosen and once with a window chosen, with Tuesday held and not held: a countdown is
    /// "now" only within a minute of a window's start (or end, while it is on), never negative, never "in" before a window that is over, and
    /// with nothing chosen the module never names a window that has ended. Breaks if any instant of the day reads a window that is over as
    /// coming.
    @Test func noInstantOfTheDayCountsToAWindowThatIsOver() throws {
        for tomorrow in [Fixture.Tomorrow.held, .notHeld] {
            for chosen in [false, true] {
                let clock = MovingClock(Fixture.at(6)), model = Fixture.model(clock: clock, tomorrow: tomorrow)
                if chosen { try Fixture.choose(.goldenMorning, on: model) }
                for step in 0..<144 {
                    let now = Fixture.at(Double(step) / 6)
                    clock.now = now
                    let light = Fixture.light(model, at: now), label = "\(chosen ? "chosen" : "nothing chosen"), Tuesday \(tomorrow), \(step * 10) min after midnight"
                    guard let window = light.window else { continue }
                    let count = plain(window.countdown), boundary = window.inProgress ? window.span.end : window.span.start
                    let over = window.span.end <= now
                    #expect(!count.contains("-") && !count.contains("−"), "never negative: \(count), \(label)")
                    #expect(count != "now" || abs(boundary.timeIntervalSince(now)) < 60, "'now' only at a boundary: \(label)")
                    let comingIn = window.overline.hasSuffix(" in") && !window.overline.hasSuffix(" ends in")
                    #expect(!comingIn || (!over && !window.inProgress), "'in' only before a window: \(window.overline), \(label)")
                    #expect(!window.overline.hasSuffix("ends in") || window.inProgress, "'ends in' only while it is on: \(label)")
                    #expect(window.inProgress == (window.span.start <= now && now < window.span.end), "\(label)")
                    if chosen && over {
                        #expect(window.overline == "Sunrise" && count.hasSuffix(" ago"), "a chosen window that is over is past: \(window.overline) \(count), \(label)")
                    } else {
                        #expect(!over && !count.hasSuffix(" ago"), "the module is about a window not over: \(label)")
                    }
                }
            }
        }
    }
}
