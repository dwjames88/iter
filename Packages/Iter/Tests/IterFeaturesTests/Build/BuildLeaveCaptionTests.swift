import Foundation
import Testing
import IterModel
import IterPlan
@testable import IterFeatures

// DESIGN 4.4 Leave and FLAG-TEXT-INPUTS section 1 (wave 2R, B2 item 3): which caption a Leave row carries about the day's start, decided
// in the value, not the view. Pure: the scheduler's schedule through the layout and the row factory.

private let denver = TimeZone(identifier: "America/Denver")!
private let eightAM = LocalTime(hour: 8, minute: 0)

private func place(_ name: String, _ latitude: Double, _ longitude: Double) -> Place {
    Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: longitude), timeZoneIdentifier: "America/Denver", category: .landscape,
          origin: .user)
}

private func leg(_ a: Place, _ b: Place, minutes: Double) -> Leg {
    Leg(from: a.coordinate, to: b.coordinate, seconds: minutes * 60, meters: 50_000, isEstimate: false)
}

/// The drive rows of a trip planned with the day start `settings`, by the name of the place each arrives at.
private func drives(_ trip: Trip, start: Place, legs: [LegKey: Leg], settings: DaySettings = DaySettings(start: eightAM)) -> [String: BuildDrive] {
    let schedule = Scheduler().schedule(trip: trip, start: start, windows: [:], legs: legs, days: settings)
    let layout = TripDayLayout.make(trip: trip, start: start, schedule: schedule, lights: [:], suggestions: [])
    let rows = BuildRowFactory.rows(layout: layout, context: BuildRowContext(trip: trip, scores: [:], pairFor: [:], states: [:], basis: [:]))
    let names = Dictionary(trip.stops.map { ($0.id, $0.place.name) }, uniquingKeysWith: { first, _ in first })
    return Dictionary(rows.compactMap(\.drive).map { (names[$0.toStopID] ?? "", $0) }, uniquingKeysWith: { first, _ in first })
}

@Suite("Leave captions: Day start and No rest") struct BuildLeaveCaptionTests {
    private let greatFalls = place("Great Falls", 47.50024, -111.30081)
    private let whitefish = place("Whitefish", 48.41107, -114.33763)
    private let libby = place("Libby", 48.38829, -115.556)

    /// SPEC 5.10's Montana as IterPlanTests' `aNightThatEndsAfterTheDayStartLeavesOnArrivalAndFlagsNoRest` has it: Great Falls to the
    /// lodge in `minutes`, then Libby on Sunday.
    private func montana(minutes: Double) -> [String: BuildDrive] {
        let lodge = Stop(place: whitefish, dayIndex: 0, session: .night, kind: .lodging)
        let next = Stop(place: libby, dayIndex: 1, session: .goldenMorning, dwellMinutes: 15, kind: .waypoint)
        let trip = Trip(name: "Montana", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: 2, stops: [lodge, next],
                        startPlaceID: greatFalls.id)
        return drives(trip, start: greatFalls, legs: [LegKey(greatFalls.id, lodge.id): leg(greatFalls, whitefish, minutes: minutes),
                                                     LegKey(lodge.id, next.id): leg(whitefish, libby, minutes: 97)])
    }

    @Test func aLeaveAtTheDaysStartSaysDayStart() {
        // 8:00 sharp on Saturday and on Sunday (the lodge was reached the afternoon before).
        let d = montana(minutes: 300)
        #expect(d["Whitefish"]?.leaveCaption == .dayStart && d["Libby"]?.leaveCaption == .dayStart)
        #expect(d["Libby"]?.dayStart == d["Libby"]?.leaveBy && d["Libby"]?.dayStart != nil)
    }

