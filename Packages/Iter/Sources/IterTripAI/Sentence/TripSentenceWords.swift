import Foundation
import IterAI
import IterCosts
import IterDiscovery
import IterModel

/// A line the Draft shows, and what VoiceOver says for it.
public struct SentenceLine: Hashable, Sendable {
    public var text: String
    public var spoken: String

    public init(_ text: String, spoken: String? = nil) {
        self.text = text
        self.spoken = spoken ?? text
    }
}

/// Every word the sentence core gives a view: one file, each line with its spoken twin. No other file of this target holds a
/// word he sees. A sum or a day's share of driving is hours and minutes at any size through the core's one function
/// (`CostsText.drivingTotal`); money is cents with two decimals (`CostsText.money`); a date is the app's one Date form
/// (`CostsText.date`).
public enum TripSentenceWords {
    // MARK: Who read it

    /// Under the reading, as Find's "Basic search: …" (`PlanOrigin.label`).
    public static func reader(_ reader: Reader) -> SentenceLine {
        switch reader {
        case .model: SentenceLine("Read on this device by Apple Intelligence")
        case .basic(let reason?): SentenceLine("Basic reading: AI unavailable (\(reason.plainText))")
        case .basic(nil): SentenceLine("Basic reading: AI did not answer")
        case .basicNoModel: SentenceLine("Basic reading: AI not set up")
        }
    }

    /// New Trip's line when the basic reader could not read it all.
    public static let couldNotReadAll = SentenceLine("Iter could not read all of that on this device. Fill in the rest below.")

    /// "Not understood: “in Montana”, “asdf”"; nil when every word was read.
    public static func unread(_ words: [String]) -> SentenceLine? {
        guard !words.isEmpty else { return nil }
        return SentenceLine("Not understood: \(words.map(quoted).joined(separator: ", "))",
                            spoken: "Not understood: \(words.joined(separator: ", "))")
    }

    // MARK: Origins

    /// The line under every value of a draft, also part of the row's spoken label: "From your words" or "Assumed".
    public static func origin(_ origin: ReadOrigin) -> SentenceLine {
        switch origin {
        case .fromYourWords: SentenceLine("From your words")
        case .assumed: SentenceLine("Assumed")
        }
    }

    /// A row's spoken label: its value, then where it came from ("3 days, from your words").
    public static func spokenRow(_ value: String, origin: ReadOrigin) -> String {
        "\(value), \(Self.origin(origin).spoken.lowercased())"
    }

    /// How a value from his words was taken, for a detail under the row; nil where the value says it all.
    public static func wordsNote(_ note: WordsNote, now: Date, timeZone: TimeZone, locale: Locale) -> SentenceLine? {
        switch note {
        case .asWritten, .openClass, .fromDates:
            return nil
        case .originAtSentenceStart:
            return SentenceLine("The first words of your sentence")
        case .daysFromNights(let nights, let days):
            return SentenceLine("\(dayCount(days)) for \(CostsText.nights(nights))")
        case .coupleOfDays:
            return SentenceLine("2 days for \u{201C}a couple of days\u{201D}", spoken: "2 days for a couple of days")
        case .coupleOfNights:
            return SentenceLine("3 days for \u{201C}a couple of nights\u{201D}", spoken: "3 days for a couple of nights")
        case .eveningBlueHour:
            return SentenceLine("The evening blue hour")
        case .eveningGoldenHour:
            return SentenceLine("The evening golden hour")
        case .daysForNamedDay(let days):
            return SentenceLine("\(dayCount(days)), to include Day \(days)")
        case .openDate(let day):
            return SentenceLine(CostsText.date(day.noon(in: timeZone), now: now, timeZone: timeZone, locale: locale),
                                spoken: spokenDate(day, now: now, timeZone: timeZone, locale: locale))
        }
    }

    // MARK: Assumptions (values he did not write)

