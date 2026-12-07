import Foundation
import IterModel

/// Realistic sample snapshots for every state Go draws: the widget placeholder, SwiftUI previews and the snapshot renders
/// of the Go screens, the Live Activity and the widgets all use these, so every surface is checked against the same data.
/// A Moab, Utah evening (America/Denver). Times are relative to the `now` passed in.
///
/// **The light is the light engine's.** Every window in a snapshot taken at the case's `renderNow` is `LightEngine`'s for the
/// stop's place and day (Sat 24 and Sun 25 October 2026), cut to the minute: Mesa Arch's golden evening is 5:52 to 6:29 PM and its
/// blue evening 6:29 to 6:56 PM, so a stop is timed to a sunset a photographer can check. `GoSampleLightTests` holds each
/// window to `LightEngine.sessionWindow` within 60 seconds. The cases differ in the moment they are viewed, not in the light.
///
/// **The status is the engine's.** A case never says a status `LiveSchedule` would not give at its own `renderNow`: the leave status,
/// leave-by, arrival and earliest departure of the next stop, every row of the schedule, the cost of staying and the alternative are
/// what the engine answers for the trip this fixture describes, and "shooting" is only said while the window runs. The rule is
/// `LiveStatus` (blueprint D9: `leaveSoon` within 15 minutes of leave-by; `leaveNow` from leave-by while set-up can still be made;
/// `late` when you would arrive after set-up; `missed` when you would arrive after the window ends). `GoSampleStatusTests` replays every
/// case through `LiveSchedule.make` and fails on any difference.
public enum GoSample: String, CaseIterable, Sendable {
    /// No run.
    case idle
    /// Started; first departure hours away (countdown).
    case armedEarly
    /// Leave-by within 15 minutes.
    case leaveSoon
    /// Leave-by is now.
    case leaveNow
    /// Driving, arriving before set-up ("arrive 17:42 · 28 min before sunset").
    case drivingOnTime
    /// Driving, late for set-up, with the next-best stop offered.
    case drivingLate
    /// Driving, the window will be over on arrival, with the next-best stop offered.
    case drivingMissed
    /// At a stop, shooting: live sky blended with an observation, the window running, the plan fits.
    case atStopShooting
    /// At a stop, shooting, and staying costs the next stop ("Leave by 18:04 to make Moab lodging, 23 min before this window ends").
    case atStopStayCost
    /// Just arrived automatically (geofence): "Not yet" undo for 2 minutes.
    case arrivedUndo
    /// Done with one stop, the next leave-by later today.
    case betweenStops
    /// Done for the day; the next stop is tomorrow morning (Evening Before suggestion).
    case betweenOvernight
    /// The user paused trip mode.
    case paused
    /// The run is over: a short summary.
    case finished
    /// No network: offline-estimate ETA, last good conditions with their ages, "No live data".
    case offline
    /// The app has not run for hours: every value old, the snapshot's age shown.
    case stale
    /// An official alert in force at the next stop.
    case alert
    /// Low Power Mode: refresh intervals stretched, the card says so.
    case powerSaving
    /// No window within the live horizon: the next window's forecast score with its trend.
    case nextWindowForecast

    /// The moment this case is meant to be viewed. The windows are the light engine's and the statuses are the engine's at that moment,
    /// so the clock moves to the moment each case is about, keeping the figure it exists to show. Each case's trip is `plan`; every stop
    /// before the one you are at or heading for is done, and its window is over by then.
    /// - Mesa Arch cases (`leaveSoon`, `betweenStops`, `paused`, `powerSaving`, `idle`): 4:17 PM Sat, 132 minutes before Mesa Arch's blue
    ///   hour (6:29 PM), so "leave in 11 min" stands for `leaveSoon`; Dead Horse Point's sunrise is long done. `leaveNow`: 4:18 PM, a
    ///   minute after its leave-by (4:17 PM).
    /// - Dead Horse Point cases (`drivingOnTime`, `offline`, `alert`; `drivingLate` and `drivingMissed` on the over-committed plan):
    ///   5:01 PM Sat, 50 minutes before its golden hour (5:51 PM). `stale`: 4:51 PM, 60 minutes before.
    /// - At Dead Horse Point with its golden hour running (5:51 to 6:28 PM): `atStopShooting` at 5:53 PM, 35 minutes left;
    ///   `atStopStayCost` at 5:58 PM; `arrivedUndo` at 5:55 PM. The next stop in all three is the Moab lodging.
    /// - `armedEarly`: 9:11 PM Sat, after the lodging, 9 h 12 min before the leave-by for Sunday's sunrise at Fisher Towers (7:36 AM).
    /// - `betweenOvernight`: 7:05 PM Sat, nine minutes after Mesa Arch's blue hour ended; the plan drives to Fisher Towers tonight (leave
    ///   after 6:56 PM) and its leave-by for Sunday's sunrise is 4:55 AM.
    /// - `nextWindowForecast`: 9:00 AM Sun, 47 minutes after Fisher Towers' sunrise window ended, 8 h 49 min before Delicate Arch's
    ///   golden hour (5:49 PM).
    /// - `finished`: 7:00 PM Sun, 35 minutes after Delicate Arch's golden hour ended and the run with it.
    public var renderNow: Date {
        switch self {
        case .idle, .leaveSoon, .betweenStops, .paused, .powerSaving: EngineDay.start(.mesaArch, .blueEvening, minutesBefore: 132)
        case .leaveNow: EngineDay.start(.mesaArch, .blueEvening, minutesBefore: 131)
        case .drivingOnTime, .drivingLate, .drivingMissed, .offline, .alert: EngineDay.start(.deadHorse, .goldenEvening, minutesBefore: 50)
        case .stale: EngineDay.start(.deadHorse, .goldenEvening, minutesBefore: 60)
        case .atStopShooting: EngineDay.end(.deadHorse, .goldenEvening, minutesBefore: 35)
        case .atStopStayCost: EngineDay.start(.deadHorse, .goldenEvening, minutesBefore: -7)
        case .arrivedUndo: EngineDay.start(.deadHorse, .goldenEvening, minutesBefore: -4)
        case .armedEarly: EngineDay.end(.mesaArch, .blueEvening, minutesBefore: -135)
        case .betweenOvernight: EngineDay.end(.mesaArch, .blueEvening, minutesBefore: -9)
        case .nextWindowForecast: EngineDay.end(.fisherTowers, .goldenMorning, minutesBefore: -47)
        case .finished: EngineDay.end(.delicateArch, .goldenEvening, minutesBefore: -35)
        }
    }

    /// 5 minutes plus 10 % of the drive, in seconds: the fixture's own copy of `LiveSchedule.safetyMargin(forDriveSeconds:)`
    /// (this module cannot see IterPlan). `GoSampleLightTests` asserts the two are equal.
    public static func safetyMargin(forDriveSeconds seconds: TimeInterval) -> TimeInterval { 300 + 0.1 * max(0, seconds) }

    /// The sample at `now`.
    public func snapshot(now: Date) -> GoSnapshot { GoSampleFactory.snapshot(self, now: now) }
}

// MARK: - The data

/// The five stops of "Canyonlands Weekend", in trip order. Coordinates are real; names are the places photographers go.
private enum Spot: Int {
    case deadHorse = 1, mesaArch, lodging, fisherTowers, delicateArch

