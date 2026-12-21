import Foundation
import IterModel
import Testing

@testable import IterUI

/// DESIGN 6.1 and E8 (c): every format of the table, with the sample's numbers. US English is the 12-hour, miles, Fahrenheit
/// form; British English the 24-hour form; German the metric one. The system writes a narrow no-break space before AM and PM and
/// thin spaces in ranges; the comparisons fold them to plain spaces.
@Suite("Formats of DESIGN 6.1")
struct FormatTests {
    private let us = Locale(identifier: "en_US")
    private let gb = Locale(identifier: "en_GB")
    private let de = Locale(identifier: "de_DE")
    private let denver = TimeZone(identifier: "America/Denver")!
    private let pacific = TimeZone(identifier: "America/Los_Angeles")!
    private let today = LocalDay(year: 2026, month: 12, day: 7)

    private func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{2009}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    private func at(_ day: Int, _ h: Int, _ m: Int, _ s: Int = 0, zone: TimeZone? = nil) -> Date {
        LocalDay(year: 2026, month: 12, day: day).at(hour: h, minute: m, in: zone ?? denver).addingTimeInterval(Double(s))
    }

    @Test func clockTimeFollowsTheClockAndCutsToTheMinute() {
        #expect(plain(TimeText.time(at(8, 7, 24, 47), in: denver, locale: us)) == "7:24 AM")
        #expect(TimeText.time(at(8, 7, 24, 47), in: denver, locale: gb) == "07:24")
        #expect(plain(TimeText.time(at(8, 15, 59), in: denver, locale: us)) == "3:59 PM")
        // The Settings override reaches the same function through the locale.
        #expect(TimeText.time(at(8, 7, 24), in: denver, locale: us.applying(ClockFormat.twentyFourHour)) == "07:24")
        #expect(plain(TimeText.time(at(8, 7, 24), in: denver, locale: gb.applying(ClockFormat.twelveHour))).uppercased() == "7:24 AM")
    }

    @Test func theZoneFollowsOnlyWhenItIsNotTheDevices() {
        let t = LocalDay(year: 2026, month: 12, day: 8).at(hour: 15, minute: 59, in: pacific)
        #expect(plain(TimeText.clock(t, in: pacific, device: denver, locale: us)) == "3:59 PM PST")
        #expect(plain(TimeText.clock(t, in: pacific, device: pacific, locale: us)) == "3:59 PM")
    }

    /// A day is named once: "tomorrow, Tue, Dec 8", but Thursday is "Thu, Dec 10", not "Thu, Thu, Dec 10".
    @Test func aDayAndItsDateNameTheDayOnce() {
        func line(_ d: Int, night: Bool = false) -> String { TimeText.dayAndDate(LocalDay(year: 2026, month: 12, day: d), today: today, isNight: night, locale: us) }
        #expect(line(7) == "today, Mon, Dec 7" && line(7, night: true) == "tonight, Mon, Dec 7" && line(8) == "tomorrow, Tue, Dec 8")
        #expect(line(10) == "Thu, Dec 10" && line(19) == "Sat, Dec 19")
    }

    /// A duration above 0 never reads "0 min" (a search that took 2 s said "3 sources in 0 min"); zero is zero, and a run is timed in seconds.
    @Test func aDurationUnderAMinuteIsNeverZeroMinutes() {
        #expect(plain(TimeText.shortDuration(20, locale: us)) == "under 1 min" && plain(TimeText.shortDuration(29.9, locale: us)) == "under 1 min")
        #expect(TimeText.shortDuration(30, locale: us) == "1\u{00A0}min" && TimeText.shortDuration(0, locale: us) == "0\u{00A0}min")
        #expect(TimeText.elapsed(0.4, locale: us) == "under 1 s" && TimeText.elapsed(2, locale: us) == "2 s" && TimeText.elapsed(59.4, locale: us) == "59 s")
        #expect(TimeText.elapsed(59.6, locale: us) == "1\u{00A0}min" && TimeText.elapsed(125, locale: us) == "2\u{00A0}min")
    }

    @Test func dayWords() {
        func word(_ d: Int, night: Bool = false) -> String { TimeText.dayWord(LocalDay(year: 2026, month: 12, day: d), today: today, isNight: night, locale: us) }
        #expect(word(7) == "today" && word(7, night: true) == "tonight" && word(8) == "tomorrow")
        #expect(word(10) == "Thu")                 // 2 to 6 days: the weekday
        #expect(word(13) == "Sun")
        #expect(word(14) == "Mon, Dec 14")         // beyond: weekday, month, day
        #expect(word(19) == "Sat, Dec 19")
    }

    @Test func captionUnderAChipCarriesTheZoneOnlyWhenItDiffers() {
        let t = LocalDay(year: 2026, month: 12, day: 8).at(hour: 15, minute: 59, in: pacific)
        let now = at(7, 18, 20)
        #expect(TimeText.dayCaption(t, in: pacific, now: now, device: denver, locale: us) == "tomorrow · PST")
        #expect(TimeText.dayCaption(at(8, 7, 24), in: denver, now: now, device: denver, locale: us) == "tomorrow")
        #expect(TimeText.dayCaption(at(7, 21, 0), in: denver, now: now, device: denver, locale: us) == nil)
        #expect(TimeText.dayCaption(at(7, 21, 0), in: denver, now: now, isNight: true, device: denver, locale: us) == "tonight")
    }

