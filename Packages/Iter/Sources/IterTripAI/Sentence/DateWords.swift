import Foundation
import IterModel

// Date words to a day, against a "today" the caller passes: dates are never values from the model; only his words are
// taken, and read here. A fixed grammar, no `NSDataDetector`: the detector takes no reference date (its only
// initialiser is `initWithTypes:error:`, Foundation's NSRegularExpression.h:616-632 in the macOS SDK), so it resolves
// "June 12" against the system clock, which no test may read, and its header (:546) says it "discards potential matches
// in case of uncertainty". Pure.

/// A start date read from his words.
public struct DateReading: Hashable, Sendable {
    public var day: LocalDay
    /// His words left something open (no year, "this weekend", a weekday, "next week"): the day is an open date of his
    /// (`WordsNote.openDate`), and the Draft shows "From your words" under it with Change.
    public var isAssumed: Bool

    public init(day: LocalDay, isAssumed: Bool) {
        self.day = day
        self.isAssumed = isAssumed
    }
}

public enum DateWords {
    /// The day `words` name, read at `now` in `zone`; nil when they are not a date this grammar reads. A leading "starting",
    /// "leaving", "on" or "from" is allowed (the model's `startDateWords` may carry one). The grammar:
    /// - "today", "tonight", "this morning|afternoon|evening"; "tomorrow" [morning|afternoon|evening|night];
    /// - "this weekend" (the coming Saturday; today on a Saturday or Sunday), "next weekend" (a week after it), "next week"
    ///   (the first day of the next week by `calendar.firstWeekday`): open;
    /// - [this] WEEKDAY (the next one, today included), "next" WEEKDAY (that weekday in the next calendar week): open;
    /// - MONTH DAY [[","] YEAR], DAY ["of"] MONTH [YEAR], "the" DAY "of" MONTH [YEAR], "the" DAY (the next such date):
    ///   without a year, the next such date on or after today, open (a date already past this year is next year's;
    ///   Feb 29 is the next leap year's); with a year, read, and nil if no such day exists;
    /// - "2027-06-12".
    /// Not read: "6/12" (month or day first depends on the region), "in 3 days", "a week from Friday".
    public static func resolve(_ words: String, now: Date, zone: TimeZone, calendar: Calendar) -> DateReading? {
        resolve(words, context: DateContext(now: now, timeZone: zone, calendar: calendar))
    }

    public static func resolve(_ words: String, context: DateContext) -> DateReading? {
        let tokens = SentenceText.tokens(words).filter { $0.kind != .symbol }
        var i = 0
        if i < tokens.count, startLeads.contains(tokens[i].folded) { i += 1 }
        if i < tokens.count, tokens[i].folded == "on", i > 0 { i += 1 }
        guard let found = match(tokens, at: i, context: context, afterLead: true) else { return nil }
        let rest = tokens[found.end...].filter { $0.kind != .separator }
        return rest.isEmpty ? found.reading : nil
    }

    /// The words that may lead a start date: "starting June 12", "leaving Friday".
    static let startLeads: Set<String> = ["starting", "leaving", "departing", "beginning", "start", "leave", "depart", "on", "from"]