    var id: UUID { UUID(uuidString: "5A3E0000-0000-4000-8000-00000000000\(rawValue)")! }
    var name: String {
        switch self {
        case .deadHorse: "Dead Horse Point"
        case .mesaArch: "Mesa Arch"
        case .lodging: "Moab lodging"
        case .fisherTowers: "Fisher Towers"
        case .delicateArch: "Delicate Arch"
        }
    }
    var locality: String {
        switch self {
        case .deadHorse: "Dead Horse Point State Park"
        case .mesaArch: "Canyonlands National Park"
        case .lodging: "Moab, UT"
        case .fisherTowers: "Fisher Towers, UT"
        case .delicateArch: "Arches National Park"
        }
    }
    var kind: StopKind { self == .lodging ? .lodging : .light }
    var coordinate: Coordinate {
        switch self {
        case .deadHorse: Coordinate(latitude: 38.4837, longitude: -109.7410)
        case .mesaArch: Coordinate(latitude: 38.3873, longitude: -109.8695)
        case .lodging: Coordinate(latitude: 38.5731, longitude: -109.5493)
        case .fisherTowers: Coordinate(latitude: 38.7160, longitude: -109.3084)
        case .delicateArch: Coordinate(latitude: 38.7358, longitude: -109.5209)
        }
    }
    /// Minutes from the car to the camera position.
    var walkIn: Double {
        switch self {
        case .deadHorse: 10
        case .mesaArch: 8
        case .lodging: 0
        case .fisherTowers: 15
        case .delicateArch: 35
        }
    }
}

// MARK: - The trips

/// One stop of a sample's trip, as the fixture and the engine replay in `GoSampleStatusTests` both read it.
public struct GoSampleStop: Sendable, Equatable, Identifiable {
    public let id: UUID
    /// Position in the trip, from 1.
    public let number: Int
    public let name: String
    public let locality: String
    public let coordinate: Coordinate
    public let kind: StopKind
    /// The light window the stop is shot in; nil for the lodging.
    public let session: LightWindowKind?
    /// 0 for Saturday 24 October 2026, 1 for Sunday 25.
    public let dayIndex: Int
    public let walkInMinutes: Int
    /// The planned drive into the stop from the one before it in this trip (the first from Moab), in seconds.
    public let driveSeconds: TimeInterval
}

/// The trip a sample belongs to. The Dead Horse Point and Mesa Arch windows on Saturday evening are one minute apart (golden hour at
/// Dead Horse Point ends 6:28 PM; blue hour at Mesa Arch begins 6:29 PM, 19 minutes away by road), so no trip can shoot both: a photographer
/// who wants one of them on Saturday evening takes the other at sunrise. "Canyonlands Weekend" is drawn as each of those plans, and as the
/// over-committed plan that tries both, which only the cases that exist to show trouble use.
public enum GoSamplePlan: String, Sendable, CaseIterable {
    /// Saturday: Dead Horse Point at sunrise (done by the afternoon), Mesa Arch at blue hour, the Moab lodging. Sunday: Fisher Towers at
    /// sunrise, Delicate Arch at sunset. The trip of wireframes 07, 08 and 12.
    case mesaEvening
    /// Saturday: Dead Horse Point at sunset, the Moab lodging. Sunday: Mesa Arch at sunrise, Delicate Arch at sunset.
    case deadHorseEvening
    /// Both Saturday evenings: Dead Horse Point at sunset, then Mesa Arch at blue hour. It cannot be made, which is what
    /// `drivingLate` and `drivingMissed` are about: the next-best stop the app offers when you are late for the first.
    case bothEvenings
    /// `mesaEvening` with no lodging stop and Sunday's transfer set to Evening Before: you drive to Fisher Towers after Mesa Arch and sleep near
    /// it. Only then does the engine suggest "Drive tonight" (after a night in a lodging stop it uses the morning rule), so `betweenOvernight`
    /// is on it.
    case driveTonight

    fileprivate var spots: [Spot] {
        switch self {
        case .mesaEvening, .bothEvenings: [.deadHorse, .mesaArch, .lodging, .fisherTowers, .delicateArch]
        case .deadHorseEvening: [.deadHorse, .lodging, .mesaArch, .delicateArch]
        case .driveTonight: [.deadHorse, .mesaArch, .fisherTowers, .delicateArch]
        }
    }

    /// The trip's transfer into Sunday: Morning, except where the plan drives the night before.
    public var sundayTransfer: TransferTiming { self == .driveTonight ? .eveningBefore : .morning }

    fileprivate func number(_ spot: Spot) -> Int { spots.firstIndex(of: spot)! + 1 }

    fileprivate func session(_ spot: Spot) -> LightWindowKind? {
        switch spot {
        case .lodging: nil
        case .deadHorse: self == .mesaEvening || self == .driveTonight ? .goldenMorning : .goldenEvening
        case .mesaArch: self == .deadHorseEvening ? .goldenMorning : .blueEvening
        case .fisherTowers: .goldenMorning
        case .delicateArch: .goldenEvening
        }
    }

    fileprivate func dayIndex(_ spot: Spot) -> Int {
        switch spot {
        case .deadHorse, .lodging: 0
        case .mesaArch: self == .deadHorseEvening ? 1 : 0
        case .fisherTowers, .delicateArch: 1
        }
    }

    /// The planned drive into the spot from the one before it (the first from Moab).
    fileprivate func drive(_ spot: Spot) -> TimeInterval {
        switch spot {
        case .deadHorse: 2760
        case .mesaArch: self == .deadHorseEvening ? 4200 : 1140
        case .lodging: 3300
        case .fisherTowers: self == .driveTonight ? 6600 : 1800
        case .delicateArch: self == .deadHorseEvening ? 5000 : 3000
        }
    }

    /// The stops in trip order.
    public var stops: [GoSampleStop] {
        spots.map { spot in
            GoSampleStop(id: spot.id, number: number(spot), name: spot.name, locality: spot.locality, coordinate: spot.coordinate,
                         kind: spot.kind, session: session(spot), dayIndex: dayIndex(spot), walkInMinutes: Int(spot.walkIn),
                         driveSeconds: drive(spot))
        }
    }
}

extension GoSample {
    /// The trip this case is about; nil for `idle`, which has none.
    public var plan: GoSamplePlan? {
        switch self {
        case .idle: nil
        case .leaveSoon, .leaveNow, .betweenStops, .paused, .powerSaving, .armedEarly, .nextWindowForecast, .finished: .mesaEvening
        case .betweenOvernight: .driveTonight
        case .drivingOnTime, .offline, .alert, .stale, .atStopShooting, .atStopStayCost, .arrivedUndo: .deadHorseEvening
        case .drivingLate, .drivingMissed: .bothEvenings
        }
    }
}

private let denver = "America/Denver"
private let tripID = UUID(uuidString: "5A3E0000-0000-4000-8000-0000000000A1")!
private let runID = UUID(uuidString: "5A3E0000-0000-4000-8000-0000000000B1")!
private let moab = Coordinate(latitude: 38.5742, longitude: -109.5486)
private let station = "KCNY (Canyonlands Field)"

private func band(_ score: Int?) -> GoBand? {
    guard let score else { return nil }
    switch score {
    case 88...: return .epic
    case 74..<88: return .great
    case 58..<74: return .good
    case 40..<58: return .fair
    default: return .poor
    }
}

/// The light engine's windows for each spot's place and day, cut to the minute (the instant the screens show), taken from
/// `LightEngine.windows(for:on:)` at the spots' coordinates in America/Denver. Day 0 is Sat 24 October 2026, day 1 Sun 25 October.
/// `GoSampleLightTests` compares every one with `LightEngine.sessionWindow` within 60 seconds.
private enum EngineDay {
    struct Key: Hashable {
        var spot: Spot
        var kind: LightWindowKind
    }

