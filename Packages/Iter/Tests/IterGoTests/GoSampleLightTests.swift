import Foundation
import Testing
import IterAstro
import IterGoActivity
import IterModel
import IterPlan
import IterSky

// E23, O26: the Go sample agrees with the light engine. This bundle sees IterSky and IterPlan, which the fixture's own module
// (IterGoActivity) does not, so the check is made here: every window in every `GoSample` case, taken at its `renderNow`, is
// `LightEngine.sessionWindow` for the stop's place and day, and the fixture's copy of the margin is Go's.

private let moabZone = TimeZone(identifier: "America/Denver")!
private let engine = LightEngine(ephemeris: Astronomy())
/// Day 0 of "Canyonlands Weekend": Sat 24 October 2026.
private let firstDay = LocalDay(year: 2026, month: 10, day: 24)

private func hm(_ date: Date?) -> String {
    guard let date else { return "nil" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = moabZone
    f.dateFormat = "HH:mm"
    return f.string(from: date)
}

private func place(of stop: GoStopInfo) -> Place {
    Place(name: stop.name, coordinate: stop.coordinate, timeZoneIdentifier: stop.timeZoneIdentifier, category: .desert, origin: .user)
}

/// Every stop the snapshot mentions, by id.
private func stops(in s: GoSnapshot) -> [UUID: GoStopInfo] {
    var out: [UUID: GoStopInfo] = [:]
    for stop in [s.current, s.next].compactMap({ $0 }) + (s.schedule ?? []).map(\.stop) { out[stop.id] = stop }
    return out
}

/// The engine's window for a stop's own kind, day and place.
private func engineWindow(_ stop: GoStopInfo, kind: LightWindowKind) -> TimeSpan? {
    engine.sessionWindow(for: place(of: stop), kind: kind, on: firstDay.adding(days: stop.dayIndex))
}

@Suite("Go sample light") struct GoSampleLightTests {
    @Test(arguments: GoSample.allCases)
    func everyWindowInTheSampleIsTheLightEnginesWithinAMinute(_ sample: GoSample) throws {
        let s = sample.snapshot(now: sample.renderNow)
        var checked = 0
        func close(_ got: Date?, _ expected: Date, _ what: String) {
            guard let got else { Issue.record("\(sample): \(what) is missing"); return }
            #expect(abs(got.timeIntervalSince(expected)) <= 60, "\(sample) \(what): \(hm(got)) against the engine's \(hm(expected))")
        }
        let known = stops(in: s)
        for stop in known.values {
            guard let kind = stop.windowKind else {
                #expect(stop.kind == .lodging && stop.windowStart == nil && stop.windowEnd == nil, "\(sample) \(stop.name) has no window")
                continue
            }
            let expected = try #require(engineWindow(stop, kind: kind), "\(sample): the engine has no \(kind) at \(stop.name)")
            close(stop.windowStart, expected.start, "\(stop.name) window start")
            close(stop.windowEnd, expected.end, "\(stop.name) window end")
            // Set up begins 20 minutes before the window.
            if let setUpBy = stop.setUpBy { #expect(abs(setUpBy.timeIntervalSince(expected.start) + 20 * 60) <= 60, "\(sample) \(stop.name) set up") }
            checked += 1
        }
        if let sky = s.sky, let kind = sky.windowKind {
            let stop = try #require(sky.stopID.flatMap { known[$0] })
            let expected = try #require(engineWindow(stop, kind: kind))
            close(sky.windowStart, expected.start, "sky window start")
            close(sky.windowEnd, expected.end, "sky window end")
            checked += 1
        }
        if let alternative = s.alternative, let kind = alternative.windowKind {
            // The alternative is a stop of the trip; find it by id among the schedule's stops, else by name in the snapshot's own list.
            let stop = try #require(known[alternative.stopID] ?? mesaArch(in: s), "\(sample): the alternative is not a known stop")
            let expected = try #require(engineWindow(stop, kind: kind))
            close(alternative.windowStart, expected.start, "alternative window start")
            checked += 1
        }
        if sample != .idle && sample != .finished { #expect(checked > 0, "\(sample) checked nothing") }
    }

    /// Mesa Arch is the stop the alternatives point at; the drive-in cases do not list it in the schedule.
    private func mesaArch(in s: GoSnapshot) -> GoStopInfo? {
        let place = engine.windows(for: Place(name: "Mesa Arch", coordinate: Coordinate(latitude: 38.3873, longitude: -109.8695),
                                              timeZoneIdentifier: "America/Denver", category: .desert, origin: .user), on: firstDay)
        guard !place.isEmpty else { return nil }
        return GoStopInfo(id: UUID(uuidString: "5A3E0000-0000-4000-8000-000000000002")!, number: 2, name: "Mesa Arch", kind: .light, dayIndex: 0,
                          coordinate: Coordinate(latitude: 38.3873, longitude: -109.8695), timeZoneIdentifier: "America/Denver")
    }

    @Test func mesaArchsBlueEveningStartsAtSunsetAsTheEngineHasIt() throws {
        // DESIGN E23: Mesa Arch, Sat 24 Oct 2026: golden evening 5:52 to 6:29 PM, blue evening 6:29 to 6:56 PM.
        let s = GoSample.leaveSoon.snapshot(now: GoSample.leaveSoon.renderNow)
        let mesa = try #require(s.next)
        #expect(mesa.name == "Mesa Arch" && mesa.windowKind == .blueEvening)
        let golden = try #require(engineWindow(mesa, kind: .goldenEvening)), blue = try #require(engineWindow(mesa, kind: .blueEvening))
        #expect([hm(golden.start), hm(golden.end), hm(blue.start), hm(blue.end)] == ["17:52", "18:29", "18:29", "18:56"])
        #expect(golden.end == blue.start)                                                   // the engine: blue evening starts at sunset
        #expect([hm(mesa.windowStart), hm(mesa.windowEnd)] == ["18:29", "18:56"])           // the fixture, to the minute
        #expect(hm(mesa.setUpBy) == "18:09" && hm(mesa.arriveBy) == "18:01")                // 20 min set up, 8 min walk in
    }

    @Test func leaveSoonIsFourSeventeenAndLeaveInElevenMinutes() throws {
        let now = GoSample.leaveSoon.renderNow
        let s = GoSample.leaveSoon.snapshot(now: now)
        #expect(hm(now) == "16:17")
        let leave = try #require(s.leave), drive = try #require(s.drive), next = try #require(s.next)
        let leaveBy = try #require(leave.leaveBy)
        #expect(hm(leaveBy) == "16:28" && leaveBy.timeIntervalSince(now) == 11 * 60)
        // Blue hour 6:29 PM - set up 20 min - walk in 8 min - margin 13 min - drive 1 h 20 min = leave by 4:28 PM.
        #expect(drive.driveSeconds == 4800)
        let margin = LiveSchedule.safetyMargin(forDriveSeconds: drive.driveSeconds)
        #expect(margin == 780)
        #expect(leaveBy == next.windowStart!.addingTimeInterval(-(20 + 8) * 60 - drive.driveSeconds - margin))
        #expect(hm(drive.arrival) == "17:48")                                                   // park at leave-by: 5:48 PM
    }

    @Test func theFixturesMarginIsGos() {
        for seconds in stride(from: 0.0, through: 36_000, by: 137) {
            #expect(GoSample.safetyMargin(forDriveSeconds: seconds) == LiveSchedule.safetyMargin(forDriveSeconds: seconds))
        }
        #expect(GoSample.safetyMargin(forDriveSeconds: -5) == LiveSchedule.safetyMargin(forDriveSeconds: -5))
    }

    @Test(arguments: GoSample.allCases)
    func theLeaveByOfEveryCaseIsArriveByMinusTheDriveAndGosMargin(_ sample: GoSample) throws {
        let s = sample.snapshot(now: sample.renderNow)
        guard let next = s.next, next.windowStart != nil, let drive = s.drive, let leaveBy = s.leave?.leaveBy, let arriveBy = next.arriveBy else { return }
        let margin = LiveSchedule.safetyMargin(forDriveSeconds: drive.driveSeconds)
        #expect(abs(leaveBy.timeIntervalSince(arriveBy.addingTimeInterval(-drive.driveSeconds - margin))) < 1, "\(sample)")
        // Every later row of the schedule has its leave-by at its own arrive-by less its drive and margin. (The first row's arrival is
        // when you would get there from now, which is after leave-by once you are driving.)
        for item in (s.schedule ?? []).dropFirst() {
            guard let itemLeave = item.leaveBy, let arrival = item.arrival, let by = item.stop.arriveBy else { continue }
            // A row nothing holds back is a drive after its leave-by; a late or missed one is held by the stop before it, so it arrives later.
            guard let status = item.status, status != .late, status != .missed else {
                #expect(arrival >= itemLeave, "\(sample) \(item.stop.name)")
                continue
            }
            let driveSeconds = arrival.timeIntervalSince(itemLeave)
            let itemMargin = LiveSchedule.safetyMargin(forDriveSeconds: driveSeconds)
            #expect(abs(itemLeave.addingTimeInterval(driveSeconds + itemMargin).timeIntervalSince(by)) < 1, "\(sample) \(item.stop.name)")
        }
    }

    @Test func sunsetAtDeadHorsePointEndsGoldenHourAMinuteBeforeBlueHourBeginsAtMesaArch() throws {
        // Why the at-stop cases skip Mesa Arch: golden hour at Dead Horse Point ends at 6:28 PM and Mesa Arch's blue hour begins at
        // 6:29 PM 19 minutes away, so staying to the end of one costs the other. The stay-cost cases pay for the 7:10 PM check-in instead.
        let s = GoSample.atStopStayCost.snapshot(now: GoSample.atStopStayCost.renderNow)
        let dh = try #require(s.current)
        let golden = try #require(engineWindow(dh, kind: .goldenEvening))
        #expect(hm(golden.start) == "17:51" && hm(golden.end) == "18:28")
        let mesa = GoSample.leaveSoon.snapshot(now: GoSample.leaveSoon.renderNow).next
        let blue = try #require(mesa.flatMap { engineWindow($0, kind: .blueEvening) })
        #expect(hm(blue.start) == "18:29" && golden.end.addingTimeInterval(60) > blue.start - 1)
        let stay = try #require(s.stay)
        #expect(hm(stay.plannedDeparture) == "18:28" && hm(stay.latestDeparture) == "18:04")
        #expect(hm(GoSample.atStopStayCost.renderNow) == "17:58")
        // Leave by 6:04 PM is 6 minutes away, so "Leave soon" is true at 5:58 PM.
        let leaveBy = try #require(s.leave?.leaveBy)
        #expect(s.leave?.status == .leaveSoon && leaveBy.timeIntervalSince(s.generatedAt) < 15 * 60 && leaveBy > s.generatedAt)
        // 7:10 PM check-in, 55 min of driving and a margin of 5 min + 5 min 30 s: 6:04:30 PM.
        let drive = try #require(s.drive)
        #expect(drive.driveSeconds == 3300 && LiveSchedule.safetyMargin(forDriveSeconds: 3300) == 630)
        #expect(abs(leaveBy.timeIntervalSince(s.next!.arriveBy!.addingTimeInterval(-3300 - 630))) < 1)
    }

    @Test func aSampleTakenAtAnotherNowMovesWithIt() throws {
        // The samples stay relative to the `now` passed in (tests and the widget placeholder use any now); at its own `renderNow` the
        // windows are the engine's, and an hour later every time is an hour later.
        let base = GoSample.leaveSoon.snapshot(now: GoSample.leaveSoon.renderNow)
        let later = GoSample.leaveSoon.snapshot(now: GoSample.leaveSoon.renderNow.addingTimeInterval(3600))
        #expect(later.next?.windowStart == base.next?.windowStart?.addingTimeInterval(3600))
        #expect(later.leave?.leaveBy == base.leave?.leaveBy?.addingTimeInterval(3600))
    }
}
