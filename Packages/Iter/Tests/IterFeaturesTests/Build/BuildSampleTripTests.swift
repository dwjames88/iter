import Foundation
import Testing
import IterAstro
import IterModel
import IterPlan
import IterSky
import IterStore
@testable import IterFeatures

// The sample trip ("Canyon Country") at the fixed clock of the wireframes (Mon 7 Dec 2026, 6:20 PM in Moab), run through the real
// scheduler, light engine and row factory: every time and figure of wireframes/SAMPLE-DATA.md section 4, from the engine, with the
// arithmetic. Estimated legs, as sample mode routes them.

private let denver = TimeZone(identifier: "America/Denver")!
private let phoenix = TimeZone(identifier: "America/Phoenix")!
/// Mon 7 Dec 2026, 6:20 PM in Moab.
private let sampleNow = ISO8601DateFormatter().date(from: "2026-12-08T01:20:00Z")!

/// The engine's instant cut to the minute, 24-hour, in `zone` (7:25:47 shows as 07:25).
private func hm(_ date: Date?, _ zone: TimeZone = denver) -> String {
    guard let date else { return "nil" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = zone
    f.dateFormat = "HH:mm"
    return f.string(from: date)
}

@MainActor
private struct SampleTrip {
    var fixedNow: Date { sampleNow }
    let trip: Trip
    let ordered: [Stop]
    let legs: [LegKey: Leg]
    let windows: SessionWindows
    let schedule: TripSchedule
    let engine = LightEngine(ephemeris: Astronomy())
    let layout: TripDayLayout
    let rows: [BuildRow]

    init() throws {
        var options = LaunchOptions()
        options.fixedLocation = Coordinate(latitude: 38.5733, longitude: -109.5498)
        options.seedTrip = true
        let container = try AppContainer.sample(options: options, now: { sampleNow }, seed: true)
        trip = try #require(container.library.trips.values().first { $0.name == SampleLibrary.tripName })
        ordered = trip.stops.enumerated().sorted { a, b in
            a.element.dayIndex != b.element.dayIndex ? a.element.dayIndex < b.element.dayIndex : a.offset < b.offset
        }.map(\.element)
        var legs: [LegKey: Leg] = [:]
        for (a, b) in zip(ordered, ordered.dropFirst()) { legs[LegKey(a.id, b.id)] = Leg.estimate(from: a.place.coordinate, to: b.place.coordinate) }
        self.legs = legs
        windows = Scheduler().sessionWindows(for: trip, engine: engine)
        schedule = Scheduler().schedule(trip: trip, start: nil, windows: windows, legs: legs)
        var lights: [UUID: DayLight] = [:]
        for stop in ordered {
            lights[stop.id] = engine.dayLight(for: stop.place, on: trip.day(stop.dayIndex), inputs: nil, now: sampleNow)
        }
        layout = TripDayLayout.make(trip: trip, start: nil, schedule: schedule, lights: lights, suggestions: [])
        rows = BuildRowFactory.rows(layout: layout, context: BuildRowContext(trip: trip, scores: [:], pairFor: [:], states: [:], basis: [:]))
    }

    func stop(_ name: String) -> Stop { ordered.first { $0.place.name == name }! }
    func plan(_ name: String) -> StopSchedule { schedule.schedule(for: stop(name).id)! }
    func drive(into name: String) -> BuildDrive { rows.compactMap(\.drive).first { $0.toStopID == stop(name).id }! }
    func stopRow(_ name: String) -> BuildStop {
        rows.compactMap { if case .stop(let s) = $0.kind { s } else { nil } }.first { $0.name == name }!
    }
    func header(day: Int) -> BuildDayHeader {
        rows.compactMap { if case .dayHeader(let h) = $0.kind { h } else { nil } }.first { $0.index == day }!
    }
}

@MainActor
@Suite("Sample trip, planned") struct BuildSampleTripTests {
    @Test func theEightLegsAreSampleDataSectionFour() throws {
        let t = try SampleTrip()
        // (to, zone of the clock, leave by, park at leave-by, park by, minutes shown, margin shown, rule)
        let table: [(String, TimeZone, String, String, String, Int, Int, LeaveRule)] = [
            ("Lodging in Page", phoenix, "20:47", "20:54", "21:00", 7, 6, .deadline),
            ("Monument Valley", denver, "04:30", "06:43", "07:02", 133, 19, .afterOvernight),
            ("Dead Horse Point", denver, "12:22", "15:30", "15:54", 188, 24, .deadline),
            ("Lodging in Moab", denver, "21:00", "21:22", "21:30", 22, 8, .deadline),
            ("Mesa Arch", denver, "06:08", "06:46", "06:55", 38, 9, .afterOvernight),
            ("Delicate Arch", denver, "13:57", "14:54", "15:04", 57, 10, .deadline),
            ("Fuel in Hanksville", denver, "12:44", "14:50", "15:08", 126, 18, .flexible),
            ("Goblin Valley", denver, "15:28", "15:52", "16:00", 24, 8, .afterOvernight),
        ]
        var shown = 0
        for (name, zone, leave, park, parkBy, minutes, marginShown, rule) in table {
            let d = t.drive(into: name)
            #expect(hm(d.leaveBy, zone) == leave, "\(name) leave")
            #expect(hm(d.arrive, zone) == park, "\(name) park")
            #expect(hm(d.parkBy, zone) == parkBy, "\(name) park by")
            #expect(d.shownMinutes == minutes, "\(name) minutes")
            #expect(d.shownMarginMinutes == marginShown, "\(name) margin")
            #expect(d.rule == rule, "\(name) rule")
            shown += d.shownMinutes ?? 0
        }
        #expect(shown == 595)                                              // 7 + 133 + 188 + 22 + 38 + 57 + 126 + 24
    }

    @Test func everyLegWithADeadlineIsLeaveByPlusDrivePlusMarginEqualsParkBy() throws {
        let t = try SampleTrip()
        var checked = 0
        for stop in t.ordered {
            let sc = t.schedule.schedule(for: stop.id)!
            guard let leg = sc.legFromPrevious, let leaveBy = sc.leaveBy, let arriveBy = sc.arriveBy, sc.leaveRule != .eveningBefore else { continue }
            #expect(abs(leaveBy.addingTimeInterval(leg.seconds + sc.safetyMargin).timeIntervalSince(arriveBy)) < 1e-6, "\(stop.place.name)")
            #expect(abs(sc.safetyMargin - (300 + 0.1 * leg.seconds)) < 1e-9)
            #expect(sc.safetyMargin == LiveSchedule.safetyMargin(forDriveSeconds: leg.seconds))
            checked += 1
        }
        #expect(checked == 8)
    }

    @Test func thursdayReadsAsWireframeSix() throws {
        let t = try SampleTrip()
        let mesa = t.plan("Mesa Arch"), delicate = t.plan("Delicate Arch")
        // Leave 6:08 (latest time to leave), 38 min, park 6:46, 9 min margin, walk in 10 min at 6:55, set up 20 min at 7:05, 7:25 (82).
        #expect(hm(mesa.leaveBy) == "06:08" && hm(mesa.arriveBy) == "06:55" && hm(mesa.setUpBy) == "07:05" && hm(mesa.window?.start) == "07:25")
        #expect(abs(mesa.safetyMargin - 530.2) < 0.1 && abs(mesa.legFromPrevious!.seconds - 2302.1) < 0.1)
        #expect(mesa.leaveRule == .afterOvernight && mesa.spareSeconds == nil)
        #expect(t.drive(into: "Mesa Arch").fit == nil)                    // no fit word after a night in the lodging
        // Free at 8:07, spare 5 h 50 min, leave 1:57 PM Fits, 57 min, park 2:54, 10 min margin, 3:04 (walk in 50), 3:54, 4:14.
        #expect(hm(mesa.departAt) == "08:07")
        #expect(hm(delicate.leaveBy) == "13:57" && hm(delicate.arriveBy) == "15:04" && hm(delicate.setUpBy) == "15:54")
        #expect(hm(delicate.window?.start) == "16:14" && hm(delicate.window?.end) == "16:56")
        #expect(abs(delicate.safetyMargin - 639.6) < 0.1 && abs(delicate.legFromPrevious!.seconds - 3396.3) < 0.1)
        #expect(abs(delicate.spareSeconds! - 21_021.8) < 0.5)
        let d = t.drive(into: "Delicate Arch")
        #expect(d.shownSpareMinutes == 350 && hm(d.freeAt) == "08:07")     // 5 h 50 min, from 8:07 AM to 1:57 PM
        guard case .fits? = d.fit else { Issue.record("expected Fits, got \(String(describing: d.fit))"); return }
        #expect(d.issue == nil)
    }

    @Test func thereIsNoTightLegAndTheLegsWithNoDeadlineCheckSayNothing() throws {
        let t = try SampleTrip()
        for d in t.rows.compactMap(\.drive) {
            if case .tight? = d.fit { Issue.record("a Tight leg into \(d.toStopID)") }
            if case .doesNotFit? = d.fit { Issue.record("a leg that does not fit into \(d.toStopID)") }
            if d.rule != .deadline { #expect(d.fit == nil && d.spareSeconds == nil && d.shownSpareMinutes == nil) }
        }
        #expect(t.drive(into: "Fuel in Hanksville").rule == .flexible)
        #expect(t.schedule.issueCount == 0)
    }

    @Test func fridaysFuelStopIsDrivenOnFridayNotThursdayEvening() throws {
        let t = try SampleTrip()
        let fuel = t.plan("Fuel in Hanksville"), delicate = t.plan("Delicate Arch")
        // Today's engine chains it from Delicate Arch's 4:56 PM on Thursday ("arrive 19:02"); E8 times it from Friday's Goblin Valley.
        #expect(fuel.leaveBy! > delicate.departAt!.addingTimeInterval(12 * 3600))
        #expect(hm(fuel.leaveBy) == "12:44" && hm(t.stopRow("Fuel in Hanksville").arriveAbout) == "14:50")
        #expect(fuel.transferTiming == .morning)
        let goblin = t.plan("Goblin Valley")
        #expect(hm(goblin.leaveBy) == "15:28")
        // The fuel stop is left by Goblin Valley's leave-by: arrive-by + the 20 min stop.
        #expect(abs(fuel.arriveBy!.addingTimeInterval(20 * 60).timeIntervalSince(goblin.leaveBy!)) < 1e-6)
        // Thursday's driving is the two legs, not three.
        #expect(t.header(day: 2).drivingShownMinutes == 95)                // 1 h 35 min
        #expect(t.header(day: 3).drivingShownMinutes == 150)               // 126 + 24
    }

    @Test func theTransferIntoThursdayReportsTheMorningRuleTheSchedulerUsed() throws {
        let t = try SampleTrip()
        // The trip asks for an evening-before transfer into day 3 (Thursday), but Wednesday ends at a lodging you sleep in.
        #expect(t.trip.transferTiming(intoDay: 2) == .eveningBefore)
        let transfer = try #require(t.rows.compactMap { if case .transfer(let x) = $0.kind, x.day == 2 { x } else { nil } }.first)
        #expect(transfer.timing == .eveningBefore)                         // what the picker shows
        #expect(transfer.effectiveTiming == .morning)                      // what the sentence is built from
        #expect(transfer.drive?.transferTiming == .morning)
        #expect(t.plan("Mesa Arch").transferTiming == .morning)
        // "Leave by 6:08 AM · Thu, Dec 10": on the day of the shoot.
        let leave = try #require(transfer.drive?.leaveBy)
        #expect(LocalDay(leave, in: denver) == LocalDay(year: 2026, month: 12, day: 10))
    }

    @Test func daysDrivingCountsEveryLegDrivenThatDayUnderTheRuleUsed() throws {
        let t = try SampleTrip()
        #expect((0...3).map { t.header(day: $0).drivingShownMinutes } == [7, 133 + 188 + 22, 38 + 57, 126 + 24])
        let wednesday = t.header(day: 1)
        // Wednesday does not own the 38 min Moab to Mesa Arch drive, although the trip's setting is evening before.
        #expect(abs(wednesday.engineDrivingSeconds - (7994.0 + 11294.1 + 1345.7)) < 0.5)
        #expect(abs(t.header(day: 2).engineDrivingSeconds - (2302.1 + 3396.3)) < 0.5)
        #expect(wednesday.drivingSeconds == (133 + 188 + 22) * 60 && t.header(day: 2).drivingSeconds == 95 * 60)
        // The trip: the rows add up to what the header shows. The engine's own sum is two minutes more.
        #expect(BuildRow.drivingShownMinutes(of: t.rows) == 595)           // 9 h 55 min
        let engineSeconds = t.schedule.stops.reduce(0.0) { $0 + ($1.legFromPrevious?.seconds ?? 0) }
        // SAMPLE-DATA says 35,807 s: that is the eight legs cut to whole seconds one by one (418 + 7,994 + 11,294 + 1,345 + 2,302 +
        // 3,396 + 7,573 + 1,485). The engine's sum is 35,809.8 s; both are 597 min, 9 h 57 min.
        #expect(t.schedule.stops.compactMap(\.legFromPrevious).map { Int($0.seconds) }.reduce(0, +) == 35_807)
        #expect(abs(engineSeconds - 35_809.8) < 0.5)
        #expect(Int((engineSeconds / 60).rounded()) == 597)                // 9 h 57 min
        #expect((0...3).map { t.header(day: $0).drivingShownMinutes }.reduce(0, +) == 595)
    }

    @Test func thursdaysLightBarTakesItsMorningFromTheFirstLightStopAndItsEveningFromTheLast() throws {
        let t = try SampleTrip()
        let light = t.header(day: 2).light
        let morning = try #require(light.morning), evening = try #require(light.evening)
        #expect(morning.stopID == t.stop("Mesa Arch").id && evening.stopID == t.stop("Delicate Arch").id)
        #expect([hm(morning.civilDawn), hm(morning.sunrise), hm(morning.sixDegreesUp)] == ["06:56", "07:25", "08:07"])
        #expect([hm(evening.sixDegreesDown), hm(evening.sunset), hm(evening.civilDusk)] == ["16:14", "16:56", "17:26"])
        // The sunrise label is the Mesa Arch stop row's window start; the sunset label is Delicate Arch's window end.
        #expect(morning.sunrise == t.stopRow("Mesa Arch").windowStart)
        #expect(evening.sunset == t.stopRow("Delicate Arch").windowEnd)
        // And they are the engine's sun events at those stops, to the second.
        let mesaSun = t.engine.dayLight(for: t.stop("Mesa Arch").place, on: t.trip.day(2), inputs: nil, now: t.fixedNow).sun
        let delicateSun = t.engine.dayLight(for: t.stop("Delicate Arch").place, on: t.trip.day(2), inputs: nil, now: t.fixedNow).sun
        #expect(morning.civilDawn == mesaSun.civilDawn && morning.sunrise == mesaSun.sunrise && morning.sixDegreesUp == mesaSun.goldenMorningEnd)
        #expect(evening.sixDegreesDown == delicateSun.goldenEveningStart && evening.sunset == delicateSun.sunset && evening.civilDusk == delicateSun.civilDusk)
    }

    @Test func theDaysMoonIsTheLightEnginesForTheDay() throws {
        let t = try SampleTrip()
        #expect(Int((t.header(day: 2).moonIllumination! * 100).rounded()) == 4)      // "Moon 4%" on Thursday
        for day in 0...3 {
            let first = t.ordered.first { $0.dayIndex == day }!
            let phase = t.engine.dayLight(for: first.place, on: t.trip.day(day), inputs: nil, now: t.fixedNow).moonPhase
            let header = t.header(day: day)
            #expect(header.moonIllumination == phase.illumination && header.moonPhaseName == phase.name, "day \(day)")
        }
        #expect([0, 1, 2, 3].map { Int((t.header(day: $0).moonIllumination! * 100).rounded()) } == [0, 1, 4, 8])
    }

    @Test func eachStopRowCarriesItsWindowAndSetUp() throws {
        let t = try SampleTrip()
        let mesa = t.stopRow("Mesa Arch")
        #expect([hm(mesa.windowStart), hm(mesa.windowEnd), hm(mesa.setUpBy), hm(mesa.parkAt)] == ["07:25", "08:07", "07:05", "06:55"])
        let lodging = t.stopRow("Lodging in Moab")
        #expect(lodging.windowStart == nil && lodging.windowEnd == nil && lodging.setUpBy == nil && lodging.arriveAbout == nil)
    }

    @Test func goAndThePlanLeaveForTheSameLegAtTheSameInstant() throws {
        let t = try SampleTrip()
        // Everything before Mesa Arch is done: Go's next stop is Mesa Arch, then Delicate Arch, on the planned legs.
        let done = Set(t.ordered.prefix { $0.place.name != "Mesa Arch" }.map(\.id))
        let live = LiveSchedule.make(trip: t.trip, start: nil, windows: t.windows, plannedLegs: t.legs,
                                     progress: TripProgress(visited: done), now: t.fixedNow.addingTimeInterval(2 * 86_400),
                                     origin: nil, liveETAs: [:])
        #expect(live.next?.stopID == t.stop("Mesa Arch").id)
        #expect(live.next?.leaveBy == t.plan("Mesa Arch").leaveBy)
        #expect(live.next?.safetyMargin == t.plan("Mesa Arch").safetyMargin)
        let delicate = try #require(live.remaining.first)
        #expect(delicate.stopID == t.stop("Delicate Arch").id)
        #expect(delicate.leaveBy == t.plan("Delicate Arch").leaveBy)
        #expect(hm(delicate.leaveBy) == "13:57")
    }

    @Test func theHeadersDrivingIsTheSumOfTheDurationsShownNotTheEnginesSum() throws {
        // The model the app builds for the sample trip, at the wireframes' clock, before any route is fetched (every leg estimated).
        var options = LaunchOptions()
        options.fixedLocation = Coordinate(latitude: 38.5733, longitude: -109.5498)
        options.seedTrip = true
        let container = try AppContainer.sample(options: options, now: { sampleNow }, seed: true)
        let trip = try #require(container.library.trips.values().first { $0.name == SampleLibrary.tripName })
        let model = container.makeBuildModel(tripID: trip.id)
        defer { model.close() }
        let header = try #require(model.header)
        let days = model.rows.compactMap { if case .dayHeader(let h) = $0.kind { h } else { nil } }
        // 9 h 55 min is what the drive rows add up to: 7 + 133 + 188 + 22 + 38 + 57 + 126 + 24.
        #expect(header.drivingShownMinutes == 595 && header.drivingSeconds == 595 * 60)
        #expect(header.drivingShownMinutes == BuildRow.drivingShownMinutes(of: model.rows))
        #expect(header.drivingShownMinutes == days.reduce(0) { $0 + $1.drivingShownMinutes })
        #expect(days.map(\.drivingShownMinutes) == [7, 343, 95, 150])
        // The engine's own sum is still there, under a name that says so: 35,809.8 s is 9 h 57 min.
        #expect(abs(header.engineDrivingSeconds - 35_809.8) < 0.5)
        #expect(Int((header.engineDrivingSeconds / 60).rounded()) == 597)
        #expect(abs(header.engineDrivingSeconds - days.reduce(0) { $0 + $1.engineDrivingSeconds }) < 1e-6)
        let driveSeconds = model.rows.compactMap(\.drive).reduce(0.0) { $0 + ($1.seconds ?? 0) }
        #expect(abs(header.engineDrivingSeconds - driveSeconds) < 1e-6)
    }
}
