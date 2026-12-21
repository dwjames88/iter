import Foundation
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
    enum Kind {
        case spare(freeAt: Date, leaveBy: Date, zone: TimeZone)
        case leave(leaveBy: Date?, zone: TimeZone, title: String, detail: LeaveDetail?, arithmetic: LeaveArithmetic.Inputs?, spoken: String)
        case drive(leave: Date, park: Date, meters: Double, basis: String?)
        case driveLoading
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
    /// The row is a drive that is still being worked out (a leg's Drive row, or a transfer's).
    static func isLoadingDrive(_ row: BuildRow) -> Bool {
        switch row.kind {
        case .drive(let d): if case .loading = d.state { true } else { false }
        case .transfer(let t): if case .loading? = t.drive?.state { true } else { false }
        case .dayHeader, .stop, .suggestion, .conflicts, .footer: false
        }
    }

    /// The rows of `day` (0-based), in time order. A transfer into the day opens it; a transfer into the next day that the plan makes the
    /// evening before closes it (that is where the day's driving total counts it).
    static func items(day: Int, rows: [BuildRow], locale: Locale) -> [TimelineItem] {
        let stops = Dictionary(uniqueKeysWithValues: rows.compactMap { row -> (UUID, BuildStop)? in
            if case .stop(let s) = row.kind { (s.id, s) } else { nil }
        })
        func firstStop(of day: Int) -> BuildStop? {
            rows.first { if $0.day == day, case .stop = $0.kind { true } else { false } }.flatMap { if case .stop(let s) = $0.kind { s } else { nil } }
        }
        func eveningBefore(_ row: BuildRow) -> Bool {
            if case .transfer(let t) = row.kind { t.effectiveTiming == .eveningBefore && t.drive != nil } else { false }
        }

        var out: [TimelineItem] = []
        var previous: BuildStop?
        var pending: BuildDrive?
        for row in rows where row.day == day && !eveningBefore(row) {
            switch row.kind {
            case .transfer(let t): pending = t.drive
            case .drive(let d): pending = d
            case .stop(let s):
                out += stopItems(s, arriving: pending, after: previous, locale: locale)
                previous = s
                pending = nil
            case .dayHeader, .suggestion, .conflicts, .footer: break
            }
        }
        if let next = rows.first(where: { $0.day == day + 1 && eveningBefore($0) }), case .transfer(let t) = next.kind, let d = t.drive {
            out += legItems(d, to: stops[d.toStopID] ?? firstStop(of: day + 1), after: previous, locale: locale)
        }
        return out
    }

    // MARK: A stop and the leg into it

    private static func stopItems(_ s: BuildStop, arriving d: BuildDrive?, after previous: BuildStop?, locale: Locale) -> [TimelineItem] {
        var out = d.map { legItems($0, to: s, after: previous, locale: locale) } ?? []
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

    /// Spare, Leave, Drive and Park: the leg into `stop` (DESIGN 4.4). A leg whose drive is still being worked out has the three rows with
    /// no times; a leg with no leave-by otherwise has none.
    private static func legItems(_ d: BuildDrive, to stop: BuildStop?, after previous: BuildStop?, locale: Locale) -> [TimelineItem] {
        let zone = d.leaveZone
        let title = String(localized: "Leave \(d.fromName)", locale: locale, comment: "Timeline: a leave row's title, e.g. Leave Mesa Arch")
        let hasWalkIn = stop.map { $0.kind != .light || $0.walkInMinutes != nil } ?? true
        if case .loading = d.state {
            return [TimelineItem(id: "\(d.id)-leave", kind: .leave(leaveBy: nil, zone: zone, title: title, detail: nil, arithmetic: nil, spoken: title)),
                    TimelineItem(id: "\(d.id)-drive", kind: .driveLoading),
                    TimelineItem(id: "\(d.id)-park", kind: .park(nil, next: nil, zone: zone, hasWalkIn: hasWalkIn))]
        }
        guard let leaveBy = d.leaveBy, let arrive = d.arrive else { return [] }
        var out: [TimelineItem] = []
        if d.rule == .deadline, let free = d.freeAt, (d.shownSpareMinutes ?? 0) >= 10 {
            out.append(TimelineItem(id: "\(d.id)-spare", kind: .spare(freeAt: free, leaveBy: leaveBy, zone: zone)))
        }
        let detail = leaveDetail(d, locale: locale)
        let spoken = TimelineSpeech.leg(leaveTitle: title, leaveBy: leaveBy, zone: zone, destination: stop?.name ?? "", driveSeconds: TripText.shownSeconds(from: leaveBy, to: arrive),
                                        marginSeconds: d.shownMarginMinutes.map { TimeInterval($0) * 60 }, detail: detail, locale: locale)
        out.append(TimelineItem(id: "\(d.id)-leave", kind: .leave(leaveBy: leaveBy, zone: zone, title: title, detail: detail,
                                                                 arithmetic: arithmetic(d, stop: stop, previous: previous, locale: locale), spoken: spoken)))
        if let meters = d.meters { out.append(TimelineItem(id: "\(d.id)-drive", kind: .drive(leave: leaveBy, park: arrive, meters: meters, basis: basis(d, locale: locale)))) }
        out.append(TimelineItem(id: "\(d.id)-park", kind: .park(arrive, next: d.shownMarginMinutes == nil ? nil : d.parkBy, zone: zone, hasWalkIn: hasWalkIn)))
        return out
    }

    // MARK: Words

    /// What the Leave row says under its title: the drive's state first (failed, no road route), then the leg's rule (E7): a fit word only
    /// where the scheduler checked a deadline, otherwise plain secondary text. A leg that is still loading says nothing here: its Drive row says so.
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
