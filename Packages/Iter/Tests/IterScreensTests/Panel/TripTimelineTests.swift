import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
import IterUI
@testable import IterFeatures
@testable import IterScreens

// The trip's timeline as the road day reads (DESIGN 4.4, wave 3, worker TL): the mapping from the builder's rows to the kit's rows. Each test
// reads `TripTimeline.items`, the function `TripView` draws from, on Montana (SAMPLE-DATA section 6) or on a small plan of its own, so a line
// asserted here is a line drawn. Pure: no router, no clock, no wait (see `TripTimelineMontana.swift`).

private let montana = TimelineMontana()
private let lines = TimelineLines.lines

private func leaves(_ items: [TimelineItem]) -> [TimelineItem.Leave] {
    items.compactMap { if case .leave(let leave) = $0.kind { leave } else { nil } }
}

private func isPark(_ item: TimelineItem) -> Bool { if case .park = item.kind { true } else { false } }
private func isLeave(_ item: TimelineItem) -> Bool { if case .leave = item.kind { true } else { false } }
private func isDrive(_ item: TimelineItem) -> Bool { if case .drive = item.kind { true } else { false } }
private func isSkipped(_ item: TimelineItem) -> Bool { if case .skipped = item.kind { true } else { false } }

// MARK: 1. One instant, one row

@Suite("Timeline: one instant, one row (R7-3)") struct TripTimelineOneInstantTests {
    @Test func saturdayReadsOneRowPerInstant() {
        // Great Falls at 8:00 AM, Logan Pass about 11:45 AM and left 1:45 PM (120 min there), the lodge about 3:14 PM: no Park row before a stop
        // with no fixed time, each arrival once.
        #expect(lines(montana.run().items(day: 0)) == [
            "8:00 AM Leave Great Falls · Day start",
            "3 h 45 min · 175.0 mi · Sample",
            "about 11:45 AM · 1 Logan Pass",
            "1:45 PM Leave Logan Pass · No fixed arrival",
            "1 h 29 min · 58.4 mi · Sample",
            "about 3:14 PM · 2 Lodge at Whitefish Lake",
        ])
    }

    @Test func sundayReadsOneRowPerInstantWithNoLeaveRowAfterSandpoint() {
        // SAMPLE-DATA section 6, frame 15: Sandpoint "about 10:53 AM PDT", no time spent at it, so the drive to Spokane follows its module.
        #expect(lines(montana.run().items(day: 1)) == [
            "8:00 AM Leave Lodge at Whitefish Lake · Day start",
            "1 h 37 min · 89.6 mi · Sample",
            "about 9:37 AM · 3 Libby",
            "9:52 AM Leave Libby · No fixed arrival",
            "2 h 1 min · 105.3 mi · Sample",
            "Enters PDT (\u{2212}1 h)",
            "about 10:53 AM · 4 Sandpoint",
            "1 h 25 min · 72.9 mi · Sample",
            "about 12:18 PM · 5 Spokane",
        ])
    }

    @Test func noDriveIntoAFlexibleStopTimedForwardHasAParkRow() {
        let run = montana.run()
        for day in 0..<2 { #expect(!run.items(day: day).contains(where: isPark), "day \(day + 1)") }
    }

    @Test func aStopWithNoTimeSpentAtItIsFollowedByTheNextDriveAndNoLeave() throws {
        let items = montana.run().items(day: 1)
        let sandpoint = try #require(items.firstIndex { $0.id == "\(montana.id("Sandpoint"))-stop" })
        #expect(isDrive(items[sandpoint + 1]), "the Drive row follows its module")
        #expect(!leaves(items).contains { $0.title == "Leave Sandpoint" })
        // A stop with time spent at it keeps its Leave row (Libby, 15 min) and so does a long one (Logan Pass, 120 min).
        #expect(leaves(items).contains { $0.title == "Leave Libby" })
        #expect(leaves(montana.run().items(day: 0)).contains { $0.title == "Leave Logan Pass" })
    }
}

