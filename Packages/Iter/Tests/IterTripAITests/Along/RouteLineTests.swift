import Testing
import IterModel
import IterPlan
@testable import IterTripAI

// The timeline's line and the part of it between two named stops, on the Montana trip (AlongTestSupport).

@Suite struct AlongRouteLine {
    /// The timeline's drives in trip order, each under its arriving stop's day, with the timeline's own minutes and the trip's tenths
    /// (the cost fixture's metres, worked in Python: 281,635 m is 175.0 mi, 169,464 m is 105.3 mi and 169.5 km).
    @Test func theMontanaTripIsFiveDrivesInOrder() {
        let m = Montana()
        let line = m.line()
        #expect(line.legs.map(\.fromName) == ["Great Falls", "Logan Pass", "Whitefish", "Libby", "Sandpoint"])
        #expect(line.legs.map(\.toName) == ["Logan Pass", "Whitefish", "Libby", "Sandpoint", "Spokane"])
        #expect(line.legs.map(\.dayIndex) == [0, 0, 1, 1, 1])
        #expect(line.legs[0].key == LegKey(m.greatFalls.id, m.loganPass.id) && line.legs[0].fromStart)
        #expect(line.legs.map(\.shownMinutes) == [225, 89, 97, 121, 85])
        #expect(line.legs.map(\.tenths.miles) == [1_750, 584, 896, 1_053, 729])
        #expect(line.legs[3].tenths.kilometers == 1_695)
        #expect(!line.hasEstimate && line.offsets[1] == line.legs[0].lengthMeters)
    }

    /// The trip's row searches one day: Day 2 is Whitefish to Libby, Libby to Sandpoint, Sandpoint to Spokane.
    @Test func aDayIsTheDrivesListedUnderIt() {
        let line = Montana().line(days: 1...1)
        #expect(line.legs.map(\.toName) == ["Libby", "Sandpoint", "Spokane"] && line.days == 1...1)
        #expect(Montana().line(days: 0...0).legs.count == 2)
    }

    /// A drive item with no leg yet is the house estimate between its ends, marked estimated.
    @Test func aDriveWithNoLegIsTheStraightLineEstimate() {
        let m = Montana()
        let layout = TripDayLayout.make(trip: m.trip, start: m.greatFalls, schedule: TripSchedule(stops: []), lights: [:], suggestions: [])
        // With no schedule the layout knows no start drive, so the first stop has no drive in; the rest are estimates.
        let line = RouteLine.make(layout: layout)
        #expect(line.legs.count == 4 && line.isAllEstimate)
        let estimate = Leg.estimate(from: m.loganPass.place.coordinate, to: m.whitefish.place.coordinate)
        #expect(line.legs[0].leg == estimate && line.legs[0].path == [m.loganPass.place.coordinate, m.whitefish.place.coordinate])
    }

    /// "between Whitefish and Sandpoint": from the drive leaving Whitefish through the drive arriving at Sandpoint. "Great Falls" is
    /// the start place's name; a name not on the trip, or the wrong order, finds nothing.
    @Test func theEndsHeNamesPickTheDrivesBetweenThem() throws {
        let line = Montana().line()
        let part = try #require(RouteLine.between("Whitefish", "Sandpoint", on: line))
        #expect(part.legs.map(\.toName) == ["Libby", "Sandpoint"])
        #expect(try #require(RouteLine.between("Great Falls", nil, on: line)).legs.count == 5)
        #expect(try #require(RouteLine.between(nil, "whitefish", on: line)).legs.count == 2)
        #expect(RouteLine.between("Glacier", "Sandpoint", on: line) == nil)
        #expect(RouteLine.between("Sandpoint", "Whitefish", on: line) == nil)
    }
}

@Suite struct AlongTimelineParity {
    /// An INVENTED drive: Montana with Libby to Sandpoint changed to 7,290 s (121.5 min), to put a drive on a half minute. The one rule
    /// (`Scheduler.shownMinutes`) gives the scheduler's own figure: with Libby to Sandpoint at 121.5 min (7,290 s) and
    /// its leave-by on the minute, the timeline shows 121 (11:53:30 cut to 11:53), so Day 2 is 97 + 121 + 85 = 303 minutes, where
    /// rounding each drive would say 304. The scheduler's own driving limit agrees: 303 is not over 303, and is over 302.
    @Test func dayMinutesAreTheMinutesTheSchedulerFlagsOn() {
        var m = Montana()
        m.libbyToSandpointSeconds = 7_290
        let schedule = m.schedule()
        #expect(ShownDrive.dayMinutes(trip: m.trip, start: m.greatFalls, schedule: schedule) == [0: 314, 1: 303])
        #expect(m.schedule(m.settings(limit: 303)).dayFlags[1] == nil)
        #expect(m.schedule(m.settings(limit: 302)).dayFlags[1] == [.overDrivingLimit])
        #expect(m.schedule(m.settings(limit: 314)).dayFlags[0] == nil)
        #expect(m.schedule(m.settings(limit: 313)).dayFlags[0] == [.overDrivingLimit])
    }

    @Test func withoutALeaveByADriveIsItsSecondsRoundedHalfUp() {
        #expect(Scheduler.shownMinutes(seconds: 7_290, leaveBy: nil) == 122)
        #expect(Scheduler.shownMinutes(seconds: 7_289, leaveBy: nil) == 121)
        #expect(Scheduler.shownMinutes(seconds: 7_290, leaveBy: epoch(1_812_901_920)) == 121)
        #expect(Scheduler.shownMinutes(seconds: 7_290, leaveBy: epoch(1_812_901_950)) == 122)
    }
}
