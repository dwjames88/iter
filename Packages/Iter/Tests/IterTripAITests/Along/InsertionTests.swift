import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
@testable import IterTripAI

// Where an add goes and what it does. Expected instants from a Python chain of the Montana Sunday (and SchedulerDayStartTests'
// Spokane at epoch 1,812,914,280 s, here ten seconds later because Libby to Sandpoint is 121 min 10 s).

private let enUS = Locale(identifier: "en_US")

private func isForecast(_ effect: InsertionEffect) -> Bool {
    if case .forecast = effect.outcome { return true }
    return false
}

private func facts(_ name: String, _ at: Coordinate, on line: RouteLine) throws -> AlongFacts {
    try #require(AlongFacts.make(candidate(name, at), route: line))
}

@Suite struct AlongInsertionPoint {
    /// A place nearest Libby to Sandpoint goes on Sandpoint's day, immediately before Sandpoint (Sunday's stops
    /// are Libby, Sandpoint, Spokane, so index 1).
    @Test func aPlaceOnLibbyToSandpointGoesBeforeSandpoint() throws {
        let m = Montana()
        let line = m.line()
        let cafe = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: 3_000)
        let point = try #require(Insertion.point(for: try facts("Cafe", cafe, on: line), trip: m.trip))
        #expect(point.dayIndex == 1 && point.index == 1 && point.legKey == LegKey(m.libby.id, m.sandpoint.id))
        #expect(point.fromName == "Libby" && point.toName == "Sandpoint" && point.crossTrackMeters == 3_000)
    }

    /// The first drive, from the start place, goes before the first stop: day 0, index 0.
    @Test func aPlaceOnTheFirstDriveGoesFirst() throws {
        let m = Montana()
        let line = m.line()
        let early = offset(from: m.greatFalls.coordinate, to: m.loganPass.place.coordinate, fraction: 0.25, meters: 2_000)
        let point = try #require(Insertion.point(for: try facts("Early", early, on: line), trip: m.trip))
        #expect(point.dayIndex == 0 && point.index == 0 && point.fromName == "Great Falls" && point.legKey.from == m.greatFalls.id)
    }
}

@Suite struct AlongInsertionEffect {
    /// Food, 45 min, 3 km off the middle of Montana's Libby drive (7,260 s), offline. The forecast's two drives are the house's split
    /// where the place leaves the road (`Leg.estimates(splitting:at:)`): 3,630 + 210 s each, so Sunday ends exactly the row's 7 min plus
    /// the 45 min there later, 3,120 s (Spokane 12:18:00 PM PDT becomes 1:10:00 PM PDT), and the timeline's driving goes 303 → 310 min
    /// (worked in Python).
    @Test func aForecastMovesTheDayByTheSplitAndTheDwell() throws {
        let m = Montana()
        let cafe = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: 3_000)
        let f = try facts("Cafe", cafe, on: m.line())
        let point = try #require(Insertion.point(for: f, trip: m.trip))
        let effect = try #require(Insertion.effect(trip: m.trip, start: m.greatFalls, windows: [:], legs: m.legs, days: m.settings(),
                                                   place: place("Cafe", cafe), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas, dwellMinutes: 45, at: point))
        #expect(effect.dayIndex == 1 && effect.outcome.figures.detour.shownMinutes == 7 && effect.outcome.figures.dwellMinutes == 45 && isForecast(effect))
        let before = try #require(effect.outcome.figures.dayEndBefore), after = try #require(effect.outcome.figures.dayEndAfter)
        #expect(before == epoch(1_812_914_280))
        #expect(abs(after.timeIntervalSince(before) - 3_120) < 0.001)
        // The forecast calls the split and nothing else: the day moves by exactly its two drives and the dwell, less A→B.
        let whole = try #require(m.legs[LegKey(m.libby.id, m.sandpoint.id)])
        let split = Leg.estimates(splitting: whole, at: cafe)
        #expect(abs(after.timeIntervalSince(before) - (split.first.seconds + 2_700 + split.second.seconds - whole.seconds)) < 1e-6)
        // This core's own arithmetic, kept only as the oracle: f of the drive plus 30 s per minute the row shows, each way.
        #expect(abs(split.first.seconds - (whole.seconds * 0.5 + 30 * Double(f.estimate.minutes))) < 1e-6)
        #expect(split.first.seconds + split.second.seconds - whole.seconds == 60 * Double(f.estimate.minutes))
        #expect(effect.outcome.figures.dayEndZone?.identifier == "America/Los_Angeles")
        #expect(effect.outcome.figures.driving == .init(dayIndex: 1, minutesBefore: 303, minutesAfter: 310) && effect.outcome.figures.eveningBeforeDriving == nil)
        #expect(effect.outcome.figures.flagsAdded.isEmpty && !effect.outcome.figures.nextDayMoved)
        #expect(effect.addedStop.dayIndex == 1 && effect.addedStop.dwellMinutes == 45 && effect.addedStop.kind == .waypoint)
        // An add that creates no conflict says so, and Sunday still leaves Libby at its 8:00 AM start (MDT).
        #expect(effect.outcome.figures.conflictsAdded.isEmpty)
        #expect(effect.outcome.figures.dayStartBefore == epoch(1_812_895_200) && effect.outcome.figures.dayStartAfter == epoch(1_812_895_200))
    }

    /// With both routes back, the copy drives them: 3,000 s and 4,500 s for 7,260 s, so the day moves 240 s plus the 45 min there.
    @Test func routedDrivesAreUsedAsTheyCame() throws {
        let m = Montana()
        let cafe = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: 3_000)
        let point = try #require(Insertion.point(for: try facts("Cafe", cafe, on: m.line()), trip: m.trip))
        let routes = (toCandidate: Route(seconds: 3_000, meters: 60_000), fromCandidate: Route(seconds: 4_500, meters: 70_000))
        let effect = try #require(Insertion.effect(trip: m.trip, start: m.greatFalls, windows: [:], legs: m.legs, days: m.settings(),
                                                   place: place("Cafe", cafe), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas, dwellMinutes: 45, at: point,
                                                   newLegs: routes))
        #expect(!isForecast(effect) && effect.outcome.figures.detour.shownMinutes == 4)
        #expect(effect.outcome.figures.dayEndAfter == epoch(1_812_917_220))
    }

    /// The flags the copy raises that the trip does not: with a limit of 305 min and arrivals by 1:00 PM, Sunday's 303 min and 12:18 PM
    /// pass, its forecast 310 min and 1:10 PM do not. Saturday's own flag (314 min) is not "added".
    @Test func theFlagsTheAddRaisesAreNamed() throws {
        let m = Montana()
        let cafe = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: 3_000)
        let f = try facts("Cafe", cafe, on: m.line())
        let point = try #require(Insertion.point(for: f, trip: m.trip))
        let days = m.settings(limit: 305, latest: LocalTime(hour: 13, minute: 0))
        let effect = try #require(Insertion.effect(trip: m.trip, start: m.greatFalls, windows: [:], legs: m.legs, days: days,
                                                   place: place("Cafe", cafe), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas, dwellMinutes: 45, at: point))
        #expect(effect.outcome.figures.flagsAdded == [.overDrivingLimit, .pastLatestArrival])
    }

    /// The role is the chip's whatever the vehicle. The confirmation's notes end with "Does not count as a refill for this trip's
    /// vehicle", shown and spoken alike, exactly where the stop does not refill the trip's vehicle, and that needs a vehicle: with no
    /// vehicle neither a Fuel nor a Charge stop has the line, as in a stop's road section. The table is written out by hand, one row
    /// per chip and vehicle, not worked from the rule it tests. A stop that refills changes the fuel stretches; one that does not, and
    /// any stop on a trip with no vehicle, changes none.
    @Test func theRefillLineNeedsAVehicleAndAStopThatCannotRefillIt() throws {
        let m = Montana()
        let stop = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: 3_000)
        let f = try facts("Stop", stop, on: m.line())
        let point = try #require(Insertion.point(for: f, trip: m.trip))
        func effect(_ chip: AlongKind, _ vehicle: Vehicle.Kind?) throws -> InsertionEffect {
            // As the add calls it: a Fuel stop's 15 min, a Charge stop's 30.
            try #require(Insertion.effect(trip: m.trip, start: m.greatFalls, windows: [:], legs: m.legs, days: m.settings(),
                                          place: place("Stop", stop), kind: chip.addedStopKind, storedRoleRawValue: chip.stopRoleRawValue,
                                          tripVehicleKind: vehicle, dwellMinutes: chip == .evChargers ? 30 : 15, at: point))
        }
        func day(_ index: Int) -> String { ["Saturday", "Sunday"][index] }
        let line = "Does not count as a refill for this trip's vehicle"
        // (chip, the trip's vehicle, the line, refills)
        let table: [(AlongKind, Vehicle.Kind?, Bool, Bool)] = [
            (.fuel, nil, false, false), (.evChargers, nil, false, false),
            (.fuel, .gas, false, true), (.evChargers, .gas, true, false),
            (.fuel, .diesel, false, true), (.evChargers, .diesel, true, false),
            (.fuel, .hybrid, false, true), (.evChargers, .hybrid, true, false),
            (.fuel, .plugInHybrid, false, true), (.evChargers, .plugInHybrid, true, false),
            (.fuel, .electric, true, false), (.evChargers, .electric, false, true),
        ]
        for (chip, vehicle, says, refills) in table {
            let e = try effect(chip, vehicle)
            let notes = AlongWords.confirmationNotes(e, dayName: day), spoken = AlongWords.confirmationNotesSpoken(e, dayName: day)
            #expect(e.isRefillMismatch == says && e.refills == refills, "\(chip) on \(String(describing: vehicle))")
            #expect(says ? notes.last == line && spoken.last == line : !notes.contains(line) && !spoken.contains(line),
                    "\(chip) on \(String(describing: vehicle))")
        }
        #expect(try effect(.fuel, .electric).storedRoleRawValue == "fuel" && effect(.evChargers, .gas).storedRoleRawValue == "charge")
        // The decision itself, with no stop: no vehicle, no line, for either refill; a stop of no refill kind, never.
        #expect(!Insertion.refillsNothing(.fuel, vehicleKind: nil) && !Insertion.refillsNothing(.charge, vehicleKind: nil))
        let vehicles: [Vehicle.Kind?] = [nil] + Vehicle.Kind.allCases.map { $0 }
        for vehicle in vehicles {
            #expect(!Insertion.refillsNothing(nil, vehicleKind: vehicle))
            let food = try effect(.food, vehicle)
            #expect(!food.refills && !food.isRefillMismatch && !AlongWords.confirmationNotes(food, dayName: day).contains(line))
        }
    }

    /// The row's printed minutes × 60 is exactly what the split adds to the drive, for every distance off Montana's Libby drive (its
    /// road known) from 0 to 7,992 m in steps of 37 m: one rule and one rounding, inside the split, for the row and the confirmation.
    @Test func theRowsPrintedMinutesAreWhatTheSplitAdds() throws {
        let m = Montana()
        let line = m.line()
        let whole = try #require(m.legs[LegKey(m.libby.id, m.sandpoint.id)])
        for c in stride(from: 0, through: 8_000, by: 37) {
            let place = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: Double(c))
            let f = try #require(AlongFacts.make(candidate("P", place), route: line))
            #expect(f.legKey == LegKey(m.libby.id, m.sandpoint.id) && f.crossTrackMeters == c)
            let printed = AlongWords.figureLine(f.estimate, unit: .miles, locale: enUS)   // "about 7 min more", or "On the way"
            var minutes = 0
            if printed != AlongWords.onTheWay { minutes = try #require(Int(printed.split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" })[1])) }
            let split = Leg.estimates(splitting: whole, at: place)
            #expect(split.first.seconds + split.second.seconds - whole.seconds == Double(60 * minutes))
        }
    }

    /// Adding on Saturday moves Saturday only: Sunday's opener still leaves at its 8:00 AM start. A view 1.5 km off Logan Pass to
    /// Whitefish is 3 min (39 × 1,500 ÷ 17,500 = 3.3), so Saturday ends 3 min + its 60 min later, 3,780 s.
    @Test func anAddOnADayBeforeAnOvernightMovesNoLaterDay() throws {
        let m = Montana()
        let view = offset(from: m.loganPass.place.coordinate, to: m.whitefish.place.coordinate, fraction: 0.5, meters: 1_500)
        let f = try facts("View", view, on: m.line())
        let point = try #require(Insertion.point(for: f, trip: m.trip))
        #expect(point.dayIndex == 0 && point.index == 1 && f.estimate.minutes == 3)
        let effect = try #require(Insertion.effect(trip: m.trip, start: m.greatFalls, windows: [:], legs: m.legs, days: m.settings(),
                                                   place: place("View", view), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas, dwellMinutes: 60, at: point))
        #expect(!effect.outcome.figures.nextDayMoved && abs(effect.outcome.figures.dayEndAfter!.timeIntervalSince(effect.outcome.figures.dayEndBefore!) - 3_780) < 0.001)
    }
}