@Suite("Timeline: a light stop's time") struct TripTimelineLightStopTests {
    @Test func aLightStopWithNoStopLengthKeepsItsLeaveRowBecauseItsWindowEndsLater() throws {
        // A light stop's 0 minutes means "until its window ends": time is spent there. The flexible stop after it is timed forward from the window's
        // end, 9:00 AM, a time the stop's module (7:00 AM) does not show, so the Leave row stays (only a lodging or waypoint with 0 loses it).
        func place(_ name: String, _ latitude: Double) -> Place {
            Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: -110), timeZoneIdentifier: "America/Denver", category: .landscape, origin: .user)
        }
        func leg(_ a: Place, _ b: Place, minutes: Double) -> Leg { Leg(from: a.coordinate, to: b.coordinate, seconds: minutes * 60, meters: 50_000, isEstimate: false) }
        let home = place("Home", 40.0)
        let sunrise = Stop(place: place("Sunrise", 40.1), dayIndex: 0, session: .goldenMorning, setUpBufferMinutes: 0, kind: .light)
        let next = Stop(place: place("Next", 40.2), dayIndex: 0, session: .goldenMorning, dwellMinutes: 30, kind: .waypoint)
        let trip = Trip(name: "Light first", startDay: TimelineEvening.firstDay, dayCount: 1, stops: [sunrise, next], startPlaceID: home.id)
        let run = TimelineRun(trip, start: home, legs: [LegKey(home.id, sunrise.id): leg(home, sunrise.place, minutes: 60), LegKey(sunrise.id, next.id): leg(sunrise.place, next.place, minutes: 60)],
                              windows: [sunrise.id: TimeSpan(start: TimelineEvening.at(0, 7, 0), end: TimelineEvening.at(0, 9, 0))], settings: DaySettings(start: LocalTime(hour: 8, minute: 0)))
        let day = leaves(run.items(day: 0))
        let after = try #require(day.first { $0.title == "Leave Sunrise" })
        #expect(TimelineLines.time(try #require(after.leaveBy), in: TimelineEvening.denver) == "9:00 AM" && after.detail == .noFixedArrival)
    }
}

// MARK: A drive with no time (DESIGN 550: "Unknown is –")