    /// "Assumed: 2 days for 10 h of driving, up to 8 h a day", "Assumed: up to 8 h of driving a day".
    public static func assumption(_ assumption: DraftAssumption, now: Date, timeZone: TimeZone, locale: Locale) -> SentenceLine {
        switch assumption {
        case .daysFromDriving(let days, let drivingMinutes, let limitMinutes?):
            return SentenceLine(
                "Assumed: \(dayCount(days)) for \(CostsText.drivingTotal(minutes: drivingMinutes, locale: locale)) of driving, up to \(CostsText.drivingTotal(minutes: limitMinutes, locale: locale)) a day",
                spoken: "Assumed: \(dayCount(days)) for \(CostsText.drivingTotalSpoken(minutes: drivingMinutes)) of driving, up to \(CostsText.drivingTotalSpoken(minutes: limitMinutes)) a day")
        case .daysFromDriving(let days, _, nil):
            return SentenceLine("Assumed: \(dayCount(days))")
        case .nearest(let place):
            return SentenceLine("Assumed: the one nearest \(place)")
        case .pace(let limitMinutes?):
            return SentenceLine("Assumed: up to \(CostsText.drivingTotal(minutes: limitMinutes, locale: locale)) of driving a day",
                                spoken: "Assumed: up to \(CostsText.drivingTotalSpoken(minutes: limitMinutes)) of driving a day")
        case .pace(nil):
            return SentenceLine("Assumed: no driving limit")
        case .draftDefault:
            return SentenceLine("Assumed")
        case .disputeDefault:
            return SentenceLine("Assumed: your words gave two answers")
        }
    }

    /// A dispute's candidate, for its one-tap choice: "3 days", "Sat, Jun 12", "$150.00 a night", "8 h a day", the place in his
    /// words, or the vehicle's name (given by the caller from his Garage).
    public static func candidate(_ value: DisputeValue, now: Date, timeZone: TimeZone, locale: Locale, vehicleName: (UUID) -> String) -> SentenceLine {
        switch value {
        case .days(let days): SentenceLine(dayCount(days))
        case .date(let day):
            SentenceLine(CostsText.date(day.noon(in: timeZone), now: now, timeZone: timeZone, locale: locale),
                         spoken: spokenDate(day, now: now, timeZone: timeZone, locale: locale))
        case .cents(let cents):
            SentenceLine("\(CostsText.money(cents: cents, locale: locale)) a night", spoken: "\(spokenMoney(cents)) a night")
        case .minutes(let minutes):
            SentenceLine("\(CostsText.drivingTotal(minutes: minutes, locale: locale)) a day", spoken: "\(CostsText.drivingTotalSpoken(minutes: minutes)) a day")
        case .vehicle(let id): SentenceLine(vehicleName(id))
        case .vehicleWords(let words, _): SentenceLine(quoted(words), spoken: words)
        case .place(let place): SentenceLine(place)
        case .day(let ref): SentenceLine(dayName(ref, locale: locale))
        }
    }

    /// The count his dates give, beside the days: "4 days, Sat, Jun 12 to Tue, Jun 15".
    public static func daysFromDates(_ days: Int, start: LocalDay, last: LocalDay, now: Date, timeZone: TimeZone, locale: Locale) -> SentenceLine {
        func shown(_ d: LocalDay) -> String { CostsText.date(d.noon(in: timeZone), now: now, timeZone: timeZone, locale: locale) }
        return SentenceLine("\(dayCount(days)), \(shown(start)) to \(shown(last))",
                            spoken: "\(dayCount(days)), \(spokenDate(start, now: now, timeZone: timeZone, locale: locale)) to \(spokenDate(last, now: now, timeZone: timeZone, locale: locale))")
    }

    // MARK: Problems (each blocks Create Trip)

    public static func problem(_ problem: DraftProblem, locale: Locale) -> SentenceLine {
        switch problem {
        case .dayBeyondTrip(let day, let dayCount):
            return SentenceLine("Day \(day) is not in a \(dayCount)-day trip")
        case .weekdayNotInTrip(let weekday):
            return SentenceLine("No \(weekdayName(weekday, locale: locale)) in this trip")
        case .outOfRouteOrder(let place, let day, let before, let beforeDay):
            return SentenceLine("\(place) on Day \(day) comes after \(before) on Day \(beforeDay)")
        case .tooMuchDriving(let days, let limitMinutes):
            return SentenceLine(
                "This drive needs \(dayCount(days)) at up to \(CostsText.drivingTotal(minutes: limitMinutes, locale: locale)) a day; a trip is at most \(TripReading.dayCountRange.upperBound) days",
                spoken: "This drive needs \(dayCount(days)) at up to \(CostsText.drivingTotalSpoken(minutes: limitMinutes)) a day; a trip is at most \(TripReading.dayCountRange.upperBound) days")
        case .placeNotFound(let words):
            return SentenceLine("Iter could not find \(quoted(words))", spoken: "Iter could not find \(words)")
        case .placeAmbiguous(let words):
            return SentenceLine("Choose which \(quoted(words)) you mean", spoken: "Choose which \(words) you mean")
        case .datesDisagree(let days, let datesDays):
            return SentenceLine("\(dayCount(days)) does not match your dates, which make \(dayCount(datesDays))")
        }
    }

