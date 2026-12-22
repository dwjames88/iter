import Foundation
import IterCosts
import IterModel
import IterPlan
import IterSky
import IterUI
@testable import IterFeatures
@testable import IterScreens

// What the timeline tests of the road day are made of: SAMPLE-DATA section 6's Montana Loop as plain values, a trip run through the functions
// `BuildModel.recompute` calls, and the lines a timeline reads as, for a test to compare.
//
// Montana is a copy, in the values these tests need, of `MontanaTrip` in `IterFeaturesTests`' `BuildMontanaSupport.swift` (another target,
// which carries a router, a conditions feed and a sleeper this target has no use for). The run is the pure half of `BuildModel.recompute`:
// `Scheduler.schedule`, `TripDayLayout.make`, `BuildRowFactory.rows`, with every drive answered by the fixture's own legs, so nothing here
// waits for a router or reads a clock.

/// A trip planned with a set of legs, as the builder's rows have it. `stored` is the trip as the library keeps it; the plan is made from its
/// kept stops, so a skipped stop is left out of the legs and keeps its row in its place (E25 g).
struct TimelineRun {
    let stored: Trip
    let start: Place?
    let layout: TripDayLayout
    let rows: [BuildRow]
    let unit: DistanceUnit

    /// - `loading`: every drive is still being worked out (no state is known for any pair).
    init(_ stored: Trip, start: Place?, legs: [LegKey: Leg], windows: SessionWindows = [:], settings: DaySettings = .none, skipped: Set<UUID> = [],
         unit: DistanceUnit = .miles, loading: Bool = false) {
        var kept = stored
        kept.stops = stored.stops.filter { !skipped.contains($0.id) }
        let schedule = Scheduler().schedule(trip: kept, start: start, windows: windows, legs: legs, days: settings)
        let layout = TripDayLayout.make(trip: kept, start: start, schedule: schedule, lights: [:], suggestions: [])
        var pairFor: [UUID: LegKey] = [:]
        // The stops in trip order: by day, then as stored (`BuildModel.ordered`, the scheduler's order).
        let ordered = kept.stops.enumerated().sorted { a, b in
            a.element.dayIndex != b.element.dayIndex ? a.element.dayIndex < b.element.dayIndex : a.offset < b.offset
        }.map(\.element)
        for (index, stop) in ordered.enumerated() {
            if index > 0 { pairFor[stop.id] = LegKey(ordered[index - 1].id, stop.id) } else if let start { pairFor[stop.id] = LegKey(start.id, stop.id) }
        }
        let states: [LegKey: DriveLegState] = loading ? [:] : Dictionary(uniqueKeysWithValues: pairFor.values.map { ($0, DriveLegState.ready) })
        let basis: [LegKey: DriveBasis] = Dictionary(uniqueKeysWithValues: pairFor.values.map { ($0, DriveBasis.sample) })
        let context = BuildRowContext(trip: kept, scores: [:], pairFor: pairFor, states: states, basis: basis, unit: unit,
                                      skipped: BuildRowFactory.skippedStops(in: stored, skipped: skipped))
        self.stored = stored
        self.start = start
        self.layout = layout
        self.rows = BuildRowFactory.rows(layout: layout, context: context)
        self.unit = unit
    }

    /// The timeline of a day, as `TripView` asks for it.
    func items(day: Int, today: LocalDay? = nil) -> [TimelineItem] {
        TripTimeline.items(day: day, rows: rows, locale: TimelineLines.us, unit: unit, today: today)
    }

    /// The drives of the whole trip, in the order the cost model's per-drive values come in.
    var costOrder: [UUID] { TripCostInputs.drives(layout).map(\.toStopID) }
}

/// SAMPLE-DATA section 6: Great Falls, then Saturday's Logan Pass (2 h) and the lodge, Sunday's Libby (15 min), Kootenai Falls (45 min, when asked for),
/// Sandpoint and Spokane (Pacific time, no time spent at either). Every stop is a waypoint or the lodge: a flexible stop timed forward from the day's
/// 8:00 AM start.
struct TimelineMontana {
    static let denver = TimeZone(identifier: "America/Denver")!
    static let pacific = TimeZone(identifier: "America/Los_Angeles")!
    static let firstDay = LocalDay(year: 2027, month: 6, day: 12)
    static let eightAM = DaySettings(start: LocalTime(hour: 8, minute: 0))

    struct Definition {
        var name: String
        var latitude: Double
        var longitude: Double
        var zone: TimeZone
        var day: Int
        var kind: StopKind
        var dwell: Int
    }

    static let definitions: [Definition] = [
        .init(name: "Logan Pass", latitude: 48.69627, longitude: -113.71811, zone: denver, day: 0, kind: .waypoint, dwell: 120),
        .init(name: "Lodge at Whitefish Lake", latitude: 48.41107, longitude: -114.33763, zone: denver, day: 0, kind: .lodging, dwell: 0),
        .init(name: "Libby", latitude: 48.38829, longitude: -115.556, zone: denver, day: 1, kind: .waypoint, dwell: 15),
        .init(name: "Kootenai Falls", latitude: 48.45556, longitude: -115.76472, zone: denver, day: 1, kind: .waypoint, dwell: 45),
        .init(name: "Sandpoint", latitude: 48.27659, longitude: -116.55325, zone: pacific, day: 1, kind: .waypoint, dwell: 0),
        .init(name: "Spokane", latitude: 47.65878, longitude: -117.42605, zone: pacific, day: 1, kind: .waypoint, dwell: 0),
    ]

