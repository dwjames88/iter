import Foundation
import Testing
import IterAstro
import IterModel
import IterPlan
import IterSky
@testable import IterFeatures

// E7 and E17 on small trips: what each drive row says about its leave-by, the spare and the fit word, by the leg's rule.

private let denver = TimeZone(identifier: "America/Denver")!
private let day0 = LocalDay(year: 2026, month: 12, day: 10)

private func place(_ name: String, lat: Double, lon: Double, walk: Int? = 10) -> Place {
    Place(name: name, locality: "\(name), UT", coordinate: Coordinate(latitude: lat, longitude: lon), timeZoneIdentifier: "America/Denver",
          category: .landscape, walkInMinutes: walk, origin: .user)
}

private func stop(_ place: Place, day: Int, _ session: LightWindowKind, kind: StopKind = .light, dwell: Int = 0, fixed: LocalTime? = nil) -> Stop {
    Stop(place: place, dayIndex: day, session: session, dwellMinutes: dwell, fixedArrival: fixed, kind: kind)
}

private struct Planned {
    let trip: Trip
    let schedule: TripSchedule
    let rows: [BuildRow]
    let windows: SessionWindows

    init(_ stops: [Stop], days: Int = 2, timings: [Int: TransferTiming] = [:], start: Place? = nil,
         legSeconds: (Stop, Stop) -> TimeInterval) {
        trip = Trip(name: "t", startDay: day0, dayCount: days, stops: stops, transferTimings: timings, startPlaceID: start?.id)
        let engine = LightEngine(ephemeris: Astronomy())
        windows = Scheduler().sessionWindows(for: trip, engine: engine)
        var legs: [LegKey: Leg] = [:]
        for (a, b) in zip(stops, stops.dropFirst()) {
            legs[LegKey(a.id, b.id)] = Leg(from: a.place.coordinate, to: b.place.coordinate, seconds: legSeconds(a, b), meters: 40_000, isEstimate: false)
        }
        if let start, let first = stops.first {
            legs[LegKey(start.id, first.id)] = Leg(from: start.coordinate, to: first.place.coordinate, seconds: legSeconds(Stop(place: start, dayIndex: 0, session: .night), first),
                                                  meters: 40_000, isEstimate: false)
        }
        schedule = Scheduler().schedule(trip: trip, start: start, windows: windows, legs: legs)
        var lights: [UUID: DayLight] = [:]
        for s in stops { lights[s.id] = engine.dayLight(for: s.place, on: trip.day(s.dayIndex), inputs: nil, now: day0.start(in: denver)) }
        let layout = TripDayLayout.make(trip: trip, start: start, schedule: schedule, lights: lights, suggestions: [])
        rows = BuildRowFactory.rows(layout: layout, context: BuildRowContext(trip: trip, scores: [:], pairFor: [:], states: [:], basis: [:]))
    }

    func drive(into stop: Stop) -> BuildDrive { rows.compactMap(\.drive).first { $0.toStopID == stop.id }! }
    func header(day: Int) -> BuildDayHeader { rows.compactMap { if case .dayHeader(let h) = $0.kind { h } else { nil } }.first { $0.index == day }! }
}

private let mesa = place("Mesa Arch", lat: 38.3873, lon: -109.8695)
private let delicate = place("Delicate Arch", lat: 38.7436, lon: -109.4993, walk: 50)

@Suite("Build leave values") struct BuildLeaveValuesTests {
    /// A drive from a sunrise stop to a sunset stop the same day whose spare is exactly `spare` seconds, whatever the windows are.
    private func sameDay(spare: TimeInterval) -> (Planned, Stop, Stop) {
        let a = stop(mesa, day: 0, .goldenMorning), b = stop(delicate, day: 0, .goldenEvening)
        let engine = LightEngine(ephemeris: Astronomy())
        let windows = Scheduler().sessionWindows(for: Trip(name: "w", startDay: day0, dayCount: 1, stops: [a, b]), engine: engine)
        let free = windows[a.id]!.end
        let arriveBy = windows[b.id]!.start.addingTimeInterval(-TimeInterval(b.setUpBufferMinutes + 50) * 60)
        // leaveBy = arriveBy - s - (300 + 0.1 s) = free + spare  =>  s = (arriveBy - free - spare - 300) / 1.1
        let seconds = (arriveBy.timeIntervalSince(free) - spare - 300) / 1.1
        return (Planned([a, b], days: 1) { _, _ in seconds }, a, b)
    }

    @Test func tenMinutesOfSpareIsFitsAndOneSecondLessIsTight() {
        let (fits, _, b1) = sameDay(spare: 600)
        guard case .fits(let spare)? = fits.drive(into: b1).fit else { Issue.record("expected Fits"); return }
        #expect(abs(spare - 600) < 1e-6)
        let (tight, _, b2) = sameDay(spare: 599)
        guard case .tight(let tightSpare)? = tight.drive(into: b2).fit else { Issue.record("expected Tight"); return }
        #expect(abs(tightSpare - 599) < 1e-6)
        let (zero, _, b3) = sameDay(spare: 0)
        guard case .tight? = zero.drive(into: b3).fit else { Issue.record("a spare of 0 is Tight, not Does not fit"); return }
        #expect(zero.drive(into: b3).issue == nil)
    }

