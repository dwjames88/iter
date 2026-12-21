import Foundation
import IterModel

// DESIGN 6.1: clock times, day words, dates, durations and countdowns. Every function takes the locale, so the 12-hour or
// 24-hour clock and the region's units follow the caller's environment.

private func utcCal(_ locale: Locale) -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    cal.locale = locale
    return cal
}

public extension TimeText {
    // MARK: Clock time with the zone

    /// The zone's abbreviation at `date` ("PST", "MST"), or nil.
    static func zoneAbbreviation(_ zone: TimeZone, at date: Date, locale: Locale = .current) -> String? {
        zone.localizedName(for: zone.isDaylightSavingTime(for: date) ? .shortDaylightSaving : .shortStandard, locale: locale)
            ?? zone.abbreviation(for: date)
    }

    /// "7:24 AM", and "3:59 PM PST" when the place's zone is not the device's. The time is the engine's instant cut to the
    /// minute, in the place's zone.
    static func clock(_ date: Date, in zone: TimeZone, device: TimeZone = .autoupdatingCurrent, locale: Locale = .current) -> String {
        let t = time(date, in: zone, locale: locale)
        guard zone.secondsFromGMT(for: date) != device.secondsFromGMT(for: date), let abbreviation = zoneAbbreviation(zone, at: date, locale: locale)
        else { return t }
        return String(localized: "\(t) \(abbreviation)", bundle: .module, locale: locale, comment: "A clock time with its time zone, e.g. 3:59 PM PST")
    }

    // MARK: Day words

    /// The day word relative to today in the place's zone: today (tonight, for a night window), tomorrow; then the weekday
    /// for 2 to 6 days; then weekday, month and day ("Sat, Dec 12"). Lower case, as in a line of text.
    static func dayWord(_ day: LocalDay, today: LocalDay, isNight: Bool = false, locale: Locale = .current) -> String {
        let n = today.days(until: day)
        switch n {
        case 0:
            return isNight ? String(localized: "tonight", bundle: .module, locale: locale, comment: "Day word for a night window today")
                           : String(localized: "today", bundle: .module, locale: locale, comment: "Day word")
        case 1: return String(localized: "tomorrow", bundle: .module, locale: locale, comment: "Day word")
        case 2...6: return weekday(day, locale: locale)
        case -1: return String(localized: "yesterday", bundle: .module, locale: locale, comment: "Day word")
        default: return dateLine(day, today: today, locale: locale)
        }
    }

    /// A day as a line that names it once: "tomorrow, Tue, Dec 8" for yesterday, today, tonight and tomorrow; any other day is its date line
    /// alone ("Thu, Dec 10"), which already names the weekday, so no word is said twice.
    static func dayAndDate(_ day: LocalDay, today: LocalDay, isNight: Bool = false, locale: Locale = .current) -> String {
        let date = dateLine(day, today: today, locale: locale)
        guard (-1...1).contains(today.days(until: day)) else { return date }
        return "\(dayWord(day, today: today, isNight: isNight, locale: locale)), \(date)"
    }

