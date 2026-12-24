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
        let town = AddStopCandidate(id: "a", name: "Whitefish", locality: "Montana", dayIndex: 1, detourMinutes: 14, figureLine: "about 14 minutes more")
        let lake = AddStopCandidate(id: "b", name: "Whitefish Lake", locality: "Montana", dayIndex: 0, detourMinutes: 0, figureLine: "On the way")
        let bay = AddStopCandidate(id: "c", name: "Whitefish Bay", locality: "Wisconsin", dayIndex: 1, detourMinutes: 900,
                                   figureLine: "15 hours more, 900.0 miles more")
        #expect(VoiceResolver.place([town, bay, lake]) == .ask([lake, town, bay]))
        #expect(VoiceResolver.place([town]) == .one(town))
        #expect(VoiceResolver.place([]) == .none)
    }

    @Test func sevenPlacesAreCutToFiveAndOnePlaceFoundTwiceIsOne() {
        let places = (1...7).map { AddStopCandidate(id: "p\($0)", name: "Stop \(8 - $0)", locality: nil, dayIndex: 0, detourMinutes: 10, figureLine: "about 10 minutes more") }
        #expect(VoiceResolver.place(places) == .ask(Array(places.reversed().prefix(5))))
        #expect(VoiceResolver.place([places[0], places[0]]) == .one(places[0]))
    }

    // MARK: D1, a day no trip holds

    /// REVIEW-11 D1: several trips are under way today, none pinned, and none holds the asked day: nothing is asked ("Which trip?" would
    /// be followed by "no day tomorrow" whichever he chose); the answer says so. A trip that does hold the asked day is still asked about
    /// when several do; a pin still settles today's.
    @Test func noTripHoldsTheAskedDayIsSaidNotAskedAbout() {
        let alpha = F.trip(2, "Alpha", F.day(6, 10), days: 3), bravo = F.trip(3, "Bravo", F.day(6, 12), days: 1)   // both end Saturday
        #expect(VoiceResolver.tripForDay([alpha, bravo], running: nil, today: F.day(6, 12), day: .tomorrow) == .none(.noTripHoldsDay(.tomorrow)))
        #expect(VoiceResolver.tripForDay([alpha, bravo], running: nil, today: F.day(6, 12), day: .dayAfter) == .none(.noTripHoldsDay(.dayAfter)))
        #expect(VoiceText.empty(.noTripHoldsDay(.tomorrow), context: F.context(F.saturday0730)) == "None of your trips under way has a day tomorrow.")
        // A pin settles it as before (its sentence is the trip's "no day tomorrow"); today's question is the trips' own list.
        let pinned = TripSummaryFacts(id: alpha.id, name: alpha.name, startDay: alpha.startDay, dayCount: 3, isPinned: true)
        #expect(VoiceResolver.tripForDay([pinned, bravo], running: nil, today: F.day(6, 12), day: .tomorrow) == .trip(TripPick(trip: pinned, basis: .dated)))
        #expect(VoiceResolver.tripForDay([alpha, bravo], running: nil, today: F.day(6, 12), day: .today) == .ask([alpha, bravo]))
        // Two trips that BOTH hold the asked day are asked about, and a trip that holds it alone is the answer.
        let long = F.trip(4, "Charlie", F.day(6, 12), days: 4), longer = F.trip(5, "Delta", F.day(6, 11), days: 5)
        #expect(VoiceResolver.tripForDay([alpha, long, longer], running: nil, today: F.day(6, 12), day: .tomorrow) == .ask([longer, long]))
        #expect(VoiceResolver.tripForDay([alpha, long], running: nil, today: F.day(6, 12), day: .dayAfter) == .trip(TripPick(trip: long, basis: .dated)))
    }

    // MARK: D2, a trip in another zone than the device

    /// REVIEW-11 D2, DESIGN 3.3 kept ("today" is the device's day): a device in New York at 1:00 AM Sunday is where a trip in Pacific time
    /// has 10:00 PM Saturday. The next stop is read against the device's Sunday, so Sunday's first stop is next and the stop still ahead
    /// tonight on the trip's own clock (11:30 PM Mountain) is passed over. Pinned, not changed.
    @Test func aDeviceInAnotherZoneReadsItsOwnToday() {
        let newYork = TimeZone(identifier: "America/New_York")!
        let now = Date(timeIntervalSince1970: F.sundayMidnight.advanced(by: -3_600))   // Sat 11:00 PM Mountain, 10:00 PM Pacific, 1:00 AM New York
        let today = F.context(now.timeIntervalSince1970, zone: newYork).today
        #expect(today == F.day(6, 13))
        let place = Place(name: "Logan Pass", coordinate: Coordinate(latitude: 48.69627, longitude: -113.71811), timeZoneIdentifier: "America/Denver",
                          category: .landscape, origin: .user)
        let tonight = Stop(id: F.id(21), place: place, dayIndex: 0, session: .goldenMorning, kind: .waypoint)
        let sunday = Stop(id: F.id(22), place: place, dayIndex: 1, session: .goldenMorning, kind: .waypoint)
        let trip = Trip(name: "Montana Loop", startDay: F.day(6, 12), dayCount: 2, stops: [tonight, sunday])
        func timing(_ stop: Stop, at: Date) -> StopSchedule {
            StopSchedule(stopID: stop.id, window: nil, setUpBy: nil, arriveBy: at, leaveBy: nil, legFromPrevious: nil, walkInKnown: false, issues: [])
        }
        let schedule = TripSchedule(stops: [timing(tonight, at: now.addingTimeInterval(1_800)), timing(sunday, at: Date(timeIntervalSince1970: F.sundayMidnight.advanced(by: 32_400)))])
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: schedule, trip: trip, today: today, now: now) == .stop(sunday.id))
        // On the trip's own day (the device in Mountain time), the stop ahead tonight is next.
        let own = F.context(now.timeIntervalSince1970).today
        #expect(own == F.day(6, 12))
        #expect(VoiceResolver.nextStop(runningNext: nil, schedule: schedule, trip: trip, today: own, now: now) == .stop(tonight.id))
        // The sentence the sample gives from that device: Sunday morning's drive, not tonight's.
        let libby = NextMoveFacts(tripName: "Montana Loop", from: "Lodge at Whitefish Lake", to: "Libby", leave: VoiceTime(F.leaveLodge, zone: F.mountain),
                                  leaveWord: .at, driveMinutes: 97, distance: F.toLibby, arrive: VoiceTime(F.arriveLibby, zone: F.mountain, isAbout: true),
                                  isEstimate: false)
        #expect(F.plain(VoiceText.nextMove(libby, context: F.context(now.timeIntervalSince1970, zone: newYork)))
                == "Leave Lodge at Whitefish Lake at 8:00 AM Mountain Time for Libby: 1 hour 37 minutes, 89.6 miles, arrive about 9:37 AM Mountain Time.")
    }
}

