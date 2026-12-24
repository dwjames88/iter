import Foundation
import IterCosts
import IterModel
import IterPlan

/// Where a found place goes in the trip. Transient: it names stops, so it is never `Codable`.
public struct InsertionPoint: Hashable, Sendable {
    /// The arriving stop's day, and the place's position among that day's stops (`Trip.stops(onDay:)`): immediately before the
    /// arriving stop. `TripRepository.addStop(_:to:day:session:at:)`'s `day` and `index`.
    public var dayIndex: Int
    public var index: Int
    /// The drive it splits, A→B: A is the previous stop or the start place, B the arriving stop.
    public var legKey: LegKey
    /// Both ends, so the confirmation names them ("Between Great Falls and Augusta").
    public var fromName: String
    public var toName: String
    /// The day A→B is driven on: the day before `dayIndex` for an evening-before transfer, which the confirmation's two names make
    /// visible before he agrees.
    public var drivenOnDay: Int
    /// From the facts: where on A→B the place projects, and c.
    public var legFraction: Double
    public var crossTrackMeters: Int
}

/// A per-stop conflict an add creates: the scheduler's own `ScheduleIssue` on one stop of the copy, read from its schedule, not
/// re-derived. Transient: never `Codable`.
public struct StopConflict: Hashable, Sendable {
    public var stopID: UUID
    /// The stop's place name, to name it in the confirmation ("East Glacier: Does not fit · short 23 min").
    public var stopName: String
    public var dayIndex: Int
    public var issue: ScheduleIssue
    /// Whether the shortfall rests on a straight-line drive: the drive into the stop, or the departure of the stop before it.
    public var isEstimated: Bool
}

/// The figures an add changes. Reached only through `InsertionOutcome`'s two cases, so nothing can read a figure without knowing whether
/// it is exact. Transient: never `Codable`.
public struct InsertionFigures: Hashable, Sendable {
    public struct DayDriving: Hashable, Sendable {
        public var dayIndex: Int
        /// The day's driving as the timeline shows it, before and after (`ShownDrive.dayMinutes`).
        public var minutesBefore: Int
        public var minutesAfter: Int
    }

    /// The detour, derived here and never passed in, as the day will show it: its minutes are the change in the shown driving of
    /// the days the confirmation states (`driving`, and `eveningBeforeDriving` when there is one), after the add less before, each
    /// drive cut by the scheduler's one minutes rule. Never a figure rounded on its own from seconds, so "N min more" is always the
    /// difference the driving lines print, in both outcomes, and a row shows the same figure (`Insertion.effect(adding:…)`).
    /// Routed: `.routed`, with the distance from the two new drives' shown tenths less the replaced drive's. Forecast: `.estimated`.
    public var detour: Detour
    /// The detour's own seconds, unrounded: the two drives the copy drives less the drive they replace (the split's halves, or the
    /// routed drives once both have answered). Least Detour's second key.
    public var detourSeconds: Double
    public var dwellMinutes: Int
    /// The day's last arrival (its last stop's `arriveBy`) and that stop's zone, before and after; nil when the day has no time.
    public var dayEndBefore: Date?
    public var dayEndAfter: Date?
    public var dayEndZone: TimeZone?
    /// The day's own driving (`dayIndex`), and the day before's when the drive it splits is an evening-before transfer.
    public var driving: DayDriving
    public var eveningBeforeDriving: DayDriving?
    /// The flags the copy raises on `dayIndex` that the trip does not, in the scheduler's order.
    public var flagsAdded: [DayFlag]
    /// The per-stop conflicts the add creates, in trip order: on `dayIndex`, the day the split drive is driven, and the day after (an
    /// evening-before drive or a later start there). An issue the copy's schedule has on a stop and the trip's does not, or a drive
    /// that does not fit by MORE than it already did. A bound stop never moves (its time is its window's or its fixed arrival), so
    /// this, not the day's end, is where an unreachable stop shows. The added stop's own conflicts are here too.
    public var conflictsAdded: [StopConflict]
    /// The day's start before and after: its first stop's leave-by, else its arrival (a first stop with no drive in).
    public var dayStartBefore: Date?
    public var dayStartAfter: Date?
    /// The next day of the trip, if any, and its start before and after, the same way: it moves when the add makes the
    /// evening later or the evening-before drive leaves later.
    public var nextDayIndex: Int?
    public var nextDayStartBefore: Date?
    public var nextDayStartAfter: Date?
    /// Whether any later day's first leave-by moves (compared to the minute, as shown).
    public var nextDayMoved: Bool
    /// A figure is exact only when every drive it is computed from is routed, in the trip as it is and with the add
    /// (`EstimatedTimes`). The days whose shown Driving with the add rests on a straight-line drive (its own seconds, or a departure
    /// carried from one), the same before the add ("was about 5 h 6 min"); and whether the day's start, its end and the next day's
    /// start rest on one. A time carried from an earlier day (Sunday starts later because Saturday ended later) rests on that day's
    /// drives too; a bound arrival or a day's own start rests on none.
    public var estimatedDays: Set<Int>
    public var estimatedDaysBefore: Set<Int>
    public var dayStartEstimated: Bool
    public var dayEndEstimated: Bool
    public var nextDayStartEstimated: Bool
}

