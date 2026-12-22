import Foundation
import Testing
import IterAstro
import IterModel
import IterSky
@testable import IterPlan

// MARK: - E25: a day start for the flexible stops that open a day, limits that flag a day, skipped stops bridged

// PLAN 2.8.2. The Montana vectors are the web planner's (SPEC 5.10 and 5.11, in epoch milliseconds); Canyon Country's Friday
// is the repository's own sample trip.

private let pacific = TimeZone(identifier: "America/Los_Angeles")!
private let eightAM = LocalTime(hour: 8, minute: 0)

/// An instant of the web planner's vectors, given in epoch milliseconds.
private func epoch(_ milliseconds: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000) }

/// An instant as the timeline shows it: cut to the minute, 24-hour, in `zone`.
private func shown(_ date: Date?, in zone: TimeZone) -> String {
    guard let date else { return "nil" }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let c = calendar.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", c.hour!, c.minute!)
}

/// The minutes between two instants as the timeline shows them, each cut to its minute.
private func shownMinutes(from a: Date, to b: Date) -> Int {
    Int((b.timeIntervalSince1970 / 60).rounded(.down)) - Int((a.timeIntervalSince1970 / 60).rounded(.down))
}

/// A schedule's stops without the start E25 marks on a day's opener, to compare with the schedule before E25.
private func withoutDayStart(_ stops: [StopSchedule]) -> [StopSchedule] {
    stops.map { entry in
        var copy = entry
        copy.dayStart = nil
        return copy
    }
}

/// PLAN 2.8.3's Montana road trip, SPEC 5.10's worked example: start place Great Falls; Saturday 12 June 2027 Logan Pass (a
/// sight, 120 min) and Whitefish (a lodging, one night); Sunday Libby (fuel, 15 min), Kootenai Falls (skipped), Sandpoint and
/// Spokane (Pacific time). Sights, fuel and rest stops reach the scheduler as waypoints with a dwell.
private struct Montana {
    static let saturday = LocalDay(year: 2027, month: 6, day: 12)
    /// SPEC 5.10's trip settings: the day starts at 8:00 AM, 8 h of driving at most.
    static let settings = DaySettings(start: eightAM, drivingLimitMinutes: 480)

    let greatFalls = makePlace("Great Falls", lat: 47.50024, lon: -111.30081, zone: "America/Denver")
    let loganPass = stop("Logan Pass", day: 0, .goldenMorning, lat: 48.69627, lon: -113.71811, kind: .waypoint, dwell: 120,
                         zone: "America/Denver")
    let whitefish = stop("Whitefish", day: 0, .night, lat: 48.41107, lon: -114.33763, kind: .lodging, zone: "America/Denver")
    let libby = stop("Libby", day: 1, .goldenMorning, lat: 48.38829, lon: -115.556, kind: .waypoint, dwell: 15, zone: "America/Denver")
    let kootenaiFalls = stop("Kootenai Falls", day: 1, .goldenMorning, lat: 48.45556, lon: -115.76472, kind: .waypoint, dwell: 45,
                             zone: "America/Denver")
    let sandpoint = stop("Sandpoint", day: 1, .goldenMorning, lat: 48.27659, lon: -116.55325, kind: .waypoint, zone: "America/Los_Angeles")
    let spokane = stop("Spokane", day: 1, .goldenMorning, lat: 47.65878, lon: -117.42605, kind: .waypoint, zone: "America/Los_Angeles")

    /// The trip as the scheduler is given it: the caller has dropped the skipped Kootenai Falls (A8).
    func trip(_ stops: [Stop]? = nil, startDay: LocalDay = Montana.saturday) -> Trip {
        Trip(name: "Montana loop", startDay: startDay, dayCount: 2, stops: stops ?? [loganPass, whitefish, libby, sandpoint, spokane],
             startPlaceID: greatFalls.id)
    }

    /// SPEC 5.10's five legs; the fourth, Libby to Sandpoint, bridges Kootenai Falls.
    var drives: [LegKey: Leg] {
        legs(startLeg(greatFalls, loganPass, minutes: 225), leg(loganPass, whitefish, minutes: 89), leg(whitefish, libby, minutes: 97),
             leg(libby, sandpoint, minutes: 121), leg(sandpoint, spokane, minutes: 85))
    }

    func run(_ trip: Trip, _ drives: [LegKey: Leg], _ days: DaySettings = Montana.settings) -> TripSchedule {
        scheduler.schedule(trip: trip, start: greatFalls, windows: [:], legs: drives, days: days)
    }
}

@Suite struct DayStartMontana {
    @Test func theWorkedExampleLeavesAtEightAndTimesEveryStopForward() {
        let m = Montana()
        let s = m.run(m.trip(), m.drives)
        let lp = s.schedule(for: m.loganPass.id)!, wf = s.schedule(for: m.whitefish.id)!, lb = s.schedule(for: m.libby.id)!
        let sa = s.schedule(for: m.sandpoint.id)!, sp = s.schedule(for: m.spokane.id)!
        // Saturday: leave Great Falls at the day start, 8:00 AM MDT; Logan Pass 11:45 AM to 1:45 PM; Whitefish 3:14 PM, overnight.
        #expect(lp.fromStart && lp.leaveBy == epoch(1812808800000) && lp.dayStart == lp.leaveBy)
        #expect(lp.arriveBy == epoch(1812822300000) && lp.departAt == epoch(1812829500000))
        #expect(lp.leaveRule == .flexible && lp.safetyMargin == 0 && lp.spareSeconds == nil)
        #expect(wf.leaveBy == epoch(1812829500000) && wf.arriveBy == epoch(1812834840000) && wf.departAt == nil)
        // Sunday: leave Whitefish at its start, 8:00 AM MDT; Libby 9:37 to 9:52 AM; Sandpoint 10:53 AM PDT; Spokane 12:18 PM PDT.
        #expect(lb.transferTiming == .morning && lb.leaveBy == epoch(1812895200000) && lb.dayStart == lb.leaveBy)
        #expect(lb.arriveBy == epoch(1812901020000) && lb.departAt == epoch(1812901920000))
        #expect(sa.leaveBy == lb.departAt && sa.arriveBy == epoch(1812909180000) && sa.departAt == sa.arriveBy)
        #expect(sp.arriveBy == epoch(1812914280000) && sp.departAt == sp.arriveBy)
        #expect(shown(sa.arriveBy, in: pacific) == "10:53" && shown(sp.arriveBy, in: pacific) == "12:18")
        // Only a day's opener carries the start. 314 and 303 minutes of driving are under 8 h: nothing is flagged.
        #expect([wf, sa, sp].allSatisfy { $0.dayStart == nil })
        #expect(s.dayFlags.isEmpty && s.issueCount == 0)
    }

