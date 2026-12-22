import Foundation
import Testing
import IterModel
import IterPlan
@testable import IterFeatures

// R19-3 and E25 (d) (e), as the lead ruled it for wave 2R's item 3: **a drive belongs to the day it is made on**. An evening-before drive
// into the next day's first stop is made on the day of the stop it leaves, so that day's facts hold its Leave (when it has no earlier
// one) and its Arrive, "about", and its route ends at the stop the drive reaches; the next day opens at that stop with no drive into it.
// The Driving and Distance of the days already count it that way (`TripStopEntry.drivenOnDay`) and add up to the trip's.

private let denver = TimeZone(identifier: "America/Denver")!
private let pacific = TimeZone(identifier: "America/Los_Angeles")!
private let firstDay = LocalDay(year: 2027, month: 6, day: 12)

private func place(_ name: String, _ latitude: Double, _ zone: TimeZone) -> Place {
    Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: -110), timeZoneIdentifier: zone.identifier, category: .landscape, origin: .user)
}

private func leg(_ a: Place, _ b: Place, minutes: Double, meters: Double) -> Leg {
    Leg(from: a.coordinate, to: b.coordinate, seconds: minutes * 60, meters: meters, isEstimate: false)
}

/// `hour:minute` on day `day` of the trip, on the clock of Denver.
private func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
    firstDay.adding(days: day).start(in: denver).addingTimeInterval(TimeInterval(hour * 3_600 + minute * 60))
}

/// Home (Denver), a sunset stop A on day 0 (Denver, its light 5:00 to 7:30 PM), a sunrise stop B on day 1 (Pacific, 7:00 to 9:00 AM Denver
/// time) and a flexible stop C after it (Pacific, 30 min). Home to A is 4 h, A to B 3 h, B to C 1 h. With B reached the evening before, the
/// drive leaves A when its window ends, 7:30 PM, and arrives 10:30 PM Denver time, 9:30 PM in B's zone.
private struct Evening {
    let home = place("Home", 40.0, denver)
    let a: Stop, b: Stop, c: Stop
    let legs: [LegKey: Leg]
    let windows: SessionWindows

    init(aToBMinutes: Double = 180) {
        a = Stop(place: place("A", 40.1, denver), dayIndex: 0, session: .goldenEvening, setUpBufferMinutes: 0, kind: .light)
        b = Stop(place: place("B", 40.2, pacific), dayIndex: 1, session: .goldenMorning, setUpBufferMinutes: 0, kind: .light)
        c = Stop(place: place("C", 40.3, pacific), dayIndex: 1, session: .goldenMorning, dwellMinutes: 30, kind: .waypoint)
        legs = [LegKey(home.id, a.id): leg(home, a.place, minutes: 240, meters: 400_000),
                LegKey(a.id, b.id): leg(a.place, b.place, minutes: aToBMinutes, meters: 250_000),
                LegKey(b.id, c.id): leg(b.place, c.place, minutes: 60, meters: 80_000)]
        windows = [a.id: TimeSpan(start: at(0, 17, 0), end: at(0, 19, 30)), b.id: TimeSpan(start: at(1, 7, 0), end: at(1, 9, 0))]
    }

    func trip(_ stops: [Stop], days: Int = 2, into: Int = 1, startPlace: Bool = true) -> Trip {
        Trip(name: "Evening", startDay: firstDay, dayCount: days, stops: stops, transferTimings: [into: .eveningBefore],
             startPlaceID: startPlace ? home.id : nil)
    }

    func schedule(_ trip: Trip, settings: DaySettings = DaySettings(start: LocalTime(hour: 8, minute: 0)), start: Bool = true) -> TripSchedule {
        Scheduler().schedule(trip: trip, start: start ? home : nil, windows: windows, legs: legs, days: settings)
    }

    func facts(_ day: Int, _ trip: Trip, settings: DaySettings = DaySettings(start: LocalTime(hour: 8, minute: 0)), start: Bool = true) -> DayScheduleFacts? {
        DayScheduleFacts.make(day: day, trip: trip, start: start ? home : nil, skipped: [], schedule: schedule(trip, settings: settings, start: start),
                              settings: settings)
    }
}

