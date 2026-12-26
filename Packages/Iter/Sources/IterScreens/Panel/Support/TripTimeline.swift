import Foundation
import IterCosts
import IterFeatures
import IterModel
import IterPlan
import IterSky
import IterUI

/// One row of a day's timeline, as the kit's rows take it (DESIGN 4.4): plain values, in time order. Built from the trip's `BuildRow`s by
/// `TripTimeline.items`, which decides nothing about times: every time and duration is the model's (the leave-by with its margin, the drive
/// as the difference of the two times shown, the spare as `leaveBy − freeAt`), so each row is the one above plus the duration between.
/// While a leg's drive is being worked out its Leave and Park rows have no time (`nil`: the lane reads "–:––", DESIGN 2.5) and its Drive row
/// has no figures.
struct TimelineItem: Identifiable {
    /// A Leave row's values. `paneDay` is the day of the timeline the row sits in and `today` the day the shell reads from: with them a leave-by
    /// on another date than the pane's carries its short weekday, drawn (`LeaveRow`) and spoken alike (DESIGN 4.4, 6.1).
    struct Leave {
        var leaveBy: Date?
        var zone: TimeZone
        var title: String
        var detail: LeaveDetail?
        var arithmetic: LeaveArithmetic.Inputs?
        var spoken: String
        var paneDay: LocalDay?
        var today: LocalDay?
    }

    /// A Drive row's values. `distance` is the leg's tenths as the model rounded them (6.1). `index` is the drive's place in
    /// `TripCostInputs.drives(layout)`, the order the cost model's per-drive values come in: the lines under the drive (R19-11) are read by it.
    /// `minutes` is the duration the row shows: the Park time minus the Leave time as displayed for a timed drive, the leg's own rounded minutes
    /// (`Scheduler.shownMinutes`, the figure the day's Driving adds up) for one the plan gives no time. `leave` and `park` are nil for the latter.
    struct Drive {
        var leave: Date?
        var park: Date?
        var minutes: Int
        var distance: TimelineDistance
        var basis: String?
        var isEstimate: Bool = false
        var index: Int
        /// The lines under the drive, one row of their own after it (DESIGN 4.4, R19-11), in order. Today the clock change only ("Enters PDT (−1 h)"); the
        /// cost lines (fuel, its price's source) come before it when the cost views are placed.
        var lines: [String] = []

        /// The two instants the kit's `DriveRow` takes its duration from: the drive's own, or two a duration apart for a drive with no time.
        var rowInstants: (leave: Date, park: Date) {
            if let leave, let park { return (leave, park) }
            let origin = Date(timeIntervalSinceReferenceDate: 0)
            return (origin, origin.addingTimeInterval(TimeInterval(minutes) * 60))
        }
    }

    enum Kind {
        case spare(freeAt: Date, leaveBy: Date, zone: TimeZone)
        case leave(Leave)
        case drive(Drive)
        /// A drive still being worked out; it has an index like any drive.
        case driveLoading(index: Int)
        /// A stop left out of the plan, in its place (DESIGN 4.4, Skipped stop).
        case skipped(name: String)
        case park(Date?, next: Date?, zone: TimeZone, hasWalkIn: Bool)
        case walkIn(arriveBy: Date, setUpBy: Date, zone: TimeZone)
        case setUp(setUpBy: Date, windowStart: Date, zone: TimeZone)
        /// `arriveBy` is the lane time of a flexible stop that opens a day and is timed backward, with its margin (D3).
        case stop(BuildStop, arriveBy: Date?)
    }

    var id: String
    var kind: Kind
}

enum TripTimeline {
    /// What every row of one day's timeline is made with.
    private struct Mapping {
        var unit: DistanceUnit
        var paneDay: LocalDay?
        var today: LocalDay?
        /// The place of each drive in `TripCostInputs.drives(layout)`, by the stop it arrives at.
        var indexes: [UUID: Int]
        var locale: Locale
    }

    /// The row is a drive that is still being worked out (a leg's Drive row, or a transfer's).
    static func isLoadingDrive(_ row: BuildRow) -> Bool {
        switch row.kind {
        case .drive(let d): if case .loading = d.state { true } else { false }
        case .transfer(let t): if case .loading? = t.drive?.state { true } else { false }
        case .dayHeader, .stop, .suggestion, .conflicts, .footer: false
        }
    }

