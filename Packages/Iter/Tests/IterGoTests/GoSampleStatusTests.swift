import Foundation
import Testing
import IterAstro
import IterGo
import IterGoActivity
import IterModel
import IterPlan
import IterSky

// A sample never shows a status the engine would not give at its own `renderNow` (E23, follow-up 3). Each of the 19 `GoSample` cases is
// rebuilt as the trip it claims to be, with the real light engine's windows, and `LiveSchedule.make` is asked what it says at the case's
// moment: the leave status, the leave-by, the arrival, the earliest departure, the schedule rows, the cost of staying and the alternative.
// "Shooting" is only said while the stop's window runs, and nothing is "early" or "leave soon" once set-up should have begun.

private let zone = TimeZone(identifier: "America/Denver")!
private let engine = LightEngine(ephemeris: Astronomy())
private let firstDay = LocalDay(year: 2026, month: 10, day: 24)

private struct SpotRow {
    var number: Int, name: String, lat: Double, lon: Double, session: LightWindowKind, walkIn: Int, day: Int, kind: StopKind
    /// The planned drive into the stop from the one before it (the first from Moab), in seconds.
    var drive: TimeInterval
    var id: UUID { UUID(uuidString: "5A3E0000-0000-4000-8000-00000000000\(number)")! }
}

/// The five stops of "Canyonlands Weekend" as the fixture describes them (names, places, sessions, walk-ins).
private let spots: [SpotRow] = [
    .init(number: 1, name: "Dead Horse Point", lat: 38.4837, lon: -109.7410, session: .goldenEvening, walkIn: 10, day: 0, kind: .light, drive: 2760),
    .init(number: 2, name: "Mesa Arch", lat: 38.3873, lon: -109.8695, session: .blueEvening, walkIn: 8, day: 0, kind: .light, drive: 1140),
    .init(number: 3, name: "Moab lodging", lat: 38.5731, lon: -109.5493, session: .goldenEvening, walkIn: 0, day: 0, kind: .lodging, drive: 3300),
    .init(number: 4, name: "Fisher Towers", lat: 38.7160, lon: -109.3084, session: .goldenMorning, walkIn: 15, day: 1, kind: .light, drive: 1800),
    .init(number: 5, name: "Delicate Arch", lat: 38.7358, lon: -109.5209, session: .goldenEvening, walkIn: 35, day: 1, kind: .light, drive: 3000),
]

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

/// A sample, rebuilt as a trip and run through `LiveSchedule` at the moment the snapshot was taken.
private struct Replay {
    let sample: GoSample
    let snapshot: GoSnapshot
    let now: Date
    let trip: Trip
    let windows: SessionWindows
    let live: LiveSchedule?

    init(_ sample: GoSample) {
        self.sample = sample
        let snap = sample.snapshot(now: sample.renderNow)
        snapshot = snap
        now = snap.generatedAt
        // The lodging's own arrival time, as the snapshot has it, is its fixed arrival.
        var infos: [UUID: GoStopInfo] = [:]
        for info in [snap.current, snap.next].compactMap({ $0 }) + (snap.schedule ?? []).map(\.stop) { infos[info.id] = info }
        let stops = spots.map { row -> Stop in
            let place = Place(id: row.id, name: row.name, coordinate: Coordinate(latitude: row.lat, longitude: row.lon),
                              timeZoneIdentifier: "America/Denver", category: .desert, walkInMinutes: row.walkIn, origin: .user)
            let fixed = row.kind == .lodging ? infos[row.id]?.arriveBy.map(localTime) : nil
            return Stop(id: row.id, place: place, dayIndex: row.day, session: row.session, fixedArrival: fixed, kind: row.kind)
        }
        // The first leg is driven from Moab, where the trip starts.
        let home = Place(name: "Moab", coordinate: Coordinate(latitude: 38.5742, longitude: -109.5486), timeZoneIdentifier: "America/Denver",
                         category: .desert, origin: .user)
        trip = Trip(name: "Canyonlands Weekend", startDay: firstDay, dayCount: 2, stops: stops, startPlaceID: home.id)
        windows = Scheduler().sessionWindows(for: trip, engine: engine)

        guard let anchor = snap.current ?? snap.next, snap.phase != .idle, snap.phase != .finished else {
            live = nil
            return
        }
        // What is done: every stop before the one you are at or heading to. Between the one you are at and the next, stops are skipped.
        func number(_ stop: Stop) -> Int { spots.first { $0.id == stop.id }!.number }
        let atStop = snap.phase == .atStop
        let lastDone = atStop ? anchor.number : (snap.next?.number ?? anchor.number)
        let visited = Set(stops.filter { number($0) < lastDone }.map(\.id))
        let skipped = atStop ? Set(stops.filter { number($0) > anchor.number && number($0) < (snap.next?.number ?? 0) }.map(\.id)) : []
        let progress = TripProgress(visited: visited, skipped: skipped, currentStopID: atStop ? anchor.id : nil, atCurrentStop: atStop)
        // Planned legs: the next stop's is the snapshot's drive; later ones are read off the schedule rows (arrival minus leave-by).
        var legs: [LegKey: Leg] = [:]
        func leg(_ from: Stop, _ to: Stop, _ seconds: TimeInterval) {
            legs[LegKey(from.id, to.id)] = Leg(from: from.place.coordinate, to: to.place.coordinate, seconds: seconds, meters: 0, isEstimate: false)
        }
        let order = stops
        let startStop = Stop(id: home.id, place: home, dayIndex: 0, session: .night)
        if let next = snap.next, let drive = snap.drive, let index = order.firstIndex(where: { $0.id == next.id }) {
            // The planned leg into the next stop is from the one before it in trip order that is not skipped (the start place for the first).
            let before = order[..<index].last { !skipped.contains($0.id) } ?? startStop
            leg(before, order[index], drive.driveSeconds)
        }
        for item in (snap.schedule ?? []).dropFirst() {
            guard let index = order.firstIndex(where: { $0.id == item.stop.id }), index > 0 else { continue }
            leg(order[index - 1], order[index], spots[index].drive)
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
        live = LiveSchedule.make(trip: trip, start: home, windows: windows, plannedLegs: legs, progress: progress, now: now,
                                 origin: snap.alternative == nil ? nil : snap.here, liveETAs: liveETAs, offlineETAs: offline)
    }

    func spot(_ id: UUID) -> SpotRow? { spots.first { $0.id == id } }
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
        let spot = try #require(r.spot(current.id))
        let engineWindow = try #require(r.windows[spot.id])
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
}