@Suite struct AlongInsertionEveningBefore {
    /// Day 1 is driven into the evening before (P 8:00 to 9:00, Q 10:00 to 10:30, then on to R at once). A stop on P to Q makes Q free
    /// you 4 + 15 min later, so R's leave-by moves: the next day moved.
    private struct Fixture {
        var start = Montana.eightAM
        var p = waypoint("P", day: 0, c(40, -110), dwell: 60)
        let q = waypoint("Q", day: 0, c(40.5, -110), dwell: 30)
        var r = waypoint("R", day: 1, c(41, -110))
        /// Stops before P on Saturday and after R on Sunday, with no drive given: the scheduler straight-lines them.
        var early: [Stop] = []
        var extra: [Stop] = []
        var days: DaySettings { DaySettings(start: start) }
        var trip: Trip {
            Trip(name: "Two days", startDay: Montana.saturday, dayCount: 2, stops: early + [p, q, r] + extra,
                 transferTimings: [1: .eveningBefore])
        }
        var legs: [LegKey: Leg] {
            [LegKey(p.id, q.id): drive(p.place.coordinate, q.place.coordinate, seconds: 3_600, meters: 60_000),
             LegKey(q.id, r.id): drive(q.place.coordinate, r.place.coordinate, seconds: 5_410, meters: 60_000)]
        }
        var line: RouteLine {
            let schedule = Scheduler().schedule(trip: trip, start: nil, windows: [:], legs: legs, days: days)
            return RouteLine.make(layout: TripDayLayout.make(trip: trip, start: nil, schedule: schedule, lights: [:], suggestions: []))
        }
    }