    /// An instant, cut down to its minute.
    static func at(_ epochSeconds: TimeInterval) -> Date { Date(timeIntervalSince1970: (epochSeconds / 60).rounded(.down) * 60) }

    static let windows: [Key: (start: Date, end: Date)] = [
        // Dead Horse Point, Sat 24 Oct: golden morning (sunrise) 07:37 to 08:13; golden evening 17:51 to 18:28.
        Key(spot: .deadHorse, kind: .goldenMorning): (at(1_792_849_034.82), at(1_792_851_233.23)),
        Key(spot: .deadHorse, kind: .goldenEvening): (at(1_792_885_911.64), at(1_792_888_108.88)),
        // Mesa Arch, Sat 24 Oct: blue evening 18:29 to 18:56 (golden evening 17:52 to 18:29, sunset 18:29). Sun 25 Oct: sunrise 07:38 to 08:15.
        Key(spot: .mesaArch, kind: .blueEvening): (at(1_792_888_147.29), at(1_792_889_767.87)),
        Key(spot: .mesaArch, kind: .goldenMorning): (at(1_792_935_519.78), at(1_792_937_720.51)),
        // Fisher Towers, Sun 25 Oct: golden morning (sunrise) 07:36 to 08:13.
        Key(spot: .fisherTowers, kind: .goldenMorning): (at(1_792_935_412.13), at(1_792_937_624.21)),
        // Delicate Arch, Sun 25 Oct: golden evening 17:49 to 18:25.
        Key(spot: .delicateArch, kind: .goldenEvening): (at(1_792_972_147.55), at(1_792_974_359.05)),
    ]

    /// The frame's sunset: Mesa Arch's on Sat 24 Oct, 18:29. A lodging with no window is "arrived at" relative to it.
    static let sunset = at(1_792_888_147.29)

    static func start(_ spot: Spot, _ kind: LightWindowKind, minutesBefore minutes: Double) -> Date {
        windows[Key(spot: spot, kind: kind)]!.start.addingTimeInterval(-minutes * 60)
    }
    static func end(_ spot: Spot, _ kind: LightWindowKind, minutesBefore minutes: Double) -> Date {
        windows[Key(spot: spot, kind: kind)]!.end.addingTimeInterval(-minutes * 60)
    }
}

/// One scene's clock. `anchor` is the moment the case is meant to be viewed (`GoSample.renderNow`): at it every window is the
/// engine's; a `now` that is later or earlier moves the whole scene with it, as every sample is relative to the `now` passed in.
private struct Frame {
    let now: Date
    let anchor: Date
    /// When Moab lodging must be reached, if it is not the late-dinner default (the frame's sunset + 140 minutes). The stay-cost cases
    /// have a 7:10 PM arrival to keep, which is what makes staying at Dead Horse Point cost something.
    let lodgingArrival: Date?
    /// The trip the case is about.
    let plan: GoSamplePlan

    init(now: Date, for sample: GoSample) {
        self.now = now
        anchor = sample.renderNow
        plan = sample.plan ?? .mesaEvening
        lodgingArrival = [GoSample.atStopStayCost, .arrivedUndo].contains(sample) ? EngineDay.sunset.addingTimeInterval(41 * 60) : nil
    }

    init(now: Date, anchor: Date, plan: GoSamplePlan) {
        self.now = now
        self.anchor = anchor
        self.plan = plan
        lodgingArrival = nil
    }

    /// The trip's stops from `spot` on, in order.
    func rest(from spot: Spot) -> [Spot] { Array(plan.spots.drop { $0 != spot }) }

    func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
    func ago(_ minutes: Double) -> Date { at(-minutes) }
    /// Minutes from `now` to the engine's instant `date`, as the scene stands at its anchor.
    private func rel(_ date: Date) -> Double { date.timeIntervalSince(anchor) / 60 }

    /// The frame's sunset in minutes from `now` (negative once past): Mesa Arch's on Sat 24 October.
    var sunset: Double { rel(EngineDay.sunset) }

    /// The stop's session window in minutes from `now`: the engine's for its place and day.
    func window(_ s: Spot) -> (kind: LightWindowKind, start: Double, end: Double)? {
        guard let kind = plan.session(s), let w = EngineDay.windows[EngineDay.Key(spot: s, kind: kind)] else { return nil }
        return (kind, rel(w.start), rel(w.end))
    }
    func arriveBy(_ s: Spot) -> Double {
        guard let w = window(s) else { return lodgingArrival.map(rel) ?? sunset + 140 }
        return w.start - 20 - s.walkIn
    }
    /// 5 minutes plus 10 % of the drive.
    func margin(_ driveSeconds: TimeInterval) -> Double { GoSample.safetyMargin(forDriveSeconds: driveSeconds) / 60 }
    func leaveBy(_ s: Spot, drive: TimeInterval? = nil) -> Double {
        let d = drive ?? plan.drive(s)
        return arriveBy(s) - d / 60 - margin(d)
    }

    func info(_ s: Spot) -> GoStopInfo {
        let w = window(s)
        return GoStopInfo(id: s.id, number: plan.number(s), name: s.name, locality: s.locality, kind: s.kind, dayIndex: plan.dayIndex(s),
                          coordinate: s.coordinate, timeZoneIdentifier: denver, windowKind: w?.kind, windowStart: w.map { at($0.start) },
                          windowEnd: w.map { at($0.end) }, setUpBy: w.map { at($0.start - 20) }, arriveBy: at(arriveBy(s)))
    }

    func base(_ phase: GoPhase, current: Spot? = nil, next: Spot?) -> GoSnapshot {
        GoSnapshot(generatedAt: now, tripID: tripID, tripName: "Canyonlands Weekend", runID: runID, phase: phase, current: current.map(info),
                   next: next.map(info), remainingCount: next.map { plan.spots.count - plan.number($0) } ?? 0)
    }

    func leave(_ s: Spot, drive: TimeInterval? = nil, _ status: GoLeaveStatus, late: TimeInterval? = nil, earliest: Double? = nil,
               suggested: Double? = nil) -> GoLeaveInfo {
        GoLeaveInfo(leaveBy: at(leaveBy(s, drive: drive)), status: status, lateBySeconds: late, earliestDeparture: earliest.map(at),
                    suggestedDeparture: suggested.map(at))
    }

    func sky(_ s: Spot, live: Int?, forecast: Int?, confidence: GoConfidence, trend: GoTrend, basis: GoSkyInfo.Basis, asOfAgo: Double?,
             notice: String? = nil, stale: Bool = false) -> GoSkyInfo {
        let w = window(s)
        return GoSkyInfo(stopID: s.id, windowKind: w?.kind, windowStart: w.map { at($0.start) }, windowEnd: w.map { at($0.end) }, liveScore: live,
                         forecastScore: forecast, band: band(live ?? forecast), confidence: confidence, trend: trend, basis: basis,
                         asOf: asOfAgo.map(ago), notice: notice, isStale: stale)
    }

    func observed(_ subject: GoWeatherInfo.Subject, agoMin: Double, temp: Double, cloud: Double, vis: Double, wind: Double, distance: Double) -> GoWeatherInfo {
        GoWeatherInfo(subject: subject, basis: .observation, tempC: temp, cloudTotal: cloud, visibilityKm: vis, precipChance: nil, windMs: wind,
                      stationName: station, stationDistanceKm: distance, asOf: ago(agoMin))
    }
    func forecastWx(_ subject: GoWeatherInfo.Subject, agoMin: Double, temp: Double, cloud: Double, vis: Double = 40, precip: Double = 0.03,
                    wind: Double) -> GoWeatherInfo {
        GoWeatherInfo(subject: subject, basis: .forecast, tempC: temp, cloudTotal: cloud, visibilityKm: vis, precipChance: precip, windMs: wind,
                      stationName: nil, stationDistanceKm: nil, asOf: ago(agoMin))
    }

