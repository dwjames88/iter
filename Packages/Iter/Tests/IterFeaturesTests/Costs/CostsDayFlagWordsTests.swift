import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// A day flag's words in their one home (`DayPaneFlag.shown` and `.spoken`): every kind, shown and spoken, with stub
/// clocks standing in for the Day pane's and Siri's, so only the composition is under test. DESIGN 2.5's sentences word for word.
@MainActor
@Suite struct CostsDayFlagWordsTests {
    nonisolated private static let denver = TimeZone(identifier: "America/Denver")!
    nonisolated private static let freedAt = Date(timeIntervalSince1970: 1_781_362_800), dayStartAt = Date(timeIntervalSince1970: 1_781_359_200)
    private static let noRest = DayPaneFlag.NoRest(freedAt: freedAt, freed: .arrival, against: .dayStart, againstAt: dayStartAt, zone: denver)
    private static let en = Locale(identifier: "en_US")

    /// The caller's clocks, stubbed: what a time reads is the caller's; the flag only places it. Nonisolated, so they pass as plain
    /// function values from this main-actor suite.
    nonisolated private static func instant(_ date: Date, _ zone: TimeZone) -> String {
        zone == denver ? (date == freedAt ? "9:00 AM" : date == dayStartAt ? "8:00 AM" : "?") : "wrong zone"
    }
    nonisolated private static func wallTime(_ time: LocalTime) -> String {
        switch time {
        case LocalTime(hour: 8, minute: 0): "8:00 AM"
        case LocalTime(hour: 22, minute: 0): "10:00 PM"
        default: "?"
        }
    }

    private func shown(_ flag: DayPaneFlag, _ locale: Locale = en) -> (title: String, detail: String?) {
        flag.shown(instant: Self.instant, wallTime: Self.wallTime, locale: locale)
    }

    private func spoken(_ flag: DayPaneFlag) -> String { flag.spoken(instant: Self.instant, wallTime: Self.wallTime) }