/// C4 (REVIEW-11): the resolver's trip order is the library's, read from the library model itself.
@MainActor
@Suite struct TripAIVoiceTripOrderTests {
    typealias F = TripAIVoiceFixture

    /// `VoiceResolver.upcoming` and `past` against `LibraryModel.trips` (upcoming by start, name and id, then past, newest first), for a
    /// library of upcoming, running, ended and same-day trips, on the library's own clock and zone.
    @Test func theResolversOrderIsTheLibrarys() throws {
        let f = try LibraryFixture()
        let denver = TimeZone(identifier: "America/Denver")!
        let today = LocalDay(AppContainer.testNow, in: denver)
        _ = f.model.createTrip(name: "Old", startDay: today.adding(days: -40), dayCount: 2)
        _ = f.model.createTrip(name: "Older", startDay: today.adding(days: -90), dayCount: 1)
        _ = f.model.createTrip(name: "Running", startDay: today.adding(days: -1), dayCount: 4)
        _ = f.model.createTrip(name: "Soon", startDay: today.adding(days: 3), dayCount: 2)
        _ = f.model.createTrip(name: "Alpha", startDay: today.adding(days: 3), dayCount: 5)
        _ = f.model.createTrip(name: "Later", startDay: today.adding(days: 30), dayCount: 2)
        _ = f.model.createTrip(name: "Ended yesterday", startDay: today.adding(days: -3), dayCount: 3)
        let facts = f.model.trips.map(TripSummaryFacts.init)
        #expect(facts.count >= 7)
        let ours = VoiceResolver.upcoming(facts, today: today) + VoiceResolver.past(facts, today: today)
        #expect(ours.map(\.id) == f.model.trips.map(\.id), "\(ours.map(\.name)) against \(f.model.trips.map(\.name))")
        #expect(VoiceResolver.upcoming(facts, today: today).first?.id == f.model.nextTrip?.id)
    }
}