    /// Six hourly entries from the next whole hour for `s`. `bases` gives the first entries' basis (the rest are forecast).
    func hours(for s: Spot, bases: [GoHourInfo.Basis], cloud: [Double], temp: Double, wind: Double = 3) -> [GoHourInfo] {
        let first = (now.timeIntervalSince1970 / 3600).rounded(.down) + 1
        let w = window(s)
        return (0..<6).map { i in
            let t = Date(timeIntervalSince1970: (first + Double(i)) * 3600)
            let c = cloud[i % cloud.count]
            let inWindow = w.map { t < at($0.end) && t.addingTimeInterval(3600) > at($0.start) } ?? false
            return GoHourInfo(time: t, basis: i < bases.count ? bases[i] : .forecast, cloudTotal: c, precipChance: (c * 0.12 * 100).rounded() / 100,
                              tempC: temp - 1.1 * Double(i), windMs: wind + 0.3 * Double(i), visibilityKm: (40 - c * 18).rounded(), isInWindow: inWindow)
        }
    }

    /// `LiveStatus` for a stop (blueprint D9), in minutes from now: you leave at the latest of now, its leave-by and when the chain frees
    /// you, and arrive a drive later. After the window ends it is missed; after set-up begins, late; from the leave-by, leave now; within
    /// 15 minutes of it, leave soon; else early. `GoSampleStatusTests` checks every use of this against `LiveSchedule`.
    func status(_ s: Spot, drive: TimeInterval? = nil, freedAt: Double? = nil) -> (status: GoLeaveStatus, arrival: Double, leaveBy: Double) {
        let d = (drive ?? plan.drive(s)) / 60
        let lb = leaveBy(s, drive: drive)
        let arrival = max(0, lb, freedAt ?? -.infinity) + d
        let w = window(s)
        let setUpBy = w.map { $0.start - 20 } ?? arriveBy(s)
        if let w, arrival > w.end { return (.missed, arrival, lb) }
        if arrival > setUpBy { return (.late, arrival, lb) }
        if lb <= 0 { return (.leaveNow, arrival, lb) }
        if lb <= 15 { return (.leaveSoon, arrival, lb) }
        return (.early, arrival, lb)
    }

    /// When the stop frees you, in minutes from now: the window's end for a light stop (or your arrival, if later); nil for an
    /// overnight lodging, which frees you whenever the next stop says.
    func departure(of s: Spot, arrival: Double) -> Double? {
        guard let w = window(s) else { return nil }
        return max(w.end, arrival)
    }

    /// The remaining schedule from `spots`; the first item carries the live numbers (`first`), later ones the chain: each is left no earlier
    /// than the previous stop frees you, so a stop that cannot follow the one before it says late or missed.
    func schedule(_ spots: [Spot], first: (leaveBy: Double?, arrival: Double?, status: GoLeaveStatus)) -> [GoScheduleItem] {
        var freedAt: Double?
        return spots.enumerated().map { i, s in
            if i == 0 {
                freedAt = first.arrival.flatMap { departure(of: s, arrival: $0) }
                return GoScheduleItem(stop: info(s), leaveBy: first.leaveBy.map(at), arrival: first.arrival.map(at), status: first.status)
            }
            let chained = status(s, freedAt: freedAt)
            freedAt = departure(of: s, arrival: chained.arrival)
            return GoScheduleItem(stop: info(s), leaveBy: at(chained.leaveBy), arrival: at(chained.arrival), status: chained.status)
        }
    }

    /// The sources behind the numbers, best tier first.
    func details(forecastAge: Double = 20, obs: Bool = false, military: Bool = false, alerts: Bool = false, drive: Bool = false,
                 obsAge: Double = 6, stale: Bool = false) -> [GoSourceInfo] {
        var out: [GoSourceInfo] = []
        out.append(GoSourceInfo(role: "Cloud, precipitation, temperature", name: "NOAA HRRR and GFS", tier: .government, producer: "NOAA NCEP",
                                asOf: ago(forecastAge + 20), distanceKm: 3, isStale: stale))
        if obs {
            out.append(GoSourceInfo(role: "Observation", name: "KCNY METAR", tier: .government, asOf: ago(obsAge), distanceKm: 24, isStale: stale))
        }
        if military {
            out.append(GoSourceInfo(role: "Regional observation", name: "KHIF (Hill AFB) METAR", tier: .military, producer: "US Air Force",
                                    asOf: ago(obsAge + 4), distanceKm: 349, isStale: stale))
        }
        if alerts {
            out.append(GoSourceInfo(role: "Alerts", name: "National Weather Service", tier: .government, producer: "NOAA National Weather Service",
                                    asOf: ago(6), isStale: stale))
        }
        if drive {
            out.append(GoSourceInfo(role: "Drive time", name: "Apple Maps", tier: .openData, producer: "Apple", asOf: ago(1.5)))
        }
        return out.enumerated().sorted { ($0.element.tier, $0.offset) < ($1.element.tier, $1.offset) }.map(\.element)
    }
}

// MARK: - The cases

private enum GoSampleFactory {
    static func snapshot(_ sample: GoSample, now: Date) -> GoSnapshot {
        switch sample {
        case .idle: .idle(at: now)
        case .armedEarly: armedEarly(now)
        case .leaveSoon: leaveSoon(now)
        case .leaveNow: leaveNow(now)
        case .drivingOnTime: drivingOnTime(now)
        case .drivingLate: drivingLate(now)
        case .drivingMissed: drivingMissed(now)
        case .atStopShooting: atStopShooting(now)
        case .atStopStayCost: atStopStayCost(now)
        case .arrivedUndo: arrivedUndo(now)
        case .betweenStops: betweenStops(now)
        case .betweenOvernight: betweenOvernight(now)
        case .paused: paused(now)
        case .finished: finished(now)
        case .offline: offline(now)
        case .stale: stale(now)
        case .alert: alert(now)
        case .powerSaving: powerSaving(now)
        case .nextWindowForecast: nextWindowForecast(now)
        }
    }

    private static let obsHours: [GoHourInfo.Basis] = [.observation, .nowcast]
    private static let nowcastHours: [GoHourInfo.Basis] = [.nowcast, .nowcast]
    private static let clearish = [0.28, 0.22, 0.25, 0.32, 0.4, 0.45]

