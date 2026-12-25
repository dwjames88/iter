import Foundation
import IterAstro
import IterCosts
import IterModel
import IterPlan
import IterSky

// The plain values the Trip Builder shows. Every one is `Equatable` and `Sendable`, carries no view type and no localized
// string except the few `message` helpers (English by default, locale-aware), so a view maps them straight onto the
// IterUI components (`StopCard`, `DriveSegmentRow`, `DayCardHeader`, `DaySelectorItem`, ...) and a row that did not change
// does not redraw.

// MARK: Issues

/// One problem with a stop's schedule, as a message the card can print.
public enum BuildIssue: Equatable, Sendable {
    /// The drive into the stop arrives after you need to be there (or you would have to leave before you are free).
    case driveDoesNotFit(shortBySeconds: TimeInterval)
    /// This stop's window starts before the one above it on the same day.
    case outOfOrder
    /// The sun does not make this window on this day (polar day or night).
    case windowMissing

    init?(_ issue: ScheduleIssue) {
        switch issue {
        case .driveDoesNotFit(let s): self = .driveDoesNotFit(shortBySeconds: s)
        case .outOfOrder: self = .outOfOrder
        case .windowMissing: self = .windowMissing
        case .driveEstimated: return nil
        }
    }

    public func message(locale: Locale = .current) -> String {
        switch self {
        case .driveDoesNotFit(let seconds):
            "Drive doesn't fit: \(BuildText.duration(max(seconds, 60), locale: locale)) short"
        case .outOfOrder:
            "This window starts before the stop above it"
        case .windowMissing:
            "The sun doesn't make this window on this day"
        }
    }
}

enum BuildText {
    /// "25 min", "1 hr, 5 min": whole minutes, rounded up.
    static func duration(_ seconds: TimeInterval, locale: Locale) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated,
                                                                maximumUnitCount: 2).locale(locale))
    }
}

// MARK: Light windows

/// One window the sun makes at a stop that day, with its score (nil until a forecast has one).
/// The same fields as `LightWindowPicker.Option`.
public struct BuildWindowOption: Equatable, Sendable, Identifiable {
    public var kind: LightWindowKind
    public var start: Date
    public var end: Date
    public var score: Int?
    public var id: LightWindowKind { kind }

    public init(kind: LightWindowKind, start: Date, end: Date, score: Int? = nil) {
        self.kind = kind
        self.start = start
        self.end = end
        self.score = score
    }
}

/// The best light of a day: the stop whose session scores highest (the earliest stop wins a tie; with no score anywhere, the
/// first stop's session).
public struct BuildBestWindow: Equatable, Sendable {
    public var stopID: UUID
    public var kind: LightWindowKind
    public var score: Int?
    public var start: Date
    public var end: Date
    public var timeZone: TimeZone

    public init(stopID: UUID, kind: LightWindowKind, score: Int?, start: Date, end: Date, timeZone: TimeZone) {
        self.stopID = stopID
        self.kind = kind
        self.score = score
        self.start = start
        self.end = end
        self.timeZone = timeZone
    }
}

// MARK: Header and day selector

/// The header card's facts.
public struct BuildHeader: Equatable, Sendable {
    public var name: String
    public var startDay: LocalDay
    public var endDay: LocalDay
    public var dayCount: Int
    public var stopCount: Int
    /// The trip's driving as the timeline shows it, in whole minutes: the sum of the durations shown on every drive row (the start
    /// place's drive included), each the difference of the clock times shown (`BuildDrive.shownMinutes`). This is the total the header
    /// reads, so the rows a user can see add up to it (DESIGN 6.1); it is `BuildRow.drivingShownMinutes(of:)` and equals the sum of the
    /// days' `BuildDayHeader.drivingShownMinutes`.
    public var drivingShownMinutes: Int
    /// What a screen formats for the header's driving total: `drivingShownMinutes` as seconds.
    public var drivingSeconds: TimeInterval { TimeInterval(drivingShownMinutes) * 60 }
    /// Every drive of the trip added up exactly, as the engine has it (the start place's drive included). A minute or two different
    /// from the shown total on a long trip; for a reader that needs the true duration rather than the one the rows add up to.
    public var engineDrivingSeconds: TimeInterval
    public var drivingMeters: Double
    /// The trip's distance in tenths of `distanceUnit`: the sum of the days' (`BuildDayHeader.distanceTenths`), each the sum of its drives' tenths
    /// (`BuildDrive.distanceTenths`), every drive rounded once by the cost core (RP21, DESIGN 6.1). nil when a drive's distance is unknown.
    public var distanceTenths: Int?
    /// The unit of every `distanceTenths` in this model: the region's, as the model was made with it.
    public var distanceUnit: DistanceUnit
    /// Some of that driving is a straight-line estimate.
    public var drivingIncludesEstimate: Bool
    /// Schedule conflicts across the trip (a drive estimate is not one).
    public var issueCount: Int
    public var isPinned: Bool