    // MARK: Notes

    public static func note(_ note: ReadingNote, in reading: TripReading, locale: Locale) -> SentenceLine {
        switch note {
        case .outOfRange(let field, let range):
            let words = reading.words(range)
            let rule = rangeRule(field, locale: locale)
            return SentenceLine("Left out \(quoted(words))" + (rule.map { ": \($0.text)" } ?? ""),
                                spoken: "Left out \(words)" + (rule.map { ": \($0.spoken)" } ?? ""))
        case .notUsed(_, let range):
            let words = reading.words(range)
            return SentenceLine("Not used: \(quoted(words)), a total. A lodging budget is a price a night.",
                                spoken: "Not used: \(words), a total. A lodging budget is a price a night.")
        case .tooMany(.via, let kept):
            return SentenceLine("Read the first \(kept) places on the way")
        case .tooMany(_, let kept):
            return SentenceLine("Read the first \(kept) places for light")
        }
    }

    /// nil for a vehicle his words matched (the Draft shows it as the vehicle).
    public static func vehicle(_ vehicle: VehicleReading, in reading: TripReading) -> SentenceLine? {
        switch vehicle {
        case .matched:
            return nil
        case .notInGarage(let range):
            let words = reading.words(range)
            return SentenceLine("No \(quoted(words)) in your Garage: the trip uses your default vehicle",
                                spoken: "No \(words) in your Garage: the trip uses your default vehicle")
        case .several(let range, let ids):
            let words = reading.words(range)
            return SentenceLine("\(quoted(words)) matches \(ids.count) vehicles in your Garage: choose one",
                                spoken: "\(words) matches \(ids.count) vehicles in your Garage: choose one")
        }
    }

    // MARK: What the model said that was left out

    /// "Left out “Spokane”: not in your words" (3.2 rule 1); "Kept 3 days from your words; Apple Intelligence read 4 days" (rule 4).
    public static func dropped(_ drop: ModelDrop, now: Date, timeZone: TimeZone, locale: Locale) -> SentenceLine {
        let said = value(drop.said, now: now, timeZone: timeZone, locale: locale)
        switch drop.reason {
        case .notInYourWords:
            return SentenceLine("Left out \(said.text): not in your words", spoken: "Left out \(said.spoken): not in your words")
        case .differsFromYourWords(let floor?):
            let kept = value(floor, now: now, timeZone: timeZone, locale: locale)
            return SentenceLine("Kept \(kept.text) from your words; Apple Intelligence read \(said.text)",
                                spoken: "Kept \(kept.spoken) from your words; Apple Intelligence read \(said.spoken)")
        case .differsFromYourWords(nil):
            return SentenceLine("Left out \(said.text): your words read otherwise", spoken: "Left out \(said.spoken): your words read otherwise")
        case .notADate:
            return SentenceLine("Left out \(said.text): not a date Iter can read", spoken: "Left out \(said.spoken): not a date Iter can read")
        case .noLightInYourWords:
            return SentenceLine("Left out \(said.text): no light in your words", spoken: "Left out \(said.spoken): no light in your words")
        case .outOfRange:
            // One wording for a figure out of range, the floor's and the model's alike.
            guard let rule = rangeRule(drop.field, locale: locale) else {
                return SentenceLine("Left out \(said.text)", spoken: "Left out \(said.spoken)")
            }
            return SentenceLine("Left out \(said.text): \(rule.text)", spoken: "Left out \(said.spoken): \(rule.spoken)")
        case .partOfALongerName:
            return SentenceLine("Left out \(said.text): part of a longer name in your words",
                                spoken: "Left out \(said.spoken): part of a longer name in your words")
        case .notAVehicleName:
            return SentenceLine("Left out \(said.text): not a vehicle name", spoken: "Left out \(said.spoken): not a vehicle name")
        case .aTotal:
            return SentenceLine("Left out \(said.text): your words give it as a total", spoken: "Left out \(said.spoken): your words give it as a total")
        case .negatedInYourWords:
            return SentenceLine("Left out \(said.text): your words say not to", spoken: "Left out \(said.spoken): your words say not to")
        case .notSaidAsAVehicle:
            return SentenceLine("Left out \(said.text): not said as the vehicle you are taking",
                                spoken: "Left out \(said.spoken): not said as the vehicle you are taking")
        }
    }