    @Test func anAddBeforeAnEveningBeforeTransferMovesTheNextDay() throws {
        let x = Fixture()
        let gas = offset(from: x.p.place.coordinate, to: x.q.place.coordinate, fraction: 0.5, meters: 2_000)
        let f = try facts("Gas", gas, on: x.line)
        let point = try #require(Insertion.point(for: f, trip: x.trip))
        #expect(point.dayIndex == 0 && point.index == 1 && f.estimate.minutes == 4)
        let effect = try #require(Insertion.effect(trip: x.trip, start: nil, windows: [:], legs: x.legs, days: DaySettings(start: Montana.eightAM),
                                                   place: place("Gas", gas), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas, dwellMinutes: 15, at: point))
        #expect(effect.outcome.figures.nextDayMoved)
        // The next day's start is worded in the manner of the day's end. Gas 2 km off P to Q (4 min, the split's 1,920 s
        // each way) and 15 min there: Q is reached at 10:19, left at 10:49, so R's evening-before drive leaves 19 min later. Sunday's
        // start is that departure, carried from Saturday's split halves, so it says "about" though Sunday's own drives are routed.
        #expect(AlongWords.confirmationLines(effect, dayName: { ["Saturday", "Sunday"][$0] }, unit: .miles, locale: enUS)
                == ["about 4\u{00A0}min more", "Saturday ends about 19\u{00A0}min later", "Saturday's driving: about 2\u{00A0}h 34\u{00A0}min, was 2\u{00A0}h 30\u{00A0}min",
                    "Sunday starts about 19\u{00A0}min later"])
    }

    /// A place on the evening-before transfer itself goes on the arriving day, before R, and the confirmation sees both days' driving:
    /// Saturday 60 + 90 = 150 min becomes 60 + 47 (Q to X, 2,705 + 120 s), and Sunday 0 becomes 47 (X to R).
    @Test func anAddOnTheTransferGoesOnTheArrivingDayAndCountsTheEveningBefore() throws {
        let x = Fixture()
        let gas = offset(from: x.q.place.coordinate, to: x.r.place.coordinate, fraction: 0.5, meters: 2_000)
        let f = try facts("Gas", gas, on: x.line)
        let point = try #require(Insertion.point(for: f, trip: x.trip))
        #expect(point.dayIndex == 1 && point.index == 0 && point.drivenOnDay == 0)
        let effect = try #require(Insertion.effect(trip: x.trip, start: nil, windows: [:], legs: x.legs, days: DaySettings(start: Montana.eightAM),
                                                   place: place("Gas", gas), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas, dwellMinutes: 15, at: point))
        #expect(effect.outcome.figures.eveningBeforeDriving == .init(dayIndex: 0, minutesBefore: 150, minutesAfter: 107))
        #expect(effect.outcome.figures.driving == .init(dayIndex: 1, minutesBefore: 0, minutesAfter: 47))
    }

    /// A conflict the add creates on the NEXT day. The same two days from 8:00 PM, with R bound at 12:20 AM Sunday
    /// (epoch 1,812,867,600): Q to R (5,410 s and its 841 s margin) leaves at 10:30 PM and is done by 12:14:11 AM, 349 s to spare.
    /// Gas on P to Q frees Q at 10:49 PM, so it is done by 12:33:11 AM: R, a Sunday stop, is 791 s short, "short about 14 min"
    /// (worked in Python). It leads; Saturday, with no conflict of its own, still states its end. R's shortfall and Sunday's start
    /// are carried from Saturday's split halves, so they say "about" though Sunday's own drives are routed.
    @Test func aConflictTheAddCreatesOnTheNextDayIsNamed() throws {
        var x = Fixture()
        x.start = LocalTime(hour: 20, minute: 0)
        x.r.fixedArrival = LocalTime(hour: 0, minute: 20)
        let gas = offset(from: x.p.place.coordinate, to: x.q.place.coordinate, fraction: 0.5, meters: 2_000)
        let point = try #require(Insertion.point(for: try facts("Gas", gas, on: x.line), trip: x.trip))
        let effect = try #require(Insertion.effect(trip: x.trip, start: nil, windows: [:], legs: x.legs, days: x.days,
                                                   place: place("Gas", gas), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas,
                                                   dwellMinutes: 15, at: point))
        let conflict = try #require(effect.outcome.figures.conflictsAdded.first)
        #expect(effect.outcome.figures.conflictsAdded.count == 1 && conflict.stopID == x.r.id && conflict.dayIndex == 1)
        #expect(abs(try #require(short(conflict)) - 791) < 0.001)
        #expect(AlongWords.confirmationLines(effect, dayName: { ["Saturday", "Sunday"][$0] }, unit: .miles, locale: enUS)
                == ["R: Does not fit · short about 14\u{00A0}min", "about 4\u{00A0}min more", "Saturday ends about 19\u{00A0}min later",
                    "Saturday's driving: about 2\u{00A0}h 34\u{00A0}min, was 2\u{00A0}h 30\u{00A0}min", "Sunday starts about 19\u{00A0}min later"])
    }
    /// An add on the evening-before drive when that drive is a straight line: 500 m off it, 30% of the way, 15 min there.
    /// Saturday's driving goes 121 → 78 min and Sunday's 0 → 43 min, which cancel (the straight-line excess is 0.718 s). The two
    /// lines say it, and "On the way" beside them, the row's own words; Sunday ends about 15 min later. Saturday's total before the
    /// add rested on the straight-line drive too, so it reads "was about 2 h 1 min" (worked in Python).
    @Test func twoDaysThatMoveByAmountsThatCancelSayItInTheirOwnLines() throws {
        let x = Fixture()
        var legs = x.legs
        legs[LegKey(x.q.id, x.r.id)] = nil
        let gas = offset(from: x.q.place.coordinate, to: x.r.place.coordinate, fraction: 0.3, meters: 500)
        let point = try #require(Insertion.point(for: try facts("Gas", gas, on: x.line), trip: x.trip))
        #expect(point.dayIndex == 1 && point.index == 0 && point.drivenOnDay == 0)
        let effect = try #require(Insertion.effect(trip: x.trip, start: nil, windows: [:], legs: legs, days: x.days,
                                                   place: place("Gas", gas), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas,
                                                   dwellMinutes: 15, at: point))
        #expect(isForecast(effect) && effect.outcome.figures.detour.minutes == 0)
        #expect(AlongWords.confirmationLines(effect, dayName: { ["Saturday", "Sunday"][$0] }, unit: .miles, locale: enUS)
                == ["Sunday ends about 15\u{00A0}min later", "Saturday's driving: about 1\u{00A0}h 18\u{00A0}min, was about 2\u{00A0}h 1\u{00A0}min",
                    "Sunday's driving: about 43\u{00A0}min, was 0\u{00A0}min"])
        #expect(AlongWords.confirmationNotes(effect, dayName: { ["Saturday", "Sunday"][$0] }) == ["Drives estimated", "On the way"])
    }

    /// A figure rests only on the drives it is computed from. The gas's two drives come back routed, so the detour and Saturday are
    /// exact; Sunday has a straight-line drive of its own after R (R on to S), but Sunday's start is R's departure on Saturday
    /// evening, computed from Saturday's routed drives alone, so it stays exact, and nothing shown says "about". 31,000 m each way
    /// against P to Q's 60,000 m: 19.3 + 19.3 − 37.3 = 1.3 mi (worked in Python).
    @Test func aLaterDriveTheFigureDoesNotUseLeavesItExact() throws {
        var x = Fixture()
        let gas = offset(from: x.p.place.coordinate, to: x.q.place.coordinate, fraction: 0.5, meters: 2_000)
        let point = try #require(Insertion.point(for: try facts("Gas", gas, on: x.line), trip: x.trip))
        x.extra = [waypoint("S", day: 1, c(41.5, -110))]
        let effect = try #require(Insertion.effect(trip: x.trip, start: nil, windows: [:], legs: x.legs, days: x.days,
                                                   place: place("Gas", gas), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas,
                                                   dwellMinutes: 15, at: point,
                                                   newLegs: (toCandidate: Route(seconds: 1_920, meters: 31_000),
                                                             fromCandidate: Route(seconds: 1_920, meters: 31_000))))
        #expect(!isForecast(effect) && !effect.outcome.figures.nextDayStartEstimated)
        #expect(AlongWords.confirmationLines(effect, dayName: { ["Saturday", "Sunday"][$0] }, unit: .miles, locale: enUS)
                == ["4\u{00A0}min more · 1.3 mi more", "Saturday ends 19\u{00A0}min later", "Saturday's driving: 2\u{00A0}h 34\u{00A0}min, was 2\u{00A0}h 30\u{00A0}min",
                    "Sunday starts 19\u{00A0}min later"])
        #expect(AlongWords.confirmationNotes(effect, dayName: { ["Saturday", "Sunday"][$0] }).isEmpty)
    }

    /// An earlier day's estimate that the later figure does not carry. Saturday opens with a straight-line drive (O to P, 1,486.837
    /// s) into P, bound at 8:00 AM: P's 8:00 arrival and 9:00 departure are its own, so nothing after P rests on that drive. With the
    /// gas's drives routed, "Saturday ends 19 min later" and "Sunday starts 19 min later" are exact; only Saturday's Driving, which
    /// counts O to P's 25 min before the add and after it, says "about" on both totals: 175 → 179 min (worked in Python).
    @Test func anEarlierEstimateTheFigureDoesNotCarryLeavesItExact() throws {
        var x = Fixture()
        x.p.fixedArrival = LocalTime(hour: 8, minute: 0)
        x.early = [waypoint("O", day: 0, c(39.8, -110))]
        let gas = offset(from: x.p.place.coordinate, to: x.q.place.coordinate, fraction: 0.5, meters: 2_000)
        let point = try #require(Insertion.point(for: try facts("Gas", gas, on: x.line), trip: x.trip))
        let effect = try #require(Insertion.effect(trip: x.trip, start: nil, windows: [:], legs: x.legs, days: x.days,
                                                   place: place("Gas", gas), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas,
                                                   dwellMinutes: 15, at: point,
                                                   newLegs: (toCandidate: Route(seconds: 1_920, meters: 31_000),
                                                             fromCandidate: Route(seconds: 1_920, meters: 31_000))))
        #expect(!isForecast(effect) && effect.outcome.figures.estimatedDays == [0])
        #expect(!effect.outcome.figures.dayEndEstimated && !effect.outcome.figures.nextDayStartEstimated)
        #expect(AlongWords.confirmationLines(effect, dayName: { ["Saturday", "Sunday"][$0] }, unit: .miles, locale: enUS)
                == ["4\u{00A0}min more · 1.3 mi more", "Saturday ends 19\u{00A0}min later", "Saturday's driving: about 2\u{00A0}h 59\u{00A0}min, was about 2\u{00A0}h 55\u{00A0}min",
                    "Sunday starts 19\u{00A0}min later"])
        #expect(AlongWords.confirmationNotes(effect, dayName: { ["Saturday", "Sunday"][$0] }) == ["Drives estimated"])
    }
}

/// Saturday 12 June 2027 at Glacier (America/Denver). Two Medicine is bound at 6:30 PM with 22 min there, so it frees you
/// at 6:52 PM; East Glacier is bound at 9:00 PM; the drive between is 5,340 s, so you leave by 7:17:06 PM with 25 min 6 s spare. Food
/// (45 min) 3 km off the drive's middle, offline, is 7 min estimated and splits the drive where it leaves the road into two drives of
/// 2,670 + 210 = 2,880 s: free again at 8:25 PM, you must leave by 8:02:12 PM, 1,368 s short. East Glacier's time is bound and the day
/// has no settings, so the day's end, its flags and the next day do not move: only the conflict tells. An INVENTED evening (the places
/// are real, the drive's 5,340 s and 141,000 m are not measured). Instants worked in Python.
private struct GlacierEvening {
    let twoMedicine: Stop
    let eastGlacier: Stop
    let eastGlacierWindow: TimeSpan?

    init(eastGlacierIsLight: Bool = false, twoMedicineDwell: Int = 22) {
        var a = waypoint("Two Medicine", day: 0, c(48.4925, -113.3617), dwell: twoMedicineDwell)
        a.fixedArrival = LocalTime(hour: 18, minute: 30)
        var b = waypoint("East Glacier", day: 0, c(48.4441, -113.2187), kind: eastGlacierIsLight ? .light : .waypoint)
        // As a light stop: a 9:20 PM window and the default 20 min set-up bind it at 9:00 PM, the same instant.
        if !eastGlacierIsLight { b.fixedArrival = LocalTime(hour: 21, minute: 0) }
        twoMedicine = a
        eastGlacier = b
        eastGlacierWindow = eastGlacierIsLight ? TimeSpan(start: epoch(1_812_856_800), end: epoch(1_812_858_600)) : nil
    }

