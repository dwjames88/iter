import Foundation
import IterModel

// The provider protocols (BLUEPRINT §6.2). Every method throws `SourceError` only. Providers are fetchers: they do not
// cache semantically (callers wrap them with `SourceCache`); an adapter may cache raw responses it reuses (NOMADS boxes).
// A provider asked about a point outside its coverage throws `.outsideCoverage` without calling the network.

// MARK: Places and discovery

/// Free text near a region (MapKit).
public protocol PlaceSearchProvider: SourceDescribing {
    func search(_ text: String, near region: GeoRegion) async throws -> [PlaceCandidate]
}

/// Structured features in an area (OSM Overpass, MapKit POI categories, USGS GNIS).
public protocol GazetteerProvider: SourceDescribing {
    func candidates(in area: DiscoveryArea, features: Set<FeatureKind>, limit: Int) async throws -> [PlaceCandidate]
}

/// Documents for the extractor (Wikipedia geosearch with extracts).
public protocol TextEvidenceProvider: SourceDescribing {
    func documents(for query: TextQuery, in area: DiscoveryArea) async throws -> [EvidenceDocument]
}

/// Geotagged, licensed photos near a point (Wikimedia Commons).
public protocol PhotoEvidenceProvider: SourceDescribing {
    func evidence(near center: Coordinate, radiusM: Double) async throws -> PhotoEvidence
}

public protocol Geocoder: SourceDescribing {
    func geocode(_ text: String, near region: GeoRegion?) async throws -> [GeocodeResult]
    func reverse(_ coordinate: Coordinate) async throws -> GeocodeResult
    /// The outline of a named area (a park), when the geocoder knows one; nil otherwise.
    func boundary(of name: String, near coordinate: Coordinate?) async throws -> GeoPolygon?
}

/// Real outlines of named areas (a national park, a protected area) from open map data. MapKit gives no outlines, so
/// this is how a feature search like "waterfalls in Yosemite" is held inside the park's real boundary.
public protocol BoundaryProvider: SourceDescribing {
    /// The best-matching named area near `near` (when given), or nil when none matches. Never invents an outline.
    func boundary(named name: String, near: Coordinate?) async throws -> NamedBoundary?
}

// MARK: Weather

/// Hourly rows across `span`. Rows are at the model's native valid times (UTC instants; never shifted to local time).
public protocol ForecastProvider: SourceDescribing {
    func forecast(at coordinate: Coordinate, span: TimeSpan) async throws -> Sourced<HourlySeries>
}

/// A forecast source that can serve many points in one pass, sharing downloads between nearby points (NOMADS tiles).
/// The answer has one entry per distinct input coordinate: a series, or the error for that point. Points the source
/// does not cover get `.outsideCoverage` without a request. Cancellation stops the remaining downloads.
public protocol BatchForecastProvider: ForecastProvider {
    func forecasts(at coordinates: [Coordinate], span: TimeSpan) async -> [Coordinate: Result<Sourced<HourlySeries>, SourceError>]
}

/// Latest observations near a point, nearest first. Each carries its distance and origin in its provenance.
public protocol ObservationProvider: SourceDescribing {
    func latest(near coordinate: Coordinate, within km: Double, maxAge: Duration) async throws -> [Sourced<WeatherObservation>]
}

/// Aviation reports (METAR and TAF) with station detail: distance, military flag, raw text.
public protocol StationReportProvider: SourceDescribing {
    func reports(near coordinate: Coordinate, within km: Double, limit: Int) async throws -> [Sourced<StationReport>]
}

/// 0–6 h.
public protocol NowcastProvider: SourceDescribing {
    func nowcast(at coordinate: Coordinate) async throws -> Sourced<[NowcastStep]>
}

/// Official alerts in force at a point.
public protocol AlertProvider: SourceDescribing {
    func alerts(at coordinate: Coordinate) async throws -> Sourced<[WeatherAlert]>
}

// MARK: Sky inputs

public protocol AuroraProvider: SourceDescribing {
    func aurora(at coordinate: Coordinate) async throws -> Sourced<AuroraReading>
    /// Observed, estimated and predicted 3-hour Kp, oldest first.
    func kpForecast() async throws -> Sourced<[KpPeriod]>
}

