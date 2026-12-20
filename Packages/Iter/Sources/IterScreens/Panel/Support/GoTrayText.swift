import Foundation
import IterFeatures
import IterGoActivity
import IterModel
import IterPlan
import IterUI

/// The five lines of the Go tray (DESIGN 7.1), written from a `GoSnapshot` and the clock: the status first, then what the number counts
/// to, the number, the leave-by line and three facts. The words are the table of 7.1 and the vocabulary of 6.3; the times are the
/// snapshot's, each written in the next stop's own zone. A status that needs a spare figure uses one only at a stop, where the engine
/// gives it (`GoStayInfo`); away from a stop the tray says the clock word and never a spare.
struct GoTrayLines {
    enum Action { case navigate, doneHere, resume, close }

    var status: StatusWord?
    var overline: String
    /// The countdown, or the clock time it counts to; empty when there is none (paused, finished).
    var display: String
    var line: String
    var facts: [FactPairs.Fact]
    /// Under the facts, when a stop would be missed: "Or Mesa Arch for blue hour 6:29 PM · arrive 6:01 PM".
    var alternative: String?
    var action: Action
}

enum GoTrayText {
    static func zone(_ s: GoSnapshot) -> TimeZone { (s.next ?? s.current).flatMap { TimeZone(identifier: $0.timeZoneIdentifier) } ?? .current }

    static func lines(_ s: GoSnapshot, now: Date, locale: Locale) -> GoTrayLines {
        let zone = zone(s)
        func clock(_ d: Date) -> String { TimeText.time(d, in: zone, locale: locale) }
        func window(_ stop: GoStopInfo?) -> String? { stop?.windowKind.map { LightText.name($0).lowercased() } }
        let today = LocalDay(now, in: zone)

        switch s.phase {
        case .paused:
            return GoTrayLines(status: nil, overline: String(localized: "Paused", locale: locale), display: "", line: s.tripName, facts: [], action: .resume)
        case .finished:
            let shot = s.summary?.stops.filter { $0.outcome == .shot }.count ?? 0
            let best = s.summary?.stops.compactMap(\.score).max()
            let facts = [FactPairs.Fact(String(localized: "Stops shot", locale: locale), shot.formatted(.number.locale(locale))),
                         FactPairs.Fact(String(localized: "Best score", locale: locale), NumberText.score(best, locale: locale))]
            return GoTrayLines(status: nil, overline: "", display: "", line: String(localized: "\(s.tripName) is finished", locale: locale), facts: facts, action: .close)
        case .idle, .armed, .driving, .atStop, .betweenStops:
            break
        }

        let stop = s.phase == .atStop ? s.current : s.next
        let name = stop?.name ?? ""
        let leaveBy = s.leave?.leaveBy
        var out = GoTrayLines(status: nil, overline: "", display: "", line: name, facts: facts(s, now: now, zone: zone, locale: locale), action: .navigate)

        if s.phase == .atStop {
            out.action = .doneHere
            out.status = atStopStatus(s)
            if let start = stop?.windowStart, start > now {
                out.overline = String(localized: "\(stop?.windowKind.map(LightText.name) ?? "") starts in", locale: locale, comment: "Go tray at a stop, before the window")
                out.display = TimeText.countdownNumber(start.timeIntervalSince(now), locale: locale)
                out.line = String(localized: "starts \(clock(start)) · \(name)", locale: locale, comment: "Go tray: when the window starts, and where")
            } else if let end = stop?.windowEnd {
                out.overline = String(localized: "Light ends in", locale: locale)
                out.display = TimeText.countdownNumber(end.timeIntervalSince(now), locale: locale)
                var line = String(localized: "until \(clock(end))", locale: locale)
                if let latest = s.stay?.latestDeparture, let next = s.stay?.nextStopName {
                    line += " · " + String(localized: "next: leave by \(clock(latest)) for \(next)", locale: locale)
                }
                out.line = line
            }
            return out
        }

        let onTheRoad = s.phase == .driving
        let drive = s.drive?.driveSeconds ?? 0
        let arrival = onTheRoad ? s.drive?.arrival : leaveBy.map { $0.addingTimeInterval(drive) }
        let leaveStatus = s.leave?.status ?? .unscheduled
        switch leaveStatus {
        case .late:
            let by = s.leave?.lateBySeconds ?? 0
            out.status = .late(by: by)
            out.overline = String(localized: "Arrive", locale: locale)
            out.display = clock(s.drive?.arrival ?? now.addingTimeInterval(drive))
            out.line = String(localized: "\(TimeText.shortDuration(by, locale: locale)) after set-up should begin", locale: locale)
                + (stop?.windowStart.map { " · \(window(stop) ?? "") \(clock($0))" } ?? "")
            out.alternative = alternative(s, zone: zone, locale: locale)
        case .missed:
            out.status = .missed
            out.overline = String(localized: "Arrive", locale: locale)
            out.display = clock(s.drive?.arrival ?? now.addingTimeInterval(drive))
            out.line = [stop?.windowEnd.map { String(localized: "after \(window(stop) ?? "") ends at \(clock($0))", locale: locale) }, name].compactMap { $0 }.joined(separator: " · ")
            out.alternative = alternative(s, zone: zone, locale: locale)
        case .early, .leaveSoon, .leaveNow, .atStop, .unscheduled:
            out.status = onTheRoad && leaveStatus != .unscheduled ? .onTime : clockWord(leaveStatus)
            if onTheRoad, let arrival {
                out.overline = String(localized: "Arrive in", locale: locale)
                out.display = TimeText.countdownNumber(arrival.timeIntervalSince(now), locale: locale)
                out.line = ["\(String(localized: "at", locale: locale)) \(clock(arrival))", name, stop?.windowStart.map { "\(window(stop) ?? "") \(clock($0))" }]
                    .compactMap { $0 }.joined(separator: " · ")
            } else if let leaveBy, LocalDay(leaveBy, in: zone) != today {
                out.overline = String(localized: "Leave", locale: locale)
                out.display = clock(leaveBy)
                out.line = "\(TimeText.dayWord(LocalDay(leaveBy, in: zone), today: today, locale: locale)), \(TimeText.dateLine(LocalDay(leaveBy, in: zone), today: today, locale: locale)) · \(name)"
            } else if let leaveBy, leaveStatus == .leaveNow {
                // "Leave now" lasts exactly the margin: the number counts down to the moment you would be late (7.1).
                out.overline = String(localized: "Margin left", locale: locale)
                out.display = TimeText.countdownNumber(leaveBy.addingTimeInterval(LiveSchedule.safetyMargin(forDriveSeconds: drive)).timeIntervalSince(now), locale: locale)
                out.line = [stop?.setUpBy.map { String(localized: "set up by \(clock($0))", locale: locale) }, name].compactMap { $0 }.joined(separator: " · ")
            } else if let leaveBy {
                out.overline = String(localized: "Leave in", locale: locale)
                out.display = TimeText.countdownNumber(leaveBy.timeIntervalSince(now), locale: locale)
                out.line = String(localized: "by \(clock(leaveBy)) \(TimeText.dayWord(today, today: today, locale: locale)) · \(name)", locale: locale, comment: "Go tray: the leave-by time with its day word, and where to")
            }
        }
        return out
    }