/// A plan with no day start gives a flexible day's drives no time at all (`Scheduler`: "with no day start and nothing bound to time it from it has no
/// times at all"; every live trip until Trip Settings). Such a drive still has its leg, so it still has a duration and a distance: it draws its
/// Leave row with the unknown time, its Drive row, and nothing that needs a time (no Park row, no margin, no spare, no caption that claims one).
@Suite("Timeline: a drive with no time (R20-A)") struct TripTimelineUntimedTests {
    private let untimed = montana.run(settings: .none)

    @Test func eachUntimedDriveDrawsItsLeaveRowWithNoTimeAndItsDriveRow() {
        #expect(lines(untimed.items(day: 0)) == [
            "–:–– Leave Great Falls · No fixed arrival",
            "3 h 45 min · 175.0 mi · Sample",
            "–:–– · 1 Logan Pass",
            "–:–– Leave Logan Pass · No fixed arrival",
            "1 h 29 min · 58.4 mi · Sample",
            "–:–– · 2 Lodge at Whitefish Lake",
        ])
    }

    /// A Leave and a Drive row for every drive of the trip, whichever day shows it, and no row that needs a time.
    @Test func noRowThatNeedsATimeIsDrawn() {
        for day in 0..<2 {
            let items = untimed.items(day: day)
            #expect(items.filter(isLeave).count == items.filter(isDrive).count && !items.filter(isDrive).isEmpty, "day \(day + 1): \(lines(items))")
            #expect(!items.contains(where: isPark), "no Park row without a time, day \(day + 1)")
            #expect(!items.contains { if case .spare = $0.kind { true } else { false } }, "no spare, day \(day + 1)")
            for leave in leaves(items) {
                #expect(leave.leaveBy == nil && leave.arithmetic == nil, "\(leave.title) has no time and nothing to open")
                switch leave.detail {
                case nil, .noFixedArrival?, .eveningBefore?, .text?: break
                default: Issue.record("\(leave.title): a caption that claims a time: \(String(describing: leave.detail))")
                }
            }
        }
    }

    @Test func aDayWhoseFirstDriveIsUntimedStartsWithThatLeaveRow() throws {
        // Home to P, a Photo stop whose light window is not known (no forecast yet): nothing times the drive into it, and P frees you at no known time.
        // The drive on from P to B, due at 10:00, is timed back from B, so it has a time. The day must not read as starting at that later Leave row.
        func place(_ name: String, _ latitude: Double) -> Place {
            Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: -110), timeZoneIdentifier: "America/Denver", category: .landscape, origin: .user)
        }
        func leg(_ a: Place, _ b: Place, minutes: Double) -> Leg { Leg(from: a.coordinate, to: b.coordinate, seconds: minutes * 60, meters: 50_000, isEstimate: false) }
        let home = place("Home", 40.0)
        let p = Stop(place: place("P", 40.1), dayIndex: 0, session: .goldenMorning, setUpBufferMinutes: 0, kind: .light)
        let b = Stop(place: place("B", 40.2), dayIndex: 0, session: .goldenMorning, fixedArrival: LocalTime(hour: 10, minute: 0), kind: .waypoint)
        let trip = Trip(name: "Half timed", startDay: TimelineMontana.firstDay, dayCount: 1, stops: [p, b], startPlaceID: home.id)
        let run = TimelineRun(trip, start: home, legs: [LegKey(home.id, p.id): leg(home, p.place, minutes: 60), LegKey(p.id, b.id): leg(p.place, b.place, minutes: 30)],
                              settings: .none)
        let items = run.items(day: 0)
        let first = try #require(items.first)
        guard case .leave(let leave) = first.kind else { Issue.record("the day opens with \(first.kind), not its first drive's Leave row: \(lines(items))"); return }
        #expect(leave.title == "Leave Home" && leave.leaveBy == nil, "the first drive is untimed: \(lines(items))")
        guard case .drive = items[1].kind else { Issue.record("its Drive row follows: \(lines(items))"); return }
        // The later drive is timed and is not mistaken for the day's first.
        let later = try #require(leaves(items).last)
        #expect(later.title == "Leave P" && later.leaveBy != nil, "\(lines(items))")
        #expect(leaves(items).count == 2 && items.filter(isDrive).count == 2, "\(lines(items))")
    }

    @Test func theDrivesDurationIsTheLegsRoundedMinutesAndTheDaysAddUp() throws {
        // 13,500 s is 225 min, 5,340 s 89 min: `Scheduler.shownMinutes` with no leave-by (the figure the day's Driving adds up).
        for day in 0..<2 {
            let minutes = untimed.items(day: day).compactMap { item -> Int? in if case .drive(let d) = item.kind { d.minutes } else { nil } }
            let header = untimed.rows.compactMap { row -> BuildDayHeader? in if case .dayHeader(let h) = row.kind, h.index == day { h } else { nil } }.first
            #expect(minutes.reduce(0, +) == header?.drivingShownMinutes, "day \(day + 1): \(minutes) against \(String(describing: header?.drivingShownMinutes))")
            #expect(!minutes.isEmpty)
        }
        let first = untimed.items(day: 0).compactMap { item -> Int? in if case .drive(let d) = item.kind { d.minutes } else { nil } }
        #expect(first == [225, 89])
    }

    @Test func theLegsSentenceIsSpokenWithoutATime() throws {
        let leave = try #require(leaves(untimed.items(day: 0)).first)
        let drive = TimeText.duration(13_500, width: .wide, locale: TimelineLines.us)
        #expect(TimelineLines.plain(leave.spoken) == "Leave Great Falls. Drive \(drive) to Logan Pass. No fixed arrival.", "\(leave.spoken)")
        #expect(!leave.spoken.contains(":") && !leave.spoken.contains("AM") && !leave.spoken.contains("PM"), "no time is made up: \(leave.spoken)")
    }

    @Test func aSkippedStopOnAnUntimedLegKeepsItsPlaceAfterTheLeaveRow() {
        let m = TimelineMontana(["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Kootenai Falls", "Sandpoint", "Spokane"])
        let items = m.run(settings: .none, skipped: ["Kootenai Falls"]).items(day: 1)
        let text = lines(items)
        let leave = text.firstIndex { $0.hasPrefix("–:–– Leave Libby") }, skipped = text.firstIndex(of: "Kootenai Falls · Skipped")
        #expect(leave != nil && skipped == leave.map { $0 + 1 }, "the skipped stop follows the leg's Leave row: \(text)")
        #expect(text.count > (skipped ?? 0) + 1 && text[(skipped ?? 0) + 1].hasPrefix("2 h 1 min · 105.3 mi"), "and the Drive row follows it: \(text)")
    }

    @Test func aDriveStillBeingWorkedOutIsUnchanged() {
        // The loading drive: a Leave row with no time and no caption, the Drive row's own words, a Park row with no time; no Drive figures.
        let run = montana.run(loading: true)
        for day in 0..<2 {
            let items = run.items(day: day)
            #expect(items.filter(isDrive).isEmpty, "day \(day + 1)")
            let drives = items.filter { if case .driveLoading = $0.kind { true } else { false } }
            #expect(!drives.isEmpty && drives.count == leaves(items).count && drives.count == items.filter(isPark).count, "day \(day + 1): \(lines(items))")
            for leave in leaves(items) { #expect(leave.leaveBy == nil && leave.detail == nil && leave.spoken == leave.title, "\(leave.title): \(leave.spoken)") }
            for item in items { if case .park(let time, _, _, _) = item.kind { #expect(time == nil) } }
        }
    }
}

// MARK: A drive into another clock offset (DESIGN 1029, 1246: "Enters PDT (−1 h)")

/// The line under a drive that crosses into another clock offset: "Enters" and the new zone's abbreviation, with the change in hours, from the offsets
/// of the two places at the arrival instant (at noon of the day, in the zone it leaves, for a drive with no time). Offsets are compared, not zone names.
@Suite("Timeline: a drive into another clock offset (R20-E)") struct TripTimelineClockChangeTests {
    private static let minus = "\u{2212}"

    private func lines(_ items: [TimelineItem]) -> [[String]] {
        items.compactMap { if case .drive(let d) = $0.kind { d.lines.map(TimelineLines.plain) } else { nil } }
    }

    /// A trip of flexible waypoints: Home in the first zone, then one stop in each of the others, an hour apart, all on day 1 from the day start.
    private func crossing(_ zones: [String], startDay: LocalDay = TimelineMontana.firstDay, settings: DaySettings = TimelineMontana.eightAM) -> [TimelineItem] {
        func place(_ name: String, _ longitude: Double, _ zone: String) -> Place {
            Place(name: name, coordinate: Coordinate(latitude: 40.0, longitude: longitude), timeZoneIdentifier: zone, category: .landscape, origin: .user)
        }
        let home = place("Home", -110.0, zones[0])
        var stops: [Stop] = [], legs: [LegKey: Leg] = [:]
        var previous = home
        for (i, zone) in zones.dropFirst().enumerated() {
            let p = place("Stop \(i + 1)", -110.0 + Double(i + 1) * 0.5, zone)
            stops.append(Stop(place: p, dayIndex: 0, session: .goldenMorning, kind: .waypoint))
            legs[LegKey(previous.id, p.id)] = Leg(from: previous.coordinate, to: p.coordinate, seconds: 3_600, meters: 50_000, isEstimate: false)
            previous = p
        }
        let trip = Trip(name: "Crossing", startDay: startDay, dayCount: 1, stops: stops, startPlaceID: home.id)
        return TimelineRun(trip, start: home, legs: legs, settings: settings).items(day: 0)
    }

    @Test func montanasDriveIntoSandpointEntersPDTAndNoOtherDriveHasALine() {
        let run = montana.run()
        #expect(lines(run.items(day: 0)) == [[], []], "Great Falls to Logan Pass and on to the lodge stay inside Mountain time")
        #expect(lines(run.items(day: 1)) == [[], ["Enters PDT (\(Self.minus)1 h)"], []], "Libby to Sandpoint crosses; Sandpoint to Spokane stays inside Pacific time")
    }

    @Test func theReturnDirectionReadsTheOtherSign() {
        let items = crossing(["America/Denver", "America/Los_Angeles", "America/Denver"])
        #expect(lines(items) == [["Enters PDT (\(Self.minus)1 h)"], ["Enters MDT (+1 h)"]], "\(lines(items))")
    }

    @Test func offsetsAreComparedNotZoneNames() {
        // Phoenix keeps one offset all year: Denver to Phoenix crosses in June (MDT to MST) and not in December (both MST).
        #expect(lines(crossing(["America/Denver", "America/Phoenix"])) == [["Enters MST (\(Self.minus)1 h)"]])
        #expect(lines(crossing(["America/Denver", "America/Phoenix"], startDay: LocalDay(year: 2026, month: 12, day: 12))) == [[]])
    }

    @Test func aDriveWithNoTimeAcrossTheLineStillCarriesIt() {
        let items = crossing(["America/Denver", "America/Los_Angeles"], settings: .none)
        guard case .drive(let d) = items.first(where: { if case .drive = $0.kind { true } else { false } })?.kind else { Issue.record("no drive row: \(TimelineLines.lines(items))"); return }
        #expect(d.leave == nil && d.park == nil, "the drive has no time")
        #expect(d.lines.map(TimelineLines.plain) == ["Enters PDT (\(Self.minus)1 h)"])
        // Montana with no day start: the same drive, the same line.
        #expect(lines(montana.run(settings: .none).items(day: 1)) == [[], ["Enters PDT (\(Self.minus)1 h)"], []])
    }

    @Test func aHalfHourOffsetReadsHoursAndMinutes() {
        // Denver is UTC−6 in June and Kolkata UTC+5:30: 11 h 30 min. DESIGN gives only "(−1 h)"; the change is written as the drive's own durations are.
        let line = lines(crossing(["America/Denver", "Asia/Kolkata"])).first?.first
        #expect(line?.hasPrefix("Enters ") == true && line?.hasSuffix("(+11 h 30 min)") == true, "\(String(describing: line))")
    }

    @Test func theLineIsNotPartOfTheLegsSentenceAndTheDriveKeepsItsIndex() throws {
        let items = montana.run().items(day: 1)
        for leave in items.compactMap({ item -> TimelineItem.Leave? in if case .leave(let l) = item.kind { l } else { nil } }) {
            #expect(!leave.spoken.contains("Enters"), "the line is its own row, read on its own: \(leave.spoken)")
        }
    }
}

// MARK: 2. The Leave captions and the weekday

@Suite("Timeline: Leave captions and the weekday (E25)") struct TripTimelineCaptionTests {
    @Test func montanaOpensEachDayOnDayStart() {
        let run = montana.run()
        for day in 0..<2 { #expect(leaves(run.items(day: day)).first?.detail == .dayStart, "day \(day + 1)") }
    }

    @Test func aLeaveThatWaitedForThePreviousStopReadsNoRest() throws {
        // BuildLeaveCaptionTests' case: a 25 h drive to the lodge arrives at 9:00 AM Sunday, an hour after Sunday's start, so Libby is left on
        // arrival, at 9:00 AM, with no margin.
        let m = TimelineMontana(["Lodge at Whitefish Lake", "Libby"])
        let run = m.run(overrides: ["Great Falls>Lodge at Whitefish Lake": 1500 * 60])
        let leave = try #require(leaves(run.items(day: 1)).first)
        #expect(leave.title == "Leave Lodge at Whitefish Lake" && leave.detail == .noRest)
        #expect(TimelineLines.time(try #require(leave.leaveBy), in: TimelineMontana.denver) == "9:00 AM")
        // Arriving at 8:00 sharp is not "no rest": the leave is the start.
        let sharp = m.run(overrides: ["Great Falls>Lodge at Whitefish Lake": 1440 * 60])
        #expect(leaves(sharp.items(day: 1)).first?.detail == .dayStart)
    }

    private func place(_ name: String, _ latitude: Double) -> Place {
        Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: -110), timeZoneIdentifier: "America/Denver", category: .landscape, origin: .user)
    }

    private func leg(_ a: Place, _ b: Place, minutes: Double) -> Leg { Leg(from: a.coordinate, to: b.coordinate, seconds: minutes * 60, meters: 50_000, isEstimate: false) }

    /// BuildLeaveCaptionTests' timed-back case: a stop reached at 9:00 AM on day 2 (a 25 h drive), then a fuel stop (30 min on, 10 there) and a
    /// waypoint due at 10:00. From the stop the run misses it, so it is timed back to a leave-by of 8:34 AM, with a margin. `first` is where the 25 h
    /// drive ends: a lodging (an overnight, nothing to check against) or a waypoint (it frees you at 9:00, after that leave-by).
    private func timedBack(_ first: StopKind) -> TimelineRun {
        let home = place("Home", 40.0)
        let stop = Stop(place: place("First", 40.1), dayIndex: 0, session: .goldenMorning, kind: first)
        let fuel = Stop(place: place("Fuel", 40.2), dayIndex: 1, session: .goldenMorning, dwellMinutes: 10, kind: .waypoint)
        let due = Stop(place: place("Due", 40.3), dayIndex: 1, session: .goldenMorning, fixedArrival: LocalTime(hour: 10, minute: 0), kind: .waypoint)
        let trip = Trip(name: "Timed back", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: 2, stops: [stop, fuel, due], startPlaceID: home.id)
        return TimelineRun(trip, start: home, legs: [LegKey(home.id, stop.id): leg(home, stop.place, minutes: 1500),
                                                     LegKey(stop.id, fuel.id): leg(stop.place, fuel.place, minutes: 30),
                                                     LegKey(fuel.id, due.id): leg(fuel.place, due.place, minutes: 30)],
                           settings: DaySettings(start: LocalTime(hour: 8, minute: 0)))
    }

    @Test func aRunTimedBackFromABoundStopReadsItsOwnWordsAndNoCaption() {
        // The opener took a margin: "Latest time to leave". The leave into the bound stop after a timed-back run is also checked against nothing
        // (the fuel stop's departure is unknown), the scheduler's afterOvernight rule, so it says so too. Neither carries Day start or No rest.
        let day = leaves(timedBack(.lodging).items(day: 1))
        #expect(day.map(\.title) == ["Leave First", "Leave Fuel"])
        #expect(day.map(\.detail) == [.latestTimeToLeave, .latestTimeToLeave])
    }

    @Test func aRunTimedBackBehindAStopThatFreesYouLateReadsItsFitWordAndNoCaption() throws {
        // The waypoint frees you at 9:00; the run leaves by 8:34: the scheduler says it does not fit, and that word takes the row; no second caption.
        let day = leaves(timedBack(.waypoint).items(day: 1))
        let detail = try #require(day.first?.detail)
        if case .status(let word) = detail, case .doesNotFit = word {} else { Issue.record("the opener reads Does not fit, not \(detail)") }
        #expect(day.allSatisfy { $0.detail != .dayStart && $0.detail != .noRest })
    }

    @Test func aLeaveOnAnotherDateThanTheDaysCarriesItsWeekday() throws {
        // A day start of 11:30 PM puts Logan Pass's leave at 5:15 AM on Sunday, on Saturday's timeline.
        let late = DaySettings(start: LocalTime(hour: 23, minute: 30))
        let items = montana.run(settings: late).items(day: 0, today: TimelineMontana.firstDay)
        let day = leaves(items)
        let saturday = TimelineMontana.firstDay
        #expect(day.map(\.paneDay) == [saturday, saturday] && day.map(\.today) == [saturday, saturday])
        let first = try #require(day.first), second = try #require(day.last)
        #expect(TimelineDay.word(of: try #require(first.leaveBy), in: first.zone, paneDay: saturday, today: saturday, locale: TimelineLines.us) == nil)
        #expect(TimelineDay.word(of: try #require(second.leaveBy), in: second.zone, paneDay: saturday, today: saturday, locale: TimelineLines.us) == "Sun")
        // Drawn and spoken alike: the sentence says "5:15 AM Sun".
        #expect(TimelineLines.plain(second.spoken).hasPrefix("Leave Logan Pass by 5:15 AM Sun."), "\(second.spoken)")
        #expect(!TimelineLines.plain(first.spoken).contains("Sat") && !TimelineLines.plain(first.spoken).contains("Sun"))
    }
}

// MARK: 3. Skipped stops

@Suite("Timeline: skipped stops (E25 g)") struct TripTimelineSkippedTests {
    private let withKootenai = TimelineMontana(["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Kootenai Falls", "Sandpoint", "Spokane"])

    @Test func kootenaiFallsSkippedBridgesLibbyToSandpointAndKeepsItsRowInItsPlace() {
        // BuildSkippedStopsTests' trip: one drive Libby to Sandpoint, the skipped row after the Leave row that bridges it, no number, and the
        // stops after it count only kept stops (Sandpoint is 4).
        let run = withKootenai.run(skipped: ["Kootenai Falls"])
        #expect(lines(run.items(day: 1)) == [
            "8:00 AM Leave Lodge at Whitefish Lake · Day start",
            "1 h 37 min · 89.6 mi · Sample",
            "about 9:37 AM · 3 Libby",
            "9:52 AM Leave Libby · No fixed arrival",
            "Kootenai Falls · Skipped",
            "2 h 1 min · 105.3 mi · Sample",
            "Enters PDT (\u{2212}1 h)",
            "about 10:53 AM · 4 Sandpoint",
            "1 h 25 min · 72.9 mi · Sample",
            "about 12:18 PM · 5 Spokane",
        ])
    }

    @Test func aSkippedStopIsOneRowAndDoesNotChangeTheLegOrTheNextLeave() throws {
        let items = withKootenai.run(skipped: ["Kootenai Falls"]).items(day: 1)
        #expect(items.filter(isSkipped).count == 1 && items.filter(isDrive).count == 3)
        // The leg bridges it: Libby's Leave is the one Leave of the stretch and no Leave row is made for the skipped stop.
        #expect(!leaves(items).contains { $0.title == "Leave Kootenai Falls" })
        let skipped = try #require(items.firstIndex(where: isSkipped)), leave = try #require(items.firstIndex { $0.id.hasSuffix("-leave") && $0.id.hasPrefix("\(withKootenai.id("Sandpoint"))") })
        #expect(skipped == leave + 1, "after the bridging leg's Leave row")
    }

    @Test func aSkippedStopThatClosesItsDayIsDrawnInPlaceAfterTheDaysLastStop() {
        // The lodge skipped: no night ends Saturday; the row stays on Saturday, after Logan Pass's leg, and Sunday's first leave is Logan Pass's.
        let run = montana.run(overrides: ["Logan Pass>Libby": 2 * 3600], skipped: ["Lodge at Whitefish Lake"])
        #expect(lines(run.items(day: 0)).suffix(2) == ["about 11:45 AM · 1 Logan Pass", "Lodge at Whitefish Lake · Skipped"])
        #expect(leaves(run.items(day: 1)).first?.title == "Leave Logan Pass")
    }

    @Test func aSkippedFirstStopOfTheDayIsBridgedByTheDrivesLeave() {
        // Logan Pass skipped: the lodge is the trip's first stop, numbered 1, driven to from Great Falls; the skipped row follows that Leave.
        let run = montana.run(overrides: ["Great Falls>Lodge at Whitefish Lake": 314 * 60], skipped: ["Logan Pass"])
        #expect(lines(run.items(day: 0)) == [
            "8:00 AM Leave Great Falls · Day start",
            "Logan Pass · Skipped",
            "5 h 14 min · 62.1 mi · Sample",
            "about 1:14 PM · 1 Lodge at Whitefish Lake",
        ])
    }
}