    /// A date starting at token `i`; `end` is exclusive. A bare weekday or "the 12th" counts only `afterLead` ("on Friday",
    /// "leaving Friday"), so "Friday Harbor" stays a place.
    static func match(_ tokens: [SentenceToken], at i: Int, context: DateContext, afterLead: Bool)
        -> (end: Int, reading: DateReading, isWeekday: Bool)? {
        guard i < tokens.count else { return nil }
        let today = context.today
        func word(_ k: Int) -> String? { k < tokens.count && tokens[k].isWordLike ? tokens[k].folded : nil }
        func dayOfMonth(_ k: Int) -> Int? {
            guard k < tokens.count else { return nil }
            let n = tokens[k].number ?? tokens[k].ordinal
            return n.flatMap { (1...31).contains($0) ? $0 : nil }
        }
        func year(_ k: Int) -> Int? {
            guard k < tokens.count, let y = tokens[k].number, (2000...2100).contains(y) else { return nil }
            return y
        }
        func dated(_ month: Int, _ day: Int, year y: Int?, end: Int) -> (end: Int, reading: DateReading, isWeekday: Bool)? {
            if let y {
                guard let d = LocalDay(iso: String(format: "%04d-%02d-%02d", y, month, day)) else { return nil }
                return (end, DateReading(day: d, isAssumed: false), false)
            }
            guard let d = nextOccurrence(month: month, day: day, onOrAfter: today) else { return nil }
            return (end, DateReading(day: d, isAssumed: true), false)
        }
        // MONTH DAY [, YEAR]: the year may follow a comma ("June 12, 2027"); a comma before anything else ends the date.
        func withYear(after k: Int) -> (year: Int?, end: Int) {
            if let y = year(k) { return (y, k + 1) }
            if k < tokens.count, tokens[k].folded == ",", let y = year(k + 1) { return (y, k + 2) }
            return (nil, k)
        }

        if case .isoDate(let day?) = tokens[i].kind { return (i + 1, DateReading(day: day, isAssumed: false), false) }
        guard let w = word(i) else { return nil }
        let partsOfDay = Self.partsOfDay
        func plusPartOfDay(_ end: Int) -> Int { word(end).map(partsOfDay.contains) == true ? end + 1 : end }
        // "Friday Harbor": a weekday followed by a capitalised word is a name, not a date.
        func weekdayIsName(_ k: Int) -> Bool {
            k < tokens.count && tokens[k].kind == .word && tokens[k].hasUpper && !partsOfDay.contains(tokens[k].folded)
        }

        switch w {
        case "today", "tonight":
            return (i + 1, DateReading(day: today, isAssumed: false), false)
        case "tomorrow":
            return (plusPartOfDay(i + 1), DateReading(day: today.adding(days: 1), isAssumed: false), false)
        case "this", "next":
            guard let second = word(i + 1) else { return nil }
            if w == "this", ["morning", "afternoon", "evening"].contains(second) {
                return (i + 2, DateReading(day: today, isAssumed: false), false)
            }
            if second == "weekend" {
                let saturday = thisWeekendSaturday(today)
                return (i + 2, DateReading(day: w == "this" ? max(today, saturday) : saturday.adding(days: 7), isAssumed: true), false)
            }
            if w == "next", second == "week" {
                return (i + 2, DateReading(day: today.adding(days: daysToNextWeek(today, context.calendar)), isAssumed: true), false)
            }
            if let weekday = weekdays[second] {
                guard !weekdayIsName(i + 2) else { return nil }
                let day = w == "this" ? nextWeekday(weekday, onOrAfter: today) : weekdayNextWeek(weekday, today, context.calendar)
                return (plusPartOfDay(i + 2), DateReading(day: day, isAssumed: true), true)
            }
            return nil
        default:
            break
        }
        if let weekday = weekdays[w] {
            guard afterLead, !weekdayIsName(i + 1) else { return nil }
            return (plusPartOfDay(i + 1), DateReading(day: nextWeekday(weekday, onOrAfter: today), isAssumed: true), true)
        }
        if let month = months[w], let day = dayOfMonth(i + 1) {
            let y = withYear(after: i + 2)
            return dated(month, day, year: y.year, end: y.end)
        }
        // DAY [of] MONTH [YEAR]; "the" DAY of MONTH; "the" DAY alone after a lead.
        var k = i
        let hasThe = w == "the"
        if hasThe { k += 1 }
        guard let day = dayOfMonth(k) else { return nil }
        var m = k + 1
        if word(m) == "of" { m += 1 }
        if let monthWord = word(m), let month = months[monthWord] {
            let y = withYear(after: m + 1)
            return dated(month, day, year: y.year, end: y.end)
        }
        // "on the 12th": only an ordinal, only after a lead, and not "the second day" (a day of the trip).
        if hasThe, afterLead, tokens[k].ordinal != nil, word(k + 1).map(partsOfDay.union(["day"]).contains) != true {
            guard let d = nextDayOfMonth(day, onOrAfter: today) else { return nil }
            return (k + 1, DateReading(day: d, isAssumed: true), false)
        }
        return nil
    }

