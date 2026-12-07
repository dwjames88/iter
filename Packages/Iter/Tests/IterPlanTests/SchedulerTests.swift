import Foundation
import Testing
import IterModel
@testable import IterPlan

// The first 23 tests are the old SchedulerTests ported onto Trip / Stop / Leg and supplied windows.

@Suite struct Schedule {
    @Test func leaveByArithmetic() {
        // Sunrise at 06:12 (golden morning start), buffer 20, walk 12: park by 05:40. Drive 75 min and a margin of 5 min + 7 min 30 s
        // (10% of the drive): leave 04:12:30. (Without the margin, 04:25.)
        let a = stop("a", day: 0, .night)
        let b = stop("b", day: 1, .goldenMorning, walk: 12)
        let t = makeTrip([a, b])
        let s = schedule(t, legs: legs(leg(a, b, minutes: 75)))
        let sb = s.schedule(for: b.id)!
        let day1 = testDay.adding(days: 1)
        #expect(sb.window?.start == StandardDay.at(day1, 6.2))
        #expect(sb.setUpBy == StandardDay.at(day1, 6.2).addingTimeInterval(-20 * 60))
        #expect(sb.arriveBy == sb.setUpBy!.addingTimeInterval(-12 * 60))
        #expect(sb.safetyMargin == 750)
        #expect(sb.leaveBy == StandardDay.at(day1, 4.0 + 25.0 / 60).addingTimeInterval(-750))
        #expect(sb.walkInKnown)
        #expect(sb.issues.isEmpty)
        #expect(sb.legFromPrevious?.seconds == 4500)
        // The first stop has no drive (no start place).
        #expect(s.schedule(for: a.id)!.leaveBy == nil)
        #expect(s.issueCount == 0)
    }

    @Test func unknownWalkIn() {
        let a = stop("a", day: 0, .goldenEvening, walk: nil)
        let s = schedule(makeTrip([a])).schedule(for: a.id)!
        #expect(!s.walkInKnown)
        #expect(s.arriveBy == s.setUpBy)
        #expect(s.setUpBy != nil)
    }

    @Test func driveThatDoesNotFit() {
        // Golden evening ends 18:20. Blue evening starts 18:20; set up 18:00, walk 0, drive 30 min and a margin of 8 min -> leave 17:22.
        let a = stop("a", day: 0, .goldenEvening)
        let b = stop("b", day: 0, .blueEvening, walk: 0)
        let sb = schedule(makeTrip([a, b]), legs: legs(leg(a, b, minutes: 30))).schedule(for: b.id)!
        let freeAt = StandardDay.at(testDay, 18.333)
        #expect(sb.leaveBy == freeAt.addingTimeInterval(-20 * 60 - 30 * 60 - 8 * 60))
        #expect(sb.issues == [.driveDoesNotFit(shortBySeconds: 58 * 60)])
    }

    @Test func outOfOrder() {
        let a = stop("a", day: 0, .night)
        let b = stop("b", day: 0, .goldenMorning)
        let s = schedule(makeTrip([a, b]), legs: legs(leg(a, b, minutes: 30)))
        let sb = s.schedule(for: b.id)!
        #expect(sb.issues.contains(.outOfOrder))
        #expect(sb.issues.contains { if case .driveDoesNotFit = $0 { true } else { false } })
        #expect(s.schedule(for: a.id)!.issues.isEmpty)
    }

    @Test func crossDayDriveIsChecked() {
        let a = stop("a", day: 0, .night)                    // free at 23:10
        let b = stop("b", day: 1, .goldenMorning, walk: 0)   // arrive by 05:52
        let fits = schedule(makeTrip([a, b]), legs: legs(leg(a, b, minutes: 300)))
        #expect(fits.schedule(for: b.id)!.issues.isEmpty)
        let long = schedule(makeTrip([a, b]), legs: legs(leg(a, b, minutes: 7 * 60)))
        let sb = long.schedule(for: b.id)!
        let freeAt = StandardDay.at(testDay, 20.167).addingTimeInterval(3 * 3600)
        let expected = freeAt.timeIntervalSince(sb.leaveBy!)
        #expect(expected > 0)
        #expect(sb.issues == [.driveDoesNotFit(shortBySeconds: expected)])
        #expect(sb.leaveBy! < freeAt)
    }