/// The two new drives and the drive they replace, all three routed: what makes the detour figure exact. The initializer refuses an
/// estimate in any of the three, so a `.routed` outcome can never state a detour measured on a straight-line guess. Transient: never
/// `Codable`.
public struct RoutedDrives: Hashable, Sendable {
    public let replaced: Leg
    public let toPlace: Leg
    public let fromPlace: Leg
    /// The two new drives by their keys, to be written with the add so the timeline shows what the confirmation did.
    public let byKey: [LegKey: Leg]

    /// nil when any of the three is an estimate.
    public init?(replaced: Leg, toPlace: Leg, fromPlace: Leg, toPlaceKey: LegKey, fromPlaceKey: LegKey) {
        guard !replaced.isEstimate, !toPlace.isEstimate, !fromPlace.isEstimate else { return nil }
        self.replaced = replaced
        self.toPlace = toPlace
        self.fromPlace = fromPlace
        self.byKey = [toPlaceKey: toPlace, fromPlaceKey: fromPlace]
    }
}

/// Whether the detour is measured, and with it which drives the add writes. Two judgments are made, and the words read both: the
/// detour figure by its three drives alone (this case), and every other figure by the drives it is computed from (`InsertionFigures`'
/// estimates).
public enum InsertionOutcome: Hashable, Sendable {
    /// The drive the place splits and the two new drives (fetched before Confirm) are routed: the detour is exact, "9 min more · 3.9
    /// mi more", in the row and the confirmation alike; `drives.byKey` is written with the add.
    case routed(InsertionFigures, drives: RoutedDrives)
    /// Any of the three is not routed (offline, a failed fetch, a straight-line drive split): the copy drives the split's halves and
    /// the detour reads "about", with no distance.
    case forecast(InsertionFigures)

    /// The figures, for this module's words and its tests. Internal on purpose: a caller outside switches on the case.
    var figures: InsertionFigures {
        switch self {
        case .routed(let figures, _), .forecast(let figures): figures
        }
    }
}

/// What adding a place does to the trip, computed on a copy before anything is written: every
/// suggestion shows its cost before it is added. Transient: never `Codable`.
public struct InsertionEffect: Hashable, Sendable {
    public var dayIndex: Int
    /// The figures, exact or forecast.
    public var outcome: InsertionOutcome
    /// The stop the copy added, with its id, for the caller's confirmation and its test.
    public var addedStop: Stop
    /// The role the add will store (`AlongKind.stopRoleRawValue`); nil writes none. The write uses this value, so the confirmation
    /// and the stored stop cannot disagree.
    public var storedRoleRawValue: String?
    /// The kind of the trip's vehicle; nil when the trip has none.
    public var tripVehicleKind: Vehicle.Kind?
    /// What the added stop refills: its stored role read as a `RefillKind` (the two share their raw values); nil for any
    /// other role.
    public var addedRefill: RefillKind? { storedRoleRawValue.flatMap(RefillKind.init(rawValue:)) }
    /// Whether the added stop refills this trip's vehicle: a Fuel or Charge stop of the refill the vehicle takes. With no vehicle,
    /// nothing is refilled. When false, the add changes no fuel stretch.
    public var refills: Bool {
        guard let addedRefill, let tripVehicleKind else { return false }
        return addedRefill == RefillKind.of(tripVehicleKind)
    }
    /// Whether the confirmation carries `CostsText.notARefill`: `Insertion.refillsNothing(_:vehicleKind:)` of this add.
    public var isRefillMismatch: Bool { Insertion.refillsNothing(addedRefill, vehicleKind: tripVehicleKind) }
}

