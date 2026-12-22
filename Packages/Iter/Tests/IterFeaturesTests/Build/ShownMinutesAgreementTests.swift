import Foundation
import Testing
import IterModel
import IterPlan
@testable import IterFeatures

// G19's condition (the Iter lead, A41, 06:12Z): before the Build copy of the timeline's minute rule (`BuildRowFactory.swift:44-48`)
// is replaced by `Scheduler.shownMinutes`, the two must agree on the vectors that matter. Both cut an instant to
// floor(seconds since 1970 / 60), so agreement is expected on every vector. Every expected figure was worked by hand and in
// tc9a/check/shown_minutes.py (python3 -I); the "wall" figure is what a clock in the vector's zone shows, the oracle for which side
// is right whenever the zone's offset does not change during the drive.

struct ShownMinutesVector: Sendable, CustomStringConvertible {
    let name: String
    /// The leave-by, seconds since 1970 (computed in Python from the wall time and zone in `name`).
    let leave: Double
    let seconds: Double
    let zone: String
    /// The minutes the timeline shows.
    let shown: Int
    /// The zone's offset is the same at both ends, so the wall-clock difference must equal `shown`.
    let sameOffset: Bool

    var description: String { name }
}

let shownMinutesVectors: [ShownMinutesVector] = [
    .init(name: "leave 15:00:47 UTC, 13 s", leave: 1_812_898_847, seconds: 13, zone: "UTC", shown: 1, sameOffset: true),
    .init(name: "leave 15:00:47 UTC, 7,290 s", leave: 1_812_898_847, seconds: 7_290, zone: "UTC", shown: 122, sameOffset: true),
    .init(name: "crossing a minute, 15:10:50 UTC, 20 s", leave: 1_812_899_450, seconds: 20, zone: "UTC", shown: 1, sameOffset: true),
    .init(name: "crossing an hour, 15:59:30 UTC, 60 s", leave: 1_812_902_370, seconds: 60, zone: "UTC", shown: 1, sameOffset: true),
    .init(name: "crossing hours, 15:59:47 UTC, 7,290 s", leave: 1_812_902_387, seconds: 7_290, zone: "UTC", shown: 122, sameOffset: true),
    .init(name: "Kolkata +5:30, 9:15:47, 2,715 s", leave: 1_812_858_347, seconds: 2_715, zone: "Asia/Kolkata", shown: 46, sameOffset: true),
    .init(name: "St John's -2:30, 9:15:47, 2,715 s", leave: 1_812_887_147, seconds: 2_715, zone: "America/St_Johns", shown: 46,
          sameOffset: true),
    .init(name: "Kathmandu +5:45, 9:15:47, 2,715 s", leave: 1_812_857_447, seconds: 2_715, zone: "Asia/Kathmandu", shown: 46,
          sameOffset: true),
    .init(name: "negative, 15:10:10 UTC, -30 s", leave: 1_812_899_410, seconds: -30, zone: "UTC", shown: -1, sameOffset: true),
    .init(name: "negative, 15:10:40 UTC, -30 s", leave: 1_812_899_440, seconds: -30, zone: "UTC", shown: 0, sameOffset: true),
    .init(name: "59.5 s from 15:20:00 UTC", leave: 1_812_900_000, seconds: 59.5, zone: "UTC", shown: 0, sameOffset: true),
    .init(name: "59.5 s from 15:20:00.5 UTC", leave: 1_812_900_000.5, seconds: 59.5, zone: "UTC", shown: 1, sameOffset: true),
    .init(name: "midnight, Denver 23:59:47, 13 s", leave: 1_812_952_787, seconds: 13, zone: "America/Denver", shown: 1, sameOffset: true),
    // The clock reads 1:59:30 then 3:00:30 (61 min) and 1:59:30 then 1:00:30 (-59 min); the drive took 60 s, and the timeline's
    // rule (both functions) says 1. These two only prove agreement, not the wall clock.
    .init(name: "spring forward, Denver 1:59:30 MST, 60 s", leave: 1_805_014_770, seconds: 60, zone: "America/Denver", shown: 1,
          sameOffset: false),
    .init(name: "fall back, Denver 1:59:30 MDT, 60 s", leave: 1_825_574_370, seconds: 60, zone: "America/Denver", shown: 1,
          sameOffset: false),
    .init(name: "sub-second, 15:30:59.75 UTC, 0.5 s", leave: 1_812_900_659.75, seconds: 0.5, zone: "UTC", shown: 1, sameOffset: true),
    .init(name: "before 1970, -30.25 s, 31 s", leave: -30.25, seconds: 31, zone: "UTC", shown: 1, sameOffset: true),
]