    @Test func missingLegIsEstimated() {
        let a = stop("a", day: 0, .goldenMorning, lat: 40, lon: -110)
        let b = stop("b", day: 0, .goldenEvening, lat: 40.2, lon: -110)
        let t = makeTrip([a, b])
        let s = schedule(t).schedule(for: b.id)!
        #expect(s.issues == [.driveEstimated])
        #expect(s.legFromPrevious?.isEstimate == true)
        #expect(s.leaveBy != nil)
        // An estimated issue does not count as a conflict.
        #expect(schedule(t).issueCount == 0)
    }

    @Test func missingWindow() {
        let a = stop("a", day: 0, .goldenEvening)
        let t = makeTrip([a])
        let s = schedule(t, windows: [:]).schedule(for: a.id)!
        #expect(s.window == nil && s.setUpBy == nil && s.arriveBy == nil && s.leaveBy == nil)
        #expect(s.issues == [.windowMissing])
    }

    @Test func tripOrderIsDayMajor() {
        let a = stop("a", day: 1, .goldenMorning)
        let b = stop("b", day: 0, .goldenEvening)
        let s = schedule(makeTrip([a, b]))
        #expect(s.stops.map(\.stopID) == [b.id, a.id])
    }
}

@Suite struct Ordering {
    @Test func sunsetBeforeSunriseGetsASuggestion() {
        let sunset = stop("sunset", day: 0, .goldenEvening, lat: 40, lon: -110)
        let sunrise = stop("sunrise", day: 0, .goldenMorning, lat: 40.3, lon: -110)
        let t = makeTrip([sunset, sunrise], days: 1)
        let l = legs(leg(sunset, sunrise, minutes: 40), leg(sunrise, sunset, minutes: 40))
        let w = standardWindows(t)
        let suggestions = scheduler.suggestOrdering(trip: t, start: nil, windows: w, legs: l)
        #expect(suggestions.count == 1)
        let s = suggestions[0]
        #expect(s.dayIndex == 0)
        #expect(s.order == [sunrise.id, sunset.id])
        #expect(s.issuesBefore > s.issuesAfter)
        #expect(s.issuesAfter == 0)
        // Estimates work when legs are missing.
        #expect(scheduler.suggestOrdering(trip: t, start: nil, windows: w, legs: [:]).count == 1)
        // The trip itself is untouched.
        #expect(t.stops.map(\.id) == [sunset.id, sunrise.id])
    }

    @Test func alreadyGoodDayGetsNone() {
        let sunrise = stop("sunrise", day: 0, .goldenMorning)
        let sunset = stop("sunset", day: 0, .goldenEvening, lat: 40.3)
        func suggest(_ t: Trip) -> [OrderingSuggestion] { scheduler.suggestOrdering(trip: t, start: nil, windows: standardWindows(t), legs: [:]) }
        #expect(suggest(makeTrip([sunrise, sunset], days: 1)).isEmpty)
        #expect(suggest(makeTrip([sunrise], days: 1)).isEmpty)
        #expect(suggest(makeTrip([], days: 1)).isEmpty)
    }

    @Test func otherDaysAreNotRearranged() {
        let a = stop("a", day: 0, .goldenMorning)
        let b = stop("b", day: 1, .goldenEvening)
        let c = stop("c", day: 1, .goldenMorning, lat: 40.2)
        let t = makeTrip([a, b, c])
        let suggestions = scheduler.suggestOrdering(trip: t, start: nil, windows: standardWindows(t), legs: [:])
        #expect(suggestions.map(\.dayIndex) == [1])
        #expect(suggestions[0].order == [c.id, b.id])
    }

    @Test func legPairsCoverCurrentAndSuggested() {
        let sunset = stop("sunset", day: 0, .goldenEvening)
        let sunrise = stop("sunrise", day: 0, .goldenMorning, lat: 40.3)
        let bad = makeTrip([sunset, sunrise], days: 1)
        #expect(scheduler.legPairsNeeded(for: bad, start: nil, windows: standardWindows(bad))
                == [LegKey(sunset.id, sunrise.id), LegKey(sunrise.id, sunset.id)])
        let good = makeTrip([sunrise, sunset], days: 1)
        #expect(scheduler.legPairsNeeded(for: good, start: nil, windows: standardWindows(good)) == [LegKey(sunrise.id, sunset.id)])
    }

    @Test func legKeyCodable() throws {
        let k = LegKey(UUID(), UUID())
        let data = try JSONEncoder().encode(k)
        #expect(try JSONDecoder().decode(LegKey.self, from: data) == k)
    }
}