    /// The rows of `day` (0-based), in time order. A transfer into the day opens it; a transfer into the next day that the plan makes the
    /// evening before closes it (that is where the day's driving total counts it). `unit` is the trip's (`BuildHeader.distanceUnit`) and `today`
    /// the day a time on another date is measured against (it defaults to the timeline's own day).
    static func items(day: Int, rows: [BuildRow], locale: Locale, unit: DistanceUnit = .miles, today: LocalDay? = nil) -> [TimelineItem] {
        let stops = Dictionary(uniqueKeysWithValues: rows.compactMap { row -> (UUID, BuildStop)? in
            if case .stop(let s) = row.kind { (s.id, s) } else { nil }
        })
        func firstStop(of day: Int) -> BuildStop? {
            rows.first { if $0.day == day, case .stop = $0.kind { true } else { false } }.flatMap { if case .stop(let s) = $0.kind { s } else { nil } }
        }
        func eveningBefore(_ row: BuildRow) -> Bool {
            if case .transfer(let t) = row.kind { t.effectiveTiming == .eveningBefore && t.drive != nil } else { false }
        }
        let paneDay = rows.lazy.compactMap { row -> LocalDay? in if row.day == day, case .dayHeader(let h) = row.kind { h.date } else { nil } }.first
        // Each drive's place in the trip's drives: the order of `TripCostInputs.drives(layout)`, which the rows keep (a day's transfer, then its drives).
        var indexes: [UUID: Int] = [:]
        for (index, drive) in rows.compactMap(\.drive).enumerated() { indexes[drive.toStopID] = index }
        let mapping = Mapping(unit: unit, paneDay: paneDay, today: today ?? paneDay, indexes: indexes, locale: locale)

        var out: [TimelineItem] = []
        var previous: BuildStop?
        var pending: BuildDrive?
        // The skipped stops the pending drive bridges, in order: they sit after its Leave row (DESIGN 4.4, Skipped stop). A skipped stop with no drive
        // pending (it closes its day) is drawn where it is, and is never the stop a later leg leaves from.
        var bridged: [BuildStop] = []
        for row in rows where row.day == day && !eveningBefore(row) {
            switch row.kind {
            case .transfer(let t): pending = t.drive
            case .drive(let d): pending = d
            case .stop(let s) where s.isSkipped:
                if pending == nil { out.append(skippedItem(s)) } else { bridged.append(s) }
            case .stop(let s):
                out += stopItems(s, arriving: pending, bridging: bridged, after: previous, mapping)
                previous = s
                pending = nil
                bridged = []
            case .dayHeader, .suggestion, .conflicts, .footer: break
            }
        }
        out += bridged.map(skippedItem)
        if let next = rows.first(where: { $0.day == day + 1 && eveningBefore($0) }), case .transfer(let t) = next.kind, let d = t.drive {
            out += legItems(d, to: stops[d.toStopID] ?? firstStop(of: day + 1), bridging: [], after: previous, mapping)
        }
        return out
    }

    // MARK: A stop and the leg into it

    private static func stopItems(_ s: BuildStop, arriving d: BuildDrive?, bridging: [BuildStop], after previous: BuildStop?, _ m: Mapping) -> [TimelineItem] {
        var out = d.map { legItems($0, to: s, bridging: bridging, after: previous, m) } ?? bridging.map(skippedItem)
        guard let start = s.windowStart, let setUpBy = s.setUpBy, s.kind == .light else {
            return out + [TimelineItem(id: "\(s.id)-stop", kind: .stop(s, arriveBy: d.flatMap { plansBackward($0) ? $0.parkBy : nil }))]
        }
        if d != nil {
            if let arriveBy = s.parkAt, (s.walkInMinutes ?? 0) > 0 { out.append(TimelineItem(id: "\(s.id)-walk", kind: .walkIn(arriveBy: arriveBy, setUpBy: setUpBy, zone: s.timeZone))) }
            out.append(TimelineItem(id: "\(s.id)-setup", kind: .setUp(setUpBy: setUpBy, windowStart: start, zone: s.timeZone)))
        }
        return out + [TimelineItem(id: "\(s.id)-stop", kind: .stop(s, arriveBy: nil))]
    }

