import Foundation
import Testing
import IterGo
import IterGoActivity
import IterModel
import IterPlan
import IterSky
import IterConditions

private func input(_ rig: RunRig, now: Date, conditions: GoConditionsState = GoConditionsState(), eta: GoETAFacts = GoETAFacts(),
                   fix: LocationFix? = nil, power: PowerState = .normal, etaLive: ETA? = nil, plannedLegs: [LegKey: Leg] = [:]) -> GoSnapshotInput {
    let origin = fix?.coordinate
    let live = LiveSchedule.make(trip: rig.fx.trip, start: rig.fx.home, windows: rig.fx.windows, plannedLegs: plannedLegs, progress: rig.run.progress, now: now,
                                 origin: origin, liveETAs: etaLive.map { [rig.fx.s1.id: $0] } ?? [:])
    return GoSnapshotInput(now: now, trip: rig.fx.trip, run: rig.run, live: live, windows: rig.fx.windows, conditions: conditions, eta: eta, lastFix: fix,
                           power: power)
}

@Test func snapshotIdleWithoutARun() {
    let rig = RunRig()
    var i = input(rig, now: RunFixture.h(8))
    i.run = nil
    let s = GoSnapshotBuilder.build(i)
    #expect(s.phase == .idle && s.runID == nil && s.next == nil)
}

@Test func snapshotArmedFillsStopsLeaveAndDrive() throws {
    let rig = RunRig()
    let now = RunFixture.h(8)
    let s = GoSnapshotBuilder.build(input(rig, now: now))
    #expect(s.phase == .armed && s.tripID == rig.fx.trip.id && s.runID == rig.run.id && s.tripName == "Run")
    let next = try #require(s.next)
    #expect(next.id == rig.fx.s1.id && next.number == 1 && next.name == "S1" && next.kind == .light && next.timeZoneIdentifier == "UTC")
    #expect(next.windowStart == RunFixture.h(10) && next.windowEnd == RunFixture.h(11))
    #expect(next.setUpBy == RunFixture.h(10).addingTimeInterval(-20 * 60) && next.arriveBy == next.setUpBy)
    #expect(next.windowKind == .goldenMorning)
    #expect(s.current == nil && s.remainingCount == 4)
    let leave = try #require(s.leave)
    #expect(leave.leaveBy != nil && leave.status == .early && leave.lateBySeconds == nil && leave.suggestedDeparture == nil)
    // No leg was stored for this trip, so the drive is the straight line between the places: an estimate, and the snapshot says so.
    let drive = try #require(s.drive)
    #expect(drive.source == .offlineEstimate && drive.driveMeters == nil && drive.driveSeconds > 0)
    #expect(s.stay == nil && s.undo == nil && s.alternative == nil)
    // No live ETA yet: the ETA is stale; the location is not (not driving).
    #expect(s.freshness.etaIsStale && !s.freshness.locationIsStale && !s.freshness.isOffline)
}

/// The same armed snapshot with the leg a router worked out (and Build handed over): the planned drive, with its own seconds.
@Test func snapshotArmedWithARoutedLegReadsPlanned() throws {
    let rig = RunRig()
    let routed = Leg(from: rig.fx.home.coordinate, to: rig.fx.s1.place.coordinate, seconds: 2_345, meters: 51_000, isEstimate: false)
    let s = GoSnapshotBuilder.build(input(rig, now: RunFixture.h(8), plannedLegs: [LegKey(rig.fx.home.id, rig.fx.s1.id): routed]))
    let drive = try #require(s.drive)
    #expect(drive.source == .planned && drive.driveSeconds == 2_345)
}