@Suite struct SchedulerEdges {
    @Test func emptyTripsAndEmptyDaysNeedNothing() {
        let empty = makeTrip([], days: 3)
        #expect(schedule(empty).stops.isEmpty)
        #expect(scheduler.suggestOrdering(trip: empty, start: nil, windows: [:], legs: [:]).isEmpty)
        #expect(scheduler.legPairsNeeded(for: empty, start: nil, windows: [:]).isEmpty)
        // An empty middle day: the drive is from the last stop before it, over the empty day, to the next one.
        let a = stop("a", day: 0, .goldenEvening)
        let c = stop("c", day: 2, .goldenMorning)
        let t = makeTrip([a, c], days: 3)
        #expect(scheduler.legPairsNeeded(for: t, start: nil, windows: standardWindows(t)) == [LegKey(a.id, c.id)])
        #expect(schedule(t).schedule(for: c.id)?.legFromPrevious != nil)
    }

    @Test func singleStopDaysHaveNothingToReorder() {
        let t = makeTrip([stop("a", day: 0, .goldenEvening), stop("b", day: 1, .goldenMorning)])
        #expect(scheduler.suggestOrdering(trip: t, start: nil, windows: standardWindows(t), legs: [:]).isEmpty)
        #expect(scheduler.legPairsNeeded(for: t, start: nil, windows: standardWindows(t)).count == 1)
    }

    @Test func aStopAfterAPolarNightStopHasNoDriveToFit() {
        // No window for `a` (polar night on day 0 only): the next day's stop has nothing to be free after.
        let a = stop("a", day: 0, .goldenMorning)
        let b = stop("b", day: 1, .goldenMorning)
        let t = makeTrip([a, b])
        let s = schedule(t, windows: standardWindows(t, omit: [a.id]), legs: legs(leg(a, b, minutes: 600)))
        #expect(s.schedule(for: a.id)?.issues == [.windowMissing])
        #expect(s.schedule(for: b.id)?.issues.isEmpty == true)
        #expect(s.schedule(for: b.id)?.leaveBy != nil)
    }

    @Test func stopsWithoutAWindowSortLastInALightFirstOrder() {
        let dark = stop("dark", day: 0, .goldenMorning)
        let evening = stop("evening", day: 0, .goldenEvening)
        let t = makeTrip([dark, evening], days: 1)
        // Neither has a window, so their order is kept (stable) and nothing is suggested.
        #expect(scheduler.suggestOrdering(trip: t, start: nil, windows: [:], legs: [:]).isEmpty)
    }
}

@Suite struct TransferTimingSchedule {
    @Test func eveningBeforeLeavesWhenThePreviousSessionEnds() {
        let a = stop("a", day: 0, .goldenEvening)
        let b = stop("b", day: 1, .goldenMorning, walk: 0)
        let s = schedule(makeTrip([a, b], timings: [1: .eveningBefore]), legs: legs(leg(a, b, minutes: 5 * 60)))
        let sa = s.schedule(for: a.id)!, sb = s.schedule(for: b.id)!
        #expect(sb.leaveBy == sa.window!.end)
        #expect(sb.transferTiming == .eveningBefore)
        #expect(sb.issues.isEmpty)
        #expect(sa.transferTiming == nil)
    }

    @Test func eveningBeforeDoesNotFitWhenTheDriveIsLongerThanTheGap() {
        let a = stop("a", day: 0, .goldenEvening)
        let b = stop("b", day: 1, .goldenMorning, walk: 0)
        let s = schedule(makeTrip([a, b], timings: [1: .eveningBefore]), legs: legs(leg(a, b, minutes: 13 * 60)))
        let sa = s.schedule(for: a.id)!, sb = s.schedule(for: b.id)!
        // It must end a margin (5 min + 78 min) before the arrive-by, not at it.
        let short = sa.window!.end.addingTimeInterval(13 * 3600 + margin(13 * 3600)).timeIntervalSince(sb.arriveBy!)
        #expect(short > 0)
        #expect(sb.issues == [.driveDoesNotFit(shortBySeconds: short)])
        #expect(sb.leaveBy == sa.window!.end)
    }