    public init(name: String, startDay: LocalDay, endDay: LocalDay, dayCount: Int, stopCount: Int, drivingShownMinutes: Int,
                engineDrivingSeconds: TimeInterval, drivingMeters: Double, distanceTenths: Int? = nil, distanceUnit: DistanceUnit = .miles,
                drivingIncludesEstimate: Bool, issueCount: Int, isPinned: Bool) {
        self.name = name
        self.startDay = startDay
        self.endDay = endDay
        self.dayCount = dayCount
        self.stopCount = stopCount
        self.drivingShownMinutes = drivingShownMinutes
        self.engineDrivingSeconds = engineDrivingSeconds
        self.drivingMeters = drivingMeters
        self.distanceTenths = distanceTenths
        self.distanceUnit = distanceUnit
        self.drivingIncludesEstimate = drivingIncludesEstimate
        self.issueCount = issueCount
        self.isPinned = isPinned
    }
}

/// One card of the day selector. `primarySession` and `stopCount` are what `DaySummary` takes; `bestScore` adds the day's
/// best-window score.
public struct BuildDayItem: Equatable, Sendable, Identifiable {
    public var index: Int
    public var date: LocalDay
    public var stopCount: Int
    /// The kind of the day's best window, else its first stop's session; nil with no stops.
    public var primarySession: LightWindowKind?
    public var bestScore: Int?
    public var hasConflict: Bool
    public var id: Int { index }

    public init(index: Int, date: LocalDay, stopCount: Int, primarySession: LightWindowKind?, bestScore: Int?, hasConflict: Bool) {
        self.index = index
        self.date = date
        self.stopCount = stopCount
        self.primarySession = primarySession
        self.bestScore = bestScore
        self.hasConflict = hasConflict
    }
}

// MARK: Rows

/// What the time on the left of a stop card is.
public enum BuildStopTimeLabel: Equatable, Sendable {
    /// A light stop: when you must be set up.
    case setUp
    /// A lodging or waypoint: when you arrive.
    case arrive
}

/// A stop card.
public struct BuildStop: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var placeID: UUID
    /// 1-based across the whole trip: the number on the map pin.
    public var number: Int
    public var name: String
    public var locality: String
    public var coordinate: Coordinate
    public var kind: StopKind
    public var session: LightWindowKind
    public var timeZone: TimeZone
    /// The time on the left of the card: set-up time for a light stop, arrival for a lodging or waypoint; nil when unknown.
    public var time: Date?
    public var timeLabel: BuildStopTimeLabel
    /// When to be at the car (set-up time minus the walk-in); nil without a window or fixed arrival.
    public var parkAt: Date?
    /// nil when the walk-in is not known (shown as unknown, never guessed).
    public var walkInMinutes: Int?
    public var setUpBufferMinutes: Int
    /// 0 means "until the window ends".
    public var dwellMinutes: Int
    /// When you are free to leave ("shoot until"); nil for an overnight lodging or a stop with no window.
    public var shootUntil: Date?
    public var fixedArrival: LocalTime?
    /// Every window the sun makes there that day, with its score (the light-window picker's menu).
    public var options: [BuildWindowOption]
    /// The chosen session's score for the score chip; nil until a forecast has one (and for lodging and waypoints).
    public var score: Int?
    /// A better score is still on its way (the forecast tier is not complete); the shown score is kept meanwhile.
    public var scoreIsImproving: Bool
    public var note: String
    public var issues: [BuildIssue]
    /// When the stop's session window starts: the time a timeline stop row shows (DESIGN 4.4). nil for a lodging or waypoint
    /// and for a window the sun does not make.
    public var windowStart: Date?
    /// When the stop's session window ends: "Sunrise · until 8:07 AM".
    public var windowEnd: Date?
    /// `StopSchedule.setUpBy`: the window start minus the set-up buffer. Light stops with a window only.
    public var setUpBy: Date?
    /// A stop with no deadline of its own (a lodging with no fixed arrival, a waypoint): when you get there if you leave when
    /// the leave row says, `leaveBy` + the drive. The row reads "about 5:19 PM". nil for every other stop.
    public var arriveAbout: Date?
    /// When direct light is really on the place: the stop's window after the terrain skyline (E24, DESIGN 6.4, O27), from the stop's
    /// conditions report for its day. **nil is unknown, never "takes nothing"**: a stop that is not a light stop, has no window, has no
    /// report yet, or whose report has no terrain horizon. A stop whose skyline takes nothing has the full window (`windowStart` to
    /// `windowEnd`) and `terrainLostSeconds == 0`. Only the words that say when the light ends read this; the plan's times
    /// (`windowStart`, `setUpBy`, the leave-by, the spare) keep the sun's window.
    public var effectiveWindow: TimeSpan?
    /// What the skyline takes of the window, in seconds: a morning window's start is delayed, an evening window's end is cut. nil when
    /// `effectiveWindow` is nil (unknown), 0 when the skyline takes nothing, else 30 s or more (the engine counts less as unchanged).
    public var terrainLostSeconds: TimeInterval?
    /// The stop is skipped (E25 g): left out of the plan, so the drive into the next stop bridges it. It keeps its row in its place and
    /// takes **no number** (`number` is 0, the map's pins and the stops after it count only kept stops), no time, no score and no issue.
    public var isSkipped: Bool

    public init(id: UUID, placeID: UUID, number: Int, name: String, locality: String, coordinate: Coordinate, kind: StopKind,
                session: LightWindowKind, timeZone: TimeZone, time: Date?, timeLabel: BuildStopTimeLabel, parkAt: Date?,
                walkInMinutes: Int?, setUpBufferMinutes: Int, dwellMinutes: Int, shootUntil: Date?, fixedArrival: LocalTime?,
                options: [BuildWindowOption], score: Int?, scoreIsImproving: Bool, note: String, issues: [BuildIssue],
                windowStart: Date? = nil, windowEnd: Date? = nil, setUpBy: Date? = nil, arriveAbout: Date? = nil,
                effectiveWindow: TimeSpan? = nil, terrainLostSeconds: TimeInterval? = nil, isSkipped: Bool = false) {
        self.id = id
        self.placeID = placeID
        self.number = number
        self.name = name
        self.locality = locality
        self.coordinate = coordinate
        self.kind = kind
        self.session = session
        self.timeZone = timeZone
        self.time = time
        self.timeLabel = timeLabel
        self.parkAt = parkAt
        self.walkInMinutes = walkInMinutes
        self.setUpBufferMinutes = setUpBufferMinutes
        self.dwellMinutes = dwellMinutes
        self.shootUntil = shootUntil
        self.fixedArrival = fixedArrival
        self.options = options
        self.score = score
        self.scoreIsImproving = scoreIsImproving
        self.note = note
        self.issues = issues
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.setUpBy = setUpBy
        self.arriveAbout = arriveAbout
        self.effectiveWindow = effectiveWindow
        self.terrainLostSeconds = terrainLostSeconds
        self.isSkipped = isSkipped
    }

    /// When the light ends, for the words that say so ("Golden hour · until 4:46 PM"): the terrain-adjusted end when there is one, else
    /// the sun's. A morning window's end is the sun's either way, because a ridge delays the start.
    public var lightEndsAt: Date? { effectiveWindow?.end ?? windowEnd }

    /// The terrain line ("Ridge hides the first 9 min"), only when the skyline changes the window by at least a minute as the clock
    /// times show it; nil otherwise, including when the terrain is unknown. The kit owns the words.
    public var terrainNote: BuildTerrainNote? {
        guard let windowStart, let windowEnd else { return nil }
        return BuildTerrainNote(window: TimeSpan(start: windowStart, end: windowEnd), effective: effectiveWindow, lostSeconds: terrainLostSeconds)
    }
}