    /// A date and, when his words give one, the trip's last day: "June 12 to 15", "June 12-15",
    /// "12-15 June", "June 12 to June 15", "June 12 through 16", "Dec 28 to Jan 3". A bare end day is in the start's month,
    /// or the next month when it is smaller ("June 28 to 3" is July 3). An end before the start is no end. A number right
    /// after the joiner that is followed by a unit ("June 12 to 15 days") is not an end day. `endIsAssumed` when its year
    /// (or month) was left open.
    static func matchRange(_ tokens: [SentenceToken], at i: Int, context: DateContext, afterLead: Bool)
        -> (end: Int, start: DateReading, last: DateReading?)? {
        func word(_ k: Int) -> String? { k >= 0 && k < tokens.count && tokens[k].isWordLike ? tokens[k].folded : nil }
        func joiner(_ k: Int) -> Bool { k < tokens.count && (word(k).map(rangeJoiners.contains) == true || tokens[k].kind == .dash) }
        func bareDay(_ k: Int) -> Int? {
            guard k < tokens.count, tokens[k].isDigits, let d = tokens[k].number ?? tokens[k].ordinal, (1...31).contains(d) else { return nil }
            if let unit = word(k + 1), countUnits.contains(unit) { return nil }
            return d
        }
        func day(_ y: Int, _ m: Int, _ d: Int) -> LocalDay? { LocalDay(iso: String(format: "%04d-%02d-%02d", y, m, d)) }
        func year(_ k: Int) -> Int? {
            guard k < tokens.count, let y = tokens[k].number, (2000...2100).contains(y) else { return nil }
            return y
        }

        // DAY (dash | to) DAY MONTH [YEAR]: "12-15 June"
        if let d1 = bareDay(i), joiner(i + 1), let d2 = bareDay(i + 2), let monthWord = word(i + 3), let month = months[monthWord], d2 >= d1 {
            var k = i + 4
            var y: Int?
            if let found = year(k) { y = found; k += 1 }
            else if k < tokens.count, tokens[k].folded == ",", let found = year(k + 1) { y = found; k += 2 }
            if let y {
                guard let s = day(y, month, d1), let e = day(y, month, d2) else { return nil }
                return (k, DateReading(day: s, isAssumed: false), DateReading(day: e, isAssumed: false))
            }
            guard let s = nextOccurrence(month: month, day: d1, onOrAfter: context.today), let e = day(s.year, month, d2) else { return nil }
            return (k, DateReading(day: s, isAssumed: true), DateReading(day: e, isAssumed: true))
        }
        guard let first = match(tokens, at: i, context: context, afterLead: afterLead) else { return nil }
        let start = first.reading
        guard joiner(first.end) else { return (first.end, start, nil) }
        // An end his words leave open is read on or after the start, never from today ("Friday through Sunday",
        // "the 28th to the 3rd", "Dec 28 to Jan 3").
        if let second = match(tokens, at: first.end + 1, context: context.startingOn(start.day), afterLead: true) {
            // A weekday on the start's own weekday is the next one ("Friday to Friday" is a week).
            let last = second.isWeekday && second.reading.day == start.day ? second.reading.day.adding(days: 7) : second.reading.day
            guard last >= start.day else { return (first.end, start, nil) }
            return (second.end, start, DateReading(day: last, isAssumed: second.reading.isAssumed))
        }
        if !first.isWeekday, let d2 = bareDay(first.end + 1) {
            var y = start.day.year, m = start.day.month
            if d2 < start.day.day { m += 1; if m > 12 { m = 1; y += 1 } }
            if let e = day(y, m, d2) { return (first.end + 2, start, DateReading(day: e, isAssumed: start.isAssumed)) }
        }
        return (first.end, start, nil)
    }

    /// Calendar numbering, 1 = Sunday … 7 = Saturday.
    public static func weekday(of day: LocalDay) -> Int {
        utcCalendar.component(.weekday, from: day.noon(in: utc))
    }

    // MARK: Private

    static let months: [String: Int] = [
        "january": 1, "jan": 1, "february": 2, "feb": 2, "march": 3, "mar": 3, "april": 4, "apr": 4, "may": 5, "june": 6, "jun": 6,
        "july": 7, "jul": 7, "august": 8, "aug": 8, "september": 9, "sep": 9, "sept": 9, "october": 10, "oct": 10,
        "november": 11, "nov": 11, "december": 12, "dec": 12,
    ]

    static let partsOfDay: Set<String> = ["morning", "afternoon", "evening", "night"]
    static let rangeJoiners: Set<String> = ["to", "through", "thru", "until", "till", "til"]
    /// Units after a number that make it a count, never a day of the month.
    static let countUnits: Set<String> = ["day", "days", "night", "nights", "hour", "hours", "h", "mi", "miles", "km", "minutes", "min"]

    static let weekdays: [String: Int] = [
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7,
    ]

    private static let utc = TimeZone(identifier: "UTC")!
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> LocalDay? {
        LocalDay(iso: String(format: "%04d-%02d-%02d", year, month, day))
    }

    /// The first `month`/`day` on or after `today`, looking up to eight years ahead (a Feb 29 needs at most eight).
    static func nextOccurrence(month: Int, day d: Int, onOrAfter today: LocalDay) -> LocalDay? {
        for year in today.year...(today.year + 8) {
            if let candidate = day(year, month, d), candidate >= today { return candidate }
        }
        return nil
    }

    private static func nextDayOfMonth(_ d: Int, onOrAfter today: LocalDay) -> LocalDay? {
        var year = today.year, month = today.month
        for _ in 0..<13 {
            if let candidate = day(year, month, d), candidate >= today { return candidate }
            month += 1
            if month > 12 { month = 1; year += 1 }
        }
        return nil
    }

    private static func nextWeekday(_ weekday: Int, onOrAfter today: LocalDay) -> LocalDay {
        today.adding(days: (weekday - Self.weekday(of: today) + 7) % 7)
    }

    /// Days from `today` to the first day of the next calendar week (1…7).
    private static func daysToNextWeek(_ today: LocalDay, _ calendar: Calendar) -> Int {
        let days = (calendar.firstWeekday - weekday(of: today) + 7) % 7
        return days == 0 ? 7 : days
    }

    private static func weekdayNextWeek(_ weekday: Int, _ today: LocalDay, _ calendar: Calendar) -> LocalDay {
        let start = today.adding(days: daysToNextWeek(today, calendar))
        return start.adding(days: (weekday - calendar.firstWeekday + 7) % 7)
    }

    /// The Saturday of this weekend: today on a Saturday, yesterday on a Sunday, else the coming Saturday.
    private static func thisWeekendSaturday(_ today: LocalDay) -> LocalDay {
        switch weekday(of: today) {
        case 7: today
        case 1: today.adding(days: -1)
        case let w: today.adding(days: 7 - w)
        }
    }
}
