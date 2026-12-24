import Foundation
import IterFeatures
import IterModel
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The kit's and the voice core's times carry no-break spaces ("7:24 AM"); a test reads them as plain spaces.
private func plainText(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}

private let english = Locale(identifier: "en_US")

/// Siri's light answer (WP9 row 7): module 3's derivation, spoken. On the sample's Mesa Arch at its clock (Mon, Dec 7, 2026, 6:20 PM MST,
/// `PanelFixture`) and on the conditions fixture in each state (`LightHereConditions`, Mon, Oct 12, 2026). One suite, run alone with
/// `--filter 'IterScreensTests\.TripAILightAnswerTests'`. Each test names its breakage.
@MainActor
@Suite struct TripAILightAnswerTests {
    func context(_ now: Date, zone: TimeZone = ConditionsFixtures.zone) -> VoiceContext {
        VoiceContext(now: now, zone: zone, locale: english, unit: .miles)
    }

    func sample() async throws -> (conditions: ConditionsModel, now: Date) {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        return (f.models.conditionsModel(for: try #require(f.find.card?.place)), f.models.now)
    }

    /// The fixture in `state`, its derivation and its sentence for "Here".
    func fixture(_ state: LightHereConditions.Case, at now: Date = LightHereConditions.morning) async -> (light: NextLightValues, sentence: String) {
        let conditions = await LightHereConditions.model(state, at: now)
        return (LightAnswer.values(conditions: conditions, context: context(now), isSample: false),
                plainText(LightAnswer.sentence(conditions: conditions, place: nil, context: context(now))))
    }

    // MARK: The sample

    /// The three figures `lightHereUsesModule3sDerivation` pins (7:24 AM, 58, 13 h 04 min), spoken: "At Mesa Arch, sunrise is tomorrow from
    /// 7:24 AM until 8:05 AM, in 13 hours 4 minutes. Score 58, Good, high confidence." then the foot. Breaks if a figure differs from the
    /// card's, or the sentence takes a figure from anywhere but the derivation.
    @Test func theSampleSpeaksModule3sFigures() async throws {
        let sample = try await sample(), ctx = context(sample.now)
        let sentence = plainText(LightAnswer.sentence(conditions: sample.conditions, place: "Mesa Arch", context: ctx, isSample: true))
        #expect(sentence.hasPrefix("At Mesa Arch, sunrise is tomorrow from 7:24 AM until 8:05 AM, in 13 hours 4 minutes. Score 58, Good, high confidence."),
                "\(sentence)")
        let light = LightAnswer.values(conditions: sample.conditions, context: ctx, isSample: true)
        let window = try #require(light.window)
        #expect(plainText(window.start) == "7:24 AM" && plainText(window.countdown) == "13 h 04 min" && light.headline?.value == 58, "the card's")
        let fact = try #require(light.forecast)
        let age = LightAnswer.age(of: LightAnswer.ageInstant(fact), now: light.now, zone: light.zone, context: ctx)
        #expect(sentence.hasSuffix(" From \(fact.displayName), \(plainText(age))."), "the foot's source and age, last: \(sentence)")
    }

    /// The foot's age counts from the instant the card's source line counts from: the sample's source line ends with the age of
    /// `ageInstant` (REVIEW-TC10A N13). Breaks if the answer counts from another instant than the card.
    @Test func theFootsAgeCountsFromTheCardsInstant() async throws {
        let sample = try await sample(), ctx = context(sample.now)
        let light = LightAnswer.values(conditions: sample.conditions, context: ctx, isSample: true)
        let fact = try #require(light.forecast)
        let line = PlaceText.sourceLine(fact, now: light.now, zone: light.zone, locale: english)
        let shown = DataText.sourceAge(of: LightAnswer.ageInstant(fact), now: light.now, in: light.zone, locale: english)
        #expect(!fact.isStale && line.hasSuffix(shown), "\(line)")
    }

    /// The day word is the card's, per window kind (REVIEW-TC10A S2): with the window's `day` and `isNight` as the derivation sets them,
    /// today is "tonight" for a night and "today" otherwise, tomorrow "tomorrow", a later day the date the card shows ("Thu, Oct 15"),
    /// said in full. Each kind is checked against the card's own line, `TimeText.dayAndDate` of the same two fields. Breaks if the
    /// sentence names the day by a rule of its own.
    @Test(arguments: LightWindowKind.allCases)
    func theDayWordIsTheCardsDayWord(kind: LightWindowKind) async throws {
        let light = await fixture(.ahead).light, ctx = context(light.now)
        var window = try #require(light.window)
        for offset in [-3, -1, 0, 1, 2, 3, 7] {
            window.kind = kind
            window.day = light.today.adding(days: offset)
            window.isNight = kind == .night   // as `NextLightValues.init` sets it, beside the day line it makes
            let start = window.day.start(in: light.zone).addingTimeInterval(20 * 3600)
            window.span = TimeSpan(start: start, end: start.addingTimeInterval(3600))
            window.inProgress = false
            var values = light
            values.window = window
            let sentence = plainText(LightAnswer.sentence(values, place: nil, context: ctx))
            let card = plainText(TimeText.dayAndDate(window.day, today: light.today, isNight: window.isNight, locale: english))
            let said: String
            switch offset {
            case -1: said = "yesterday"
            case 0: said = kind == .night ? "tonight" : "today"
            case 1: said = "tomorrow"
            default: said = "on " + VoiceText.longDay(window.day, ctx)
            }
            let verb = window.span.end <= light.now ? "was" : "is"
            #expect(sentence.contains(" \(verb) \(said) from "), "\(kind) \(offset): \(sentence)")
            if (-1...1).contains(offset) {
                #expect(card.hasPrefix(said + ","), "the card's word: \(card)")
            } else {
                #expect(said.dropFirst(3).hasPrefix(card.prefix(3)), "the card's day: \(card)")
            }
        }
    }

    /// The public entry is the derivation's sentence: built with the one initialiser at the request's clock and locale. Breaks if the
    /// entry grows a reading of its own.
    @Test func theEntryIsTheDerivationSpoken() async throws {
        let sample = try await sample(), ctx = context(sample.now)
        let light = NextLightValues(conditions: sample.conditions, now: ctx.now, locale: ctx.locale, isNarrow: false, isSample: true)
        #expect(LightAnswer.values(conditions: sample.conditions, context: ctx, isSample: true) == light)
        #expect(LightAnswer.sentence(conditions: sample.conditions, place: "Mesa Arch", context: ctx, isSample: true)
                == LightAnswer.sentence(light, place: "Mesa Arch", context: ctx))
    }

