import Foundation
import Testing
import IterAstro
import IterModel
import IterPlan
import IterSky
@testable import IterFeatures

// `DayScheduleFacts.make` (wave 2R, B2 item 5): the five vectors of the trip-costs team's seam-dayfacts/API.md section 4 and DESIGN 2.5's
// acceptance 10 (Thursday), on the schedules IterPlan gives for the inputs named. Values in, values out: nothing here reads a clock, a zone
// of the machine, a store or a model.

private let denver = TimeZone(identifier: "America/Denver")!
private let pacific = TimeZone(identifier: "America/Los_Angeles")!
private let eightAM = LocalTime(hour: 8, minute: 0)
private let montanaDay = LocalDay(year: 2027, month: 6, day: 12)

private func place(_ name: String, _ latitude: Double, _ longitude: Double, _ zone: String, walk: Int? = nil) -> Place {
    Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: longitude), timeZoneIdentifier: zone, category: .landscape,
          walkInMinutes: walk, origin: .user)
}

/// The Montana Loop of seam-dayfacts/API.md section 4 as values: Kootenai Falls is a stop of the trip as stored and is skipped.
private struct Montana {
    let start = place("Great Falls", 47.50024, -111.30081, "America/Denver")
    let logan: Stop, lodge: Stop, libby: Stop, kootenai: Stop, sandpoint: Stop, spokane: Stop
    let legs: [LegKey: Leg]

    init() {
        logan = Stop(place: place("Logan Pass", 48.69627, -113.71811, "America/Denver"), dayIndex: 0, session: .goldenMorning, dwellMinutes: 120, kind: .waypoint)
        lodge = Stop(place: place("Lodge at Whitefish Lake", 48.41107, -114.33763, "America/Denver"), dayIndex: 0, session: .goldenMorning, kind: .lodging)
        libby = Stop(place: place("Libby", 48.38829, -115.556, "America/Denver"), dayIndex: 1, session: .goldenMorning, dwellMinutes: 15, kind: .waypoint)
        kootenai = Stop(place: place("Kootenai Falls", 48.45556, -115.76472, "America/Denver"), dayIndex: 1, session: .goldenMorning, dwellMinutes: 45,
                        kind: .waypoint)
        sandpoint = Stop(place: place("Sandpoint", 48.27659, -116.55325, "America/Los_Angeles"), dayIndex: 1, session: .goldenMorning, kind: .waypoint)
        spokane = Stop(place: place("Spokane", 47.65878, -117.42605, "America/Los_Angeles"), dayIndex: 1, session: .goldenMorning, kind: .waypoint)
        let places = [start, logan.place, lodge.place, libby.place, sandpoint.place, spokane.place]
        let ids = [start.id, logan.id, lodge.id, libby.id, sandpoint.id, spokane.id]
        let meters: [Double] = [281_635, 93_986, 144_197, 169_464, 117_321], seconds: [Double] = [13_500, 5_340, 5_820, 7_260, 5_100]
        var legs: [LegKey: Leg] = [:]
        for index in meters.indices {
            legs[LegKey(ids[index], ids[index + 1])] = Leg(from: places[index].coordinate, to: places[index + 1].coordinate, seconds: seconds[index],
                                                           meters: meters[index], isEstimate: false)
        }
        self.legs = legs
    }

    /// The trip as stored (Kootenai Falls in it), and as the scheduler is given it (without).
    func stored(dayCount: Int = 2) -> Trip {
        Trip(name: "Montana Loop", startDay: montanaDay, dayCount: dayCount, stops: [logan, lodge, libby, kootenai, sandpoint, spokane],
             startPlaceID: start.id)
    }
    func kept(dayCount: Int = 2) -> Trip {
        var trip = stored(dayCount: dayCount)
        trip.stops = trip.stops.filter { $0.id != kootenai.id }
        return trip
    }
    func schedule(dayCount: Int = 2) -> TripSchedule {
        Scheduler().schedule(trip: kept(dayCount: dayCount), start: start, windows: [:], legs: legs,
                             days: DaySettings(start: eightAM, drivingLimitMinutes: 480))
    }
    func facts(day: Int, dayCount: Int = 2) -> DayScheduleFacts? {
        DayScheduleFacts.make(day: day, trip: stored(dayCount: dayCount), start: start, skipped: [kootenai.id], schedule: schedule(dayCount: dayCount),
                              settings: DaySettings(start: eightAM, drivingLimitMinutes: 480))
    }
}