@Suite("DayScheduleFacts.make: an evening-before drive belongs to the day it is made on") struct DayScheduleFactsEveningBeforeTests {
    @Test func theSchedulerUsedTheEveningRuleAndTheDriveEndsThatEvening() throws {
        // The fixture says what it claims: B is reached the evening before, leaving when A's window ends, arriving at 10:30 PM Denver time.
        let e = Evening()
        let trip = e.trip([e.a, e.b, e.c])
        let entry = try #require(e.schedule(trip).schedule(for: e.b.id))
        #expect(entry.transferTiming == .eveningBefore && entry.leaveRule == .eveningBefore && entry.issues.isEmpty)
        #expect(entry.leaveBy == at(0, 19, 30) && entry.leaveBy?.addingTimeInterval(180 * 60) == at(0, 22, 30))
    }

    // MARK: The day that makes the drive

    @Test func theDayBeforeEndsWithTheDriveItsRouteAndArriveAreTheDrivesAndItsLeaveIsStillItsOwnFirst() throws {
        let e = Evening()
        let facts = try #require(e.facts(0, e.trip([e.a, e.b, e.c])))
        #expect(facts.routeFrom == "Home" && facts.routeTo == "B")
        // The first Leave of the day is the morning drive into A (4 h and a 29 min margin before 5:00 PM), on Home's clock.
        #expect(facts.leave == at(0, 12, 31) && facts.leaveZone == denver)
        // The last arrival is the evening drive's, about, in the zone of the stop it reaches: 10:30 PM Denver time is 9:30 PM there.
        #expect(facts.arrive == at(0, 22, 30) && facts.arriveZone == pacific && facts.arriveIsAbout)
        #expect(facts.stops == 1 && facts.skipped == 0 && facts.flags.isEmpty)
    }

    @Test func aDayWhoseOnlyDriveIsTheEveningOneLeavesOnIt() throws {
        // No start place: A has no drive into it, so the evening drive is the day's first and only Leave, from A's clock.
        let e = Evening()
        let trip = e.trip([e.a, e.b, e.c], startPlace: false)
        let facts = try #require(e.facts(0, trip, start: false))
        #expect(facts.routeFrom == nil && facts.routeTo == "B")
        #expect(facts.leave == at(0, 19, 30) && facts.leaveZone == denver)
        #expect(facts.arrive == at(0, 22, 30) && facts.arriveZone == pacific && facts.arriveIsAbout)
    }

    @Test func theFactsAgreeWithTheDriveRowOfTheTimeline() throws {
        // One instant, one row: the day's Arrive is the arrive time of the evening Transfer row, and its Leave the leave of the first drive row.
        let e = Evening()
        let trip = e.trip([e.a, e.b, e.c])
        let schedule = e.schedule(trip)
        let layout = TripDayLayout.make(trip: trip, start: e.home, schedule: schedule, lights: [:], suggestions: [])
        let rows = BuildRowFactory.rows(layout: layout, context: BuildRowContext(trip: trip, scores: [:], pairFor: [:], states: [:], basis: [:]))
        let drives = rows.compactMap(\.drive)
        let evening = try #require(drives.first { $0.toStopID == e.b.id })
        let morning = try #require(drives.first { $0.toStopID == e.a.id })
        let facts = try #require(e.facts(0, trip))
        #expect(evening.transferTiming == .eveningBefore && facts.arrive == evening.arrive && facts.leave == morning.leaveBy)
    }

