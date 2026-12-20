import Foundation
import IterModel
import IterSources
import IterSky
import IterAstro
import IterConditions

// The values the Conditions screen draws. All `Equatable`; none is a number standing in for missing data.

/// What the screen can honestly say about the data it has.
public enum ConditionsStatus: Equatable, Sendable {
    /// Nothing yet. No score, no placeholder number.
    case loading
    /// The day is over; no forecast is fetched for it.
    case pastDay
    /// The first usable answer (one fast MET Norway request); better sources are still on their way.
    case quick
    /// Every forecast source has answered for the near term; long range or other parts are still coming.
    case nearTerm
    /// Nothing is loading any more.
    case complete
    /// The forecast is older than its time to live. Shown with its age, never as fresh.
    case stale(age: TimeInterval)
    /// No network: the last good forecast, with when it was fetched.
    case offline(lastGood: Date?, age: TimeInterval?)
    /// No forecast source covers this place.
    case outOfCoverage
    /// No forecast could be had, with the reasons the data layer gave.
    case unavailable([NoDataReason])

    /// True while more data is expected (quick or near-term tiers).
    public var isImproving: Bool { self == .quick || self == .nearTerm }
}

/// The one score on the header chip: the place's intent window, or the best window left on the day.
public struct HeadlineScore: Equatable, Sendable {
    public var kind: LightWindowKind
    public var value: Int
    public var band: LightBand
    public var confidence: Confidence
    /// 0...1, for fading.
    public var confidenceValue: Double
    public var range: ClosedRange<Int>
    public var tier: ForecastTier
    public var isStale: Bool
}

/// One window of the selected day with everything the "why" sheet needs.
public struct WindowDetail: Equatable, Identifiable, Sendable {
    public var kind: LightWindowKind
    public var id: LightWindowKind { kind }
    public var span: TimeSpan
    /// After the terrain skyline, when it changes the window.
    public var effectiveSpan: TimeSpan?
    public var score: Int?
    public var band: LightBand?
    public var confidence: Confidence?
    public var confidenceValue: Double?
    public var range: ClosedRange<Int>?
    public var causes: [ConfidenceCause]
    /// Per-factor reasons, strongest effect first (the "why" bars).
    public var contributors: [LightContributor]
    public var notes: [SkyNote]
    public var flags: [SkyFlag]
    /// Why there is no score (the window is over, beyond the forecast, no forecast); nil when scored.
    public var unavailable: SkyUnavailable?
    public var isStale: Bool
    public var source: SourceID?
    /// Seconds the terrain cuts off (evening) or delays (morning); nil when the skyline changes nothing.
    public var terrainLostSeconds: TimeInterval?

    /// The window end a photographer should plan to: the skyline's, when it cuts the window short.
    public var effectiveEnd: Date { (effectiveSpan ?? span).end }
}

public struct SunSample: Equatable, Sendable {
    public var time: Date
    /// Degrees above the horizon (negative below).
    public var altitude: Double
}

public struct CloudHour: Equatable, Sendable {
    public var time: Date
    public var low: Double?
    public var mid: Double?
    public var high: Double?
    public var total: Double?
}

public struct WindowSpan: Equatable, Identifiable, Sendable {
    public var kind: LightWindowKind
    public var id: LightWindowKind { kind }
    public var span: TimeSpan
    public var effectiveSpan: TimeSpan?
    public var score: Int?
}

/// Sun altitude over the day, cloud layers by hour and the window spans, for the light timeline.
public struct LightTimeline: Equatable, Sendable {
    public var dayStart: Date
    public var dayEnd: Date
    public var sun: [SunSample]
    /// Empty until a forecast arrives; never zero-filled.
    public var clouds: [CloudHour]
    public var windows: [WindowSpan]
    public var sunrise: Date?
    public var sunset: Date?
}

/// A day in the outlook with the day's best window.
public struct OutlookRow: Equatable, Identifiable, Sendable {
    public enum Load: Equatable, Sendable { case loading, ready, unavailable }
    public var day: LocalDay
    public var id: String { day.iso }
    public var isToday: Bool
    public var isSelected: Bool
    public var load: Load
    public var bestKind: LightWindowKind?
    public var score: Int?
    public var band: LightBand?
    public var confidence: Confidence?
    public var confidenceValue: Double?
    /// 0.35...1: low confidence fades the row; no score is 0.35.
    public var opacity: Double
    /// The tier of the report the row was read from; nil while none is held.
    public var tier: ForecastTier? = nil
    /// The score is from a report that is not `.complete` yet, so it may still change.
    public var isProvisional: Bool { load == .ready && tier != .complete }
}