    @Test func withoutADayStartTheRoadTripHasNoTimesAsBefore() {
        let m = Montana()
        let s = m.run(m.trip(), m.drives, .none)
        #expect(s.stops.allSatisfy { $0.leaveBy == nil && $0.arriveBy == nil && $0.departAt == nil && $0.dayStart == nil })
        #expect(s.stops.allSatisfy { $0.leaveRule == .flexible })
        // Everything else as before: the same legs, from the start place, and Sunday under the morning rule.
        #expect(s.stops.map { $0.legFromPrevious?.seconds } == [13_500, 5_340, 5_820, 7_260, 5_100])
        #expect(s.stops[0].fromStart && s.stops[2].transferTiming == .morning)
        #expect(s.dayFlags.isEmpty)
    }

    @Test func aSkippedStopIsDroppedBeforeSchedulingAndItsLegsAreBridged() {
        // Every leg is known, through Kootenai Falls (20 min in, 45 there, 110 min on) and the bridge past it (121 min).
        let m = Montana()
        let via = legs(leg(m.libby, m.kootenaiFalls, minutes: 20), leg(m.kootenaiFalls, m.sandpoint, minutes: 110))
        let drives = m.drives.merging(via) { a, _ in a }
        let planned = m.trip([m.loganPass, m.whitefish, m.libby, m.kootenaiFalls, m.sandpoint, m.spokane])
        let visited = m.run(planned, drives).schedule(for: m.sandpoint.id)!
        #expect(visited.legFromPrevious?.seconds == 6600 && visited.arriveBy == epoch(1812912420000))   // 11:47 AM PDT
        // Skipped: the caller drops it (A8), and Sandpoint is driven to from Libby on the bridge, an hour earlier.
        let trip = m.trip(planned.stops.filter { $0.id != m.kootenaiFalls.id })
        #expect(scheduler.legPairsNeeded(for: trip, start: m.greatFalls, windows: [:]).contains(LegKey(m.libby.id, m.sandpoint.id)))
        let sa = m.run(trip, drives).schedule(for: m.sandpoint.id)!
        #expect(sa.legFromPrevious?.seconds == 7260 && sa.leaveBy == epoch(1812901920000) && sa.arriveBy == epoch(1812909180000))
    }

    @Test func aSkippedOvernightEndsNothing() {
        // Whitefish skipped: no night ends Saturday, so Sunday opens where you last were, Logan Pass, at its 8:00 AM start, on
        // the leg that bridges Whitefish, with no arrival there to rest after.
        let m = Montana()
        let trip = m.trip([m.loganPass, m.libby, m.sandpoint, m.spokane])
        let drives = legs(startLeg(m.greatFalls, m.loganPass, minutes: 225), leg(m.loganPass, m.libby, minutes: 180),
                          leg(m.libby, m.sandpoint, minutes: 121), leg(m.sandpoint, m.spokane, minutes: 85))
        let s = m.run(trip, drives)
        let lb = s.schedule(for: m.libby.id)!
        #expect(lb.legFromPrevious?.seconds == 10_800 && lb.transferTiming == .morning)
        #expect(lb.leaveBy == epoch(1812895200000) && lb.dayStart == lb.leaveBy && lb.arriveBy == epoch(1812906000000))
        #expect(s.schedule(for: m.whitefish.id) == nil && s.dayFlags.isEmpty)
    }

    @Test func aSkippedFirstStopMakesTheNextOneFirst() {
        let m = Montana()
        let trip = m.trip([m.whitefish, m.libby, m.sandpoint, m.spokane])
        let drives = legs(startLeg(m.greatFalls, m.whitefish, minutes: 300), leg(m.whitefish, m.libby, minutes: 97),
                          leg(m.libby, m.sandpoint, minutes: 121), leg(m.sandpoint, m.spokane, minutes: 85))
        #expect(scheduler.legPairsNeeded(for: trip, start: m.greatFalls, windows: [:]).first == LegKey(m.greatFalls.id, m.whitefish.id))
        let wf = m.run(trip, drives).schedule(for: m.whitefish.id)!
        #expect(wf.fromStart && wf.leaveBy == epoch(1812808800000) && wf.dayStart == wf.leaveBy)
        #expect(wf.arriveBy == epoch(1812826800000))                                     // 8:00 AM + 5 h: 1:00 PM MDT
    }

    @Test func anArrivalAfterMidnightKeepsItsDayAndTheNextDayStillStartsOnItsOwnDate() {
        // Great Falls to Whitefish in 17 h 30 min: in at 1:30 AM on Sunday, and still Saturday's stop.
        let m = Montana()
        let trip = m.trip([m.whitefish, m.libby])
        let drives = legs(startLeg(m.greatFalls, m.whitefish, minutes: 1050), leg(m.whitefish, m.libby, minutes: 97))
        let s = m.run(trip, drives, DaySettings(start: eightAM, drivingLimitMinutes: 480, latestArrival: LocalTime(hour: 21, minute: 0)))
        let wf = s.schedule(for: m.whitefish.id)!, lb = s.schedule(for: m.libby.id)!
        #expect(wf.arriveBy == epoch(1812871800000))
        #expect(LocalDay(wf.arriveBy!, in: denver) == trip.day(0).adding(days: 1))       // shown with "+1"
        #expect(lb.leaveBy == epoch(1812895200000) && lb.arriveBy == epoch(1812901020000))
        // 1,050 minutes of driving is over 8 h, and 1:30 AM is after a 9:00 PM latest arrival on Saturday. Sunday is neither.
        #expect(s.dayFlags == [0: [.overDrivingLimit, .pastLatestArrival]])
    }

    @Test func aNightThatEndsAfterTheDayStartLeavesOnArrivalAndFlagsNoRest() {
        let m = Montana()
        func run(minutes: Double) -> TripSchedule {
            m.run(m.trip([m.whitefish, m.libby]),
                  legs(startLeg(m.greatFalls, m.whitefish, minutes: minutes), leg(m.whitefish, m.libby, minutes: 97)),
                  DaySettings(start: eightAM))
        }
        // 25 h: in at 9:00 AM on Sunday, an hour after Sunday's start, so the drive to Libby leaves on arrival.
        let late = run(minutes: 1500)
        let lb = late.schedule(for: m.libby.id)!
        #expect(late.schedule(for: m.whitefish.id)!.arriveBy == epoch(1812898800000))
        #expect(lb.leaveBy == epoch(1812898800000) && lb.dayStart == epoch(1812895200000) && lb.arriveBy == epoch(1812904620000))
        #expect(late.dayFlags == [1: [.noRest]])
        // Arriving at 8:00 sharp is not "no rest"; a minute later is.
        let sharp = run(minutes: 1440)
        #expect(sharp.schedule(for: m.libby.id)!.leaveBy == epoch(1812895200000) && sharp.dayFlags.isEmpty)
        let minuteLate = run(minutes: 1441)
        #expect(minuteLate.schedule(for: m.libby.id)!.leaveBy == epoch(1812895260000) && minuteLate.dayFlags == [1: [.noRest]])
    }

