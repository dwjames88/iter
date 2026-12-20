import Foundation
import IterModel

/// Trip-mode phrasing: when to leave, when you arrive, how late you are.
public enum TripText {
    /// Within this many seconds of the departure time it reads "Leave now".
    public static let nowTolerance: TimeInterval = 60

    /// "Leave by 17:40", "Leave now", or "Late by 6 min" once the departure time has passed by more than a minute.
    public static func leaveBy(_ departure: Date, now: Date, in zone: TimeZone, locale: Locale = .current) -> String {
        let delta = departure.timeIntervalSince(now)
        if delta > nowTolerance {
            let t = TimeText.time(departure, in: zone, locale: locale)
            return String(localized: "Leave by \(t)", bundle: .module, locale: locale, comment: "Trip mode: latest departure time, e.g. Leave by 17:40")
        }
        if delta >= -nowTolerance {
            return String(localized: "Leave Now", bundle: .module, locale: locale, comment: "Trip mode: the departure time is now")
        }
        return lateBy(-delta, locale: locale)
    }

    /// "Arrive 18:05"
    public static func arrive(_ arrival: Date, in zone: TimeZone, locale: Locale = .current) -> String {
        let t = TimeText.time(arrival, in: zone, locale: locale)
        return String(localized: "Arrive \(t)", bundle: .module, locale: locale, comment: "Trip mode: estimated arrival time, e.g. Arrive 18:05")
    }

    /// "Late by 6 min". Rounds up to whole minutes, minimum one.
    public static func lateBy(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        let d = wholeMinutes(seconds, locale: locale)
        return String(localized: "Late by \(d)", bundle: .module, locale: locale, comment: "Trip mode: how late you are, e.g. Late by 6 min")
    }

    /// Seconds rounded up to whole minutes (minimum one), abbreviated: "6 min", "1 hr, 20 min".
    private static func wholeMinutes(_ seconds: TimeInterval, locale: Locale) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 2).locale(locale))
    }

    /// "Arrive 18:05", or "Arrive 18:05 · 6 min after the light starts" when the arrival falls after `deadline`
    /// (for example the window's start). The leave-by line already says how late you are leaving; this line says
    /// what the lateness means for the arrival.
    public static func eta(arrival: Date, deadline: Date?, in zone: TimeZone, locale: Locale = .current) -> String {
        if let deadline, arrival.timeIntervalSince(deadline) > nowTolerance {
            let t = TimeText.time(arrival, in: zone, locale: locale)
            let d = wholeMinutes(arrival.timeIntervalSince(deadline), locale: locale)
            return String(localized: "Arrive \(t) · \(d) after the light starts", bundle: .module, locale: locale,
                          comment: "Trip mode: estimated arrival time when it falls after the light window starts, e.g. Arrive 18:05 · 6 min after the light starts")
        }
        return arrive(arrival, in: zone, locale: locale)
    }

    /// "1 hr, 20 min · 94 mi": the drive line.
    public static func drive(seconds: TimeInterval, meters: Double, locale: Locale = .current) -> String {
        let d = TimeText.duration(seconds, locale: locale)
        let m = TimeText.distance(meters: meters, locale: locale)
        return String(localized: "\(d) · \(m)", bundle: .module, locale: locale, comment: "Trip mode drive summary: duration and distance")
    }

    // MARK: Timeline arithmetic (DESIGN 6.1: durations on a timeline)

    /// An instant as a timeline displays it: cut to the minute.
    public static func shown(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    /// The duration between two clock times **as displayed**, so every row of the timeline adds up: the engine's 38 min 22 s
    /// between 6:08 and 6:46 reads 38 min.
    public static func shownSeconds(from start: Date, to end: Date) -> TimeInterval {
        shown(end).timeIntervalSince(shown(start))
    }

    /// A day's or a trip's total: the sum of the durations shown.
    public static func total(of shownDurations: [TimeInterval]) -> TimeInterval { shownDurations.reduce(0, +) }

    // MARK: The transfer sentence (E8 c)

    /// What the scheduler decided for a transfer drive. It is the **effective** rule (`StopSchedule.transferTiming` after
    /// E8 (b)): a previous overnight lodging makes it the morning rule whatever the trip asks for.
    public struct Transfer: Sendable, Hashable {
        public var rule: TransferTiming
        /// Morning of: when to leave. Evening before: when you set off the evening before.
        public var leaveBy: Date
        /// Evening before: when you arrive (about).
        public var arrive: Date?
        public var zone: TimeZone

        public init(rule: TransferTiming, leaveBy: Date, arrive: Date? = nil, zone: TimeZone) {
            self.rule = rule
            self.leaveBy = leaveBy
            self.arrive = arrive
            self.zone = zone
        }
    }

    /// The parts of the transfer sentence, each built from the effective rule and not concatenated from fragments:
    /// "Leave by 6:08 AM · Thu, Dec 10" (the morning of), or "Evening before · arrive about 6:40 PM" (the evening before).
    public struct TransferParts: Sendable, Hashable {
        /// "Leave by 6:08 AM" or "Evening before".
        public var lead: String
        /// "Thu, Dec 10" or "arrive about 6:40 PM"; nil when the rule has nothing to add.
        public var detail: String?
    }

    public static func transferParts(_ t: Transfer, today: LocalDay, locale: Locale = .current) -> TransferParts {
        switch t.rule {
        case .morning:
            let time = TimeText.time(t.leaveBy, in: t.zone, locale: locale)
            let lead = String(localized: "Leave by \(time)", bundle: .module, locale: locale,
                              comment: "Transfer drive, the morning of: latest departure, e.g. Leave by 6:08 AM")
            return TransferParts(lead: lead, detail: TimeText.dateLine(LocalDay(t.leaveBy, in: t.zone), today: today, locale: locale))
        case .eveningBefore:
            let lead = String(localized: "Evening before", bundle: .module, locale: locale, comment: "Transfer drive rule: drive the evening before")
            guard let arrive = t.arrive else { return TransferParts(lead: lead, detail: nil) }
            let time = TimeText.time(arrive, in: t.zone, locale: locale)
            return TransferParts(lead: lead, detail: String(localized: "arrive about \(time)", bundle: .module, locale: locale,
                                                            comment: "Transfer drive the evening before: when you arrive, e.g. arrive about 6:40 PM"))
        }
    }

    /// "Leave by 6:08 AM · Thu, Dec 10" or "Evening before · arrive about 6:40 PM".
    public static func transfer(_ t: Transfer, today: LocalDay, locale: Locale = .current) -> String {
        let p = transferParts(t, today: today, locale: locale)
        guard let detail = p.detail else { return p.lead }
        return String(localized: "\(p.lead) · \(detail)", bundle: .module, locale: locale, comment: "Transfer sentence: lead, then detail, joined by a middle dot")
    }
}
