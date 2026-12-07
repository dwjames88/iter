import Foundation
import IterAstro
import IterModel
import IterPlan
import IterSky

/// What the row mapping needs beyond the layout.
struct BuildRowContext {
    struct StopScores: Equatable {
        var scores: [LightWindowKind: Int] = [:]
        /// A better forecast is still loading.
        var improving = false
    }

    var trip: Trip
    var scores: [UUID: StopScores]
    /// The pair each stop's incoming drive is asked for as.
    var pairFor: [UUID: LegKey]
    var states: [LegKey: DriveLegState]
    var basis: [LegKey: DriveBasis]
}

/// What the layout knows about each stop's schedule and each day's driving, found once per mapping.
struct BuildLayoutFacts {
    /// Every leg driven on a day, with the day it is driven on.
    struct Driving {
        var seconds: TimeInterval = 0
        var shownMinutes = 0
        var estimated = false
    }

    var schedules: [UUID: StopSchedule] = [:]
    /// The stop before each stop in trip order.
    var previous: [UUID: Stop] = [:]
    var driving: [Int: Driving] = [:]

    init(layout: TripDayLayout) {
        for group in layout.groups {
            for entry in group.stops {
                if let schedule = entry.schedule { schedules[entry.id] = schedule }
                if let before = entry.previous { previous[entry.id] = before }
            }
        }
        // A drive belongs to the day it is driven on: the day of the stop it arrives at, except an evening-before transfer, which
        // is driven the day before. "Evening before" is the rule the scheduler used (the drive item carries `StopSchedule.transferTiming`),
        // not the trip's setting, so a leave after an overnight lodging counts toward the morning's day.
        for group in layout.groups {
            for item in group.items {
                let drive: TripDriveItem
                switch item {
                case .driveIn(let d), .drive(let d): drive = d
                case .stop, .addStop: continue
                }
                guard let leg = drive.leg else { continue }
                var day = group.index
                if drive.transferTiming == .eveningBefore,
                   let previous = group.stops.first(where: { $0.id == drive.toStopID })?.previous { day = previous.dayIndex }
                var total = driving[day] ?? Driving()
                total.seconds += leg.seconds
                if let leaveBy = drive.leaveBy { total.shownMinutes += BuildClock.minutes(from: leaveBy, to: leaveBy.addingTimeInterval(leg.seconds)) }
                else { total.shownMinutes += Int((leg.seconds / 60).rounded()) }
                if leg.isEstimate { total.estimated = true }
                driving[day] = total
            }
        }
    }
}

/// Pure mapping from the plan's layout (IterPlan) to the builder's plain values. No clock, no store, no I/O.
enum BuildRowFactory {
    static func rows(layout: TripDayLayout, context: BuildRowContext) -> [BuildRow] {
        let facts = BuildLayoutFacts(layout: layout)
        return TripBuilderRow.make(layout).map { row in
            BuildRow(id: row.id, day: row.day, kind: kind(of: row, layout: layout, facts: facts, context: context), position: row.position)
        }
    }

    private static func kind(of row: TripBuilderRow, layout: TripDayLayout, facts: BuildLayoutFacts, context: BuildRowContext) -> BuildRow.Kind {
        switch row.kind {
        case .dayHeader(let group): .dayHeader(dayHeader(group, facts: facts, context: context))
        case .suggestion(let s): .suggestion(BuildSuggestion(dayIndex: s.dayIndex, order: s.order, issuesBefore: s.issuesBefore,
                                                              issuesAfter: s.issuesAfter))
        case .conflicts(let n): .conflicts(n)
        case .stop(let entry): .stop(stop(entry, context: context))
        case .drive(let item): .drive(drive(item, schedule: facts.schedules[item.toStopID], context: context))
        case .footer(let day, let overnight): .footer(day: day, overnight: overnight.map(overnight(_:)))
        case .transfer(let item, let night):
            .transfer(BuildTransfer(day: row.day, drive: item.map { drive($0, schedule: facts.schedules[$0.toStopID], context: context) },
                                    timing: context.trip.transferTiming(intoDay: row.day), canChooseTiming: row.day > 0,
                                    overnight: overnightOfTransfer(item, boundary: night, day: row.day, facts: facts, context: context)))
        }
    }