    @Test func aDaysOwnStartReplacesTheTripsStart() {
        let m = Montana()
        let s = m.run(m.trip(), m.drives, DaySettings(start: eightAM, startOverrides: [1: LocalTime(hour: 7, minute: 30)]))
        #expect(s.schedule(for: m.loganPass.id)!.leaveBy == epoch(1812808800000))
        let lb = s.schedule(for: m.libby.id)!
        #expect(lb.leaveBy == epoch(1812893400000) && lb.dayStart == lb.leaveBy && lb.arriveBy == epoch(1812899220000))
        #expect(s.schedule(for: m.sandpoint.id)!.arriveBy == epoch(1812907380000))
        #expect(s.schedule(for: m.spokane.id)!.arriveBy == epoch(1812912480000))
        // A day's own start needs no trip start: Saturday then has none, and no times, as before.
        let only = m.run(m.trip(), m.drives, DaySettings(startOverrides: [1: LocalTime(hour: 7, minute: 30)]))
        #expect(only.schedule(for: m.loganPass.id)!.leaveBy == nil && only.schedule(for: m.libby.id)!.leaveBy == epoch(1812893400000))
    }

    @Test func aStartIsReadOnItsOwnDateAcrossTheSpringForward() {
        // Saturday 13 March 2027 is on MST, Sunday 14 March on MDT: from one 8:00 AM to the next is 23 hours.
        let m = Montana()
        let trip = m.trip([m.loganPass, m.whitefish, m.libby], startDay: LocalDay(year: 2027, month: 3, day: 13))
        let drives = legs(startLeg(m.greatFalls, m.loganPass, minutes: 60), leg(m.loganPass, m.whitefish, minutes: 60),
                          leg(m.whitefish, m.libby, minutes: 60))
        let s = m.run(trip, drives, DaySettings(start: eightAM))
        let lp = s.schedule(for: m.loganPass.id)!, wf = s.schedule(for: m.whitefish.id)!, lb = s.schedule(for: m.libby.id)!
        #expect(lp.leaveBy == epoch(1804950000000) && lp.arriveBy == epoch(1804953600000) && lp.departAt == epoch(1804960800000))
        #expect(wf.arriveBy == epoch(1804964400000))
        #expect(lb.leaveBy == epoch(1805032800000) && lb.arriveBy == epoch(1805036400000))
        #expect(lb.leaveBy!.timeIntervalSince(lp.leaveBy!) == 23 * 3600)
    }

    @Test func aStartIsReadOnItsOwnDateAcrossTheFallBack() {
        // Saturday 6 November 2027 is on MDT, Sunday 7 November on MST: from one 8:00 AM to the next is 25 hours.
        let m = Montana()
        let trip = m.trip([m.loganPass, m.whitefish, m.libby], startDay: LocalDay(year: 2027, month: 11, day: 6))
        let drives = legs(startLeg(m.greatFalls, m.loganPass, minutes: 60), leg(m.loganPass, m.whitefish, minutes: 60),
                          leg(m.whitefish, m.libby, minutes: 60))
        let s = m.run(trip, drives, DaySettings(start: eightAM))
        let lp = s.schedule(for: m.loganPass.id)!, wf = s.schedule(for: m.whitefish.id)!, lb = s.schedule(for: m.libby.id)!
        #expect(lp.leaveBy == epoch(1825509600000) && lp.arriveBy == epoch(1825513200000) && lp.departAt == epoch(1825520400000))
        #expect(wf.arriveBy == epoch(1825524000000))
        #expect(lb.leaveBy == epoch(1825599600000) && lb.arriveBy == epoch(1825603200000))
        #expect(lb.leaveBy!.timeIntervalSince(lp.leaveBy!) == 25 * 3600)
    }

    @Test func aDayWithNoStopsHasNoStartAndNoFlagsAndTheNextStartsOnItsOwnDate() {
        // Saturday ends at Whitefish, Sunday is empty, Monday 14 June opens with Libby at 8:00 AM MDT, read in Whitefish's zone.
        let m = Montana()
        let monday = stop("Libby", day: 2, .goldenMorning, lat: 48.38829, lon: -115.556, kind: .waypoint, dwell: 15, zone: "America/Denver")
        let trip = Trip(name: "Montana loop", startDay: Montana.saturday, dayCount: 3, stops: [m.loganPass, m.whitefish, monday],
                        startPlaceID: m.greatFalls.id)
        let drives = legs(startLeg(m.greatFalls, m.loganPass, minutes: 225), leg(m.loganPass, m.whitefish, minutes: 89),
                          leg(m.whitefish, monday, minutes: 97))
        let s = m.run(trip, drives, DaySettings(start: eightAM, drivingLimitMinutes: 0, latestArrival: LocalTime(hour: 0, minute: 0)))
        let lb = s.schedule(for: monday.id)!
        #expect(lb.leaveBy == epoch(1812981600000) && lb.dayStart == lb.leaveBy && lb.arriveBy == epoch(1812987420000))
        #expect(s.dayFlags == [0: [.overDrivingLimit, .pastLatestArrival], 2: [.overDrivingLimit, .pastLatestArrival]])
    }

    @Test func theNextMorningStartsInTheZoneOfThePlaceItStartsFrom() {
        // A night in Sandpoint, on Pacific time: Sunday starts at 8:00 AM PDT, an hour after 8:00 AM in Great Falls.
        let m = Montana()
        let inn = stop("Sandpoint", day: 0, .night, lat: 48.27659, lon: -116.55325, kind: .lodging, zone: "America/Los_Angeles")
        let s = m.run(m.trip([inn, m.spokane]), legs(startLeg(m.greatFalls, inn, minutes: 60), leg(inn, m.spokane, minutes: 60)),
                      DaySettings(start: eightAM))
        #expect(s.schedule(for: inn.id)!.leaveBy == epoch(1812808800000))
        let sp = s.schedule(for: m.spokane.id)!
        #expect(sp.leaveBy == epoch(1812898800000) && sp.arriveBy == epoch(1812902400000))
        #expect(shown(sp.leaveBy, in: pacific) == "08:00")
    }

    @Test func drivingOverTheLimitFlagsTheDayAndMovesNothing() {
        // Saturday drives 225 + 89 = 314 minutes and Sunday 97 + 121 + 85 = 303, each drive as the timeline shows it.
        let m = Montana()
        let unlimited = m.run(m.trip(), m.drives, DaySettings(start: eightAM))
        let cases: [(Int, [Int: [DayFlag]])] = [(300, [0: [.overDrivingLimit], 1: [.overDrivingLimit]]), (303, [0: [.overDrivingLimit]]),
                                                 (313, [0: [.overDrivingLimit]]), (314, [:]), (480, [:])]
        for (limit, flags) in cases {
            let s = m.run(m.trip(), m.drives, DaySettings(start: eightAM, drivingLimitMinutes: limit))
            #expect(s.dayFlags == flags, "limit \(limit)")
            #expect(s.stops == unlimited.stops)
        }
    }