/// Which side of a window the skyline takes light from.
public enum BuildTerrainSide: Equatable, Sendable {
    /// A ridge delays the start of a morning window: "Ridge hides the first 9 min".
    case start
    /// A ridge takes the sun before the end of an evening window: "Ridge hides the last 10 min".
    case end
}

/// The terrain line of a stop: which side lost light and how much.
public struct BuildTerrainNote: Equatable, Sendable {
    public var side: BuildTerrainSide
    /// Whole minutes, the difference of the clock times shown (at least 1).
    public var minutes: Int
    /// The engine's figure, in seconds.
    public var seconds: TimeInterval

    public init(side: BuildTerrainSide, minutes: Int, seconds: TimeInterval) {
        self.side = side
        self.minutes = minutes
        self.seconds = seconds
    }

    /// What the skyline takes of `window`, given the `effective` window after it and the engine's `lostSeconds`: the one terrain rule, for a
    /// stop's line and for the place card's (DESIGN 6.1, D1). nil when the terrain is unknown, takes nothing, or changes nothing the clock shows.
    ///
    /// **Rounding.** `minutes` is the difference of the two clock times as displayed, each cut to the minute like every time on the
    /// screen (7:25:47 shows 7:25, 7:34:01 shows 7:34, so 9 min), not the duration rounded to the nearest minute (493 s is 8 min). So
    /// the minutes agree with the clock times shown: the window's start or end, and where the light really starts or ends. `seconds` is
    /// the engine's exact figure. A change that does not move the displayed minute (40 s lost inside one displayed minute) has no line.
    public init?(window: TimeSpan, effective: TimeSpan?, lostSeconds: TimeInterval?) {
        guard let effective, let lostSeconds, lostSeconds > 0 else { return nil }
        let side: BuildTerrainSide, minutes: Int
        if effective.start > window.start {
            side = .start
            minutes = BuildClock.minutes(from: window.start, to: effective.start)
        } else if effective.end < window.end {
            side = .end
            minutes = BuildClock.minutes(from: effective.end, to: window.end)
        } else {
            return nil
        }
        guard minutes >= 1 else { return nil }
        self.init(side: side, minutes: minutes, seconds: lostSeconds)
    }
}