    /// Where you slept before the transfer into `day`. The layout puts you near the destination when the trip asks for an evening-before
    /// transfer, but when the scheduler used the morning rule instead (the previous stop is a lodging you slept at) you slept
    /// at that stop.
    private static func overnightOfTransfer(_ item: TripDriveItem?, boundary: OvernightBoundary?, day: Int, facts: BuildLayoutFacts,
                                            context: BuildRowContext) -> BuildOvernight? {
        if let item, item.transferTiming == .morning, context.trip.transferTiming(intoDay: day) == .eveningBefore,
           let slept = facts.previous[item.toStopID] {
            return BuildOvernight(afterDay: boundary?.afterDay ?? day - 1,
                                  place: slept.place.locality.isEmpty ? slept.place.name : slept.place.locality,
                                  coordinate: slept.place.coordinate)
        }
        return boundary.map(overnight(_:))
    }

    static func overnight(_ boundary: OvernightBoundary) -> BuildOvernight {
        BuildOvernight(afterDay: boundary.afterDay, place: boundary.place, coordinate: boundary.coordinate)
    }

    // MARK: Days

    static func best(of group: TripDayGroup, context: BuildRowContext) -> BuildBestWindow? {
        var best: BuildBestWindow?
        var first: BuildBestWindow?
        for entry in group.stops where entry.stop.kind == .light {
            guard let window = entry.sessionWindow else { continue }
            let score = context.scores[entry.id]?.scores[entry.stop.session]
            let candidate = BuildBestWindow(stopID: entry.id, kind: window.kind, score: score, start: window.span.start,
                                            end: window.span.end, timeZone: entry.stop.place.timeZone)
            if first == nil { first = candidate }
            if let score, score > (best?.score ?? -1) { best = candidate }
        }
        return best ?? first
    }

    static func dayHeader(_ group: TripDayGroup, facts: BuildLayoutFacts, context: BuildRowContext) -> BuildDayHeader {
        let driving = facts.driving[group.index] ?? .init()
        let moon = moonPhase(of: group)
        return BuildDayHeader(index: group.index, date: group.date, sunrise: group.sunrise, sunset: group.sunset, timeZone: group.timeZone,
                              stopCount: group.stopCount, drivingSeconds: driving.seconds, hasEstimatedDrive: driving.estimated,
                              conflictCount: group.conflictCount, best: best(of: group, context: context),
                              drivingShownMinutes: driving.shownMinutes, light: lightSpans(of: group),
                              moonIllumination: moon?.illumination, moonPhaseName: moon?.name)
    }

    /// The light bar's events: the morning's at the day's first light stop and the evening's at its last. A stop's windows are the
    /// engine's for its place and the day, so the events are read off them exactly as `LightEngine.geometry` laid them out; an event
    /// that is only a window edge in a polar day (no sunrise, no sunset) is left nil.
    static func lightSpans(of group: TripDayGroup) -> DayLightSpans {
        let lit = group.stops.filter { $0.stop.kind == .light && !$0.windows.isEmpty }
        func span(_ entry: TripStopEntry, _ kind: LightWindowKind) -> TimeSpan? { entry.windows.first { $0.kind == kind }?.span }
        var out = DayLightSpans()
        if let first = lit.first {
            let blue = span(first, .blueMorning), golden = span(first, .goldenMorning)
            out.morning = .init(stopID: first.id, timeZone: first.stop.place.timeZone, civilDawn: blue?.start,
                                sunrise: golden?.start, sixDegreesUp: golden?.end)
        }
        if let last = lit.last {
            let golden = span(last, .goldenEvening), blue = span(last, .blueEvening)
            // Sunset is where golden evening ends and blue evening starts; without both there is no sunset to show.
            let sunset = golden.flatMap { g in blue.flatMap { $0.start == g.end ? g.end : nil } }
            out.evening = .init(stopID: last.id, timeZone: last.stop.place.timeZone, sixDegreesDown: golden?.start, sunset: sunset,
                                civilDusk: blue?.end)
        }
        return out
    }