/// The best window over the coming days.
public struct WhenToGo: Equatable, Sendable {
    public var day: LocalDay
    public var kind: LightWindowKind
    public var score: Int
    public var band: LightBand
    public var confidence: Confidence
    /// True while the answer may still change: some days of the outlook have not answered yet or are provisional (`OutlookRow`).
    public var isProvisional: Bool
}

public struct HourRow: Equatable, Identifiable, Sendable {
    public var time: Date
    public var id: Date { time }
    public var tempC: Double?
    public var cloudTotal: Double?
    public var cloudLow: Double?
    public var cloudMid: Double?
    public var cloudHigh: Double?
    public var precipChance: Double?
    public var precipMm: Double?
    public var windMs: Double?
    public var gustMs: Double?
    public var windDirDeg: Double?
    public var rhPercent: Double?
    public var visibilityKm: Double?
    public var smokeUgm3: Double?
}

/// The nearest report from an airfield or station.
public struct StationObservation: Equatable, Sendable {
    public var stationID: String?
    public var stationName: String?
    public var distanceKm: Double?
    public var observedAt: Date
    public var ageSeconds: TimeInterval
    public var isMilitary: Bool
    /// "Military-origin (US Air Force) via NOAA Aviation Weather Center" when the data says so; "Government (NOAA)" etc.
    public var originLabel: String
    public var flightCategory: String?
    public var weather: [String]
    public var conditions: HourlyConditions
    public var rawMETAR: String?
    /// True when the age is older than 90 minutes (the Live Sky Index gives it no weight past that).
    public var isOld: Bool
}

public struct AlertRow: Equatable, Identifiable, Sendable {
    public var id: String
    public var event: String
    public var headline: String?
    public var severity: WeatherAlert.Severity
    public var onset: Date?
    public var ends: Date?
    public var sender: String?
    public var url: URL?
}

public struct SmokeInfo: Equatable, Sendable {
    /// The HMS analysis density at the place, when it answered.
    public var density: SmokeAnalysis.Density?
    public var nearSurfaceMaxUgm3: Double?
    public var nearSurfaceSource: SourceID?
    public var opticalDepthMax: Double?
    /// Why a part is missing, in plain words.
    public var notes: [String]
    public var isEmpty: Bool { density == nil && nearSurfaceMaxUgm3 == nil && opticalDepthMax == nil }
}

public struct AuroraInfo: Equatable, Sendable {
    public var probabilityPercent: Double?
    public var peakKp: Double?
    public var kp: [AuroraOutlook.KpStep]
    public var isStale: Bool
    public var sourceLabel: String?
}

public struct HorizonInfo: Equatable, Sendable {
    public enum Load: Equatable, Sendable { case known, loading, unavailable }
    public var load: Load
    public var profile: HorizonProfile?
    public var tallestDegrees: Double?
    /// Windows the skyline shortens: the natural span, the span after the skyline, and what it costs.
    public var shortened: [Shortened]

    public struct Shortened: Equatable, Sendable {
        public var kind: LightWindowKind
        public var natural: TimeSpan
        public var effective: TimeSpan
        public var lostSeconds: TimeInterval
    }
}

/// Another source's cloud forecast and how far it disagrees.
public struct ComparisonInfo: Equatable, Sendable {
    public var sourceName: String
    /// Largest difference in total cloud (0...1) over the hours both have.
    public var maxCloudDifference: Double?
    /// True when the difference passes 0.30, the line where confidence drops.
    public var disagrees: Bool
    public var fetchedAt: Date
}

/// Something the Sky Index could use that nobody supplies (light pollution and seeing have no source today).
public struct GapRow: Equatable, Identifiable, Sendable {
    public var subject: GapSubject
    public var id: GapSubject { subject }
    public var title: String
    /// Plain reasons ("No source provides it yet"), never a number.
    public var reasons: [String]
}

public struct EventPoint: Equatable, Sendable {
    public var time: Date
    /// Compass bearing 0...360 at that instant.
    public var azimuth: Double
}