    private static func clockWord(_ s: GoLeaveStatus) -> StatusWord? {
        switch s {
        case .early: .onTime
        case .leaveSoon: .nearlyTime
        case .leaveNow: .leaveNow
        case .late, .missed, .atStop, .unscheduled: nil
        }
    }

    /// At a stop: a next leg that does not fit says so first (danger outranks the clock); else the clock word from "Nearly time" on, else the
    /// next leg's fit word where it has a deadline (Fits, Tight), else At stop.
    private static func atStopStatus(_ s: GoSnapshot) -> StatusWord {
        if let short = s.stay?.cutsShortBySeconds, short > 0 { return .doesNotFit(short: short) }
        switch s.leave?.status {
        case .leaveSoon?: return .nearlyTime
        case .leaveNow?: return .leaveNow
        case .late?: return .late(by: s.leave?.lateBySeconds ?? 0)
        case .missed?: return .missed
        case .early?, .atStop?, .unscheduled?, nil: break
        }
        guard let latest = s.stay?.latestDeparture, let planned = s.stay?.plannedDeparture else { return .atStop }
        let spare = latest.timeIntervalSince(planned)
        return spare >= BuildDrive.tightBelow ? .fits : .tight(spare: spare)
    }

    /// Drive, Arrive and the window: the three facts under the leave-by line. The drive's label says what it rests on.
    private static func facts(_ s: GoSnapshot, now: Date, zone: TimeZone, locale: Locale) -> [FactPairs.Fact] {
        var out: [FactPairs.Fact] = []
        if let d = s.drive {
            let basis: String
            switch d.source {
            case .live: basis = String(localized: "live", locale: locale)
            case .planned: basis = String(localized: "typical", locale: locale)
            case .offlineEstimate: basis = String(localized: "estimated", locale: locale)
            }
            out.append(.init(String(localized: "Drive · \(basis)", locale: locale), TimeText.shortDuration(d.driveSeconds, locale: locale)))
            let arrival = s.phase == .driving ? d.arrival : s.leave?.leaveBy.map { $0.addingTimeInterval(d.driveSeconds) }
            if let arrival { out.append(.init(String(localized: "Arrive", locale: locale), TimeText.time(arrival, in: zone, locale: locale))) }
        }
        if let stop = s.next, let kind = stop.windowKind, let start = stop.windowStart {
            out.append(.init(LightText.name(kind), TimeText.time(start, in: zone, locale: locale)))
        }
        return out
    }

    /// "Or Mesa Arch for blue hour 6:29 PM · arrive 6:01 PM".
    private static func alternative(_ s: GoSnapshot, zone: TimeZone, locale: Locale) -> String? {
        guard let a = s.alternative else { return nil }
        let kind = a.windowKind.map { LightText.name($0).lowercased() } ?? ""
        return String(localized: "Or \(a.name) for \(kind) \(TimeText.time(a.windowStart, in: zone, locale: locale)) · arrive \(TimeText.time(a.projectedArrival, in: zone, locale: locale))", locale: locale)
    }

    /// The tray as one summary sentence (DESIGN 9): "Nearly time. Leave in 11 min, by 4:28 PM today · Mesa Arch. Drive · live 1 h 20 min. Arrive 5:48 PM. Blue hour 6:29 PM."
    static func spoken(_ l: GoTrayLines, locale: Locale) -> String {
        let head = [l.status?.text(locale: locale), [l.overline, l.display].filter { !$0.isEmpty }.joined(separator: " "), l.line].compactMap { $0 }.filter { !$0.isEmpty }
        return (head + l.facts.map { "\($0.label) \($0.value)" } + [l.alternative].compactMap { $0 }).joined(separator: ". ") + "."
    }
}