/// The trip as it stands, scheduled once: every row of a search and every confirmation start from it, so a row and its
/// confirmation are one computation. Transient: it holds the trip's drives, Apple's road lines among them, so it is never
/// `Codable`.
public struct InsertionBaseline: Sendable {
    public let trip: Trip
    public let start: Place?
    public let windows: SessionWindows
    public let legs: [LegKey: Leg]
    public let days: DaySettings
    /// The trip's schedule, and each day's driving as the timeline shows it.
    let schedule: TripSchedule
    let drivingMinutes: [Int: Int]

    public init(trip: Trip, start: Place?, windows: SessionWindows, legs: [LegKey: Leg], days: DaySettings) {
        self.trip = trip
        self.start = start
        self.windows = windows
        self.legs = legs
        self.days = days
        schedule = Scheduler().schedule(trip: trip, start: start, windows: windows, legs: legs, days: days)
        drivingMinutes = ShownDrive.dayMinutes(trip: trip, start: start, schedule: schedule)
    }
}

public enum Insertion {
    /// On the arriving stop's day, immediately before that stop. nil when the arriving stop is no longer in the
    /// trip.
    public static func point(for facts: AlongFacts, trip: Trip) -> InsertionPoint? {
        guard let arriving = trip.stops.first(where: { $0.id == facts.legKey.to }),
              let index = trip.stops(onDay: arriving.dayIndex).firstIndex(where: { $0.id == arriving.id }) else { return nil }
        return InsertionPoint(dayIndex: arriving.dayIndex, index: index, legKey: facts.legKey, fromName: facts.fromName,
                              toName: facts.toName, drivenOnDay: facts.drivenOnDay, legFraction: facts.legFraction,
                              crossTrackMeters: facts.crossTrackMeters)
    }

    /// What adding `place` does to the trip, computed on a copy: inserts a `Stop` with `kind` and `dwellMinutes` before the
    /// arriving stop, replaces A→B with two drives, and schedules the copy with the trip's own windows and day settings.
    ///
    /// The two drives: `newLegs` when both came back routed and the drive they replace is routed; then the copy drives them and the
    /// outcome is `.routed` (the detour is measured). Otherwise `Leg.estimates(splitting: A→B, at: the place)`, the house's one split
    /// (where the road is known, the drive's share plus the house's detour each way; where it is not, the whole plus the
    /// straight-line excess), and the outcome is `.forecast`. The detour is derived here, never passed in: the change in the shown
    /// driving of the stated days, from the same two schedules as every other figure. Every other figure is judged by the drives
    /// it is computed from (`EstimatedTimes`).
    ///
    /// A light add (`kind == .light`: Viewpoints, Photo Spots) is bound to its window: the caller passes `session` (the window he
    /// chose, by default the place's `defaultSession`) and that session's window in `windows[stopID]`, from the same
    /// `Scheduler.sessionWindows` the trip uses. Without it the effect is nil, never a forecast of a stop with no time. The day
    /// then waits for the window; any stop that can no longer be reached is in `conflictsAdded`.
    public static func effect(trip: Trip, start: Place?, windows: SessionWindows, legs: [LegKey: Leg], days: DaySettings, place: Place,
                              kind: StopKind, storedRoleRawValue: String?, tripVehicleKind: Vehicle.Kind?, session: LightWindowKind? = nil,
                              dwellMinutes: Int, at point: InsertionPoint,
                              newLegs: (toCandidate: Route, fromCandidate: Route)? = nil, stopID: UUID = UUID()) -> InsertionEffect? {
        effect(from: InsertionBaseline(trip: trip, start: start, windows: windows, legs: legs, days: days), place: place, kind: kind,
               storedRoleRawValue: storedRoleRawValue, tripVehicleKind: tripVehicleKind, session: session, dwellMinutes: dwellMinutes, at: point,
               newLegs: newLegs, stopID: stopID)
    }