@Suite("DayScheduleFacts.make") struct DayScheduleFactsMakeTests {
    // MARK: The five vectors

    @Test func montanaDayOne() throws {
        let m = Montana()
        let facts = try #require(m.facts(day: 0))
        #expect(facts.dayIndex == 0 && facts.date == LocalDay(year: 2027, month: 6, day: 12))
        #expect(facts.routeFrom == "Great Falls" && facts.routeTo == "Lodge at Whitefish Lake")
        #expect(facts.leave == Date(timeIntervalSince1970: 1_812_808_800) && facts.leaveZone == denver)       // 8:00 AM MDT
        #expect(facts.arrive == Date(timeIntervalSince1970: 1_812_834_840) && facts.arriveZone == denver)     // 3:14 PM MDT
        #expect(facts.arriveIsAbout && facts.stops == 2 && facts.skipped == 0 && facts.flags.isEmpty)
    }

    @Test func montanaDayTwoSkipsKootenaiFalls() throws {
        let m = Montana()
        let facts = try #require(m.facts(day: 1))
        #expect(facts.date == LocalDay(year: 2027, month: 6, day: 13))
        #expect(facts.routeFrom == "Lodge at Whitefish Lake" && facts.routeTo == "Spokane")
        #expect(facts.leave == Date(timeIntervalSince1970: 1_812_895_200) && facts.leaveZone == denver)       // 8:00 AM MDT
        #expect(facts.arrive == Date(timeIntervalSince1970: 1_812_914_280) && facts.arriveZone == pacific)    // 12:18 PM PDT
        #expect(facts.arriveIsAbout && facts.stops == 3 && facts.skipped == 1 && facts.flags.isEmpty)
    }

    @Test func aDayOutsideTheTripHasNoFacts() {
        let m = Montana()
        #expect(m.facts(day: 2) == nil && m.facts(day: -1) == nil && m.facts(day: 99) == nil)
    }

    @Test func aDayWithNoStopsHasADateAndNothingElse() throws {
        let m = Montana()
        let facts = try #require(m.facts(day: 2, dayCount: 3))
        #expect(facts.date == LocalDay(year: 2027, month: 6, day: 14))
        #expect(facts.routeFrom == nil && facts.routeTo == nil && facts.leave == nil && facts.leaveZone == nil)
        #expect(facts.arrive == nil && facts.arriveZone == nil && !facts.arriveIsAbout)
        #expect(facts.stops == 0 && facts.skipped == 0 && facts.flags.isEmpty)
    }

    // MARK: Both days of Montana as CostsPreviewData has them

    @Test func theMontanaDaysEqualTheCostsPreviewDataField_ForField() throws {
        let m = Montana()
        let preview = CostsPreviewData.montana().schedule
        #expect(preview.count == 2)
        for day in 0..<2 {
            let made = try #require(m.facts(day: day))
            let expected = preview[day]
            #expect(made.dayIndex == expected.dayIndex && made.date == expected.date)
            #expect(made.routeFrom == expected.routeFrom && made.routeTo == expected.routeTo)
            #expect(made.leave == expected.leave && made.leaveZone == expected.leaveZone)
            #expect(made.arrive == expected.arrive && made.arriveZone == expected.arriveZone && made.arriveIsAbout == expected.arriveIsAbout)
            #expect(made.stops == expected.stops && made.skipped == expected.skipped && made.flags == expected.flags)
            #expect(made == expected, "day \(day)")
        }
    }

    // MARK: Skipped stops and the day's route

    @Test func aSkippedOvernightMakesTheNextDayLeaveFromTheLastKeptStop() throws {
        let m = Montana()
        let kept = Set([m.kootenai.id, m.lodge.id])
        var trip = m.stored()
        trip.stops = trip.stops.filter { !kept.contains($0.id) }
        let full = m.stored()
        let schedule = Scheduler().schedule(trip: trip, start: m.start, windows: [:], legs: [:], days: DaySettings(start: eightAM))
        let one = try #require(DayScheduleFacts.make(day: 0, trip: full, start: m.start, skipped: kept, schedule: schedule, settings: DaySettings(start: eightAM)))
        let two = try #require(DayScheduleFacts.make(day: 1, trip: full, start: m.start, skipped: kept, schedule: schedule, settings: DaySettings(start: eightAM)))
        #expect(one.routeTo == "Logan Pass" && one.stops == 1 && one.skipped == 1)
        #expect(two.routeFrom == "Logan Pass" && two.routeTo == "Spokane" && two.stops == 3 && two.skipped == 1)
        #expect(two.leaveZone == denver)
    }

