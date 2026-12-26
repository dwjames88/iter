import Foundation
import IterModel

/// The words of a place row and a trip row (DESIGN 4.3): the figure line, the detail line and a trip's start.
public enum RowText {
    /// "38 min drive"; "about 25 min drive" before the router has answered.
    public static func driveFigure(seconds: TimeInterval, isEstimate: Bool = false, locale: Locale = .current) -> String {
        let d = isEstimate ? TimeText.estimate(seconds, locale: locale) : TimeText.shortDuration(seconds, locale: locale)
        return String(localized: "\(d) drive", bundle: .module, locale: locale, comment: "A drive on a row's figure line, e.g. 38 min drive")
    }

    /// "Arch · 1 source", "Viewpoint · 2 sources": a result's kind and how many sources found it.
    public static func resultDetail(kind: String, sourceCount: Int, locale: Locale = .current) -> String {
        let n = InflectedCount.sources(sourceCount, locale: locale)
        return String(localized: "\(kind) · \(n)", bundle: .module, locale: locale, comment: "A result row's detail: its kind and its source count, e.g. Arch · 1 source")
    }

    /// "Low confidence · ", the lead of a result's detail line when its score is low confidence.
    public static func lowConfidenceLead(locale: Locale = .current) -> String {
        String(localized: "Low confidence · ", bundle: .module, locale: locale, comment: "Lead of a result row's detail line: the score is low confidence")
    }

    /// A trip's trailing word on a row: "today", "tomorrow", or its start date, with the year when it is not the current year ("Jan 22, 2027").
    public static func tripStart(_ day: LocalDay, today: LocalDay, locale: Locale = .current) -> String {
        switch today.days(until: day) {
        case 0: String(localized: "today", bundle: .module, locale: locale, comment: "Day word")
        case 1: String(localized: "tomorrow", bundle: .module, locale: locale, comment: "Day word")
        default: TimeText.shortDate(day, today: today, locale: locale)
        }
    }

    /// The same word for a narrow column (the Mac's sidebar): a date within 12 months of today is written without its year ("Jan 22"), which leaves the row to the trip's name; a date 12
    /// months away or more keeps it ("Jan 22, 2028").
    public static func tripStartShort(_ day: LocalDay, today: LocalDay, locale: Locale = .current) -> String {
        let (first, last) = day < today ? (day, today) : (today, day)
        guard !(0...1).contains(today.days(until: day)), last < LocalDay(year: first.year + 1, month: first.month, day: first.day)
        else { return tripStart(day, today: today, locale: locale) }
        return TimeText.shortDate(day, today: day, locale: locale)   // read in its own year, so none is written
    }

    /// A stop's terrain line: "Ridge hides the first 9 min" for a morning window (the skyline delays the start) and "Ridge hides the last
    /// 10 min" for an evening one (it ends the light early). `minutes` is `BuildTerrainNote.minutes`: the difference of the two clock times
    /// as displayed.
    public static func terrainNote(minutes: Int, isMorning: Bool, locale: Locale = .current) -> String {
        let d = TimeText.shortDuration(TimeInterval(minutes) * 60, locale: locale)
        return isMorning
            ? String(localized: "Ridge hides the first \(d)", bundle: .module, locale: locale, comment: "A stop's terrain line, morning window: how much of the window the ridge hides, e.g. Ridge hides the first 9 min")
            : String(localized: "Ridge hides the last \(d)", bundle: .module, locale: locale, comment: "A stop's terrain line, evening window: how much of the window the ridge hides, e.g. Ridge hides the last 10 min")
    }
}