    @Test func aDayBetweenIsEmptyAndTheDriveIsMadeOnTheDayOfTheStopItLeaves() throws {
        // A on day 0 and B on day 2, day 1 with no stop: the drive leaves A, so day 0 holds it; day 1 has nothing; day 2 opens at B.
        let e = Evening()
        let b = Stop(id: e.b.id, place: e.b.place, dayIndex: 2, session: .goldenMorning, setUpBufferMinutes: 0, kind: .light)
        let c = Stop(id: e.c.id, place: e.c.place, dayIndex: 2, session: .goldenMorning, dwellMinutes: 30, kind: .waypoint)
        let trip = e.trip([e.a, b, c], days: 3, into: 2)
        let windows: SessionWindows = [e.a.id: TimeSpan(start: at(0, 17, 0), end: at(0, 19, 30)), b.id: TimeSpan(start: at(2, 7, 0), end: at(2, 9, 0))]
        let schedule = Scheduler().schedule(trip: trip, start: e.home, windows: windows, legs: e.legs, days: DaySettings(start: LocalTime(hour: 8, minute: 0)))
        func facts(_ day: Int) throws -> DayScheduleFacts {
            try #require(DayScheduleFacts.make(day: day, trip: trip, start: e.home, skipped: [], schedule: schedule,
                                               settings: DaySettings(start: LocalTime(hour: 8, minute: 0))))
        }
        let first = try facts(0), empty = try facts(1), third = try facts(2)
        #expect(first.routeTo == "B" && first.arrive == at(0, 22, 30) && first.arriveIsAbout)
        #expect(empty.routeFrom == nil && empty.routeTo == nil && empty.leave == nil && empty.arrive == nil && empty.stops == 0)
        #expect(third.routeFrom == "B" && third.routeTo == "C")
    }

    // MARK: The day that opens where the drive ended

    @Test func theNextDayOpensAtTheStopTheDriveReachedAndLeavesOnItsFirstDriveAfterIt() throws {
        let e = Evening()
        let facts = try #require(e.facts(1, e.trip([e.a, e.b, e.c])))
        #expect(facts.routeFrom == "B" && facts.routeTo == "C")
        // B's window ends at 9:00 AM Denver time: the first Leave row of the day is the drive on to C, from B's clock; C is parked at 10:00 AM.
        #expect(facts.leave == at(1, 9, 0) && facts.leaveZone == pacific)
        #expect(facts.arrive == at(1, 10, 0) && facts.arriveZone == pacific && facts.arriveIsAbout)
        #expect(facts.stops == 2 && facts.flags.isEmpty)
    }

    @Test func aDayWithOnlyTheStopTheDriveReachedHasNoLeaveAndNoArriveOfItsOwn() throws {
        // B alone on day 1: it was reached the evening before, so there is no drive on day 1: leave and arrive are nil, the route is B to B.
        let e = Evening()
        let facts = try #require(e.facts(1, e.trip([e.a, e.b])))
        #expect(facts.routeFrom == "B" && facts.routeTo == "B")
        #expect(facts.leave == nil && facts.leaveZone == nil && facts.arrive == nil && facts.arriveZone == pacific && !facts.arriveIsAbout)
        #expect(facts.stops == 1 && facts.skipped == 0)
        // The drive is day 0's all the same.
        #expect(try #require(e.facts(0, e.trip([e.a, e.b]))).arrive == at(0, 22, 30))
    }

    @Test func withTheMorningRuleTheNextDayOwnsItsDriveAndTheDayBeforeEndsAtItsLastStop() throws {
        // The same stops with the trip's default: B is driven to on day 1 and nothing moves the other way.
        let e = Evening()
        let trip = Trip(name: "Morning", startDay: firstDay, dayCount: 2, stops: [e.a, e.b, e.c], startPlaceID: e.home.id)
        let day0 = try #require(e.facts(0, trip)), day1 = try #require(e.facts(1, trip))
        #expect(day0.routeTo == "A" && day0.arrive == at(0, 16, 31) && !day0.arriveIsAbout && day0.arriveZone == denver)
        #expect(day1.routeFrom == "A" && day1.leaveZone == denver && day1.leave != nil && day1.routeTo == "C")
    }

    // MARK: The days add up

    @Test func theDaysDrivingAndDistanceCountTheDriveOnTheDayItIsMadeAndAddUpToTheTrips() throws {
        let e = Evening()
        let trip = e.trip([e.a, e.b, e.c])
        let layout = TripDayLayout.make(trip: trip, start: e.home, schedule: e.schedule(trip), lights: [:], suggestions: [])
        let rows = BuildRowFactory.rows(layout: layout, context: BuildRowContext(trip: trip, scores: [:], pairFor: [:], states: [:], basis: [:]))
        let days = rows.compactMap { if case .dayHeader(let h) = $0.kind { h } else { nil } }
        // Day 0: 4 h to A and the 3 h evening drive; day 1: the hour to C. 248.5 + 155.3 mi on day 0, 49.7 on day 1.
        #expect(days.map(\.drivingShownMinutes) == [420, 60] && BuildRow.drivingShownMinutes(of: rows) == 480)
        #expect(days.map(\.distanceTenths) == [4_038, 497] && BuildRow.distanceTenths(of: rows) == 4_535)
        #expect(rows.compactMap(\.drive).map(\.distanceTenths) == [2_485, 1_553, 497])
    }

    // MARK: The flag the evening arrival raises

    @Test func aLateEveningArrivalFlagsTheDayThatMakesTheDrive() throws {
        // A latest arrival of 9:00 PM: the evening drive reaches B at 9:30 PM there, so day 0 is past it; day 1 (C at 10:00 AM) is not.
        let e = Evening()
        let trip = e.trip([e.a, e.b, e.c])
        let settings = DaySettings(start: LocalTime(hour: 8, minute: 0), latestArrival: LocalTime(hour: 21, minute: 0))
        #expect(e.schedule(trip, settings: settings).dayFlags == [0: [.pastLatestArrival]])
        #expect(try #require(e.facts(0, trip, settings: settings)).flags == [.arrivesAfterLatest(LocalTime(hour: 21, minute: 0))])
        #expect(try #require(e.facts(1, trip, settings: settings)).flags.isEmpty)
        // 10:00 PM there is after the arrival: no flag.
        let later = DaySettings(start: LocalTime(hour: 8, minute: 0), latestArrival: LocalTime(hour: 22, minute: 0))
        #expect(try #require(e.facts(0, trip, settings: later)).flags.isEmpty)
    }

    // MARK: "Does not fit" follows the drive (the lead's ruling of 14:59Z)

    @Test func anEveningDriveThatDoesNotFitFlagsTheDayThatMakesItOnceAndNotTheNextDay() throws {
        // A to B in 12 h: it leaves when A's window ends, 7:30 PM, and must end a margin (5 min + 10 % of 12 h, 77 min) before B's 7:00 AM:
        // 7:30 PM + 12 h + 1 h 17 min = 8:47 AM, 1 h 47 min (6,420 s) too late. The drive is made on day 0, so day 0 shows Does not fit,
        // once with no figure, and day 1, whose own drive on to C fits, does not.
        let e = Evening(aToBMinutes: 720)
        let trip = e.trip([e.a, e.b, e.c])
        let entry = try #require(e.schedule(trip).schedule(for: e.b.id))
        #expect(entry.shortBySeconds == 6_420 && entry.leaveBy == at(0, 19, 30))
        #expect(try #require(e.facts(0, trip)).flags == [.doesNotFit])
        #expect(try #require(e.facts(1, trip)).flags.isEmpty)
    }

    @Test func aDayWhoseOwnDriveDoesNotFitIsFlaggedAsWellWhenTheEveningDriveBeforeItDoesNotToo() throws {
        // The same 12 h evening drive, and day 1's drive B to C does not fit either: C is due at 9:30 AM, B frees you at 9:00 AM, and the
        // 1 h drive and its 11 min margin end at 10:11 AM, 41 min (2,460 s) late. Each day is flagged once.
        let e = Evening(aToBMinutes: 720)
        let c = Stop(id: e.c.id, place: e.c.place, dayIndex: 1, session: .goldenMorning, setUpBufferMinutes: 0, kind: .light)
        let trip = Trip(name: "Evening", startDay: firstDay, dayCount: 2, stops: [e.a, e.b, c], transferTimings: [1: .eveningBefore], startPlaceID: e.home.id)
        let windows: SessionWindows = [e.a.id: TimeSpan(start: at(0, 17, 0), end: at(0, 19, 30)), e.b.id: TimeSpan(start: at(1, 7, 0), end: at(1, 9, 0)),
                                       c.id: TimeSpan(start: at(1, 9, 30), end: at(1, 10, 30))]
        let settings = DaySettings(start: LocalTime(hour: 8, minute: 0))
        let schedule = Scheduler().schedule(trip: trip, start: e.home, windows: windows, legs: e.legs, days: settings)
        #expect(schedule.schedule(for: c.id)?.shortBySeconds == 2_460)
        func facts(_ day: Int) throws -> DayScheduleFacts {
            try #require(DayScheduleFacts.make(day: day, trip: trip, start: e.home, skipped: [], schedule: schedule, settings: settings))
        }
        let first = try facts(0), second = try facts(1)
        #expect(first.flags == [.doesNotFit] && second.flags == [.doesNotFit])
    }

    // MARK: An evening drive with no leave-by

    @Test func anEveningDriveWhosePreviousStopHasNoTimeHasNoArriveAndTheDayKeepsItsOwnFirstLeave() throws {
        // P is a waypoint left at the 8:00 AM start (home to P, 1 h); A is a sunset stop whose window is missing, so it has no time and
        // frees you at no time, and the evening drive into B has no leave-by. Day 0 still ends with that drive (its route ends at B),
        // but there is no Arrive to show (nil, not "about"), and its Leave is its first drive's own, P's 8:00 AM: the evening drive is
        // not the first drive of the day and has no time to take its place.
        let e = Evening()
        let p = Stop(place: place("P", 40.05, denver), dayIndex: 0, session: .goldenMorning, dwellMinutes: 30, kind: .waypoint)
        let trip = e.trip([p, e.a, e.b, e.c])
        var legs = e.legs
        legs[LegKey(e.home.id, p.id)] = leg(e.home, p.place, minutes: 60, meters: 90_000)
        legs[LegKey(p.id, e.a.id)] = leg(p.place, e.a.place, minutes: 30, meters: 40_000)
        let windows: SessionWindows = [e.b.id: TimeSpan(start: at(1, 7, 0), end: at(1, 9, 0))]   // A has no window
        let settings = DaySettings(start: LocalTime(hour: 8, minute: 0))
        let schedule = Scheduler().schedule(trip: trip, start: e.home, windows: windows, legs: legs, days: settings)
        let into = try #require(schedule.schedule(for: e.b.id))
        #expect(into.transferTiming == .eveningBefore && into.leaveBy == nil)
        let facts = try #require(DayScheduleFacts.make(day: 0, trip: trip, start: e.home, skipped: [], schedule: schedule, settings: settings))
        #expect(facts.routeFrom == "Home" && facts.routeTo == "B")
        #expect(facts.leave == at(0, 8, 0) && facts.leaveZone == denver)
        #expect(facts.arrive == nil && facts.arriveIsAbout == false && facts.arriveZone == pacific)
        #expect(facts.stops == 2)
    }

    @Test func anEveningDriveWithNoTimeAndNoDriveBeforeItGivesTheDayNoLeaveAtAll() throws {
        // A alone on day 0 with no start place and no window: no drive into it and none timed after it. The day has a route to B and
        // nothing to say for Leave or Arrive.
        let e = Evening()
        let trip = e.trip([e.a, e.b], startPlace: false)
        let windows: SessionWindows = [e.b.id: TimeSpan(start: at(1, 7, 0), end: at(1, 9, 0))]
        let settings = DaySettings(start: LocalTime(hour: 8, minute: 0))
        let schedule = Scheduler().schedule(trip: trip, start: nil, windows: windows, legs: e.legs, days: settings)
        let facts = try #require(DayScheduleFacts.make(day: 0, trip: trip, start: nil, skipped: [], schedule: schedule, settings: settings))
        #expect(facts.routeFrom == nil && facts.routeTo == "B")
        #expect(facts.leave == nil && facts.leaveZone == nil && facts.arrive == nil && facts.arriveIsAbout == false)
    }

    // MARK: The day's Leave is its first drive's (the lead's ruling of 18:49Z, item 1.4)

    /// A sunset stop with no window ("A2": its drive from home has a leg and no time) and then the fixture's A as a bound stop with its
    /// window (its drive from A2 is left by its own deadline: 5:00 PM less 30 min less an 8 min margin is 4:22 PM). Day 0 of `[A2, A]`.
    private func untimedThenTimed(_ e: Evening, days: [Stop]) -> (trip: Trip, schedule: TripSchedule, a2: Stop) {
        let a2 = Stop(place: place("A2", 40.05, denver), dayIndex: 0, session: .goldenEvening, setUpBufferMinutes: 0, kind: .light)
        let trip = e.trip([a2, e.a] + days)
        var legs = e.legs
        legs[LegKey(e.home.id, a2.id)] = leg(e.home, a2.place, minutes: 60, meters: 90_000)
        legs[LegKey(a2.id, e.a.id)] = leg(a2.place, e.a.place, minutes: 30, meters: 40_000)
        let schedule = Scheduler().schedule(trip: trip, start: e.home, windows: e.windows, legs: legs, days: DaySettings(start: LocalTime(hour: 8, minute: 0)))
        return (trip, schedule, a2)
    }

    @Test func aDayWhoseFirstDriveHasNoTimeHasNoLeaveEvenWhenALaterDriveIsTimed() throws {
        let e = Evening()
        let (trip, schedule, a2) = untimedThenTimed(e, days: [])
        // The fixture says what it claims: a drive into A2 with no leave-by, then a timed drive into A.
        let first = try #require(schedule.schedule(for: a2.id)), second = try #require(schedule.schedule(for: e.a.id))
        #expect(first.legFromPrevious != nil && first.leaveBy == nil && second.leaveBy == at(0, 16, 22))
        let facts = try #require(DayScheduleFacts.make(day: 0, trip: trip, start: e.home, skipped: [], schedule: schedule,
                                                       settings: DaySettings(start: LocalTime(hour: 8, minute: 0))))
        #expect(facts.leave == nil && facts.leaveZone == nil)
        #expect(facts.routeFrom == "Home" && facts.routeTo == "A" && facts.arrive != nil)
    }

    @Test func anEveningDriveAfterAnUntimedFirstDriveDoesNotFillTheLeaveIn() throws {
        // The same day also ends with a timed evening-before drive into B (A frees you at 7:30 PM, so it leaves then): it is the day's last
        // drive, not its first, and the day's Leave stays unknown.
        let e = Evening()
        let (trip, schedule, _) = untimedThenTimed(e, days: [e.b])
        let into = try #require(schedule.schedule(for: e.b.id))
        #expect(into.transferTiming == .eveningBefore && into.leaveBy == at(0, 19, 30))
        let facts = try #require(DayScheduleFacts.make(day: 0, trip: trip, start: e.home, skipped: [], schedule: schedule,
                                                       settings: DaySettings(start: LocalTime(hour: 8, minute: 0))))
        #expect(facts.leave == nil && facts.leaveZone == nil)
        #expect(facts.routeTo == "B" && facts.arrive == at(0, 22, 30) && facts.arriveIsAbout)
    }

    @Test func aStopWithNoDriveIntoItIsNotTheDaysFirstDriveSoTheNextTimedOneIsTheLeave() throws {
        // No start place: P has no drive into it. The drive on to A is the first drive of the day, timed (4:22 PM, from P's clock).
        let e = Evening()
        let p = Stop(place: place("P", 40.05, denver), dayIndex: 0, session: .goldenMorning, dwellMinutes: 30, kind: .waypoint)
        let trip = e.trip([p, e.a], startPlace: false)
        var legs = e.legs
        legs[LegKey(p.id, e.a.id)] = leg(p.place, e.a.place, minutes: 30, meters: 40_000)
        let settings = DaySettings(start: LocalTime(hour: 8, minute: 0))
        let schedule = Scheduler().schedule(trip: trip, start: nil, windows: e.windows, legs: legs, days: settings)
        let first = try #require(schedule.schedule(for: p.id))
        #expect(first.legFromPrevious == nil)
        let facts = try #require(DayScheduleFacts.make(day: 0, trip: trip, start: nil, skipped: [], schedule: schedule, settings: settings))
        #expect(facts.leave == at(0, 16, 22) && facts.leaveZone == denver)
    }
}