    /// The moon for the day as `LightEngine.dayLight` has it: the phase at the start of the night window, else at local noon. The
    /// day's first stop supplies the windows; with no stop there is no moon to show. (A phase is the same at every place.)
    static func moonPhase(of group: TripDayGroup) -> MoonPhase? {
        guard let first = group.stops.first else { return nil }
        let night = first.windows.first { $0.kind == .night }?.span.start
        let at = night ?? group.date.noon(in: first.stop.place.timeZone)
        return Astronomy().moonPhase(at: at)
    }

    static func dayItems(layout: TripDayLayout, context: BuildRowContext) -> [BuildDayItem] {
        layout.groups.map { group in
            let best = best(of: group, context: context)
            return BuildDayItem(index: group.index, date: group.date, stopCount: group.stopCount,
                                primarySession: best?.kind ?? group.stops.first?.stop.session, bestScore: best?.score,
                                hasConflict: group.hasConflict)
        }
    }

    // MARK: Stops

    static func stop(_ entry: TripStopEntry, context: BuildRowContext) -> BuildStop {
        let stop = entry.stop
        let schedule = entry.schedule
        let scores = context.scores[stop.id] ?? .init()
        let options = entry.windows.map { window in
            BuildWindowOption(kind: window.kind, start: window.span.start, end: window.span.end, score: scores.scores[window.kind])
        }
        let isLight = stop.kind == .light
        var arriveAbout: Date?
        if schedule?.leaveRule == .flexible, let leaveBy = schedule?.leaveBy, let leg = schedule?.legFromPrevious {
            arriveAbout = leaveBy.addingTimeInterval(leg.seconds)
        }
        return BuildStop(
            id: stop.id, placeID: stop.place.id, number: entry.number, name: stop.place.name, locality: stop.place.locality,
            coordinate: stop.place.coordinate, kind: stop.kind, session: stop.session, timeZone: stop.place.timeZone,
            time: isLight ? (schedule?.setUpBy ?? schedule?.arriveBy) : schedule?.arriveBy,
            timeLabel: isLight ? .setUp : .arrive,
            parkAt: isLight ? schedule?.arriveBy : nil,
            walkInMinutes: stop.place.walkInMinutes, setUpBufferMinutes: stop.setUpBufferMinutes, dwellMinutes: stop.dwellMinutes,
            shootUntil: schedule?.departAt, fixedArrival: stop.fixedArrival, options: options,
            score: isLight ? scores.scores[stop.session] : nil, scoreIsImproving: isLight && scores.improving,
            note: stop.note,
            // A drive that does not fit is shown on the drive row, not twice.
            issues: entry.conflicts.compactMap { issue in
                if case .driveDoesNotFit = issue { return nil }
                return BuildIssue(issue)
            },
            windowStart: isLight ? schedule?.window?.start : nil, windowEnd: isLight ? schedule?.window?.end : nil,
            setUpBy: isLight ? schedule?.setUpBy : nil, arriveAbout: arriveAbout)
    }

    // MARK: Drives

    static func drive(_ item: TripDriveItem, schedule: StopSchedule? = nil, context: BuildRowContext) -> BuildDrive {
        let pair = context.pairFor[item.toStopID]
        let state = pair.flatMap { context.states[$0] } ?? .loading
        var basis: DriveBasis?
        if item.leg != nil { basis = pair.flatMap { context.basis[$0] } ?? .estimate }
        if item.isEstimate { basis = .estimate }
        var arrive: Date?
        if let leaveBy = item.leaveBy, let leg = item.leg { arrive = leaveBy.addingTimeInterval(leg.seconds) }
        return BuildDrive(toStopID: item.toStopID, fromName: item.fromName, fromLocality: item.fromLocality, fromStart: item.fromStart,
                          state: state, seconds: item.leg?.seconds, meters: item.leg?.meters, isEstimate: item.isEstimate,
                          basis: basis, leaveBy: item.leaveBy, leaveZone: item.leaveZone,
                          issue: item.shortBySeconds.map { .driveDoesNotFit(shortBySeconds: $0) }, note: item.note,
                          transferTiming: item.transferTiming, arrive: arrive, marginSeconds: schedule?.safetyMargin ?? 0,
                          parkBy: schedule?.arriveBy, spareSeconds: schedule?.spareSeconds, rule: schedule?.leaveRule)
    }
}