@Test func snapshotDrivingArrivesNowPlusDriveAndFlagsStaleLocation() throws {
    let rig = RunRig.driving(to: RunFixture().s1, now: RunFixture.h(8))
    let now = RunFixture.h(8).addingTimeInterval(600)
    let eta = ETA(seconds: 900, arrival: now.addingTimeInterval(900), departing: now)
    let fix = rig.fx.fix(RunFixture.offset(RunFixture.origin, east: 5_000), speed: 20, at: now.addingTimeInterval(-60))
    var facts = GoETAFacts(fetchedAt: now.addingTimeInterval(-30), meters: 12_345, isOffline: false, cadence: 180)
    var s = GoSnapshotBuilder.build(input(rig, now: now, eta: facts, fix: fix, etaLive: eta))
    #expect(s.phase == .driving)
    #expect(s.drive?.source == .live && s.drive?.driveMeters == 12_345 && s.drive?.asOf == now.addingTimeInterval(-30))
    #expect(s.drive?.arrival == now.addingTimeInterval(900))
    #expect(s.freshness.etaIsStale == false && s.freshness.locationIsStale == false && s.freshness.locationAsOf == fix.timestamp)
    #expect(s.sources.contains("Apple Maps"))
    // ETA stale after twice its cadence; location stale after 5 min while driving.
    facts.fetchedAt = now.addingTimeInterval(-7 * 60)
    let old = rig.fx.fix(RunFixture.offset(RunFixture.origin, east: 5_000), speed: 20, at: now.addingTimeInterval(-6 * 60))
    s = GoSnapshotBuilder.build(input(rig, now: now, eta: facts, fix: old, etaLive: eta))
    #expect(s.freshness.etaIsStale && s.freshness.locationIsStale)
    // Offline: reflected; power saving: reflected.
    facts.isOffline = true
    s = GoSnapshotBuilder.build(input(rig, now: now, eta: facts, fix: fix, power: PowerState(isLowPowerMode: true)))
    #expect(s.freshness.isOffline && s.freshness.isPowerSaving)
}

@Test func snapshotAtStopCarriesStayAndUndo() throws {
    var rig = RunRig.driving(to: RunFixture().s1, now: RunFixture.h(9))
    rig.fix(near: rig.fx.s1, east: 0, speed: 0, at: RunFixture.h(9.5))
    #expect(rig.run.phase == .atStop)
    let now = RunFixture.h(9.5)
    let s = GoSnapshotBuilder.build(input(rig, now: now))
    #expect(s.phase == .atStop && s.current?.name == "S1" && s.next?.name == "S2")
    let stay = try #require(s.stay)
    #expect(stay.plannedDeparture == RunFixture.h(11) && stay.nextStopName == "S2" && stay.nextWindowKind == .goldenEvening)
    #expect(stay.cutsShortBySeconds == nil)
    let undo = try #require(s.undo)
    #expect(undo.toPhase == .atStop && undo.stopID == rig.fx.s1.id && undo.stopName == "S1" && undo.expiresAt == now.addingTimeInterval(120))
    // After two minutes it is gone.
    #expect(GoSnapshotBuilder.build(input(rig, now: now.addingTimeInterval(121))).undo == nil)
}

@Test func snapshotLateShowsAlternativeAndLateness() throws {
    var rig = RunRig(now: RunFixture.h(9.9))
    rig.run.visits[rig.fx.s1.id]?.status = .pending
    let now = RunFixture.h(9.9)
    let fix = rig.fx.fix(rig.fx.home.coordinate, at: now)
    let s = GoSnapshotBuilder.build(input(rig, now: now, fix: fix))
    let leave = try #require(s.leave)
    #expect(leave.status == .late || leave.status == .missed)
    #expect((leave.lateBySeconds ?? 0) > 0)
    #expect(s.alternative?.name == "S2" && s.alternative?.windowStart == RunFixture.h(17))
}

