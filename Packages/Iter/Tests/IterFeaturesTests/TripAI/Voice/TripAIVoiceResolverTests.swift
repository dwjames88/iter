import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
@testable import IterFeatures

/// Brief 3.3's resolution rules, with "now" pinned on both sides of every boundary: the minute a day ends, the night between two days, a
/// trip that ended yesterday, two trips today, the device's zone. Ambiguity is asked about, never guessed (W11).
@Suite struct TripAIVoiceResolverTests {
    typealias F = TripAIVoiceFixture
    let montana = F.montanaTrip

    // MARK: Which trip

    @Test func aRunningTripWinsOverTodaysPinnedTrip() {
        let pinned = F.trip(2, "Alpha", F.day(6, 12), days: 1, pinned: true)
        let later = F.trip(3, "Glacier Week", F.day(7, 1), days: 5)
        #expect(VoiceResolver.tripNow([pinned, later], running: later.id, today: F.day(6, 12)) == .trip(TripPick(trip: later, basis: .running)))
        #expect(VoiceResolver.tripAny([pinned, later], running: later.id, today: F.day(6, 12)) == .trip(TripPick(trip: later, basis: .running)))
    }

    @Test func aRunningIDThatIsNoLongerATripIsPassedOver() {
        #expect(VoiceResolver.tripNow([montana], running: F.id(99), today: F.day(6, 12)) == .trip(TripPick(trip: montana, basis: .dated)))
    }

    /// "Today" is the device's: at 00:30 Mountain it is Sunday in Denver and still Saturday in Spokane's zone.
    @Test func todayIsTheDevicesDay() {
        #expect(F.context(F.sunday0030).today == F.day(6, 13))
        #expect(F.context(F.sunday0030, zone: F.pacific).today == F.day(6, 12))
        #expect(VoiceResolver.dayIndex(.today, trip: montana, today: F.context(F.sunday0030, zone: F.pacific).today) == .day(index: 0, date: F.day(6, 12)))
    }

    /// The minute a day ends: 11:59:59 PM is still day 1 (index 0), midnight is day 2; so "tonight" moves to the second night at midnight
    /// (the brief's calendar rule, kept: see TC10A-NOTES "ours").
    @Test func theMinuteADayEnds() {
        let before = F.context(F.saturdayLastSecond).today, after = F.context(F.sundayMidnight).today
        #expect(VoiceResolver.dayIndex(.today, trip: montana, today: before) == .day(index: 0, date: F.day(6, 12)))
        #expect(VoiceResolver.dayIndex(.today, trip: montana, today: after) == .day(index: 1, date: F.day(6, 13)))
        #expect(VoiceResolver.dayIndex(.tomorrow, trip: montana, today: before) == .day(index: 1, date: F.day(6, 13)))
        #expect(VoiceResolver.dayIndex(.tomorrow, trip: montana, today: after) == .afterTrip(ends: F.day(6, 13)))
    }

    /// The trip's last second is under way; a second later it ended yesterday, and nothing is under way or coming.
    @Test func aTripThatEndedYesterday() {
        let last = F.context(F.sundayLastSecond).today, next = F.context(F.mondayMidnight).today
        #expect(VoiceResolver.tripNow([montana], running: nil, today: last) == .trip(TripPick(trip: montana, basis: .dated)))
        #expect(VoiceResolver.tripNow([montana], running: nil, today: next) == .none(.noneComing))
        #expect(VoiceResolver.tripForDay([montana], running: nil, today: next, day: .tomorrow) == .none(.noneComing))
        // A trip question with no date still finds the one trip, past as it is (row 4: "Summarize my trip").
        #expect(VoiceResolver.tripAny([montana], running: nil, today: next) == .trip(TripPick(trip: montana, basis: .only)))
    }

    @Test func twoTripsTodayThePinnedOneIsChosen() {
        let long = F.trip(2, "Alpha", F.day(6, 10), days: 5)
        let pinned = TripSummaryFacts(id: montana.id, name: montana.name, startDay: montana.startDay, dayCount: 2, isPinned: true)
        #expect(VoiceResolver.tripNow([long, pinned], running: nil, today: F.day(6, 12)) == .trip(TripPick(trip: pinned, basis: .dated)))
    }

