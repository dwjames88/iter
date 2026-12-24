import Foundation
@testable import IterFeatures
import IterModel
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The kit writes "6:00 AM" with a narrow no-break space; a test reads it as a plain space.
private func plainText(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}

private let english = Locale(identifier: "en_US")
private let denver = TimeZone(identifier: "America/Denver")!
private let pacific = TimeZone(identifier: "America/Los_Angeles")!
/// Mon, Oct 12, 2026, 12:00 AM MDT and PDT: the conditions fixture's day at Mesa Arch, and the same date on Pacific time.
private let denverMidnight = Date(timeIntervalSince1970: 1_791_784_800)
private let pacificMidnight = Date(timeIntervalSince1970: 1_791_788_400)

/// One row per hour from `midnight` + `first` hours, `count` of them, as the conditions model holds a day's (only the fields the columns
/// read). `HourRow`'s memberwise initialiser is internal to IterFeatures.
private func hours(from midnight: Date, first: Int = 0, count: Int = 24, skipping skipped: Set<Int> = []) -> [HourRow] {
    (first..<(first + count)).filter { !skipped.contains($0) }.map {
        HourRow(time: midnight.addingTimeInterval(Double($0) * 3600), tempC: 10, cloudTotal: 0.1, windMs: 3)
    }
}

private func times(_ columns: [HourByHourColumn]?) -> [String]? { columns?.map { plainText($0.time) } }

/// Go's strip of the next four hours is Hour by hour's own columns, from the
/// hour now is in, up to four, never empty and never another day's. Each test names its breakage.
extension CostsViewTests {
    /// The conditions fixture at 6:00 AM: the hour now is in and the three after it, each the column module 7 makes for that hour, and
    /// the Go form draws them. Breaks if the strip formats an hour itself or starts at the wrong hour.
    @Test func theStripIsModule7sColumnsForTheNextFourHours() async throws {
        let conditions = await LightHereConditions.model(.ahead), now = LightHereConditions.morning, zone = conditions.place.timeZone
        let columns = try #require(LightHereHours.columns(from: conditions.hours, at: now, zone: zone, locale: english))
        #expect(times(columns) == ["6:00 AM", "7:00 AM", "8:00 AM", "9:00 AM"])
        let module7 = conditions.hours.filter { columns.map(\.id).contains($0.time) }.map { HourByHourColumn($0, zone: zone, locale: english) }
        #expect(columns == module7, "module 7's own columns")
        let view = LightHereView(NextLightValues(conditions: conditions, now: now, locale: english, isNarrow: false, isSample: false),
                                 place: "Mesa Arch", hours: columns)
        #expect(view.form == .go && view.hours?.columns == columns)
        let none = LightHereView(NextLightValues(conditions: conditions, now: now, locale: english, isNarrow: false, isSample: false),
                                 place: "Mesa Arch", hours: nil)
        #expect(none.hours == nil, "no strip: the headline lines alone")
    }

    /// The evening on one day's hours (what the conditions hold today): 7 PM four columns, 7:30 PM the same, 9 PM three, 11 PM and 11:59
    /// PM one, half past midnight none (yesterday's list). With the next day's hours after them (the longer list of `ConditionsModel.hours(from:)`) the strip runs on past
    /// midnight. Breaks if the strip pads, shows a later day's hours as today's, or does not take the longer list as it is.
    @Test func theStripInTheEvening() {
        let today = hours(from: denverMidnight)
        func at(_ h: Double, _ list: [HourRow] = today) -> [String]? {
            times(LightHereHours.columns(from: list, at: denverMidnight.addingTimeInterval(h * 3600), zone: denver, locale: english))
        }
        #expect(at(19) == ["7:00 PM", "8:00 PM", "9:00 PM", "10:00 PM"])
        #expect(at(19.5) == ["7:00 PM", "8:00 PM", "9:00 PM", "10:00 PM"])
        #expect(at(21) == ["9:00 PM", "10:00 PM", "11:00 PM"])
        #expect(at(23) == ["11:00 PM"])
        #expect(at(23 + 59.0 / 60) == ["11:00 PM"])
        #expect(at(23 + 59.0 / 60, hours(from: denverMidnight, count: 48)) == ["11:00 PM", "12:00 AM", "1:00 AM", "2:00 AM"])
        #expect(at(24.5) == nil, "past the data's last hour: no strip")
        let twoDays = hours(from: denverMidnight, count: 48)
        #expect(at(21, twoDays) == ["9:00 PM", "10:00 PM", "11:00 PM", "12:00 AM"])
        #expect(at(23.5, twoDays) == ["11:00 PM", "12:00 AM", "1:00 AM", "2:00 AM"])
    }