    @Test func aTripWithNoStartPlaceHasNoRouteFromOnItsFirstDay() throws {
        let m = Montana()
        var trip = m.kept()
        trip.startPlaceID = nil
        let schedule = Scheduler().schedule(trip: trip, start: nil, windows: [:], legs: [:], days: DaySettings(start: eightAM))
        let facts = try #require(DayScheduleFacts.make(day: 0, trip: trip, start: nil, skipped: [], schedule: schedule, settings: DaySettings(start: eightAM)))
        #expect(facts.routeFrom == nil && facts.routeTo == "Lodge at Whitefish Lake")
        // The first stop is reached at the day's start with no drive into it; the second is driven to from it.
        #expect(facts.stops == 2 && facts.leave != nil && facts.leaveZone == denver)
    }

    // MARK: Canyon Country: Thursday (acceptance 10) and Friday (vector 3)

    @MainActor
    private func sample() -> (trip: Trip, windows: SessionWindows) {
        let canyon = CostsPreviewData.canyonCountryCosts()
        let trip = canyon.basis.trip
        return (trip, Scheduler().sessionWindows(for: trip, engine: LightEngine(ephemeris: MemoizedEphemeris.shared)))
    }

    @MainActor
    @Test func thursdayIsAcceptanceTenAndTheSampleDataFacts() throws {
        let (trip, windows) = sample()
        let schedule = Scheduler().schedule(trip: trip, start: nil, windows: windows, legs: [:])
        let facts = try #require(DayScheduleFacts.make(day: 2, trip: trip, start: nil, skipped: [], schedule: schedule, settings: .none))
        let expected = CostsPreviewData.canyonCountryCosts().thursday
        // "Lodging in Moab → Delicate Arch", leave 6:08 AM, arrive 2:54 PM, Stops 2: the preview rounds to the minute, the engine does not.
        #expect(facts.routeFrom == "Lodging in Moab" && facts.routeTo == "Delicate Arch" && facts.stops == 2 && facts.skipped == 0)
        #expect(facts.dayIndex == expected.dayIndex && facts.date == expected.date && facts.leaveZone == denver && facts.arriveZone == denver)
        #expect(!facts.arriveIsAbout && facts.flags.isEmpty)
        #expect(Scheduler.shownMinute(try #require(facts.leave)) == Scheduler.shownMinute(try #require(expected.leave)))
        #expect(Scheduler.shownMinute(try #require(facts.arrive)) == Scheduler.shownMinute(try #require(expected.arrive)))
        #expect(shownTime(facts.leave, in: denver) == "06:08" && shownTime(facts.arrive, in: denver) == "14:54")
    }

    @MainActor
    @Test func fridayWithAnEightOClockStartLeavesDelicateArchAtEightAndParksAtGoblinValley() throws {
        let (trip, windows) = sample()
        let settings = DaySettings(start: eightAM)
        let schedule = Scheduler().schedule(trip: trip, start: nil, windows: windows, legs: [:], days: settings)
        let facts = try #require(DayScheduleFacts.make(day: 3, trip: trip, start: nil, skipped: [], schedule: schedule, settings: settings))
        #expect(facts.date == LocalDay(year: 2026, month: 12, day: 11) && facts.routeFrom == "Delicate Arch" && facts.routeTo == "Goblin Valley")
        #expect(facts.leave == Date(timeIntervalSince1970: 1_797_001_200) && facts.leaveZone == denver)         // 8:00 AM MST
        #expect(facts.stops == 2 && facts.skipped == 0 && facts.flags.isEmpty && !facts.arriveIsAbout && facts.arriveZone == denver)
        // The Park row of the last stop is the leave-by plus the drive, 3:52 PM, as Thursday's is 2:54 PM (acceptance 10). The vector in
        // seam-dayfacts/API.md gives 1,797,030,000 (4:00 PM), which is Goblin Valley's park-by (`arriveBy`, 4:00:17 PM), not its Park row.
        let goblin = try #require(trip.stops.first { $0.place.name == "Goblin Valley" })
        let entry = try #require(schedule.schedule(for: goblin.id))
        #expect(Scheduler.shownMinute(try #require(entry.arriveBy)) == Scheduler.shownMinute(Date(timeIntervalSince1970: 1_797_030_000)))
        #expect(shownTime(facts.arrive, in: denver) == "15:52")
        #expect(facts.arrive == entry.leaveBy?.addingTimeInterval(entry.legFromPrevious?.seconds ?? 0))
    }
}