/// What a drive's time rests on.
public enum DriveBasis: Equatable, Sendable {
    /// MapKit's traffic for this departure time.
    case trafficAware(departing: Date)
    /// MapKit's typical drive time (no departure time known, or it is beyond the traffic horizon).
    case typical
    /// No road route: a straight-line guess, labelled as such.
    case estimate
    /// Sample data: the built-in router's drive time. Never described as traffic.
    case sample

    /// "With traffic", "Typical" or "Estimated" (English; views may phrase it themselves).
    public var label: String {
        switch self {
        case .trafficAware: "With traffic"
        case .typical: "Typical"
        case .estimate: "Estimated"
        case .sample: "Sample drive time"
        }
    }
}

/// Where a drive's lookup stands.
public enum DriveLegState: Equatable, Sendable {
    /// Being asked for (or queued); the row shows the estimate meanwhile.
    case loading
    /// A road route is known.
    case ready
    /// Throttled or offline; asked again at `retryAt`.
    case failed(retryAt: Date)
    /// MapKit has no road route between the two places. Final.
    case noRoute
}

/// A drive between two stops, into a day's first stop, or from the start place.
public struct BuildDrive: Equatable, Sendable, Identifiable {
    /// The stop the drive arrives at.
    public var toStopID: UUID
    public var fromName: String
    public var fromLocality: String
    public var fromStart: Bool
    public var state: DriveLegState
    /// nil only for the trip's first stop when there is no start place.
    public var seconds: TimeInterval?
    public var meters: Double?
    /// The time is a straight-line estimate (the same as `DriveSegmentRow.Drive.isEstimate`).
    public var isEstimate: Bool
    public var basis: DriveBasis?
    public var leaveBy: Date?
    public var leaveZone: TimeZone
    public var issue: BuildIssue?
    public var note: String
    /// For a transfer into a day: Morning or Evening Before, the rule the scheduler actually used (`StopSchedule.transferTiming`):
    /// after an overnight lodging it is `.morning` whatever the trip asks for.
    public var transferTiming: TransferTiming?
    /// `leaveBy` + the drive: when you park if you leave at leave-by. nil without a leave-by or a drive time. For a stop with no
    /// deadline of its own this is "about" when you arrive.
    public var arrive: Date?
    /// The safety margin the scheduler took (`StopSchedule.safetyMargin`: 5 min + 10% of the drive, the same function Go uses).
    /// 0 where it took none (a stop chained from the previous stop). For a flexible stop that opens a day it is the margin worked
    /// into its latest leave-by; the Park row of a `.flexible` drive does not show it ("Arrive about", DESIGN 4.4).
    public var marginSeconds: TimeInterval
    /// When you must have parked: `StopSchedule.arriveBy`. `leaveBy` + the drive + `marginSeconds` for a stop timed from a deadline.
    public var parkBy: Date?
    /// `leaveBy` − the time the previous stop frees you. nil wherever the scheduler makes no such check (`rule`).
    public var spareSeconds: TimeInterval?
    /// Which rule timed the drive; says whether there is a spare and a fit word. nil only when there is no drive.
    public var rule: LeaveRule?
    /// The start of the day this drive opens (`StopSchedule.dayStart`, E25): set only on a flexible stop that opens a day under the morning
    /// rule when the day has a start. `leaveCaption` says what it means for the Leave row.
    public var dayStart: Date?
    /// The drive's distance in tenths of the region's unit (`BuildHeader.distanceUnit`), rounded by the cost core's own arithmetic, once,
    /// from the leg's metres (RP21, R14-8); nil with no drive. A day's distance is the sum of its drives' tenths.
    public var distanceTenths: Int?

    public var id: UUID { toStopID }
    public var fits: Bool { issue == nil }

    /// What a Leave row says beside its time about the day's start (DESIGN 4.4, E25).
    public enum LeaveCaption: Equatable, Sendable {
        /// The leave-by is the day's start, to the instant: "Day start".
        case dayStart
        /// The day has a start, nothing was timed back from a bound stop, and the leave is later than the start (to the minute) because the
        /// previous stop freed you after it: "No rest".
        case noRest
    }

    /// "Day start" or "No rest" under the leave time; nil in every other case, **the timed-back one included** (a run timed back from a
    /// bound stop took a margin, `marginSeconds > 0`, and the day's flag, not this caption, says why).
    public var leaveCaption: LeaveCaption? {
        guard let dayStart, let leaveBy else { return nil }
        if leaveBy == dayStart { return .dayStart }
        if marginSeconds == 0, BuildClock.minute(leaveBy) > BuildClock.minute(dayStart) { return .noRest }
        return nil
    }

    /// A spare under this is Tight (DESIGN 6.4; the engine has no such line, this design's is 10 min).
    public static let tightBelow: TimeInterval = 600