    /// Every kind, shown and spoken. DESIGN 2.5 Flags prints the measured range warning word for word, "No fuel stop for 312.4 mi · range
    /// about 290 mi"; the bound, "No fuel stop for at least 312 mi · range about 290 mi", and the folded note come from
    /// the same `CostsWords` templates.
    @Test func everyKindShownAndSpoken() {
        let cases: [(DayPaneFlag, String, String?, String)] = [
            (.doesNotFit, "Does not fit", nil, "Does not fit"),
            (.noRest(Self.noRest), "No rest", "Arrives 9:00 AM, after the 8:00 AM day start", "No rest, Arrives 9:00 AM, after the 8:00 AM day start"),
            (.leavesBeforeDayStart(LocalTime(hour: 8, minute: 0)), "Leaves before 8:00 AM", nil, "Leaves before 8:00 AM"),
            (.overDrivingLimit(minutes: 480), "Over 8\u{00A0}h of driving", nil, "Over 8 hours of driving"),
            (.overDrivingLimit(minutes: 510), "Over 8\u{00A0}h 30\u{00A0}min of driving", nil, "Over 8 hours 30 minutes of driving"),
            (.noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .fuel), "No fuel stop for 312.4 mi · range about 290 mi", nil,
             "No fuel stop for 312.4 miles, range about 290 miles"),
            (.noFuelStop(.atLeast(whole: 312), range: 290, unit: .miles, refill: .fuel), "No fuel stop for at least 312 mi · range about 290 mi",
             nil, "No fuel stop for at least 312 miles, range about 290 miles"),
            // An electric trip's warning names its own refill: the same figures, "charging" for "fuel".
            (.noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .charge),
             "No charging stop for 312.4 mi · range about 290 mi", nil, "No charging stop for 312.4 miles, range about 290 miles"),
            (.noFuelStop(.atLeast(whole: 312), range: 290, unit: .miles, refill: .charge),
             "No charging stop for at least 312 mi · range about 290 mi", nil, "No charging stop for at least 312 miles, range about 290 miles"),
            (.arrivesAfterLatest(LocalTime(hour: 22, minute: 0)), "Arrives after 10:00 PM", nil, "Arrives after 10:00 PM"),
            (.noPlaceToStay, "No place to stay", nil, "No place to stay"),
            (.drivesEstimated(fuelRangeNotChecked: false), "Drives estimated", nil, "Drives estimated"),
            (.drivesEstimated(fuelRangeNotChecked: true), "Drives estimated · fuel range not checked", nil,
             "Drives estimated, fuel range not checked"),
            // A later day of a stretch the check could not vouch for, whose own drives are measured.
            (.fuelRangeNotChecked, "Fuel range not checked · an earlier drive is estimated", nil,
             "Fuel range not checked, an earlier drive is estimated"),
        ]
        for (flag, title, detail, sentence) in cases {
            let words = shown(flag)
            #expect(words.title == title && words.detail == detail, "\(flag)")
            #expect(spoken(flag) == sentence, "\(flag)")
        }
    }

    /// The measured and the at-least forms in kilometres, and a figure that needs grouping: shown grouped by the locale, spoken in plain
    /// digits.
    @Test func measuredAndAtLeastInEitherUnitWithGrouping() {
        let measured = DayPaneFlag.noFuelStop(.measured(tenths: 5028), range: 467, unit: .kilometers, refill: .fuel)
        #expect(shown(measured).title == "No fuel stop for 502.8 km · range about 467 km")
        // The measured branch takes the locale too: de_DE writes the tenth with a comma.
        #expect(shown(measured, Locale(identifier: "de_DE")).title == "No fuel stop for 502,8 km · range about 467 km")
        #expect(spoken(measured) == "No fuel stop for 502.8 kilometers, range about 467 kilometers")
        let atLeast = DayPaneFlag.noFuelStop(.atLeast(whole: 1050), range: 1000, unit: .kilometers, refill: .fuel)
        #expect(shown(atLeast).title == "No fuel stop for at least 1,050 km · range about 1,000 km")
        #expect(spoken(atLeast) == "No fuel stop for at least 1,050 kilometers, range about 1,000 kilometers")
        #expect(shown(atLeast, Locale(identifier: "de_DE")).title == "No fuel stop for at least 1.050 km · range about 1.000 km")
    }

    /// The folded note: a day whose costs say "Drives estimated" and whose range check says "not checked" shows ONE note, in its folded
    /// words (`DayPaneFlag.forDay`, then these words).
    @Test func theFoldedNoteReadsAsOne() throws {
        let montana = CostsPreviewData.montana()
        let model = CostsModelFixture.model(montana, store: CostsModelFixture.store(montana))
        var costs = try #require(model.days.first)
        costs.drivesEstimated = true
        let schedule = DayScheduleFacts(dayIndex: 0, date: LocalDay(year: 2027, month: 6, day: 12), routeFrom: nil, routeTo: nil, leave: nil,
                                        leaveZone: nil, arrive: nil, arriveZone: nil, arriveIsAbout: false, stops: 0, skipped: 0, flags: [])
        let flags = DayPaneFlag.forDay(schedule, costs, fuelRange: [.drivesEstimated(fuelRangeNotChecked: true)])
        #expect(flags.map { shown($0).title } == ["Drives estimated · fuel range not checked"])
        #expect(flags.map { spoken($0) } == ["Drives estimated, fuel range not checked"])
        // The same day with its own drives measured: its own note, from either form the range check sends.
        costs.drivesEstimated = false
        for unvouched: DayPaneFlag in [.fuelRangeNotChecked, .drivesEstimated(fuelRangeNotChecked: true)] {
            let measured = DayPaneFlag.forDay(schedule, costs, fuelRange: [unvouched])
            #expect(measured.map { shown($0).title } == ["Fuel range not checked · an earlier drive is estimated"], "\(unvouched)")
            #expect(measured.map { spoken($0) } == ["Fuel range not checked, an earlier drive is estimated"], "\(unvouched)")
        }
    }
}