    /// A place in another zone: its hours are named on its own clock. At 9 PM in Los Angeles (10 PM in Denver) the Pacific day's list gives
    /// "9:00 PM" to "11:00 PM", and the Denver day's list at the same instant "10:00 PM" and "11:00 PM". Breaks if the strip uses the
    /// device's zone or counts hours by clock time instead of by instant.
    @Test func theStripAtAPlaceInAnotherZone() {
        let instant = pacificMidnight.addingTimeInterval(21 * 3600)
        #expect(times(LightHereHours.columns(from: hours(from: pacificMidnight), at: instant, zone: pacific, locale: english))
                == ["9:00 PM", "10:00 PM", "11:00 PM"])
        #expect(times(LightHereHours.columns(from: hours(from: denverMidnight), at: instant, zone: denver, locale: english))
                == ["10:00 PM", "11:00 PM"])
    }

    /// Never another day's hours and never a hole: tomorrow's list (a selected day that is not today), yesterday's, an empty one, and a
    /// list without the 8 PM hour, which stops the strip at 7 PM. Breaks if the strip shows a list that does not start at the hour now is
    /// in, or steps over a missing hour.
    @Test func theStripIsNeverAnotherDaysOrAcrossAGap() {
        let morning = denverMidnight.addingTimeInterval(6 * 3600)
        #expect(LightHereHours.columns(from: hours(from: denverMidnight.addingTimeInterval(86_400)), at: morning, zone: denver, locale: english) == nil)
        #expect(LightHereHours.columns(from: hours(from: denverMidnight.addingTimeInterval(-86_400)), at: morning, zone: denver, locale: english) == nil)
        #expect(LightHereHours.columns(from: [], at: morning, zone: denver, locale: english) == nil)
        let gap = hours(from: denverMidnight, skipping: [20])
        #expect(times(LightHereHours.columns(from: gap, at: denverMidnight.addingTimeInterval(19 * 3600), zone: denver, locale: english)) == ["7:00 PM"])
    }

    /// Each column has a fixed quarter of the width from the leading edge. The first hour's frame is the same with four,
    /// two and one hours left (7, 10 and 11 PM), the second's the same with four and two, and the four quarters are equal. Breaks if a
    /// short strip stretches or centres its hours.
    @Test func aShortStripKeepsEachHourInItsQuarter() async throws {
        let day = hours(from: denverMidnight)
        func frames(at h: Double) async throws -> LayoutProbe {
            let now = denverMidnight.addingTimeInterval(h * 3600)
            let columns = try #require(LightHereHours.columns(from: day, at: now, zone: denver, locale: english))
            return try await CostsSnapshot.frames(LightHereHours(columns: columns), width: 375)
        }
        let four = try await frames(at: 19), two = try await frames(at: 22), one = try await frames(at: 23)
        let first = try #require(four.frame("go.lightHere.hour.0")), second = try #require(four.frame("go.lightHere.hour.1"))
        #expect(two.frame("go.lightHere.hour.0") == first && one.frame("go.lightHere.hour.0") == first, "the first hour stands still")
        #expect(two.frame("go.lightHere.hour.1") == second && two.frame("go.lightHere.hour.2") == nil && one.frame("go.lightHere.hour.1") == nil)
        let widths = (0..<4).compactMap { four.frame("go.lightHere.hour.\($0)")?.width }
        #expect(widths.count == 4 && widths.allSatisfy { abs($0 - first.width) < 0.5 } && first.minX < 0.5,
                "four equal quarters from the leading edge")
    }

    /// The shared column's proof, column by column: every hour of the fixture's day, and synthetic hours at each cloud threshold and
    /// on both sides of it, with a missing cloud, temperature and wind, in a 12- and a 24-hour clock, read as module 7 read them before the
    /// move (`PlaceModules.swift` before the move, lines 395-398 and `cloudSymbol` at 416-422, copied here as the oracle), and each
    /// symbol is the one named. Breaks on any change to a moved expression: a threshold, a symbol, a format, either dash.
    @Test func module7sColumnsAreItsOldReading() async {
        let conditions = await LightHereConditions.model(.ahead), zone = conditions.place.timeZone
        func cloudSymbol(_ h: HourRow) -> String {
            switch h.cloudTotal ?? 0 {
            case ..<0.25: "sun.max"
            case ..<0.6: "cloud.sun"
            default: "cloud"
            }
        }
        let at = denverMidnight
        let synthetic: [(HourRow, String)] = [
            (HourRow(time: at, tempC: 10, cloudTotal: nil, windMs: 3), "sun.max"),
            (HourRow(time: at, tempC: 10, cloudTotal: 0, windMs: 3), "sun.max"),
            (HourRow(time: at, tempC: 10, cloudTotal: 0.2499, windMs: 3), "sun.max"),
            (HourRow(time: at, tempC: 10, cloudTotal: 0.25, windMs: 3), "cloud.sun"),
            (HourRow(time: at, tempC: 10, cloudTotal: 0.5999, windMs: 3), "cloud.sun"),
            (HourRow(time: at, tempC: 10, cloudTotal: 0.6, windMs: 3), "cloud"),
            (HourRow(time: at, tempC: 10, cloudTotal: 1, windMs: 3), "cloud"),
            (HourRow(time: at, tempC: nil, cloudTotal: 0.1, windMs: 3), "sun.max"),
            (HourRow(time: at, tempC: 10, cloudTotal: 0.1, windMs: nil), "sun.max"),
        ]
        #expect(!conditions.hours.isEmpty)
        for locale in [english, Locale(identifier: "en_US@hours=h23")] {
            for h in conditions.hours + synthetic.map(\.0) {
                let column = HourByHourColumn(h, zone: zone, locale: locale)
                #expect(column.id == h.time && column.time == TimeText.time(h.time, in: zone, locale: locale) && column.symbol == cloudSymbol(h))
                #expect(column.temperature == (h.tempC.map { NumberText.temperature(celsius: $0, locale: locale) } ?? "–"))
                #expect(column.wind == (h.windMs.map { NumberText.wind(metersPerSecond: $0, locale: locale) } ?? "–"))
            }
        }
        for (h, symbol) in synthetic { #expect(HourByHourColumn(h, zone: zone, locale: english).symbol == symbol, "\(String(describing: h.cloudTotal))") }
        #expect(HourByHourColumn(synthetic[7].0, zone: zone, locale: english).temperature == "–")
        #expect(HourByHourColumn(synthetic[8].0, zone: zone, locale: english).wind == "–")
    }
}

