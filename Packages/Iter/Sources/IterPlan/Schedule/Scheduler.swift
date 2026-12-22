import Foundation
import IterModel

/// The backward schedule ("leave by 4:25") and light-first ordering suggestions. Pure: geometry and arithmetic only, no
/// clock, no I/O, no weather. Session windows and drive legs come in as values.
public struct Scheduler: Sendable {
    public init() {}

    // MARK: Schedule

    /// Stops in trip order (day-major, array order within a day). For each stop:
    ///
    /// **Light stops** (`kind == .light`)
    /// - window = its session window; absent gives `.windowMissing` and nil times (a `fixedArrival` on such a stop is still
    ///   honoured as `arriveBy`).
    /// - setUpBy = window start − set-up buffer; arriveBy = setUpBy − walk-in (equal to setUpBy when the walk-in is unknown).
    ///   A `fixedArrival`, when set, overrides `arriveBy` (the user said when they will be there); `setUpBy` is unchanged.
    /// - departAt = window start + dwell when dwell > 0, else the window end (you shoot through it).
    ///
    /// **Lodging and waypoints**: no light window, so no `.windowMissing`.
    /// - arriveBy = `fixedArrival` on the stop's own day in the stop's own time zone when set (a constraint).
    ///   Otherwise it has no deadline of its own (`LeaveRule.flexible`) and is timed one of two ways:
    ///   - **Inside a day** (the previous stop is on the same day): chained. `leaveBy` is the previous stop's `departAt`,
    ///     arriveBy = that plus the drive, an estimate that is not a constraint, and no margin is taken. With no previous
    ///     stop or no known departure, both are nil.
    ///   - **Opening a day** (the previous stop is on an earlier day, or there is none) under the morning rule: timed
    ///     backward from the next bound stop of its own day, so it is not chained from the evening before. That stop's
    ///     leave-by is when this one must be left, so arriveBy = that minus the dwell and leaveBy = arriveBy − drive − margin.
    ///     Several flexible stops in a row are timed back in turn. `departAt` is nil (nothing is known beyond "by then"), and
    ///     so is every time when the day has no bound stop to time it from, unless the day has a start (below). With the
    ///     evening-before setting the stop is chained.
    /// - departAt = arrival + dwell. A lodging with dwell 0 is "overnight": `departAt` is nil, and the next stop is free
    ///   whenever its own leave-by says.
    ///
    /// **Drives**
    /// - leaveBy = arriveBy − drive − margin, with margin = `LiveSchedule.safetyMargin(forDriveSeconds:)` (5 minutes + 10 % of
    ///   the drive: the very function Go uses, so a leg has one leave-by in the plan and on the day). The drive is the supplied
    ///   leg, else a straight-line estimate marked `.driveEstimated`. A stop with no deadline of its own takes no margin.
    /// - The previous stop frees you at its `departAt`. Leaving earlier, margin included, gives `.driveDoesNotFit`; the spare
    ///   (`spareSeconds`) is leaveBy − that time. Checked across days too, so an overnight drive is verified rather than
    ///   assumed. A nil `departAt` (overnight lodging, missing window) is not checked and has no spare.
    /// - **Start place**: the trip's first stop gets its drive from `start` (leg key `start.id → first.id`), `fromStart = true`,
    ///   and a leaveBy. With no start place its leaveBy is nil. The start is never checked for fit: you leave when you like.
    /// - For a stop whose previous stop is on an earlier day, the trip's transfer timing into that day applies, and
    ///   `transferTiming` reports the rule actually used. Morning is as above. `.eveningBefore`: leaveBy = the previous stop's
    ///   `departAt` (nil when unknown), and the drive does not fit only when leaveBy + drive + margin is after this stop's
    ///   arriveBy: it must end a margin before. If the previous stop is an overnight lodging the evening option has no
    ///   meaning (you are already asleep there), so the morning rule applies and `transferTiming` says `.morning`.
    /// - `.outOfOrder` when, on the same day, this window starts before the previous stop's window.
    ///
    /// **Day start** (E25, `days`; `.none` gives no day a start). It governs flexible stops only: a bound stop's times come
    /// from its window or fixed arrival and are never measured against it.
    /// - A day's start is its own (`DaySettings.startOverrides`) or the trip's (`DaySettings.start`), on the day's date in the
    ///   zone of the place the day starts from: the previous stop's, else the start place's, else the stop's own.
    /// - A flexible stop opening a day under the morning rule leaves at the start, or when the previous stop frees you if that
    ///   is later (its `departAt`, or its arrival when it has none, as an overnight lodging), which flags the day `.noRest`.
    ///   The stops after it are chained as above: arriveBy = leave + drive, departAt = arriveBy + dwell, no margin. With no
    ///   drive into it (the trip's first stop with no start place) it is arrived at then. When a bound stop follows in the day,
    ///   this is done only if the run still leaves for it by its leave-by; otherwise the run is timed back as above and the day
    ///   is flagged by cause: `.noRest` when the previous stop frees you after the leave-by it is timed back to, and
    ///   `.beforeDayStart` when leaving at the start would miss the bound stop too and that leave-by is before the start.
    ///   `StopSchedule.dayStart` holds the start on that stop.
    /// - Each day's driving, every drive as the timeline shows it on the day it is driven, over `drivingLimitMinutes` flags the
    ///   day `.overDrivingLimit`; the day's last arrival after `latestArrival` on its date in that stop's zone flags it
    ///   `.pastLatestArrival`, and a drive made the evening before arrives on that evening's day. Flags move no time, and
    ///   compare minutes as they are shown.
    /// - Skipped stops are dropped by the caller before scheduling; stops are paired in order, so the legs bridge them.
    public func schedule(trip: Trip, start: Place?, windows: SessionWindows, legs: [LegKey: Leg],
                         days: DaySettings = .none) -> TripSchedule {
        run(stops: Self.ordered(trip.stops), trip: trip, start: start, windows: windows, legs: legs, days: days)
    }