// MARK: 4. Numbered plates

@Suite("Timeline: numbered plates (R7-4)") struct TripTimelinePlateTests {
    private func stop(_ name: String, _ run: TimelineRun) throws -> BuildStop {
        try #require(run.rows.compactMap { if case .stop(let s) = $0.kind, s.name == name { s } else { nil } }.first)
    }

    @Test func everyStopButTheLodgingShowsItsNumberAndTheKindsSymbolLeadsItsName() throws {
        let run = montana.run()
        let numbers = try ["Logan Pass", "Libby", "Sandpoint", "Spokane"].map { TripTimeline.plate(try stop($0, run)) }
        #expect(numbers.map(\.number) == [1, 3, 4, 5])
        #expect(numbers.allSatisfy { $0.symbol == StopRole.waypoint.symbol })
        // The lodging shows a bed and no number.
        let lodge = TripTimeline.plate(try stop("Lodge at Whitefish Lake", run))
        #expect(lodge.number == nil && lodge.symbol == "bed.double.fill")
    }

    @Test func noPlateOrNameDrawsAMapPin() throws {
        let run = montana.run()
        for name in ["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Sandpoint", "Spokane"] {
            let plate = TripTimeline.plate(try stop(name, run))
            #expect(plate.symbol != "mappin", "\(name)")
        }
    }

    @Test func aNumberedStopIsSpokenWithItsNumber() throws {
        let run = montana.run()
        let sandpoint = try stop("Sandpoint", run)
        #expect(TimelineSpeech.stop(number: sandpoint.number, name: sandpoint.name, locale: TimelineLines.us) == "Stop 4, Sandpoint")
    }

    @Test func aSkippedStopHasNoNumberHereOrOnTheMap() throws {
        let m = TimelineMontana(["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Kootenai Falls", "Sandpoint", "Spokane"])
        let run = m.run(skipped: ["Kootenai Falls"])
        #expect(try stop("Kootenai Falls", run).number == 0)
        #expect(try stop("Sandpoint", run).number == 4)
    }
}