@Test func snapshotEveningBeforeSuggestsTonight() throws {
    let w = SimWorld([SimStopSpec(name: "D", eastKm: 70, session: .goldenEvening, day: 1, window: (41, 42)),
                      SimStopSpec(name: "C", eastKm: 130, session: .goldenMorning, day: 2, window: (54.5, 55.5))],
                     transfers: [2: .eveningBefore], dayCount: 3)
    var run = TripRun.start(trip: w.trip, runID: UUID(), at: w.stop(0).id, now: simH(40), alreadyThere: true)
    run.visits[w.stop(0).id]?.status = .arrived
    let live = LiveSchedule.make(trip: w.trip, start: w.home, windows: w.windows, plannedLegs: w.plannedLegs, progress: run.progress, now: simH(40.5),
                                 origin: nil, liveETAs: [:])
    let s = GoSnapshotBuilder.build(GoSnapshotInput(now: simH(40.5), trip: w.trip, run: run, live: live, windows: w.windows))
    #expect(s.next?.name == "C")
    #expect(s.leave?.suggestedDeparture == simH(42))
    #expect((s.leave?.leaveBy ?? .distantPast) > simH(50))
}

@Test func snapshotConditionsOnlyForTheNextStop() throws {
    let rig = RunRig()
    let s1 = rig.fx.s1, s2 = rig.fx.s2
    let now = RunFixture.h(8)
    func sky(_ id: UUID, _ live: Int) -> GoSkyInfo {
        GoSkyInfo(stopID: id, windowKind: .goldenMorning, windowStart: RunFixture.h(10), windowEnd: RunFixture.h(11), liveScore: live, forecastScore: 45,
                  band: .good, confidence: .high, trend: .rising, basis: .blended, asOf: now, notice: nil, isStale: false)
    }
    func weather(_ subject: GoWeatherInfo.Subject) -> GoWeatherInfo {
        GoWeatherInfo(subject: subject, basis: .observation, tempC: 4, cloudTotal: 0.3, visibilityKm: 20, precipChance: 0, windMs: 2, stationName: "K",
                      stationDistanceKm: 5, asOf: now)
    }
    let alert = GoAlertInfo(id: "a", event: "Wind", headline: nil, severity: "Moderate", ends: nil)
    var c = GoConditionsState(sky: sky(s1.id, 72), weather: [weather(.here), weather(.stop(s1.id)), weather(.stop(s2.id))], alerts: [alert],
                              packBuiltAt: now.addingTimeInterval(-3600), conditionsAsOf: now.addingTimeInterval(-120), isStale: true, isOffline: true)
    var s = GoSnapshotBuilder.build(input(rig, now: now, conditions: c))
    #expect(s.sky?.liveScore == 72 && s.sky?.displayScore == 72)
    #expect(s.weather.count == 2 && s.alerts == [alert])
    #expect(s.freshness.conditionsAsOf == now.addingTimeInterval(-120) && s.freshness.packBuiltAt == now.addingTimeInterval(-3600))
    #expect(s.freshness.conditionsAreStale && s.freshness.isOffline)
    // A sky about another stop is not shown.
    c.sky = sky(s2.id, 30)
    s = GoSnapshotBuilder.build(input(rig, now: now, conditions: c))
    #expect(s.sky == nil)
    // The activity content mirrors it.
    let content = GoActivityContent(snapshot: GoSnapshotBuilder.build(input(rig, now: now, conditions: GoConditionsState(sky: sky(s1.id, 72)))))
    #expect(content.liveScore == 72 && content.nextStopName == "S1" && content.status == .early)
}

@Test func snapshotFinishedAndPausedAreQuiet() throws {
    var rig = RunRig(now: RunFixture.h(8))
    rig.send(.user(.pause), at: RunFixture.h(8))
    var s = GoSnapshotBuilder.build(input(rig, now: RunFixture.h(8.1)))
    #expect(s.phase == .paused && !s.freshness.etaIsStale && s.freshness.nextRefreshAt == nil)
    rig.send(.user(.resume), at: RunFixture.h(8.2))
    rig.send(.user(.end), at: RunFixture.h(8.3))
    s = GoSnapshotBuilder.build(input(rig, now: RunFixture.h(8.4)))
    #expect(s.phase == .finished && !s.freshness.etaIsStale && !s.freshness.conditionsAreStale)
}