    /// The sentence moves when, and only when, the derivation does: two equal values speak alike, and each field it reads, changed alone,
    /// changes it (the window's start and end, the clock, the score, the foot, the past day, loading). Breaks if a figure is read from
    /// anywhere else, or a field the card shows is ignored.
    @Test func theSentenceFollowsTheDerivationOnly() async throws {
        let sample = try await sample(), ctx = context(sample.now)
        let light = LightAnswer.values(conditions: sample.conditions, context: ctx, isSample: true)
        let again = LightAnswer.values(conditions: sample.conditions, context: ctx, isSample: true)
        #expect(light == again && LightAnswer.sentence(light, place: nil, context: ctx) == LightAnswer.sentence(again, place: nil, context: ctx))
        let base = LightAnswer.sentence(light, place: nil, context: ctx)
        var changed: [String: NextLightValues] = [:]
        var v = light; v.window?.span = TimeSpan(start: light.window!.span.start.addingTimeInterval(60), end: light.window!.span.end); changed["start"] = v
        v = light; v.window?.span = TimeSpan(start: light.window!.span.start, end: light.window!.span.end.addingTimeInterval(60)); changed["end"] = v
        v = light; v.now = light.now.addingTimeInterval(120); changed["clock"] = v
        v = light; v.headline = nil; v.score = nil; changed["score"] = v
        v = light; v.foot = .stale(asOf: "6:29 AM"); changed["foot"] = v
        v = light; v.isPastDay = true; changed["past day"] = v
        v = light; v.isLoading = true; changed["loading"] = v
        for (field, value) in changed { #expect(LightAnswer.sentence(value, place: nil, context: ctx) != base, "\(field)") }
    }

    // MARK: Every state

    /// A window ahead, today: its times and the countdown module 3 shows, in its spoken form. Breaks if the countdown counts other
    /// seconds than the card's.
    @Test func aWindowAhead() async throws {
        let (light, sentence) = await fixture(.ahead)
        let window = try #require(light.window)
        #expect(!window.inProgress && sentence.hasPrefix("Here, ") && sentence.contains(" is today from "), "\(sentence)")
        let seconds = LightAnswer.countdownSeconds(window, light)
        #expect(TimeText.countdownNumber(seconds, locale: english) == window.countdown, "module 3's countdown")
        let count = try #require(LightAnswer.countdown(seconds))
        #expect(sentence.contains(", in \(count)."))
    }

    /// Under way: "is on now until …, … left", counting to the end as module 3 does. Breaks if it counts to the start.
    @Test func aWindowUnderWay() async throws {
        let inside = try await LightHereConditions.insideSunrise()
        let (light, sentence) = await fixture(.inWindow, at: inside)
        let window = try #require(light.window)
        #expect(window.inProgress && sentence.contains(" is on now until ") && sentence.contains(" left."), "\(sentence)")
        #expect(TimeText.countdownNumber(LightAnswer.countdownSeconds(window, light), locale: english) == window.countdown)
    }

    /// A window that is over: the one state in which module 3 still speaks of a window that has ended is the user's own choice, kept (at
    /// 9 PM the card reads "Sunrise 13 h 34 min ago"), so the sentence says it was, with no countdown. Breaks if a past window is counted
    /// down to. Set up by choosing the window, as `CostsLightHereNextWindowTests` does; with nothing chosen the card moves on
    /// (`nothingChosenAfterTheWindowSpeaksTomorrowsSunrise`).
    @Test func noWindowLeftToday() async throws {
        let (light, ctx) = try nextWindow(at: 21, chosen: true)
        let sentence = plainText(LightAnswer.sentence(light, place: nil, context: ctx))
        let window = try #require(light.window)
        #expect(window.span.end <= light.now, "the fixture's 9 PM: module 3's window is the day's sunrise, over")
        #expect(sentence.contains(" was today from ") && !sentence.contains(" left") && !sentence.contains(", in "), "\(sentence)")
    }

    /// Nothing chosen at 9 PM: the sunrise window of today is over, so module 3 is about the week's next window, tomorrow's sunrise, and so
    /// is the answer, with tomorrow's own score (the fixture holds tomorrow's answer). The window and the countdown are read from the
    /// same derivation as the card's. Breaks if Siri names a window that is over, or counts to anything but the card's start.
    @Test func nothingChosenAfterTheWindowSpeaksTomorrowsSunrise() throws {
        let (light, ctx) = try nextWindow(at: 21)
        let window = try #require(light.window), shown = try #require(light.shown)
        #expect(!window.inProgress && window.span.start > light.now && window.day == light.today.adding(days: 1), "the card's window is tomorrow's")
        let seconds = LightAnswer.countdownSeconds(window, light)
        #expect(TimeText.countdownNumber(seconds, locale: english) == window.countdown, "the card's countdown")
        let count = try #require(LightAnswer.countdown(seconds))
        let sentence = plainText(LightAnswer.sentence(light, place: nil, context: ctx))
        let first = "Here, sunrise is tomorrow from \(plainText(window.start)) until "
        #expect(sentence.hasPrefix(first) && sentence.contains(", in \(count). Score \(shown.value), "), "\(sentence)")
        #expect(sentence == "Here, sunrise is tomorrow from 7:26 AM until 8:02 AM, in 10 hours 27 minutes. Score 55, Fair, high confidence. From NOAA HRRR and GFS, just now.",
                "the whole sentence as compiled: \(sentence)")
    }

