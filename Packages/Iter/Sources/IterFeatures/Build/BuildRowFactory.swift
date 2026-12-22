import Foundation
import IterAstro
import IterCosts
import IterModel
import IterPlan
import IterSky

/// What the row mapping needs beyond the layout.
struct BuildRowContext {
    struct StopScores: Equatable {
        var scores: [LightWindowKind: Int] = [:]
        /// A better forecast is still loading.
        var improving = false
        /// The skyline's effect on each window from the stop's report for its day. Empty is unknown (no report, or no terrain horizon);
        /// it never means "takes nothing", which is an entry with `lostSeconds == 0`.
        var terrain: [LightWindowKind: ConditionsTerrain] = [:]
    }

    /// A skipped stop (E25 g): left out of `trip` and the layout, so the drive bridges it, and drawn in its place. `before` is the kept stop
    /// of the same day it sits in front of; nil when no kept stop follows it that day, and it then closes its day's card.
    struct Skipped: Equatable {
        var stop: Stop
        var before: UUID?
    }

    /// The trip the layout was made from: the kept stops only.
    var trip: Trip
    var scores: [UUID: StopScores]
    /// The pair each stop's incoming drive is asked for as.
    var pairFor: [UUID: LegKey]
    var states: [LegKey: DriveLegState]
    var basis: [LegKey: DriveBasis]
    /// The unit the drives' distances are given in (the region's).
    var unit: DistanceUnit = .miles
    /// The trip's skipped stops in trip order.
    var skipped: [Skipped] = []
}

/// What the layout knows about each stop's schedule and what each day's drives read on the timeline, found once per mapping. It decides
/// nothing about which rule a transfer used or which day a drive belongs to: the plan did (`StopSchedule.transferTiming`,
/// `TripDriveItem.drivenOnDay`, `TripDayGroup.drivingSeconds`, `TripDayGroup.overnightAfter`).
struct BuildLayoutFacts {
    var schedules: [UUID: StopSchedule] = [:]
    /// Per day, the minutes of its drives as the timeline shows them (`BuildDrive.shownMinutes`).
    var shownMinutes: [Int: Int] = [:]
    /// Each drive's distance in tenths of the unit, by the stop it arrives at, and each day's: the cost core's own arithmetic (RP21), the
    /// legs' metres rounded to tenths once each and added up, never rounded again. A day with no drive reads 0; an unknown leg, nil.
    var tenths: [UUID: Int] = [:]
    var dayTenths: [Int: Int?] = [:]

    init(layout: TripDayLayout, unit: DistanceUnit = .miles) {
        var costLegs: [CostLeg] = []
        var costed: [UUID] = []
        for group in layout.groups {
            for entry in group.stops { if let schedule = entry.schedule { schedules[entry.id] = schedule } }
            for item in group.items {
                let drive: TripDriveItem
                switch item {
                case .driveIn(let d), .drive(let d): drive = d
                case .stop, .addStop: continue
                }
                guard let leg = drive.leg else { continue }
                shownMinutes[drive.drivenOnDay, default: 0] += Scheduler.shownMinutes(seconds: leg.seconds, leaveBy: drive.leaveBy)
                costLegs.append(CostLeg(dayIndex: drive.drivenOnDay, meters: leg.meters))
                costed.append(drive.toStopID)
            }
        }
        let summary = TripCosts.compute(dayCount: layout.groups.count, legs: costLegs, lodging: [], vehicle: nil, fuel: FuelSettings())
        func pick(_ miles: Int?, _ kilometers: Int?) -> Int? { unit == .miles ? miles : kilometers }
        for (id, cost) in zip(costed, summary.legs) {
            if let value = pick(cost.tenthsOfMiles, cost.tenthsOfKilometers) { tenths[id] = value }
        }
        for (index, day) in summary.days.enumerated() { dayTenths[index] = pick(day.tenthsOfMiles, day.tenthsOfKilometers) }
    }
}

/// Pure mapping from the plan's layout (IterPlan) to the builder's plain values. No clock, no store, no I/O.
enum BuildRowFactory {
    static func rows(layout: TripDayLayout, context: BuildRowContext) -> [BuildRow] {
        let facts = BuildLayoutFacts(layout: layout, unit: context.unit)
        var rows = TripBuilderRow.make(layout).map { row in
            BuildRow(id: row.id, day: row.day, kind: kind(of: row, layout: layout, facts: facts, context: context), position: row.position)
        }
        // A skipped stop keeps its row in its place (4.4): before the kept stop it precedes on its day, so after that stop's Leave row, or
        // at the foot of its day when no kept stop follows. Every row that is neither a day's first nor its last is `.middle`.
        for skipped in context.skipped {
            let anchor = skipped.before.map { "stop-\($0)" } ?? "addStop-\(skipped.stop.dayIndex)"
            guard let index = rows.firstIndex(where: { $0.id == anchor }) else { continue }
            rows.insert(BuildRow(id: "stop-\(skipped.stop.id)", day: skipped.stop.dayIndex, kind: .stop(skippedStop(skipped.stop)), position: .middle),
                        at: index)
        }
        return rows
    }

    /// The trip's skipped stops in trip order, each with the kept stop it sits in front of on its own day. Pure: the caller read which stops
    /// are skipped.
    static func skippedStops(in trip: Trip, skipped ids: Set<UUID>) -> [BuildRowContext.Skipped] {
        guard !ids.isEmpty else { return [] }
        let ordered = trip.stopsInTripOrder
        return ordered.enumerated().compactMap { index, stop in
            guard ids.contains(stop.id) else { return nil }
            let next = ordered.dropFirst(index + 1).first { !ids.contains($0.id) }
            return BuildRowContext.Skipped(stop: stop, before: next.flatMap { $0.dayIndex == stop.dayIndex ? $0.id : nil })
        }
    }