    @Test func anArrivalAfterTheLatestArrivalFlagsTheDayInThatStopsOwnZone() {
        // Saturday ends at Whitefish at 3:14 PM MDT; Sunday at Spokane at 12:18 PM PDT, which would be 1:18 PM in Denver.
        let m = Montana()
        let cases: [(LocalTime, [Int: [DayFlag]])] = [
            (LocalTime(hour: 13, minute: 0), [0: [.pastLatestArrival]]),
            (LocalTime(hour: 15, minute: 14), [:]),                                    // arriving at the latest time is not after it
            (LocalTime(hour: 15, minute: 13), [0: [.pastLatestArrival]]),
            (LocalTime(hour: 12, minute: 17), [0: [.pastLatestArrival], 1: [.pastLatestArrival]]),
        ]
        for (latest, flags) in cases {
            let s = m.run(m.trip(), m.drives, DaySettings(start: eightAM, latestArrival: latest))
            #expect(s.dayFlags == flags, "latest \(latest)")
        }
    }
}

@Suite struct DayStartRules {
    /// From home: a fuel stop (a 60 min drive, 10 min there), then a waypoint due at 10:00 (30 min on, an 8 min margin). The
    /// fuel stop must be left by 9:22, so leaving home at 8:12 is the latest that fits.
    private func fuelThenDue() -> (home: Place, fuel: Stop, due: Stop, trip: Trip, drives: [LegKey: Leg]) {
        let home = makePlace("home")
        let fuel = stop("fuel", day: 0, .goldenMorning, lat: 40.1, kind: .waypoint, dwell: 10)
        let due = stop("due", day: 0, .goldenMorning, lat: 40.2, kind: .waypoint, fixed: "10:00")
        return (home, fuel, due, makeTrip([fuel, due], days: 1, start: home),
                legs(startLeg(home, fuel, minutes: 60), leg(fuel, due, minutes: 30)))
    }

    /// FlexibleOpeners' Friday: `a` (sunset, day 0), then a fuel stop (126 min on, 20 min there) and `b` (sunset, no walk) on day 1.
    private func fuelDay(timings: [Int: TransferTiming] = [:]) -> (a: Stop, fuel: Stop, trip: Trip, drives: [LegKey: Leg]) {
        let a = stop("a", day: 0, .goldenEvening)
        let fuel = stop("fuel", day: 1, .goldenMorning, lat: 40.5, kind: .waypoint, dwell: 20)
        let b = stop("b", day: 1, .goldenEvening, lat: 40.6, walk: 0)
        return (a, fuel, makeTrip([a, fuel, b], timings: timings), legs(leg(a, fuel, minutes: 126), leg(fuel, b, minutes: 25)))
    }

    @Test func aFlexibleRunLeavesAtTheDayStartWhenItStillMakesTheBoundStop() {
        let f = fuelThenDue()
        let s = scheduler.schedule(trip: f.trip, start: f.home, windows: [:], legs: f.drives,
                                   days: DaySettings(start: LocalTime(hour: 8, minute: 12)))
        let sf = s.schedule(for: f.fuel.id)!, sd = s.schedule(for: f.due.id)!
        #expect(sf.leaveBy == clock(8, 12) && sf.dayStart == clock(8, 12) && sf.leaveRule == .flexible && sf.safetyMargin == 0)
        #expect(sf.arriveBy == clock(9, 12) && sf.departAt == clock(9, 22))
        // The bound stop now has a free time to compare with: a spare of 0, so it fits.
        #expect(sd.leaveBy == clock(9, 22) && sd.leaveRule == .deadline && sd.spareSeconds == 0 && sd.issues.isEmpty)
        #expect(s.dayFlags.isEmpty)
    }

    @Test func aRunThatWouldMissTheBoundStopIsTimedBackAsBeforeAndTheDayIsFlagged() {
        let f = fuelThenDue()
        let s = scheduler.schedule(trip: f.trip, start: f.home, windows: [:], legs: f.drives,
                                   days: DaySettings(start: LocalTime(hour: 8, minute: 13)))
        let sf = s.schedule(for: f.fuel.id)!
        // Today's backward times: there by 9:12, so leave home by 9:12 − 60 min − its 11 min margin = 8:01, before 8:13.
        #expect(sf.arriveBy == clock(9, 12) && sf.leaveBy == clock(8, 1) && sf.departAt == nil && sf.dayStart == clock(8, 13))
        #expect(withoutDayStart(s.stops) == scheduler.schedule(trip: f.trip, start: f.home, windows: [:], legs: f.drives).stops)
        #expect(s.dayFlags == [0: [.beforeDayStart]])
    }

    @Test func theTripsFirstStopWithNoStartPlaceIsReachedAtTheDayStart() {
        let fuel = stop("fuel", day: 0, .goldenMorning, kind: .waypoint, dwell: 15)
        let next = stop("next", day: 0, .goldenMorning, lat: 40.1, kind: .waypoint)
        let t = makeTrip([fuel, next], days: 1)
        let l = legs(leg(fuel, next, minutes: 40))
        let s = scheduler.schedule(trip: t, start: nil, windows: [:], legs: l, days: DaySettings(start: eightAM))
        let sf = s.schedule(for: fuel.id)!, sn = s.schedule(for: next.id)!
        #expect(sf.legFromPrevious == nil && sf.leaveBy == nil && sf.leaveRule == nil)
        #expect(sf.arriveBy == clock(8, 0) && sf.dayStart == clock(8, 0) && sf.departAt == clock(8, 15))
        #expect(sn.leaveBy == clock(8, 15) && sn.arriveBy == clock(8, 55) && sn.dayStart == nil)
        // With no day start, as before: no times at all.
        let today = scheduler.schedule(trip: t, start: nil, windows: [:], legs: l)
        #expect(today.stops.allSatisfy { $0.arriveBy == nil && $0.leaveBy == nil && $0.departAt == nil })
    }

    @Test func aBoundStopIsNeverMovedOrFlaggedByTheDayStart() {
        // Day 1 opens with a sunrise stop after the lodging: park by 5:42, so leave by 5:04, long before an 8:00 start. The start
        // governs flexible stops only (accepted text of E25 (c)).
        let a = stop("a", day: 0, .goldenEvening)
        let hotel = stop("hotel", day: 0, .night, lat: 40.2, kind: .lodging)
        let sunrise = stop("sunrise", day: 1, .goldenMorning, lat: 40.4)
        let t = makeTrip([a, hotel, sunrise])
        let l = legs(leg(a, hotel, minutes: 20), leg(hotel, sunrise, minutes: 30))
        let started = scheduler.schedule(trip: t, start: nil, windows: standardWindows(t), legs: l, days: DaySettings(start: eightAM))
        #expect(started.schedule(for: sunrise.id)!.leaveBy == clock(5, 4, day: 1))
        #expect(started == scheduler.schedule(trip: t, start: nil, windows: standardWindows(t), legs: l))
    }