@Test func sampleDataIsFlaggedAndNeverCreditsAppleMaps() throws {
    let rig = RunRig()
    let now = RunFixture.h(9)
    let eta = ETA(seconds: 1200, arrival: now.addingTimeInterval(1200), departing: now)
    let fix = LocationFix(coordinate: rig.fx.home.coordinate, accuracyM: 5, timestamp: now)
    let facts = GoETAFacts(fetchedAt: now, meters: 9_000)
    var sample = input(rig, now: now, eta: facts, fix: fix, etaLive: eta)
    let real = GoSnapshotBuilder.build(sample)
    #expect(real.drive?.source == .live && real.sources.contains("Apple Maps") && real.isSampleData == nil)
    sample.isSampleData = true
    let s = GoSnapshotBuilder.build(sample)
    #expect(s.isSampleData == true)
    #expect(!s.sources.contains("Apple Maps") && s.sourceDetails?.contains { $0.name == "Apple Maps" } != true)
    #expect(GoActivityContent(snapshot: s).isSampleData == true && GoActivityContent(snapshot: real).isSampleData == nil)
    // It survives the App Group file.
    let again = try JSONDecoder().decode(GoSnapshot.self, from: JSONEncoder().encode(s))
    #expect(again.isSampleData == true)
}

// MARK: A finished run keeps no drive (DESIGN.md 1.7, R14-1; the App Group rule: nothing from Apple Maps, and nothing worked out from
// its distances or durations, is written to the App Group, and go-snapshot.json lives there).
//
// A finished snapshot with a stop left still names that stop as `next`. These tests end a run whose first remaining stop is a lodging, and
// one whose first remaining stop is a waypoint, each after a drive from a light stop. The run is built twice, in a world with no drive
// anywhere and in a world where every leg, the live ETA, the offline ETA and the origin carry a large, different drive; the finished
// snapshots must be equal, field for field, and the world-with-drives' in-progress snapshot must differ (so the worlds really differ).

private struct FinishedRun {
    var trip: Trip
    var windows: SessionWindows
    var home: Place
    /// The first stop left undone: what a finished snapshot names as `next`.
    var left: Stop
    var driving: TripRun
    var finished: TripRun
    var endedAt: Date
}

private func finishedRun(stops: [Stop], first: Stop, left: Stop, windows: SessionWindows) -> FinishedRun {
    let fx = RunFixture()
    let trip = Trip(id: RunFixture.id(200), name: "Finished", startDay: LocalDay(year: 2027, month: 1, day: 1), dayCount: 1, stops: stops,
                    startPlaceID: fx.home.id)
    func context(_ run: TripRun, _ now: Date) -> RunContext {
        RunContext(trip: trip, live: LiveSchedule.make(trip: trip, start: fx.home, windows: windows, plannedLegs: [:], progress: run.progress, now: now,
                                                       origin: nil, liveETAs: [:]), now: now, startCoordinate: fx.home.coordinate)
    }
    // At the first stop, "done here, leave now" starts the drive to the next; the run is then ended on the road.
    var run = TripRun.start(trip: trip, runID: RunFixture.id(900), at: first.id, now: RunFixture.h(9.5), alreadyThere: true)
    _ = run.handle(.user(.leaveNow), context: context(run, RunFixture.h(11.5)))
    let driving = run
    let endedAt = RunFixture.h(12)
    _ = run.handle(.user(.end), context: context(run, endedAt))
    return FinishedRun(trip: trip, windows: windows, home: fx.home, left: left, driving: driving, finished: run, endedAt: endedAt)
}

