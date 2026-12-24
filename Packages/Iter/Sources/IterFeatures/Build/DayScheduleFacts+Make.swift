import Foundation
import IterModel
import IterPlan

extension Trip {
    /// The stops in the order the scheduler plans them: by day, then as stored (`Scheduler.schedule`'s own order, `BuildModel.ordered`).
    var stopsInTripOrder: [Stop] {
        stops.enumerated().sorted { a, b in
            a.element.dayIndex != b.element.dayIndex ? a.element.dayIndex < b.element.dayIndex : a.offset < b.offset
        }.map(\.element)
    }
}

extension DayScheduleFacts {
    /// One day's facts for the Day pane from a computed schedule (E7; DESIGN 2.5): the one function every caller uses, the Build screen,
    /// Draft Trip and Siri alike. Pure: values in, values out, no clock, `TimeZone.current`, `Locale.current`, store or MapKit, no formatted
    /// text, no second scheduler run, and no `BuildModel` needed. nil only for a day outside `0..<trip.dayCount`.
    ///
    /// - `trip` as stored, skipped stops included: names and dates come from it. `skipped` holds the ids of its skipped stops.
    /// - `schedule` is `Scheduler.schedule` for the same trip **without** its skipped stops (the legs bridge them), under `settings`.
    /// - `start` is the trip's start place, read for its name and zone only.
    ///
    /// The route runs from where the day leaves (the previous kept stop, the night's lodging when it was the last one, else the start place;
    /// the day's own first stop when it was reached the evening before) to the day's last kept stop (the next day's first, when the day ends
    /// with the evening-before drive into it). **A drive belongs to the day it is made on** (R19-3), so an evening-before drive is the
    /// previous day's: that day's route ends at the stop it reaches and its Arrive is that drive's ("about", `arriveIsAbout`); the next day
    /// has no drive into its first stop, so its Leave is the first drive after it (nil when there is none). **Leave** is the leave-by of the
    /// day's FIRST drive, in the zone of the place it leaves from; a stop with no drive into it is not a drive, and a first drive with no
    /// leave-by makes the Leave nil (a later drive's time is not when the day leaves). The evening-before drive is the Leave only for a
    /// day with no drive of its own. **Arrive** is otherwise the last kept stop's Park row, the leave-by plus the drive, in that stop's own zone, "about" when
    /// the stop has no deadline of its own and was timed forward (`LeaveRule.flexible` with no margin); nil for a day's only stop when it
    /// was reached the evening before. A day with no kept stop has no route, leave or arrive. **`flags`** are the scheduler's five
    /// kinds as values, in the scheduler's order and never sorted (`DayPaneFlag.forDay` orders a day's flags): one `.doesNotFit` when a drive
    /// made on the day does not fit (an evening-before drive is made on the day of the stop it leaves, so it flags that day), then the day's
    /// `TripSchedule.dayFlags` each as its `DayPaneFlag`, with the figures the flag needs read from the schedule and from `settings` (a wall
    /// time, printed as set). A flag whose figure is not there is not built; the scheduler raises none
    /// of those. No Fuel stop, No place to stay and Drives estimated are never built here.
    public static func make(day: Int, trip: Trip, start: Place?, skipped: Set<UUID>, schedule: TripSchedule,
                            settings: DaySettings) -> DayScheduleFacts? {
        guard (0..<trip.dayCount).contains(day) else { return nil }
        let ordered = trip.stopsInTripOrder
        let kept = ordered.filter { !skipped.contains($0.id) }
        let skippedCount = ordered.filter { $0.dayIndex == day && skipped.contains($0.id) }.count
        let today = kept.enumerated().filter { $0.element.dayIndex == day }
        guard let first = today.first, let last = today.last else {
            return DayScheduleFacts(dayIndex: day, date: trip.day(day), routeFrom: nil, routeTo: nil, leave: nil, leaveZone: nil, arrive: nil,
                                    arriveZone: nil, arriveIsAbout: false, stops: 0, skipped: skippedCount,
                                    flags: flags(day: day, openerAt: nil, kept: kept, schedule: schedule, settings: settings))
        }
        // A drive belongs to the day it is made on (R19-3): an evening-before drive into the next kept stop is made on the day of the stop
        // it leaves, so that day holds it (it ends the day) and the next day opens at the stop it reached, with no drive into it.
        var holdsEvening: (index: Int, entry: StopSchedule)?
        if let entry = eveningDrive(into: last.offset + 1, kept: kept, schedule: schedule) { holdsEvening = (last.offset + 1, entry) }
        let opensEvening = eveningDrive(into: first.offset, kept: kept, schedule: schedule) != nil
        let routeFrom = opensEvening ? first.element.place.name : kept[..<first.offset].last?.place.name ?? start?.name
        let routeTo = holdsEvening.map { kept[$0.index].place.name } ?? last.element.place.name

        // The day's Leave is the leave-by of the FIRST drive made on the day (DESIGN 2.5: "the day's first Leave row's time"; unknown is
        // "–"): a drive into one of its stops, the first when it was not reached the evening before. A stop with no drive into it is not a
        // drive and is passed over. If that first drive has no leave-by the Leave is unknown: a later drive's time is not when the day
        // leaves. The evening-before drive into the next day's first stop is the day's Leave only for a day with no other drive of its own.
        var leave: Date?, leaveZone: TimeZone?
        var hasOwnDrive = false
        for (index, stop) in today where !(index == first.offset && opensEvening) {
            guard let entry = schedule.schedule(for: stop.id), entry.legFromPrevious != nil else { continue }
            hasOwnDrive = true
            if let leaveBy = entry.leaveBy {
                leave = leaveBy
                leaveZone = index > 0 ? kept[index - 1].place.timeZone : start?.timeZone
            }
            break
        }
        if !hasOwnDrive, let held = holdsEvening, let leaveBy = held.entry.leaveBy {
            leave = leaveBy
            leaveZone = last.element.place.timeZone
        }

        // The last arrival: the evening-before drive's, "about" (nil while it has no leave-by); else the last kept stop's Park row, the
        // leave-by plus the drive, "about" when the stop has no deadline of its own and was timed forward; a stop arrived at with no drive
        // is there when it says. A day's only stop reached the evening before has no arrival of its own.
        var arrive: Date?, about = false
        var arriveZone = last.element.place.timeZone
        if let held = holdsEvening {
            arriveZone = kept[held.index].place.timeZone
            if let leaveBy = held.entry.leaveBy, let leg = held.entry.legFromPrevious {
                arrive = leaveBy.addingTimeInterval(leg.seconds)
                about = true
            }
        } else if !(last.offset == first.offset && opensEvening), let entry = schedule.schedule(for: last.element.id) {
            if let leg = entry.legFromPrevious, let leaveBy = entry.leaveBy {
                arrive = leaveBy.addingTimeInterval(leg.seconds)
                about = entry.leaveRule == .flexible && entry.safetyMargin == 0
            } else {
                arrive = entry.arriveBy
            }
        }
        return DayScheduleFacts(dayIndex: day, date: trip.day(day), routeFrom: routeFrom, routeTo: routeTo, leave: leave,
                                leaveZone: leaveZone, arrive: arrive, arriveZone: arriveZone, arriveIsAbout: about,
                                stops: today.count, skipped: skippedCount,
                                flags: flags(day: day, openerAt: first.offset, kept: kept, schedule: schedule, settings: settings))
    }

