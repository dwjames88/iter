import Foundation
import IterFeatures
import IterModel
import IterUI

/// Siri's light answer (WP9 row 7, "What's the light like in Iter"): the place card's module 3, spoken. Every figure is a field of
/// `NextLightValues`, built with the one initialiser module 3 and Light here use (G10); nothing about the light is worked out here. Each
/// state says what module 3 shows for it and nothing it does not: a window ahead or under way with its times and countdown, a window
/// that is over, no window, still loading, a past day; then the score and its confidence words, or "No forecast" and the
/// reason; then the foot (the source and its age, the quick forecast's words, or "Stale, as of …"). Clock times, durations and day words
/// are spoken through the voice core (`VoiceText`, `CostsWords.spokenDuration`), as the other nine answers are. English, as every
/// spoken word list of ours is.
public enum LightAnswer {
    /// The spoken answer for the light at `place` ("Here" when nil, his location) from `conditions` at `context.now`. `isSample`: a sample
    /// run, whose quick foot names the sample data (module 3's own switch).
    @MainActor
    public static func sentence(conditions: ConditionsModel, place: String?, context: VoiceContext, isSample: Bool = false) -> String {
        sentence(values(conditions: conditions, context: context, isSample: isSample), place: place, context: context,
                 staleSince: conditions.generatedAt)
    }

    /// Module 3's derivation for Siri: the same initialiser, at the request's clock and locale, the wide card's labels.
    @MainActor
    static func values(conditions: ConditionsModel, context: VoiceContext, isSample: Bool) -> NextLightValues {
        NextLightValues(conditions: conditions, now: context.now, locale: context.locale, isNarrow: false, isSample: isSample)
    }

    /// The sentence from the derivation alone: a function of `light`, `place` and the context, so it changes when, and only when, one of
    /// them does. `staleSince` is the instant module 3's stale foot is worded from (`conditions.generatedAt`, the field the derivation
    /// reads for `Foot.stale`), so Siri says that time as it says every other; nil, the foot's clock (`light.now`), as the derivation.
    static func sentence(_ light: NextLightValues, place: String?, context: VoiceContext, staleSince: Date? = nil) -> String {
        let lead = sentenceCase(VoiceText.atPlace(place), context)
        if light.isPastDay { return VoiceText.sentences(["\(lead), \(lowerFirst(light.pastDayTitle, context))"]) }
        if light.isLoading { return VoiceText.sentences(["\(lead), the light forecast is still loading"]) }
        // No window: module 3's card draws nothing here (the day's light timeline holds none, or the week's next window is not known),
        // so no claim is made about the sun or about a day, only that there is no window to tell of.
        guard let window = light.window else { return VoiceText.sentences(["\(lead), there is no light window to tell of"]) }
        return VoiceText.sentences([windowPart(window, light, lead: lead, context: context), scorePart(light, context: context),
                                    footPart(light, context: context, staleSince: staleSince)])
    }

    // MARK: Parts

    /// "At Mesa Arch, sunrise is tomorrow from 7:24 AM until 8:05 AM, in 13 hours 4 minutes"; under way, "Here, sunrise is on now until
    /// 8:05 AM, 22 minutes left"; over, "Here, sunrise was today from 7:16 AM until 7:58 AM". The times are the window's, as module 3's
    /// light bar says them; the countdown is the one module 3 shows (`countdownSeconds`), left out where the card shows days.
    static func windowPart(_ window: NextLightValues.Window, _ light: NextLightValues, lead: String, context: VoiceContext) -> String {
        let name = LightText.name(window.kind).lowercased(with: context.locale)
        // The zone is named once, after the end: "from 7:24 AM until 8:05 AM Mountain Time". A time on another date than the day the
        // card names carries its weekday ("until 5:40 AM Tuesday" for a night).
        let start = VoiceText.clock(window.span.start, zone: light.zone, on: window.day, context, namesZone: false)
        let end = VoiceText.clock(window.span.end, zone: light.zone, on: window.day, context)
        let day = dayPhrase(window, today: light.today, context: context)
        if window.span.end <= light.now { return "\(lead), \(name) was \(day) from \(start) until \(end)" }
        let count = countdown(countdownSeconds(window, light))
        if window.inProgress { return "\(lead), \(name) is on now until \(end)" + (count.map { ", \($0) left" } ?? "") }
        return "\(lead), \(name) is \(day) from \(start) until \(end)" + (count.map { ", in \($0)" } ?? "")
    }

    /// "Score 58, Good, high confidence"; "Score 61, Good, quick forecast"; with no score "No forecast" and the reasons, as
    /// module 3 shows them; nothing while the score is still to come. The score is the one the card shows (`NextLightValues.shown`, the score
    /// of the window the card is about: the headline's, or the week's next window's own), and the words are the card's (`ScoreBand.word`, the
    /// score line's word after the dot, `StatusWord.noForecast`).
    static func scorePart(_ light: NextLightValues, context: VoiceContext) -> String? {
        guard let shown = light.shown, let score = light.score else {
            if light.scoreIsWaiting { return nil }
            return [StatusWord.noForecast.text(locale: context.locale), light.reasons].compactMap { $0 }.joined(separator: ". ")
        }
        return (["Score \(NumberText.score(shown.value, locale: context.locale))", score.band?.word(locale: context.locale),
                 score.word?.lowercased(with: context.locale)] as [String?]).compactMap { $0 }.joined(separator: ", ")
    }