    /// The fit word: only where the scheduler checked a deadline. `.doesNotFit` is the engine's `.driveDoesNotFit`, whatever the rule
    /// (an evening-before drive shows it only when the engine raises it); `.fits` and `.tight` need a spare, so only `.deadline`.
    public var fit: BuildFit? {
        if case .driveDoesNotFit(let short)? = issue { return .doesNotFit(shortBySeconds: short) }
        guard rule == .deadline, let spareSeconds else { return nil }
        return spareSeconds < Self.tightBelow ? .tight(spareSeconds: spareSeconds) : .fits(spareSeconds: spareSeconds)
    }

    /// The drive's duration as the timeline shows it: the difference of the leave and park times as displayed (each cut to the
    /// minute), so a row's time is the time above plus this (DESIGN 6.1). Rounded to the nearest minute when the drive stands alone.
    public var shownMinutes: Int? {
        if let leaveBy, let arrive { return BuildClock.minutes(from: leaveBy, to: arrive) }
        return seconds.map { Int(($0 / 60).rounded()) }
    }

    /// When the previous stop frees you (`leaveBy` − `spareSeconds`): the time on the timeline's Spare row. nil wherever there is no spare.
    public var freeAt: Date? {
        guard let leaveBy, let spareSeconds else { return nil }
        return leaveBy.addingTimeInterval(-spareSeconds)
    }

    /// The spare as the timeline shows it: the difference of the Spare row's time (`freeAt`) and the leave time as displayed, so
    /// "Spare 5 h 50 min" is 8:07 AM to 1:57 PM on the page. nil wherever there is no spare.
    public var shownSpareMinutes: Int? {
        guard let freeAt, let leaveBy else { return nil }
        return BuildClock.minutes(from: freeAt, to: leaveBy)
    }

    /// The margin as the timeline shows it, the time between the Park row and the next, as displayed. nil with no margin.
    public var shownMarginMinutes: Int? {
        guard marginSeconds > 0, let arrive, let parkBy else { return nil }
        return BuildClock.minutes(from: arrive, to: parkBy)
    }

    public init(toStopID: UUID, fromName: String, fromLocality: String, fromStart: Bool, state: DriveLegState, seconds: TimeInterval?,
                meters: Double?, isEstimate: Bool, basis: DriveBasis?, leaveBy: Date?, leaveZone: TimeZone, issue: BuildIssue?,
                note: String, transferTiming: TransferTiming?, arrive: Date? = nil, marginSeconds: TimeInterval = 0, parkBy: Date? = nil,
                spareSeconds: TimeInterval? = nil, rule: LeaveRule? = nil, dayStart: Date? = nil, distanceTenths: Int? = nil) {
        self.toStopID = toStopID
        self.fromName = fromName
        self.fromLocality = fromLocality
        self.fromStart = fromStart
        self.state = state
        self.seconds = seconds
        self.meters = meters
        self.isEstimate = isEstimate
        self.basis = basis
        self.leaveBy = leaveBy
        self.leaveZone = leaveZone
        self.issue = issue
        self.note = note
        self.transferTiming = transferTiming
        self.arrive = arrive
        self.marginSeconds = marginSeconds
        self.parkBy = parkBy
        self.spareSeconds = spareSeconds
        self.rule = rule
        self.dayStart = dayStart
        self.distanceTenths = distanceTenths
    }
}

/// The word beside a leave: only where the scheduler checked a deadline (DESIGN 6.3, 6.4).
public enum BuildFit: Equatable, Sendable {
    /// Spare of 10 min or more.
    case fits(spareSeconds: TimeInterval)
    /// Spare under 10 min, 0 or more: "Tight · 4 min spare".
    case tight(spareSeconds: TimeInterval)
    /// The engine's `.driveDoesNotFit(shortBySeconds:)`.
    case doesNotFit(shortBySeconds: TimeInterval)
}

/// Clock times as the screens show them: the engine's instant cut to the minute (7:25:47 shows as 7:25).
enum BuildClock {
    /// The minute an instant shows in. Whole-minute zone offsets leave the cut the same in every zone.
    static func minute(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / 60).rounded(.down)) }
    /// The difference of two instants as displayed.
    static func minutes(from a: Date, to b: Date) -> Int { minute(b) - minute(a) }
}

/// Where you sleep, with what the Find Hotels button needs.
public struct BuildOvernight: Equatable, Sendable, Identifiable {
    /// The day before the night.
    public var afterDay: Int
    /// "Page, AZ", or the place's name when it has no locality.
    public var place: String
    public var coordinate: Coordinate
    public var id: Int { afterDay }

    public init(afterDay: Int, place: String, coordinate: Coordinate) {
        self.afterDay = afterDay
        self.place = place
        self.coordinate = coordinate
    }

    /// "Overnight near Page, AZ".
    public var text: String { "Overnight near \(place)" }