/// The snapshot the engine would build for `run`, in the world with no drive anywhere or the one with a big drive everywhere.
private func snapshot(_ f: FinishedRun, _ run: TripRun, now: Date, bigDrives: Bool) -> GoSnapshot {
    var legs: [LegKey: Leg] = [:]
    var live: [UUID: ETA] = [:]
    var offline: [UUID: ETA] = [:]
    var origin: Coordinate?
    var facts = GoETAFacts(fetchedAt: RunFixture.h(11.9))
    if bigDrives {
        let ordered = f.trip.stops   // every stop is on day 0, in trip order
        legs[LegKey(f.home.id, ordered[0].id)] = Leg(from: f.home.coordinate, to: ordered[0].place.coordinate, seconds: 41_000, meters: 900_000, isEstimate: false)
        for (a, b) in zip(ordered, ordered.dropFirst()) {
            legs[LegKey(a.id, b.id)] = Leg(from: a.place.coordinate, to: b.place.coordinate, seconds: 33_333, meters: 777_777, isEstimate: false)
        }
        live[f.left.id] = ETA(seconds: 27_000, arrival: now.addingTimeInterval(27_000), departing: now)
        offline[f.left.id] = ETA(seconds: 29_000, arrival: now.addingTimeInterval(29_000), departing: now)
        origin = RunFixture.offset(RunFixture.origin, east: 5_000)
        facts.meters = 123_456
    }
    let schedule = LiveSchedule.make(trip: f.trip, start: f.home, windows: f.windows, plannedLegs: legs, progress: run.progress, now: now, origin: origin,
                                     liveETAs: live, offlineETAs: offline)
    return GoSnapshotBuilder.build(GoSnapshotInput(now: now, trip: f.trip, run: run, live: schedule, windows: f.windows, eta: facts))
}

/// Every field of a finished snapshot, and what it may hold. Read from `GoSnapshotBuilder.build` top to bottom for `phase == .finished`.
private func expectNoDrive(_ f: FinishedRun, expectedArriveBy: Date?, sourceLocation: SourceLocation = #_sourceLocation) throws {
    let quiet = snapshot(f, f.finished, now: f.endedAt, bigDrives: false)
    let loud = snapshot(f, f.finished, now: f.endedAt, bigDrives: true)
    // 1. The whole value does not depend on any drive input: not one field.
    #expect(loud == quiet, "a finished snapshot changed when the drives changed", sourceLocation: sourceLocation)
    for s in [quiet, loud] {
        #expect(s.phase == .finished, sourceLocation: sourceLocation)
        // 2. The fields that are drives, or are worked out from one, are absent.
        #expect(s.leave == nil && s.drive == nil && s.alternative == nil && s.stay == nil, sourceLocation: sourceLocation)
        #expect(s.schedule == nil && s.current == nil && s.here == nil, sourceLocation: sourceLocation)
        #expect(!s.sources.contains("Apple Maps") && s.sourceDetails?.contains { $0.name == "Apple Maps" || $0.role.contains("Drive") } != true,
                sourceLocation: sourceLocation)
        #expect(!s.freshness.etaIsStale && s.freshness.nextRefreshAt == nil, sourceLocation: sourceLocation)
        // 3. `next` names the stop that was left, with the times that come from the stop's own settings and no others.
        let next = try #require(s.next, sourceLocation: sourceLocation)
        #expect(next.id == f.left.id && next.kind == f.left.kind, sourceLocation: sourceLocation)
        #expect(next.arriveBy == expectedArriveBy, sourceLocation: sourceLocation)
        #expect(next.setUpBy == expectedArriveBy, sourceLocation: sourceLocation)
        #expect(next.windowKind == nil && next.windowStart == nil && next.windowEnd == nil, sourceLocation: sourceLocation)
        // 4. The summary's times are the visits' own: arrival and leaving as recorded on the run, nothing planned.
        let summary = try #require(s.summary, sourceLocation: sourceLocation)
        for entry in summary.stops {
            let visit = f.finished.visits[entry.id]
            #expect(entry.arrivedAt == visit?.arrivedAt && entry.leftAt == visit?.leftAt, sourceLocation: sourceLocation)
        }
        #expect(summary.startedAt == f.finished.startedAt && summary.endedAt == f.finished.endedAt, sourceLocation: sourceLocation)
    }
    // 5. The worlds do differ where a drive is allowed: on the road, before the run ended.
    let roadQuiet = snapshot(f, f.driving, now: RunFixture.h(11.6), bigDrives: false)
    let roadLoud = snapshot(f, f.driving, now: RunFixture.h(11.6), bigDrives: true)
    let before = try #require(roadQuiet.drive, sourceLocation: sourceLocation)
    let after = try #require(roadLoud.drive, sourceLocation: sourceLocation)
    #expect(after.driveSeconds == 27_000 && before.driveSeconds != after.driveSeconds, sourceLocation: sourceLocation)
}

