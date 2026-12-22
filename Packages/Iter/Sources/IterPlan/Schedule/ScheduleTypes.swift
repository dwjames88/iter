import Foundation
import IterModel

/// Identifies a drive between two stops by id. The first leg of a trip uses the start place's `id` as `from`.
public struct LegKey: Hashable, Sendable, Codable {
    public let from: UUID
    public let to: UUID

    public init(from: UUID, to: UUID) {
        self.from = from
        self.to = to
    }

    public init(_ from: UUID, _ to: UUID) {
        self.from = from
        self.to = to
    }
}

/// Each light stop's session window on its own day at its own place, by stop id. A stop with no entry has no window
/// that day (polar day or night). Lodging and waypoint stops never have one.
public typealias SessionWindows = [UUID: TimeSpan]

/// A trip's day settings (E25): when its days start, and two limits that flag a day and move nothing.
public struct DaySettings: Hashable, Sendable {
    /// When each day starts, read on its date in the zone of the place it starts from. nil: days have no start.
    public var start: LocalTime?
    /// A day's own start, by day index, in place of `start`.
    public var startOverrides: [Int: LocalTime]
    /// A day whose driving, as the timeline shows it, is over this is flagged `.overDrivingLimit`.
    public var drivingLimitMinutes: Int?
    /// A day whose last arrival is after this, on its date in that stop's zone, is flagged `.pastLatestArrival`. A drive made
    /// the evening before arrives on that evening's day.
    public var latestArrival: LocalTime?

    public init(start: LocalTime? = nil, startOverrides: [Int: LocalTime] = [:], drivingLimitMinutes: Int? = nil,
                latestArrival: LocalTime? = nil) {
        self.start = start
        self.startOverrides = startOverrides
        self.drivingLimitMinutes = drivingLimitMinutes
        self.latestArrival = latestArrival
    }

    /// No start and no limits: the schedule as it was before E25.
    public static let none = DaySettings()
}

/// What a day's start and limits say about the day (E25). A flag moves no time.
public enum DayFlag: String, Codable, Hashable, Sendable {
    /// The flexible stops opening the day would miss the bound stop after them even leaving at its start, so they were
    /// timed back from it, to a leave-by before the start ("Leave by 5:40 AM, before your 8:00 AM day start").
    case beforeDayStart
    /// The previous stop frees you (a late arrival at the lodging) after the day's start, so the day's flexible opener leaves
    /// then; or, when the opener had to be timed back, after the leave-by it was timed back to.
    case noRest
    /// The day's driving, as the timeline shows it, is over the driving limit.
    case overDrivingLimit
    /// The day's last arrival is after the latest arrival.
    case pastLatestArrival
}

/// One problem with a stop's schedule.
public enum ScheduleIssue: Codable, Hashable, Sendable {
    /// You would have to leave the previous stop before you are free of it. `shortBySeconds` is how much time is missing.
    case driveDoesNotFit(shortBySeconds: TimeInterval)
    /// This stop's window starts before the previous stop's window on the same day: the order is backwards.
    case outOfOrder
    /// A light stop's session window does not occur that day (polar day or night).
    case windowMissing
    /// The drive time is a straight-line estimate, not a road route. A note, not a conflict.
    case driveEstimated
}

/// How the drive into a stop was timed, and so what can be said about its leave-by (DESIGN.md 6.4, E7). One definition for
/// the plan; the builder's rows and Go's words are read from it.
public enum LeaveRule: String, Codable, Hashable, Sendable {
    /// The stop has a deadline of its own (a window, or a fixed arrival) and the previous stop frees you at a known time:
    /// `leaveBy` = `arriveBy` − drive − margin, and `spareSeconds` is `leaveBy` − the time the previous stop frees you.
    /// A negative spare is `.driveDoesNotFit`.
    case deadline
    /// The stop has a deadline but there is nothing to compare its leave-by with: you leave the start place, you wake up in
    /// the lodging the day before's last stop was, or the previous stop's own time was worked out from this one. The leave-by
    /// is the latest time to leave. No spare, no fit word.
    case afterOvernight
    /// The stop has no deadline of its own (a lodging with no fixed arrival, a waypoint, a light stop with no window). No
    /// spare, no fit word. When it opens a day and is timed back from the next bound stop, `leaveBy` is the latest time to leave.
    case flexible
    /// The drive is made the evening before: you leave when the previous stop frees you, and it must end a margin before this
    /// stop's `arriveBy`. No spare; a fit word only when the scheduler raises `.driveDoesNotFit`.
    case eveningBefore
}