    static func ordered(_ stops: [Stop]) -> [Stop] {
        stops.enumerated().sorted { a, b in
            a.element.dayIndex != b.element.dayIndex ? a.element.dayIndex < b.element.dayIndex : a.offset < b.offset
        }.map(\.element)
    }

    /// A flexible stop timed backward from the bound stop that follows it in its day.
    private struct BackTimed {
        var arriveBy: Date
        /// nil when there is no drive into the stop (the trip's first stop with no start place).
        var leaveBy: Date?
        var margin: TimeInterval
    }

    private func run(stops: [Stop], trip: Trip, start: Place?, windows: SessionWindows, legs: [LegKey: Leg],
                     days: DaySettings) -> TripSchedule {
        var result: [StopSchedule] = []
        var previous: (stop: Stop, window: TimeSpan?, arriveBy: Date?, departAt: Date?)?
        var backTimed: [UUID: BackTimed] = [:]
        var dayFlags: [Int: [DayFlag]] = [:]
        /// Per day, the minutes of the drives made that day as the timeline shows them (`BuildDrive.shownMinutes`).
        var drivingMinutes: [Int: Int] = [:]
        func flag(_ value: DayFlag, onDay day: Int) { dayFlags[day, default: []].append(value) }
        /// The minute an instant shows in (`BuildClock.minute`): a flag compares what the timeline shows, so it never contradicts it.
        func minute(_ date: Date) -> Int { Self.shownMinute(date) }
        /// The drive into `stops[index]`: supplied, else estimated; nil for the trip's first stop with no start place.
        func leg(into index: Int) -> Leg? {
            let stop = stops[index]
            if index > 0 {
                let from = stops[index - 1]
                return legs[LegKey(from.id, stop.id)] ?? Leg.estimate(from: from.place.coordinate, to: stop.place.coordinate)
            }
            guard let start else { return nil }
            return legs[LegKey(start.id, stop.id)] ?? Leg.estimate(from: start.coordinate, to: stop.place.coordinate)
        }
        func isFlexible(_ stop: Stop) -> Bool {
            stop.kind != .light && Self.timing(for: stop, trip: trip, window: nil).constraint == nil
        }
        /// Times the run of flexible stops that starts at `index` (a day's first stop) from the bound stop after it, if any.
        /// Given the day's start (E25), the run leaves then, or when the previous stop frees you (`free`) if that is later, and
        /// is timed forward instead when no bound stop follows or when it still leaves for that stop by its leave-by: that
        /// departure is returned. Otherwise it is timed back, nil is returned, and the day is flagged by cause (see `schedule`).
        func timeOpeningRun(from index: Int, dayStart: Date?, free: Date?) -> Date? {
            let day = stops[index].dayIndex
            var leaving = dayStart
            if let dayStart, let free, free > dayStart { leaving = free }
            var end = index
            while end < stops.count, stops[end].dayIndex == day, isFlexible(stops[end]) { end += 1 }
            guard end < stops.count, stops[end].dayIndex == day else { return leaving }
            let bound = stops[end]
            let boundWindow = bound.kind == .light ? windows[bound.id] : nil
            guard let constraint = Self.timing(for: bound, trip: trip, window: boundWindow).constraint,
                  let into = leg(into: end) else { return leaving }
            var latestLeave = constraint.addingTimeInterval(-into.seconds - LiveSchedule.safetyMargin(forDriveSeconds: into.seconds))
            /// Whether the run, leaving at `time` and chained as the stops will be below, leaves for `bound` by its leave-by. An
            /// overnight lodging in the run ends the chain, so then it does not.
            func fits(leaving time: Date) -> Bool {
                var at: Date? = time
                for k in index..<end {
                    at = Self.departAt(for: stops[k], window: nil, arrival: at?.addingTimeInterval(leg(into: k)?.seconds ?? 0))
                }
                return at.map { $0 <= latestLeave } ?? false
            }
            if let leaving, fits(leaving: leaving) { return leaving }
            let missesFromStart = dayStart.map { !fits(leaving: $0) } ?? false
            for k in stride(from: end - 1, through: index, by: -1) {
                let dwell = TimeInterval(max(0, stops[k].dwellMinutes)) * 60
                let arriveBy = latestLeave.addingTimeInterval(-dwell)
                var entry = BackTimed(arriveBy: arriveBy, leaveBy: nil, margin: 0)
                if let drive = leg(into: k) {
                    entry.margin = LiveSchedule.safetyMargin(forDriveSeconds: drive.seconds)
                    entry.leaveBy = arriveBy.addingTimeInterval(-drive.seconds - entry.margin)
                    latestLeave = entry.leaveBy!
                }
                backTimed[stops[k].id] = entry
            }
            guard let dayStart, let first = backTimed[stops[index].id] else { return nil }
            let leaveBy = first.leaveBy ?? first.arriveBy
            if let free, minute(free) > minute(leaveBy) { flag(.noRest, onDay: day) }
            if missesFromStart, minute(leaveBy) < minute(dayStart) { flag(.beforeDayStart, onDay: day) }
            return nil
        }

        for (index, stop) in stops.enumerated() {
            let window = stop.kind == .light ? windows[stop.id] : nil
            var issues: [ScheduleIssue] = []
            var leaveBy: Date?
            var margin: TimeInterval = 0
            var rule: LeaveRule?
            var spare: TimeInterval?
            var leg: Leg?
            var fromStart = false
            var timing: TransferTiming?
            var dayStart: Date?
            var forward: Date?
            let times = Self.timing(for: stop, trip: trip, window: window)
            var arriveBy = times.arriveBy
            if stop.kind == .light, window == nil { issues.append(.windowMissing) }

            if let previous {
                leg = legs[LegKey(previous.stop.id, stop.id)] ?? Leg.estimate(from: previous.stop.place.coordinate, to: stop.place.coordinate)
                if stop.dayIndex > previous.stop.dayIndex { timing = trip.transferTiming(intoDay: stop.dayIndex) }
            } else if let start {
                leg = legs[LegKey(start.id, stop.id)] ?? Leg.estimate(from: start.coordinate, to: stop.place.coordinate)
                fromStart = true
            }
            if leg?.isEstimate == true { issues.append(.driveEstimated) }

            // The previous stop is an overnight lodging: the evening option has no meaning, so the morning rule is the one used
            // and the one reported.
            let overnightLodging = previous.map { $0.stop.kind == .lodging && $0.departAt == nil } ?? false
            if timing == .eveningBefore, overnightLodging { timing = .morning }
            let opensDay = previous.map { $0.stop.dayIndex < stop.dayIndex } ?? true
            let eveningBefore = timing == .eveningBefore
            var timedBack = false
            if opensDay, !eveningBefore, times.constraint == nil, isFlexible(stop) {
                if let time = days.startOverrides[stop.dayIndex] ?? days.start {
                    let zone = previous?.stop.place.timeZone ?? start?.timeZone ?? stop.place.timeZone
                    dayStart = Self.fixedInstant(time, day: trip.day(stop.dayIndex), in: zone)
                }
                forward = timeOpeningRun(from: index, dayStart: dayStart, free: previous.flatMap { $0.departAt ?? $0.arriveBy })
                if let dayStart, let forward, minute(forward) > minute(dayStart) { flag(.noRest, onDay: stop.dayIndex) }
            }
            if let entry = backTimed[stop.id] {
                timedBack = true
                arriveBy = entry.arriveBy
            }

            if let leg {
                let freeAt = previous?.departAt
                let legMargin = LiveSchedule.safetyMargin(forDriveSeconds: leg.seconds)
                if let constraint = times.constraint {
                    margin = legMargin
                    if eveningBefore {
                        // The drive starts when the previous stop frees you; it must be done a margin before this stop's arrival.
                        rule = .eveningBefore
                        if let freeAt {
                            leaveBy = freeAt
                            let done = freeAt.addingTimeInterval(leg.seconds + legMargin)
                            if done > constraint { issues.append(.driveDoesNotFit(shortBySeconds: done.timeIntervalSince(constraint))) }
                        }
                    } else {
                        let latest = constraint.addingTimeInterval(-leg.seconds - legMargin)
                        leaveBy = latest
                        if let freeAt {
                            rule = .deadline
                            spare = latest.timeIntervalSince(freeAt)
                            if latest < freeAt { issues.append(.driveDoesNotFit(shortBySeconds: freeAt.timeIntervalSince(latest))) }
                        } else {
                            rule = .afterOvernight
                        }
                    }
                } else if timedBack, let entry = backTimed[stop.id] {
                    // A flexible stop that opens its day: the latest time to leave, from the stop it leads to.
                    rule = .flexible
                    margin = entry.margin
                    leaveBy = entry.leaveBy
                    if let freeAt, let latest = entry.leaveBy, latest < freeAt {
                        issues.append(.driveDoesNotFit(shortBySeconds: freeAt.timeIntervalSince(latest)))
                    }
                } else {
                    rule = .flexible
                    // A flexible stop inside a day, or one chained from the evening before: you go when the previous stop frees
                    // you, and arrive after the drive. An estimate only, and no margin. A day opener under the morning rule goes
                    // at its day's departure (E25); with no day start and nothing bound to time it from it has no times at all.
                    if stop.kind != .light, let leave = (opensDay && !eveningBefore) ? forward : freeAt {
                        leaveBy = leave
                        arriveBy = leave.addingTimeInterval(leg.seconds)
                    }
                }
                // As the timeline counts it: a drive made the evening before is that day's (`TripStopEntry.drivenOnDay`).
                if days.drivingLimitMinutes != nil {
                    let drivenOn = eveningBefore ? (previous?.stop.dayIndex ?? stop.dayIndex) : stop.dayIndex
                    let shown = Self.shownMinutes(seconds: leg.seconds, leaveBy: leaveBy)
                    drivingMinutes[drivenOn, default: 0] += shown
                }
            } else if let forward {
                // The trip's first stop with no start place: the day starts there.
                arriveBy = forward
            }
            if let previous, let window, let prevWindow = previous.window,
               previous.stop.dayIndex == stop.dayIndex, window.start < prevWindow.start {
                issues.append(.outOfOrder)
            }

            let departAt = timedBack ? nil : Self.departAt(for: stop, window: window, arrival: arriveBy)
            result.append(StopSchedule(stopID: stop.id, kind: stop.kind, window: window, setUpBy: times.setUpBy, arriveBy: arriveBy,
                                       leaveBy: leaveBy, departAt: departAt, legFromPrevious: leg, fromStart: fromStart,
                                       walkInKnown: stop.place.walkInMinutes != nil, issues: issues, transferTiming: timing,
                                       safetyMargin: margin, leaveRule: rule, spareSeconds: spare, dayStart: dayStart))
            previous = (stop, window, arriveBy, departAt)
        }
        if let limit = days.drivingLimitMinutes {
            for (day, minutes) in drivingMinutes where minutes > limit { flag(.overDrivingLimit, onDay: day) }
        }
        if let latest = days.latestArrival {
            var last: [Int: (zone: TimeZone, at: Date)] = [:]
            for (index, (stop, entry)) in zip(stops, result).enumerated() {
                var day = stop.dayIndex
                var arrival = entry.arriveBy
                // A drive made the evening before arrives that evening, on the day the driving total counts it toward.
                if entry.transferTiming == .eveningBefore, index > 0, let leave = entry.leaveBy, let leg = entry.legFromPrevious {
                    day = stops[index - 1].dayIndex
                    arrival = leave.addingTimeInterval(leg.seconds)
                }
                if let arrival { last[day] = (stop.place.timeZone, arrival) }
            }
            for (day, entry) in last where minute(entry.at) > minute(Self.fixedInstant(latest, day: trip.day(day), in: entry.zone)) {
                flag(.pastLatestArrival, onDay: day)
            }
        }
        return TripSchedule(stops: result, dayFlags: dayFlags)
    }