    /// Offline: module 3 has no look of its own for it (its foot is the source line with its age), so the answer is the window's sentence
    /// and that foot. Breaks if offline drops the window or the foot.
    @Test func offline() async throws {
        let (light, sentence) = await fixture(.offline)
        #expect(sentence == "Here, sunrise is today from 7:25 AM until 8:01 AM, in 1 hour 26 minutes. Score 53, Fair, high confidence. "
                + "From NOAA HRRR and GFS, just now.", "\(sentence)")
        // The foot is the card's own source line, "NOAA HRRR and GFS · run 5:00 AM · just now", its name and its age.
        let fact = try #require(light.forecast)
        let parts = plainText(PlaceText.sourceLine(fact, now: light.now, zone: light.zone, locale: english)).components(separatedBy: " · ")
        let name = try #require(parts.first), age = try #require(parts.last)
        #expect(parts.count == 3 && sentence.hasSuffix("From \(name), \(age)."), "the card's line: \(parts)")
    }

    /// No window at all, built as it really happens: a place far north at 9 PM in October with nothing chosen, where the day's last window
    /// is over and the week holds no next one. Module 3's card draws nothing there (`NextLightModule.body` draws a window or nothing), so
    /// the answer makes no claim about the sun or about a day ("today" is not said), only that there is no window to tell of. Breaks if
    /// the answer says the sun is out for the day, names a window that is over, or is empty.
    @Test func noWindowAtAll() throws {
        var polar = ConditionsFixtures.place
        polar.coordinate = Coordinate(latitude: 85, longitude: -110)
        let clock = MovingClock(NextWindowConditions.at(21)), model = NextWindowConditions.model(clock: clock, tomorrow: .held, place: polar)
        #expect(model.selectedWindow == nil && model.week.flatMap(\.cells).first { $0.isNext } == nil, "nothing chosen and no next window in the week")
        let light = NextWindowConditions.light(model, at: clock.now)
        #expect(light.window == nil && !light.isLoading && !light.isPastDay, "the card has nothing to draw")
        let sentence = LightAnswer.sentence(light, place: nil, context: context(clock.now))
        #expect(sentence == "Here, there is no light window to tell of.", "\(sentence)")
        #expect(!sentence.contains("today") && !sentence.contains("sunrise"))
    }

    /// Still loading: nothing but that, as the card's placeholders show nothing. Breaks if a figure or "No forecast" is said while loading.
    @Test func stillLoading() async {
        let (light, sentence) = await fixture(.loading)
        #expect(light.isLoading && sentence == "Here, the light forecast is still loading.")
    }

    /// A day that has passed: module 3's own words. Breaks if the sentence words it itself or adds figures.
    @Test func aPastDay() async {
        let (light, sentence) = await fixture(.pastDay)
        #expect(light.isPastDay && sentence == "Here, this day has passed.")
    }

    /// Stale data: how old, in the foot's words, the time said as Siri says every time: on a device on Pacific time, "Stale, as of …
    /// Mountain Time", never the card's "MDT"; after a sentence that has ended. Breaks if a stale forecast is spoken as fresh or its time
    /// is read from the card's text.
    @Test func staleData() async {
        let conditions = await LightHereConditions.model(.stale), now = LightHereConditions.morning
        let pacific = context(now, zone: TimeZone(identifier: "America/Los_Angeles")!)
        let sentence = plainText(LightAnswer.sentence(conditions: conditions, place: nil, context: pacific))
        // The fixture's forecast is stale and its headline is not, so the foot is the source line's stale form (the card's "NOAA HRRR and GFS · Stale,
        // as of 6:00 AM"): the one form, whole, with the zone named once.
        #expect(sentence == "Here, sunrise is today from 7:25 AM until 8:01 AM Mountain Time, in 1 hour 26 minutes. Score 53, Fair, high confidence. "
                + "From NOAA HRRR and GFS, stale, as of 6:00 AM Mountain Time.", "\(sentence)")
        #expect(!sentence.contains("MDT"))
    }

    /// A stale score says its foot as the card words it: the foot is "Stale, as of <time>", the time said as Siri says every time, from the
    /// instant the derivation's foot is made from (`conditions.generatedAt`), and nothing else after it. The stale fixture's forecast is
    /// stale but its headline is not, so `staleData` reaches the "From …, stale, as of …" form; this sets the foot by hand, as the card's
    /// initialiser would for a stale score. Breaks if the `.stale` foot is dropped or worded apart from the card.
    @Test func aStaleScoreSaysItsFootAsTheCardWordsIt() async throws {
        let conditions = await LightHereConditions.model(.stale), ctx = context(LightHereConditions.morning)
        var light = LightAnswer.values(conditions: conditions, context: ctx, isSample: false)
        let generated = try #require(conditions.generatedAt)
        light.foot = .stale(asOf: TimeText.time(generated, in: light.zone, locale: english))
        let sentence = plainText(LightAnswer.sentence(light, place: nil, context: ctx, staleSince: generated))
        let said = plainText(VoiceText.clock(generated, zone: light.zone, on: light.today, ctx))
        #expect(sentence.hasSuffix(". Stale, as of \(said)."), "\(sentence)")
        #expect(!sentence.contains("From "), "\(sentence)")
    }

    /// A window names its zone once, after its end: on a device on Pacific time the sample says "from 7:24 AM until 8:05 AM Mountain
    /// Time". Breaks if the zone is said after both times.
    @Test func aWindowNamesItsZoneOnce() async throws {
        let sample = try await sample()
        let pacific = context(sample.now, zone: TimeZone(identifier: "America/Los_Angeles")!)
        let sentence = plainText(LightAnswer.sentence(conditions: sample.conditions, place: "Mesa Arch", context: pacific, isSample: true))
        #expect(sentence.hasPrefix("At Mesa Arch, sunrise is tomorrow from 7:24 AM until 8:05 AM Mountain Time, in 13 hours 4 minutes."),
                "\(sentence)")
    }

    /// No score: the window still told (it is computed on the device), then "No forecast", as the card shows. Breaks if
    /// the window goes with the score or a score is spoken.
    @Test func noScore() async {
        let (light, sentence) = await fixture(.noForecast)
        #expect(light.score == nil && sentence.contains(" is today from ") && sentence.contains("No forecast") && !sentence.contains("Score"),
                "\(sentence)")
    }

    /// A live quick forecast says so, in the card's words, in the score and in the foot: the foot is the card's `PlaceText.quickFoot` for a
    /// live run, "Quick forecast from <source>", spoken. Breaks if a quick score is spoken as final, or the foot is worded apart from the card.
    @Test func aLiveQuickForecast() async throws {
        let conditions = await LightHereConditions.model(.quick), ctx = context(LightHereConditions.morning)
        let light = LightAnswer.values(conditions: conditions, context: ctx, isSample: false)
        let fact = try #require(light.forecast)
        let foot = PlaceText.quickFoot(sourceName: fact.sourceName, isSample: false, locale: english)
        #expect(light.foot == .quick(foot), "the card's foot")
        let sentence = plainText(LightAnswer.sentence(light, place: nil, context: ctx))
        #expect(sentence.contains(", quick forecast.") && sentence.hasSuffix(" \(plainText(foot))."), "\(sentence)")
        #expect(plainText(foot) == "Quick forecast from MET Norway Locationforecast", "the fixture's source")
    }

    /// A sample run's quick forecast: the card's foot there is `PlaceText.quickFoot(isSample: true)` on the sample's own source name,
    /// "Quick forecast · Sample data", and Siri says the dot as a comma. The sample run's source is read from the real sample, and only
    /// its foot is set (no built fixture holds a quick score in a sample run). Breaks if the dot is spoken or the sample's name is dropped.
    @Test func aSampleRunsQuickForecast() async throws {
        let sample = try await sample(), ctx = context(sample.now)
        var light = LightAnswer.values(conditions: sample.conditions, context: ctx, isSample: true)
        let fact = try #require(light.forecast)
        #expect(fact.sourceName == "Sample data", "the sample run's source")
        light.foot = .quick(PlaceText.quickFoot(sourceName: fact.sourceName, isSample: true, locale: english))
        let sentence = plainText(LightAnswer.sentence(light, place: "Mesa Arch", context: ctx))
        #expect(sentence.hasSuffix(" Quick forecast, Sample data.") && !sentence.contains("·"), "\(sentence)")
    }

    // MARK: The score is the card's

    /// Module 3 on the next-window fixture (Mesa Arch, Mon Oct 12; `NextWindowConditions`): the derivation at `hours` after that
    /// Monday's midnight, the sunrise window chosen first when `chosen`.
    func nextWindow(at hours: Double, chosen: Bool = false, tomorrow: NextWindowConditions.Tomorrow = .held) throws -> (light: NextLightValues, context: VoiceContext) {
        let clock = MovingClock(NextWindowConditions.at(chosen ? min(6, hours) : hours)), model = NextWindowConditions.model(clock: clock, tomorrow: tomorrow)
        if chosen { try NextWindowConditions.choose(.goldenMorning, on: model) }
        clock.now = NextWindowConditions.at(hours)
        return (NextWindowConditions.light(model, at: clock.now), context(clock.now))
    }

    /// The score Siri says is the score of the window the card is about (`NextLightValues.shown`): at 8:30 AM with nothing chosen the card
    /// is about tomorrow's sunrise and shows its own 55, not today's headline 53. Breaks if Siri speaks the headline beside another day's window.
    @Test func theScoreIsTheWindowsOwn() throws {
        let (light, ctx) = try nextWindow(at: 8.5)
        let shown = try #require(light.shown), headline = try #require(light.headline), window = try #require(light.window)
        #expect(shown.value != headline.value && window.day == light.today.adding(days: 1), "the card is about tomorrow, with its own score")
        #expect(light.score?.line.hasPrefix("\(shown.value) ") == true, "the card's score line")
        let sentence = plainText(LightAnswer.sentence(light, place: nil, context: ctx))
        let said = NumberText.score(shown.value, locale: english)
        #expect(sentence.contains(". Score \(said), ") && !sentence.contains("Score \(NumberText.score(headline.value, locale: english))"), "\(sentence)")
    }

    /// Every hour of the day, with nothing chosen and with the sunrise chosen, tomorrow held and not held: where the card shows a score
    /// Siri says that one, where it is still waiting for one Siri says no score and not "No forecast". Breaks at any hour where the answer's
    /// score is not the card's.
    @Test func theScoreIsTheCardsAtEveryHour() throws {
        for chosen in [false, true] {
            for tomorrow in [NextWindowConditions.Tomorrow.held, .notHeld, .noForecast] {
                for hour in 0..<24 {
                    let (light, ctx) = try nextWindow(at: Double(hour) + 0.5, chosen: chosen, tomorrow: tomorrow)
                    let sentence = plainText(LightAnswer.sentence(light, place: nil, context: ctx))
                    let label = "\(chosen ? "chosen" : "nothing chosen"), tomorrow \(tomorrow), \(hour):30: \(sentence)"
                    if let shown = light.shown, light.score != nil {
                        #expect(sentence.contains(". Score \(NumberText.score(shown.value, locale: english)), ") && !sentence.contains("No forecast"), "\(label)")
                    } else if light.scoreIsWaiting {
                        #expect(!sentence.contains("Score") && !sentence.contains("No forecast"), "waiting: \(label)")
                    } else {
                        #expect(!sentence.contains("Score ") && sentence.contains("No forecast"), "no score: \(label)")
                    }
                }
            }
        }
    }

    /// Tomorrow's answer not held (10 PM, nothing chosen): the card's countdown stands and its score slot says nothing while it waits, so
    /// the sentence names the window and says no score and no "No forecast". Breaks if a score still to come is said as none.
    @Test func aScoreStillLoadingSaysNothing() throws {
        let (light, ctx) = try nextWindow(at: 22, tomorrow: .notHeld)
        #expect(light.scoreIsWaiting && light.shown == nil && light.score == nil)
        let sentence = plainText(LightAnswer.sentence(light, place: nil, context: ctx))
        #expect(!sentence.contains("Score") && !sentence.contains("No forecast") && sentence.hasPrefix("Here, sunrise is tomorrow from 7:26 AM until 8:02 AM, in 9 hours 27 minutes."),
                "\(sentence)")
    }

    /// Tomorrow's answer held with no forecast (10 PM, nothing chosen): the card says "No forecast" and so does the sentence. Breaks if a
    /// finished empty answer is not said.
    @Test func noScoreAndNotWaitingSaysNoForecast() throws {
        let (light, ctx) = try nextWindow(at: 22, tomorrow: .noForecast)
        #expect(!light.scoreIsWaiting && light.shown == nil && light.score == nil)
        let sentence = plainText(LightAnswer.sentence(light, place: nil, context: ctx))
        #expect(sentence.contains(", in 9 hours 27 minutes. No forecast.") && !sentence.contains("Score"), "\(sentence)")
    }

    // MARK: Figures

    /// The countdown in the card's minutes, nil where the card says "now" or counts days. Breaks if a rounding or a bound moves.
    @Test func theCountdownIsTheCardsMinutes() {
        #expect(LightAnswer.countdown(59) == nil && LightAnswer.countdown(48 * 3600) == nil)
        #expect(LightAnswer.countdown(784 * 60) == "13 hours 4 minutes" && LightAnswer.countdown(90) == "2 minutes")
    }

    /// The foot's age in the foot's units and roundings: the time `DataText.sourceAge` shows ("119 min ago", "5 h ago") is the time said,
    /// in the house's spoken form ("1 hour 59 minutes ago", "5 hours ago"). Breaks if a rounding or a threshold differs from the foot's.
    @Test func theAgeIsTheFootsAge() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), zone = ConditionsFixtures.zone, ctx = context(now)
        func age(_ at: Date) -> String { LightAnswer.age(of: at, now: now, zone: zone, context: ctx) }
        #expect(age(now.addingTimeInterval(-59)) == "just now")
        let old = now.addingTimeInterval(-50 * 3600)
        #expect(age(old) == VoiceText.longDay(LocalDay(old, in: zone), ctx), "from two days, the date the card shows")
        let spans: [Double] = [60.0, 31 * 60 + 59, 119 * 60 + 59, 2 * 3600, 5.5 * 3600, 47.9 * 3600]
        for seconds in spans {
            let at = now.addingTimeInterval(-seconds)
            let shown = plainText(DataText.sourceAge(of: at, now: now, in: ConditionsFixtures.zone, locale: english))
            let number = Int(shown.prefix { $0.isNumber }) ?? -1
            let minutes = shown.hasSuffix(" min ago") ? number : shown.hasSuffix(" h ago") ? number * 60 : -1
            #expect(minutes >= 0 && age(at) == "\(CostsWords.spokenDuration(minutes: minutes)) ago", "\(seconds): \(shown)")
        }
    }

    // MARK: Copies of the card's figures, cross-checked against the card (REVIEW-11 C3)

    /// The countdown's minutes are the card's: the card's own text for a countdown (`TimeText.countdownNumber`, "13 h 04 min") is read
    /// back to minutes and said by the cost core's spoken duration; under a minute the card says "now" and the answer has no countdown.
    /// Breaks if a rounding or a bound of the answer's copy moves from the card's.
    @Test func theCountdownMinutesAreTheCardsMinutes() {
        let inputs: [Double] = [59, 60, 89, 90, 7_194, 7_200, 19_829, 47_069, 47_070, 172_740]
        for seconds in inputs {
            let card = plainText(TimeText.countdownNumber(seconds, locale: english))
            if card == "now" {
                #expect(LightAnswer.countdown(seconds) == nil, "the card says now at \(seconds) s")
                continue
            }
            let parts = card.split(separator: " ").map(String.init)
            var minutes = 0
            for (index, part) in parts.enumerated() where index % 2 == 0 {
                guard let number = Int(part), index + 1 < parts.count else { continue }
                minutes += number * (parts[index + 1] == "h" ? 60 : 1)
            }
            #expect(LightAnswer.countdown(seconds) == CostsWords.spokenDuration(minutes: minutes), "\(seconds) s: the card reads \(card)")
        }
    }

    /// The source line's age counts from the instant the answer uses, for every fact the fixtures hold, an observation's included: the
    /// card's own line ends with the age of `ageInstant` (or, stale, with its "Stale, as of" time), whichever basis the fact has. The
    /// facts include a forecast basis, an observation basis and a stale fact, so none passes by not being there.
    @Test func theFootsAgeInstantIsTheCardsForEveryFact() async {
        var bases = Set<String>(), stale = 0, checked = 0
        for state in [LightHereConditions.Case.ahead, .stale] {
            let conditions = await LightHereConditions.model(state), now = LightHereConditions.morning
            for fact in conditions.freshness {
                let line = plainText(PlaceText.sourceLine(fact, now: now, zone: ConditionsFixtures.zone, locale: english))
                let at = LightAnswer.ageInstant(fact)
                let expected = fact.isStale
                    ? DataText.staleText(asOf: at, now: now, in: ConditionsFixtures.zone, locale: english)
                    : DataText.sourceAge(of: at, now: now, in: ConditionsFixtures.zone, locale: english)
                #expect(line.hasSuffix(plainText(expected)), "\(fact.subject): \(line)")
                bases.insert("\(fact.ageBasis)")
                stale += fact.isStale ? 1 : 0
                checked += 1
            }
        }
        #expect(checked >= 3 && bases.count >= 2 && stale >= 1, "\(checked) facts, bases \(bases), \(stale) stale")
    }

    /// A stale time names its day as the card does: "Stale, as of 8:24 AM yesterday" (the card's own day word), the time as the card shows
    /// it; a day further back is said in full where the card draws its abbreviated date. Four inputs against `DataText.staleText`.
    @Test func aStaleTimeNamesItsDayAsTheCardDoes() async throws {
        let conditions = await LightHereConditions.model(.stale), now = LightHereConditions.morning, ctx = context(now)
        var light = LightAnswer.values(conditions: conditions, context: ctx, isSample: false)
        light.foot = .stale(asOf: "")
        let zone = ConditionsFixtures.zone
        let cases: [(Double, String)] = [(3_600, ""), (77_760, " yesterday"), (129_600, "DATE"), (259_200, "DATE")]
        for (back, word) in cases {
            let at = now.addingTimeInterval(-back)
            let card = plainText(DataText.staleText(asOf: at, now: now, in: zone, locale: english))
            let siri = plainText(LightAnswer.stale(since: at, light, ctx))
            if word == "DATE" {
                let day = LocalDay(at, in: zone)
                #expect(siri.hasSuffix(VoiceText.longDay(day, ctx)) && siri.hasPrefix("Stale, as of "), "\(siri) against the card's \(card)")
                #expect(card.hasSuffix(plainText(TimeText.dayWord(day, today: light.today, locale: english))), "the card: \(card)")
            } else {
                #expect(siri == card && siri.hasSuffix(word), "\(siri) against the card's \(card)")
            }
        }
    }

    // MARK: The snippet

    /// The snippet is Light here's compact form from the same derivation, pixel for pixel. Breaks if it draws another form or other values.
    @Test func theSnippetIsLightHere() async throws {
        let sample = try await sample(), ctx = context(sample.now)
        let light = LightAnswer.values(conditions: sample.conditions, context: ctx, isSample: true)
        try await CostsSnapshot.assertIdentical(LightAnswerSnippet(conditions: sample.conditions, place: "Mesa Arch", context: ctx, isSample: true),
                                                LightHereView(light, place: "Mesa Arch", form: .compact).environment(\.locale, ctx.locale))
    }
}