    @Test func eveningBeforeWithAMissingPreviousWindowHasNoLeaveBy() {
        let a = stop("a", day: 0, .goldenEvening)
        let b = stop("b", day: 1, .goldenMorning, walk: 0)
        let t = makeTrip([a, b], timings: [1: .eveningBefore])
        let sb = schedule(t, windows: standardWindows(t, omit: [a.id]), legs: legs(leg(a, b, minutes: 60))).schedule(for: b.id)!
        #expect(sb.leaveBy == nil)
        #expect(!sb.issues.contains { if case .driveDoesNotFit = $0 { true } else { false } })
    }

    @Test func morningIsTheDefaultAndSameDayDrivesIgnoreTheTiming() {
        let a = stop("a", day: 0, .goldenMorning)
        let b = stop("b", day: 0, .goldenEvening, walk: 0)
        let c = stop("c", day: 1, .goldenMorning, walk: 0)
        let l = legs(leg(a, b, minutes: 20), leg(b, c, minutes: 60))
        let morning = schedule(makeTrip([a, b, c]), legs: l)
        let explicit = schedule(makeTrip([a, b, c], timings: [1: .morning]), legs: l)
        #expect(morning == explicit)
        let sc = morning.schedule(for: c.id)!
        #expect(sc.leaveBy == sc.arriveBy!.addingTimeInterval(-3600 - 660))
        #expect(sc.transferTiming == .morning)
        #expect(morning.schedule(for: b.id)!.transferTiming == nil)
        // A timing keyed to day 0 is harmless.
        #expect(makeTrip([a], timings: [0: .eveningBefore]).transferTiming(intoDay: 0) == .morning)
        let evening = schedule(makeTrip([a, b, c], timings: [1: .eveningBefore]), legs: l)
        #expect(evening.schedule(for: b.id) == morning.schedule(for: b.id))
    }

    @Test func orderingSuggestionsStayConsistentWithTheTiming() {
        let a = stop("a", day: 0, .goldenEvening)
        let b = stop("b", day: 1, .goldenMorning, walk: 0)
        let t = makeTrip([a, b], timings: [1: .eveningBefore])
        let l = legs(leg(a, b, minutes: 13 * 60))
        let w = standardWindows(t)
        #expect(schedule(t, legs: l).issueCount == 1)
        #expect(scheduler.suggestOrdering(trip: t, start: nil, windows: w, legs: l).isEmpty)
        #expect(scheduler.legPairsNeeded(for: t, start: nil, windows: w) == [LegKey(a.id, b.id)])
    }
}

// MARK: - E8: a flexible stop that opens a day is timed from its own day

@Suite struct FlexibleOpeners {
    /// Day 0 ends at `a` (a sunset stop, free 18:20). Day 1 opens with a fuel stop (20 min), then `b` (a sunset stop, no walk).
    private func fuelTrip(timings: [Int: TransferTiming] = [:]) -> (Trip, Stop, Stop, Stop) {
        let a = stop("a", day: 0, .goldenEvening)
        let fuel = stop("fuel", day: 1, .goldenMorning, lat: 40.5, kind: .waypoint, dwell: 20)
        let b = stop("b", day: 1, .goldenEvening, lat: 40.6, walk: 0)
        return (makeTrip([a, fuel, b], timings: timings), a, fuel, b)
    }