    /// The fixture's drives by their places' names: metres and seconds (SAMPLE-DATA section 6).
    static let fixtureDrives: [String: (meters: Double, seconds: TimeInterval)] = [
        "Great Falls>Logan Pass": (281_635, 13_500), "Logan Pass>Lodge at Whitefish Lake": (93_986, 5_340),
        "Lodge at Whitefish Lake>Libby": (144_197, 5_820), "Libby>Sandpoint": (169_464, 7_260), "Sandpoint>Spokane": (117_321, 5_100),
    ]

    let start = Place(name: "Great Falls", coordinate: Coordinate(latitude: 47.50024, longitude: -111.30081), timeZoneIdentifier: "America/Denver",
                      category: .landscape, origin: .user)
    let stored: Trip
    private let byName: [String: Stop]

    /// `names` are the stops in trip order (the definitions' names).
    init(_ names: [String] = ["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Sandpoint", "Spokane"]) {
        var stops: [Stop] = []
        for name in names {
            guard let d = Self.definitions.first(where: { $0.name == name }) else { continue }
            let place = Place(name: d.name, coordinate: Coordinate(latitude: d.latitude, longitude: d.longitude), timeZoneIdentifier: d.zone.identifier,
                              category: .landscape, origin: .user)
            stops.append(Stop(place: place, dayIndex: d.day, session: .goldenMorning, dwellMinutes: d.dwell, kind: d.kind))
        }
        byName = Dictionary(uniqueKeysWithValues: stops.map { ($0.place.name, $0) })
        stored = Trip(name: "Montana Loop", startDay: Self.firstDay, dayCount: 2, stops: stops, startPlaceID: start.id)
    }

    func id(_ name: String) -> UUID { byName[name]?.id ?? UUID() }

    /// The legs: the fixture's, any of them replaced by `overrides` (seconds), and any pair `overrides` names that the fixture has not (100 km).
    func legs(overrides: [String: TimeInterval] = [:]) -> [LegKey: Leg] {
        var out: [LegKey: Leg] = [:]
        for ends in Set(Self.fixtureDrives.keys).union(overrides.keys) {
            let names = ends.split(separator: ">").map(String.init)
            let fromStop = byName[names[0]], toStop = byName[names[1]]
            guard let toStop, let from = names[0] == start.name ? start.id : fromStop?.id else { continue }
            let a = names[0] == start.name ? start.coordinate : fromStop!.place.coordinate
            let known = Self.fixtureDrives[ends]
            out[LegKey(from, toStop.id)] = Leg(from: a, to: toStop.place.coordinate, seconds: overrides[ends] ?? known?.seconds ?? 3_600,
                                               meters: known?.meters ?? 100_000, isEstimate: false)
        }
        return out
    }

    func run(overrides: [String: TimeInterval] = [:], settings: DaySettings = eightAM, skipped: [String] = [], unit: DistanceUnit = .miles,
             loading: Bool = false) -> TimelineRun {
        TimelineRun(stored, start: start, legs: legs(overrides: overrides), settings: settings, skipped: Set(skipped.map(id)), unit: unit, loading: loading)
    }
}

/// An evening-before drive: R19-3's fixture of `DayScheduleFactsEveningBeforeTests` (another target): Home, a sunset stop A on day 0, a sunrise
/// stop B on day 1 (Pacific) reached the evening before, and a flexible stop C after it.
struct TimelineEvening {
    static let denver = TimeZone(identifier: "America/Denver")!
    static let pacific = TimeZone(identifier: "America/Los_Angeles")!
    static let firstDay = LocalDay(year: 2027, month: 6, day: 12)

    let home = Self.place("Home", 40.0, denver)
    let a: Stop, b: Stop, c: Stop
    let trip: Trip
    let legs: [LegKey: Leg]
    let windows: SessionWindows
    let settings = DaySettings(start: LocalTime(hour: 8, minute: 0))