    @Test func aFuelStopBeforeASunriseShootIsTimedBackAsBeforeAndFlagged() {
        // FlexibleOpeners' night-then-sunrise day: b is due at 05:52, so the fuel stop must be left by 05:19:30 and reached by
        // 04:59:30, which means leaving `a` by 22:18:30 the night before. An 8:00 start cannot make it (`.beforeDayStart`), and
        // `a` frees you only at 23:10:01 (`.noRest`): both causes.
        let a = stop("a", day: 0, .night)
        let fuel = stop("fuel", day: 1, .goldenMorning, lat: 40.5, kind: .waypoint, dwell: 20)
        let b = stop("b", day: 1, .goldenMorning, lat: 40.6, walk: 0)
        let t = makeTrip([a, fuel, b])
        let l = legs(leg(a, fuel, minutes: 6 * 60), leg(fuel, b, minutes: 25))
        let s = scheduler.schedule(trip: t, start: nil, windows: standardWindows(t), legs: l, days: DaySettings(start: eightAM))
        let sf = s.schedule(for: fuel.id)!
        #expect(sf.leaveBy == clock(22, 18, 30) && sf.dayStart == clock(8, 0, day: 1) && sf.shortBySeconds != nil)
        #expect(withoutDayStart(s.stops) == scheduler.schedule(trip: t, start: nil, windows: standardWindows(t), legs: l).stops)
        #expect(s.dayFlags == [1: [.noRest, .beforeDayStart]])
    }

    @Test func anEveningBeforeTransferIsChainedAsBeforeWhateverTheDayStart() {
        let f = fuelDay(timings: [1: .eveningBefore])
        let s = scheduler.schedule(trip: f.trip, start: nil, windows: standardWindows(f.trip), legs: f.drives, days: DaySettings(start: eightAM))
        #expect(s.schedule(for: f.fuel.id)!.leaveBy == s.schedule(for: f.a.id)!.departAt)
        #expect(s == scheduler.schedule(trip: f.trip, start: nil, windows: standardWindows(f.trip), legs: f.drives))
    }

    @Test func aDriveMadeTheEveningBeforeCountsTowardTheDayBefore() {
        // The fuel stop's 126 min and b's 25 min: both Friday's under the morning rule (151 min); made the evening before, the
        // 126 min are Thursday's.
        func flags(_ timings: [Int: TransferTiming], limit: Int) -> [Int: [DayFlag]] {
            let f = fuelDay(timings: timings)
            return scheduler.schedule(trip: f.trip, start: nil, windows: standardWindows(f.trip), legs: f.drives,
                                      days: DaySettings(drivingLimitMinutes: limit)).dayFlags
        }
        #expect(flags([:], limit: 150) == [1: [.overDrivingLimit]])
        #expect(flags([:], limit: 151).isEmpty)
        #expect(flags([1: .eveningBefore], limit: 125) == [0: [.overDrivingLimit]])
        #expect(flags([1: .eveningBefore], limit: 126).isEmpty)
    }

    @Test func limitsAloneFlagDaysAndMoveNoTime() {
        let f = fuelDay()
        let limited = scheduler.schedule(trip: f.trip, start: nil, windows: standardWindows(f.trip), legs: f.drives,
                                         days: DaySettings(drivingLimitMinutes: 0, latestArrival: LocalTime(hour: 0, minute: 0)))
        #expect(limited.stops == scheduler.schedule(trip: f.trip, start: nil, windows: standardWindows(f.trip), legs: f.drives).stops)
        // Day 0 has no drive (its only stop opens the trip) and is reached at 17:00; day 1 drives 151 min and ends at 17:10.
        #expect(limited.dayFlags == [0: [.pastLatestArrival], 1: [.overDrivingLimit, .pastLatestArrival]])
    }