    /// The same, from the trip scheduled once (`InsertionBaseline`), so every row of a search and its confirmation share one
    /// "before". `window` is the added stop's light window when the baseline's windows do not hold it.
    public static func effect(from baseline: InsertionBaseline, place: Place, kind: StopKind, storedRoleRawValue: String?,
                              tripVehicleKind: Vehicle.Kind?, session: LightWindowKind? = nil, window: TimeSpan? = nil, dwellMinutes: Int,
                              at point: InsertionPoint, newLegs: (toCandidate: Route, fromCandidate: Route)? = nil,
                              stopID: UUID = UUID()) -> InsertionEffect? {
        let trip = baseline.trip, start = baseline.start, legs = baseline.legs, days = baseline.days
        var windows = baseline.windows
        if let window { windows[stopID] = window }
        guard let arrivingOffset = trip.stops.firstIndex(where: { $0.id == point.legKey.to }) else { return nil }
        if kind == .light, windows[stopID] == nil { return nil }
        let arriving = trip.stops[arrivingOffset]
        let fromCoordinate: Coordinate
        if let previous = trip.stops.first(where: { $0.id == point.legKey.from }) {
            fromCoordinate = previous.place.coordinate
        } else if let start, start.id == point.legKey.from {
            fromCoordinate = start.coordinate
        } else {
            return nil
        }
        let added = Stop(id: stopID, place: place, dayIndex: arriving.dayIndex, session: session ?? place.defaultSession,
                         dwellMinutes: max(0, dwellMinutes), kind: kind)
        var copy = trip
        copy.stops.insert(added, at: arrivingOffset)

        let day = arriving.dayIndex
        // The days the figures cover: the add's day, the day the split drive is driven, and the next day of the trip.
        let next = day + 1 < trip.dayCount ? day + 1 : nil
        var covered: Set<Int> = [day, point.drivenOnDay]
        if let next { covered.insert(next) }

        let before = baseline.schedule
        let replaced = legs[point.legKey] ?? Leg.estimate(from: fromCoordinate, to: arriving.place.coordinate)
        let x = place.coordinate, b = arriving.place.coordinate
        let toKey = LegKey(point.legKey.from, stopID), fromKey = LegKey(stopID, point.legKey.to)

        // The detour is measured when the drive the place splits and both new drives are routed (`RoutedDrives` refuses an
        // estimate), each with a known distance. Every other figure is judged by the drives it is computed from.
        var routed: (drives: RoutedDrives, tenths: Tenths?)?
        if let newLegs,
           let drives = RoutedDrives(replaced: replaced,
                                     toPlace: Leg(from: fromCoordinate, to: x, seconds: newLegs.toCandidate.seconds,
                                                  meters: newLegs.toCandidate.meters, isEstimate: newLegs.toCandidate.isEstimate,
                                                  path: newLegs.toCandidate.path),
                                     fromPlace: Leg(from: x, to: b, seconds: newLegs.fromCandidate.seconds,
                                                    meters: newLegs.fromCandidate.meters, isEstimate: newLegs.fromCandidate.isEstimate,
                                                    path: newLegs.fromCandidate.path),
                                     toPlaceKey: toKey, fromPlaceKey: fromKey) {
            let baselineLeg = RouteLeg(key: point.legKey, dayIndex: day, drivenOnDay: point.drivenOnDay,
                                       fromStart: point.legKey.from == start?.id, fromName: point.fromName, toName: point.toName,
                                       from: fromCoordinate, to: b, leg: replaced, leaveBy: before.schedule(for: arriving.id)?.leaveBy)
            // Only its distance is read: the minutes come from the two schedules below.
            if let detour = DetourMath.routed(toCandidate: newLegs.toCandidate, fromCandidate: newLegs.fromCandidate, baseline: baselineLeg) {
                routed = (drives, detour.tenths)
            }
        }
        let toX: Leg, fromX: Leg
        if let routed {
            toX = routed.drives.toPlace
            fromX = routed.drives.fromPlace
        } else {
            // The house's one split, the same the timeline uses for a stop whose drives have not answered, so the confirmation and
            // the timeline are the same two legs through the same scheduler.
            let split = Leg.estimates(splitting: replaced, at: x)
            toX = split.first
            fromX = split.second
        }
        var copyLegs = legs
        copyLegs[point.legKey] = nil
        copyLegs[toKey] = toX
        copyLegs[fromKey] = fromX

        let after = Scheduler().schedule(trip: copy, start: start, windows: windows, legs: copyLegs, days: days)
        let drivingBefore = baseline.drivingMinutes
        let drivingAfter = ShownDrive.dayMinutes(trip: copy, start: start, schedule: after)
        func driving(_ day: Int) -> InsertionFigures.DayDriving {
            .init(dayIndex: day, minutesBefore: drivingBefore[day] ?? 0, minutesAfter: drivingAfter[day] ?? 0)
        }
        // "N min more" is the change in the shown driving of the days the confirmation states, never a drive rounded on its own.
        let stated: Set<Int> = [day, point.drivenOnDay]
        let more = stated.reduce(0) { $0 + (drivingAfter[$1] ?? 0) - (drivingBefore[$1] ?? 0) }
        let detour = Detour(basis: routed == nil ? .estimated : .routed, minutes: more, tenths: routed?.tenths)
        let lastStop = trip.stops(onDay: day).last
        let flagsBefore = before.dayFlags[day] ?? []
        let flagsAfter = after.dayFlags[day] ?? []
        /// A day's start: its first stop's leave-by, else its arrival.
        func beginning(of index: Int?, _ schedule: TripSchedule, _ timed: Trip) -> Date? {
            guard let index else { return nil }
            return timed.stops(onDay: index).first.flatMap { schedule.schedule(for: $0.id) }.flatMap { $0.leaveBy ?? $0.arriveBy }
        }
        let timesBefore = EstimatedTimes(trip: trip, schedule: before), timesAfter = EstimatedTimes(trip: copy, schedule: after)
        /// Whether a day's start rests on a straight-line drive, before or after.
        func startEstimated(_ index: Int?) -> Bool {
            guard let index else { return false }
            func rests(_ timed: Trip, _ schedule: TripSchedule, _ times: EstimatedTimes) -> Bool {
                guard let first = timed.stops(onDay: index).first, let entry = schedule.schedule(for: first.id) else { return false }
                return entry.leaveBy != nil ? times.leave.contains(first.id) : times.arrive.contains(first.id)
            }
            return rests(trip, before, timesBefore) || rests(copy, after, timesAfter)
        }

        let figures = InsertionFigures(
            detour: detour, detourSeconds: toX.seconds + fromX.seconds - replaced.seconds, dwellMinutes: max(0, dwellMinutes),
            dayEndBefore: lastStop.flatMap { before.schedule(for: $0.id)?.arriveBy },
            dayEndAfter: lastStop.flatMap { after.schedule(for: $0.id)?.arriveBy },
            dayEndZone: lastStop?.place.timeZone,
            driving: driving(day), eveningBeforeDriving: point.drivenOnDay != day ? driving(point.drivenOnDay) : nil,
            flagsAdded: flagsAfter.filter { !flagsBefore.contains($0) },
            conflictsAdded: conflicts(created: copy, days: covered, old: before, new: after, times: timesAfter),
            dayStartBefore: beginning(of: day, before, trip), dayStartAfter: beginning(of: day, after, copy),
            nextDayIndex: next, nextDayStartBefore: beginning(of: next, before, trip), nextDayStartAfter: beginning(of: next, after, copy),
            nextDayMoved: firstLeaveByMoved(laterThan: day, trip: trip, old: before, new: after),
            estimatedDays: timesAfter.drivingDays, estimatedDaysBefore: timesBefore.drivingDays,
            dayStartEstimated: startEstimated(day),
            dayEndEstimated: lastStop.map { timesBefore.arrive.contains($0.id) || timesAfter.arrive.contains($0.id) } ?? false,
            nextDayStartEstimated: startEstimated(next))
        let outcome: InsertionOutcome = routed.map { .routed(figures, drives: $0.drives) } ?? .forecast(figures)
        return InsertionEffect(dayIndex: day, outcome: outcome, addedStop: added, storedRoleRawValue: storedRoleRawValue,
                               tripVehicleKind: tripVehicleKind)
    }