    /// A flexible stop that opens a day is timed backward from the next bound stop, with the margin, so it is drawn as a planned stop: its
    /// lane shows its arrive-by with no "about", and the Park row into it carries the margin (DESIGN 4.4, D3). A flexible stop timed forward
    /// has no margin and keeps "about".
    private static func plansBackward(_ d: BuildDrive) -> Bool { d.rule == .flexible && d.shownMarginMinutes != nil }

    /// A stop left out of the plan, in its place and unnumbered (E25 g).
    private static func skippedItem(_ s: BuildStop) -> TimelineItem { TimelineItem(id: "\(s.id)-skipped", kind: .skipped(name: s.name)) }

    /// Spare, Leave, Skipped, Drive and Park: the leg into `stop`, with the skipped stops it bridges after its Leave row (DESIGN 4.4). A leg whose
    /// drive is still being worked out has the three rows with no times; a leg with no leave-by otherwise has none.
    private static func legItems(_ d: BuildDrive, to stop: BuildStop?, bridging: [BuildStop], after previous: BuildStop?, _ m: Mapping) -> [TimelineItem] {
        let skipped = bridging.map(skippedItem)
        let locale = m.locale
        let zone = d.leaveZone
        let title = String(localized: "Leave \(d.fromName)", locale: locale, comment: "Timeline: a leave row's title, e.g. Leave Mesa Arch")
        let hasWalkIn = stop.map { $0.kind != .light || $0.walkInMinutes != nil } ?? true
        let index = m.indexes[d.toStopID] ?? 0
        if case .loading = d.state {
            let leave = TimelineItem.Leave(leaveBy: nil, zone: zone, title: title, detail: nil, arithmetic: nil, spoken: title, paneDay: m.paneDay, today: m.today)
            return [TimelineItem(id: "\(d.id)-leave", kind: .leave(leave))] + skipped
                + [TimelineItem(id: "\(d.id)-drive", kind: .driveLoading(index: index)),
                   TimelineItem(id: "\(d.id)-park", kind: .park(nil, next: nil, zone: zone, hasWalkIn: hasWalkIn))]
        }
        // A drive with a leg and no time (the plan has no day start and nothing bound to time it from) still draws what it knows: its Leave row with the
        // unknown time, its Drive row, no Park row (DESIGN 550, "Unknown is –").
        guard let leaveBy = d.leaveBy, let arrive = d.arrive else { return untimedItems(d, to: stop, title: title, skipped: skipped, index: index, m) }
        var out: [TimelineItem] = []
        if d.rule == .deadline, let free = d.freeAt, (d.shownSpareMinutes ?? 0) >= 10 {
            out.append(TimelineItem(id: "\(d.id)-spare", kind: .spare(freeAt: free, leaveBy: leaveBy, zone: zone)))
        }
        // A stop with no time spent at it has no Leave row when the leg after it is timed forward: the next Drive row follows its module (R7-3).
        if !omitsLeave(d, after: previous) {
            let detail = leaveDetail(d, locale: locale)
            // A leave-by on another date than the timeline's day carries its short weekday, drawn and spoken (DESIGN 4.4, 6.1).
            let spoken = TimelineSpeech.leg(leaveTitle: title, leaveBy: leaveBy, zone: zone, destination: stop?.name ?? "", driveSeconds: TripText.shownSeconds(from: leaveBy, to: arrive),
                                            marginSeconds: d.shownMarginMinutes.map { TimeInterval($0) * 60 }, detail: detail, paneDay: m.paneDay, today: m.today, locale: locale)
            let leave = TimelineItem.Leave(leaveBy: leaveBy, zone: zone, title: title, detail: detail, arithmetic: arithmetic(d, stop: stop, previous: previous, locale: locale),
                                           spoken: spoken, paneDay: m.paneDay, today: m.today)
            out.append(TimelineItem(id: "\(d.id)-leave", kind: .leave(leave)))
        }
        out += skipped
        // Each drive's distance is its leg's tenths, as the model rounded them once (RP21), so the rows add up to the day and the day to the trip. A leg
        // with a route and no figure reads as the row does while it works.
        if d.meters != nil {
            out.append(driveItem(d, to: stop, leave: leaveBy, park: arrive, minutes: Int(TripText.shownSeconds(from: leaveBy, to: arrive) / 60), index: index, m))
        }
        // A drive into a flexible stop timed forward has no Park row: the stop's "about" time is its arrival (R7-3). The Park row that remains is the
        // one before a bound stop or a stop timed backward, where the park time differs from the time the module shows and the margin is the time between.
        if d.shownMarginMinutes != nil, let parkBy = d.parkBy {
            out.append(TimelineItem(id: "\(d.id)-park", kind: .park(arrive, next: parkBy, zone: zone, hasWalkIn: hasWalkIn)))
        }
        return out
    }

