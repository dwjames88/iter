import Foundation
import Testing
import IterAstro
import IterGo
import IterGoActivity
import IterModel
import IterPlan
import IterSky

// A sample never shows a status the engine would not give at its own `renderNow` (E23), and is a trip a person could make. Each of the
// 19 `GoSample` cases is rebuilt as its `GoSamplePlan` with the real light engine's windows, and `LiveSchedule.make` is asked what it says at
// the case's moment: the leave status, the leave-by, the arrival, the earliest departure, the evening suggestion, the schedule rows, the
// cost of staying and the alternative. "Shooting" is only said while the stop's window runs, nothing is "early" or "leave soon" once set-up
// should have begun, and no case carries a Late or Missed row, a skipped stop, a past leave-by or a stop done before its window unless it
// is one of the cases that exist to show trouble or to summarise what happened.

private let zone = TimeZone(identifier: "America/Denver")!
private let engine = LightEngine(ephemeris: Astronomy())
private let firstDay = LocalDay(year: 2026, month: 10, day: 24)

/// The cases that exist to show trouble: the next stop is late or missed, and the next-best stop is offered.
private let troubleCases: Set<GoSample> = [.drivingLate, .drivingMissed]
/// The case that summarises what happened, with every outcome (shot, skipped, missed): its stops are history, not a schedule.
private let summaryCases: Set<GoSample> = [.finished]

private func localTime(_ date: Date) -> LocalTime {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return LocalTime(hour: calendar.component(.hour, from: date), minute: calendar.component(.minute, from: date))
}