    /// The day word for the day of an instant, with the zone's abbreviation after it when the zone is not the device's
    /// ("tomorrow · PST"). Nil when the day is today and the zone is the device's: nothing to say.
    static func dayCaption(_ date: Date, in zone: TimeZone, now: Date, isNight: Bool = false, device: TimeZone = .autoupdatingCurrent,
                           locale: Locale = .current) -> String? {
        let day = LocalDay(date, in: zone), today = LocalDay.today(in: zone, now: now)
        var parts: [String] = []
        if day != today || isNight { parts.append(dayWord(day, today: today, isNight: isNight, locale: locale)) }
        if zone.secondsFromGMT(for: date) != device.secondsFromGMT(for: date), let z = zoneAbbreviation(zone, at: date, locale: locale) { parts.append(z) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "6:08 AM tomorrow": the day word follows the time whenever the day is not today in the place's zone.
    static func timeWithDay(_ date: Date, in zone: TimeZone, now: Date, locale: Locale = .current) -> String {
        let t = time(date, in: zone, locale: locale)
        let day = LocalDay(date, in: zone), today = LocalDay.today(in: zone, now: now)
        guard day != today else { return t }
        let word = dayWord(day, today: today, locale: locale)
        return String(localized: "\(t) \(word)", bundle: .module, locale: locale, comment: "A time followed by its day word, e.g. 6:08 AM tomorrow")
    }

    // MARK: Dates

    /// "Thu, Dec 10"; "Fri, Jan 22, 2027" when the year is not the current year (`today`'s).
    static func dateLine(_ day: LocalDay, today: LocalDay, locale: Locale = .current) -> String {
        let d = day.noon(in: TimeZone(identifier: "UTC")!)
        var style = Date.FormatStyle(locale: locale, calendar: utcCal(locale), timeZone: TimeZone(identifier: "UTC")!)
            .weekday(.abbreviated).month(.abbreviated).day()
        if day.year != today.year { style = style.year() }
        return d.formatted(style)
    }

    /// "Jan 22"; "Jan 22, 2027" when the year is not the current year (`today`'s): a date with no weekday.
    static func shortDate(_ day: LocalDay, today: LocalDay, locale: Locale = .current) -> String {
        let utc = TimeZone(identifier: "UTC")!
        var style = Date.FormatStyle(locale: locale, calendar: utcCal(locale), timeZone: utc).month(.abbreviated).day()
        if day.year != today.year { style = style.year() }
        return day.noon(in: utc).formatted(style)
    }

    /// "Dec 8 – 11"; "Jan 22 – 24, 2027" when the year is not the current year.
    static func dateRange(from first: LocalDay, to last: LocalDay, today: LocalDay, locale: Locale = .current) -> String {
        let utc = TimeZone(identifier: "UTC")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        cal.locale = locale
        var style = Date.IntervalFormatStyle(locale: locale, calendar: cal, timeZone: utc).month(.abbreviated).day()
        if first.year != today.year || last.year != today.year { style = style.year() }
        let start = first.noon(in: utc), end = last.noon(in: utc)
        guard start != end else { return start.formatted(Date.FormatStyle(locale: locale, calendar: cal, timeZone: utc).month(.abbreviated).day()) }
        return (start..<end).formatted(style)
    }

    // MARK: Durations

    /// How a duration is written: standing alone it is rounded to the minute; in a countdown or a spare figure the minutes
    /// are zero-padded ("13 h 04 min").
    enum DurationStyle: Sendable { case standalone, padded }

    /// "38 min", "1 h 52 min", "13 h 04 min" (padded), "3 days" above 48 hours; "under 1 min" for a duration above 0 that rounds to no minute, which
    /// never reads "0 min" (6.1 gives no form for it). A number and its unit are joined by a no-break space, so a line never ends on "9" with
    /// "min" on the next (DESIGN 4.4).
    static func shortDuration(_ seconds: TimeInterval, style: DurationStyle = .standalone, locale: Locale = .current) -> String {
        shortDurationText(seconds, style: style, locale: locale).replacing(/(\d) (?=\p{L})/) { "\($0.1)\u{00A0}" }
    }

    private static func shortDurationText(_ seconds: TimeInterval, style: DurationStyle, locale: Locale) -> String {
        let total = max(0, Int((seconds / 60).rounded()))
        if total == 0, seconds > 0 { return String(localized: "under 1 min", bundle: .module, locale: locale, comment: "A duration above 0 that rounds to no minute") }
        if total >= 48 * 60 {
            let days = Int((Double(total) / 1440).rounded())
            return String(localized: "\(days) days", bundle: .module, locale: locale, comment: "A duration of days, e.g. 3 days")
        }
        let h = total / 60, m = total % 60
        let minutes = style == .padded ? String(format: "%02d", m) : m.formatted(.number.locale(locale))
        if h == 0 { return String(localized: "\(minutes) min", bundle: .module, locale: locale, comment: "A duration in minutes, e.g. 38 min") }
        let hours = h.formatted(.number.locale(locale))
        if m == 0 && style == .standalone { return String(localized: "\(hours) h", bundle: .module, locale: locale, comment: "A duration in whole hours, e.g. 2 h") }
        return String(localized: "\(hours) h \(minutes) min", bundle: .module, locale: locale, comment: "A duration in hours and minutes, e.g. 1 h 52 min")
    }

    /// How long a run took (2.3's foot, "5 sources in 2 s"): seconds under a minute, "under 1 s" under one, else the duration form.
    static func elapsed(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        let s = Int(seconds.rounded())
        if s < 1 { return String(localized: "under 1 s", bundle: .module, locale: locale, comment: "A run that took less than a second") }
        if s < 60 { return String(localized: "\(s) s", bundle: .module, locale: locale, comment: "A run's duration in seconds, e.g. 2 s") }
        return shortDuration(TimeInterval(s), locale: locale)
    }

    /// "in 13 h 04 min"; "now" under a minute; "6 min ago" once past.
    static func countdown(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        if seconds <= -60 {
            let d = shortDuration(-seconds, locale: locale)
            return String(localized: "\(d) ago", bundle: .module, locale: locale, comment: "A countdown that has passed, e.g. 6 min ago")
        }
        if seconds < 60 { return String(localized: "now", bundle: .module, locale: locale, comment: "A countdown under a minute") }
        let d = shortDuration(seconds, style: .padded, locale: locale)
        return String(localized: "in \(d)", bundle: .module, locale: locale, comment: "A countdown, e.g. in 13 h 04 min")
    }

    /// The bare duration of a countdown as a display number ("13 h 04 min"), "now" under a minute.
    static func countdownNumber(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        seconds < 60 ? String(localized: "now", bundle: .module, locale: locale, comment: "A countdown under a minute") : shortDuration(seconds, style: .padded, locale: locale)
    }

    // MARK: Estimates and drives

    /// "about 25 min": the word "about" before the number, never a tilde.
    static func estimate(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        let d = shortDuration(seconds, locale: locale)
        return String(localized: "about \(d)", bundle: .module, locale: locale, comment: "An estimated duration, e.g. about 25 min")
    }

    /// "about 5:19 PM".
    static func estimatedClock(_ date: Date, in zone: TimeZone, locale: Locale = .current) -> String {
        let t = time(date, in: zone, locale: locale)
        return String(localized: "about \(t)", bundle: .module, locale: locale, comment: "An estimated clock time, e.g. about 5:19 PM")
    }

    /// Distance in the region's units: one decimal under 10, whole above ("28 mi", "9.9 mi", "45 km").
    static func roadDistance(meters: Double, locale: Locale = .current) -> String {
        let miles = locale.usesMiles
        let value = miles ? meters / 1609.344 : meters / 1000
        let precision: NumberFormatStyleConfiguration.Precision = value < 10 ? .fractionLength(0...1) : .fractionLength(0)
        let unit: UnitLength = miles ? .miles : .kilometers
        return Measurement(value: value, unit: unit)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(precision)).locale(locale))
    }

    /// "38 min · 28 mi", and "· Estimated" when a basis word is given.
    static func driveLine(seconds: TimeInterval, meters: Double, basis: String? = nil, locale: Locale = .current) -> String {
        let d = shortDuration(seconds, locale: locale)
        let m = roadDistance(meters: meters, locale: locale)
        let base = String(localized: "\(d) · \(m)", bundle: .module, locale: locale, comment: "A drive: duration and distance, e.g. 38 min · 28 mi")
        guard let basis else { return base }
        return String(localized: "\(base) · \(basis)", bundle: .module, locale: locale, comment: "A drive with its basis, e.g. 38 min · 28 mi · Estimated")
    }
}