    /// A Drive row: the leg's distance in tenths, or the row's words while it works when the leg has none.
    private static func driveItem(_ d: BuildDrive, to stop: BuildStop?, leave: Date?, park: Date?, minutes: Int, index: Int, _ m: Mapping) -> TimelineItem {
        guard let tenths = d.distanceTenths else { return TimelineItem(id: "\(d.id)-drive", kind: .driveLoading(index: index)) }
        let distance = TimelineDistance.tenths(tenths, m.unit == .miles ? .miles : .kilometers)
        // The drive's facts that are not the leg's figures go under it: today the clock it enters, at the arrival instant, or at noon of its day in the
        // zone it leaves when the plan gives it no time (the line is never dropped because the time is unknown).
        let instant = park ?? m.paneDay.map { noon(of: $0, in: d.leaveZone) }
        let lines = [instant.flatMap { clockChangeLine(from: d.leaveZone, to: stop?.timeZone, at: $0, locale: m.locale) }].compactMap { $0 }
        return TimelineItem(id: "\(d.id)-drive", kind: .drive(.init(leave: leave, park: park, minutes: minutes, distance: distance, basis: basis(d, locale: m.locale), isEstimate: d.basis == .estimate, index: index,
                                                                     lines: lines)))
    }

    /// Noon of `day` on the clock of `zone`.
    private static func noon(of day: LocalDay, in zone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? day.start(in: zone)
    }

    /// "Enters PDT (−1 h)": the line under a drive that crosses into another clock offset (DESIGN 4.4 Lines under it, 6.1 Clock offset crossed): the
    /// new zone's abbreviation and the change in hours, with the minus sign U+2212 and a plus for a change the other way. Offsets are compared at the
    /// instant, not zone names (Phoenix and Denver agree in December and differ in July). A change that is not whole hours reads as the drive's own
    /// durations do, "+11 h 30 min"; DESIGN gives no example of one.
    static func clockChangeLine(from: TimeZone, to: TimeZone?, at instant: Date, locale: Locale) -> String? {
        guard let to else { return nil }
        let change = to.secondsFromGMT(for: instant) - from.secondsFromGMT(for: instant)
        guard change != 0 else { return nil }
        let name = to.abbreviation(for: instant) ?? to.identifier
        let hours = (change < 0 ? "\u{2212}" : "+") + TimeText.shortDuration(TimeInterval(abs(change)), locale: locale)
        return String(localized: "Enters \(name) (\(hours))", locale: locale, comment: "Timeline: the line under a drive that enters another clock offset, e.g. Enters PDT (−1 h)")
    }

    /// A leg the plan gave no time: its Leave row reads "–:––" under its own title, the skipped stops it bridges follow, then its Drive row with the
    /// leg's duration (`Scheduler.shownMinutes` with no leave-by, the figure the day's Driving adds up) and distance. Nothing that needs a time: no Park
    /// row, no margin, no spare, no arithmetic to open, and of the Leave row's words only those that claim none. Spoken as the leg's sentence without a
    /// time (never one made up). A leg with no route at all draws only what it bridges.
    private static func untimedItems(_ d: BuildDrive, to stop: BuildStop?, title: String, skipped: [TimelineItem], index: Int, _ m: Mapping) -> [TimelineItem] {
        guard let seconds = d.seconds, d.meters != nil else { return skipped }
        let locale = m.locale
        let minutes = Scheduler.shownMinutes(seconds: seconds, leaveBy: nil)
        let detail = leaveDetail(d, locale: locale).flatMap { claimsATime($0) ? nil : $0 }
        let drive = TimeText.duration(TimeInterval(minutes) * 60, width: .wide, locale: locale)
        var spoken = String(localized: "\(title). Drive \(drive) to \(stop?.name ?? "").", locale: locale,
                            comment: "VoiceOver: a leave row whose time is not known, with its drive, e.g. Leave Great Falls. Drive 3 hours 45 minutes to Logan Pass.")
        if let words = detail.flatMap({ spokenWords($0, locale: locale) }) { spoken += " " + words + "." }
        let leave = TimelineItem.Leave(leaveBy: nil, zone: d.leaveZone, title: title, detail: detail, arithmetic: nil, spoken: spoken, paneDay: m.paneDay, today: m.today)
        return [TimelineItem(id: "\(d.id)-leave", kind: .leave(leave))] + skipped + [driveItem(d, to: stop, leave: nil, park: nil, minutes: minutes, index: index, m)]
    }