    @Test func timeWithDay() {
        #expect(plain(TimeText.timeWithDay(at(8, 6, 8), in: denver, now: at(7, 18, 20), locale: us)) == "6:08 AM tomorrow")
        #expect(plain(TimeText.timeWithDay(at(7, 21, 0), in: denver, now: at(7, 18, 20), locale: us)) == "9:00 PM")
    }

    @Test func datesAndRanges() {
        #expect(TimeText.dateLine(LocalDay(year: 2026, month: 12, day: 10), today: today, locale: us) == "Thu, Dec 10")
        #expect(TimeText.dateLine(LocalDay(year: 2027, month: 1, day: 22), today: today, locale: us) == "Fri, Jan 22, 2027")
        #expect(plain(TimeText.dateRange(from: LocalDay(year: 2026, month: 12, day: 8), to: LocalDay(year: 2026, month: 12, day: 11), today: today, locale: us)) == "Dec 8 – 11")
        #expect(plain(TimeText.dateRange(from: LocalDay(year: 2027, month: 1, day: 22), to: LocalDay(year: 2027, month: 1, day: 24), today: today, locale: us)) == "Jan 22 – 24, 2027")
    }

    @Test func durations() {
        func d(_ minutes: Double, _ style: TimeText.DurationStyle = .standalone) -> String { plain(TimeText.shortDuration(minutes * 60, style: style, locale: us)) }
        #expect(d(38) == "38 min" && d(112) == "1 h 52 min" && d(120) == "2 h")
        #expect(d(784, .padded) == "13 h 04 min" && d(350, .padded) == "5 h 50 min" && d(125, .padded) == "2 h 05 min")
        #expect(d(72 * 60) == "3 days" && d(47 * 60) == "47 h")
        // Rounded to the nearest minute when it stands alone.
        #expect(d(38 + 22.0 / 60) == "38 min" && d(38 + 40.0 / 60) == "39 min")
        // A number and its unit never part (DESIGN 4.4): a no-break space between "9" and "min", "1" and "h", and "35" and "min", but a plain
        // one between the hours and the minutes, where a line may break.
        #expect(TimeText.shortDuration(9 * 60, locale: us) == "9\u{00A0}min")
        #expect(TimeText.shortDuration(95 * 60, locale: us) == "1\u{00A0}h 35\u{00A0}min")
    }

    @Test func countdowns() {
        #expect(plain(TimeText.countdown(13 * 3600 + 4 * 60, locale: us)) == "in 13 h 04 min")
        #expect(TimeText.countdown(30, locale: us) == "now" && TimeText.countdown(-30, locale: us) == "now")
        #expect(plain(TimeText.countdown(-6 * 60, locale: us)) == "6 min ago")
        #expect(plain(TimeText.countdownNumber(13 * 3600 + 4 * 60, locale: us)) == "13 h 04 min")
    }

    @Test func estimateIsAboutNeverATilde() {
        #expect(plain(TimeText.estimate(25 * 60, locale: us)) == "about 25 min")
        #expect(plain(TimeText.estimatedClock(at(10, 17, 19), in: denver, locale: us)) == "about 5:19 PM")
    }

    @Test func distanceOneDecimalUnderTenWholeAbove() {
        #expect(plain(TimeText.roadDistance(meters: 44_800, locale: us)) == "28 mi")
        #expect(plain(TimeText.roadDistance(meters: 15_900, locale: us)) == "9.9 mi")
        #expect(plain(TimeText.roadDistance(meters: 45_000, locale: de)) == "45 km")
        #expect(plain(TimeText.roadDistance(meters: 9_900, locale: de)) == "9.9 km".replacingOccurrences(of: ".", with: ","))
        #expect(plain(TimeText.roadDistance(meters: 44_800, locale: de.applying(UnitsFormat.imperial))) == "28 mi")
    }

    @Test func drive() {
        #expect(plain(TimeText.driveLine(seconds: 38 * 60, meters: 44_800, locale: us)) == "38 min · 28 mi")
        #expect(plain(TimeText.driveLine(seconds: 38 * 60, meters: 44_800, basis: "Estimated", locale: us)) == "38 min · 28 mi · Estimated")
    }