// MARK: 5. Distances in tenths

@MainActor @Suite("Timeline: distances in tenths (RP21)") struct TripTimelineDistanceTests {
    private func tenths(_ items: [TimelineItem]) -> [Int] {
        items.compactMap { if case .drive(let d) = $0.kind, case .tenths(let n, .miles) = d.distance { n } else { nil } }
    }

    @Test func eachDriveRowReadsTheLegsTenthsAndTheDaysAddUpToTheTrip() throws {
        let run = montana.run()
        #expect(tenths(run.items(day: 0)) == [1750, 584])
        #expect(tenths(run.items(day: 1)) == [896, 1053, 729])
        let days = run.rows.compactMap { row -> BuildDayHeader? in if case .dayHeader(let h) = row.kind { h } else { nil } }
        #expect(days.map(\.distanceTenths) == [2334, 2678])
        #expect(BuildRow.distanceTenths(of: run.rows) == 5012 && 2334 + 2678 == 5012)
        #expect(tenths(run.items(day: 0)).reduce(0, +) == days[0].distanceTenths && tenths(run.items(day: 1)).reduce(0, +) == days[1].distanceTenths)
    }

    @Test func aKilometerTripReadsKilometersInTenths() {
        // SAMPLE-DATA's example: 281,635 m is 281.6 km.
        let run = montana.run(unit: .kilometers)
        let first = run.items(day: 0).compactMap { item -> TimelineDistance? in if case .drive(let d) = item.kind { d.distance } else { nil } }.first
        #expect(first == .tenths(2816, .kilometers) && first.map(TimelineLines.words) == "281.6 km")
    }

    @Test func aDriveWhoseDistanceIsUnknownReadsAsTheRowDoesWhileLoading() throws {
        // `distanceTenths` is nil only for a drive with no leg; a drive that has a route but no figure says what the row says while it works.
        var rows = montana.run().rows
        let at = try #require(rows.firstIndex { $0.drive?.toStopID == montana.id("Sandpoint") })
        guard case .drive(var d) = rows[at].kind else { Issue.record("a drive row"); return }
        d.distanceTenths = nil
        rows[at].kind = .drive(d)
        let items = TripTimeline.items(day: 1, rows: rows, locale: TimelineLines.us)
        #expect(lines(items).contains("Working out the drive…"))
        #expect(!lines(items).contains { $0.hasPrefix("2 h 1 min") })
    }

    @Test func theHeaderReadsTheTripsTenthsInItsUnit() {
        func header(_ tenths: Int?, _ unit: DistanceUnit) -> BuildHeader {
            BuildHeader(name: "Montana Loop", startDay: TimelineMontana.firstDay, endDay: TimelineMontana.firstDay.adding(days: 1), dayCount: 2, stopCount: 5,
                        drivingShownMinutes: 617, engineDrivingSeconds: 37_000, drivingMeters: 806_603, distanceTenths: tenths, distanceUnit: unit,
                        drivingIncludesEstimate: false, issueCount: 0, isPinned: false)
        }
        let us = TimelineLines.us
        #expect(TripView.distanceText(header(5012, .miles), isLoadingDrives: false, locale: us) == "501.2 mi")
        #expect(TripView.distanceText(header(8066, .kilometers), isLoadingDrives: false, locale: us) == "806.6 km")
        #expect(TripView.distanceText(header(nil, .miles), isLoadingDrives: false, locale: us) == "–")
        #expect(TripView.distanceText(header(5012, .miles), isLoadingDrives: true, locale: us) == "–")
    }
}