    /// "And 3 more left out", past `TripReading.maxDrops`; nil for none.
    public static func droppedOmitted(_ count: Int) -> SentenceLine? {
        count > 0 ? SentenceLine("And \(count) more left out") : nil
    }

    /// The range a figure must be in: "a trip is 1 to 60 days", "a budget is $1.00 to $5,000.00 a night", "a driving limit is
    /// 1 h to 16 h a day"; nil for a field with no range.
    static func rangeRule(_ field: DraftField, locale: Locale) -> SentenceLine? {
        let days = TripReading.dayCountRange, cents = TripReading.budgetCentsRange, limit = TripReading.drivingLimitRange
        switch field {
        case .days:
            return SentenceLine("a trip is \(days.lowerBound) to \(days.upperBound) days")
        case .budget:
            return SentenceLine(
                "a budget is \(CostsText.money(cents: cents.lowerBound, locale: locale)) to \(CostsText.money(cents: cents.upperBound, locale: locale)) a night",
                spoken: "a budget is \(spokenMoney(cents.lowerBound)) to \(spokenMoney(cents.upperBound)) a night")
        case .drivingLimit:
            return SentenceLine(
                "a driving limit is \(CostsText.drivingTotal(minutes: limit.lowerBound, locale: locale)) to \(CostsText.drivingTotal(minutes: limit.upperBound, locale: locale)) a day",
                spoken: "a driving limit is \(CostsText.drivingTotalSpoken(minutes: limit.lowerBound)) to \(CostsText.drivingTotalSpoken(minutes: limit.upperBound)) a day")
        default:
            return nil
        }
    }

    // MARK: The days

    /// "3 days means 10 h of driving a day, over your 8 h limit" (3.2; the hours through `CostsText.drivingTotal`).
    public static func warning(_ warning: SplitWarning, locale: Locale) -> SentenceLine {
        switch warning {
        case .overLimit(let days, let perDayMinutes, let limitMinutes, _):
            return SentenceLine(
                "\(dayCount(days)) means \(CostsText.drivingTotal(minutes: perDayMinutes, locale: locale)) of driving a day, over your \(CostsText.drivingTotal(minutes: limitMinutes, locale: locale)) limit",
                spoken: "\(dayCount(days)) means \(CostsText.drivingTotalSpoken(minutes: perDayMinutes)) of driving a day, over your limit of \(CostsText.drivingTotalSpoken(minutes: limitMinutes))")
        }
    }

    /// The warning's button: "Make It 4 Days". nil when no count would do (more than a trip holds).
    public static func makeItDays(_ warning: SplitWarning) -> String? {
        switch warning {
        case .overLimit(_, _, _, let suggested?): "Make It \(suggested) Days"
        case .overLimit(_, _, _, nil): nil
        }
    }

    /// Beside a night the light moved (3.2: "the Draft says so beside the night"); nil for an evenly placed night.
    public static func night(_ reason: NightReason, place: String) -> SentenceLine? {
        switch reason {
        case .even: nil
        case .atWish(_, true): SentenceLine("Night at \(place), for the morning light there")
        case .atWish(_, false): SentenceLine("Night at \(place), after the evening light there")
        }
    }

    /// Beside a wish whose night is not at its place: never dropped silently.
    /// "Sunset at Glacier on Day 1: the night is at Logan Pass, for the sunrise there".
    public static func notHeld(_ wish: NotHeldWish) -> SentenceLine {
        let light = "\(lightName(wish.window, sentenceStart: true)) at \(wish.place) on Day \(wish.day + 1)"
        switch wish.reason {
        case .noNightBefore:
            // Say only what this core can make true. The Draft replaces it with the start time once the drive is known
            // ("Day 1 starts at 2:40 AM to reach Logan Pass for sunrise").
            return SentenceLine("\(light) is not planned: no night before it")
        case .noNightAfter:
            return SentenceLine("\(light): the drive goes on after it, so the night is not there")
        case .nightHeldBy(_, let place, let window):
            return SentenceLine("\(light): the night is at \(place), for the \(lightName(window, sentenceStart: false)) there")
        case .sameLight(_, let place, let window):
            return SentenceLine("\(light) cannot be planned: that \(lightName(window, sentenceStart: false)) is at \(place)")
        }
    }

    /// The one Change beside a Day 1 sunrise with no night before it (`DaySplitter.startADayEarlier`).
    public static let startADayEarlier = "Start a Day Earlier"

