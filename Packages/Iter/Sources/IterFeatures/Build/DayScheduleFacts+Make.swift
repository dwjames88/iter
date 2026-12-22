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
    /// The route runs from where the day leaves (the previous kept stop, the night's lodging when it was the last one, else the start place)
    /// to the day's last kept stop. **Leave** is the day's first Leave row, a drive made on that day (an evening-before drive is made the
    /// day before, as the day's driving counts it), in the zone of the place it leaves from. **Arrive** is the last kept stop's Park row,
    /// the leave-by plus the drive, in that stop's own zone, "about" when the stop has no deadline of its own and was timed forward
    /// (`LeaveRule.flexible` with no margin). A day with no kept stop has no route, leave or arrive. **`flags`** are the scheduler's five
    /// kinds as values, in the scheduler's order and never sorted (`DayPaneFlag.forDay` orders a day's flags): one `.doesNotFit` when a stop of
    /// the day does not fit, then the day's `TripSchedule.dayFlags` each as its `DayPaneFlag`, with the figures the flag needs read from the
    /// schedule and from `settings` (a wall time, printed as set). A flag whose figure is not there is not built; the scheduler raises none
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
        let routeFrom = kept[..<first.offset].last?.place.name ?? start?.name

        // The first Leave row of the day: a drive into one of the day's stops that is made on the day.
        var leave: Date?, leaveZone: TimeZone?
        for (index, stop) in today {
            guard let entry = schedule.schedule(for: stop.id), let leaveBy = entry.leaveBy, entry.legFromPrevious != nil else { continue }
            if entry.transferTiming == .eveningBefore { continue }
            leave = leaveBy
            leaveZone = index > 0 ? kept[index - 1].place.timeZone : start?.timeZone
            break
        }

        // The last Park row: the leave-by plus the drive; a stop that is arrived at with no drive is there when it says.
        var arrive: Date?, about = false
        if let entry = schedule.schedule(for: last.element.id) {
            if let leg = entry.legFromPrevious, let leaveBy = entry.leaveBy {
                arrive = leaveBy.addingTimeInterval(leg.seconds)
                about = entry.leaveRule == .flexible && entry.safetyMargin == 0
            } else {
                arrive = entry.arriveBy
            }
        }
        return DayScheduleFacts(dayIndex: day, date: trip.day(day), routeFrom: routeFrom, routeTo: last.element.place.name, leave: leave,
                                leaveZone: leaveZone, arrive: arrive, arriveZone: last.element.place.timeZone, arriveIsAbout: about,
                                stops: today.count, skipped: skippedCount,
                                flags: flags(day: day, openerAt: first.offset, kept: kept, schedule: schedule, settings: settings))
    }

    /// The day's scheduler flags as values, in the scheduler's order (FLAG-TEXT-INPUTS sections 1 to 3). `openerAt` is the index in `kept` of
    /// the day's first kept stop, the stop the scheduler's day flags are about; nil for a day with none.
    private static func flags(day: Int, openerAt: Int?, kept: [Stop], schedule: TripSchedule, settings: DaySettings) -> [DayPaneFlag] {
        var out: [DayPaneFlag] = []
        if kept.contains(where: { $0.dayIndex == day && schedule.schedule(for: $0.id)?.shortBySeconds != nil }) { out.append(.doesNotFit) }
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