/// One stop's schedule: "leave by 4:10 to be set up for the 6:12 sunrise".
public struct StopSchedule: Codable, Hashable, Sendable, Identifiable {
    public var stopID: UUID
    public var kind: StopKind
    /// The session window (light stops only); nil when the sun does not produce it, and always nil for lodging and waypoints.
    public var window: TimeSpan?
    /// Window start minus the set-up buffer (light stops with a window only).
    public var setUpBy: Date?
    /// When you must be at the place: set-up time minus the walk-in (equal to `setUpBy` when the walk-in is unknown; see
    /// `walkInKnown`); or the stop's fixed arrival; or, for a lodging or waypoint with neither, an estimate (the previous
    /// stop's `departAt` plus the drive), which is not a constraint.
    public var arriveBy: Date?
    /// Arrival minus the drive into this stop. nil for the first stop when the trip has no start place.
    public var leaveBy: Date?
    /// When you are free to leave this stop: window start plus dwell, the window end for a light stop with no dwell, arrival
    /// plus dwell for lodging and waypoints. nil for an overnight lodging (dwell 0) and when no time is known.
    public var departAt: Date?
    /// The drive into this stop from the previous stop (or from the start place, see `fromStart`).
    public var legFromPrevious: Leg?
    /// The leg came from the trip's start place rather than a previous stop.
    public var fromStart: Bool
    public var walkInKnown: Bool
    public var issues: [ScheduleIssue]
    /// Which timing applied to the drive from the previous stop when that stop is on an earlier day; nil for a same-day drive
    /// and for the first stop. For `.eveningBefore`, `leaveBy` is when the previous stop frees you.
    public var transferTiming: TransferTiming?
    /// The safety margin the scheduler took off this stop's `leaveBy`: `LiveSchedule.safetyMargin(forDriveSeconds:)` of the drive
    /// (5 minutes + 10 % of it, the same function Go uses). 0 where it took none: no drive into the stop, or a stop with no
    /// deadline of its own. `leaveBy` + the drive + `safetyMargin` = `arriveBy` for every stop timed from a deadline.
    public var safetyMargin: TimeInterval
    /// Which rule timed the drive into this stop; nil when there is no drive (the trip's first stop with no start place).
    public var leaveRule: LeaveRule?
    /// `leaveBy` minus the time the previous stop frees you (its `departAt`): how long you can stay before you must leave.
    /// nil wherever the scheduler makes no such check (see `LeaveRule`). Negative exactly when `.driveDoesNotFit` is raised,
    /// and then `shortBySeconds` is its magnitude.
    public var spareSeconds: TimeInterval?
    /// The start of this stop's day (E25), on a flexible stop that opens a day under the morning rule when the day has one.
    /// nil elsewhere. `leaveBy` (`arriveBy` with no drive in) is this instant when the stop left at the day start ("Day
    /// start"), and later when it left once the previous stop freed you (`.noRest`). Otherwise it was timed back from the
    /// bound stop after it (`safetyMargin > 0` when it has a drive in, as `plansBackward` reads it), and the day is flagged
    /// by cause: `.noRest` when the previous stop frees you after that leave-by, `.beforeDayStart` when leaving at the day
    /// start would miss the bound stop too and the leave-by is before it.
    public var dayStart: Date?

    public var id: UUID { stopID }

    public init(stopID: UUID, kind: StopKind = .light, window: TimeSpan?, setUpBy: Date?, arriveBy: Date?, leaveBy: Date?,
                departAt: Date? = nil, legFromPrevious: Leg?, fromStart: Bool = false, walkInKnown: Bool, issues: [ScheduleIssue],
                transferTiming: TransferTiming? = nil, safetyMargin: TimeInterval = 0, leaveRule: LeaveRule? = nil,
                spareSeconds: TimeInterval? = nil, dayStart: Date? = nil) {
        self.stopID = stopID
        self.kind = kind
        self.window = window
        self.setUpBy = setUpBy
        self.arriveBy = arriveBy
        self.leaveBy = leaveBy
        self.departAt = departAt
        self.legFromPrevious = legFromPrevious
        self.fromStart = fromStart
        self.walkInKnown = walkInKnown
        self.issues = issues
        self.transferTiming = transferTiming
        self.safetyMargin = safetyMargin
        self.leaveRule = leaveRule
        self.spareSeconds = spareSeconds
        self.dayStart = dayStart
    }

    /// How many seconds the drive into this stop is short of fitting, if it does not fit.
    public var shortBySeconds: TimeInterval? {
        for issue in issues {
            if case .driveDoesNotFit(let seconds) = issue { return seconds }
        }
        return nil
    }

    /// Issues that count as conflicts (everything but a drive estimate).
    public var conflicts: [ScheduleIssue] { issues.filter { $0 != .driveEstimated } }
}

/// The whole trip's schedule, in stop order.
public struct TripSchedule: Codable, Hashable, Sendable {
    public var stops: [StopSchedule]
    /// The flags of each flagged day, by day index, in the order raised (E25). Empty without day settings.
    public var dayFlags: [Int: [DayFlag]]

    public init(stops: [StopSchedule], dayFlags: [Int: [DayFlag]] = [:]) {
        self.stops = stops
        self.dayFlags = dayFlags
    }

    public func schedule(for stopID: UUID) -> StopSchedule? { stops.first { $0.stopID == stopID } }
    /// Conflicts across the trip; a drive estimate is not counted.
    public var issueCount: Int { stops.reduce(0) { $0 + $1.conflicts.count } }
}

/// A proposed reordering the user can accept or ignore. Never applied automatically.
public struct OrderingSuggestion: Codable, Hashable, Sendable {
    public var dayIndex: Int
    /// Stop IDs in the suggested order for that day.
    public var order: [UUID]
    /// Conflicts in the current order and in the suggested one (the suggestion is only made when it has fewer).
    public var issuesBefore: Int
    public var issuesAfter: Int

    public init(dayIndex: Int, order: [UUID], issuesBefore: Int, issuesAfter: Int) {
        self.dayIndex = dayIndex
        self.order = order
        self.issuesBefore = issuesBefore
        self.issuesAfter = issuesAfter
    }
}