    /// "Sunrise", "sunset", "morning blue hour", "evening blue hour", "night sky".
    public static func lightName(_ window: LightWindowKind, sentenceStart: Bool) -> String {
        let name = switch window {
        case .goldenMorning: "sunrise"
        case .goldenEvening: "sunset"
        case .blueMorning: "morning blue hour"
        case .blueEvening: "evening blue hour"
        case .night: "night sky"
        }
        return sentenceStart ? name.prefix(1).uppercased() + name.dropFirst() : name
    }

    // MARK: Names

    public static func lodgingName(_ kind: LodgingKind) -> String {
        switch kind {
        case .hotel: "hotels"
        case .motel: "motels"
        case .campground: "campgrounds"
        case .rvPark: "RV parks"
        }
    }

    public static func interestName(_ interest: Interest) -> String {
        switch interest {
        case .photo: "photo spots"
        case .sights: "sights"
        case .food: "food"
        case .parks: "parks"
        case .scenicDrives: "scenic drives"
        }
    }

    /// A wish's day as the Draft names it: "Day 2", "Saturday", "the last day".
    static func dayName(_ ref: DayRef, locale: Locale) -> String {
        switch ref {
        case .day(let n): "Day \(n)"
        case .weekday(let w): weekdayName(w, locale: locale)
        case .last: "the last day"
        }
    }

    /// "1 day", "3 days".
    public static func dayCount(_ days: Int) -> String { "\(days) \(days == 1 ? "day" : "days")" }

    // MARK: Private

    private static func quoted(_ words: String) -> String { "\u{201C}\(words)\u{201D}" }

    private static func value(_ value: DroppedValue, now: Date, timeZone: TimeZone, locale: Locale) -> SentenceLine {
        switch value {
        case .text(let words): SentenceLine(quoted(words), spoken: words)
        case .days(let days): SentenceLine(dayCount(days))
        case .nights(let nights): SentenceLine(CostsText.nights(nights))
        case .dayNumber(let day): SentenceLine("Day \(day)")
        case .dollars(let dollars): SentenceLine("\(CostsText.money(cents: dollars * 100, locale: locale)) a night", spoken: "\(spokenMoney(dollars * 100)) a night")
        case .cents(let cents): SentenceLine("\(CostsText.money(cents: cents, locale: locale)) a night", spoken: "\(spokenMoney(cents)) a night")
        case .hours(let hours): SentenceLine("\(CostsText.drivingTotal(minutes: hours * 60, locale: locale)) a day", spoken: "\(CostsText.drivingTotalSpoken(minutes: hours * 60)) a day")
        case .minutes(let minutes): SentenceLine("\(CostsText.drivingTotal(minutes: minutes, locale: locale)) a day", spoken: "\(CostsText.drivingTotalSpoken(minutes: minutes)) a day")
        case .lodging(let kind): SentenceLine(lodgingName(kind))
        case .interest(let interest): SentenceLine(interestName(interest))
        case .returnTrip: SentenceLine("a return to the start")
        case .light(let place): SentenceLine("the light at \(quoted(place))", spoken: "the light at \(place)")
        case .startDay(let day):
            SentenceLine("leaving \(CostsText.date(day.noon(in: timeZone), now: now, timeZone: timeZone, locale: locale))",
                         spoken: "leaving \(spokenDate(day, now: now, timeZone: timeZone, locale: locale))")
        }
    }

    /// "200 dollars", "189 dollars 50 cents", "1 dollar": the form of `CostsWords.spokenMoney` (IterFeatures, which this target
    /// cannot import).
    static func spokenMoney(_ cents: Int) -> String {
        let dollars = cents / 100, rest = cents % 100
        let whole = "\(dollars) \(dollars == 1 ? "dollar" : "dollars")"
        return rest == 0 ? whole : "\(whole) \(rest) \(rest == 1 ? "cent" : "cents")"
    }

    /// "Saturday, June 12" (and the year when it is not `now`'s): the Date form in full words, for VoiceOver.
    static func spokenDate(_ day: LocalDay, now: Date, timeZone: TimeZone, locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        let date = day.noon(in: timeZone)
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
            .weekday(.wide).month(.wide).day()
        return date.formatted(calendar.component(.year, from: date) == calendar.component(.year, from: now) ? style : style.year())
    }

    private static func weekdayName(_ weekday: Int, locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let names = calendar.standaloneWeekdaySymbols
        return names.indices.contains(weekday - 1) ? names[weekday - 1] : "\(weekday)"
    }
}