    /// A skipped stop's card: its name and place, no number, no time, no score, no issue (4.4 Skipped stop).
    static func skippedStop(_ stop: Stop) -> BuildStop {
        BuildStop(
            id: stop.id, placeID: stop.place.id, number: 0, name: stop.place.name, locality: stop.place.locality,
            coordinate: stop.place.coordinate, kind: stop.kind, session: stop.session, timeZone: stop.place.timeZone, time: nil,
            timeLabel: stop.kind == .light ? .setUp : .arrive, parkAt: nil, walkInMinutes: stop.place.walkInMinutes,
            setUpBufferMinutes: stop.setUpBufferMinutes, dwellMinutes: stop.dwellMinutes, shootUntil: nil, fixedArrival: stop.fixedArrival,
            options: [], score: nil, scoreIsImproving: false, note: stop.note, issues: [], isSkipped: true)
    }

    private static func kind(of row: TripBuilderRow, layout: TripDayLayout, facts: BuildLayoutFacts, context: BuildRowContext) -> BuildRow.Kind {
        switch row.kind {
        case .dayHeader(let group): .dayHeader(dayHeader(group, facts: facts, context: context))
        case .suggestion(let s): .suggestion(BuildSuggestion(dayIndex: s.dayIndex, order: s.order, issuesBefore: s.issuesBefore,
                                                              issuesAfter: s.issuesAfter))
        case .conflicts(let n): .conflicts(n)
        case .stop(let entry): .stop(stop(entry, context: context))
        case .drive(let item): .drive(drive(item, schedule: facts.schedules[item.toStopID], context: context, distanceTenths: facts.tenths[item.toStopID]))
        case .footer(let day, let overnight): .footer(day: day, overnight: overnight.map(overnight(_:)))
        case .transfer(let item, let night):
            .transfer(BuildTransfer(day: row.day,
                                    drive: item.map { drive($0, schedule: facts.schedules[$0.toStopID], context: context, distanceTenths: facts.tenths[$0.toStopID]) },
                                    timing: context.trip.transferTiming(intoDay: row.day), canChooseTiming: row.day > 0,
                                    overnight: night.map(overnight(_:))))
        }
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
        let moon = moonPhase(of: group)
        return BuildDayHeader(index: group.index, date: group.date, sunrise: group.sunrise, sunset: group.sunset, timeZone: group.timeZone,
                              stopCount: group.stopCount, drivingShownMinutes: facts.shownMinutes[group.index] ?? 0,
                              engineDrivingSeconds: group.drivingSeconds, distanceTenths: facts.dayTenths[group.index] ?? nil,
                              hasEstimatedDrive: group.hasEstimatedDrive,
                              conflictCount: group.conflictCount, best: best(of: group, context: context), light: lightSpans(of: group),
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
        // E24: when direct light is really on the place, only where the stop has a window and its report has a known terrain horizon.
        var effectiveWindow: TimeSpan?, terrainLostSeconds: TimeInterval?
        if isLight, let window = schedule?.window, let terrain = scores.terrain[stop.session] {
            terrainLostSeconds = terrain.lostSeconds
            effectiveWindow = terrain.lostSeconds > 0 ? terrain.effectiveSpan : window
        }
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
            setUpBy: isLight ? schedule?.setUpBy : nil, arriveAbout: arriveAbout,
            effectiveWindow: effectiveWindow, terrainLostSeconds: terrainLostSeconds)
    }

    // MARK: Drives

    static func drive(_ item: TripDriveItem, schedule: StopSchedule? = nil, context: BuildRowContext, distanceTenths: Int? = nil) -> BuildDrive {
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
                          parkBy: schedule?.arriveBy, spareSeconds: schedule?.spareSeconds, rule: schedule?.leaveRule,
                          dayStart: schedule?.dayStart, distanceTenths: distanceTenths)
    }

    // MARK: Cost basis

    /// The driving the cost model takes (`TripCostBasis.driving`): the drive rows' shown minutes per drive in `TripCostInputs.drives` order,
    /// each day's (`BuildDayHeader.drivingShownMinutes`) and the trip's (`BuildHeader.drivingShownMinutes`), each nil while a drive it
    /// depends on is loading. No minute is worked out here: they are the rows' own.
    static func driving(layout: TripDayLayout, rows: [BuildRow]) -> DrivingMinutes {
        var byStop: [UUID: BuildDrive] = [:]
        for case let drive? in rows.map(\.drive) { byStop[drive.toStopID] = drive }
        var perLeg: [Int?] = []
        var loadingDays = Set<Int>()
        for item in TripCostInputs.drives(layout) {
            let drive = byStop[item.toStopID]
            if drive?.state == .loading {
                perLeg.append(nil)
                loadingDays.insert(item.drivenOnDay)
            } else {
                perLeg.append(drive?.shownMinutes)
            }
        }
        var days: [Int: Int] = [:]
        for case .dayHeader(let header) in rows.map(\.kind) { days[header.index] = header.drivingShownMinutes }
        let perDay = layout.groups.map { loadingDays.contains($0.index) ? nil : days[$0.index] }
        return DrivingMinutes(perLeg: perLeg, perDay: perDay, trip: loadingDays.isEmpty ? BuildRow.drivingShownMinutes(of: rows) : nil)
    }
}