    /// Module 3's foot, spoken: "From NOAA HRRR, 31 minutes ago" (its source line's name and age), the quick foot's words, or "Stale, as
    /// of 6:29 AM" (the card's words, the time said as Siri says every time); nothing when module 3 shows no foot.
    static func footPart(_ light: NextLightValues, context: VoiceContext, staleSince: Date? = nil) -> String? {
        switch light.foot {
        case .stale:
            return stale(since: staleSince ?? light.now, light, context)
        case .quick(let text):
            return plain(text).replacingOccurrences(of: " · ", with: ", ")
        case .source:
            guard let fact = light.forecast else { return nil }
            let at = ageInstant(fact)
            if fact.isStale { return "From \(fact.displayName), \(lowerFirst(stale(since: at, light, context), context))" }
            return "From \(fact.displayName), \(age(of: at, now: light.now, zone: light.zone, context: context))"
        }
    }

    // MARK: Figures read from the derivation

    /// The seconds module 3's countdown counts: to the window's end while it is on, else to its start (`NextLightValues.init`'s `seconds`).
    static func countdownSeconds(_ window: NextLightValues.Window, _ light: NextLightValues) -> TimeInterval {
        (window.inProgress ? window.span.end : window.span.start).timeIntervalSince(light.now)
    }

    /// The countdown as said, in the minutes the card rounds to (`TimeText.countdownNumber`): "13 hours 4 minutes"; nil under a minute
    /// ("now" on the card; the sentence then says "on now" or names the start) and from 48 hours, where the card counts in days.
    static func countdown(_ seconds: TimeInterval) -> String? {
        let minutes = Int((seconds / 60).rounded())
        guard seconds >= 60, minutes < 48 * 60 else { return nil }
        return CostsWords.spokenDuration(minutes: minutes)
    }

    /// The instant the source line's age counts from: the observation's for an observed figure, else the fetch's (`PlaceText.sourceLine`'s
    /// choice, pinned to it by `theFootsAgeCountsFromTheCardsInstant`).
    static func ageInstant(_ fact: FreshnessFact) -> Date {
        fact.ageBasis == .observed ? (fact.issuedAt ?? fact.fetchedAt) : fact.fetchedAt
    }

    /// The source line's age as said, in the units and roundings of `DataText.sourceAge`: "just now", "31 minutes ago" (whole minutes
    /// under two hours), "5 hours ago" (whole hours under two days); from two days the card shows the date, and so does this ("Saturday,
    /// December 5").
    static func age(of at: Date, now: Date, zone: TimeZone, context: VoiceContext) -> String {
        let s = max(0, now.timeIntervalSince(at))
        if s < 60 { return "just now" }
        if s < 2 * 3600 { return "\(CostsWords.spokenDuration(minutes: Int(s / 60))) ago" }
        if s < 48 * 3600 { return "\(CostsWords.spokenDuration(minutes: Int(s / 3600) * 60)) ago" }
        return VoiceText.longDay(LocalDay(at, in: zone), context)
    }

    /// The window's day as module 3's day line names it, from the same two fields (`Window.day`, `Window.isNight`) through the card's own
    /// day word (`TimeText.dayWord`): "today", "tonight", "tomorrow", "yesterday"; any other day the line shows as its date, said in full,
    /// "on Thursday, December 10".
    static func dayPhrase(_ window: NextLightValues.Window, today: LocalDay, context: VoiceContext) -> String {
        guard (-1...1).contains(today.days(until: window.day)) else { return "on \(VoiceText.longDay(window.day, context))" }
        return TimeText.dayWord(window.day, today: today, isNight: window.isNight, locale: context.locale)
    }

    /// "Stale, as of 6:29 AM": the card's words (`StatusWord.stale`) around the time as Siri says it, and the day as the card says it
    /// (`DataText.staleText`, "Stale, as of 6:29 AM yesterday") when the day is not today: the card's own day word for yesterday and
    /// tomorrow, a date said in full for any day further off (where the card draws it abbreviated).
    static func stale(since instant: Date, _ light: NextLightValues, _ context: VoiceContext) -> String {
        let day = LocalDay(instant, in: light.zone), offset = light.today.days(until: day)
        let time = VoiceText.clock(instant, zone: light.zone, on: day, context)
        let word = offset == 0 ? nil
            : (-1...1).contains(offset) ? TimeText.dayWord(day, today: light.today, locale: context.locale) : VoiceText.longDay(day, context)
        return plain(StatusWord.stale(asOf: [time, word].compactMap { $0 }.joined(separator: " ")).text(locale: context.locale))
    }

    /// "At Mesa Arch", "Here": the voice core's `atPlace`, opening a sentence.
    private static func sentenceCase(_ text: String, _ context: VoiceContext) -> String {
        text.prefix(1).uppercased(with: context.locale) + text.dropFirst()
    }

    /// "this day has passed": a card title inside a sentence.
    private static func lowerFirst(_ text: String, _ context: VoiceContext) -> String {
        text.prefix(1).lowercased(with: context.locale) + text.dropFirst()
    }

    /// The card's texts carry no-break spaces between a number and its unit; a spoken sentence uses plain ones.
    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }
}