extension CostsReferenceTests {
    /// Go's form with the strip: the fixture at 6:00 AM, "6:00 AM" to "9:00 AM" under today's bar, the now tick at 6 AM.
    @Test func lightHereGoHours() async throws {
        let conditions = await LightHereConditions.model(.ahead), now = LightHereConditions.morning
        let view = LightHereView(NextLightValues(conditions: conditions, now: now, locale: english, isNarrow: false, isSample: false),
                                 place: "Mesa Arch",
                                 hours: LightHereHours.columns(from: conditions.hours, at: now, zone: conditions.place.timeZone, locale: english))
        try await CostsSnapshot.assertMatches(view, name: "light-here-go-hours")
    }

    /// A short strip: the fixture at 10:00 PM with Tuesday not held, two columns, "10:00 PM" and "11:00 PM", in the first two
    /// quarters, the other two empty. Above it module 3 is about Tuesday's sunrise (today's window is over): "Sunrise in 9 h 26 min",
    /// "tomorrow, Tue, Oct 13", Tuesday's bar with no now tick, and no score words, for Tuesday's forecast is not held.
    @Test func lightHereGoHoursLate() async throws {
        let tenPM = LightHereConditions.morning.addingTimeInterval(16 * 3600)
        let conditions = await LightHereConditions.model(.after, at: tenPM)
        let view = LightHereView(NextLightValues(conditions: conditions, now: tenPM, locale: english, isNarrow: false, isSample: false),
                                 place: "Mesa Arch",
                                 hours: LightHereHours.columns(from: conditions.hours, at: tenPM, zone: conditions.place.timeZone, locale: english))
        try await CostsSnapshot.assertMatches(view, name: "light-here-go-hours-late")
    }
}