    var trip: Trip { Trip(name: "Glacier evening", startDay: Montana.saturday, dayCount: 1, stops: [twoMedicine, eastGlacier]) }
    var legs: [LegKey: Leg] {
        [LegKey(twoMedicine.id, eastGlacier.id): drive(twoMedicine.place.coordinate, eastGlacier.place.coordinate, seconds: 5_340, meters: 141_000)]
    }
    var windows: SessionWindows { eastGlacierWindow.map { [eastGlacier.id: $0] } ?? [:] }
    var line: RouteLine {
        let schedule = Scheduler().schedule(trip: trip, start: nil, windows: windows, legs: legs, days: .none)
        return RouteLine.make(layout: TripDayLayout.make(trip: trip, start: nil, schedule: schedule, lights: [:], suggestions: []))
    }
    var middle: Coordinate { offset(from: twoMedicine.place.coordinate, to: eastGlacier.place.coordinate, fraction: 0.5, meters: 3_000) }
}

private func short(_ conflict: StopConflict) -> TimeInterval? {
    if case .driveDoesNotFit(let seconds) = conflict.issue { return seconds }
    return nil
}

@Suite struct AlongInsertionConflicts {
    @Test func anAddThatMakesABoundStopUnreachableSaysWhichStop() throws {
        let g = GlacierEvening()
        let f = try facts("Cafe", g.middle, on: g.line)
        let point = try #require(Insertion.point(for: f, trip: g.trip))
        #expect(point.dayIndex == 0 && point.index == 1 && f.estimate.minutes == 7)
        let effect = try #require(Insertion.effect(trip: g.trip, start: nil, windows: g.windows, legs: g.legs, days: .none,
                                                   place: place("Cafe", g.middle), kind: .waypoint, storedRoleRawValue: "food",
                                                   tripVehicleKind: .gas, dwellMinutes: 45, at: point))
        #expect(effect.outcome.figures.conflictsAdded.count == 1)
        let conflict = try #require(effect.outcome.figures.conflictsAdded.first)
        #expect(conflict.stopID == g.eastGlacier.id && conflict.stopName == "East Glacier" && conflict.dayIndex == 0)
        #expect(abs(try #require(short(conflict)) - 1_368) < 0.001)
        // No drive was fetched, so the confirmation is a forecast, word for word. The stop that no longer fits leads, and nothing is
        // said about the day's end, which is East Glacier's bound 9:00 PM, not his arrival.
        #expect(AlongWords.confirmationLines(effect, dayName: { _ in "Saturday" }, unit: .miles, locale: enUS)
                == ["East Glacier: Does not fit · short about 23\u{00A0}min", "about 7\u{00A0}min more", "Saturday's driving: about 1\u{00A0}h 36\u{00A0}min, was 1\u{00A0}h 29\u{00A0}min"])
        #expect(AlongWords.confirmationLinesSpoken(effect, dayName: { _ in "Saturday" }, unit: .miles).first
                == "East Glacier: does not fit, about 23 minutes short")
        #expect(AlongWords.confirmationNotes(effect, dayName: { _ in "Saturday" }) == ["Drives estimated"])
        // And nothing else moves.
        #expect(effect.outcome.figures.dayEndBefore == epoch(1_812_855_600) && effect.outcome.figures.dayEndAfter == epoch(1_812_855_600))
        #expect(effect.outcome.figures.flagsAdded.isEmpty && !effect.outcome.figures.nextDayMoved)
        #expect(effect.outcome.figures.dayStartBefore == epoch(1_812_846_600) && effect.outcome.figures.dayStartAfter == epoch(1_812_846_600))
    }

    /// An add that still fits says the day ends at the same time. Food for 10 min instead: free again at 7:50 PM, leave by 8:02:12
    /// PM (732 s spare), so East Glacier keeps its bound 9:00 PM. That end is his fixed time, computed from no drive, so it is exact
    /// even in a forecast; the driving goes 89 → 48 + 48 = 96 min, the detour's 7, both "about" (worked in Python).
    @Test func anAddThatFitsBeforeABoundEndSaysTheSameTime() throws {
        let g = GlacierEvening()
        let point = try #require(Insertion.point(for: try facts("Cafe", g.middle, on: g.line), trip: g.trip))
        let effect = try #require(Insertion.effect(trip: g.trip, start: nil, windows: g.windows, legs: g.legs, days: .none,
                                                   place: place("Cafe", g.middle), kind: .waypoint, storedRoleRawValue: "food",
                                                   tripVehicleKind: .gas, dwellMinutes: 10, at: point))
        #expect(effect.outcome.figures.conflictsAdded.isEmpty && isForecast(effect))
        #expect(AlongWords.confirmationLines(effect, dayName: { _ in "Saturday" }, unit: .miles, locale: enUS)
                == ["about 7\u{00A0}min more", "Saturday's driving: about 1\u{00A0}h 36\u{00A0}min, was 1\u{00A0}h 29\u{00A0}min"])
        #expect(AlongWords.confirmationNotes(effect, dayName: { _ in "Saturday" }) == ["Drives estimated", "Saturday ends at the same time"])
        #expect(AlongWords.confirmationNotesSpoken(effect, dayName: { _ in "Saturday" }) == ["Drives estimated", "Saturday ends at the same time"])
    }

    /// An end carried from a straight-line drive says "about" even when it does not move: Montana with Libby to Sandpoint a
    /// straight line, a stop on that line with no stay. The plain pair adds 0.028 s, so Spokane is reached at the same minute and the
    /// driving is the same, and both rest on the estimate.
    @Test func anEndCarriedFromAnEstimateSaysAboutTheSameTime() throws {
        let m = Montana()
        let spot = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: 0)
        let point = try #require(Insertion.point(for: try facts("Spot", spot, on: m.line()), trip: m.trip))
        var guessed = m.legs
        guessed[LegKey(m.libby.id, m.sandpoint.id)] = nil
        let effect = try #require(Insertion.effect(trip: m.trip, start: m.greatFalls, windows: [:], legs: guessed, days: m.settings(),
                                                   place: place("Spot", spot), kind: .waypoint, storedRoleRawValue: nil, tripVehicleKind: .gas,
                                                   dwellMinutes: 0, at: point))
        #expect(AlongWords.confirmationLines(effect, dayName: { ["Saturday", "Sunday"][$0] }, unit: .miles, locale: enUS).isEmpty)
        #expect(AlongWords.confirmationNotes(effect, dayName: { ["Saturday", "Sunday"][$0] })
                == ["Drives estimated", "On the way", "Sunday ends at about the same time"])
    }

    /// The same evening with East Glacier a light stop whose window it would now miss: the same 1,368 s, named the same way.
    @Test func anAddThatMissesALightWindowSaysWhichStop() throws {
        let g = GlacierEvening(eastGlacierIsLight: true)
        let f = try facts("Cafe", g.middle, on: g.line)
        let point = try #require(Insertion.point(for: f, trip: g.trip))
        let effect = try #require(Insertion.effect(trip: g.trip, start: nil, windows: g.windows, legs: g.legs, days: .none,
                                                   place: place("Cafe", g.middle), kind: .waypoint, storedRoleRawValue: "food",
                                                   tripVehicleKind: .gas, dwellMinutes: 45, at: point))
        let conflict = try #require(effect.outcome.figures.conflictsAdded.first)
        #expect(effect.outcome.figures.conflictsAdded.count == 1 && conflict.stopID == g.eastGlacier.id)
        #expect(abs(try #require(short(conflict)) - 1_368) < 0.001)
        #expect(AlongWords.confirmationLines(effect, dayName: { _ in "Saturday" }, unit: .miles, locale: enUS).first
                == "East Glacier: Does not fit · short about 23\u{00A0}min")
    }

    /// A drive that already did not fit and now fits worse is reported with its new shortfall: with 50 min at Two Medicine (free at
    /// 7:20 PM) East Glacier is 174 s short before; after the Cafe it is 3,048 s short, "short about 51 min".
    @Test func aDriveThatAlreadyDidNotFitAndNowFitsWorseIsReported() throws {
        let g = GlacierEvening(twoMedicineDwell: 50)
        let f = try facts("Cafe", g.middle, on: g.line)
        let point = try #require(Insertion.point(for: f, trip: g.trip))
        let effect = try #require(Insertion.effect(trip: g.trip, start: nil, windows: g.windows, legs: g.legs, days: .none,
                                                   place: place("Cafe", g.middle), kind: .waypoint, storedRoleRawValue: "food",
                                                   tripVehicleKind: .gas, dwellMinutes: 45, at: point))
        let conflict = try #require(effect.outcome.figures.conflictsAdded.first)
        #expect(effect.outcome.figures.conflictsAdded.count == 1 && conflict.stopID == g.eastGlacier.id)
        #expect(abs(try #require(short(conflict)) - 3_048) < 0.001)
        #expect(AlongWords.confirmationLines(effect, dayName: { _ in "Saturday" }, unit: .miles, locale: enUS).first
                == "East Glacier: Does not fit · short about 51\u{00A0}min")
    }

    /// A Viewpoints add is a light stop bound to the window the caller passes for its id (7:40 to 8:10 PM, set up from
    /// 7:20). Arriving by 7:20 over a 2,880 s drive needs leaving Two Medicine by 6:22:12 PM: 1,788 s short; it frees you at 8:10 PM,
    /// so East Glacier is then 468 s short. Both are named, in trip order. Without its window the effect refuses: nil.
    @Test func aLightAddIsTimedByTheWindowPassedForIt() throws {
        let g = GlacierEvening()
        let f = try facts("View", g.middle, on: g.line)
        let point = try #require(Insertion.point(for: f, trip: g.trip))
        let id = UUID()
        func effect(_ windows: SessionWindows) -> InsertionEffect? {
            Insertion.effect(trip: g.trip, start: nil, windows: windows, legs: g.legs, days: .none, place: place("View", g.middle),
                             kind: AlongKind.viewpoints.addedStopKind, storedRoleRawValue: AlongKind.viewpoints.stopRoleRawValue,
                             tripVehicleKind: .gas, session: .goldenEvening, dwellMinutes: 0, at: point, stopID: id)
        }
        #expect(effect(g.windows) == nil)
        let window = TimeSpan(start: epoch(1_812_850_800), end: epoch(1_812_852_600))
        let timed = try #require(effect(g.windows.merging([id: window]) { a, _ in a }))
        #expect(timed.addedStop.kind == .light && timed.addedStop.session == .goldenEvening)
        #expect(timed.outcome.figures.conflictsAdded.map(\.stopID) == [id, g.eastGlacier.id])
        #expect(abs(try #require(short(timed.outcome.figures.conflictsAdded[0])) - 1_788) < 0.001)
        #expect(abs(try #require(short(timed.outcome.figures.conflictsAdded[1])) - 468) < 0.001)
        #expect(Array(AlongWords.confirmationLines(timed, dayName: { _ in "Saturday" }, unit: .miles, locale: enUS).prefix(2))
                == ["View: Does not fit · short about 30\u{00A0}min", "East Glacier: Does not fit · short about 8\u{00A0}min"])
    }
}