    private static func place(_ name: String, _ latitude: Double, _ zone: TimeZone) -> Place {
        Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: -110), timeZoneIdentifier: zone.identifier, category: .landscape, origin: .user)
    }

    private static func leg(_ a: Place, _ b: Place, minutes: Double, meters: Double) -> Leg {
        Leg(from: a.coordinate, to: b.coordinate, seconds: minutes * 60, meters: meters, isEstimate: false)
    }

    /// `hour:minute` on day `day` of the trip, on the clock of Denver.
    static func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        firstDay.adding(days: day).start(in: denver).addingTimeInterval(TimeInterval(hour * 3_600 + minute * 60))
    }

    init() {
        a = Stop(place: Self.place("A", 40.1, Self.denver), dayIndex: 0, session: .goldenEvening, setUpBufferMinutes: 0, kind: .light)
        b = Stop(place: Self.place("B", 40.2, Self.pacific), dayIndex: 1, session: .goldenMorning, setUpBufferMinutes: 0, kind: .light)
        c = Stop(place: Self.place("C", 40.3, Self.pacific), dayIndex: 1, session: .goldenMorning, dwellMinutes: 30, kind: .waypoint)
        legs = [LegKey(home.id, a.id): Self.leg(home, a.place, minutes: 240, meters: 400_000),
                LegKey(a.id, b.id): Self.leg(a.place, b.place, minutes: 180, meters: 250_000),
                LegKey(b.id, c.id): Self.leg(b.place, c.place, minutes: 60, meters: 80_000)]
        windows = [a.id: TimeSpan(start: Self.at(0, 17, 0), end: Self.at(0, 19, 30)), b.id: TimeSpan(start: Self.at(1, 7, 0), end: Self.at(1, 9, 0))]
        trip = Trip(name: "Evening", startDay: Self.firstDay, dayCount: 2, stops: [a, b, c], transferTimings: [1: .eveningBefore], startPlaceID: home.id)
    }

    func run() -> TimelineRun { TimelineRun(trip, start: home, legs: legs, windows: windows, settings: settings) }

    func facts(_ day: Int) -> DayScheduleFacts? {
        DayScheduleFacts.make(day: day, trip: trip, start: home, skipped: [],
                              schedule: Scheduler().schedule(trip: trip, start: home, windows: windows, legs: legs, days: settings), settings: settings)
    }
}

/// A timeline as lines of plain text, one per row, in the words and figures the rows draw (a time cut to the minute, a drive as "1 h 37 min · 89.6 mi").
enum TimelineLines {
    static let us = Locale(identifier: "en_US")

    /// The kit writes "7:24 AM" with a narrow no-break space; a test reads plain spaces.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{2009}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    static func time(_ date: Date, in zone: TimeZone) -> String { plain(TimeText.time(date, in: zone, locale: us)) }

    static func duration(from a: Date, to b: Date, style: TimeText.DurationStyle = .standalone) -> String {
        plain(TimeText.shortDuration(TripText.shownSeconds(from: a, to: b), style: style, locale: us))
    }

    /// A drive's distance as its row writes it.
    static func words(_ distance: TimelineDistance) -> String {
        switch distance {
        case .meters(let m): plain(TimeText.roadDistance(meters: m, locale: us))
        case .tenths(let n, let unit): "\(n / 10).\(n % 10) \(unit == .miles ? "mi" : "km")"
        }
    }

    static func words(_ detail: LeaveDetail) -> String {
        switch detail {
        case .status(let word): plain(word.text(locale: us))
        case .latestTimeToLeave: "Latest time to leave"
        case .noFixedArrival: "No fixed arrival"
        case .dayStart: "Day start"
        case .noRest: "No rest"
        case .eveningBefore: "Evening before"
        case .text(let t): plain(t)
        }
    }

    /// One line per row; a drive's lines (the clock change) are rows of their own after it.
    static func lines(_ items: [TimelineItem]) -> [String] {
        items.flatMap { item -> [String] in
            guard case .drive(let d) = item.kind else { return [line(item)] }
            return [line(item)] + d.lines.map(plain)
        }
    }

    static func line(_ item: TimelineItem) -> String {
        switch item.kind {
        case .spare(let free, let leaveBy, let zone): return "\(time(free, in: zone)) Spare \(duration(from: free, to: leaveBy, style: .padded))"
        case .leave(let leave): return "\(leave.leaveBy.map { time($0, in: leave.zone) } ?? "–:––") \(leave.title)" + (leave.detail.map { " · " + words($0) } ?? "")
        case .drive(let d): return "\(plain(TimeText.shortDuration(TimeInterval(d.minutes) * 60, style: .standalone, locale: us))) · \(words(d.distance))" + (d.basis.map { " · " + $0 } ?? "")
        case .driveLoading: return "Working out the drive…"
        case .skipped(let name): return "\(name) · Skipped"
        case .park(let park, let next, let zone, _):
            guard let park else { return "–:–– Park" }
            return "\(time(park, in: zone)) Park" + (next.map { " · \(duration(from: park, to: $0)) margin" } ?? " · no margin")
        case .walkIn(let arriveBy, let setUpBy, let zone): return "\(time(arriveBy, in: zone)) Walk in · \(duration(from: arriveBy, to: setUpBy))"
        case .setUp(let setUpBy, let start, let zone): return "\(time(setUpBy, in: zone)) Set up · \(duration(from: setUpBy, to: start))"
        case .stop(let s, let arriveBy):
            let lane = arriveBy.map { time($0, in: s.timeZone) } ?? s.arriveAbout.map { "about " + time($0, in: s.timeZone) } ?? s.time.map { time($0, in: s.timeZone) } ?? "–:––"
            return "\(lane) · \(s.number) \(s.name)"
        }
    }
}