private func fixedInstant(day: Int, hour: Int, minute: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
}

@Test func aFinishedRunWithALodgingLeftKeepsNoDrive() throws {
    let s1 = Stop(id: RunFixture.id(1), place: RunFixture.place("S1", east: 20_000), dayIndex: 0, session: .goldenMorning)
    let hotel = Stop(id: RunFixture.id(3), place: RunFixture.place("Hotel", east: 41_000), dayIndex: 0, session: .goldenEvening, dwellMinutes: 60, kind: .lodging)
    let after = Stop(id: RunFixture.id(4), place: RunFixture.place("S3", east: 80_000), dayIndex: 0, session: .goldenEvening)
    let windows: SessionWindows = [s1.id: TimeSpan(start: RunFixture.h(10), end: RunFixture.h(11)), after.id: TimeSpan(start: RunFixture.h(30), end: RunFixture.h(31))]
    let f = finishedRun(stops: [s1, hotel, after], first: s1, left: hotel, windows: windows)
    // The lodging has no deadline of its own and follows a stop in its day: the schedule's chained time (previous stop's departure plus
    // the drive) is not part of a snapshot, so there is no `arriveBy`.
    try expectNoDrive(f, expectedArriveBy: nil)
}

@Test func aFinishedRunWithAWaypointLeftKeepsNoDrive() throws {
    let s1 = Stop(id: RunFixture.id(1), place: RunFixture.place("S1", east: 20_000), dayIndex: 0, session: .goldenMorning)
    let way = Stop(id: RunFixture.id(5), place: RunFixture.place("Way", east: 50_000), dayIndex: 0, session: .goldenMorning, dwellMinutes: 30, kind: .waypoint)
    let after = Stop(id: RunFixture.id(2), place: RunFixture.place("S2", east: 90_000), dayIndex: 0, session: .goldenEvening)
    let windows: SessionWindows = [s1.id: TimeSpan(start: RunFixture.h(10), end: RunFixture.h(11)), after.id: TimeSpan(start: RunFixture.h(17), end: RunFixture.h(18))]
    let f = finishedRun(stops: [s1, way, after], first: s1, left: way, windows: windows)
    try expectNoDrive(f, expectedArriveBy: nil)
}

/// The one time a lodging or waypoint's `next` may hold is the one the user typed: its fixed arrival, on the stop's own day and zone.
@Test func aFinishedRunKeepsAFixedArrivalTheUserTyped() throws {
    let s1 = Stop(id: RunFixture.id(1), place: RunFixture.place("S1", east: 20_000), dayIndex: 0, session: .goldenMorning)
    let hotel = Stop(id: RunFixture.id(3), place: RunFixture.place("Hotel", east: 41_000), dayIndex: 0, session: .goldenEvening, dwellMinutes: 60,
                     fixedArrival: LocalTime(hour: 20, minute: 30), kind: .lodging)
    let windows: SessionWindows = [s1.id: TimeSpan(start: RunFixture.h(10), end: RunFixture.h(11))]
    let f = finishedRun(stops: [s1, hotel], first: s1, left: hotel, windows: windows)
    try expectNoDrive(f, expectedArriveBy: fixedInstant(day: 1, hour: 20, minute: 30))
}