/// The confirmation never states as fact a figure the screen will contradict. One value, two cases.
@Suite struct AlongInsertionOutcome {
    private static func sunday(_ day: Int) -> String { ["Saturday", "Sunday"][day] }

    private func montana(routed: Bool) throws -> (Montana, InsertionEffect) {
        let m = Montana()
        let line = m.line()
        let cafe = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: 3_000)
        let f = try facts("Cafe", cafe, on: line)
        let point = try #require(Insertion.point(for: f, trip: m.trip))
        let into = Route(seconds: 3_900, meters: 88_000), out = Route(seconds: 3_900, meters: 88_500)
        let effect = try #require(Insertion.effect(trip: m.trip, start: m.greatFalls, windows: [:], legs: m.legs, days: m.settings(),
                                                   place: place("Cafe", cafe), kind: .waypoint, storedRoleRawValue: "food",
                                                   tripVehicleKind: .gas, dwellMinutes: 45, at: point,
                                                   newLegs: routed ? (toCandidate: into, fromCandidate: out) : nil))
        return (m, effect)
    }

    /// Both drives fetched: exact figures, no "about", and the two drives handed on by their keys. 3,900 + 3,900 s for Montana's
    /// 7,260 s plus 45 min: Sunday ends 54 min later (12:18:00 to 1:12:00 PM PDT); driving 303 → 312 min, so the detour is 9 min
    /// and 54.7 + 55.0 − 105.3 = 4.4 mi (worked in Python).
    @Test func routedFiguresAreExactWordForWord() throws {
        let (m, effect) = try montana(routed: true)
        guard case .routed(_, let drives) = effect.outcome else { Issue.record("not routed"); return }
        #expect(drives.byKey.count == 2 && drives.byKey[LegKey(m.libby.id, effect.addedStop.id)]?.seconds == 3_900)
        #expect(drives.byKey[LegKey(effect.addedStop.id, m.sandpoint.id)]?.meters == 88_500 && drives.replaced.seconds == 7_260)
        #expect(AlongWords.confirmationLines(effect, dayName: Self.sunday, unit: .miles, locale: enUS)
                == ["9\u{00A0}min more · 4.4 mi more", "Sunday ends 54\u{00A0}min later", "Sunday's driving: 5\u{00A0}h 12\u{00A0}min, was 5\u{00A0}h 3\u{00A0}min"])
        #expect(AlongWords.confirmationLinesSpoken(effect, dayName: Self.sunday, unit: .miles)
                == ["9 minutes more, 4.4 miles more", "Sunday ends 54 minutes later", "Sunday's driving: 5 hours 12 minutes, was 5 hours 3 minutes"])
        #expect(AlongWords.confirmationNotes(effect, dayName: Self.sunday).isEmpty)
    }

    /// The confirmation's "Sunday's driving" figures are the Day pane's Driving for Sunday, the same strings from the same call. The Day
    /// pane adds each drive of its timeline as shown (`Scheduler.shownMinutes` of the drive's seconds from its leave-by, on the day the
    /// drive is made) and writes the sum with `CostsText.drivingTotal` (spoken, `drivingTotalSpoken`); here those sums are taken from the
    /// timeline of the trip as it is and of the trip with the café added, routed (its two drives) and as a forecast (the split's halves):
    /// 303 → 312 min and 303 → 310 min (worked in Python).
    @Test func theDrivingLineIsTheDayPanesOwnDrivingTotal() throws {
        func paneMinutes(_ trip: Trip, _ legs: [LegKey: Leg], _ m: Montana) -> [Int: Int] {
            let schedule = Scheduler().schedule(trip: trip, start: m.greatFalls, windows: [:], legs: legs, days: m.settings())
            var minutes: [Int: Int] = [:]
            for group in TripDayLayout.make(trip: trip, start: m.greatFalls, schedule: schedule, lights: [:], suggestions: []).groups {
                for item in group.items {
                    let drive: TripDriveItem
                    switch item {
                    case .driveIn(let d), .drive(let d): drive = d
                    case .stop, .addStop: continue
                    }
                    guard let leg = drive.leg else { continue }
                    minutes[drive.drivenOnDay, default: 0] += Scheduler.shownMinutes(seconds: leg.seconds, leaveBy: drive.leaveBy)
                }
            }
            return minutes
        }
        for (routed, shownAfter) in [(true, "5\u{00A0}h 12\u{00A0}min"), (false, "5\u{00A0}h 10\u{00A0}min")] {
            let (m, effect) = try montana(routed: routed)
            var trip = m.trip
            let sandpoint = try #require(trip.stops.firstIndex { $0.id == m.sandpoint.id })
            trip.stops.insert(effect.addedStop, at: sandpoint)
            let whole = LegKey(m.libby.id, m.sandpoint.id)
            let into = LegKey(m.libby.id, effect.addedStop.id), out = LegKey(effect.addedStop.id, m.sandpoint.id)
            var legs = m.legs
            legs[whole] = nil
            switch effect.outcome {
            case .routed(_, let drives):
                legs[into] = drives.byKey[into]
                legs[out] = drives.byKey[out]
            case .forecast:
                let replaced = try #require(m.legs[whole])
                let split = Leg.estimates(splitting: replaced, at: effect.addedStop.place.coordinate)
                legs[into] = split.first
                legs[out] = split.second
            }
            let before = try #require(paneMinutes(m.trip, m.legs, m)[1]), after = try #require(paneMinutes(trip, legs, m)[1])
            let about = routed ? "" : "about "
            #expect(CostsText.drivingTotal(minutes: before, locale: enUS) == "5\u{00A0}h 3\u{00A0}min")
            #expect(CostsText.drivingTotal(minutes: after, locale: enUS) == shownAfter)
            let shown = "Sunday's driving: \(about)\(CostsText.drivingTotal(minutes: after, locale: enUS)), was "
                + CostsText.drivingTotal(minutes: before, locale: enUS)
            let spoken = "Sunday's driving: \(about)\(CostsText.drivingTotalSpoken(minutes: after)), was "
                + CostsText.drivingTotalSpoken(minutes: before)
            #expect(AlongWords.confirmationLines(effect, dayName: Self.sunday, unit: .miles, locale: enUS)
                        .filter { $0.hasPrefix("Sunday's driving: ") } == [shown])
            #expect(AlongWords.confirmationLinesSpoken(effect, dayName: Self.sunday, unit: .miles)
                        .filter { $0.hasPrefix("Sunday's driving: ") } == [spoken])
        }
    }

    /// Offline: the forecast (the house's split where the place leaves the road), every time and duration "about", the detour
    /// estimated, "Drives estimated". The split adds exactly the row's 7 min, so the row and the day agree.
    @Test func aForecastSaysAboutWordForWord() throws {
        let (_, effect) = try montana(routed: false)
        guard case .forecast = effect.outcome else { Issue.record("not a forecast"); return }
        #expect(AlongWords.confirmationLines(effect, dayName: Self.sunday, unit: .miles, locale: enUS)
                == ["about 7\u{00A0}min more", "Sunday ends about 52\u{00A0}min later", "Sunday's driving: about 5\u{00A0}h 10\u{00A0}min, was 5\u{00A0}h 3\u{00A0}min"])
        #expect(AlongWords.confirmationLinesSpoken(effect, dayName: Self.sunday, unit: .miles)
                == ["about 7 minutes more", "Sunday ends about 52 minutes later",
                    "Sunday's driving: about 5 hours 10 minutes, was 5 hours 3 minutes"])
        #expect(AlongWords.confirmationNotes(effect, dayName: Self.sunday) == ["Drives estimated"])
    }

    /// "Drives estimated" has one home, the cost core's `CostsText.drivesEstimated`, which the Day pane's note reads too: a confirmation
    /// whose figures say "about" leads its notes with that constant, shown and spoken; one that says none carries no such note.
    @Test func theEstimateNoteIsTheDayPanesOwnConstant() throws {
        let forecast = try montana(routed: false).1, routed = try montana(routed: true).1
        #expect(AlongWords.confirmationNotes(forecast, dayName: Self.sunday).first == CostsText.drivesEstimated)
        #expect(AlongWords.confirmationNotesSpoken(forecast, dayName: Self.sunday).first == CostsText.drivesEstimated)
        #expect(!AlongWords.confirmationNotes(routed, dayName: Self.sunday).contains(CostsText.drivesEstimated))
        #expect(CostsText.drivesEstimated == "Drives estimated")
    }

    /// Two judgments. The detour figure is exact when its three drives are routed (the drive the café splits and the two new ones);
    /// every other figure says "about" when its own day has a straight-line drive. On Montana's Sunday:
    /// - routed and routed: "9 min more · 4.4 mi more", "Sunday ends 54 min later" (above);
    /// - routed and none: the split, "about 7 min more", "Sunday ends about 52 min later" (above);
    /// - straight line and routed, straight line and none: a forecast on the plain pair of straight lines (4,998.137 s replaced by
    ///   2,506.442 + 2,509.130 s, 17.435 s more): Sunday's shown driving stays 4 h 25 min, so the detour reads "On the way" as the row
    ///   does (never "about 0 min more"), "Sunday ends about 45 min later", no driving line, "Drives estimated";
    /// - mixed, the three drives routed and another of Sunday's a straight line (Whitefish to Libby, 6,015.929 s): the detour is
    ///   exact, "9 min more · 4.4 mi more", beside "Sunday ends about 54 min later" and "Sunday's driving: about 5 h 15 min, was about
    ///   5 h 6 min" (the total before the add rests on that drive too), with "Drives estimated" (worked in Python).
    @Test func eachFigureIsJudgedByItsOwnDrives() throws {
        let m = Montana()
        let line = m.line()
        let cafe = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: 3_000)
        let point = try #require(Insertion.point(for: try facts("Cafe", cafe, on: line), trip: m.trip))
        let fetched = (toCandidate: Route(seconds: 3_900, meters: 88_000), fromCandidate: Route(seconds: 3_900, meters: 88_500))
        func effect(_ legs: [LegKey: Leg], _ newLegs: (toCandidate: Route, fromCandidate: Route)?) throws -> InsertionEffect {
            try #require(Insertion.effect(trip: m.trip, start: m.greatFalls, windows: [:], legs: legs, days: m.settings(),
                                          place: place("Cafe", cafe), kind: .waypoint, storedRoleRawValue: "food", tripVehicleKind: .gas,
                                          dwellMinutes: 45, at: point, newLegs: newLegs))
        }
        var guessed = m.legs
        guessed[LegKey(m.libby.id, m.sandpoint.id)] = nil
        #expect(try !isForecast(effect(m.legs, fetched)) && isForecast(effect(m.legs, nil)))
        for newLegs in [fetched, nil] as [(toCandidate: Route, fromCandidate: Route)?] {
            let e = try effect(guessed, newLegs)
            #expect(isForecast(e))
            #expect(AlongWords.confirmationLines(e, dayName: Self.sunday, unit: .miles, locale: enUS) == ["Sunday ends about 45\u{00A0}min later"])
            #expect(AlongWords.confirmationNotes(e, dayName: Self.sunday) == ["Drives estimated", "On the way"])
            #expect(e.outcome.figures.detour.minutes == 0 && e.outcome.figures.driving == .init(dayIndex: 1, minutesBefore: 265, minutesAfter: 265))
        }
        var otherGuess = m.legs
        otherGuess[LegKey(m.whitefish.id, m.libby.id)] = nil
        let mixed = try effect(otherGuess, fetched)
        #expect(!isForecast(mixed) && mixed.outcome.figures.estimatedDays == [1])
        #expect(AlongWords.confirmationLines(mixed, dayName: Self.sunday, unit: .miles, locale: enUS)
                == ["9\u{00A0}min more · 4.4 mi more", "Sunday ends about 54\u{00A0}min later", "Sunday's driving: about 5\u{00A0}h 15\u{00A0}min, was about 5\u{00A0}h 6\u{00A0}min"])
        #expect(AlongWords.confirmationNotes(mixed, dayName: Self.sunday) == ["Drives estimated"])
        // And the row says what the confirmation says: the same figure, the same words.
        let found = candidate("Cafe", cafe, kinds: [.food])
        let row = AlongRow(candidate: found, facts: try facts("Cafe", cafe, on: line))
        let baseline = InsertionBaseline(trip: m.trip, start: m.greatFalls, windows: [:], legs: otherGuess, days: m.settings())
        let figured = row.figured(by: Insertion.effect(adding: row, chip: .food, place: place("Cafe", cafe), dwellMinutes: 45,
                                                       tripVehicleKind: .gas, newLegs: fetched, from: baseline))
        #expect(AlongWords.figureLine(figured.detour, unit: .miles, locale: enUS) == "9\u{00A0}min more · 4.4 mi more")
        // Its second key is the routed drives' own seconds once both have answered: 3,900 + 3,900 − 7,260 = 540 s, where the
        // split's was 420 s.
        #expect(figured.detourSeconds == 540 && row.detourSeconds == 420)
    }

    /// At the type: `RoutedDrives` refuses an estimate in any of its three places, so a routed outcome cannot hold a
    /// straight line even if every other check were gone.
    @Test func aRoutedOutcomeCannotHoldAnEstimate() {
        let a = c(48, -115), x = c(48.1, -115.5), b = c(48, -116)
        let toKey = LegKey(UUID(), UUID()), fromKey = LegKey(UUID(), UUID())
        func leg(_ p: Coordinate, _ q: Coordinate, _ estimate: Bool) -> Leg { drive(p, q, seconds: 3_600, meters: 80_000, estimate: estimate) }
        #expect(RoutedDrives(replaced: leg(a, b, false), toPlace: leg(a, x, false), fromPlace: leg(x, b, false),
                             toPlaceKey: toKey, fromPlaceKey: fromKey) != nil)
        for guessed in 0..<3 {
            #expect(RoutedDrives(replaced: leg(a, b, guessed == 0), toPlace: leg(a, x, guessed == 1), fromPlace: leg(x, b, guessed == 2),
                                 toPlaceKey: toKey, fromPlaceKey: fromKey) == nil, "an estimate in place \(guessed)")
        }
    }

    /// A routed detour is the day's own change in shown driving, never its two drives rounded on their own. 3,930 +
    /// 3,930 s for Montana's 7,260 s: rounded alone they make 66 + 66 − 121 = 11, but the day shows 303 → 313 min, so "10 min more"
    /// beside "Sunday ends 55 min later" (its 45 min plus 10). 3,870 + 3,930 s: 9, not 10; ends 54 (worked in Python).
    @Test func aRoutedDetourIsTheDaysOwnDifference() throws {
        let m = Montana()
        let cafe = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: 3_000)
        let point = try #require(Insertion.point(for: try facts("Cafe", cafe, on: m.line()), trip: m.trip))
        func lines(_ into: Double, _ out: Double) throws -> [String] {
            let e = try #require(Insertion.effect(trip: m.trip, start: m.greatFalls, windows: [:], legs: m.legs, days: m.settings(),
                                                  place: place("Cafe", cafe), kind: .waypoint, storedRoleRawValue: "food", tripVehicleKind: .gas,
                                                  dwellMinutes: 45, at: point,
                                                  newLegs: (toCandidate: Route(seconds: into, meters: 88_000),
                                                            fromCandidate: Route(seconds: out, meters: 88_500))))
            #expect(!isForecast(e))
            return AlongWords.confirmationLines(e, dayName: Self.sunday, unit: .miles, locale: enUS)
        }
        let even = try lines(3_930, 3_930), uneven = try lines(3_870, 3_930)
        #expect(even == ["10\u{00A0}min more · 4.4 mi more", "Sunday ends 55\u{00A0}min later", "Sunday's driving: 5\u{00A0}h 13\u{00A0}min, was 5\u{00A0}h 3\u{00A0}min"])
        #expect(uneven == ["9\u{00A0}min more · 4.4 mi more", "Sunday ends 54\u{00A0}min later", "Sunday's driving: 5\u{00A0}h 12\u{00A0}min, was 5\u{00A0}h 3\u{00A0}min"])
    }

    /// Every figure in a confirmation is a difference of the two schedules as the timeline
    /// shows them, each drive cut by the scheduler's one minutes rule. The oracle chains Montana's Sunday by hand (Libby left at
    /// 9:52:00 AM MDT, 45 min at the café, 5,100 s on to Spokane, 97 min into Libby) and cuts each instant to its minute:
    /// - routed: 64 pairs of new drives around the minute (3,869 to 3,931 s each way); rounding each drive alone disagrees with the
    ///   day on 38 of them;
    /// - forecast, in each of the split's ways, the café 0 to 7,750 m off the middle of Libby to Sandpoint in steps of 250 m: with
    ///   the road known (the house's detour each way); with the fixture's routed 7,260 s and no road line (its time plus the
    ///   straight-line excess); and with the drive itself a straight-line estimate, where the plain pair adds 0.03 to 109.7 s, so the
    ///   detour reads "On the way", "about 1 min more" or "about 2 min more".
    /// On a day timed forward with whole-minute stays the sums telescope, so the end moves by exactly the stay plus the detour
    /// (worked in Python).
    @Test func everyFigureIsADifferenceOfTheTwoShownDays() throws {
        let m = Montana()
        let libby = m.libby.place.coordinate, sandpoint = m.sandpoint.place.coordinate
        let depart = 1_812_895_200.0 + 5_820 + 900
        func cut(_ t: Double) -> Int { Int((t / 60).rounded(.down)) }
        // A number and its unit are joined by a no-break space, as the Day pane writes them.
        func hm(_ minutes: Int) -> String {
            minutes < 60 ? "\(minutes)\u{00A0}min"
                : minutes % 60 == 0 ? "\(minutes / 60)\u{00A0}h" : "\(minutes / 60)\u{00A0}h \(minutes % 60)\u{00A0}min"
        }
        func expected(replaced: Double, first: Double, second: Double, routed: Bool,
                      wasEstimated: Bool = false) -> (lines: [String], notes: [String]) {
            let before = 97 + cut(depart + replaced) - cut(depart) + cut(depart + replaced + 5_100) - cut(depart + replaced)
            let x = depart + first, there = x + 2_700 + second, spokane = there + 5_100
            let after = 97 + cut(x) - cut(depart) + cut(there) - cut(x + 2_700) + cut(spokane) - cut(there)
            let more = after - before, ends = cut(spokane) - cut(depart + replaced + 5_100)
            #expect(ends == 45 + more)
            let about = routed ? "" : "about "
            var lines: [String] = [], notes: [String] = routed ? [] : ["Drives estimated"]
            if more > 0 {
                lines.append(routed ? "\(more)\u{00A0}min more · 4.4 mi more" : "about \(more)\u{00A0}min more")
            } else {
                notes.append("On the way")
            }
            lines.append("Sunday ends \(about)\(hm(ends)) later")
            if after != before {
                lines.append("Sunday's driving: \(about)\(hm(after)), was \(wasEstimated ? "about " : "")\(hm(before))")
            }
            return (lines, notes)
        }
        func confirmation(_ legs: [LegKey: Leg], _ spot: Coordinate, _ newLegs: (toCandidate: Route, fromCandidate: Route)?,
                          on fixture: Montana? = nil) throws -> (forecast: Bool, lines: [String], notes: [String]) {
            let n = fixture ?? m
            let point = try #require(Insertion.point(for: try facts("Cafe", spot, on: n.line()), trip: n.trip))
            let e = try #require(Insertion.effect(trip: n.trip, start: n.greatFalls, windows: [:], legs: legs, days: n.settings(),
                                                  place: place("Cafe", spot), kind: .waypoint, storedRoleRawValue: "food", tripVehicleKind: .gas,
                                                  dwellMinutes: 45, at: point, newLegs: newLegs))
            return (isForecast(e), AlongWords.confirmationLines(e, dayName: Self.sunday, unit: .miles, locale: enUS),
                    AlongWords.confirmationNotes(e, dayName: Self.sunday))
        }

        let cafe = offset(from: libby, to: sandpoint, fraction: 0.5, meters: 3_000)
        let seconds: [Double] = [3_869, 3_870, 3_899, 3_900, 3_901, 3_929, 3_930, 3_931]
        for into in seconds {
            for out in seconds {
                let got = try confirmation(m.legs, cafe, (toCandidate: Route(seconds: into, meters: 88_000),
                                                          fromCandidate: Route(seconds: out, meters: 88_500)))
                let want = expected(replaced: 7_260, first: into, second: out, routed: true)
                #expect(!got.forecast && got.lines == want.lines && got.notes == want.notes, "routed \(into) + \(out)")
            }
        }

        var guessed = m.legs
        guessed[LegKey(m.libby.id, m.sandpoint.id)] = nil
        let straight = Leg.estimate(from: libby, to: sandpoint).seconds
        var mores = Set<String>()
        for c in stride(from: 0, through: 7_750, by: 250) {
            let spot = offset(from: libby, to: sandpoint, fraction: 0.5, meters: Double(c))
            let got = try confirmation(guessed, spot, nil)
            let want = expected(replaced: straight, first: Leg.estimate(from: libby, to: spot).seconds,
                                second: Leg.estimate(from: spot, to: sandpoint).seconds, routed: false, wasEstimated: true)
            #expect(got.forecast && got.lines == want.lines && got.notes == want.notes, "forecast, \(c) m off")
            mores.insert(got.lines.first(where: { $0.hasSuffix("min more") }) ?? got.notes.last ?? "")
        }
        #expect(mores == ["On the way", "about 1\u{00A0}min more", "about 2\u{00A0}min more"])

        for fixture in [m, Montana(roadLine: false)] {
            let whole = try #require(fixture.legs[LegKey(fixture.libby.id, fixture.sandpoint.id)])
            for c in stride(from: 0, through: 7_750, by: 250) {
                let spot = offset(from: libby, to: sandpoint, fraction: 0.5, meters: Double(c))
                let got = try confirmation(fixture.legs, spot, nil, on: fixture)
                let split = Leg.estimates(splitting: whole, at: spot)
                let want = expected(replaced: 7_260, first: split.first.seconds, second: split.second.seconds, routed: false)
                #expect(got.forecast && got.lines == want.lines && got.notes == want.notes, "road line \(fixture.roadLine), \(c) m off")
            }
        }
    }

    /// Every line of these forecasts rests on the split's halves, so none lacks "about", shown or spoken (Montana, the Glacier evening
    /// with its conflict, with a stay that fits and with its light add); and no line of the routed Montana add has one.
    @Test func noForecastLineLacksAbout() throws {
        var forecasts: [InsertionEffect] = [try montana(routed: false).1]
        let g = GlacierEvening()
        let f = try facts("Cafe", g.middle, on: g.line)
        let point = try #require(Insertion.point(for: f, trip: g.trip))
        for dwell in [45, 10] {
            forecasts.append(try #require(Insertion.effect(trip: g.trip, start: nil, windows: g.windows, legs: g.legs, days: .none,
                                                           place: place("Cafe", g.middle), kind: .waypoint, storedRoleRawValue: "food",
                                                           tripVehicleKind: .gas, dwellMinutes: dwell, at: point)))
        }
        let id = UUID()
        forecasts.append(try #require(Insertion.effect(trip: g.trip, start: nil,
                                                       windows: [id: TimeSpan(start: epoch(1_812_850_800), end: epoch(1_812_852_600))],
                                                       legs: g.legs, days: .none, place: place("View", g.middle), kind: .light,
                                                       storedRoleRawValue: "photo", tripVehicleKind: .gas, session: .goldenEvening,
                                                       dwellMinutes: 0, at: point, stopID: id)))
        for effect in forecasts {
            let lines = AlongWords.confirmationLines(effect, dayName: Self.sunday, unit: .miles, locale: enUS)
                + AlongWords.confirmationLinesSpoken(effect, dayName: Self.sunday, unit: .miles)
            #expect(!lines.isEmpty)
            for line in lines { #expect(line.contains("about"), "\(line)") }
        }
        let routed = try montana(routed: true).1
        for line in AlongWords.confirmationLines(routed, dayName: Self.sunday, unit: .miles, locale: enUS) { #expect(!line.contains("about")) }
    }
}