    private static func armedEarly(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .armedEarly)
        let l = f.leaveBy(.fisherTowers)
        var s = f.base(.armed, next: .fisherTowers)
        s.leave = f.leave(.fisherTowers, .early)
        s.drive = GoDriveInfo(arrival: f.at(l + 30), driveSeconds: 1800, driveMeters: nil, source: .planned, asOf: f.ago(15))
        s.sky = f.sky(.fisherTowers, live: nil, forecast: 64, confidence: .medium, trend: .steady, basis: .nextWindowForecast, asOfAgo: 14)
        s.weather = [f.forecastWx(.here, agoMin: 14, temp: 14.5, cloud: 0.35, wind: 3.2),
                     f.forecastWx(.stop(Spot.fisherTowers.id), agoMin: 14, temp: -0.5, cloud: 0.2, wind: 1.8)]
        s.freshness = GoFreshness(locationAsOf: f.ago(2), conditionsAsOf: f.ago(14), packBuiltAt: f.ago(300), nextRefreshAt: f.at(15))
        s.sources = ["NOAA HRRR", "NWS"]
        s.hours = f.hours(for: .fisherTowers, bases: nowcastHours, cloud: clearish, temp: 14)
        s.sourceDetails = f.details(forecastAge: 14)
        s.schedule = f.schedule(f.rest(from: .fisherTowers), first: (l, l + 30, .early))
        s.here = moab
        return s
    }

    private static func leaveSoon(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .leaveSoon)
        let l = f.leaveBy(.mesaArch, drive: 4800)
        var s = f.base(.armed, next: .mesaArch)
        s.leave = f.leave(.mesaArch, drive: 4800, .leaveSoon)
        s.drive = GoDriveInfo(arrival: f.at(l + 80), driveSeconds: 4800, driveMeters: 82_000, source: .live, asOf: f.ago(1.5))
        s.sky = f.sky(.mesaArch, live: 64, forecast: 60, confidence: .medium, trend: .steady, basis: .blended, asOfAgo: 4)
        s.weather = [f.observed(.here, agoMin: 6, temp: 9.8, cloud: 0.3, vis: 16, wind: 2.6, distance: 3),
                     f.forecastWx(.stop(Spot.mesaArch.id), agoMin: 4, temp: 7.8, cloud: 0.3, wind: 4.4)]
        s.freshness = GoFreshness(locationAsOf: f.ago(1), etaAsOf: f.ago(1.5), conditionsAsOf: f.ago(4), packBuiltAt: f.ago(190), nextRefreshAt: f.at(3))
        s.sources = ["Apple Maps", "NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .mesaArch, bases: obsHours, cloud: clearish, temp: 9.5)
        s.sourceDetails = f.details(forecastAge: 4, obs: true, drive: true)
        s.schedule = f.schedule(f.rest(from: .mesaArch), first: (l, l + 80, .leaveSoon))
        s.here = moab
        return s
    }

    private static func leaveNow(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .leaveNow)
        let l = f.leaveBy(.mesaArch, drive: 5400)
        var s = f.base(.armed, next: .mesaArch)
        s.leave = f.leave(.mesaArch, drive: 5400, .leaveNow)
        s.drive = GoDriveInfo(arrival: f.at(90), driveSeconds: 5400, driveMeters: 91_000, source: .live, asOf: f.ago(0.5))
        s.sky = f.sky(.mesaArch, live: 66, forecast: 61, confidence: .medium, trend: .rising, basis: .blended, asOfAgo: 3)
        s.weather = [f.observed(.here, agoMin: 5, temp: 9.4, cloud: 0.28, vis: 16, wind: 2.4, distance: 3),
                     f.forecastWx(.stop(Spot.mesaArch.id), agoMin: 3, temp: 7.5, cloud: 0.27, wind: 4.2)]
        s.freshness = GoFreshness(locationAsOf: f.ago(0.5), etaAsOf: f.ago(0.5), conditionsAsOf: f.ago(3), packBuiltAt: f.ago(200), nextRefreshAt: f.at(3))
        s.sources = ["Apple Maps", "NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .mesaArch, bases: obsHours, cloud: clearish, temp: 9.2)
        s.sourceDetails = f.details(forecastAge: 3, obs: true, drive: true)
        s.schedule = f.schedule(f.rest(from: .mesaArch), first: (l, 90, .leaveNow))
        s.here = Spot.delicateArch.coordinate
        return s
    }

    private static func drivingOnTime(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .drivingOnTime)
        var s = f.base(.driving, next: .deadHorse)
        s.leave = f.leave(.deadHorse, drive: 1260, .leaveNow)
        s.drive = GoDriveInfo(arrival: f.at(21), driveSeconds: 1260, driveMeters: 29_400, source: .live, asOf: f.ago(0.5))
        s.sky = f.sky(.deadHorse, live: 71, forecast: 66, confidence: .high, trend: .rising, basis: .blended, asOfAgo: 2)
        s.weather = [f.observed(.here, agoMin: 4, temp: 8.2, cloud: 0.25, vis: 20, wind: 3.4, distance: 22),
                     f.forecastWx(.stop(Spot.deadHorse.id), agoMin: 2, temp: 7.2, cloud: 0.22, wind: 4.6)]
        s.freshness = GoFreshness(locationAsOf: f.ago(0.3), etaAsOf: f.ago(0.5), conditionsAsOf: f.ago(2), packBuiltAt: f.ago(215), nextRefreshAt: f.at(3))
        s.sources = ["Apple Maps", "NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .deadHorse, bases: obsHours, cloud: [0.25, 0.2, 0.22, 0.3, 0.4, 0.5], temp: 8)
        s.sourceDetails = f.details(forecastAge: 2, obs: true, military: true, drive: true, obsAge: 4)
        s.schedule = f.schedule(f.plan.spots, first: (f.leaveBy(.deadHorse, drive: 1260), 21, .leaveNow))
        s.here = Coordinate(latitude: 38.6381, longitude: -109.7242)
        return s
    }

    private static func drivingLate(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .drivingLate)
        var s = f.base(.driving, next: .deadHorse)
        s.leave = f.leave(.deadHorse, drive: 2700, .late, late: 900)
        s.drive = GoDriveInfo(arrival: f.at(45), driveSeconds: 2700, driveMeters: 57_000, source: .live, asOf: f.ago(1))
        // Mesa Arch's blue hour, the engine's: you would reach it 8 minutes before set-up begins.
        let mesa = f.window(.mesaArch)!
        s.alternative = GoAlternativeInfo(stopID: Spot.mesaArch.id, name: "Mesa Arch", windowKind: .blueEvening, windowStart: f.at(mesa.start),
                                          projectedArrival: f.at(mesa.start - 28), makesSetUp: true)
        s.sky = f.sky(.deadHorse, live: 55, forecast: 61, confidence: .medium, trend: .falling, basis: .blended, asOfAgo: 3)
        s.weather = [f.observed(.here, agoMin: 5, temp: 9.0, cloud: 0.5, vis: 18, wind: 3.8, distance: 6),
                     f.forecastWx(.stop(Spot.deadHorse.id), agoMin: 3, temp: 7.4, cloud: 0.55, wind: 5.0)]
        s.freshness = GoFreshness(locationAsOf: f.ago(0.5), etaAsOf: f.ago(1), conditionsAsOf: f.ago(3), packBuiltAt: f.ago(240), nextRefreshAt: f.at(3))
        s.sources = ["Apple Maps", "NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .deadHorse, bases: obsHours, cloud: [0.5, 0.55, 0.6, 0.62, 0.55, 0.5], temp: 8.8)
        s.sourceDetails = f.details(forecastAge: 3, obs: true, drive: true)
        s.schedule = f.schedule(f.plan.spots, first: (f.leaveBy(.deadHorse, drive: 2700), 45, .late))
        s.here = Coordinate(latitude: 38.6008, longitude: -109.6102)
        return s
    }

    private static func drivingMissed(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .drivingMissed)
        var s = f.base(.driving, next: .deadHorse)
        s.leave = f.leave(.deadHorse, drive: 7200, .missed, late: 5400)
        s.drive = GoDriveInfo(arrival: f.at(120), driveSeconds: 7200, driveMeters: 151_000, source: .live, asOf: f.ago(1))
        // Mesa Arch's blue hour, the engine's: you would reach it 12 minutes after it begins, too late to be set up.
        let mesa = f.window(.mesaArch)!
        s.alternative = GoAlternativeInfo(stopID: Spot.mesaArch.id, name: "Mesa Arch", windowKind: .blueEvening, windowStart: f.at(mesa.start),
                                          projectedArrival: f.at(mesa.start + 12), makesSetUp: false)
        s.sky = f.sky(.deadHorse, live: 71, forecast: 66, confidence: .high, trend: .steady, basis: .blended, asOfAgo: 2)
        s.weather = [f.observed(.here, agoMin: 4, temp: 8.6, cloud: 0.2, vis: 24, wind: 2.8, distance: 4),
                     f.forecastWx(.stop(Spot.deadHorse.id), agoMin: 2, temp: 6.9, cloud: 0.18, wind: 4.0)]
        s.freshness = GoFreshness(locationAsOf: f.ago(0.5), etaAsOf: f.ago(1), conditionsAsOf: f.ago(2), packBuiltAt: f.ago(250), nextRefreshAt: f.at(3))
        s.sources = ["Apple Maps", "NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .deadHorse, bases: obsHours, cloud: [0.2, 0.18, 0.2, 0.25, 0.3, 0.3], temp: 8.4)
        s.sourceDetails = f.details(forecastAge: 2, obs: true, drive: true, obsAge: 4)
        s.schedule = f.schedule(f.plan.spots, first: (f.leaveBy(.deadHorse, drive: 7200), 120, .missed))
        s.here = Coordinate(latitude: 38.9950, longitude: -110.1590)
        return s
    }

    private static func atStopShooting(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .atStopShooting)
        let l = f.leaveBy(.lodging)
        var s = f.base(.atStop, current: .deadHorse, next: .lodging)
        let dhEnd = f.window(.deadHorse)!.end          // golden hour ends at sunset there: 35 minutes from now
        s.leave = f.leave(.lodging, .early, earliest: dhEnd)
        s.drive = GoDriveInfo(arrival: f.at(l + 55), driveSeconds: 3300, driveMeters: nil, source: .planned, asOf: f.ago(42))
        s.stay = GoStayInfo(plannedDeparture: f.at(dhEnd), latestDeparture: f.at(l), cutsShortBySeconds: nil, nextStopName: "Moab lodging",
                            nextWindowKind: nil)
        s.sky = f.sky(.deadHorse, live: 68, forecast: 61, confidence: .high, trend: .rising, basis: .blended, asOfAgo: 3)
        s.weather = [f.observed(.here, agoMin: 7, temp: 6.4, cloud: 0.22, vis: 40, wind: 3.0, distance: 38),
                     f.forecastWx(.stop(Spot.deadHorse.id), agoMin: 3, temp: 6.8, cloud: 0.24, wind: 3.6)]
        s.freshness = GoFreshness(locationAsOf: f.ago(0.5), etaAsOf: f.ago(42), conditionsAsOf: f.ago(3), packBuiltAt: f.ago(260), nextRefreshAt: f.at(6))
        s.sources = ["NOAA HRRR", "KCNY METAR", "KHIF (Hill AFB) METAR"]
        s.hours = f.hours(for: .deadHorse, bases: obsHours, cloud: [0.24, 0.2, 0.22, 0.28, 0.35, 0.4], temp: 6.5)
        s.sourceDetails = f.details(forecastAge: 3, obs: true, military: true, obsAge: 7)
        s.schedule = f.schedule(f.rest(from: .lodging), first: (l, l + 55, .early))
        s.here = Coordinate(latitude: 38.4838, longitude: -109.7412)
        return s
    }

    private static func atStopStayCost(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .atStopStayCost)
        let l = f.leaveBy(.lodging)                    // 7:10 PM check-in less 55 min of driving and the margin: 6:04 PM
        let dhEnd = f.window(.deadHorse)!.end          // golden hour runs to 6:28 PM, after that leave-by: staying costs the check-in
        var s = f.base(.atStop, current: .deadHorse, next: .lodging)
        s.leave = f.leave(.lodging, .leaveSoon)
        s.drive = GoDriveInfo(arrival: f.at(l + 55), driveSeconds: 3300, driveMeters: nil, source: .planned, asOf: f.ago(25))
        s.stay = GoStayInfo(plannedDeparture: f.at(dhEnd), latestDeparture: f.at(l), cutsShortBySeconds: (dhEnd - l) * 60, nextStopName: "Moab lodging",
                            nextWindowKind: nil)
        s.sky = f.sky(.deadHorse, live: 72, forecast: 66, confidence: .high, trend: .steady, basis: .blended, asOfAgo: 2)
        s.weather = [f.observed(.here, agoMin: 5, temp: 6.0, cloud: 0.2, vis: 40, wind: 2.8, distance: 38),
                     f.forecastWx(.stop(Spot.deadHorse.id), agoMin: 2, temp: 6.4, cloud: 0.2, wind: 3.4)]
        s.freshness = GoFreshness(locationAsOf: f.ago(0.5), etaAsOf: f.ago(25), conditionsAsOf: f.ago(2), packBuiltAt: f.ago(270), nextRefreshAt: f.at(6))
        s.sources = ["NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .deadHorse, bases: obsHours, cloud: [0.2, 0.18, 0.2, 0.26, 0.3, 0.35], temp: 6.2)
        s.sourceDetails = f.details(forecastAge: 2, obs: true, obsAge: 5)
        s.schedule = f.schedule(f.rest(from: .lodging), first: (l, l + 55, .leaveSoon))
        s.here = Coordinate(latitude: 38.4838, longitude: -109.7412)
        return s
    }

    private static func arrivedUndo(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .arrivedUndo)
        let l = f.leaveBy(.lodging)                    // as `atStopStayCost`: leave by 6:04 PM for the 7:10 PM check-in
        let dhEnd = f.window(.deadHorse)!.end
        var s = f.base(.atStop, current: .deadHorse, next: .lodging)
        s.leave = f.leave(.lodging, .leaveSoon)
        s.drive = GoDriveInfo(arrival: f.at(l + 55), driveSeconds: 3300, driveMeters: nil, source: .planned, asOf: f.ago(1))
        s.stay = GoStayInfo(plannedDeparture: f.at(dhEnd), latestDeparture: f.at(l), cutsShortBySeconds: (dhEnd - l) * 60, nextStopName: "Moab lodging",
                            nextWindowKind: nil)
        s.sky = f.sky(.deadHorse, live: 63, forecast: 60, confidence: .medium, trend: .steady, basis: .blended, asOfAgo: 2)
        s.weather = [f.observed(.here, agoMin: 4, temp: 7.1, cloud: 0.3, vis: 35, wind: 3.2, distance: 38),
                     f.forecastWx(.stop(Spot.deadHorse.id), agoMin: 2, temp: 7.4, cloud: 0.3, wind: 3.8)]
        s.freshness = GoFreshness(locationAsOf: f.ago(0.3), etaAsOf: f.ago(1), conditionsAsOf: f.ago(2), packBuiltAt: f.ago(255), nextRefreshAt: f.at(5))
        s.undo = GoUndoInfo(toPhase: .atStop, stopID: Spot.deadHorse.id, stopName: "Dead Horse Point", expiresAt: f.at(80.0 / 60))
        s.sources = ["NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .deadHorse, bases: obsHours, cloud: [0.3, 0.28, 0.3, 0.34, 0.4, 0.45], temp: 7)
        s.sourceDetails = f.details(forecastAge: 2, obs: true, obsAge: 4)
        s.schedule = f.schedule(f.rest(from: .lodging), first: (l, l + 55, .leaveSoon))
        s.here = Coordinate(latitude: 38.4837, longitude: -109.7411)
        return s
    }

    private static func betweenStops(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .betweenStops)
        let l = f.leaveBy(.mesaArch, drive: 4200)
        var s = f.base(.betweenStops, next: .mesaArch)
        s.leave = f.leave(.mesaArch, drive: 4200, .early)
        s.drive = GoDriveInfo(arrival: f.at(l + 70), driveSeconds: 4200, driveMeters: 74_000, source: .live, asOf: f.ago(2))
        s.sky = f.sky(.mesaArch, live: 67, forecast: 60, confidence: .medium, trend: .rising, basis: .blended, asOfAgo: 3)
        s.weather = [f.observed(.here, agoMin: 8, temp: 6.9, cloud: 0.25, vis: 40, wind: 3.0, distance: 38),
                     f.forecastWx(.stop(Spot.mesaArch.id), agoMin: 3, temp: 6.6, cloud: 0.27, wind: 3.5)]
        s.freshness = GoFreshness(locationAsOf: f.ago(0.5), etaAsOf: f.ago(2), conditionsAsOf: f.ago(3), packBuiltAt: f.ago(262), nextRefreshAt: f.at(5))
        s.sources = ["Apple Maps", "NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .mesaArch, bases: obsHours, cloud: [0.27, 0.25, 0.3, 0.35, 0.4, 0.4], temp: 6.8)
        s.sourceDetails = f.details(forecastAge: 3, obs: true, drive: true, obsAge: 8)
        s.schedule = f.schedule(f.rest(from: .mesaArch), first: (l, l + 70, .early))
        s.here = Spot.lodging.coordinate
        return s
    }

    private static func betweenOvernight(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .betweenOvernight)
        let l = f.leaveBy(.fisherTowers)
        var s = f.base(.betweenStops, next: .fisherTowers)
        // The plan drives tonight, after Mesa Arch frees you (its window ends 6:56 PM): the engine's `eveningSuggestedDeparture`.
        s.leave = f.leave(.fisherTowers, .early, suggested: f.window(.mesaArch)!.end)
        s.drive = GoDriveInfo(arrival: f.at(l + 110), driveSeconds: 6600, driveMeters: nil, source: .planned, asOf: f.ago(10))
        s.sky = f.sky(.fisherTowers, live: nil, forecast: 67, confidence: .medium, trend: .steady, basis: .nextWindowForecast, asOfAgo: 20)
        s.weather = [f.forecastWx(.here, agoMin: 20, temp: 14.0, cloud: 0.1, wind: 1.6),
                     f.forecastWx(.stop(Spot.fisherTowers.id), agoMin: 20, temp: -1.5, cloud: 0.2, wind: 1.9)]
        s.freshness = GoFreshness(locationAsOf: f.ago(4), etaAsOf: f.ago(10), conditionsAsOf: f.ago(20), packBuiltAt: f.ago(420), nextRefreshAt: f.at(40))
        s.sources = ["NOAA HRRR", "NWS"]
        s.hours = f.hours(for: .fisherTowers, bases: nowcastHours, cloud: [0.1, 0.12, 0.15, 0.2, 0.2, 0.18], temp: 2, wind: 1.6)
        s.sourceDetails = f.details(forecastAge: 20)
        s.schedule = f.schedule(f.rest(from: .fisherTowers), first: (l, l + 110, .early))
        s.here = Spot.mesaArch.coordinate
        return s
    }

    private static func paused(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .paused)
        let l = f.leaveBy(.mesaArch, drive: 4200)
        var s = f.base(.paused, next: .mesaArch)
        s.leave = f.leave(.mesaArch, drive: 4200, .early)
        s.drive = GoDriveInfo(arrival: f.at(l + 70), driveSeconds: 4200, driveMeters: nil, source: .planned, asOf: f.ago(20))
        s.sky = f.sky(.mesaArch, live: 63, forecast: 60, confidence: .medium, trend: .steady, basis: .blended, asOfAgo: 18)
        s.weather = [f.observed(.here, agoMin: 18, temp: 10.8, cloud: 0.3, vis: 16, wind: 2.2, distance: 3),
                     f.forecastWx(.stop(Spot.mesaArch.id), agoMin: 18, temp: 8.9, cloud: 0.3, wind: 4.0)]
        s.freshness = GoFreshness(locationAsOf: f.ago(9), etaAsOf: f.ago(20), conditionsAsOf: f.ago(18), packBuiltAt: f.ago(320))
        s.sources = ["NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .mesaArch, bases: obsHours, cloud: clearish, temp: 10.5)
        s.sourceDetails = f.details(forecastAge: 18, obs: true, obsAge: 18)
        s.schedule = f.schedule(f.rest(from: .mesaArch), first: (l, l + 70, .early))
        s.here = moab
        return s
    }

    private static func finished(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .finished)
        var s = f.base(.finished, next: nil)
        func stop(_ sp: Spot, _ outcome: GoTripSummary.Outcome, _ arrived: Double?, _ left: Double?, _ score: Int?) -> GoTripSummary.Stop {
            GoTripSummary.Stop(id: sp.id, number: sp.rawValue, name: sp.name, windowKind: f.window(sp)?.kind, outcome: outcome,
                               arrivedAt: arrived.map(f.at), leftAt: left.map(f.at), score: score, timeZoneIdentifier: denver)
        }
        // Every time is in its stop's window, in the order of the trip: the run ended at 6:30 PM Sunday, after Delicate Arch's golden hour
        // (5:49 to 6:25 PM) had gone by, which is why it was missed; Fisher Towers' sunrise was slept through.
        let dh = f.window(.deadHorse)!, mesa = f.window(.mesaArch)!, fisher = f.window(.fisherTowers)!
        s.summary = GoTripSummary(startedAt: f.at(dh.start - 52), endedAt: f.at(-30), stops: [
            stop(.deadHorse, .shot, dh.start - 30, dh.end + 1, 78),             // there 7:07 AM, left 8:14 AM
            stop(.mesaArch, .shot, mesa.start - 28, mesa.end + 2, 61),          // there 6:01 PM, left 6:58 PM
            stop(.lodging, .shot, mesa.end + 72, fisher.start + 120, nil),      // 8:08 PM Saturday to 9:36 AM Sunday
            stop(.fisherTowers, .skipped, nil, nil, nil), stop(.delicateArch, .missed, nil, nil, nil)], drivenMeters: 214_000)
        s.freshness = GoFreshness(locationAsOf: f.ago(30), conditionsAsOf: f.ago(150), packBuiltAt: f.ago(1800))
        s.here = moab
        return s
    }

    private static func offline(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .offline)
        var s = f.base(.driving, next: .deadHorse)
        s.leave = f.leave(.deadHorse, drive: 1700, .leaveNow)
        s.drive = GoDriveInfo(arrival: f.at(28.3), driveSeconds: 1700, driveMeters: nil, source: .offlineEstimate, asOf: now)
        s.sky = f.sky(.deadHorse, live: nil, forecast: 60, confidence: .low, trend: .unknown, basis: .forecastOnly, asOfAgo: 52,
                      notice: "No live data", stale: true)
        s.weather = [f.observed(.here, agoMin: 52, temp: 8.8, cloud: 0.3, vis: 16, wind: 2.5, distance: 3),
                     f.forecastWx(.stop(Spot.deadHorse.id), agoMin: 52, temp: 7.0, cloud: 0.3, wind: 4.0)]
        s.freshness = GoFreshness(locationAsOf: f.ago(2), etaAsOf: f.ago(26), conditionsAsOf: f.ago(52), packBuiltAt: f.ago(230), isOffline: true,
                                  etaIsStale: true, conditionsAreStale: true, nextRefreshAt: f.at(5))
        s.sources = ["Offline estimate", "NOAA HRRR"]
        s.hours = f.hours(for: .deadHorse, bases: [], cloud: clearish, temp: 8.5)
        s.sourceDetails = f.details(forecastAge: 52, stale: true)
        s.schedule = f.schedule(f.plan.spots, first: (f.leaveBy(.deadHorse, drive: 1700), 28.3, .leaveNow))
        s.here = Coordinate(latitude: 38.6254, longitude: -109.6932)
        return s
    }

    private static func stale(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .stale)
        let l = f.leaveBy(.deadHorse)
        var s = f.base(.betweenStops, next: .deadHorse)
        s.generatedAt = f.ago(180)
        s.leave = f.leave(.deadHorse, .early)
        s.drive = GoDriveInfo(arrival: f.at(l + 46), driveSeconds: 2760, driveMeters: nil, source: .planned, asOf: f.ago(185))
        s.sky = f.sky(.deadHorse, live: 66, forecast: 62, confidence: .medium, trend: .steady, basis: .blended, asOfAgo: 182, stale: true)
        s.weather = [f.observed(.here, agoMin: 182, temp: 11.0, cloud: 0.28, vis: 16, wind: 2.3, distance: 3),
                     f.forecastWx(.stop(Spot.deadHorse.id), agoMin: 182, temp: 9.0, cloud: 0.3, wind: 4.0)]
        s.freshness = GoFreshness(locationAsOf: f.ago(181), etaAsOf: f.ago(185), conditionsAsOf: f.ago(182), packBuiltAt: f.ago(500), etaIsStale: true,
                                  conditionsAreStale: true, nextRefreshAt: f.ago(165))
        s.sources = ["NOAA HRRR", "KCNY METAR"]
        s.hours = Frame(now: f.ago(180), anchor: f.anchor.addingTimeInterval(-180 * 60), plan: f.plan).hours(for: .deadHorse, bases: obsHours, cloud: clearish, temp: 15)
        s.sourceDetails = f.details(forecastAge: 182, obs: true, obsAge: 182, stale: true)
        s.schedule = f.schedule(f.plan.spots, first: (l, l + 46, .early))
        s.here = moab
        return s
    }

    private static func alert(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .alert)
        var s = f.base(.driving, next: .deadHorse)
        s.leave = f.leave(.deadHorse, drive: 1500, .leaveNow)
        s.drive = GoDriveInfo(arrival: f.at(25), driveSeconds: 1500, driveMeters: 33_000, source: .live, asOf: f.ago(1))
        s.sky = f.sky(.deadHorse, live: 47, forecast: 63, confidence: .medium, trend: .falling, basis: .blended, asOfAgo: 2,
                      notice: "Wind and blowing dust lower the score")
        s.weather = [f.observed(.here, agoMin: 4, temp: 11.5, cloud: 0.45, vis: 9, wind: 9.8, distance: 6),
                     f.forecastWx(.stop(Spot.deadHorse.id), agoMin: 2, temp: 9.4, cloud: 0.5, vis: 12, precip: 0.05, wind: 12.5)]
        s.alerts = [GoAlertInfo(id: "urn:oid:2.49.0.1.840.0.sample.wind", event: "Wind Advisory",
                                headline: "Wind Advisory in effect until 6:00 PM MST for Grand and San Juan counties", severity: "Moderate", ends: f.at(210)),
                    GoAlertInfo(id: "urn:oid:2.49.0.1.840.0.sample.redflag", event: "Red Flag Warning",
                                headline: "Red Flag Warning for the Canyonlands region: low humidity and strong winds", severity: "Severe", ends: f.at(300))]
        s.freshness = GoFreshness(locationAsOf: f.ago(0.5), etaAsOf: f.ago(1), conditionsAsOf: f.ago(2), packBuiltAt: f.ago(245), nextRefreshAt: f.at(3))
        s.sources = ["Apple Maps", "NOAA HRRR", "KCNY METAR", "NWS"]
        s.hours = f.hours(for: .deadHorse, bases: obsHours, cloud: [0.45, 0.5, 0.55, 0.5, 0.45, 0.4], temp: 10.5, wind: 10)
        s.sourceDetails = f.details(forecastAge: 2, obs: true, alerts: true, drive: true, obsAge: 4)
        s.schedule = f.schedule(f.plan.spots, first: (f.leaveBy(.deadHorse, drive: 1500), 25, .leaveNow))
        s.here = Coordinate(latitude: 38.6102, longitude: -109.6204)
        return s
    }

    private static func powerSaving(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .powerSaving)
        var s = f.base(.driving, next: .mesaArch)
        s.leave = f.leave(.mesaArch, drive: 2400, .early)
        s.drive = GoDriveInfo(arrival: f.at(40), driveSeconds: 2400, driveMeters: 52_000, source: .live, asOf: f.ago(6))
        s.sky = f.sky(.mesaArch, live: 61, forecast: 62, confidence: .medium, trend: .steady, basis: .blended, asOfAgo: 9)
        s.weather = [f.observed(.here, agoMin: 11, temp: 9.3, cloud: 0.35, vis: 20, wind: 3.1, distance: 12),
                     f.forecastWx(.stop(Spot.mesaArch.id), agoMin: 9, temp: 7.6, cloud: 0.35, wind: 4.4)]
        s.freshness = GoFreshness(locationAsOf: f.ago(2), etaAsOf: f.ago(6), conditionsAsOf: f.ago(9), packBuiltAt: f.ago(240), isPowerSaving: true,
                                  nextRefreshAt: f.at(9))
        s.sources = ["Apple Maps", "NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .mesaArch, bases: obsHours, cloud: [0.35, 0.33, 0.35, 0.4, 0.45, 0.5], temp: 9)
        s.sourceDetails = f.details(forecastAge: 9, obs: true, drive: true, obsAge: 11)
        s.schedule = f.schedule(f.rest(from: .mesaArch), first: (f.leaveBy(.mesaArch, drive: 2400), 40, .early))
        s.here = Coordinate(latitude: 38.5911, longitude: -109.6012)
        return s
    }

    private static func nextWindowForecast(_ now: Date) -> GoSnapshot {
        let f = Frame(now: now, for: .nextWindowForecast)
        let l = f.leaveBy(.delicateArch)
        var s = f.base(.betweenStops, next: .delicateArch)
        s.leave = f.leave(.delicateArch, .early)
        s.drive = GoDriveInfo(arrival: f.at(l + 50), driveSeconds: 3000, driveMeters: nil, source: .planned, asOf: f.ago(30))
        s.sky = f.sky(.delicateArch, live: nil, forecast: 71, confidence: .medium, trend: .rising, basis: .nextWindowForecast, asOfAgo: 25)
        s.weather = [f.observed(.here, agoMin: 25, temp: 15.0, cloud: 0.15, vis: 40, wind: 2.0, distance: 24),
                     f.forecastWx(.stop(Spot.delicateArch.id), agoMin: 25, temp: 8.2, cloud: 0.2, wind: 2.8)]
        s.freshness = GoFreshness(locationAsOf: f.ago(6), etaAsOf: f.ago(30), conditionsAsOf: f.ago(25), packBuiltAt: f.ago(900), nextRefreshAt: f.at(30))
        s.sources = ["NOAA HRRR", "KCNY METAR"]
        s.hours = f.hours(for: .delicateArch, bases: obsHours, cloud: [0.15, 0.18, 0.2, 0.22, 0.25, 0.3], temp: 15)
        s.sourceDetails = f.details(forecastAge: 25, obs: true, obsAge: 25)
        s.schedule = f.schedule(f.rest(from: .delicateArch), first: (l, l + 50, .early))
        s.here = Coordinate(latitude: 38.7143, longitude: -109.3116)
        return s
    }
}
