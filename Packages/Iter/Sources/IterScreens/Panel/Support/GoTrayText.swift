import Foundation
import IterAstro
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
    /// An info-role word that is not a status word: "Paused" (DESIGN 7.1).
    var info: String?
    var overline: String
    /// The countdown, or the clock time it counts to; empty when there is none (paused, finished).
    var display: String
    var line: GoTrayLine
    var facts: [FactPairs.Fact]
    /// Under the facts, when a stop would be missed: "Or Mesa Arch for blue hour 6:29 PM · arrive 6:01 PM".
    var alternative: String?
    var action: Action
}

/// Line 4 of the tray, in parts joined by " · " (DESIGN 7.1). It is one line: it breaks only between parts (each part's own spaces are
/// no-break), and when it does not fit it drops its window part first ("golden hour 5:51 PM"), which the facts' third column states.
struct GoTrayLine: Equatable {
    var parts: [String]
    /// The index of the window part, when the line has one.
    var window: Int?

    init(_ parts: String..., window: Int? = nil) { self.init(parts: parts, window: window) }
    init(parts: [String], window: Int? = nil) {
        self.parts = parts
        self.window = window
    }

    var withoutWindow: GoTrayLine { GoTrayLine(parts: parts.enumerated().filter { $0.offset != window }.map(\.element)) }
    var isEmpty: Bool { parts.isEmpty }
    /// The words as the screen reader gets them.
    var spoken: String { parts.joined(separator: " · ") }
    /// The words as drawn: a part never breaks inside.
    var drawn: String { parts.joined(separator: " · ").brokenOnlyAtDots }
}

extension String {
    /// The line as drawn when it may break only at " · " (DESIGN 7.1, D14): each part's own spaces are no-break. A line of one part has no " · "
    /// to break at and wraps like a title, which never leaves a single word on its last line (DESIGN 6.1, Line breaks): its last space is no-break.
    var brokenOnlyAtDots: String {
        let parts = components(separatedBy: " · ")
        guard parts.count == 1 else { return parts.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " · ") }
        guard let space = lastIndex(of: " ") else { return self }
        return replacingCharacters(in: space...space, with: "\u{00A0}")
    }
}

enum GoTrayText {
    /// The next stop's zone (its clock is the one the tray's times are read on), else the stop it is at, else the device's.
    static func zone(_ s: GoSnapshot, device: TimeZone) -> TimeZone { (s.next ?? s.current).flatMap { TimeZone(identifier: $0.timeZoneIdentifier) } ?? device }

    /// The word beside the sky chip: "Live sky" while there is a live score and "Forecast" while the number is a forecast; in a sample run the live
    /// word is "Sample sky", which shortens to "Sample", the tray's only sample mark, before the chip stands alone (DESIGN 7.1 States, D14).
    static func skyWord(_ sky: GoSkyInfo?, isSample: Bool, locale: Locale) -> (full: String, short: String?) {
        if sky?.liveScore == nil { return (String(localized: "Forecast", locale: locale), nil) }
        if isSample { return (String(localized: "Sample sky", locale: locale), String(localized: "Sample", locale: locale)) }
        return (String(localized: "Live sky", locale: locale), nil)
    }

    /// A station's id. The snapshot names a station "KCNY Canyonlands Field" and has no field for the id (phase 2), so it is the first word when
    /// that is four capitals, an airport code; a name that does not begin with one has no id to show.
    static func stationID(_ name: String?) -> String? {
        name?.split(separator: " ").first.map(String.init).flatMap { $0.wholeMatch(of: /[A-Z]{4}/) == nil ? nil : $0 }
    }