    /// The Apple Maps search for Hotels near the overnight (`maps://?q=Hotels&sll=lat,lon`), the same URL `FindHotelsButton` opens.
    public var findHotelsURL: URL? { URL(string: "maps://?q=Hotels&sll=\(coordinate.latitude),\(coordinate.longitude)") }
}

/// The day's light for the light bar: the morning events at the day's first light stop and the evening events at its last, each
/// with the stop it came from, so a label never disagrees with the stop row beneath it (DESIGN 2.5, O25). The events are the
/// light engine's, read off each stop's windows for the day (`LightEngine.windows`: blue morning starts at civil dawn and ends at
/// sunrise, golden morning ends with the sun 6° up, golden evening starts with the sun 6° down and ends at sunset, blue evening
/// ends at civil dusk). An event the sun does not produce that day (polar day or night) is nil.
public struct DayLightSpans: Equatable, Sendable {
    public struct Morning: Equatable, Sendable {
        public var stopID: UUID
        public var timeZone: TimeZone
        /// The sun 6° below the horizon, rising.
        public var civilDawn: Date?
        public var sunrise: Date?
        /// The sun 6° above the horizon, rising: the end of the sunrise window.
        public var sixDegreesUp: Date?

        public init(stopID: UUID, timeZone: TimeZone, civilDawn: Date?, sunrise: Date?, sixDegreesUp: Date?) {
            self.stopID = stopID
            self.timeZone = timeZone
            self.civilDawn = civilDawn
            self.sunrise = sunrise
            self.sixDegreesUp = sixDegreesUp
        }
    }

    public struct Evening: Equatable, Sendable {
        public var stopID: UUID
        public var timeZone: TimeZone
        /// The sun 6° above the horizon, setting: the start of the sunset window.
        public var sixDegreesDown: Date?
        public var sunset: Date?
        /// The sun 6° below the horizon, setting.
        public var civilDusk: Date?

        public init(stopID: UUID, timeZone: TimeZone, sixDegreesDown: Date?, sunset: Date?, civilDusk: Date?) {
            self.stopID = stopID
            self.timeZone = timeZone
            self.sixDegreesDown = sixDegreesDown
            self.sunset = sunset
            self.civilDusk = civilDusk
        }
    }

    /// nil when the day has no light stop with windows.
    public var morning: Morning?
    public var evening: Evening?

    public init(morning: Morning? = nil, evening: Evening? = nil) {
        self.morning = morning
        self.evening = evening
    }
}

/// A day card's header.
public struct BuildDayHeader: Equatable, Sendable, Identifiable {
    public var index: Int
    public var date: LocalDay
    public var sunrise: Date?
    public var sunset: Date?
    public var timeZone: TimeZone
    public var stopCount: Int
    /// Every leg driven that day, as the timeline shows them (`BuildDrive.shownMinutes`): the sum of the durations shown, in whole
    /// minutes, which is what the day's Driving reads so the rows add up (DESIGN 6.1), and the days add up to the header's total. The
    /// legs are the drives between the day's stops, the drive into its first stop when that is made in the morning (or from the start
    /// place), and the next day's drive into its first stop when that is made the evening before. "Evening before" is the rule the
    /// scheduler actually used (`StopSchedule.transferTiming`), not the trip's setting; the plan decides it (`TripDriveItem.drivenOnDay`).
    public var drivingShownMinutes: Int
    /// What a screen formats for the day's driving: `drivingShownMinutes` as seconds.
    public var drivingSeconds: TimeInterval { TimeInterval(drivingShownMinutes) * 60 }
    /// The same legs added up exactly, as the engine has them (`TripDayGroup.drivingSeconds`).
    public var engineDrivingSeconds: TimeInterval
    /// The sum of the tenths of every drive made that day (`BuildDrive.distanceTenths`), in the unit of `BuildHeader.distanceUnit`; nil when
    /// one of them is unknown. The same legs as `drivingShownMinutes`, so the days add up to the header's `distanceTenths`.
    public var distanceTenths: Int?
    public var hasEstimatedDrive: Bool
    public var conflictCount: Int
    public var best: BuildBestWindow?
    /// The light bar's events (E7, O25).
    public var light: DayLightSpans
    /// The moon's illuminated fraction, 0 to 1, as `DayLight.moonPhase` has it for the day (the phase at the start of the night
    /// window, or local noon with none). nil for a day with no stops.
    public var moonIllumination: Double?
    public var moonPhaseName: MoonPhase.Name?
    public var id: Int { index }

    public init(index: Int, date: LocalDay, sunrise: Date?, sunset: Date?, timeZone: TimeZone, stopCount: Int,
                drivingShownMinutes: Int, engineDrivingSeconds: TimeInterval, distanceTenths: Int? = nil, hasEstimatedDrive: Bool,
                conflictCount: Int, best: BuildBestWindow?, light: DayLightSpans = DayLightSpans(), moonIllumination: Double? = nil,
                moonPhaseName: MoonPhase.Name? = nil) {
        self.index = index
        self.date = date
        self.sunrise = sunrise
        self.sunset = sunset
        self.timeZone = timeZone
        self.stopCount = stopCount
        self.drivingShownMinutes = drivingShownMinutes
        self.engineDrivingSeconds = engineDrivingSeconds
        self.distanceTenths = distanceTenths
        self.hasEstimatedDrive = hasEstimatedDrive
        self.conflictCount = conflictCount
        self.best = best
        self.light = light
        self.moonIllumination = moonIllumination
        self.moonPhaseName = moonPhaseName
    }
}