    @Test func orderingSuggestionsCountIssuesWithTheSameDaySettings() {
        // Day 0 is a 22 h drive to a waypoint; day 1 has its sunset stop before its sunrise stop. With an 8:00 start the waypoint
        // is reached at 6:00 on day 1, after the 5:04 leave-by of the sunrise stop that the light-first order puts first.
        let home = makePlace("home")
        let camp = stop("camp", day: 0, .goldenMorning, lat: 40.1, kind: .waypoint)
        let sunset = stop("sunset", day: 1, .goldenEvening, lat: 40.2)
        let sunrise = stop("sunrise", day: 1, .goldenMorning, lat: 40.3)
        let t = makeTrip([camp, sunset, sunrise], start: home)
        let w = standardWindows(t)
        let l = legs(startLeg(home, camp, minutes: 22 * 60), leg(camp, sunset, minutes: 30), leg(sunset, sunrise, minutes: 30),
                     leg(camp, sunrise, minutes: 30), leg(sunrise, sunset, minutes: 30))
        let eight = DaySettings(start: eightAM)
        let suggested = scheduler.suggestOrdering(trip: t, start: home, windows: w, legs: l, days: eight)
        #expect(suggested == [OrderingSuggestion(dayIndex: 1, order: [sunrise.id, sunset.id], issuesBefore: 2, issuesAfter: 1)])
        #expect(scheduler.schedule(trip: t, start: home, windows: w, legs: l, days: eight).issueCount == 2)
        // Without day settings, as before: the waypoint has no times, so nothing is checked against it.
        #expect(scheduler.suggestOrdering(trip: t, start: home, windows: w, legs: l)
                == [OrderingSuggestion(dayIndex: 1, order: [sunrise.id, sunset.id], issuesBefore: 2, issuesAfter: 0)])
    }

    /// From home, a 25 h drive to a hotel (day 0, overnight) reached at 9:00 on day 1; then on day 1 a fuel stop (30 min on,
    /// 10 min there) and a waypoint due at `due` (30 min on, an 8 min margin), with an 8:00 start.
    private func lateHotel(due: String) -> (fuel: Stop, schedule: TripSchedule) {
        let home = makePlace("home")
        let hotel = stop("hotel", day: 0, .night, lat: 40.1, kind: .lodging)
        let fuel = stop("fuel", day: 1, .goldenMorning, lat: 40.2, kind: .waypoint, dwell: 10)
        let bound = stop("due", day: 1, .goldenMorning, lat: 40.3, kind: .waypoint, fixed: due)
        let t = makeTrip([hotel, fuel, bound], start: home)
        let l = legs(startLeg(home, hotel, minutes: 1500), leg(hotel, fuel, minutes: 30), leg(fuel, bound, minutes: 30))
        return (fuel, scheduler.schedule(trip: t, start: home, windows: [:], legs: l, days: DaySettings(start: eightAM)))
    }

    @Test func aRunTimedBackBecauseThePreviousStopFreesYouLateIsFlaggedByCause() {
        // Due 10:00: leave fuel by 9:22. From 8:00 the run fits (fuel 8:30 to 8:40), from the hotel at 9:00 it does not (9:30 to
        // 9:40), so it is timed back: fuel by 9:12, left by 9:12 − 30 − 8 = 8:34. The hotel is the cause: `.noRest`.
        let a = lateHotel(due: "10:00")
        let fa = a.schedule.schedule(for: a.fuel.id)!
        #expect(fa.leaveBy == clock(8, 34, day: 1) && fa.arriveBy == clock(9, 12, day: 1) && fa.dayStart == clock(8, 0, day: 1))
        #expect(a.schedule.dayFlags == [1: [.noRest]])
        // Due 9:22: leave fuel by 8:44. It fits from 8:00 (8:40), not from 9:00: timed back to 8:34, left by 7:56. Before the
        // start, but the start is not the cause: `.noRest` only.
        let b = lateHotel(due: "09:22")
        #expect(b.schedule.schedule(for: b.fuel.id)!.leaveBy == clock(7, 56, day: 1) && b.schedule.dayFlags == [1: [.noRest]])
        // Due 9:00: leave fuel by 8:22. It misses from 8:00 too (8:40): timed back to 8:12, left by 7:34. Both causes.
        let c = lateHotel(due: "09:00")
        #expect(c.schedule.schedule(for: c.fuel.id)!.leaveBy == clock(7, 34, day: 1))
        #expect(c.schedule.dayFlags == [1: [.noRest, .beforeDayStart]])
    }

    @Test func aRunOfTwoFlexibleStopsIsTimedForwardOnlyWhenTheWholeRunMakesTheBoundStop() {
        // home → coffee (30 min, 15 there) → fuel (20 min, 10 there) → due at 10:00 (30 min, 8 min margin): fuel must be left by
        // 9:22, so 8:07 is the latest start that fits (8:07 + 30 + 15 + 20 + 10 = 9:22).
        let home = makePlace("home")
        let coffee = stop("coffee", day: 0, .goldenMorning, lat: 40.1, kind: .waypoint, dwell: 15)
        let fuel = stop("fuel", day: 0, .goldenMorning, lat: 40.2, kind: .waypoint, dwell: 10)
        let due = stop("due", day: 0, .goldenMorning, lat: 40.3, kind: .waypoint, fixed: "10:00")
        let t = makeTrip([coffee, fuel, due], days: 1, start: home)
        let l = legs(startLeg(home, coffee, minutes: 30), leg(coffee, fuel, minutes: 20), leg(fuel, due, minutes: 30))
        let fits = scheduler.schedule(trip: t, start: home, windows: [:], legs: l, days: DaySettings(start: LocalTime(hour: 8, minute: 7)))
        let fc = fits.schedule(for: coffee.id)!, ff = fits.schedule(for: fuel.id)!
        #expect(fc.leaveBy == clock(8, 7) && fc.arriveBy == clock(8, 37) && fc.departAt == clock(8, 52))
        #expect(ff.leaveBy == clock(8, 52) && ff.arriveBy == clock(9, 12) && ff.departAt == clock(9, 22))
        #expect(fits.schedule(for: due.id)!.spareSeconds == 0 && fits.dayFlags.isEmpty)
        // A minute later the run is timed back as today: fuel by 9:12, left by 9:12 − 20 − 7 = 8:45; coffee by 8:30, left by
        // 8:30 − 30 − 8 = 7:52, before 8:08.
        let late = scheduler.schedule(trip: t, start: home, windows: [:], legs: l, days: DaySettings(start: LocalTime(hour: 8, minute: 8)))
        #expect(late.schedule(for: fuel.id)!.leaveBy == clock(8, 45) && late.schedule(for: coffee.id)!.leaveBy == clock(7, 52))
        #expect(late.dayFlags == [0: [.beforeDayStart]])
    }

    @Test func anOvernightLodgingInsideTheRunEndsTheForwardChain() {
        // home → nap (a lodging, dwell 0, 60 min) → due at 18:00 (30 min, 8 min margin). The nap has no departure, so the run is
        // timed back as today: due left by 17:22, the nap reached by 17:22 and left home by 17:22 − 60 − 11 = 16:11: no flag.
        let home = makePlace("home")
        let nap = stop("nap", day: 0, .night, lat: 40.1, kind: .lodging)
        let due = stop("due", day: 0, .goldenMorning, lat: 40.2, kind: .waypoint, fixed: "18:00")
        let t = makeTrip([nap, due], days: 1, start: home)
        let l = legs(startLeg(home, nap, minutes: 60), leg(nap, due, minutes: 30))
        let s = scheduler.schedule(trip: t, start: home, windows: [:], legs: l, days: DaySettings(start: eightAM))
        let sn = s.schedule(for: nap.id)!
        #expect(sn.leaveBy == clock(16, 11) && sn.arriveBy == clock(17, 22) && sn.dayStart == clock(8, 0) && s.dayFlags.isEmpty)
        #expect(withoutDayStart(s.stops) == scheduler.schedule(trip: t, start: home, windows: [:], legs: l).stops)
    }

    @Test func theTripsFirstStopWithNoStartPlaceIsTimedBackFromABoundStopItWouldMiss() {
        // fuel (15 min there, no drive in), then a waypoint due at 9:00 (40 min on, a 9 min margin): fuel must be left by 8:11,
        // so a start of 7:56 is the latest that fits.
        let fuel = stop("fuel", day: 0, .goldenMorning, kind: .waypoint, dwell: 15)
        let due = stop("due", day: 0, .goldenMorning, lat: 40.1, kind: .waypoint, fixed: "09:00")
        let t = makeTrip([fuel, due], days: 1)
        let l = legs(leg(fuel, due, minutes: 40))
        func run(_ start: LocalTime) -> TripSchedule {
            scheduler.schedule(trip: t, start: nil, windows: [:], legs: l, days: DaySettings(start: start))
        }
        let fits = run(LocalTime(hour: 7, minute: 56))
        #expect(fits.schedule(for: fuel.id)!.arriveBy == clock(7, 56) && fits.schedule(for: fuel.id)!.departAt == clock(8, 11))
        #expect(fits.schedule(for: due.id)!.spareSeconds == 0 && fits.dayFlags.isEmpty)
        // From 8:00 it misses: timed back as today, there by 8:11 − 15 = 7:56 with no leave time, which is before the start.
        let misses = run(eightAM)
        let sf = misses.schedule(for: fuel.id)!
        #expect(sf.arriveBy == clock(7, 56) && sf.leaveBy == nil && sf.departAt == nil && sf.dayStart == clock(8, 0))
        #expect(misses.dayFlags == [0: [.beforeDayStart]])
    }

    @Test func anEveningBeforeArrivalIsCheckedOnTheEveningItIsMade() {
        // `a` frees you at 18:19:58.8 on day 0. Made the evening before, the 126 min drive reaches the fuel stop at 20:25:58.8 that
        // evening (shown 20:25): day 0's clock, the day its driving counts toward. Day 1 ends at `b`, 17:10.
        let f = fuelDay(timings: [1: .eveningBefore])
        func flags(latest: LocalTime) -> [Int: [DayFlag]] {
            scheduler.schedule(trip: f.trip, start: nil, windows: standardWindows(f.trip), legs: f.drives,
                               days: DaySettings(latestArrival: latest)).dayFlags
        }
        #expect(flags(latest: LocalTime(hour: 20, minute: 0)) == [0: [.pastLatestArrival]])
        #expect(flags(latest: LocalTime(hour: 20, minute: 25)).isEmpty)
        #expect(flags(latest: LocalTime(hour: 17, minute: 9)) == [0: [.pastLatestArrival], 1: [.pastLatestArrival]])
    }

    @Test func aDriveWithNoLeaveTimeCountsItsRoundedMinutes() {
        // No start and nothing bound: no stop has a time, so the 2 min 30 s drive counts as 3 minutes, as `BuildLayoutFacts`
        // counts a drive with no leave time.
        let x = stop("x", day: 0, .goldenMorning, kind: .waypoint)
        let y = stop("y", day: 0, .goldenMorning, lat: 40.1, kind: .waypoint)
        let t = makeTrip([x, y], days: 1)
        func flags(limit: Int) -> [Int: [DayFlag]] {
            scheduler.schedule(trip: t, start: nil, windows: [:], legs: legs(leg(x, y, minutes: 2.5)),
                               days: DaySettings(drivingLimitMinutes: limit)).dayFlags
        }
        #expect(flags(limit: 2) == [0: [.overDrivingLimit]])
        #expect(flags(limit: 3).isEmpty)
    }
}