    static func lines(_ s: GoSnapshot, now: Date, device: TimeZone, locale: Locale) -> GoTrayLines {
        let zone = zone(s, device: device)
        func clock(_ d: Date) -> String { TimeText.time(d, in: zone, locale: locale) }
        func window(_ stop: GoStopInfo?) -> String? { stop?.windowKind.map { LightText.name($0).lowercased() } }
        let today = LocalDay(now, in: zone)

        switch s.phase {
        case .paused:
            return GoTrayLines(status: nil, info: String(localized: "Paused", locale: locale), overline: "", display: "", line: GoTrayLine(s.tripName), facts: [], action: .resume)
        case .finished:
            let shot = s.summary?.stops.filter { $0.outcome == .shot }.count ?? 0
            let best = s.summary?.stops.compactMap(\.score).max()
            let facts = [FactPairs.Fact(String(localized: "Stops shot", locale: locale), shot.formatted(.number.locale(locale))),
                         FactPairs.Fact(String(localized: "Best score", locale: locale), NumberText.score(best, locale: locale))]
            return GoTrayLines(status: nil, overline: "", display: "", line: GoTrayLine(String(localized: "\(s.tripName) is finished", locale: locale)), facts: facts, action: .close)
        case .idle, .armed, .driving, .atStop, .betweenStops:
            break
        }

        let stop = s.phase == .atStop ? s.current : s.next
        let name = stop?.name ?? ""
        let leaveBy = s.leave?.leaveBy
        var out = GoTrayLines(status: nil, overline: "", display: "", line: GoTrayLine(name), facts: facts(s, now: now, zone: zone, locale: locale), action: .navigate)

        if s.phase == .atStop {
            out.action = .doneHere
            out.status = atStopStatus(s)
            if let start = stop?.windowStart, start > now {
                out.overline = String(localized: "\(stop?.windowKind.map(LightText.name) ?? "") starts in", locale: locale, comment: "Go tray at a stop, before the window")
                out.display = TimeText.countdownNumber(start.timeIntervalSince(now), locale: locale)
                out.line = GoTrayLine(String(localized: "starts \(clock(start))", locale: locale, comment: "Go tray: when the window starts"), name, window: 0)
            } else if let end = stop?.windowEnd {
                out.overline = String(localized: "Light ends in", locale: locale)
                out.display = TimeText.countdownNumber(end.timeIntervalSince(now), locale: locale)
                var parts = [String(localized: "until \(clock(end))", locale: locale)]
                if let latest = s.stay?.latestDeparture, let next = s.stay?.nextStopName {
                    parts.append(String(localized: "next: leave by \(clock(latest)) for \(next)", locale: locale))
                }
                out.line = GoTrayLine(parts: parts, window: 0)
            }
            return out
        }

        let onTheRoad = s.phase == .driving
        let drive = s.drive?.driveSeconds ?? 0
        let arrival = onTheRoad ? s.drive?.arrival : leaveBy.map { max($0, now).addingTimeInterval(drive) }
        let leaveStatus = s.leave?.status ?? .unscheduled
        switch leaveStatus {
        case .late:
            let by = s.leave?.lateBySeconds ?? 0
            out.status = .late(by: by)
            out.overline = String(localized: "Arrive", locale: locale)
            out.display = clock(s.drive?.arrival ?? now.addingTimeInterval(drive))
            out.line = GoTrayLine(parts: [String(localized: "\(TimeText.shortDuration(by, locale: locale)) after set-up should begin", locale: locale),
                                      stop?.windowStart.map { "\(window(stop) ?? "") \(clock($0))" }].compactMap { $0 },
                              window: stop?.windowStart == nil ? nil : 1)
            out.alternative = alternative(s, zone: zone, locale: locale)
        case .missed:
            out.status = .missed
            out.overline = String(localized: "Arrive", locale: locale)
            out.display = clock(s.drive?.arrival ?? now.addingTimeInterval(drive))
            // "after golden hour ends at 6:28 PM" is the window part: the facts give the window, so it goes first when the line does not fit.
            out.line = GoTrayLine(parts: [stop?.windowEnd.map { String(localized: "after \(window(stop) ?? "") ends at \(clock($0))", locale: locale) }, name].compactMap { $0 },
                                  window: stop?.windowEnd == nil ? nil : 0)
            out.alternative = alternative(s, zone: zone, locale: locale)
        case .early, .leaveSoon, .leaveNow, .atStop, .unscheduled:
            out.status = onTheRoad && leaveStatus != .unscheduled ? .onTime : clockWord(leaveStatus)
            if onTheRoad, let arrival {
                out.overline = String(localized: "Arrive in", locale: locale)
                out.display = TimeText.countdownNumber(arrival.timeIntervalSince(now), locale: locale)
                out.line = GoTrayLine(parts: ["\(String(localized: "at", locale: locale)) \(clock(arrival))", name, stop?.windowStart.map { "\(window(stop) ?? "") \(clock($0))" }].compactMap { $0 },
                                  window: stop?.windowStart == nil ? nil : 2)
            } else if let leaveBy, LocalDay(leaveBy, in: zone) != today {
                out.overline = String(localized: "Leave", locale: locale)
                out.display = clock(leaveBy)
                let day = LocalDay(leaveBy, in: zone)
                out.line = GoTrayLine(TimeText.dayAndDate(day, today: today, locale: locale), name)
            } else if let leaveBy, leaveStatus == .leaveNow {
                // "Leave now" lasts exactly the margin: the number counts down to the moment you would be late (7.1).
                out.overline = String(localized: "Margin left", locale: locale)
                out.display = TimeText.countdownNumber(leaveBy.addingTimeInterval(LiveSchedule.safetyMargin(forDriveSeconds: drive)).timeIntervalSince(now), locale: locale)
                out.line = GoTrayLine(parts: [stop?.setUpBy.map { String(localized: "set up by \(clock($0))", locale: locale) }, name].compactMap { $0 })
            } else if let leaveBy {
                out.overline = String(localized: "Leave in", locale: locale)
                out.display = TimeText.countdownNumber(leaveBy.timeIntervalSince(now), locale: locale)
                out.line = GoTrayLine(String(localized: "by \(clock(leaveBy)) \(TimeText.dayWord(today, today: today, locale: locale))", locale: locale, comment: "Go tray: the leave-by time with its day word"), name)
            }
        }
        return out
    }

