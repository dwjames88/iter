import Foundation
import Testing
import IterModel
import IterPlan
@testable import IterFeatures

// B2 item 4 (R10-10, FLAG-TEXT-INPUTS sections 1 to 3): the scheduler's five flags as `DayPaneFlag` values in `DayScheduleFacts.flags`,
// each with the instants and settings its words need, in the scheduler's order, built by no formatter. The worked examples are
// FLAG-TEXT-INPUTS' four hand checks and IterPlanTests' fixtures.

private let denver = TimeZone(identifier: "America/Denver")!
private let eightAM = LocalTime(hour: 8, minute: 0)
private let firstDay = LocalDay(year: 2027, month: 6, day: 12)

private func place(_ name: String, _ latitude: Double, _ zone: String = "America/Denver") -> Place {
    Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: -110), timeZoneIdentifier: zone, category: .landscape, origin: .user)
}

private func leg(_ a: Place, _ b: Place, minutes: Double) -> Leg {
    Leg(from: a.coordinate, to: b.coordinate, seconds: minutes * 60, meters: 50_000, isEstimate: false)
}

/// `hour:minute` on day `day` of the trip, on the clock of Denver.
private func at(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
    firstDay.adding(days: day).start(in: denver).addingTimeInterval(TimeInterval(hour * 3_600 + minute * 60 + second))
}

/// A trip and what is needed to ask for its facts.
private struct Plan {
    let trip: Trip
    let start: Place?
    let schedule: TripSchedule
    let settings: DaySettings

    init(_ stops: [Stop], start: Place? = nil, days: Int = 2, legs: [LegKey: Leg], windows: SessionWindows = [:],
         settings: DaySettings = DaySettings(start: eightAM)) {
        trip = Trip(name: "t", startDay: firstDay, dayCount: days, stops: stops, startPlaceID: start?.id)
        self.start = start
        self.settings = settings
        schedule = Scheduler().schedule(trip: trip, start: start, windows: windows, legs: legs, days: settings)
    }

    func facts(_ day: Int, settings other: DaySettings? = nil) -> DayScheduleFacts? {
        DayScheduleFacts.make(day: day, trip: trip, start: start, skipped: [], schedule: schedule, settings: other ?? settings)
    }
}

/// From home: a hotel (day 0) reached after `driveMinutes`, then on day 1 a fuel stop (30 min on, 10 there) and a waypoint due at `due`
/// (30 min on, an 8 min margin), with an 8:00 start. IterPlanTests' `lateHotel`.
private func lateHotel(due: String, driveMinutes: Double = 1_500, settings: DaySettings = DaySettings(start: eightAM)) -> (plan: Plan, hotel: Stop, fuel: Stop) {
    let home = place("home", 40.0)
    let hotel = Stop(place: place("hotel", 40.1), dayIndex: 0, session: .night, kind: .lodging)
    let fuel = Stop(place: place("fuel", 40.2), dayIndex: 1, session: .goldenMorning, dwellMinutes: 10, kind: .waypoint)
    let bound = Stop(place: place("due", 40.3), dayIndex: 1, session: .goldenMorning, fixedArrival: LocalTime(iso: due), kind: .waypoint)
    let legs = [LegKey(home.id, hotel.id): leg(home, hotel.place, minutes: driveMinutes), LegKey(hotel.id, fuel.id): leg(hotel.place, fuel.place, minutes: 30),
                LegKey(fuel.id, bound.id): leg(fuel.place, bound.place, minutes: 30)]
    return (Plan([hotel, fuel, bound], start: home, legs: legs, settings: settings), hotel, fuel)
}

@Suite("DayScheduleFacts.make: the scheduler's flags as values") struct DayPaneFlagsMakeTests {
    // MARK: No rest and Leaves before: FLAG-TEXT-INPUTS section 2's hand checks