    /// A Leave row's words that state or imply a time: the day's start, no rest, the latest time to leave, a fit word (the spare is a time).
    private static func claimsATime(_ detail: LeaveDetail) -> Bool {
        switch detail {
        case .dayStart, .noRest, .latestTimeToLeave: true
        case .status(let word): if case .estimatedNoRoadRoute = word { false } else { true }
        case .noFixedArrival, .eveningBefore, .text: false
        }
    }

    /// The words a Leave row's caption is spoken as, for the captions an untimed leg can have.
    private static func spokenWords(_ detail: LeaveDetail, locale: Locale) -> String? {
        switch detail {
        case .noFixedArrival: String(localized: "No fixed arrival", locale: locale, comment: "VoiceOver: the leave row's caption, into a stop with no fixed time")
        case .eveningBefore: String(localized: "Evening before", locale: locale, comment: "VoiceOver: the leave row's caption, a drive made the evening before")
        case .status(let word): word.text(locale: locale)
        case .text(let text): text
        case .dayStart, .noRest, .latestTimeToLeave: nil
        }
    }

    /// A stop with no time spent at it (a lodging or waypoint with a dwell of 0; a light stop's 0 means "until the window ends", so it has one) leaves
    /// the moment you arrive when the leg after it is timed forward: a Leave row would show the module's own time again (DESIGN 4.4, one instant, one row).
    private static func omitsLeave(_ d: BuildDrive, after previous: BuildStop?) -> Bool {
        guard let previous, previous.kind != .light, previous.dwellMinutes == 0 else { return false }
        return d.rule == .flexible && !plansBackward(d)
    }

    /// A day has the light bar and the Moon only when it has a Photo stop: a kept stop of the light kind (DESIGN 551).
    static func hasPhotoStop(day: Int, rows: [BuildRow]) -> Bool {
        rows.contains { row in
            guard row.day == day, case .stop(let s) = row.kind else { return false }
            return s.kind == .light && !s.isSkipped
        }
    }

    /// A lodging or waypoint's lane time (DESIGN 4.4): its fixed arrival, or "about" over the estimated one; one that opens a day and is timed
    /// backward is `arriveBy`. "–:––" when it has none. The zone's abbreviation goes under the time, in the slot a day word takes, when the place's
    /// clock offset differs from the device's at that instant (DESIGN 6.1, Clock time: offsets compared, not zone names): "about 10:53 AM PDT".
    static func laneTime(_ s: BuildStop, arriveBy: Date?, device: TimeZone, locale: Locale) -> TimelineTime {
        func under(_ instant: Date) -> String? {
            laneUnderLine(dayWord: nil, zone: PlaceZone.abbreviation(of: s.timeZone, at: instant, comparedTo: device))
        }
        if let arriveBy { return TimelineTime(arriveBy, zone: s.timeZone, locale: locale, dayWord: under(arriveBy)) }
        if let about = s.arriveAbout {
            return TimelineTime(about, zone: s.timeZone, locale: locale, prefix: String(localized: "about", locale: locale), dayWord: under(about))
        }
        if let t = s.time { return TimelineTime(t, zone: s.timeZone, locale: locale, dayWord: under(t)) }
        return TimelineTime("–:––")
    }