public struct MilkyWayInfo: Equatable, Sendable {
    /// True when the galactic core is up in astronomical dark during the night window.
    public var isVisible: Bool
    public var peakAltitude: Double
    public var peakAzimuth: Double
    public var peakTime: Date
    public var coreUpInDark: TimeSpan?
    /// The part of it with the moon down.
    public var bestWindow: TimeSpan?
}

/// The day's fixed sun and moon facts for the compass.
public struct CompassDay: Equatable, Sendable {
    public var sunrise: EventPoint?
    public var sunset: EventPoint?
    public var solarNoon: Date
    public var moonrise: EventPoint?
    public var moonset: EventPoint?
    public var moonIllumination: Double
    public var moonPhaseName: MoonPhase.Name
    public var milkyWay: MilkyWayInfo?
}

/// Where the sun, the moon and the galactic core are at the scrubbed time.
public struct CompassReadout: Equatable, Sendable {
    public var time: Date
    public var sun: SkyPosition
    public var moon: SkyPosition
    public var milkyWayCore: SkyPosition
    public var sunIsUp: Bool { sun.altitude > 0 }
    public var moonIsUp: Bool { moon.altitude > 0 }
    /// Core above 10 degrees with the sun below -18: the Milky Way is photographable.
    public var coreIsInDark: Bool { milkyWayCore.altitude >= 10 && sun.altitude < -18 }
}

public enum LiveLoad: Equatable, Sendable {
    case idle, loading, ready
}

// MARK: - Light this week (E15)

/// An instant as the place sees it: the place's own calendar day and clock reading (cut to the minute, as the card shows
/// times), and how many days that day is from today at the place on the model's clock. The formatter (12 or 24 hour, the
/// day word) lives in the UI kit; these are the values it needs and the tests can fix.
public struct PlaceMoment: Equatable, Hashable, Sendable {
    public var instant: Date
    /// The place's calendar day of the instant (not the device's, not UTC's).
    public var day: LocalDay
    /// 0 for today at the place, 1 for tomorrow, -1 for yesterday.
    public var dayOffset: Int
    /// 0...23 at the place.
    public var hour: Int
    public var minute: Int
    public var zoneIdentifier: String

    public init(_ instant: Date, now: Date, zone: TimeZone) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: instant)
        self.instant = instant
        day = LocalDay(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
        dayOffset = LocalDay(now, in: zone).days(until: day)
        hour = c.hour ?? 0
        minute = c.minute ?? 0
        zoneIdentifier = zone.identifier
    }
}

/// One window on one day of the week grid. Either it has a score, or `load` says exactly why not; a missing score is never a 0.
public struct WeekCell: Equatable, Identifiable, Sendable {
    public enum Load: Equatable, Sendable {
        /// No answer yet: the day's report has not arrived, or it is not complete and has no score for this window yet. The window
        /// time is still known (it is astronomy).
        case loading
        /// Scored, and final: the report is `.complete`, so no better tier is coming to change the score (a refresh still may).
        case ready
        /// Scored from a report that is not complete yet (see `tier`), so the score may still change. `score`, `band` and
        /// `confidence` are filled as for `.ready`: draw the number as an estimate (DESIGN 2.4 "Quick forecast": the low-confidence
        /// dash until the full forecast replaces it). It turns `.ready` in one step, never through `.loading`.
        case provisional
        /// No score, with the engine's reason (over, beyond the forecast, no forecast): final, from a complete report or a past window.
        case unavailable(SkyUnavailable)
        /// The sun makes no such window at this place on this day (polar day or night).
        case noWindow
    }

    public var day: LocalDay
    /// Days from today at the place.
    public var dayOffset: Int
    public var kind: LightWindowKind
    public var id: String { "\(day.iso)|\(kind.rawValue)" }
    public var load: Load
    /// The tier of the day's report, whatever `load` is; nil while none is held. `.complete` on every cell means nothing in the
    /// grid can still change for a better tier.
    public var tier: ForecastTier? = nil
    public var score: Int?
    public var band: LightBand?
    public var confidence: Confidence?
    public var confidenceValue: Double?
    /// The engine's low confidence: the cell is drawn dashed. False for a cell with no data (it is not "low", it is absent).
    public var isLowConfidence: Bool
    public var isStale: Bool
    /// The window the sun gives, and after the terrain skyline when that changes it.
    public var span: TimeSpan?
    public var effectiveSpan: TimeSpan?
    /// The window's start and end at the place.
    public var start: PlaceMoment?
    public var end: PlaceMoment?
    /// The window is over on the model's clock, whatever the report's age says.
    public var hasEnded: Bool
    public var isToday: Bool
    /// The cell the card is showing: the selected day, and the window the headline or the last chosen cell names.
    public var isSelected: Bool
    /// The place's next window: its own kind of window on the first day it has not ended.
    public var isNext: Bool

