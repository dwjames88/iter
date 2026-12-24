import Foundation
import IterCosts
import IterModel

/// The schedule's facts a Day pane shows beside the costs (DESIGN 2.5 Day pane), as instants and zones: the view formats them
/// (IterFeatures cannot use IterUI's `TimeText`). The trip's build screen fills it from its day header; until then the samples do.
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
    /// The scheduler's flags as values, in the scheduler's order: `DayPaneFlag.forDay` puts a day's flags in DESIGN 2.5's order. "No place
    /// to stay" and "Drives estimated" are not here: the costs carry them (`DayCostValues.flags`); nor the fuel range check's warnings.
    public var flags: [DayPaneFlag]

    public var id: Int { dayIndex }

    public init(dayIndex: Int, date: LocalDay, routeFrom: String?, routeTo: String?, leave: Date?, leaveZone: TimeZone?, arrive: Date?,
                arriveZone: TimeZone?, arriveIsAbout: Bool, stops: Int, skipped: Int, flags: [DayPaneFlag]) {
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

/// One flag under a Day pane (DESIGN 2.5 Flags): its kind and the figures its words need, never its words. The view that shows it
/// composes them, with its own clock and duration formatters and `CostsWords`' templates, so a pane has one formatter and a 24-hour clock
/// cannot disagree with itself. Named apart from the scheduler's `IterPlan.DayFlag`, which this module also imports.
public enum DayPaneFlag: Hashable, Sendable {
    /// A stop of the day does not fit (danger).
    case doesNotFit
    /// "No rest" (danger, `noRest`), with its one line.
    case noRest(NoRest)
    /// "Leaves before 8:00 AM" (warning, `beforeDayStart`): the setting's time, a wall time printed as set.
    case leavesBeforeDayStart(LocalTime)
    /// "Over 8 h of driving" (warning, `overDrivingLimit`): the limit, in whole minutes.
    case overDrivingLimit(minutes: Int)
    /// "No fuel stop for 312.4 mi · range about 290 mi", or for a stretch holding an estimated drive "No fuel stop for at least 312 mi ·
    /// range about 290 mi" (warning, 6.7): the stretch's length (`StretchLength`), the range as shown, the whole figure rounded down, in
    /// the region's unit, and the energy the trip's vehicle refills with, which names the stop ("No charging stop for …" on an electric
    /// trip). The energy changes words only, never the rank.
    case noFuelStop(StretchLength, range: Int, unit: DistanceUnit, refill: RefillKind)
    /// "Arrives after 10:00 PM" (warning, `pastLatestArrival`): the setting's time, a wall time printed as set.
    case arrivesAfterLatest(LocalTime)
    /// "No place to stay" (warning): a night before the last day that no stay covers (2.5 Nights).
    case noPlaceToStay
    /// "Drives estimated", in secondary text with no symbol; "Drives estimated · fuel range not checked" when the fuel range check is on
    /// and a stretch touching the day holds an estimated drive whose distance cannot settle it.
    case drivesEstimated(fuelRangeNotChecked: Bool)
    /// "Fuel range not checked · an earlier drive is estimated", in secondary text with no symbol: a day the fuel range check could not
    /// vouch for because an EARLIER day's drive in the same stretch is estimated or loading, while the day's own drives are all
    /// measured. Never on the same day as `drivesEstimated`: `forDay` folds a day's notes into one line, and when the day's
    /// own drives are estimated that line is `drivesEstimated(fuelRangeNotChecked: true)`.
    case fuelRangeNotChecked

    /// "No rest"'s line: the time the previous stop freed you and the time it conflicts with, "Arrives 9:00 AM, after the 8:00 AM
    /// day start" or "Leaves 11:10 PM Sat, after the 10:18 PM Sat leave-by". The three times of the case share the previous stop's
    /// zone; a time on another date than the pane's takes 6.1's Time inside a day, which the view applies.
    public struct NoRest: Hashable, Sendable {
        /// "Arrives" for the previous stop's arrival, "Leaves" for its own departure.
        public enum Freed: Hashable, Sendable { case arrival, departure }
        /// "day start" when the opener left when freed, "leave-by" when it was timed back.
        public enum Against: Hashable, Sendable { case dayStart, leaveBy }

        public var freedAt: Date
        public var freed: Freed
        public var against: Against
        public var againstAt: Date
        public var zone: TimeZone

        public init(freedAt: Date, freed: Freed, against: Against, againstAt: Date, zone: TimeZone) {
            self.freedAt = freedAt
            self.freed = freed
            self.against = against
            self.againstAt = againstAt
            self.zone = zone
        }
    }

    /// How long a stretch with no fuel stop is known to be (6.7): measured, in tenths of the unit; or,
    /// when it holds an estimated drive, only its lower bound (measured legs plus each estimated leg's straight line), in whole units
    /// already rounded down, printed as a bound and never in tenths, which read as measured (6.1).
    public enum StretchLength: Hashable, Sendable {
        case measured(tenths: Int)
        case atLeast(whole: Int)
    }

    /// How the pane draws a flag: a danger or a warning `StatusLabel`, or a note in secondary text with no symbol.
    public enum Role: Hashable, Sendable {
        case danger, warning, note
    }

    public var role: Role {
        switch self {
        case .doesNotFit, .noRest: .danger
        case .leavesBeforeDayStart, .overDrivingLimit, .noFuelStop, .arrivesAfterLatest, .noPlaceToStay: .warning
        case .drivesEstimated, .fuelRangeNotChecked: .note
        }
    }

    /// The kind's place in DESIGN 2.5's list: dangers first, then the warnings in the order of the day, then the notes:
    /// "Drives estimated", then "Fuel range not checked" (never both on one day after `forDay`).
    var rank: Int {
        switch self {
        case .doesNotFit: 0
        case .noRest: 1
        case .leavesBeforeDayStart: 2
        case .overDrivingLimit: 3
        case .noFuelStop: 4
        case .arrivesAfterLatest: 5
        case .noPlaceToStay: 6
        case .drivesEstimated: 7
        case .fuelRangeNotChecked: 8
        }
    }

    /// The arguments of `forDay`: the day's schedule, the fuel range check, the cost model. `forDay` checks each argument against `comes(in:)`.
    enum Source: Hashable, Sendable, CaseIterable {
        case schedule, fuelRange, costs
    }

    /// Whether the kind may come in that argument: the scheduler's five in the schedule's; No fuel stop in the range warnings; No place
    /// to stay in the costs'; Drives estimated in the costs' (the note) or the range warnings' (its "fuel range not checked"); Fuel range
    /// not checked in the range warnings' only.
    func comes(in source: Source) -> Bool {
        switch self {
        case .doesNotFit, .noRest, .leavesBeforeDayStart, .overDrivingLimit, .arrivesAfterLatest: source == .schedule
        case .noFuelStop: source == .fuelRange
        case .noPlaceToStay: source == .costs
        case .drivesEstimated: source == .costs || source == .fuelRange
        case .fuelRangeNotChecked: source == .fuelRange
        }
    }

    /// Flags in DESIGN 2.5's order: the one place that order lives. Each rank present is taken in turn and its flags in the order they
    /// came, so two flags of one kind keep it by construction, with no sort to trust, and no flag can be dropped or added.
    public static func ordered(_ flags: [DayPaneFlag]) -> [DayPaneFlag] {
        Set(flags.map(\.rank)).sorted().flatMap { rank in flags.filter { $0.rank == rank } }
    }

    /// Every flag of one day, the Day pane's one call: the schedule's (`schedule.flags`), the costs' (`costs.flags`) and the day's fuel range
    /// warnings (`.noFuelStop`, one per stretch that runs out that day, 6.7), all inside the one ordering, so a range warning takes its
    /// place after "Over 8 h of driving" and never lands after the list. The pane shows exactly this and appends nothing. `fuelRange` has
    /// no default: a pane passes `[]` until the fuel range check gives it its warnings.
    ///
    /// A day has ONE note line. Whether the day's own drives are estimated is the costs' word alone (`costs.flags`); whether the range
    /// was not checked is the range check's (`.fuelRangeNotChecked`, or the older `.drivesEstimated(fuelRangeNotChecked: true)` in
    /// `fuelRange`). Own drives estimated: `drivesEstimated(fuelRangeNotChecked:)`, "not checked" if the check says so (the estimated
    /// form wins when both come). Own drives measured but not checked: `fuelRangeNotChecked`. Neither: no note.
    ///
    /// Each argument holds only its own kinds, checked in debug builds (a kind in the wrong list would show twice or on the wrong day):
    /// `schedule.flags` Does not fit (at most once), No rest, Leaves before, Over … of driving, Arrives after; `fuelRange` No fuel stop,
    /// Fuel range not checked and Drives estimated (its "not checked"); `costs.flags` No place to stay and Drives estimated; and the
    /// costs are the schedule's day's.
    public static func forDay(_ schedule: DayScheduleFacts, _ costs: DayCostValues, fuelRange: [DayPaneFlag]) -> [DayPaneFlag] {
        assert(schedule.dayIndex == costs.dayIndex, "a day's costs from another day: \(costs.dayIndex) for \(schedule.dayIndex)")
        assert(schedule.flags.allSatisfy { $0.comes(in: .schedule) } && schedule.flags.filter { $0 == .doesNotFit }.count <= 1,
               "the schedule's flags hold a kind that is not the scheduler's, or Does not fit twice: \(schedule.flags)")
        assert(fuelRange.allSatisfy { $0.comes(in: .fuelRange) }, "the range warnings hold another kind: \(fuelRange)")
        assert(Set(fuelRange.compactMap(\.refill)).count <= 1, "one day's range warnings name two energies: \(fuelRange)")
        assert(costs.flags.allSatisfy { $0.comes(in: .costs) }, "the costs' flags hold another kind: \(costs.flags)")
        let all = schedule.flags + costs.flags + fuelRange
        let ownEstimated = costs.flags.contains { $0.estimatedNote != nil }
        let notChecked = all.contains { $0 == .fuelRangeNotChecked || $0.estimatedNote == true }
        let note: [DayPaneFlag] = ownEstimated ? [.drivesEstimated(fuelRangeNotChecked: notChecked)] : notChecked ? [.fuelRangeNotChecked] : []
        return ordered(all.filter { $0.estimatedNote == nil && $0 != .fuelRangeNotChecked } + note)
    }

    /// The energy a range warning names; nil for every other kind.
    private var refill: RefillKind? {
        if case .noFuelStop(_, _, _, let refill) = self { refill } else { nil }
    }

    /// A Drives estimated note's "fuel range not checked"; nil for every other kind.
    private var estimatedNote: Bool? {
        if case .drivesEstimated(let notChecked) = self { notChecked } else { nil }
    }
}

extension DayCostValues {
    /// The cost model's flags for the day, as values: "No place to stay" on a night with no stay, then "Drives estimated" when one of its
    /// drives is an estimate (never "not checked": that is the fuel range check's to say). The Day pane takes them through
    /// `DayPaneFlag.forDay`, with the schedule's and the fuel range check's.
    public var flags: [DayPaneFlag] {
        (noPlaceToStay ? [.noPlaceToStay] : []) + (drivesEstimated ? [.drivesEstimated(fuelRangeNotChecked: false)] : [])
    }
}

/// The flags' words (DESIGN 2.5), shared: each takes pieces the view has already formatted (a time, a duration), so no model holds
/// a composed flag and the view's formatters decide every figure. Kept beside the type they word.
extension CostsWords {
    public static let doesNotFit = "Does not fit"
    public static let noRest = "No rest"

    /// "Arrives 9:00 AM, after the 8:00 AM day start"; "Leaves 11:10 PM Sat, after the 10:18 PM Sat leave-by".
    public static func noRestLine(freed: DayPaneFlag.NoRest.Freed, at time: String, against: DayPaneFlag.NoRest.Against,
                                  at againstTime: String) -> String {
        let verb = freed == .departure ? "Leaves" : "Arrives"
        let what = against == .leaveBy ? "leave-by" : "day start"
        return "\(verb) \(time), after the \(againstTime) \(what)"
    }

    /// "Leaves before 8:00 AM".
    public static func leavesBefore(_ time: String) -> String { "Leaves before \(time)" }

    /// "Over 8 h of driving"; with a spoken duration, "Over 8 hours of driving".
    public static func overDriving(_ duration: String) -> String { "Over \(duration) of driving" }

    /// "Arrives after 10:00 PM".
    public static func arrivesAfter(_ time: String) -> String { "Arrives after \(time)" }

    /// "No fuel stop for 312.4 mi · range about 290 mi": a measured stretch, from its tenths' text and the range's text.
    public static func noFuelStop(measured stretch: String, range: String) -> String {
        "No fuel stop for \(stretch) · range about \(range)"
    }

    /// "No fuel stop for at least 312 mi · range about 290 mi": a bound, from its whole units' text and the range's text.
    public static func noFuelStop(atLeast stretch: String, range: String) -> String {
        "No fuel stop for at least \(stretch) · range about \(range)"
    }

    /// "No fuel stop for 312.4 miles, range about 290 miles", from the spoken texts.
    public static func noFuelStopSpoken(measured stretch: String, range: String) -> String {
        "No fuel stop for \(stretch), range about \(range)"
    }

    /// "No fuel stop for at least 312 miles, range about 290 miles", from the spoken texts.
    public static func noFuelStopSpoken(atLeast stretch: String, range: String) -> String {
        "No fuel stop for at least \(stretch), range about \(range)"
    }

    /// "No charging stop for 312.4 mi · range about 290 mi": an electric trip's measured stretch, from its tenths' text and the range's.
    public static func noChargingStop(measured stretch: String, range: String) -> String {
        "No charging stop for \(stretch) · range about \(range)"
    }

    /// "No charging stop for at least 312 mi · range about 290 mi": an electric trip's bound, from its whole units' text and the range's.
    public static func noChargingStop(atLeast stretch: String, range: String) -> String {
        "No charging stop for at least \(stretch) · range about \(range)"
    }

    /// "No charging stop for 312.4 miles, range about 290 miles", from the spoken texts.
    public static func noChargingStopSpoken(measured stretch: String, range: String) -> String {
        "No charging stop for \(stretch), range about \(range)"
    }

    /// "No charging stop for at least 312 miles, range about 290 miles", from the spoken texts.
    public static func noChargingStopSpoken(atLeast stretch: String, range: String) -> String {
        "No charging stop for at least \(stretch), range about \(range)"
    }

    /// "Fuel range not checked · an earlier drive is estimated": a day whose own drives are measured, in a stretch the check could not
    /// vouch for.
    public static let fuelRangeNotCheckedNote = "Fuel range not checked · an earlier drive is estimated"

    /// The same note as VoiceOver reads it: "Fuel range not checked, an earlier drive is estimated".
    public static let fuelRangeNotCheckedNoteSpoken = "Fuel range not checked, an earlier drive is estimated"

    /// "Drives estimated"; "Drives estimated · fuel range not checked".
    public static func drivesEstimatedNote(fuelRangeNotChecked: Bool) -> String {
        fuelRangeNotChecked ? "\(CostsText.drivesEstimated) · fuel range not checked" : CostsText.drivesEstimated
    }

    /// The note as VoiceOver reads it: "Drives estimated"; "Drives estimated, fuel range not checked".
    public static func drivesEstimatedNoteSpoken(fuelRangeNotChecked: Bool) -> String {
        fuelRangeNotChecked ? "\(CostsText.drivesEstimated), fuel range not checked" : CostsText.drivesEstimated
    }

    /// A flag read as one sentence: "No rest, Arrives 9:00 AM, after the 8:00 AM day start"; a flag with no line, its title.
    public static func flagSpoken(_ title: String, _ detail: String?) -> String {
        [title, detail].compactMap { $0 }.joined(separator: ", ")
    }
}