// MARK: 6. A row for each drive's lines, carrying the drive's index

@Suite("Timeline: each drive carries its index (R19-11)") struct TripTimelineDriveIndexTests {
    private func indexes(_ items: [TimelineItem]) -> [(index: Int, id: String)] {
        items.compactMap {
            switch $0.kind {
            case .drive(let d): (d.index, $0.id)
            case .driveLoading(let index): (index, $0.id)
            default: nil
            }
        }
    }

    private func check(_ run: TimelineRun, _ name: String) {
        let order = run.costOrder
        var seen: [Int] = []
        for day in 0..<run.stored.dayCount {
            for (index, id) in indexes(run.items(day: day)) {
                #expect(order.indices.contains(index) && id == "\(order[index])-drive", "\(name), day \(day + 1): drive \(index) is \(id)")
                seen.append(index)
            }
        }
        #expect(seen.sorted() == Array(order.indices), "\(name): every drive of the trip once, whichever day shows it")
    }

    @Test func theIndexOfEveryDriveIsItsPlaceInTheCostInputsOrder() {
        check(montana.run(), "Montana")
        check(montana.run(settings: .none), "Montana, no day start (every drive untimed)")
        check(TimelineMontana(["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Kootenai Falls", "Sandpoint", "Spokane"]).run(settings: .none, skipped: ["Kootenai Falls"]),
              "Montana, Kootenai skipped, no day start")
        check(TimelineMontana(["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Kootenai Falls", "Sandpoint", "Spokane"]).run(skipped: ["Kootenai Falls"]), "Montana, Kootenai skipped")
        check(TimelineEvening().run(), "the evening-before trip")
    }

    @Test func aDriveStillBeingWorkedOutHasItsIndexToo() {
        check(montana.run(loading: true), "Montana, loading")
    }

    @Test func theLegsSentenceCarriesNoFuel() throws {
        // A screen passes `fuel:` to the leg's sentence or draws the drive's lines, never both (or the fuel is read twice): this screen draws
        // neither yet, and the sentence holds no fuel, gallons or price.
        for day in 0..<2 {
            for leave in leaves(montana.run().items(day: day)) {
                let spoken = TimelineLines.plain(leave.spoken).lowercased()
                #expect(!spoken.contains("fuel") && !spoken.contains("gal") && !spoken.contains("$") && !spoken.contains("dollar"), "\(leave.spoken)")
            }
        }
    }
}