    @Test func aLeaveWhenThePreviousStopFreesYouAfterTheStartSaysNoRest() {
        // 25 h (90,000 s): in at 9:00 AM on Sunday, an hour after Sunday's start, so Libby is left on arrival, at 9:00 AM.
        let late = montana(minutes: 1500)
        let leave = late["Libby"]
        #expect(leave?.leaveCaption == .noRest && leave?.marginSeconds == 0)
        #expect(shownTime(leave?.leaveBy, in: denver) == "09:00" && shownTime(leave?.dayStart, in: denver) == "08:00")
        // Arriving at 8:00 sharp is not "no rest": the leave is the start. A minute later is.
        #expect(montana(minutes: 1440)["Libby"]?.leaveCaption == .dayStart)
        #expect(montana(minutes: 1441)["Libby"]?.leaveCaption == .noRest)
    }

    @Test func aRunTimedBackFromABoundStopHasNeitherCaption() {
        // IterPlanTests' `aRunTimedBackBecauseThePreviousStopFreesYouLateIsFlaggedByCause`: a hotel reached at 9:00 AM on day 1 (a 25 h
        // drive), then a fuel stop (30 min on, 10 there) and a waypoint due at 10:00. From the hotel the run misses it, so it is timed back
        // to a leave-by of 8:34 AM with a margin: the day carries the flag, the Leave row neither caption.
        let home = place("home", 40.0, -110)
        let hotel = Stop(place: place("hotel", 40.1, -110), dayIndex: 0, session: .night, kind: .lodging)
        let fuel = Stop(place: place("fuel", 40.2, -110), dayIndex: 1, session: .goldenMorning, dwellMinutes: 10, kind: .waypoint)
        let due = Stop(place: place("due", 40.3, -110), dayIndex: 1, session: .goldenMorning, fixedArrival: LocalTime(hour: 10, minute: 0),
                       kind: .waypoint)
        let trip = Trip(name: "t", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: 2, stops: [hotel, fuel, due], startPlaceID: home.id)
        let d = drives(trip, start: home, legs: [LegKey(home.id, hotel.id): leg(home, hotel.place, minutes: 1500),
                                                 LegKey(hotel.id, fuel.id): leg(hotel.place, fuel.place, minutes: 30),
                                                 LegKey(fuel.id, due.id): leg(fuel.place, due.place, minutes: 30)])
        let drive = d["fuel"]
        #expect(drive?.dayStart != nil && drive?.leaveCaption == nil)
        #expect((drive?.marginSeconds ?? 0) > 0)
        #expect(shownTime(drive?.leaveBy, in: denver) != shownTime(drive?.dayStart, in: denver))
    }

    @Test func aStopWithNoDayStartHasNoCaption() {
        // No day settings: the schedule as before E25.
        let lodge = Stop(place: whitefish, dayIndex: 0, session: .night, kind: .lodging)
        let trip = Trip(name: "Montana", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: 1, stops: [lodge], startPlaceID: greatFalls.id)
        let d = drives(trip, start: greatFalls, legs: [LegKey(greatFalls.id, lodge.id): leg(greatFalls, whitefish, minutes: 300)], settings: .none)
        #expect(d["Whitefish"]?.dayStart == nil && d["Whitefish"]?.leaveCaption == nil)
    }

    @Test func aBoundStopThatOpensTheDayHasALeaveByAndNoCaptionBecauseTheStartNeverAppliesToIt() {
        // A lodging due at 3:00 PM is bound: it is left by its own deadline (the drive and its margin before 3:00 PM), the day's start never
        // applies to it, so there is a leave-by and no day start for a caption to be about. (With no settings at all there is no leave-by, so
        // the test above cannot tell a caption that ignores the day start from one that does not.)
        let lodge = Stop(place: whitefish, dayIndex: 0, session: .night, fixedArrival: LocalTime(hour: 15, minute: 0), kind: .lodging)
        let trip = Trip(name: "Montana", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: 1, stops: [lodge], startPlaceID: greatFalls.id)
        let d = drives(trip, start: greatFalls, legs: [LegKey(greatFalls.id, lodge.id): leg(greatFalls, whitefish, minutes: 300)],
                       settings: DaySettings(start: eightAM))
        let drive = d["Whitefish"]
        #expect(drive?.leaveBy != nil && (drive?.marginSeconds ?? 0) > 0)
        #expect(drive?.dayStart == nil && drive?.leaveCaption == nil)
    }
}
