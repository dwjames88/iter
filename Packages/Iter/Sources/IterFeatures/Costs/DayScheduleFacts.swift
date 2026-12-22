import Foundation
import IterModel

/// The schedule's facts a Day pane shows beside the costs (DESIGN 2.5 Day pane), as instants and zones: the view formats them
/// (IterFeatures cannot use IterUI's `TimeText`). B2 or TC8 fills it from `BuildDayHeader` in wave 2R (H8); until then the samples do.
public struct DayScheduleFacts: Hashable, Sendable, Identifiable {
    public var dayIndex: Int
    public var date: LocalDay
    /// Where the day leaves from and its last stop: "Lodge at Whitefish Lake" → "Spokane". nil for a day with no stops.
    public var routeFrom: String?
    public var routeTo: String?
    /// The day's first Leave row.
    public var leave: Date?
    public var leaveZone: TimeZone?
    /// The day's last arrival: a Park row, or a flexible stop's forward-timed "about" time (then `arriveIsAbout`).
    public var arrive: Date?
    public var arriveZone: TimeZone?
    public var arriveIsAbout: Bool
    /// The stops the day keeps, and those it skips ("3" with "1 skipped").
    public var stops: Int
    public var skipped: Int
    /// B2's flags in DESIGN 2.5's order. "No place to stay" and "Drives estimated" are not here: the costs carry them.
    public var flags: [DayFlagLine]

    public var id: Int { dayIndex }

    public init(dayIndex: Int, date: LocalDay, routeFrom: String?, routeTo: String?, leave: Date?, leaveZone: TimeZone?, arrive: Date?,
                arriveZone: TimeZone?, arriveIsAbout: Bool, stops: Int, skipped: Int, flags: [DayFlagLine]) {
        self.dayIndex = dayIndex
        self.date = date
        self.routeFrom = routeFrom
        self.routeTo = routeTo
        self.leave = leave
        self.leaveZone = leaveZone
        self.arrive = arrive
        self.arriveZone = arriveZone
        self.arriveIsAbout = arriveIsAbout
        self.stops = stops
        self.skipped = skipped
        self.flags = flags
    }
}

/// One flag under a Day pane, in DESIGN's words (R10-10): "No rest" with "Arrives 9:00 AM, after the 8:00 AM day start".
public struct DayFlagLine: Hashable, Sendable {
    public enum Role: Hashable, Sendable {
        case danger, warning
    }

    public var role: Role
    public var title: String
    /// The one line under the title, in secondary text; nil for none.
    public var detail: String?

    public init(role: Role, title: String, detail: String?) {
        self.role = role
        self.title = title
        self.detail = detail
    }
}