/// The repository's sample trip as `SampleLibrary.seed` builds it (IterFeatures/Sample/SampleLibrary.swift on IterStore's
/// `TripTemplates.canyonCountry` and curated-spots.json), rebuilt here because IterPlanTests imports neither: Tue 8 to Fri 11
/// December 2026, an evening-before transfer asked for into Thursday, sample mode's straight-line legs and the real sun.
/// Friday is wireframes/SAMPLE-DATA.md section 4's last table.
private struct CanyonCountry {
    let trip: Trip
    let drives: [LegKey: Leg]
    let windows: SessionWindows

    init() {
        let stops = [
            Stop(place: makeBuilderPlace("Horseshoe Bend", "Page, AZ", 36.8791, -111.5104, "America/Phoenix", walk: 25), dayIndex: 0,
                 session: .goldenEvening),
            Stop(place: makeBuilderPlace("Lodging in Page", "Page, UT", 36.9147, -111.4558, "America/Phoenix", walk: nil), dayIndex: 0,
                 session: .night, fixedArrival: LocalTime(hour: 21, minute: 0), kind: .lodging),
            Stop(place: makeBuilderPlace("Monument Valley", "Navajo Nation, AZ/UT", 36.9804, -110.1128, "America/Denver", walk: nil),
                 dayIndex: 1, session: .goldenMorning),
            Stop(place: makeBuilderPlace("Dead Horse Point", "Dead Horse Point State Park, UT", 38.4708, -109.7405, "America/Denver",
                                         walk: 2), dayIndex: 1, session: .goldenEvening),
            Stop(place: makeBuilderPlace("Lodging in Moab", "Moab, UT", 38.5733, -109.5498, "America/Denver", walk: nil), dayIndex: 1,
                 session: .night, fixedArrival: LocalTime(hour: 21, minute: 30), kind: .lodging),
            Stop(place: makeBuilderPlace("Mesa Arch", "Canyonlands National Park, UT", 38.389, -109.8677, "America/Denver", walk: 10),
                 dayIndex: 2, session: .goldenMorning),
            Stop(place: makeBuilderPlace("Delicate Arch", "Arches National Park, UT", 38.7436, -109.4993, "America/Denver", walk: 50),
                 dayIndex: 2, session: .goldenEvening),
            Stop(place: makeBuilderPlace("Fuel in Hanksville", "Hanksville, UT", 38.3736, -110.7132, "America/Denver", walk: nil),
                 dayIndex: 3, session: .goldenMorning, dwellMinutes: 20, kind: .waypoint),
            Stop(place: makeBuilderPlace("Goblin Valley", "Goblin Valley State Park, UT", 38.5733, -110.7071, "America/Denver", walk: nil),
                 dayIndex: 3, session: .goldenEvening),
        ]
        let trip = Trip(name: "Canyon Country", startDay: LocalDay(year: 2026, month: 12, day: 8), dayCount: 4, stops: stops,
                        transferTimings: [2: .eveningBefore])
        var drives: [LegKey: Leg] = [:]
        for (a, b) in zip(stops, stops.dropFirst()) { drives[LegKey(a.id, b.id)] = Leg.estimate(from: a.place.coordinate, to: b.place.coordinate) }
        self.trip = trip
        self.drives = drives
        windows = scheduler.sessionWindows(for: trip, engine: LightEngine(ephemeris: Astronomy()))
    }

    var fuel: Stop { trip.stops[7] }
    var goblin: Stop { trip.stops[8] }

    func run(_ days: DaySettings) -> TripSchedule {
        scheduler.schedule(trip: trip, start: nil, windows: windows, legs: drives, days: days)
    }
}

@Suite struct DayStartCanyonCountry {
    @Test func fridayKeepsTodaysBackwardFiguresWithNoDayStart() {
        let c = CanyonCountry()
        let s = c.run(.none)
        let fuel = s.schedule(for: c.fuel.id)!, goblin = s.schedule(for: c.goblin.id)!
        // SAMPLE-DATA 4: leave Delicate Arch by 12:44 PM, park 2:50 PM, there by 3:08 PM for 20 min, leave by 3:28 PM, park by 4:00 PM.
        #expect(shown(fuel.leaveBy, in: denver) == "12:44")
        #expect(shown(fuel.leaveBy!.addingTimeInterval(fuel.legFromPrevious!.seconds), in: denver) == "14:50")
        #expect(shown(fuel.arriveBy, in: denver) == "15:08" && fuel.arriveBy == goblin.leaveBy!.addingTimeInterval(-20 * 60))
        #expect(fuel.departAt == nil && fuel.dayStart == nil && fuel.leaveRule == .flexible && fuel.transferTiming == .morning)
        #expect(shown(goblin.leaveBy, in: denver) == "15:28" && shown(goblin.arriveBy, in: denver) == "16:00")
        #expect(goblin.leaveRule == .afterOvernight && goblin.spareSeconds == nil)
        #expect(s.dayFlags.isEmpty)
    }