/// The minutes a row's figure or a confirmation states: "On the way" is 0; nil for a line that
/// states no detour.
private func statedMinutes(_ text: String) -> Int? {
    if text == AlongWords.onTheWay { return 0 }
    guard let end = text.range(of: " more") else { return nil }
    var words = text[..<end.lowerBound].split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" }).map(String.init)
    if words.first == "about" { words.removeFirst() }
    guard words.count % 2 == 0 else { return nil }
    var total = 0
    for i in stride(from: 0, to: words.count, by: 2) {
        guard let n = Int(words[i]) else { return nil }
        total += words[i + 1] == "h" ? 60 * n : n
    }
    return total
}

/// A row and its Add confirmation are one figure.
@Suite struct AlongRowFigures {
    /// For every chip, the row shows what its confirmation states when it opens: the row's figure comes from the search's one
    /// baseline (`Insertion.effect(adding:…)`, `AlongRow.figured(by:)`), the confirmation from the trip on its own, and they agree
    /// on every drive of Montana (the place at 30% and 50% of each, 0, 3,000 and 7,500 m off), offline and with two routed pairs,
    /// with the road line known and as the fixture stores it. A Viewpoints or Photo Spots stop is timed by the golden-evening
    /// window of its day, 7:40 to 8:10 PM MDT (invented, as the light computation would give one), passed to both.
    @Test func aRowShowsWhatItsConfirmationStates() throws {
        let stays: [AlongKind: Int] = [.fuel: 15, .evChargers: 30, .food: 45, .lodging: 0, .sights: 60, .parks: 90, .restAreas: 10,
                                       .viewpoints: 0, .photo: 0]
        func evening(_ day: Int) -> TimeSpan {
            TimeSpan(start: epoch(1_812_850_800 + 86_400 * day), end: epoch(1_812_852_600 + 86_400 * day))
        }
        var compared = 0
        for m in [Montana(), Montana(roadLine: false)] {
            let route = m.line()
            let baseline = InsertionBaseline(trip: m.trip, start: m.greatFalls, windows: [:], legs: m.legs, days: m.settings())
            for leg in route.legs {
                let whole = try #require(m.legs[leg.key])
                for (fraction, meters) in [(0.5, 0.0), (0.5, 3_000.0), (0.3, 7_500.0)] {
                    let spot = offset(from: leg.from, to: leg.to, fraction: fraction, meters: meters)
                    for chip in AlongKind.allCases {
                        let found = candidate("P", spot, kinds: [chip])
                        let facts = try #require(AlongFacts.make(found, route: route))
                        let row = AlongRow(candidate: found, facts: facts)
                        for newLegs in [nil, (toCandidate: Route(seconds: whole.seconds / 2 + 35, meters: whole.meters / 2 + 2_000),
                                              fromCandidate: Route(seconds: whole.seconds / 2 + 25, meters: whole.meters / 2 + 1_900)),
                                        (toCandidate: Route(seconds: whole.seconds / 2 + 29.5, meters: whole.meters / 2 + 900),
                                         fromCandidate: Route(seconds: whole.seconds / 2 + 31, meters: whole.meters / 2 + 950))]
                                as [(toCandidate: Route, fromCandidate: Route)?] {
                            let stay = try #require(stays[chip])
                            let point = try #require(Insertion.point(for: facts, trip: m.trip))
                            let light = chip.addedStopKind == .light
                            let session: LightWindowKind? = light ? .goldenEvening : nil
                            let window = light ? evening(point.dayIndex) : nil
                            let effect = try #require(Insertion.effect(adding: row, chip: chip, place: place("P", spot), dwellMinutes: stay,
                                                                       tripVehicleKind: .gas, session: session, window: window, newLegs: newLegs,
                                                                       from: baseline))
                            let shown = row.figured(by: effect)
                            let id = UUID()
                            let added = try #require(Insertion.effect(trip: m.trip, start: m.greatFalls, windows: window.map { [id: $0] } ?? [:],
                                                                      legs: m.legs, days: m.settings(), place: place("P", spot),
                                                                      kind: chip.addedStopKind, storedRoleRawValue: chip.stopRoleRawValue,
                                                                      tripVehicleKind: .gas, session: session, dwellMinutes: stay, at: point,
                                                                      newLegs: newLegs, stopID: id))
                            #expect(shown.detour == added.outcome.figures.detour, "\(chip) on \(leg.fromName) to \(leg.toName), \(meters) m")
                            let rowLine = AlongWords.figureLine(shown.detour, unit: .miles, locale: enUS)
                            let lines = AlongWords.confirmationLines(added, dayName: { "Day \($0 + 1)" }, unit: .miles, locale: enUS)
                            let notes = AlongWords.confirmationNotes(added, dayName: { "Day \($0 + 1)" })
                            // Where the confirmation states the detour, it states the row's minutes.
                            if let stated = (lines + notes).compactMap(statedMinutes).first {
                                #expect(statedMinutes(rowLine) == stated, "\(chip) on \(leg.fromName) to \(leg.toName), \(meters) m: \(rowLine)")
                            }
                            // Word for word where it says a figure: the confirmation's own detour line is the row's.
                            if statedMinutes(rowLine) ?? 0 > 0 { #expect(lines.contains(rowLine), "\(rowLine) in \(lines)") }
                            compared += 1
                        }
                    }
                }
            }
        }
        #expect(compared == 2 * 5 * 3 * 9 * 3)
        // With no window that day a light row has no effect, and keeps what the split adds.
        let montana = Montana()
        let viewSpot = offset(from: montana.libby.place.coordinate, to: montana.sandpoint.place.coordinate, fraction: 0.5, meters: 3_000)
        let view = candidate("View", viewSpot, kinds: [.viewpoints])
        let viewRow = AlongRow(candidate: view, facts: try #require(AlongFacts.make(view, route: montana.line())))
        let noWindow = Insertion.effect(adding: viewRow, chip: .viewpoints, place: place("View", viewSpot), dwellMinutes: 0,
                                        tripVehicleKind: .gas, session: .goldenEvening, window: nil,
                                        from: InsertionBaseline(trip: montana.trip, start: montana.greatFalls, windows: [:],
                                                                legs: montana.legs, days: montana.settings()))
        #expect(noWindow == nil && viewRow.figured(by: noWindow) == viewRow)
    }

    /// Where the road is not known the split adds the straight-line excess, and a row reads what its confirmation states. On
    /// Montana's Libby drive as a straight-line estimate, the café 3 km off adds 17.435 s: "On the way" on the row, "Driving about
    /// the same" in the confirmation; 8 km off adds 116.713 s, "about 2 min more" on both, the day ending about 47 min later. On the
    /// fixture as it stores the drive (routed 7,260 s, no road line), 8 km off adds the same 116.713 s, but Spokane is reached on a
    /// whole minute, so the day shows 1 min more and so does the row; what the split adds, rounded with no clock, is 2, which is why
    /// no row shows the clockless figure once its effect is known (worked in Python).
    @Test func whereTheRoadIsNotKnownTheRowReadsTheStraightLineExcess() throws {
        func row(_ m: Montana, _ legs: [LegKey: Leg], _ meters: Double) throws -> (row: String, rowEstimate: Int, lines: [String], notes: [String]) {
            let spot = offset(from: m.libby.place.coordinate, to: m.sandpoint.place.coordinate, fraction: 0.5, meters: meters)
            let found = candidate("Cafe", spot, kinds: [.food])
            let facts = try #require(AlongFacts.make(found, route: m.line()))
            let baseline = InsertionBaseline(trip: m.trip, start: m.greatFalls, windows: [:], legs: legs, days: m.settings())
            let effect = try #require(Insertion.effect(adding: AlongRow(candidate: found, facts: facts), chip: .food, place: place("Cafe", spot),
                                                       dwellMinutes: 45, tripVehicleKind: .gas, from: baseline))
            let shown = AlongRow(candidate: found, facts: facts).figured(by: effect)
            return (AlongWords.figureLine(shown.detour, unit: .miles, locale: enUS), facts.estimate.minutes,
                    AlongWords.confirmationLines(effect, dayName: { ["Saturday", "Sunday"][$0] }, unit: .miles, locale: enUS),
                    AlongWords.confirmationNotes(effect, dayName: { ["Saturday", "Sunday"][$0] }))
        }
        let m = Montana()
        var guessed = m.legs
        guessed[LegKey(m.libby.id, m.sandpoint.id)] = nil
        let near = try row(m, guessed, 3_000)
        #expect(near.row == "On the way" && near.lines == ["Sunday ends about 45\u{00A0}min later"]
                && near.notes == ["Drives estimated", "On the way"])
        let onTheLine = try row(m, guessed, 0)
        #expect(onTheLine.row == "On the way")
        let far = try row(m, guessed, 8_000)
        #expect(far.row == "about 2\u{00A0}min more" && far.lines == ["about 2\u{00A0}min more", "Sunday ends about 47\u{00A0}min later",
                                                               "Sunday's driving: about 4\u{00A0}h 27\u{00A0}min, was about 4\u{00A0}h 25\u{00A0}min"])
        let fixture = Montana(roadLine: false)
        let routedFar = try row(fixture, fixture.legs, 8_000)
        #expect(routedFar.row == "about 1\u{00A0}min more" && routedFar.rowEstimate == 2)
        #expect(routedFar.lines == ["about 1\u{00A0}min more", "Sunday ends about 46\u{00A0}min later", "Sunday's driving: about 5\u{00A0}h 4\u{00A0}min, was 5\u{00A0}h 3\u{00A0}min"])
    }
}