    // MARK: Per-stop arithmetic (shared with the live schedule)

    struct StopTiming {
        var setUpBy: Date?
        var arriveBy: Date?
        /// The instant you are bound to be there by, if any: `arriveBy` when it came from a window or a fixed arrival.
        var constraint: Date? { arriveBy }
    }

    static func timing(for stop: Stop, trip: Trip, window: TimeSpan?) -> StopTiming {
        var out = StopTiming()
        if stop.kind == .light, let window {
            out.setUpBy = window.start.addingTimeInterval(-TimeInterval(stop.setUpBufferMinutes) * 60)
            out.arriveBy = out.setUpBy!.addingTimeInterval(-TimeInterval(stop.place.walkInMinutes ?? 0) * 60)
        }
        if let fixed = stop.fixedArrival {
            out.arriveBy = fixedInstant(fixed, day: trip.day(stop.dayIndex), in: stop.place.timeZone)
        }
        return out
    }

    /// When you are free to leave `stop`. See `schedule(trip:start:windows:legs:days:)`.
    static func departAt(for stop: Stop, window: TimeSpan?, arrival: Date?) -> Date? {
        let dwell = TimeInterval(max(0, stop.dwellMinutes)) * 60
        switch stop.kind {
        case .light:
            guard let window else { return nil }
            return dwell > 0 ? window.start.addingTimeInterval(dwell) : window.end
        case .lodging:
            guard let arrival, dwell > 0 else { return nil }
            return arrival.addingTimeInterval(dwell)
        case .waypoint:
            return arrival?.addingTimeInterval(dwell)
        }
    }

