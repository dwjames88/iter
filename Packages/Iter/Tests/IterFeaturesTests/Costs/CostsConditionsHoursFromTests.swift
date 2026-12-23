import Foundation
import Testing
import IterConditions
import IterModel
@testable import IterFeatures

/// `ConditionsModel.hours(from:)`, the forecast's hourly rows from the hour an instant is in onward, into the next day when the
/// feed already holds that day's state. On the conditions fixture (Mesa Arch, `ConditionsFixtures`: its forecast runs from Mon, Oct 12,
/// 2026, 6:00 AM MDT), at 6 PM, 10 PM and 11:30 PM, each with and without Tuesday's state held, and at a place on Pacific time. Each test
/// names its breakage.
@MainActor
@Suite struct CostsConditionsHoursFromTests {
    let today = ConditionsFixtures.today
    var tomorrow: LocalDay { today.adding(days: 1) }

    /// The fixture's model at `clock`, started (its selected day is the clock's), with the day's state held and, when asked, the next
    /// day's. The model's own start runs its first read synchronously, so `hours` is the selected day's when this returns.
    func make(at clock: Date, nextDayHeld: Bool, place: Place = ConditionsFixtures.place) -> (model: ConditionsModel, feed: FakeConditionsFeed) {
        let feed = FakeConditionsFeed(), day = LocalDay(clock, in: place.timeZone)
        feed.set(.ready(ConditionsFixtures.report(day: day, place: place)), place: place.id, day: day)
        if nextDayHeld { feed.set(.ready(ConditionsFixtures.report(day: day.adding(days: 1), place: place)), place: place.id, day: day.adding(days: 1)) }
        let model = ConditionsModel(place: place, feed: feed, now: { clock })
        model.start()
        return (model, feed)
    }

    /// `h` hours after the fixture day's midnight in its zone (Denver).
    func clock(_ h: Double) -> Date { today.start(in: ConditionsFixtures.zone).addingTimeInterval(h * 3600) }

    /// The rows the model shows for `day` when that day is selected: what module 7 draws for it.
    func selectedDayRows(_ day: LocalDay, feed: FakeConditionsFeed, place: Place = ConditionsFixtures.place) -> [HourRow] {
        let model = ConditionsModel(place: place, feed: feed, now: { ConditionsFixtures.now }, selectedDay: day)
        model.start()
        return model.hours
    }

    /// At 6 PM, 10 PM and 11:30 PM: the hour the clock is in first, then each hour to the day's last; with Tuesday held, Tuesday's 24 hours
    /// after them; every row the one the model shows for its own day. Breaks if the accessor drops the current hour, stops at midnight when
    /// the next day is held, runs on when it is not, or builds a row differently from `hours`.
    @Test(arguments: [(18.0, 6), (22.0, 2), (23.5, 1)])
    func fromTheHourTheClockIsIn(at hour: Double, leftToday: Int) {
        for nextDayHeld in [false, true] {
            let (model, feed) = make(at: clock(hour), nextDayHeld: nextDayHeld)
            let rows = model.hours(from: clock(hour))
            #expect(rows.count == leftToday + (nextDayHeld ? 24 : 0), "\(hour) h, Tuesday held: \(nextDayHeld)")
            #expect(rows.first?.time == clock(hour.rounded(.down)), "the hour the clock is in")
            #expect(zip(rows, rows.dropFirst()).allSatisfy { $1.time == $0.time.addingTimeInterval(3600) }, "one hour after another")
            #expect(Array(rows.prefix(leftToday)) == Array(model.hours.suffix(leftToday)), "today's rows are `hours`' own")
            if nextDayHeld { #expect(Array(rows.dropFirst(leftToday)) == selectedDayRows(tomorrow, feed: feed), "Tuesday's are its own day's") }
        }
    }

    /// A read only: no request to the feed, and `hours`, `selectedDay` and the status are as they were. Breaks if the accessor asks for a
    /// day or moves the model.
    @Test func itAsksForNothingAndChangesNothing() {
        let (model, feed) = make(at: clock(22), nextDayHeld: false)
        let requests = feed.requests, hours = model.hours, selected = model.selectedDay, status = model.status
        for instant in [clock(18), clock(22), clock(23.5), clock(30)] { _ = model.hours(from: instant) }
        #expect(feed.requests == requests && model.hours == hours && model.selectedDay == selected && model.status == status)
    }

    /// Nothing held for the instant's own day gives nothing, even when the next day is held: the rows never start later than the hour the
    /// instant is in. Breaks if the accessor skips to a later day.
    @Test func nothingForADayNotHeld() {
        let (model, _) = make(at: clock(22), nextDayHeld: true)
        #expect(model.hours(from: clock(24 + 24 + 6)).isEmpty, "Wednesday is not held")
        let feed = FakeConditionsFeed(), tenPM = clock(22)
        feed.set(.ready(ConditionsFixtures.report(day: tomorrow)), day: tomorrow)
        #expect(ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { tenPM }).hours(from: tenPM).isEmpty, "Monday is not held")
    }

    /// A night the clocks go back (Sun, Nov 1, 2026, 2:00 AM MDT to 1:00 AM MST), a series laid over Saturday to Monday: at 10 PM on
    /// Saturday with Sunday held, the rows run 10 PM, 11 PM, then Sunday's 25 hours, one after another, the 1 AM hour twice. Breaks if
    /// the accessor counts a day as 24 hours or cuts it by clock time.
    @Test func aNightTheClocksGoBack() {
        let zone = ConditionsFixtures.zone, saturday = LocalDay(year: 2026, month: 10, day: 31), sunday = saturday.adding(days: 1)
        let tenPM = saturday.start(in: zone).addingTimeInterval(22 * 3600)
        let series = ConditionsFixtures.series(from: saturday.start(in: zone), hours: 72)
        let feed = FakeConditionsFeed()
        for day in [saturday, sunday] {
            var report = ConditionsFixtures.report(day: day)
            report.forecast = .fresh(Sourced(value: series, provenance: ConditionsFixtures.provenance()))
            feed.set(.ready(report), day: day)
        }
        let rows = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { tenPM }).hours(from: tenPM)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        #expect(rows.count == 2 + 25 && rows.first?.time == tenPM)
        #expect(zip(rows, rows.dropFirst()).allSatisfy { $1.time == $0.time.addingTimeInterval(3600) })
        #expect(rows.filter { calendar.component(.hour, from: $0.time) == 1 }.count == 2, "1 AM twice")
    }

    /// A place on Pacific time: its days are its own. At 11:30 PM PDT (12:30 AM MDT on Tuesday) the rows start at 11:00 PM PDT on Monday,
    /// then run into Pacific Tuesday when it is held. Breaks if the accessor takes the day from another zone.
    @Test func aPlaceInAnotherZone() {
        var place = ConditionsFixtures.place
        place.timeZoneIdentifier = "America/Los_Angeles"
        let monday = LocalDay(year: 2026, month: 10, day: 12), elevenPM = monday.start(in: place.timeZone).addingTimeInterval(23 * 3600)
        let instant = elevenPM.addingTimeInterval(30 * 60)
        #expect(LocalDay(instant, in: place.timeZone) == monday && LocalDay(instant, in: ConditionsFixtures.zone) == monday.adding(days: 1))
        for nextDayHeld in [false, true] {
            let (model, _) = make(at: instant, nextDayHeld: nextDayHeld, place: place)
            let rows = model.hours(from: instant)
            #expect(rows.first?.time == elevenPM && rows.count == 1 + (nextDayHeld ? 24 : 0), "Tuesday held: \(nextDayHeld)")
        }
    }
}