@Suite struct ShownMinutesAgreementTests {
    /// `Scheduler.shownMinutes` (the one public rule) against the Build copy, `BuildClock.minutes(from:to:)`, on every vector; and
    /// each against the figure worked by hand, and the wall clock where the offset holds.
    @Test(arguments: shownMinutesVectors)
    func theSchedulerAndTheBuildCopyAgree(_ v: ShownMinutesVector) throws {
        let leave = Date(timeIntervalSince1970: v.leave)
        let arrive = leave.addingTimeInterval(v.seconds)
        let scheduler = Scheduler.shownMinutes(seconds: v.seconds, leaveBy: leave)
        #expect(scheduler == BuildClock.minutes(from: leave, to: arrive))
        #expect(Scheduler.shownMinute(leave) == BuildClock.minute(leave))
        #expect(Scheduler.shownMinute(arrive) == BuildClock.minute(arrive))
        #expect(Scheduler.shownMinute(arrive) - Scheduler.shownMinute(leave) == scheduler)
        #expect(scheduler == v.shown)
        if v.sameOffset {
            let zone = try #require(TimeZone(identifier: v.zone))
            func wall(_ d: Date) -> Int { Int(((d.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: d))) / 60).rounded(.down)) }
            #expect(wall(arrive) - wall(leave) == v.shown)
        }
    }

    /// The literals are the wall times their names say: each leave-by is the scheduler's own `fixedInstant` of that wall minute, plus
    /// its seconds (the fall-back vector is the first 1:59, MDT, which `fixedInstant` picks).
    @Test func theZoneVectorsAreTheWallTimesTheyName() throws {
        let day = LocalDay(year: 2027, month: 6, day: 13)
        func at(_ hour: Int, _ minute: Int, _ zone: String, on date: LocalDay = day) throws -> Double {
            Scheduler.fixedInstant(LocalTime(hour: hour, minute: minute), day: date, in: try #require(TimeZone(identifier: zone)))
                .timeIntervalSince1970
        }
        #expect(try at(9, 15, "Asia/Kolkata") + 47 == 1_812_858_347)
        #expect(try at(9, 15, "America/St_Johns") + 47 == 1_812_887_147)
        #expect(try at(9, 15, "Asia/Kathmandu") + 47 == 1_812_857_447)
        #expect(try at(23, 59, "America/Denver") + 47 == 1_812_952_787)
        #expect(try at(1, 59, "America/Denver", on: LocalDay(year: 2027, month: 3, day: 14)) + 30 == 1_805_014_770)
        #expect(try at(1, 59, "America/Denver", on: LocalDay(year: 2027, month: 11, day: 7)) + 30 == 1_825_574_370)
        #expect(try at(15, 0, "UTC") + 47 == 1_812_898_847)
    }

    /// Without a leave-by both sides round the seconds half away from zero: `BuildRowFactory.swift:47` is quoted here as it stands.
    @Test func withoutALeaveByBothRound() {
        let cases: [(seconds: Double, shown: Int)] = [(7_290, 122), (7_289, 121), (29.75, 0), (30, 1), (-30, -1), (59.5, 1)]
        for c in cases {
            #expect(Scheduler.shownMinutes(seconds: c.seconds, leaveBy: nil) == Int((c.seconds / 60).rounded()))
            #expect(Scheduler.shownMinutes(seconds: c.seconds, leaveBy: nil) == c.shown)
        }
    }
}