    public var hasScore: Bool { score != nil }
    /// The score is an estimate (`load == .provisional`): draw it as one, with its number.
    public var isProvisional: Bool { load == .provisional }
}

/// One window kind across the days of the grid.
public struct WeekRow: Equatable, Identifiable, Sendable {
    public var kind: LightWindowKind
    public var id: LightWindowKind { kind }
    public var cells: [WeekCell]
}

// MARK: - Where each figure came from (E16)

/// One figure the card shows, where it came from, and how old that is on the model's clock. Built from the datum's own
/// `Provenance` (through `SourceFact`); nothing here is read from a name. A figure no source supplied has no fact.
public struct FreshnessFact: Equatable, Identifiable, Sendable {
    public typealias Subject = SourceFact.Subject

    public var subject: Subject
    public var id: Subject { subject }
    /// "Cloud layers", "Observed".
    public var label: String
    public var sourceID: SourceID
    /// The name the app shows for the source.
    public var sourceName: String
    /// The model ("HRRR") when the datum names one.
    public var model: String?
    /// Who produced the datum and who served it, exactly as the engine says. Nil only for data recorded before origins existed.
    public var origin: SourceOrigin?
    /// The engine's military flag (`origin.tier == .military`, or the station adapter's flag when there is no origin): the shield.
    public var isMilitary: Bool
    /// The model run, or the observation time.
    public var issuedAt: Date?
    /// `issuedAt` at the place: its local clock reading and day relative to the model's clock.
    public var issued: PlaceMoment?
    public var fetchedAt: Date
    /// Seconds on the model's clock since `fetchedAt` (forecast data) or since `issuedAt` (an observation); never negative.
    public var age: TimeInterval
    public var ageBasis: SourceFact.AgeBasis
    /// Over its time to live on the model's clock (a forecast over 3 h, an observation over 90 min), or served stale by the engine.
    public var isStale: Bool
    public var distanceKm: Double?
    /// The station's name and id for an observation.
    public var detail: String?
    public var alsoFrom: [SourceRef]
    public var laterHoursFrom: [SourceRef]

    public init(subject: Subject, label: String, sourceID: SourceID, sourceName: String, model: String?, origin: SourceOrigin?, isMilitary: Bool,
                issuedAt: Date?, issued: PlaceMoment?, fetchedAt: Date, age: TimeInterval, ageBasis: SourceFact.AgeBasis, isStale: Bool,
                distanceKm: Double? = nil, detail: String? = nil, alsoFrom: [SourceRef] = [], laterHoursFrom: [SourceRef] = []) {
        self.subject = subject
        self.label = label
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.model = model
        self.origin = origin
        self.isMilitary = isMilitary
        self.issuedAt = issuedAt
        self.issued = issued
        self.fetchedAt = fetchedAt
        self.age = age
        self.ageBasis = ageBasis
        self.isStale = isStale
        self.distanceKm = distanceKm
        self.detail = detail
        self.alsoFrom = alsoFrom
        self.laterHoursFrom = laterHoursFrom
    }

    /// The origin's tier, for grouping the sources (military first).
    public var tier: SourceTier? { origin?.tier }

    /// The name with the model after it when the name does not already say it: "MET Norway (MET Nordic)", "NOAA HRRR and GFS".
    /// The same rule the older text lines use.
    public var displayName: String {
        if let model, !model.isEmpty, !sourceName.localizedCaseInsensitiveContains(model) { return "\(sourceName) (\(model))" }
        return sourceName
    }
}

/// The facts of one origin tier. `tier` is nil for facts whose datum carries no origin; that group comes last.
public struct FreshnessGroup: Equatable, Identifiable, Sendable {
    public var tier: SourceTier?
    public var id: Int { tier?.rawValue ?? -1 }
    public var facts: [FreshnessFact]
}