/// A light-first reordering the user can apply or dismiss.
public struct BuildSuggestion: Equatable, Sendable {
    public var dayIndex: Int
    /// Stop ids in the suggested order.
    public var order: [UUID]
    public var issuesBefore: Int
    public var issuesAfter: Int

    public init(dayIndex: Int, order: [UUID], issuesBefore: Int, issuesAfter: Int) {
        self.dayIndex = dayIndex
        self.order = order
        self.issuesBefore = issuesBefore
        self.issuesAfter = issuesAfter
    }

    /// "Putting the day in light order clears 2 conflicts".
    public var message: String {
        let fixed = max(1, issuesBefore - issuesAfter)
        return "Putting this day in light order clears \(fixed) \(fixed == 1 ? "conflict" : "conflicts")"
    }
}

/// The card between two days (or the first drive from the start place): the drive and the night.
public struct BuildTransfer: Equatable, Sendable {
    public var day: Int
    public var drive: BuildDrive?
    /// The timing the Morning / Evening Before picker shows: the trip's setting (always Morning for the first day).
    public var timing: TransferTiming
    /// Whether the picker applies (a day after the first).
    public var canChooseTiming: Bool
    /// The rule the scheduler actually used for this drive, which the transfer sentence is built from (E8): the setting, except
    /// after an overnight lodging, where it is Morning whatever the picker says. The picker keeps showing `timing`.
    public var effectiveTiming: TransferTiming
    /// Where you slept the night before this day's drive, shown in the card.
    public var overnight: BuildOvernight?

    public init(day: Int, drive: BuildDrive?, timing: TransferTiming, canChooseTiming: Bool, overnight: BuildOvernight?,
                effectiveTiming: TransferTiming? = nil) {
        self.day = day
        self.drive = drive
        self.timing = timing
        self.canChooseTiming = canChooseTiming
        self.effectiveTiming = effectiveTiming ?? drive?.transferTiming ?? timing
        self.overnight = overnight
    }
}

/// One row of the builder list, in order: day headers, stops, drives, the foot of each day, and transfer cards.
public struct BuildRow: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case dayHeader(BuildDayHeader)
        case suggestion(BuildSuggestion)
        case conflicts(Int)
        case stop(BuildStop)
        case drive(BuildDrive)
        /// "Add Stop" and, when the overnight is not in a transfer card, the overnight note with Find Hotels.
        case footer(day: Int, overnight: BuildOvernight?)
        case transfer(BuildTransfer)
    }

    public var id: String
    public var day: Int
    public var kind: Kind
    /// Where the row sits in its day card; nil for a transfer card.
    public var position: TripBuilderRowPosition?

    public init(id: String, day: Int, kind: Kind, position: TripBuilderRowPosition?) {
        self.id = id
        self.day = day
        self.kind = kind
        self.position = position
    }
}

extension BuildRow {
    /// The drive this row carries, for a drive row or a transfer card.
    public var drive: BuildDrive? {
        switch kind {
        case .drive(let drive): drive
        case .transfer(let transfer): transfer.drive
        default: nil
        }
    }

    /// The trip's driving as the timeline shows it: the sum of the durations shown on every drive row (`BuildDrive.shownMinutes`),
    /// so the rows add up to the total the header reads (DESIGN 6.1). The engine's own sum (`BuildHeader.drivingSeconds`) can
    /// differ by a minute or two, because each shown duration is the difference of two clock times cut to the minute.
    public static func drivingShownMinutes(of rows: [BuildRow]) -> Int {
        rows.reduce(0) { $0 + ($1.drive?.shownMinutes ?? 0) }
    }

    /// The trip's distance in tenths: the sum of the day headers' (`BuildDayHeader.distanceTenths`), each the sum of its drives', so the days
    /// add up to the total. nil when any day's is unknown. No rounding of its own.
    public static func distanceTenths(of rows: [BuildRow]) -> Int? {
        var total = 0
        for case .dayHeader(let header) in rows.map(\.kind) {
            guard let tenths = header.distanceTenths else { return nil }
            total += tenths
        }
        return total
    }
}

// MARK: Start place

/// Where day 1 starts, and when to leave it for the first stop.
public struct BuildStartPlace: Equatable, Sendable {
    public var placeID: UUID
    public var name: String
    public var locality: String
    public var coordinate: Coordinate
    /// When to leave for the trip's first stop; nil until the drive's time is known.
    public var firstLeaveBy: Date?
    public var timeZone: TimeZone