    /// Two trips today and nothing to say which: Siri asks, the earlier start first; the 3.3 order is the list's order, not a guess.
    @Test func twoTripsTodayWithNoPinAreAskedAbout() {
        let long = F.trip(2, "Alpha", F.day(6, 10), days: 5)
        #expect(VoiceResolver.tripNow([montana, long], running: nil, today: F.day(6, 12)) == .ask([long, montana]))
        #expect(VoiceResolver.tripAny([montana, long], running: nil, today: F.day(6, 12)) == .ask([long, montana]))
    }

    @Test func twoPinnedTripsTodayAreAskedAboutPinnedFirst() {
        let a = F.trip(2, "Alpha", F.day(6, 12), days: 1, pinned: true), b = F.trip(3, "Bravo", F.day(6, 11), days: 3, pinned: true)
        #expect(VoiceResolver.tripNow([montana, a, b], running: nil, today: F.day(6, 12)) == .ask([b, a, montana]))
    }

    @Test func aListHoldsAtMostFive() {
        let trips = (2...8).map { F.trip($0, "Trip \($0)", F.day(6, 4 + $0), days: 20) }
        #expect(VoiceResolver.tripNow(trips, running: nil, today: F.day(6, 20)) == .ask(Array(trips.prefix(5))))
    }

    @Test func noTripsAtAll() {
        #expect(VoiceResolver.tripNow([], running: nil, today: F.day(6, 12)) == .none(.noTrips))
        #expect(VoiceResolver.tripForDay([], running: nil, today: F.day(6, 12), day: .tomorrow) == .none(.noTrips))
        #expect(VoiceResolver.tripAny([], running: nil, today: F.day(6, 12)) == .none(.noTrips))
    }