/// Analysed smoke polygons (NOAA HMS) for the UTC day containing `date`.
public protocol SmokeAnalysisProvider: SourceDescribing {
    func smoke(at coordinate: Coordinate, on date: Date) async throws -> Sourced<SmokeAnalysis>
}

/// Light pollution. The only implementation today throws `.noSource`.
public protocol SkyBrightnessProvider: SourceDescribing {
    func skyBrightness(at coordinate: Coordinate) async throws -> Sourced<SkyBrightness>
}

/// Seeing and transparency. The only implementation today throws `.noSource`.
public protocol SeeingProvider: SourceDescribing {
    func seeing(at coordinate: Coordinate, span: TimeSpan) async throws -> Sourced<[SeeingEstimate]>
}

// MARK: Terrain

public protocol TerrainProvider: SourceDescribing {
    /// Metres above sea level.
    func elevation(at coordinate: Coordinate) async throws -> Sourced<Double>
    /// The skyline around the point; `azimuthStep` in degrees (5 gives the standard 72 samples).
    func horizon(at coordinate: Coordinate, azimuthStep: Double) async throws -> Sourced<HorizonProfile>
}

// MARK: Routing

/// What a trip asks of the road (DESIGN.md R12-1): avoid toll roads, avoid highways. Both false means no preference, which is
/// what every call made without preferences means. A plain value: it holds nothing from a router.
public struct RoutePreferences: Hashable, Codable, Sendable {
    public var avoidTolls: Bool
    public var avoidHighways: Bool

    public init(avoidTolls: Bool = false, avoidHighways: Bool = false) {
        self.avoidTolls = avoidTolls
        self.avoidHighways = avoidHighways
    }

    /// Neither avoided.
    public static let none = RoutePreferences()
    /// True when either is asked for.
    public var isRestricted: Bool { avoidTolls || avoidHighways }
}

/// MapKit directions.
///
/// `route(from:to:departing:)` and `eta(from:to:departing:)` are the requirements every conformer implements. The forms with
/// `preferences:` are requirements with a default: a conformer that does not know about preferences answers through its own
/// method and ignores them. A conformer that honours them (MapKit) implements the `preferences:` forms and answers the old
/// forms with `.none`. The defaults call the old forms only, so two defaults can never call each other.
public protocol RoutingProvider: SourceDescribing {
    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route
    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA
    func route(from: Coordinate, to: Coordinate, departing: Date?, preferences: RoutePreferences) async throws -> Route
    func eta(from: Coordinate, to: Coordinate, departing: Date, preferences: RoutePreferences) async throws -> ETA
}

extension RoutingProvider {
    public func route(from: Coordinate, to: Coordinate, departing: Date?, preferences: RoutePreferences) async throws -> Route {
        try await route(from: from, to: to, departing: departing)
    }

    public func eta(from: Coordinate, to: Coordinate, departing: Date, preferences: RoutePreferences) async throws -> ETA {
        try await eta(from: from, to: to, departing: departing)
    }
}

// MARK: Imagery

/// Map overlays available at a point (satellite, radar). Descriptors only.
public protocol ImageryProvider: SourceDescribing {
    func layers(at coordinate: Coordinate) -> [ImageryLayer]
}

/// Street-level imagery availability (Look Around).
public protocol StreetLevelImageryProvider: SourceDescribing {
    func isAvailable(at coordinate: Coordinate) async throws -> Bool
}

// MARK: On device

/// World Magnetic Model, computed on device.
public protocol MagneticModelProvider: SourceDescribing {
    func field(at coordinate: Coordinate, elevationM: Double, on date: Date) throws -> Sourced<MagneticField>
}

/// MGRS (NGA grid reference standard), computed on device.
public protocol GridReferenceProvider: SourceDescribing {
    /// `precision` 1...5 digits per axis (5 = 1 m).
    func mgrs(for coordinate: Coordinate, precision: Int) throws -> Sourced<String>
    func coordinate(fromMGRS text: String) throws -> Coordinate
}