    /// The effect of adding a row's place from the chip he searched, in the state its confirmation opens in: the one computation
    /// behind the row's figure and its Add confirmation, so a row never says "9 min more" where its confirmation says "10".
    /// `newLegs` are the row's own two drives once they are back. A Viewpoints or Photo Spots stop is timed by a light window: the
    /// caller passes the session the confirmation opens on (the place's `defaultSession`) and that session's window on the
    /// insertion day, from the same light computation the trip's windows come from. nil when the row's drive is no longer in the
    /// trip, or for a light chip with no window that day (the confirmation cannot be worked out either).
    public static func effect(adding row: AlongRow, chip: AlongKind, place: Place, dwellMinutes: Int, tripVehicleKind: Vehicle.Kind?,
                              session: LightWindowKind? = nil, window: TimeSpan? = nil,
                              newLegs: (toCandidate: Route, fromCandidate: Route)? = nil,
                              from baseline: InsertionBaseline) -> InsertionEffect? {
        guard let point = Insertion.point(for: row.facts, trip: baseline.trip) else { return nil }
        if chip.addedStopKind == .light, window == nil { return nil }
        return effect(from: baseline, place: place, kind: chip.addedStopKind, storedRoleRawValue: chip.stopRoleRawValue,
                      tripVehicleKind: tripVehicleKind, session: session, window: window, dwellMinutes: dwellMinutes, at: point,
                      newLegs: newLegs)
    }