    /// The medium detent's "Today": the day's light at the stop the tray is heading for (sun events computed here, once, not in the view),
    /// the windows of the day's stops, and how many stops are left. nil with no stop to head for: a paused or finished trip has no Today.
    static func today(_ s: GoSnapshot, now: Date, device: TimeZone) -> (day: LightBar.Day, windows: [TimeSpan], stopsLeft: Int)? {
        guard s.phase != .paused, s.phase != .finished, let stop = s.next ?? s.current else { return nil }
        let zone = zone(s, device: device), day = LocalDay(now, in: zone)
        let events = Astronomy().sunEvents(on: day, at: stop.coordinate, in: zone)
        let schedule = s.schedule ?? []
        let windows = schedule.compactMap { item -> TimeSpan? in
            guard let a = item.stop.windowStart, let b = item.stop.windowEnd, LocalDay(a, in: zone) == day else { return nil }
            return TimeSpan(start: a, end: b)
        }
        let bar = LightBar.Day(start: day.start(in: zone), end: day.adding(days: 1).start(in: zone), zone: zone, civilDawn: events.civilDawn, sunrise: events.sunrise,
                               goldenMorningEnd: events.goldenMorningEnd, goldenEveningStart: events.goldenEveningStart, sunset: events.sunset, civilDusk: events.civilDusk)
        return (bar, windows, schedule.filter { $0.stop.dayIndex == stop.dayIndex }.count)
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
            let arrival = s.phase == .driving ? d.arrival : s.leave?.leaveBy.map { max($0, now).addingTimeInterval(d.driveSeconds) }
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
        let head = [l.status?.text(locale: locale), l.info, [l.overline, l.display].filter { !$0.isEmpty }.joined(separator: " "), l.line.spoken].compactMap { $0 }.filter { !$0.isEmpty }
        return (head + l.facts.map { "\($0.label) \($0.value)" } + [l.alternative].compactMap { $0 }).joined(separator: ". ") + "."
    }
}