    @Test func aLegThatFreesYouInsideTheMarginDoesNotFit() {
        let (p, _, b) = sameDay(spare: -90)
        let d = p.drive(into: b)
        guard case .doesNotFit(let short)? = d.fit else { Issue.record("expected Does not fit, got \(String(describing: d.fit))"); return }
        #expect(abs(short - 90) < 1e-6)
        #expect(d.issue == .driveDoesNotFit(shortBySeconds: short))
        #expect(d.spareSeconds.map { abs($0 + 90) < 1e-6 } == true)
        #expect(d.rule == .deadline)
    }

    @Test func theDriveRowCarriesTheArithmetic() {
        let (p, _, b) = sameDay(spare: 3 * 3600)
        let d = p.drive(into: b)
        let seconds = d.seconds!
        #expect(d.marginSeconds == LiveSchedule.safetyMargin(forDriveSeconds: seconds))
        #expect(d.arrive == d.leaveBy!.addingTimeInterval(seconds))
        #expect(abs(d.parkBy!.timeIntervalSince(d.arrive!) - d.marginSeconds) < 1e-6)
        // The window start, minus set up 20 min, minus walk in 50 min, is the park-by.
        let stopRow = p.rows.compactMap { if case .stop(let s) = $0.kind { s } else { nil } }.first { $0.id == b.id }!
        #expect(stopRow.parkAt == d.parkBy)
        #expect(stopRow.setUpBy == stopRow.windowStart!.addingTimeInterval(-20 * 60))
        #expect(stopRow.parkAt == stopRow.setUpBy!.addingTimeInterval(-50 * 60))
    }

    @Test func anEveningBeforeDriveHasNoSpareAndNoFitWordUnlessItDoesNotFit() {
        let a = stop(mesa, day: 0, .goldenEvening), b = stop(delicate, day: 1, .goldenMorning)
        let ok = Planned([a, b], timings: [1: .eveningBefore]) { _, _ in 3 * 3600 }
        let d = ok.drive(into: b)
        #expect(d.rule == .eveningBefore && d.transferTiming == .eveningBefore)
        #expect(d.spareSeconds == nil && d.shownSpareMinutes == nil && d.fit == nil && d.issue == nil)
        // It leaves when the previous stop frees you and arrives about that plus the drive.
        let free = ok.schedule.schedule(for: a.id)!.departAt!
        #expect(d.leaveBy == free && d.arrive == free.addingTimeInterval(3 * 3600))
        // Its driving is the evening before's: Day 1's transfer is driven on day 0.
        #expect(ok.header(day: 0).drivingShownMinutes == 180)
        #expect(ok.header(day: 1).drivingShownMinutes == 0)
        let transfer = ok.rows.compactMap { if case .transfer(let t) = $0.kind { t } else { nil } }.first!
        #expect(transfer.timing == .eveningBefore && transfer.effectiveTiming == .eveningBefore)
        #expect(transfer.overnight?.place == "Delicate Arch, UT")                           // you sleep near the destination
        // A drive that would end inside the margin of the next morning's park-by does not fit; the margin counts.
        let engine = LightEngine(ephemeris: Astronomy())
        let w = Scheduler().sessionWindows(for: ok.trip, engine: engine)
        let spareToArrive = w[b.id]!.start.addingTimeInterval(-70 * 60).timeIntervalSince(free)   // park-by, set up 20 + walk 50
        let seconds = (spareToArrive - 300) / 1.1 + 30                                            // ends 33 s inside the margin
        let late = Planned([a, b], timings: [1: .eveningBefore]) { _, _ in seconds }.drive(into: b)
        guard case .doesNotFit(let short)? = late.fit else { Issue.record("expected Does not fit, got \(String(describing: late.fit))"); return }
        #expect(abs(short - 33) < 1e-6)
        #expect(late.spareSeconds == nil && late.rule == .eveningBefore)
    }

    @Test func aFlexibleStopHasNoSpareNoFitWordAndAnApproximateArrival() {
        let a = stop(mesa, day: 0, .goldenMorning)
        let fuel = stop(place("Fuel", lat: 38.5, lon: -109.7, walk: nil), day: 0, .goldenMorning, kind: .waypoint, dwell: 20)
        let b = stop(delicate, day: 0, .goldenEvening)
        let p = Planned([a, fuel, b], days: 1) { _, _ in 30 * 60 }
        let d = p.drive(into: fuel)
        #expect(d.rule == .flexible && d.spareSeconds == nil && d.fit == nil && d.marginSeconds == 0)
        let row = p.rows.compactMap { if case .stop(let s) = $0.kind { s } else { nil } }.first { $0.id == fuel.id }!
        #expect(row.arriveAbout == d.leaveBy!.addingTimeInterval(30 * 60))
        #expect(row.arriveAbout == d.arrive)
        // The next light stop is compared with when the fuel stop frees you: a real spare.
        let next = p.drive(into: b)
        #expect(next.rule == .deadline && next.spareSeconds != nil && next.freeAt == p.schedule.schedule(for: fuel.id)!.departAt)
    }