    /// Before the trip: nothing is under way today, the next trip is named, and a later day is asked of the next trip (3.3 rule 3).
    @Test func beforeTheTrip() {
        let today = F.context(F.juneFirstNoon).today
        #expect(VoiceResolver.tripNow([montana], running: nil, today: today) == .none(.notUnderWay(next: montana)))
        #expect(VoiceResolver.tripForDay([montana], running: nil, today: today, day: .today) == .none(.notUnderWay(next: montana)))
        #expect(VoiceResolver.tripForDay([montana], running: nil, today: today, day: .tomorrow) == .trip(TripPick(trip: montana, basis: .next)))
        #expect(VoiceResolver.dayIndex(.tomorrow, trip: montana, today: today) == .beforeTrip(starts: F.day(6, 12)))
        #expect(VoiceResolver.tripForDay([montana], running: nil, today: F.day(6, 11), day: .tomorrow)
                == .trip(TripPick(trip: montana, basis: .dated)))
    }

    /// Ours: on the last day of one trip, "tomorrow" is the trip that starts tomorrow, not "no day tomorrow" (today's trip is found first
    /// only when no trip holds the asked day).
    @Test func tomorrowOnTheLastDayFindsTheTripThatStartsTomorrow() {
        let next = F.trip(2, "Glacier Week", F.day(6, 14), days: 3)
        #expect(VoiceResolver.tripForDay([montana, next], running: nil, today: F.day(6, 13), day: .tomorrow)
                == .trip(TripPick(trip: next, basis: .dated)))
        #expect(VoiceResolver.tripForDay([montana, next], running: nil, today: F.day(6, 13), day: .today)
                == .trip(TripPick(trip: montana, basis: .dated)))
        #expect(VoiceResolver.tripForDay([montana], running: nil, today: F.day(6, 13), day: .tomorrow)
                == .trip(TripPick(trip: montana, basis: .dated)))
    }

    @Test func aTripWithNoDateFindsTheOneUpcomingTripElseAsks() {
        let past = F.trip(2, "Canyon Country", F.day(12, 8, 2026), days: 4)
        let glacier = F.trip(3, "Glacier Week", F.day(7, 1), days: 5)
        let today = F.day(6, 1)
        #expect(VoiceResolver.tripAny([past, montana], running: nil, today: today) == .trip(TripPick(trip: montana, basis: .only)))
        #expect(VoiceResolver.tripAny([glacier, past, montana], running: nil, today: today) == .ask([montana, glacier]))
        #expect(VoiceResolver.tripAny([montana, past], running: nil, today: F.day(8, 1)) == .ask([montana, past]))
    }

    @Test func theAskedDayAgainstTheTrip() {
        #expect(VoiceResolver.dayIndex(.today, trip: montana, today: F.day(6, 12)) == .day(index: 0, date: F.day(6, 12)))
        #expect(VoiceResolver.dayIndex(.dayAfter, trip: montana, today: F.day(6, 11)) == .day(index: 1, date: F.day(6, 13)))
        #expect(VoiceResolver.dayIndex(.dayAfter, trip: montana, today: F.day(6, 12)) == .afterTrip(ends: F.day(6, 13)))
        #expect(VoiceResolver.dayIndex(.today, trip: montana, today: F.day(6, 11)) == .beforeTrip(starts: F.day(6, 12)))
    }

    // MARK: Which stop

    /// The fixture's schedule is E25's (PLAN 2.8.2's vectors), so the stop tests below rest on the real scheduler.
    @Test func theSampleScheduleIsE25s() throws {
        let sample = CostsPreviewData.montana(), schedule = F.schedule(sample)
        #expect(sample.stopIDs.map { schedule.schedule(for: $0)?.arriveBy }
                == [F.arriveLogan, F.arriveLodge, F.arriveLibby, F.arriveSandpoint, F.arriveSpokane])
        #expect(schedule.schedule(for: sample.stopIDs[1])?.leaveBy == F.leaveLogan)
        #expect(schedule.schedule(for: sample.stopIDs[2])?.leaveBy == F.leaveLodge)
    }

    @Test func atOnePMTheNextStopIsTheLodge() {
        let sample = CostsPreviewData.montana()
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: F.schedule(sample), trip: sample.trip, today: F.day(6, 12),
                                       now: Date(timeIntervalSince1970: F.saturday1300)) == .stop(sample.stopIDs[1]))
    }

    /// At the arrival's own second Logan Pass is still next ("at or after now"); one second later the lodge is.
    @Test func theArrivalSecondIsStillNext() {
        let sample = CostsPreviewData.montana(), schedule = F.schedule(sample)
        let at = Date(timeIntervalSince1970: F.saturday1145)
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: schedule, trip: sample.trip, today: F.day(6, 12), now: at)
                == .stop(sample.stopIDs[0]))
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: schedule, trip: sample.trip, today: F.day(6, 12),
                                       now: at.addingTimeInterval(1)) == .stop(sample.stopIDs[1]))
    }

    @Test func afterTheDaysLastArrivalTheDayIsDone() {
        let sample = CostsPreviewData.montana()
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: F.schedule(sample), trip: sample.trip, today: F.day(6, 12),
                                       now: Date(timeIntervalSince1970: F.saturday1515)) == .doneForToday)
    }

    /// The night between the two days: at 00:30 the device's day is Sunday, so the next stop is Libby, Sunday's first.
    @Test func afterMidnightTheNextStopIsTheNewDaysFirst() {
        let sample = CostsPreviewData.montana()
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: F.schedule(sample), trip: sample.trip, today: F.context(F.sunday0030).today,
                                       now: Date(timeIntervalSince1970: F.sunday0030)) == .stop(sample.stopIDs[2]))
    }

    @Test func goesNextStopWinsAndADayOutsideTheTripHasNone() {
        let sample = CostsPreviewData.montana(), schedule = F.schedule(sample)
        let spokane = sample.stopIDs[4]
        #expect(VoiceResolver.nextStop(runningNext: spokane, schedule: schedule, trip: sample.trip, today: F.day(6, 12),
                                       now: Date(timeIntervalSince1970: F.saturday0730)) == .stop(spokane))
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: schedule, trip: sample.trip, today: F.day(6, 14),
                                       now: Date(timeIntervalSince1970: F.mondayMidnight)) == .notADay)
    }

    /// A stop with neither time is passed over; a day whose stops have none says so; a leave-by alone is a time.
    @Test func untimedStops() {
        let place = Place(name: "Logan Pass", coordinate: Coordinate(latitude: 48.69627, longitude: -113.71811), timeZoneIdentifier: "America/Denver",
                          category: .landscape, origin: .user)
        let first = Stop(id: F.id(11), place: place, dayIndex: 0, session: .goldenMorning, kind: .waypoint)
        let second = Stop(id: F.id(12), place: place, dayIndex: 0, session: .goldenMorning, kind: .waypoint)
        let trip = Trip(name: "Montana Loop", startDay: F.day(6, 12), dayCount: 2, stops: [first, second])
        func timing(_ stop: Stop, leaveBy: Date?) -> StopSchedule {
            StopSchedule(stopID: stop.id, window: nil, setUpBy: nil, arriveBy: nil, leaveBy: leaveBy, legFromPrevious: nil, walkInKnown: false,
                         issues: [])
        }
        let now = Date(timeIntervalSince1970: F.saturday1300)
        let none = TripSchedule(stops: [timing(first, leaveBy: nil), timing(second, leaveBy: nil)])
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: none, trip: trip, today: F.day(6, 12), now: now) == .noTimes)
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: none, trip: trip, today: F.day(6, 13), now: now) == .doneForToday)
        let one = TripSchedule(stops: [timing(first, leaveBy: nil), timing(second, leaveBy: now)])
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: one, trip: trip, today: F.day(6, 12), now: now) == .stop(second.id))
    }

    // MARK: Which place

    /// Three places answer to "Whitefish": a list, least detour first; never a guess.
    @Test func threeWhitefishGiveAList() {
        let town = AddStopCandidate(id: "a", name: "Whitefish", locality: "Montana", dayIndex: 1, detour: .estimated(minutes: 14))
        let lake = AddStopCandidate(id: "b", name: "Whitefish Lake", locality: "Montana", dayIndex: 0, detour: .onTheWay)
        let bay = AddStopCandidate(id: "c", name: "Whitefish Bay", locality: "Wisconsin", dayIndex: 1, detour: .routed(minutes: 900, distance: VoiceDistance(tenthsOfMiles: 9_000, tenthsOfKilometers: 14_484)))
        #expect(VoiceResolver.place([town, bay, lake]) == .ask([lake, town, bay]))
        #expect(VoiceResolver.place([town]) == .one(town))
        #expect(VoiceResolver.place([]) == .none)
    }

    @Test func sevenPlacesAreCutToFiveAndOnePlaceFoundTwiceIsOne() {
        let places = (1...7).map { AddStopCandidate(id: "p\($0)", name: "Stop \(8 - $0)", locality: nil, dayIndex: 0, detour: .estimated(minutes: 10)) }
        #expect(VoiceResolver.place(places) == .ask(Array(places.reversed().prefix(5))))
        #expect(VoiceResolver.place([places[0], places[0]]) == .one(places[0]))
    }

    // MARK: What an addition raises

    @Test func onlyNewKindsAreRaisedInDesignOrder() {
        let before: [DayPaneFlag] = [.overDrivingLimit(minutes: 480)]
        let after: [DayPaneFlag] = [.arrivesAfterLatest(LocalTime(hour: 22, minute: 0)), .overDrivingLimit(minutes: 480), .drivesEstimated(fuelRangeNotChecked: true),
                                    .doesNotFit]
        #expect(VoiceResolver.raised(before: before, after: after) == [.doesNotFit, .arrivesAfterLatest(LocalTime(hour: 22, minute: 0))])
        #expect(VoiceResolver.raised(before: after, after: after).isEmpty)
    }

    /// A second range warning on a day that had one is raised: two range warnings are two lines (DESIGN 2.5; REVIEW-TC10A N7).
    @Test func aSecondRangeWarningIsRaised() {
        let first = DayPaneFlag.noFuelStop(.measured(tenths: 3124), range: 290, unit: .miles, refill: .fuel)
        let second = DayPaneFlag.noFuelStop(.measured(tenths: 2961), range: 290, unit: .miles, refill: .fuel)
        #expect(VoiceResolver.raised(before: [first], after: [first, second]) == [second])
        #expect(VoiceResolver.raised(before: [first], after: [first]).isEmpty)
        // A changed figure with no new line raises nothing; a new line whose twin moved is still one warning.
        #expect(VoiceResolver.raised(before: [first], after: [second]).isEmpty)
    }
}