// MARK: 8. The evening-before drive belongs to the day it is driven on

@Suite("Timeline: the evening-before drive (R19-3)") struct TripTimelineEveningBeforeTests {
    private let e = TimelineEvening()

    @Test func theDayBeforeEndsWithTheDrivesLeaveDriveAndPark() throws {
        let items = e.run().items(day: 0)
        #expect(items.suffix(3).map(\.id) == ["\(e.b.id)-leave", "\(e.b.id)-drive", "\(e.b.id)-park"])
        guard case .leave(let leave) = items[items.count - 3].kind else { Issue.record("a leave"); return }
        #expect(leave.title == "Leave A" && leave.detail == .eveningBefore)
        #expect(leave.leaveBy == TimelineEvening.at(0, 19, 30), "when A's window ends")
    }

    @Test func theNextDayOpensAtItsFirstStopWithNoDriveInto() throws {
        let items = e.run().items(day: 1)
        let first = try #require(items.first)
        #expect(first.id == "\(e.b.id)-stop", "\(lines(items))")
        #expect(!items.contains { $0.id.hasPrefix("\(e.b.id)-") && $0.id != "\(e.b.id)-stop" })
        // Its first leave is the drive on to C, on B's clock.
        #expect(leaves(items).first?.title == "Leave B")
    }

    @Test func theTimelineAgreesWithTheDayScheduleFacts() throws {
        let run = e.run()
        let day0 = run.items(day: 0), day1 = run.items(day: 1)
        let facts0 = try #require(e.facts(0)), facts1 = try #require(e.facts(1))
        // The day's Arrive is the evening drive's park time, its Leave the day's first leave, and the route ends where the drive does.
        let evening = try #require(day0.compactMap { item -> TimelineItem.Drive? in if case .drive(let d) = item.kind, item.id == "\(e.b.id)-drive" { d } else { nil } }.first)
        #expect(facts0.arrive == evening.park && facts0.arriveIsAbout && facts0.routeTo == "B")
        #expect(facts0.leave == leaves(day0).first?.leaveBy)
        // The next day opens at B and leaves on its first drive after it.
        #expect(facts1.routeFrom == "B" && facts1.leave == leaves(day1).first?.leaveBy)
        // Every drive of the trip is on exactly one day's timeline.
        #expect(day0.filter(isDrive).count + day1.filter(isDrive).count == 3)
    }
}