    /// The evening-before drive into `kept[index]`, when the scheduler used one: a drive into the first kept stop of a later day, left when
    /// the previous kept stop frees you, made on that stop's day (`TripStopEntry.drivenOnDay` says the same for the rows).
    private static func eveningDrive(into index: Int, kept: [Stop], schedule: TripSchedule) -> StopSchedule? {
        guard index > 0, index < kept.count, kept[index].dayIndex > kept[index - 1].dayIndex, let entry = schedule.schedule(for: kept[index].id),
              entry.transferTiming == .eveningBefore, entry.legFromPrevious != nil else { return nil }
        return entry
    }

    /// The day's scheduler flags as values, in the scheduler's order (FLAG-TEXT-INPUTS sections 1 to 3). `openerAt` is the index in `kept` of
    /// the day's first kept stop, the stop the scheduler's day flags are about; nil for a day with none.
    private static func flags(day: Int, openerAt: Int?, kept: [Stop], schedule: TripSchedule, settings: DaySettings) -> [DayPaneFlag] {
        var out: [DayPaneFlag] = []
        // Does not fit is about a drive, so it is on the day that makes the drive (R19-3): an evening-before drive into a day's first stop
        // is the previous day's, whose Leave row says so, and not the day of the stop it reaches.
        let doesNotFit = kept.indices.contains { index in
            guard schedule.schedule(for: kept[index].id)?.shortBySeconds != nil else { return false }
            let madeOn = eveningDrive(into: index, kept: kept, schedule: schedule) != nil ? kept[index - 1].dayIndex : kept[index].dayIndex
            return madeOn == day
        }
        if doesNotFit { out.append(.doesNotFit) }
        for flag in schedule.dayFlags[day] ?? [] {
            switch flag {
            case .noRest:
                // The previous stop frees you at its departure, or at its arrival where it has none (an overnight lodging); the opener left
                // when freed ("day start") or, when it was timed back from a bound stop and took a margin, was freed after its leave-by.
                guard let index = openerAt, index > 0, let opener = schedule.schedule(for: kept[index].id),
                      let previous = schedule.schedule(for: kept[index - 1].id), let freedAt = previous.departAt ?? previous.arriveBy else { continue }
                let timedBack = opener.safetyMargin > 0
                guard let againstAt = timedBack ? opener.leaveBy : opener.dayStart else { continue }
                out.append(.noRest(.init(freedAt: freedAt, freed: previous.departAt != nil ? .departure : .arrival,
                                         against: timedBack ? .leaveBy : .dayStart, againstAt: againstAt, zone: kept[index - 1].place.timeZone)))
            case .beforeDayStart:
                if let time = settings.startOverrides[day] ?? settings.start { out.append(.leavesBeforeDayStart(time)) }
            case .overDrivingLimit:
                if let limit = settings.drivingLimitMinutes { out.append(.overDrivingLimit(minutes: limit)) }
            case .pastLatestArrival:
                if let latest = settings.latestArrival { out.append(.arrivesAfterLatest(latest)) }
            }
        }
        return out
    }
}