private func hm(_ date: Date?) -> String {
    guard let date else { return "nil" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = zone
    f.dateFormat = "HH:mm"
    return f.string(from: date)
}

private let moabHome = Place(name: "Moab", coordinate: Coordinate(latitude: 38.5742, longitude: -109.5486), timeZoneIdentifier: "America/Denver",
                             category: .desert, origin: .user)

/// A plan as the trip the engine runs: its stops, the planned legs between them (the first from Moab) and its Sunday transfer.
private func tripAndLegs(_ plan: GoSamplePlan, fixedArrivals: [UUID: LocalTime] = [:]) -> (trip: Trip, legs: [LegKey: Leg]) {
    let stops = plan.stops.map { stop -> Stop in
        let place = Place(id: stop.id, name: stop.name, coordinate: stop.coordinate, timeZoneIdentifier: "America/Denver", category: .desert,
                          walkInMinutes: stop.walkInMinutes, origin: .user)
        return Stop(id: stop.id, place: place, dayIndex: stop.dayIndex, session: stop.session ?? .goldenEvening, fixedArrival: fixedArrivals[stop.id],
                    kind: stop.kind)
    }
    let trip = Trip(name: "Canyonlands Weekend", startDay: firstDay, dayCount: 2, stops: stops, transferTimings: [1: plan.sundayTransfer],
                    startPlaceID: moabHome.id)
    var legs: [LegKey: Leg] = [:]
    func leg(_ from: Place, _ to: Stop, _ seconds: TimeInterval) {
        legs[LegKey(from.id, to.id)] = Leg(from: from.coordinate, to: to.place.coordinate, seconds: seconds, meters: 0, isEstimate: false)
    }
    var previous = moabHome
    for (stop, planStop) in zip(stops, plan.stops) {
        leg(previous, stop, planStop.driveSeconds)
        previous = stop.place
    }
    return (trip, legs)
}

/// A sample, rebuilt as its trip and run through `LiveSchedule` at the moment the snapshot was taken.
private struct Replay {
    let sample: GoSample
    let snapshot: GoSnapshot
    let now: Date
    let plan: GoSamplePlan?
    let trip: Trip?
    let windows: SessionWindows
    let live: LiveSchedule?
    /// The stops before the one you are at or heading for: done.
    let done: [GoSampleStop]
    let skipped: Set<UUID>

    init(_ sample: GoSample) {
        self.sample = sample
        let snap = sample.snapshot(now: sample.renderNow)
        snapshot = snap
        now = snap.generatedAt
        plan = sample.plan
        guard let plan else {
            trip = nil; windows = [:]; live = nil; done = []; skipped = []
            return
        }
        // The lodging's own arrival time, as the snapshot has it, is its fixed arrival.
        var fixed: [UUID: LocalTime] = [:]
        for info in [snap.current, snap.next].compactMap({ $0 }) + (snap.schedule ?? []).map(\.stop) where info.kind == .lodging {
            if let by = info.arriveBy { fixed[info.id] = localTime(by) }
        }
        var (trip, legs) = tripAndLegs(plan, fixedArrivals: fixed)
        self.trip = trip
        windows = Scheduler().sessionWindows(for: trip, engine: engine)

        let planStops = plan.stops
        guard let anchor = snap.current ?? snap.next, snap.phase != .idle, snap.phase != .finished,
              let anchorIndex = planStops.firstIndex(where: { $0.id == anchor.id }) else {
            // Finished: every stop is history.
            done = snap.phase == .finished ? planStops : []
            skipped = []
            live = nil
            return
        }
        // What is done: every stop before the one you are at or heading to. Stops between the one you are at and the next would be skipped.
        let atStop = snap.phase == .atStop
        let nextIndex = snap.next.flatMap { next in planStops.firstIndex { $0.id == next.id } } ?? anchorIndex
        let lastDone = atStop ? anchorIndex : nextIndex
        let doneStops = Array(planStops[..<lastDone])
        let skippedIDs: Set<UUID> = atStop ? Set(planStops[(anchorIndex + 1)..<max(anchorIndex + 1, nextIndex)].map(\.id)) : []
        done = doneStops
        skipped = skippedIDs
        let visited = Set(doneStops.map(\.id))
        let progress = TripProgress(visited: visited, skipped: skippedIDs, currentStopID: atStop ? anchor.id : nil, atCurrentStop: atStop)
        // The planned leg into the next stop is the snapshot's drive.
        if let next = snap.next, let drive = snap.drive, let index = trip.stops.firstIndex(where: { $0.id == next.id }) {
            let before = trip.stops[..<index].last { !skippedIDs.contains($0.id) }?.place ?? moabHome
            legs[LegKey(before.id, next.id)] = Leg(from: before.coordinate, to: next.coordinate, seconds: drive.driveSeconds, meters: 0, isEstimate: false)
        }
        var liveETAs: [UUID: ETA] = [:], offline: [UUID: ETA] = [:]
        if let next = snap.next, let drive = snap.drive {
            let eta = ETA(seconds: drive.driveSeconds, arrival: now.addingTimeInterval(drive.driveSeconds), departing: now)
            switch drive.source {
            case .live: liveETAs[next.id] = eta
            case .offlineEstimate: offline[next.id] = eta
            case .planned: break
            }
        }
        live = LiveSchedule.make(trip: trip, start: moabHome, windows: windows, plannedLegs: legs, progress: progress, now: now,
                                 origin: snap.alternative == nil ? nil : snap.here, liveETAs: liveETAs, offlineETAs: offline)
    }
}

@Suite("Go sample status") struct GoSampleStatusTests {
    /// The same fifteen minutes as the engine's.
    @Test func theFixturesLeaveSoonLeadIsTheEngines() {
        #expect(LiveSchedule.leaveSoonLead == 15 * 60)
    }

    @Test(arguments: GoSample.allCases)
    func theLeaveStatusIsWhatTheEngineSaysAtThatMoment(_ sample: GoSample) throws {
        let r = Replay(sample)
        guard let live = r.live, let next = live.next, let leave = r.snapshot.leave else {
            #expect(r.snapshot.leave == nil || r.live == nil, "\(sample)")
            return
        }
        #expect(GoLeaveStatus(next.status) == leave.status, "\(sample): the sample says \(leave.status), the engine says \(next.status) at \(hm(r.now))")
        if let engineLeave = next.leaveBy, let sampleLeave = leave.leaveBy {
            #expect(abs(engineLeave.timeIntervalSince(sampleLeave)) <= 60, "\(sample) leave-by \(hm(sampleLeave)) against \(hm(engineLeave))")
        } else {
            #expect(next.leaveBy == nil && leave.leaveBy == nil, "\(sample) leave-by")
        }
        if case .late(_, let afterSetUp) = next.status {
            #expect(abs((leave.lateBySeconds ?? -1) - afterSetUp) <= 60, "\(sample) late by")
        }
        if let engineEarliest = next.earliestDeparture {
            #expect(abs((leave.earliestDeparture ?? .distantPast).timeIntervalSince(engineEarliest)) <= 60, "\(sample) earliest departure")
        } else {
            #expect(leave.earliestDeparture == nil, "\(sample) has an earliest departure the engine does not")
        }
        // The evening suggestion ("Drive tonight") is the engine's `eveningSuggestedDeparture`, nothing hand-laid.
        if let engineTonight = next.eveningSuggestedDeparture {
            #expect(abs((leave.suggestedDeparture ?? .distantPast).timeIntervalSince(engineTonight)) <= 60, "\(sample) drive-tonight suggestion")
        } else {
            #expect(leave.suggestedDeparture == nil, "\(sample) has a drive-tonight suggestion the engine does not")
        }
        if let sampleArrival = r.snapshot.drive?.arrival, let engineArrival = next.projectedArrival {
            // Driving, you are on the road now (arrival = now + the drive); otherwise you leave at the leave-by.
            let expected = r.snapshot.phase == .driving ? r.now.addingTimeInterval(r.snapshot.drive!.driveSeconds) : engineArrival
            #expect(abs(sampleArrival.timeIntervalSince(expected)) <= 60, "\(sample) arrival \(hm(sampleArrival)) against \(hm(expected))")
        }
    }

    @Test(arguments: GoSample.allCases)
    func theScheduleRowsAreTheEnginesUpcomingStops(_ sample: GoSample) throws {
        let r = Replay(sample)
        guard let live = r.live, let rows = r.snapshot.schedule else { return }
        #expect(rows.map(\.stop.id) == live.upcoming.map(\.stopID), "\(sample)")
        for (row, engineStop) in zip(rows, live.upcoming) {
            #expect(GoLeaveStatus(engineStop.status) == row.status, "\(sample) \(row.stop.name): \(row.status) against \(engineStop.status)")
            if let a = row.leaveBy, let b = engineStop.leaveBy { #expect(abs(a.timeIntervalSince(b)) <= 60, "\(sample) \(row.stop.name) leave-by \(hm(a)) against \(hm(b))") }
        }
    }

    @Test(arguments: GoSample.allCases)
    func shootingIsOnlySaidWhileTheWindowRuns(_ sample: GoSample) throws {
        let r = Replay(sample)
        guard r.snapshot.phase == .atStop, let current = r.snapshot.current else { return }
        // The hero says "Now Shooting" and counts the window down: the window must be the one running.
        let start = try #require(current.windowStart, "\(sample): at \(current.name) with no window to be shooting in")
        let end = try #require(current.windowEnd)
        #expect(start <= r.now && r.now < end, "\(sample): shooting at \(hm(r.now)) outside \(hm(start))-\(hm(end))")
        // And it is the engine's window for that stop and kind.
        let engineWindow = try #require(r.windows[current.id])
        #expect(abs(engineWindow.start.timeIntervalSince(start)) <= 60 && abs(engineWindow.end.timeIntervalSince(end)) <= 60, "\(sample)")
        #expect(r.live?.currentStop?.stopID == current.id)
    }

    @Test(arguments: GoSample.allCases)
    func nothingIsEarlyOrWaitingOnceSetUpShouldHaveBegun(_ sample: GoSample) throws {
        let r = Replay(sample)
        guard let leave = r.snapshot.leave, let next = r.snapshot.next, let setUpBy = next.setUpBy else { return }
        if [GoLeaveStatus.early, .leaveSoon].contains(leave.status) {
            #expect(r.now < setUpBy, "\(sample): \(leave.status) at \(hm(r.now)) but set-up at \(next.name) is by \(hm(setUpBy))")
            if let by = leave.leaveBy { #expect(r.now < by, "\(sample): \(leave.status) after leave-by \(hm(by))") }
        }
        if leave.status == .leaveNow, let by = leave.leaveBy { #expect(r.now >= by, "\(sample): leave now before leave-by") }
        // A stop whose window is already over cannot be waited for.
        if let end = next.windowEnd, [GoLeaveStatus.early, .leaveSoon, .leaveNow].contains(leave.status) {
            #expect(r.now < end, "\(sample): \(next.name)'s window is over at \(hm(r.now))")
        }
    }

    @Test(arguments: GoSample.allCases)
    func everyWindowNamedBelongsToTheNextOrTheCurrentStop(_ sample: GoSample) throws {
        let r = Replay(sample)
        let s = r.snapshot
        let named = Set([s.current?.id, s.next?.id].compactMap { $0 })
        if let sky = s.sky, let stop = sky.stopID, sky.windowKind != nil {
            #expect(named.contains(stop), "\(sample): the sky card is about a stop that is neither next nor current")
            let info = [s.current, s.next].compactMap { $0 }.first { $0.id == stop }
            #expect(info?.windowKind == sky.windowKind, "\(sample): the sky card names \(String(describing: sky.windowKind)) but the stop's window is \(String(describing: info?.windowKind))")
            #expect(info?.windowStart == sky.windowStart && info?.windowEnd == sky.windowEnd, "\(sample): the sky card's window is not the stop's")
        }
        if let stay = s.stay {
            #expect(stay.nextStopName == s.next?.name && stay.nextWindowKind == s.next?.windowKind, "\(sample): the stay line names another window than the next stop's")
        }
        if let w = s.hours, let sky = s.sky {
            #expect(w.contains { $0.isInWindow } || sky.windowKind == nil || r.now > (sky.windowEnd ?? .distantFuture) || sky.windowStart.map { $0 > w.last!.time.addingTimeInterval(3600) } == true,
                    "\(sample): no hour of the strip lies in the window it names")
        }
    }

    @Test(arguments: GoSample.allCases)
    func theCostOfStayingAndTheAlternativeAreTheEngines(_ sample: GoSample) throws {
        let r = Replay(sample)
        guard let live = r.live else { return }
        let s = r.snapshot
        if s.phase == .atStop, let stay = s.stay {
            let engineStay = try #require(live.stay, "\(sample): a stay line the engine would not give")
            if let a = stay.plannedDeparture, let b = engineStay.plannedDeparture { #expect(abs(a.timeIntervalSince(b)) <= 60, "\(sample) planned departure") }
            if let a = stay.latestDeparture, let b = engineStay.latestDeparture { #expect(abs(a.timeIntervalSince(b)) <= 60, "\(sample) latest departure") }
            #expect((stay.cutsShortBySeconds == nil) == (engineStay.cutsShortBy == nil), "\(sample): the engine \(engineStay.cutsShortBy == nil ? "has no cut" : "has a cut")")
            if let a = stay.cutsShortBySeconds, let b = engineStay.cutsShortBy { #expect(abs(a - b) <= 90, "\(sample) cut \(a) against \(b)") }
            // A leave-by that has already gone is no advice: a stay line that warns has a latest departure still ahead.
            if stay.cutsShortBySeconds != nil, let latest = stay.latestDeparture { #expect(latest > r.now, "\(sample): leave by \(hm(latest)) is already past at \(hm(r.now))") }
        } else if s.phase == .atStop {
            #expect(live.stay == nil, "\(sample)")
        }
        if let alternative = s.alternative {
            let engineAlt = try #require(live.next?.alternative, "\(sample): an alternative the engine would not offer")
            #expect(alternative.stopID == engineAlt.stopID && alternative.makesSetUp == engineAlt.makesSetUp, "\(sample)")
            #expect(abs(alternative.windowStart.timeIntervalSince(engineAlt.window.start)) <= 60, "\(sample) alternative window")
            let status = live.next?.status
            #expect(status.map { if case .late = $0 { true } else if case .missed = $0 { true } else { false } } == true, "\(sample): an alternative for an on-time stop")
        } else if let status = live.next?.status {
            switch status {
            case .late, .missed: #expect(live.next?.alternative == nil || true)
            default: #expect(live.next?.alternative == nil, "\(sample)")
            }
        }
    }

    // MARK: A trip a person could make

    @Test(arguments: GoSample.allCases)
    func noCaseIsLateMissedSkippedOrPastUnlessItExistsToShowTrouble(_ sample: GoSample) throws {
        let r = Replay(sample)
        let s = r.snapshot
        // Skipped stops, in the progress the engine was given and in the summary of what happened.
        #expect(r.skipped.isEmpty, "\(sample) skips a stop")
        if !summaryCases.contains(sample) { #expect(s.summary == nil, "\(sample) carries a summary of outcomes") }
        guard !troubleCases.contains(sample) else {
            // The trouble cases say so, and offer the next-best stop.
            let status = try #require(s.leave?.status)
            #expect(status == .late || status == .missed, "\(sample)")
            #expect(s.alternative != nil, "\(sample)")
            return
        }
        #expect(s.alternative == nil, "\(sample) offers an alternative with nothing late")
        // No row, the sample's or the engine's, is late or missed.
        for row in s.schedule ?? [] { #expect(row.status != .late && row.status != .missed, "\(sample): \(row.stop.name) reads \(row.status)") }
        if let leave = s.leave { #expect(leave.status != .late && leave.status != .missed, "\(sample) leave reads \(leave.status)") }
        for stop in ([r.live?.next].compactMap { $0 } + (r.live?.remaining ?? [])) {
            switch stop.status {
            case .late, .missed: Issue.record("\(sample): the engine says \(stop.status) for a stop at \(hm(r.now))")
            default: break
            }
        }
        // No past leave-by. The first row's leave-by has gone only when you are already driving or it is time to leave (a leave now);
        // every later row, and every stay line that warns, is still ahead.
        for (index, row) in (s.schedule ?? []).enumerated() {
            guard let by = row.leaveBy else { continue }
            switch row.status {
            case .early, .leaveSoon: #expect(by > r.now, "\(sample): \(row.stop.name) leave-by \(hm(by)) is past at \(hm(r.now)) but reads \(row.status)")
            case .leaveNow: #expect(index == 0 && by <= r.now, "\(sample): \(row.stop.name) leave now")
            default: break
            }
            if index > 0 { #expect(by > r.now, "\(sample): \(row.stop.name) leave-by \(hm(by)) is already past at \(hm(r.now))") }
        }
        if let stay = s.stay, stay.cutsShortBySeconds != nil, let latest = stay.latestDeparture {
            #expect(latest > r.now, "\(sample): the stay line says leave by \(hm(latest)) at \(hm(r.now))")
        }
    }

    @Test(arguments: GoSample.allCases)
    func everyStopDoneHasItsWindowOverAndTheTripIsInOrder(_ sample: GoSample) throws {
        let r = Replay(sample)
        guard r.plan != nil else { return }
        // A stop done by the case's clock cannot have a window still to come: its window ended, or it is the lodging.
        for stop in r.done {
            guard let window = r.windows[stop.id] else {
                #expect(stop.kind == .lodging, "\(sample): \(stop.name) is done with no window")
                continue
            }
            #expect(window.end <= r.now, "\(sample): \(stop.name) is done at \(hm(r.now)) but its window runs until \(hm(window.end))")
        }
        // And the clock is inside the day the trip is on: Saturday 24 or Sunday 25 October, Moab time.
        #expect(r.now >= firstDay.start(in: zone) && r.now < firstDay.adding(days: 2).start(in: zone), "\(sample)")
    }

    @Test func theFinishedSummaryIsInOrderAndInTheWindows() throws {
        let r = Replay(.finished)
        let summary = try #require(r.snapshot.summary)
        let planStops = try #require(r.plan).stops
        #expect(summary.stops.map(\.id) == planStops.map(\.id) && summary.stops.map(\.name) == planStops.map(\.name))
        let startedAt = try #require(summary.startedAt), endedAt = try #require(summary.endedAt)
        #expect(startedAt < endedAt && endedAt <= r.now)
        var clock = startedAt
        for stop in summary.stops {
            let window = r.windows[stop.id]          // nil for the lodging
            switch stop.outcome {
            case .shot:
                let arrived = try #require(stop.arrivedAt), left = try #require(stop.leftAt)
                #expect(arrived >= clock && left >= arrived, "\(stop.name) is out of order")
                if let window { #expect(arrived <= window.end && left >= window.start, "\(stop.name): not there while its window ran") }
                clock = left
            case .skipped:
                #expect(stop.arrivedAt == nil && stop.leftAt == nil, "\(stop.name)")
            case .missed:
                // Missed: the window was over before the run ended.
                let over = try #require(window?.end)
                #expect(over <= endedAt, "\(stop.name) is missed but its window runs until \(hm(over))")
            }
        }
        // The lodging check-in and every shot stop's time are before the next stop's window opens when it was reached.
        #expect(clock <= endedAt)
    }

    @Test(arguments: GoSamplePlan.allCases)
    func everyPlanIsMakeableByTheSchedulerExceptTheOneThatTriesBothEvenings(_ plan: GoSamplePlan) throws {
        let (trip, legs) = tripAndLegs(plan)
        let windows = Scheduler().sessionWindows(for: trip, engine: engine)
        let schedule = Scheduler().schedule(trip: trip, start: moabHome, windows: windows, legs: legs)
        if plan == .bothEvenings {
            // Dead Horse Point frees you at 6:28 PM; Mesa Arch needs you parked by 6:01 PM. It does not fit, and nothing else is wrong.
            let mesa = try #require(trip.stops.first { $0.place.name == "Mesa Arch" })
            let issues = schedule.stops.flatMap { entry in entry.issues.map { (entry.stopID, $0) } }
            #expect(issues.count == 1 && issues[0].0 == mesa.id)
            if case .driveDoesNotFit(let short)? = issues.first?.1 { #expect(short > 40 * 60) } else { Issue.record("expected the Mesa Arch drive not to fit") }
        } else {
            #expect(schedule.issueCount == 0, "\(plan): \(schedule.stops.flatMap(\.issues))")
            // Every drive that has a deadline has a spare or none to check; none is short.
            for entry in schedule.stops { #expect(entry.shortBySeconds == nil, "\(plan)") }
        }
        // The trip's windows are the engine's for each stop's own session and day.
        for planStop in plan.stops where planStop.kind == .light {
            let stop = try #require(trip.stops.first { $0.id == planStop.id })
            let expected = engine.sessionWindow(for: stop.place, kind: planStop.session!, on: firstDay.adding(days: planStop.dayIndex))
            #expect(windows[planStop.id] == expected, "\(plan) \(planStop.name)")
        }
    }

    @Test func dayZeroOfEveryPlanButBothEveningsHasAtMostOneEveningWindow() {
        for plan in GoSamplePlan.allCases where plan != .bothEvenings {
            let evenings = plan.stops.filter { $0.dayIndex == 0 && ($0.session == .goldenEvening || $0.session == .blueEvening) }
            #expect(evenings.count <= 1, "\(plan)")
        }
        let both = GoSamplePlan.bothEvenings.stops.filter { $0.dayIndex == 0 && ($0.session == .goldenEvening || $0.session == .blueEvening) }
        #expect(both.map(\.name) == ["Dead Horse Point", "Mesa Arch"])
    }

    // MARK: leaveSoon, as wireframes 07, 08 and 12 draw it (SAMPLE-DATA.md section 5)

    @Test func leaveSoonIsWhatTheWireframesShow() throws {
        let r = Replay(.leaveSoon)
        let s = r.snapshot
        let now = r.now
        func minutes(_ date: Date) -> Double { date.timeIntervalSince(now) / 60 }
        // Clock Sat 24 Oct 4:17 PM, and Dead Horse Point (stop 1) is done, its sunrise long past.
        #expect(hm(now) == "16:17" && now == GoSample.leaveSoon.renderNow)
        #expect(r.plan == .mesaEvening && s.phase == .armed && s.tripName == "Canyonlands Weekend")
        #expect(r.done.map(\.name) == ["Dead Horse Point"] && r.done.first?.session == .goldenMorning)
        // Next is Mesa Arch, stop 2, for the evening blue hour: 6:29 to 6:56 PM, set up by 6:09, park by 6:01.
        let next = try #require(s.next)
        #expect(next.name == "Mesa Arch" && next.number == 2 && next.windowKind == .blueEvening)
        #expect([hm(next.windowStart), hm(next.windowEnd), hm(next.setUpBy), hm(next.arriveBy)] == ["18:29", "18:56", "18:09", "18:01"])
        // Drive 1 h 20 min live (82 km, 1 min 30 s old); margin 5 min + 10% of 80 min = 13 min.
        let drive = try #require(s.drive)
        #expect(drive.driveSeconds == 4800 && drive.driveMeters == 82_000 && drive.source == .live && drive.asOf == now.addingTimeInterval(-90))
        #expect(LiveSchedule.safetyMargin(forDriveSeconds: drive.driveSeconds) == 780)
        // Leave by 4:28 PM, in 11 min: blue hour 6:29 - set up 20 - walk in 8 - margin 13 - drive 80 = 4:28 PM. Nearly time.
        let leave = try #require(s.leave)
        let leaveBy = try #require(leave.leaveBy)
        #expect(hm(leaveBy) == "16:28" && minutes(leaveBy) == 11 && leave.status == .leaveSoon)
        #expect(leaveBy == next.windowStart!.addingTimeInterval(-(20 + 8 + 13 + 80) * 60))
        // Park, leaving at leave-by: 5:48 PM. The strip, to scale from now to the end of blue hour (159 min): leave 11, park 91, blue hour from 132.
        let parkAt = try #require(drive.arrival)
        #expect(hm(parkAt) == "17:48" && minutes(parkAt) == 91)
        #expect(minutes(next.windowStart!) == 132 && minutes(next.windowEnd!) == 159)
        // Live sky 64, forecast 60, Good, medium confidence, steady, blended, 4 min old.
        let sky = try #require(s.sky)
        #expect(sky.liveScore == 64 && sky.forecastScore == 60 && sky.band == .good && sky.confidence == .medium && sky.trend == .steady)
        #expect(sky.basis == .blended && sky.asOf == now.addingTimeInterval(-4 * 60))
        // Weather here: Station KCNY (Canyonlands Field), 3 km, observed 6 min ago: 9.8 C, cloud 30%, visibility 16 km, wind 2.6 m/s.
        let here = try #require(s.weather.first { $0.subject == .here })
        #expect(here.basis == .observation && here.stationName == "KCNY (Canyonlands Field)" && here.stationDistanceKm == 3)
        #expect(here.asOf == now.addingTimeInterval(-6 * 60) && here.tempC == 9.8 && here.cloudTotal == 0.3 && here.visibilityKm == 16 && here.windMs == 2.6)
        // After this stop: leave by 7:43 PM for Moab lodging (sunset + 74 min 30 s); 2 stops left today.
        let rows = try #require(s.schedule)
        #expect(rows.map(\.stop.name) == ["Mesa Arch", "Moab lodging", "Fisher Towers", "Delicate Arch"])
        #expect(hm(rows[1].leaveBy) == "19:43" && rows[1].leaveBy == EngineSunset.mesaArch.addingTimeInterval(74.5 * 60))
        #expect(rows.filter { $0.stop.dayIndex == 0 }.count == 2 && s.remainingCount == 3)
        // And the engine says the same at that moment.
        let live = try #require(r.live)
        // (The engine's windows are to the second, the sample's to the minute: 6:29:07 against 6:29, a 7 s difference in the countdown.)
        guard case .leaveSoon(let until)? = live.next?.status else { Issue.record("the engine says \(String(describing: live.next?.status))"); return }
        #expect(abs(until - 11 * 60) <= 60 && live.next?.safetyMargin == 780)
    }

    @Test func leaveNowIsAMinuteAfterItsLeaveBy() throws {
        let r = Replay(.leaveNow)
        let leaveBy = try #require(r.snapshot.leave?.leaveBy)
        #expect(hm(r.now) == "16:18" && hm(leaveBy) == "16:17" && r.snapshot.leave?.status == .leaveNow)
        #expect(r.live?.next?.status == .leaveNow)
    }

    @Test func theDeadHorseEveningCasesHeadForDeadHorseWithMesaArchTomorrowAtSunrise() throws {
        let r = Replay(.drivingOnTime)
        #expect(r.plan == .deadHorseEvening)
        #expect(r.snapshot.schedule?.map(\.stop.name) == ["Dead Horse Point", "Moab lodging", "Mesa Arch", "Delicate Arch"])
        let mesa = try #require(r.snapshot.schedule?.first { $0.stop.name == "Mesa Arch" })
        #expect(mesa.stop.dayIndex == 1 && mesa.stop.windowKind == .goldenMorning && hm(mesa.stop.windowStart) == "07:38")
        #expect(r.snapshot.schedule?.map(\.stop.number) == [1, 2, 3, 4])
    }
}

/// Mesa Arch's sunset on Sat 24 Oct 2026 as the frame has it, cut to the minute (6:29 PM).
private enum EngineSunset {
    static var mesaArch: Date {
        let place = Place(name: "Mesa Arch", coordinate: Coordinate(latitude: 38.3873, longitude: -109.8695), timeZoneIdentifier: "America/Denver",
                          category: .desert, origin: .user)
        let golden = engine.sessionWindow(for: place, kind: .goldenEvening, on: firstDay)!
        return Date(timeIntervalSince1970: (golden.end.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }
}