    @Test func aFuelStopThatOpensADayIsTimedBackFromTheNextBoundStopOfItsDay() {
        let (t, a, fuel, b) = fuelTrip()
        let s = schedule(t, legs: legs(leg(a, fuel, minutes: 126), leg(fuel, b, minutes: 25)))
        let sa = s.schedule(for: a.id)!, sf = s.schedule(for: fuel.id)!, sb = s.schedule(for: b.id)!
        let day1 = testDay.adding(days: 1)
        // b: window 17:30, set up 17:10, walk 0: park by 17:10; 25 min drive, margin 5 + 2.5 min: leave by 16:37:30.
        #expect(sb.arriveBy == StandardDay.at(day1, 17.0 + 10.0 / 60))
        #expect(sb.leaveBy == sb.arriveBy!.addingTimeInterval(-(25 * 60 + 450)))
        // fuel: it must be left by b's leave-by, so it is arrived at 20 min before that; its own leave-by is that minus
        // the 126 min drive and its margin (5 min + 12 min 36 s).
        #expect(sf.arriveBy == sb.leaveBy!.addingTimeInterval(-20 * 60))
        #expect(sf.safetyMargin == margin(126 * 60))
        #expect(sf.leaveBy == sf.arriveBy!.addingTimeInterval(-(126 * 60 + margin(126 * 60))))
        // And it is Friday's drive: after the previous stop frees you, not chained from it.
        #expect(sf.leaveBy! > sa.departAt!.addingTimeInterval(12 * 3600))
        #expect(sf.leaveBy! > day1.start(in: utc))
        #expect(sf.transferTiming == .morning)
        #expect(sf.issues.isEmpty && sb.issues.isEmpty)
        #expect(sf.leaveRule == .flexible && sf.spareSeconds == nil)
        // The leave for b has nothing to compare with: the fuel stop was timed from it.
        #expect(sb.leaveRule == .afterOvernight && sb.spareSeconds == nil)
    }

    @Test func theOldChainPutThatDriveOnTheEveningBefore() {
        // What the fix removes: leave-by = the previous day's free time.
        let (t, a, fuel, b) = fuelTrip()
        let sf = schedule(t, legs: legs(leg(a, fuel, minutes: 126), leg(fuel, b, minutes: 25))).schedule(for: fuel.id)!
        let aFree = StandardDay.window(.goldenEvening, on: testDay).end
        #expect(sf.leaveBy != aFree)
        #expect(Calendar(identifier: .gregorian).dateComponents(in: utc, from: sf.leaveBy!).day == testDay.adding(days: 1).day)
    }

    @Test func withTheEveningBeforeSettingTheFuelStopFollowsThePreviousStop() {
        let (t, a, fuel, b) = fuelTrip(timings: [1: .eveningBefore])
        let s = schedule(t, legs: legs(leg(a, fuel, minutes: 126), leg(fuel, b, minutes: 25)))
        let sa = s.schedule(for: a.id)!, sf = s.schedule(for: fuel.id)!
        #expect(sf.transferTiming == .eveningBefore)
        #expect(sf.leaveBy == sa.departAt)
        #expect(sf.arriveBy == sa.departAt!.addingTimeInterval(126 * 60))
        #expect(sf.safetyMargin == 0 && sf.leaveRule == .flexible)
    }

    @Test func aStopAfterAnOvernightLodgingReportsTheMorningRuleWhateverTheSetting() {
        let hotel = stop("hotel", day: 0, .goldenEvening, lat: 40.2, kind: .lodging)
        let b = stop("b", day: 1, .goldenMorning, lat: 40.4, walk: 0)
        let t = makeTrip([hotel, b], timings: [1: .eveningBefore])
        let sb = schedule(t, legs: legs(leg(hotel, b, minutes: 60))).schedule(for: b.id)!
        #expect(sb.transferTiming == .morning)
        #expect(sb.leaveBy == sb.arriveBy!.addingTimeInterval(-(3600 + margin(3600))))
        // With a lodging that frees you (dwell), the evening setting is real and is reported.
        let day = stop("day", day: 0, .goldenEvening, lat: 40.2, kind: .lodging, dwell: 30, fixed: "15:00")
        let t2 = makeTrip([day, b], timings: [1: .eveningBefore])
        #expect(schedule(t2, legs: legs(leg(day, b, minutes: 60))).schedule(for: b.id)!.transferTiming == .eveningBefore)
    }