    @Test func fridayLeavesDelicateArchAtAnEightOClockStart() {
        let c = CanyonCountry()
        let today = c.run(.none)
        let s = c.run(DaySettings(start: eightAM))
        let fuel = s.schedule(for: c.fuel.id)!, goblin = s.schedule(for: c.goblin.id)!
        let drive = fuel.legFromPrevious!.seconds
        #expect(abs(drive - 7573.84) < 0.01)                                         // the straight-line estimate: 2 h 6 min 13.84 s
        // Leave Delicate Arch at the day start, 8:00 AM MST (15:00Z); at Fuel in Hanksville 10:06 AM; leave it 10:26 AM.
        #expect(fuel.leaveBy == Date(timeIntervalSince1970: 1_797_001_200) && fuel.dayStart == fuel.leaveBy)
        #expect(fuel.arriveBy == fuel.leaveBy!.addingTimeInterval(drive) && fuel.departAt == fuel.arriveBy!.addingTimeInterval(20 * 60))
        #expect(shown(fuel.leaveBy, in: denver) == "08:00" && shown(fuel.arriveBy, in: denver) == "10:06")
        #expect(shown(fuel.departAt, in: denver) == "10:26" && shownMinutes(from: fuel.leaveBy!, to: fuel.arriveBy!) == 126)
        #expect(fuel.leaveRule == .flexible && fuel.safetyMargin == 0 && fuel.issues == [.driveEstimated])
        // Goblin Valley keeps its leave-by, 3:28 PM, and now has a free time to compare with: a spare of 5 h 2 min, so it fits.
        let before = today.schedule(for: c.goblin.id)!
        #expect(goblin.leaveBy == before.leaveBy && goblin.arriveBy == before.arriveBy && goblin.window == before.window)
        #expect(goblin.leaveRule == .deadline && goblin.spareSeconds == goblin.leaveBy!.timeIntervalSince(fuel.departAt!))
        #expect(shownMinutes(from: fuel.departAt!, to: goblin.leaveBy!) == 302 && goblin.conflicts.isEmpty)
        // Nothing before Friday moves, and nothing is flagged.
        for stop in c.trip.stops where stop.dayIndex < 3 {
            #expect(s.schedule(for: stop.id) == today.schedule(for: stop.id), "\(stop.place.name)")
        }
        #expect(s.dayFlags.isEmpty)
    }
}

/// The two flags that name a setting's time compare it on the clock of the place where the leaving or the arriving happens, so a Day
/// pane may print the setting as set ("Leaves before 8:00 AM", "Arrives after 10:00 PM") with no zone. A Mountain trip whose stops here
/// are on Pacific time; in each pair one side would come out the other way on Mountain time.
@Suite struct DayFlagsOnThePlacesClock {
    private let m = Montana()

    /// A Pacific stop bound to be reached at `time` on Saturday, straight from Great Falls (Mountain): the day's last arrival.
    private func arrival(at time: String) -> (Stop, TripSchedule) {
        let spokane = stop("Spokane", day: 0, .goldenMorning, lat: 47.65878, lon: -117.42605, kind: .waypoint, fixed: time,
                           zone: "America/Los_Angeles")
        let s = m.run(m.trip([spokane]), legs(startLeg(m.greatFalls, spokane, minutes: 60)),
                      DaySettings(start: eightAM, latestArrival: LocalTime(hour: 22, minute: 0)))
        return (spokane, s)
    }

    @Test func aPacificArrivalIsCheckedAgainstTheLatestArrivalOnPacificTime() {
        // 9:30 PM PDT is 10:30 PM MDT: on Mountain time it would be after 10:00 PM. On its own clock it is not.
        let (early, silent) = arrival(at: "21:30")
        #expect(shown(silent.schedule(for: early.id)?.arriveBy, in: pacific) == "21:30")
        #expect(silent.dayFlags.isEmpty)
        let (late, flagged) = arrival(at: "22:15")
        #expect(shown(flagged.schedule(for: late.id)?.arriveBy, in: pacific) == "22:15")
        #expect(flagged.dayFlags == [0: [.pastLatestArrival]])
    }

    /// Sunday opens at a Pacific inn: a fuel stop (60 min on, 10 min there), then a waypoint due at `due` PDT (30 min on, an 8 min
    /// margin). Leaving the inn by `due` − 108 min makes it.
    private func morning(due: String) -> (Stop, TripSchedule) {
        let inn = stop("Sandpoint", day: 0, .night, lat: 48.27659, lon: -116.55325, kind: .lodging, zone: "America/Los_Angeles")
        let fuel = stop("Fuel", day: 1, .goldenMorning, lat: 48.0, lon: -117.0, kind: .waypoint, dwell: 10, zone: "America/Los_Angeles")
        let bound = stop("Due", day: 1, .goldenMorning, lat: 47.9, lon: -117.2, kind: .waypoint, fixed: due, zone: "America/Los_Angeles")
        let s = m.run(m.trip([inn, fuel, bound]),
                      legs(startLeg(m.greatFalls, inn, minutes: 60), leg(inn, fuel, minutes: 60), leg(fuel, bound, minutes: 30)),
                      DaySettings(start: eightAM))
        return (fuel, s)
    }

    @Test func aPacificMorningIsCheckedAgainstTheDayStartOnPacificTime() {
        // Due 10:00 PDT: leaving by 8:12 PDT makes it, so the run leaves at the 8:00 AM PDT start and nothing is flagged.
        let (fuel, silent) = morning(due: "10:00")
        let open = silent.schedule(for: fuel.id)
        #expect(shown(open?.dayStart, in: pacific) == "08:00" && shown(open?.leaveBy, in: pacific) == "08:00")
        #expect(silent.dayFlags.isEmpty)
        // Due 9:30 PDT: leaving at 8:00 PDT reaches the fuel stop's end at 9:10, after its 8:52 leave-by (9:30 − 30 − 8), so the run is
        // timed back to 9:30 − 38 − 10 − 60 − 11 = 7:31 PDT, before the start: flagged. On Mountain time the start would be 7:00 PDT,
        // which makes it (8:10 by 8:52), and nothing would be flagged.
        let (early, flagged) = morning(due: "09:30")
        let timedBack = flagged.schedule(for: early.id)
        #expect(shown(timedBack?.dayStart, in: pacific) == "08:00" && shown(timedBack?.leaveBy, in: pacific) == "07:31")
        #expect(flagged.dayFlags == [1: [.beforeDayStart]])
    }
}