    /// Whether a found stop that refills `refill` (Fuel or Charge; nil for any other role) does NOT refill a trip whose vehicle is of
    /// `vehicleKind`, so its confirmation says "Does not count as a refill for this trip's vehicle". Only with a vehicle: a trip with
    /// none gets no line for either role, as in a stop's road section, and this decision never asks which refill a missing vehicle
    /// would take. With one, it is the cost core's one rule (`RefillKind.of`): a Charge stop on a gas, diesel, hybrid or plug-in hybrid
    /// trip, or a Fuel stop on an electric one.
    public static func refillsNothing(_ refill: RefillKind?, vehicleKind: Vehicle.Kind?) -> Bool {
        guard let refill, let vehicleKind else { return false }
        return refill != RefillKind.of(vehicleKind)
    }

    /// The day the timeline shows the drive into the stop at `index` on: its own, or its evening's for an evening-before drive.
    static func drivenOn(_ index: Int, _ entry: StopSchedule, in trip: Trip) -> Int {
        entry.transferTiming == .eveningBefore && index > 0 ? trip.stops[index - 1].dayIndex : trip.stops[index].dayIndex
    }

    /// The conflicts the copy's schedule has that the trip's does not, on the stops of `days`, in the copy's trip order. A drive that
    /// does not fit counts when it did fit, or is now short by more; any other issue when the stop did not have it. `.driveEstimated`
    /// is not a conflict (`StopSchedule.conflicts`).
    static func conflicts(created copy: Trip, days: Set<Int>, old: TripSchedule, new: TripSchedule,
                          times: EstimatedTimes) -> [StopConflict] {
        var out: [StopConflict] = []
        for stop in copy.stops where days.contains(stop.dayIndex) {
            guard let now = new.schedule(for: stop.id) else { continue }
            let was = old.schedule(for: stop.id)
            for issue in now.conflicts {
                if case .driveDoesNotFit(let short) = issue {
                    if let before = was?.shortBySeconds, before >= short { continue }
                } else if was?.conflicts.contains(issue) == true {
                    continue
                }
                out.append(StopConflict(stopID: stop.id, stopName: stop.place.name, dayIndex: stop.dayIndex, issue: issue,
                                        isEstimated: times.fit.contains(stop.id)))
            }
        }
        return out
    }