    public init(placeID: UUID, name: String, locality: String, coordinate: Coordinate, firstLeaveBy: Date?, timeZone: TimeZone) {
        self.placeID = placeID
        self.name = name
        self.locality = locality
        self.coordinate = coordinate
        self.firstLeaveBy = firstLeaveBy
        self.timeZone = timeZone
    }
}

// MARK: Map

/// A numbered pin on the route map. Selection is separate (`BuildModel.selectedStopID`), so choosing a stop does not change
/// this value.
public struct BuildWaypoint: Equatable, Sendable, Identifiable {
    public var stopID: UUID
    public var number: Int
    public var coordinate: Coordinate
    public var kind: StopKind
    public var name: String
    public var day: Int
    public var id: UUID { stopID }

    public init(stopID: UUID, number: Int, coordinate: Coordinate, kind: StopKind, name: String, day: Int) {
        self.stopID = stopID
        self.number = number
        self.coordinate = coordinate
        self.kind = kind
        self.name = name
        self.day = day
    }
}

/// One drawn drive: its road path thinned for drawing.
public struct BuildMapLeg: Equatable, Sendable, Identifiable {
    /// The stop it leaves from (the start place's id for the first drive); nil when no earlier stop is at the drive's first point.
    public var fromStopID: UUID?
    public var toStopID: UUID
    /// The day of the stop it arrives at.
    public var day: Int
    public var path: [Coordinate]
    /// True when the segment is drawn straight and dashed, whether or not its time is routed: an estimate, or a drive whose router gave
    /// no road (fewer than three points). Not the drive's own flag (`Leg.isEstimate`), which captions and costs read.
    public var isEstimate: Bool
    public var id: UUID { toStopID }

    public init(toStopID: UUID, day: Int, path: [Coordinate], isEstimate: Bool, fromStopID: UUID? = nil) {
        self.fromStopID = fromStopID
        self.toStopID = toStopID
        self.day = day
        self.path = path
        self.isEstimate = isEstimate
    }
}

/// Everything the route map draws. Equal across changes that do not touch the geometry (a selection, a note, a score).
public struct BuildMapContent: Equatable, Sendable {
    public var waypoints: [BuildWaypoint]
    public var legs: [BuildMapLeg]
    public var startCoordinate: Coordinate?

    public init(waypoints: [BuildWaypoint] = [], legs: [BuildMapLeg] = [], startCoordinate: Coordinate? = nil) {
        self.waypoints = waypoints
        self.legs = legs
        self.startCoordinate = startCoordinate
    }
}

// MARK: Conditions and packs

/// How far the conditions for the trip's stops have come.
public struct BuildConditionsProgress: Equatable, Sendable {
    public var totalStops: Int
    /// Stops whose forecast is complete.
    public var readyStops: Int
    /// Stops with a first score that a better forecast is still improving.
    public var improvingStops: Int
    /// Stops with no score yet.
    public var waitingStops: Int
    /// Stops still waiting on each forecast source, by display name ("NOAA", "MET Norway").
    public var pendingBySource: [String: Int]

    public init(totalStops: Int = 0, readyStops: Int = 0, improvingStops: Int = 0, waitingStops: Int = 0,
                pendingBySource: [String: Int] = [:]) {
        self.totalStops = totalStops
        self.readyStops = readyStops
        self.improvingStops = improvingStops
        self.waitingStops = waitingStops
        self.pendingBySource = pendingBySource
    }

    public var isComplete: Bool { totalStops > 0 && readyStops == totalStops }

    /// "Conditions: 4 of 9 stops ready; NOAA forecast still loading for 3". Empty for a trip with no stops.
    public var text: String {
        guard totalStops > 0 else { return "" }
        if isComplete { return "Conditions: \(totalStops == 1 ? "1 stop" : "all \(totalStops) stops") ready" }
        var text = "Conditions: \(readyStops) of \(totalStops) \(totalStops == 1 ? "stop" : "stops") ready"
        for (name, count) in pendingBySource.sorted(by: { ($1.value, $1.key) < ($0.value, $0.key) }) where count > 0 {
            text += "; \(name) forecast still loading for \(count)"
        }
        if waitingStops > 0 { text += "; waiting for a first score for \(waitingStops)" }
        return text
    }
}

/// The offline pack of a pinned trip.
public enum BuildPackState: Equatable, Sendable {
    /// No pack (the trip is not pinned, or none has been built).
    case none
    case building
    case ready(builtAt: Date)
    case failed
    /// Sample data: no pack is built, by design.
    case sampleData
    /// This library has no folder for packs (in memory), so none can be built. Not a failure.
    case unavailable
}

/// The `.iter` formats a trip can be shared in.
public enum BuildExportFormat: Sendable, Equatable {
    /// Format 2: stop kind, dwell, fixed arrivals, start place and library metadata. Merges by id on import.
    case v2
    /// Format 1, for Iter versions before the rebuild; leaves out what that format has no place for.
    case v1ForOlderIter
}