    @Test func aLeaveAfterANightInALodgingHasNoSpare() {
        let a = stop(mesa, day: 0, .goldenEvening)
        let hotel = stop(place("Hotel", lat: 38.57, lon: -109.55, walk: nil), day: 0, .goldenEvening, kind: .lodging)
        let b = stop(delicate, day: 1, .goldenMorning)
        let p = Planned([a, hotel, b], timings: [1: .eveningBefore]) { _, _ in 40 * 60 }
        let d = p.drive(into: b)
        #expect(d.rule == .afterOvernight && d.spareSeconds == nil && d.fit == nil && d.transferTiming == .morning)
        let transfer = p.rows.compactMap { if case .transfer(let t) = $0.kind { t } else { nil } }.first!
        #expect(transfer.timing == .eveningBefore && transfer.effectiveTiming == .morning)
        #expect(transfer.overnight?.place == "Hotel, UT")                                       // you slept at the lodging
        // Each day owns its own 40 min: the evening setting did not move the morning drive to day 0.
        #expect(p.header(day: 0).drivingShownMinutes == 40)                                     // a to the hotel
        #expect(p.header(day: 1).drivingShownMinutes == 40)                                     // the hotel to b, driven in the morning
    }

    @Test func theFirstStopFromAStartPlaceHasNothingToCompareItWithAndWithoutOneNoDrive() {
        let home = place("Home", lat: 38.5, lon: -109.5)
        let a = stop(mesa, day: 0, .goldenMorning)
        let withStart = Planned([a], days: 1, start: home) { _, _ in 45 * 60 }
        let d = withStart.drive(into: a)
        #expect(d.fromStart && d.rule == .afterOvernight && d.spareSeconds == nil && d.fit == nil)
        #expect(d.marginSeconds == LiveSchedule.safetyMargin(forDriveSeconds: 45 * 60))
        let without = Planned([a], days: 1) { _, _ in 45 * 60 }
        #expect(without.rows.compactMap(\.drive).isEmpty)
    }

    @Test func aDurationShownIsTheDifferenceOfTheTimesShown() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000 + 8 * 60 + 35)       // 06:08:35 + whole minutes: seconds .35
        let drive = BuildDrive(toStopID: UUID(), fromName: "a", fromLocality: "", fromStart: false, state: .ready, seconds: 2302.1, meters: nil,
                               isEstimate: true, basis: .estimate, leaveBy: t0, leaveZone: denver, issue: nil, note: "", transferTiming: nil,
                               arrive: t0.addingTimeInterval(2302.1), marginSeconds: 530.2, parkBy: t0.addingTimeInterval(2302.1 + 530.2),
                               spareSeconds: nil, rule: .afterOvernight)
        // 38 min 22 s and 8 min 50 s of engine time read as 38 and 9 on the clock (6:08 to 6:46, 6:46 to 6:55).
        let leaveMinute = BuildClock.minute(t0)
        #expect(drive.shownMinutes == BuildClock.minute(t0.addingTimeInterval(2302.1)) - leaveMinute)
        #expect(drive.shownMarginMinutes == BuildClock.minute(t0.addingTimeInterval(2832.3)) - BuildClock.minute(t0.addingTimeInterval(2302.1)))
        // With no clock times the duration stands alone, rounded.
        var bare = drive
        bare.leaveBy = nil
        bare.arrive = nil
        #expect(bare.shownMinutes == 38)
    }

    @Test func anEmptyDayHasNoMoonAndNoLightEvents() {
        let a = stop(mesa, day: 0, .goldenMorning)
        let p = Planned([a], days: 2) { _, _ in 0 }
        let empty = p.header(day: 1)
        #expect(empty.moonIllumination == nil && empty.moonPhaseName == nil)
        #expect(empty.light == DayLightSpans())
        #expect(p.header(day: 0).moonIllumination != nil)
    }

    @Test func aDayWithOnlyAWaypointHasNoLightStopSoNoLightEvents() {
        let fuel = stop(place("Fuel", lat: 38.5, lon: -109.7, walk: nil), day: 0, .goldenMorning, kind: .waypoint, dwell: 10)
        let p = Planned([fuel], days: 1) { _, _ in 0 }
        #expect(p.header(day: 0).light == DayLightSpans())
        #expect(p.header(day: 0).moonIllumination != nil)
    }
}