    /// The minute an instant shows in: the instant cut to its minute (7:25:47 shows as 7:25). Whole-minute zone offsets leave the
    /// cut the same in every zone.
    public static func shownMinute(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / 60).rounded(.down)) }

    /// A drive's minutes as the timeline shows them: with a leave-by, the difference of its leave and arrive times as displayed
    /// (each cut to the minute); without one, its seconds rounded to the nearest minute. The one rule the driving limit above, the
    /// timeline's day totals and the corridor's detours share (DESIGN 6.1).
    public static func shownMinutes(seconds: TimeInterval, leaveBy: Date?) -> Int {
        guard let leaveBy else { return Int((seconds / 60).rounded()) }
        return shownMinute(leaveBy.addingTimeInterval(seconds)) - shownMinute(leaveBy)
    }

    /// The instant of a wall-clock time on a day in a zone. A time that does not exist there (the hour skipped when clocks
    /// spring forward, e.g. 02:30 on 2027-03-14 in America/Denver) resolves to the next valid instant: the first moment after
    /// the gap (03:00). A time that happens twice (clocks falling back) resolves to its first occurrence.
    public static func fixedInstant(_ time: LocalTime, day: LocalDay, in zone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let components = DateComponents(year: day.year, month: day.month, day: day.day, hour: time.hour, minute: time.minute)
        let direct = calendar.date(from: components)!
        let back = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: direct)
        if back.day == day.day, back.hour == time.hour, back.minute == time.minute { return direct }
        // In a gap: Foundation shifted by the gap length. Ask for the next time that exists instead.
        let before = day.start(in: zone).addingTimeInterval(-1)
        let next = calendar.nextDate(after: before, matching: DateComponents(hour: time.hour, minute: time.minute),
                                     matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
        return next ?? direct
    }

    // MARK: Ordering

    /// Light-first order for each day, as a suggestion only. For each day the stops are sorted by the time they are bound to:
    /// a stop with a `fixedArrival` by that time on its day; a light stop by its session window start; every other stop
    /// (a lodging or waypoint with no fixed time, a light stop with no window) after those, in its current order. Stable.
    /// A suggestion is returned only when the order differs and the whole trip then has strictly fewer issues
    /// (`.driveEstimated` is not counted). Missing legs use estimates. Issues are counted as `schedule` counts them with the
    /// same `days`.
    public func suggestOrdering(trip: Trip, start: Place?, windows: SessionWindows, legs: [LegKey: Leg],
                                days: DaySettings = .none) -> [OrderingSuggestion] {
        let current = Self.ordered(trip.stops)
        let before = run(stops: current, trip: trip, start: start, windows: windows, legs: legs, days: days).issueCount
        var out: [OrderingSuggestion] = []
        for dayIndex in 0..<trip.dayCount {
            guard let candidate = lightFirst(current: current, trip: trip, dayIndex: dayIndex, windows: windows) else { continue }
            let after = run(stops: candidate.stops, trip: trip, start: start, windows: windows, legs: legs, days: days).issueCount
            if after < before {
                out.append(OrderingSuggestion(dayIndex: dayIndex, order: candidate.dayOrder.map(\.id), issuesBefore: before, issuesAfter: after))
            }
        }
        return out
    }

    /// Every consecutive pair of stops in the current order and in each day's light-first order, plus the start place's pair
    /// with each sequence's first stop, so the app knows which drives to fetch. Deduplicated, in first-seen order.
    public func legPairsNeeded(for trip: Trip, start: Place?, windows: SessionWindows) -> [LegKey] {
        let current = Self.ordered(trip.stops)
        var sequences = [current]
        for dayIndex in 0..<trip.dayCount {
            if let candidate = lightFirst(current: current, trip: trip, dayIndex: dayIndex, windows: windows) { sequences.append(candidate.stops) }
        }
        var seen = Set<LegKey>()
        var out: [LegKey] = []
        for seq in sequences {
            if let start, let first = seq.first {
                let key = LegKey(start.id, first.id)
                if seen.insert(key).inserted { out.append(key) }
            }
            for (a, b) in zip(seq, seq.dropFirst()) {
                let key = LegKey(a.id, b.id)
                if seen.insert(key).inserted { out.append(key) }
            }
        }
        return out
    }

    /// The trip's stops with one day re-sorted by bound time, or nil when that day's order would not change.
    private func lightFirst(current: [Stop], trip: Trip, dayIndex: Int, windows: SessionWindows) -> (stops: [Stop], dayOrder: [Stop])? {
        let day = current.filter { $0.dayIndex == dayIndex }
        guard day.count >= 2 else { return nil }
        let keys: [UUID: Date] = Dictionary(uniqueKeysWithValues: day.map { stop in
            if let fixed = stop.fixedArrival {
                return (stop.id, Self.fixedInstant(fixed, day: trip.day(stop.dayIndex), in: stop.place.timeZone))
            }
            if stop.kind == .light, let window = windows[stop.id] { return (stop.id, window.start) }
            return (stop.id, .distantFuture)
        })
        let sorted = day.enumerated().sorted { a, b in
            let sa = keys[a.element.id]!, sb = keys[b.element.id]!
            return sa != sb ? sa < sb : a.offset < b.offset
        }.map(\.element)
        guard sorted.map(\.id) != day.map(\.id) else { return nil }
        // Rebuild day-major with the re-sorted day in place.
        var stops: [Stop] = []
        var inserted = false
        for stop in current {
            if stop.dayIndex == dayIndex {
                if !inserted { stops.append(contentsOf: sorted); inserted = true }
            } else {
                stops.append(stop)
            }
        }
        return (stops, sorted)
    }
}