    @Test func aHotelReachedAtNineAndAStopDueAtTenIsNoRestAgainstTheLeaveBy() throws {
        // "Arrives 9:00 AM, after the 8:34 AM leave-by": the hotel's arrival (an overnight lodging has no departure) against the leave-by
        // the run was timed back to, all on the hotel's clock.
        let (plan, _, _) = lateHotel(due: "10:00")
        let flags = try #require(plan.facts(1)).flags
        #expect(flags == [.noRest(.init(freedAt: at(1, 9, 0), freed: .arrival, against: .leaveBy, againstAt: at(1, 8, 34), zone: denver))])
    }

    @Test func dueAtNineTwentyTwoTheLeaveByIsBeforeTheStartButTheStartIsNotTheCause() throws {
        // The run is timed back to 7:56 AM, before the 8:00 start, and only No rest is raised: no "Leaves before" line.
        let (plan, _, _) = lateHotel(due: "09:22")
        #expect(try #require(plan.facts(1)).flags == [.noRest(.init(freedAt: at(1, 9, 0), freed: .arrival, against: .leaveBy, againstAt: at(1, 7, 56), zone: denver))])
    }

    @Test func dueAtNineBothHoldAndTheSchedulersOrderIsKept() throws {
        // Timed back to 7:34 AM: the hotel frees you after it (No rest) and the start could not make it either (Leaves before 8:00 AM).
        let (plan, _, _) = lateHotel(due: "09:00")
        let flags = try #require(plan.facts(1)).flags
        #expect(flags == [.noRest(.init(freedAt: at(1, 9, 0), freed: .arrival, against: .leaveBy, againstAt: at(1, 7, 34), zone: denver)),
                          .leavesBeforeDayStart(eightAM)])
        #expect(plan.schedule.dayFlags[1] == [.noRest, .beforeDayStart])
    }

    @Test func aNightEndingAfterTheStartIsNoRestAgainstTheDayStart() throws {
        // SPEC 5.10's Montana at 90,000 s: the lodge is reached at 9:00 AM on Sunday, an hour after Sunday's start, so Libby is left on arrival.
        let home = place("Great Falls", 47.5)
        let lodge = Stop(place: place("Whitefish", 48.4), dayIndex: 0, session: .night, kind: .lodging)
        let libby = Stop(place: place("Libby", 48.3), dayIndex: 1, session: .goldenMorning, dwellMinutes: 15, kind: .waypoint)
        let plan = Plan([lodge, libby], start: home, legs: [LegKey(home.id, lodge.id): leg(home, lodge.place, minutes: 1_500),
                                                            LegKey(lodge.id, libby.id): leg(lodge.place, libby.place, minutes: 97)])
        let flags = try #require(plan.facts(1)).flags
        #expect(flags == [.noRest(.init(freedAt: at(1, 9, 0), freed: .arrival, against: .dayStart, againstAt: at(1, 8, 0), zone: denver))])
        // Saturday has none, and neither flag is on a day that is not flagged.
        #expect(try #require(plan.facts(0)).flags.isEmpty)
    }

    @Test func aPreviousStopThatLeavesIsFreedAtItsDepartureAndAgainstTheLeaveBy() throws {
        // IterPlanTests' night-then-sunrise day: `a` frees you at 23:10:01 on the evening before, the fuel stop must be left by 22:18:30,
        // and an 8:00 start cannot make the sunrise stop either: the drive does not fit (23:10 is after 22:18), "Leaves 11:10 PM, after the
        // 10:18 PM leave-by", then "Leaves before 8:00 AM".
        let a = Stop(place: place("a", 40.0), dayIndex: 0, session: .night)
        let fuel = Stop(place: place("fuel", 40.5), dayIndex: 1, session: .goldenMorning, dwellMinutes: 20, kind: .waypoint)
        let b = Stop(place: place("b", 40.6), dayIndex: 1, session: .goldenMorning)
        // b's window starts at 6:12 AM: set up 20 min before, no walk-in, so it is reached by 5:52.
        let windows: SessionWindows = [a.id: TimeSpan(start: at(0, 20, 0), end: at(0, 23, 10, 1)), b.id: TimeSpan(start: at(1, 6, 12), end: at(1, 7, 0))]
        let plan = Plan([a, fuel, b], legs: [LegKey(a.id, fuel.id): leg(a.place, fuel.place, minutes: 360), LegKey(fuel.id, b.id): leg(fuel.place, b.place, minutes: 25)],
                        windows: windows)
        #expect(plan.schedule.dayFlags[1] == [.noRest, .beforeDayStart])
        #expect(try #require(plan.facts(1)).flags
                == [.doesNotFit, .noRest(.init(freedAt: at(0, 23, 10, 1), freed: .departure, against: .leaveBy, againstAt: at(0, 22, 18, 30), zone: denver)),
                    .leavesBeforeDayStart(eightAM)])
    }

    // MARK: The settings' flags

    @Test func theLimitsAndTheDaysOwnStartAreTheSettingsAsSet() throws {
        // Great Falls to the lodge in 17 h 30 min: in at 1:30 AM on Sunday, still Saturday's stop. Over 8 h of driving and after a 9:00 PM
        // latest arrival: the scheduler's order, each with the setting.
        let home = place("Great Falls", 47.5)
        let lodge = Stop(place: place("Whitefish", 48.4), dayIndex: 0, session: .night, kind: .lodging)
        let libby = Stop(place: place("Libby", 48.3), dayIndex: 1, session: .goldenMorning, dwellMinutes: 15, kind: .waypoint)
        let settings = DaySettings(start: eightAM, drivingLimitMinutes: 480, latestArrival: LocalTime(hour: 21, minute: 0))
        let plan = Plan([lodge, libby], start: home, legs: [LegKey(home.id, lodge.id): leg(home, lodge.place, minutes: 1_050),
                                                            LegKey(lodge.id, libby.id): leg(lodge.place, libby.place, minutes: 97)], settings: settings)
        #expect(plan.schedule.dayFlags == [0: [.overDrivingLimit, .pastLatestArrival]])
        #expect(try #require(plan.facts(0)).flags == [.overDrivingLimit(minutes: 480), .arrivesAfterLatest(LocalTime(hour: 21, minute: 0))])
        #expect(try #require(plan.facts(1)).flags.isEmpty)
    }

    @Test func aDaysOwnStartIsTheOneThatLeavesBeforeNames() throws {
        // Due 8:40: the run is timed back to 7:14 AM, which misses from a 7:30 start as well. Day 1's own start, 7:30, is the setting the
        // flag names; with the trip's 8:00 alone it names that.
        let own = lateHotel(due: "08:40", settings: DaySettings(start: eightAM, startOverrides: [1: LocalTime(hour: 7, minute: 30)])).plan
        let noRest = DayPaneFlag.noRest(.init(freedAt: at(1, 9, 0), freed: .arrival, against: .leaveBy, againstAt: at(1, 7, 14), zone: denver))
        #expect(try #require(own.facts(1)).flags == [noRest, .leavesBeforeDayStart(LocalTime(hour: 7, minute: 30))])
        let plain = lateHotel(due: "08:40").plan
        #expect(try #require(plain.facts(1)).flags == [noRest, .leavesBeforeDayStart(eightAM)])
    }

    // MARK: Does not fit

    @Test func doesNotFitIsOncePerDayWithNoFigureWhateverTheNumberOfStops() throws {
        // Three sunset stops in a row on one day, each driven to in 30 min: the second window starts 5 min after the first ends, and the
        // third likewise. Two drives do not fit, and the day shows the flag once.
        let a = Stop(place: place("a", 40.0), dayIndex: 0, session: .goldenEvening, setUpBufferMinutes: 0)
        let b = Stop(place: place("b", 40.1), dayIndex: 0, session: .goldenEvening, setUpBufferMinutes: 0)
        let c = Stop(place: place("c", 40.2), dayIndex: 0, session: .goldenEvening, setUpBufferMinutes: 0)
        let windows: SessionWindows = [a.id: TimeSpan(start: at(0, 17, 0), end: at(0, 17, 30)), b.id: TimeSpan(start: at(0, 17, 35), end: at(0, 18, 0)),
                                       c.id: TimeSpan(start: at(0, 18, 5), end: at(0, 18, 30))]
        let plan = Plan([a, b, c], days: 1, legs: [LegKey(a.id, b.id): leg(a.place, b.place, minutes: 30), LegKey(b.id, c.id): leg(b.place, c.place, minutes: 30)],
                        windows: windows)
        #expect(plan.schedule.stops.filter { $0.shortBySeconds != nil }.count == 2)
        #expect(try #require(plan.facts(0)).flags == [.doesNotFit])
        // A day whose drives fit shows none.
        let later: SessionWindows = [a.id: TimeSpan(start: at(0, 17, 0), end: at(0, 17, 30)), b.id: TimeSpan(start: at(0, 17, 50), end: at(0, 18, 0))]
        let fits = Plan([a, b], days: 1, legs: [LegKey(a.id, b.id): leg(a.place, b.place, minutes: 2)], windows: later)
        #expect(try #require(fits.facts(0)).flags.isEmpty)
    }

    // MARK: Nothing is dropped, and a flag with no figure is not built

    @Test func everyFlagTheSchedulerRaisesBecomesOneValueAndNoneIsLost() throws {
        // The states of this file and of IterPlanTests: whatever the scheduler flags on a day, `make` has a value for it, so no figure is
        // ever missing where the scheduler raised a flag (a No rest needs a previous stop with a time and the opener's leave-by or day
        // start; the settings' flags are raised only where the setting exists).
        var checked = 0
        for plan in [lateHotel(due: "10:00").plan, lateHotel(due: "09:22").plan, lateHotel(due: "09:00").plan, lateHotel(due: "10:00", driveMinutes: 1_441).plan] {
            for day in 0..<plan.trip.dayCount {
                let facts = try #require(plan.facts(day))
                let doesNotFit = facts.flags.filter { $0 == .doesNotFit }.count
                #expect(facts.flags.count == (plan.schedule.dayFlags[day] ?? []).count + doesNotFit, "day \(day)")
                checked += (plan.schedule.dayFlags[day] ?? []).count
            }
        }
        #expect(checked >= 4)
    }

    @Test func aFlagWhoseSettingIsNotThereIsNotBuilt() throws {
        // Asked with settings other than those the schedule was made under, a flag that needs a setting that is not there is left out
        // (never a default, never a crash); No rest, which needs only the schedule, stays.
        let (plan, _, _) = lateHotel(due: "09:00")
        #expect(plan.schedule.dayFlags[1] == [.noRest, .beforeDayStart])
        let bare = try #require(plan.facts(1, settings: DaySettings())).flags
        #expect(bare.count == 1)
        if case .noRest? = bare.first {} else { Issue.record("No rest needs only the schedule, got \(bare)") }
        // Day-start, driving-limit and latest-arrival flags need their setting: none is invented.
        let home = place("home", 40.0)
        let stop = Stop(place: place("far", 40.1), dayIndex: 0, session: .night, kind: .lodging)
        let flagged = Plan([stop], start: home, days: 1, legs: [LegKey(home.id, stop.id): leg(home, stop.place, minutes: 1_050)],
                           settings: DaySettings(start: eightAM, drivingLimitMinutes: 480, latestArrival: LocalTime(hour: 21, minute: 0)))
        #expect(flagged.schedule.dayFlags[0] == [.overDrivingLimit, .pastLatestArrival])
        #expect(try #require(flagged.facts(0, settings: DaySettings(start: eightAM))).flags.isEmpty)
    }

    @Test func aDayWithNoStopsHasNoFlags() throws {
        let (plan, _, _) = lateHotel(due: "10:00")
        let longer = Plan(plan.trip.stops, start: plan.start, days: 3, legs: [:])
        #expect(try #require(longer.facts(2)).flags.isEmpty)
    }
}