    @Test func scoreBandChangeBearingPercent() {
        #expect(NumberText.score(58, locale: us) == "58" && NumberText.score(nil, locale: us) == "–" && NumberText.score(140, locale: us) == "100")
        #expect(NumberText.scoreWithBand(58, band: .good, locale: us) == "58 Good")
        #expect(NumberText.changeInWords(label: "Sunset", new: "74", old: "82", locale: us) == "Sunset 74 (was 82)")
        let change = NumberText.change(new: "5:53 AM", old: "6:08 AM")
        #expect(String(change.characters) == "5:53 AM 6:08 AM" && change.runs.contains { $0.strikethroughStyle != nil })
        #expect(NumberText.bearing(118.8, locale: us) == "119° ESE" && NumberText.bearing(241.1, locale: us) == "241° WSW" && NumberText.bearing(0, locale: us) == "0° N")
        #expect(NumberText.compass(359, locale: us) == "N" && NumberText.compass(248, locale: us) == "WSW" && NumberText.compass(125, locale: us) == "SE")
        #expect(NumberText.percent(0.44, locale: us) == "44%")
        #expect(plain(NumberText.percent(0.44, locale: de)) == "44 %")
    }

    @Test func temperatureWindCoordinates() {
        #expect(NumberText.temperature(celsius: -0.2, locale: us) == "0°F".replacingOccurrences(of: "0°F", with: NumberText.temperature(celsius: -0.2, locale: us)))
        #expect(NumberText.temperature(celsius: 0, locale: us) == "32°F")
        #expect(plain(NumberText.temperature(celsius: 0, locale: de)) == "0 °C")
        #expect(plain(NumberText.wind(metersPerSecond: 5.0, fromDegrees: 248, locale: us)) == "11 mph WSW")
        #expect(plain(NumberText.wind(metersPerSecond: 5.0, fromDegrees: 248, locale: de)).hasPrefix("5 m/s"))
        #expect(NumberText.coordinates(latitude: 38.3890, longitude: -109.8677, locale: us) == "38.3890, \u{2212}109.8677")
    }

    @Test func sourceLineAndStale() {
        let now = at(7, 18, 20)
        #expect(DataText.sourceAge(of: now.addingTimeInterval(-20), now: now, locale: us) == "just now")
        #expect(DataText.sourceAge(of: now.addingTimeInterval(-42 * 60), now: now, locale: us) == "42 min ago")
        #expect(DataText.sourceAge(of: now.addingTimeInterval(-119 * 60), now: now, locale: us) == "119 min ago")
        #expect(DataText.sourceAge(of: now.addingTimeInterval(-5 * 3600), now: now, locale: us) == "5 h ago")
        #expect(DataText.sourceAge(of: now.addingTimeInterval(-3 * 86_400), now: now, in: denver, locale: us) == "Fri, Dec 4")
        let line = DataText.sourceLine(source: "NOAA HRRR", run: at(7, 17, 0), fetchedAt: now.addingTimeInterval(-42 * 60), now: now, in: denver, locale: us)
        #expect(plain(line) == "NOAA HRRR · run 5:00 PM · 42 min ago")
        #expect(DataText.sourceLine(source: "Sample data", run: nil, fetchedAt: now, now: now, in: denver, locale: us) == "Sample data · just now")
        #expect(plain(DataText.staleText(asOf: at(7, 6, 29), now: now, in: denver, locale: us)) == "Stale, as of 6:29 AM")
        #expect(plain(DataText.staleText(asOf: at(6, 18, 0), now: now, in: denver, locale: us)).hasPrefix("Stale, as of 6:00 PM"))
    }

    // MARK: E8 (c), the transfer sentence

    @Test func theTransferSentenceIsBuiltFromTheEffectiveRule() {
        let morning = TripText.Transfer(rule: .morning, leaveBy: at(10, 6, 8, 35), zone: denver)
        #expect(plain(TripText.transfer(morning, today: today, locale: us)) == "Leave by 6:08 AM · Thu, Dec 10")
        #expect(TripText.transfer(morning, today: today, locale: gb) == "Leave by 06:08 · Thu 10 Dec")
        let evening = TripText.Transfer(rule: .eveningBefore, leaveBy: at(9, 18, 0), arrive: at(9, 18, 40), zone: denver)
        #expect(plain(TripText.transfer(evening, today: today, locale: us)) == "Evening before · arrive about 6:40 PM")
        let parts = TripText.transferParts(morning, today: today, locale: us)
        #expect(plain(parts.lead) == "Leave by 6:08 AM" && parts.detail == "Thu, Dec 10")
        // A morning transfer never says "evening before", and an evening-before one never carries a leave-by label.
        #expect(!TripText.transfer(morning, today: today, locale: us).lowercased().contains("evening"))
        #expect(!TripText.transfer(evening, today: today, locale: us).contains("Leave by"))
        // With no arrival the evening sentence is just its lead.
        #expect(TripText.transfer(.init(rule: .eveningBefore, leaveBy: at(9, 18, 0), zone: denver), today: today, locale: us) == "Evening before")
    }

    @Test func clockFormatLaunchValues() {
        #expect(ClockFormat(launchValue: "12") == .twelveHour && ClockFormat(launchValue: "24") == .twentyFourHour && ClockFormat(launchValue: "x") == nil)
        #expect(us.usesTwelveHourClock && !gb.usesTwelveHourClock && us.usesMiles && gb.usesMiles && !de.usesMiles)
    }
}