    /// What sits under a lane's time: the day word and the zone's abbreviation, joined as beside a chip ("tomorrow · PST"); nil when there is neither.
    static func laneUnderLine(dayWord: String?, zone: String?) -> String? {
        let parts = [dayWord, zone].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Words

    /// What a lodging or waypoint's plate shows and which symbol leads its name (DESIGN 4.4, R7-4): every stop's plate shows its number, as the map's
    /// pin does, and the kind's symbol leads the name in the module (DESIGN 2.4's: a waypoint's `smallcircle.filled.circle`, a photo stop's camera);
    /// only the lodging shows a bed instead, and then there is no number. A stop's road role (Fuel, Food, Sight) would choose its own symbol; the builder's
    /// stop does not carry it yet.
    static func plate(_ s: BuildStop) -> (number: Int?, symbol: String) {
        switch s.kind {
        case .lodging: (nil, "bed.double.fill")
        case .waypoint: (s.number, StopRole.waypoint.symbol)
        case .light: (s.number, StopRole.photo.symbol)
        }
    }

    /// What the Leave row says under its title: the drive's state first (failed, no road route), then the leg's rule (E7): a fit word only
    /// where the scheduler checked a deadline, then the day's start, otherwise plain secondary text. A leg that is still loading says nothing here: its Drive row says so.
    static func leaveDetail(_ d: BuildDrive, locale: Locale) -> LeaveDetail? {
        switch d.state {
        case .loading: return nil
        case .failed(let retryAt):
            let t = TimeText.time(retryAt, in: d.leaveZone, locale: locale)
            return .text(String(localized: "No drive time. Retrying at \(t).", locale: locale))
        case .noRoute: return .status(.estimatedNoRoadRoute)
        case .ready: break
        }
        if let fit = d.fit {
            switch fit {
            case .fits: return .status(.fits)
            case .tight(let spare): return .status(.tight(spare: TimeInterval(d.shownSpareMinutes ?? Int(spare / 60)) * 60))
            case .doesNotFit(let short): return .status(.doesNotFit(short: short))
            }
        }
        // The day's start (E25): "Day start" for a leave at it, "No rest" for one that waited for the previous stop after it. Neither in the timed-back
        // case, which the model leaves nil and whose row already says why.
        switch d.leaveCaption {
        case .dayStart?: return .dayStart
        case .noRest?: return .noRest
        case nil: break
        }
        switch d.rule {
        case .afterOvernight?: return .latestTimeToLeave
        case .flexible?: return plansBackward(d) ? .latestTimeToLeave : .noFixedArrival
        case .eveningBefore?: return .eveningBefore
        case .deadline?, nil: return nil
        }
    }

    /// The drive's basis as its own trailing label: "With traffic", "Typical traffic", "Estimated" or "Sample" (DESIGN 4.4, 6.3).
    static func basis(_ d: BuildDrive, locale: Locale) -> String? {
        switch d.basis {
        case .trafficAware?: StatusWord.withTraffic.text(locale: locale)
        case .typical?: StatusWord.typicalTraffic.text(locale: locale)
        case .estimate?: String(localized: "Estimated", locale: locale, comment: "Timeline: the drive is a straight-line estimate")
        case .sample?: StatusWord.sample.text(locale: locale)
        case nil: nil
        }
    }

    /// The arithmetic of a leave-by, only for a leg the scheduler checked against a deadline. Its margin and drive are the durations the Park and
    /// Drive rows show (the difference of two clock times as displayed, 6.1), so the sum reads true: 4:14 PM − 20 − 50 − 10 − 57 min = 1:57 PM.
    private static func arithmetic(_ d: BuildDrive, stop: BuildStop?, previous: BuildStop?, locale: Locale) -> LeaveArithmetic.Inputs? {
        guard d.rule == .deadline, let leaveBy = d.leaveBy, let arrive = d.arrive, let stop, let start = stop.windowStart else { return nil }
        let reason = previous.flatMap { p in p.dwellMinutes == 0 ? String(localized: "the \(LightText.name(p.session).lowercased()) window ends", locale: locale) : nil }
        return LeaveArithmetic.Inputs(windowStart: start, setUp: TimeInterval(stop.setUpBufferMinutes) * 60, walkIn: TimeInterval(stop.walkInMinutes ?? 0) * 60,
                                      margin: TimeInterval(d.shownMarginMinutes ?? Int((d.marginSeconds / 60).rounded())) * 60,
                                      marginRule: String(localized: "5 min + 10% of the drive", locale: locale), drive: TripText.shownSeconds(from: leaveBy, to: arrive),
                                      leaveBy: leaveBy, freeAt: d.freeAt, freeReason: reason, zone: d.leaveZone)
    }
}