    /// Whether any day after `day` has a first stop whose leave-by, cut to the minute, differs between the two schedules.
    static func firstLeaveByMoved(laterThan day: Int, trip: Trip, old: TripSchedule, new: TripSchedule) -> Bool {
        for later in (day + 1)..<max(day + 1, trip.dayCount) {
            guard let first = trip.stops(onDay: later).first else { continue }
            let was = old.schedule(for: first.id)?.leaveBy.map(Scheduler.shownMinute)
            let now = new.schedule(for: first.id)?.leaveBy.map(Scheduler.shownMinute)
            if was != now { return true }
        }
        return false
    }
}

/// Which times of one schedule rest on a straight-line drive. A time is exact only when every drive it is computed from is routed.
/// A bound arrival (a light window, a fixed time) and a day's own start rest on none; a time chained from the stop before rests on
/// that stop's departure and on the drive between, so a shift carried across a night (an evening-before drive, a day that cannot
/// start until the last one frees you) carries its estimate with it. A stop timed back from a later bound stop rests on its day's
/// drives.
struct EstimatedTimes {
    /// Stops whose leave-by, arrival or departure rests on a straight-line drive.
    var leave = Set<UUID>()
    var arrive = Set<UUID>()
    var depart = Set<UUID>()
    /// Stops whose fit (the spare or shortfall before their drive) rests on one.
    var fit = Set<UUID>()
    /// Days whose shown Driving rests on one: a drive's shown minutes read its own seconds and its departure.
    var drivingDays = Set<Int>()

    init(trip: Trip, schedule: TripSchedule) {
        var daysWithAnEstimate = Set<Int>()
        for (index, stop) in trip.stops.enumerated() {
            guard let entry = schedule.schedule(for: stop.id), entry.legFromPrevious?.isEstimate == true else { continue }
            daysWithAnEstimate.insert(Insertion.drivenOn(index, entry, in: trip))
        }
        var previous: (stop: Stop, entry: StopSchedule)?
        for (index, stop) in trip.stops.enumerated() {
            guard let entry = schedule.schedule(for: stop.id) else { continue }
            let driveEstimated = entry.legFromPrevious?.isEstimate == true
            let bound = stop.fixedArrival != nil || (stop.kind == .light && entry.window != nil)
            let freedBy = previous.flatMap { $0.entry.departAt ?? $0.entry.arriveBy }
            var carried = false
            if let previous { carried = depart.contains(previous.stop.id) }
            var leaves = false
            if let leaveBy = entry.leaveBy {
                if let freedBy, leaveBy == freedBy {
                    leaves = carried                                  // when the stop before frees you
                } else if let start = entry.dayStart, leaveBy == start {
                    leaves = false                                    // at the day's own start
                } else if bound {
                    leaves = driveEstimated                           // back from its own bound time
                } else {
                    leaves = daysWithAnEstimate.contains(stop.dayIndex)   // back from a later bound stop
                }
            }
            let arrives = !bound && entry.legFromPrevious != nil && (leaves || driveEstimated)
            let departs = (stop.kind == .light && entry.window != nil) ? false : arrives
            if leaves { leave.insert(stop.id) }
            if arrives { arrive.insert(stop.id) }
            if departs { depart.insert(stop.id) }
            if carried || driveEstimated || leaves { fit.insert(stop.id) }
            if entry.legFromPrevious != nil, driveEstimated || leaves { drivingDays.insert(Insertion.drivenOn(index, entry, in: trip)) }
            previous = (stop, entry)
        }
    }
}