    @Test func twoFlexibleStopsAtTheStartOfADayAreTimedBackInTurn() {
        let a = stop("a", day: 0, .goldenEvening)
        let coffee = stop("coffee", day: 1, .goldenMorning, lat: 40.4, kind: .waypoint, dwell: 15)
        let fuel = stop("fuel", day: 1, .goldenMorning, lat: 40.5, kind: .waypoint, dwell: 20)
        let b = stop("b", day: 1, .goldenEvening, lat: 40.6, walk: 0)
        let s = schedule(makeTrip([a, coffee, fuel, b]), legs: legs(leg(a, coffee, minutes: 60), leg(coffee, fuel, minutes: 30), leg(fuel, b, minutes: 25)))
        let sc = s.schedule(for: coffee.id)!, sf = s.schedule(for: fuel.id)!, sb = s.schedule(for: b.id)!
        #expect(sf.arriveBy == sb.leaveBy!.addingTimeInterval(-20 * 60))
        #expect(sf.leaveBy == sf.arriveBy!.addingTimeInterval(-(30 * 60 + margin(1800))))
        #expect(sc.arriveBy == sf.leaveBy!.addingTimeInterval(-15 * 60))
        #expect(sc.leaveBy == sc.arriveBy!.addingTimeInterval(-(3600 + margin(3600))))
        #expect(s.issueCount == 0)
    }

    @Test func aFlexibleStopFollowingALightStopOfTheSameDayStillFollowsIt() {
        let a = stop("a", day: 0, .goldenMorning)
        let w = stop("w", day: 0, .goldenMorning, lat: 40.1, kind: .waypoint, dwell: 10)
        let s = schedule(makeTrip([a, w]), legs: legs(leg(a, w, minutes: 30))).schedule(for: w.id)!
        #expect(s.leaveBy == StandardDay.window(.goldenMorning, on: testDay).end)
        #expect(s.transferTiming == nil && s.departAt != nil)
    }

    @Test func aDayWithNothingBoundToAnchorTheOpenerHasNoTimes() {
        let a = stop("a", day: 0, .goldenEvening)
        let fuel = stop("fuel", day: 1, .goldenMorning, lat: 40.5, kind: .waypoint, dwell: 20)
        let sf = schedule(makeTrip([a, fuel]), legs: legs(leg(a, fuel, minutes: 126))).schedule(for: fuel.id)!
        #expect(sf.leaveBy == nil && sf.arriveBy == nil && sf.departAt == nil)
        #expect(sf.legFromPrevious?.seconds == 126 * 60 && sf.leaveRule == .flexible)
        #expect(sf.issues.isEmpty)
    }

    @Test func aTimedBackOpenerStillChecksThatYouCanLeaveThePreviousStopInTime() {
        // a (night session) frees you 23:10 on day 0. b is due 06:12 - 20 - 0 = 05:52 on day 1; b's leave-by is 05:19:30, the fuel stop
        // is arrived at by 04:59:30, and a 6 h drive with its 41 min margin means leaving by 22:18:30, before a frees you.
        let a = stop("a", day: 0, .night)
        let fuel = stop("fuel", day: 1, .goldenMorning, lat: 40.5, kind: .waypoint, dwell: 20)
        let b = stop("b", day: 1, .goldenMorning, lat: 40.6, walk: 0)
        let s = schedule(makeTrip([a, fuel, b]), legs: legs(leg(a, fuel, minutes: 6 * 60), leg(fuel, b, minutes: 25)))
        let sf = s.schedule(for: fuel.id)!
        let free = s.schedule(for: a.id)!.departAt!
        #expect(sf.leaveBy! < free)
        #expect(sf.issues == [.driveDoesNotFit(shortBySeconds: free.timeIntervalSince(sf.leaveBy!))])
    }

    @Test func aFlexibleFirstStopLeavesTheStartPlaceByTheLatestTimeThatStillMakesTheNextStop() {
        let home = makePlace("home")
        let fuel = stop("fuel", day: 0, .goldenMorning, lat: 40.1, kind: .waypoint, dwell: 10)
        let b = stop("b", day: 0, .goldenMorning, lat: 40.2, walk: 0)
        let s = schedule(makeTrip([fuel, b], start: home), start: home, legs: legs(startLeg(home, fuel, minutes: 40), leg(fuel, b, minutes: 20)))
        let sf = s.schedule(for: fuel.id)!, sb = s.schedule(for: b.id)!
        #expect(sf.arriveBy == sb.leaveBy!.addingTimeInterval(-10 * 60))
        #expect(sf.leaveBy == sf.arriveBy!.addingTimeInterval(-(40 * 60 + margin(2400))))
        #expect(sf.fromStart)
    }
}
