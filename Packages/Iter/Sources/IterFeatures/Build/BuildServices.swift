import Foundation
import IterModel
import IterSky
import IterSources
import IterConditions

/// What the skyline does to one window of a report whose terrain horizon is known (E24). It carries the light engine's own values, as the
/// place card shows them (`WindowDetail.effectiveSpan` and `terrainLostSeconds`), so a stop row and the place card cannot disagree.
public struct ConditionsTerrain: Equatable, Sendable {
    /// The sun's window over a flat horizon.
    public var span: TimeSpan
    /// When direct light is on the place: `span` after the skyline; `span` itself when the skyline takes nothing.
    public var effectiveSpan: TimeSpan
    /// What the skyline takes: 0 when nothing, else 30 s or more (the engine counts less as unchanged).
    public var lostSeconds: TimeInterval

    public init(span: TimeSpan, effectiveSpan: TimeSpan, lostSeconds: TimeInterval) {
        self.span = span
        self.effectiveSpan = effectiveSpan
        self.lostSeconds = lostSeconds
    }
}

extension ConditionsTerrain {
    /// The skyline's effect on each window of `report`, from the place card's own derivations (`ConditionsDerivation.horizon` for whether
    /// the horizon is known and `ConditionsDerivation.windows` for each window's `effectiveSpan` and `terrainLostSeconds`), so a stop and
    /// the place card cannot disagree about the same window. Nothing is recomputed here.
    ///
    /// Empty when the horizon is not known (loading or unavailable): the engine's `effectiveSpan` is nil both for "no horizon" and for "the
    /// skyline changes nothing", so only the horizon tells them apart. With a known horizon every window has an entry; a window the skyline
    /// leaves alone (and every blue and night window, which the engine does not cut) has `lostSeconds == 0` and its own span.
    static func windows(of report: SkyReport) -> [LightWindowKind: ConditionsTerrain] {
        guard ConditionsDerivation.horizon(report).load == .known else { return [:] }
        var out: [LightWindowKind: ConditionsTerrain] = [:]
        for window in ConditionsDerivation.windows(report) {
            let lost = window.terrainLostSeconds ?? 0
            out[window.kind] = ConditionsTerrain(span: window.span, effectiveSpan: lost > 0 ? (window.effectiveSpan ?? window.span) : window.span,
                                                 lostSeconds: lost)
        }
        return out
    }
}

/// What the builder reads of one (place, day) slot: the best forecast tier it has reached, each window's score and what the skyline
/// does to each window.
public struct ConditionsSample: Equatable, Sendable {
    /// nil until a first report has arrived.
    public var tier: ForecastTier?
    public var scores: [LightWindowKind: Int]
    /// Forecast sources the report is still waiting on.
    public var pendingSources: [SourceID]
    /// The skyline's effect on each window. **Empty when the terrain horizon is unknown** (no report yet, still loading, or none
    /// available): that is "unknown", never "takes nothing". With a known horizon every window has an entry, and a window the skyline
    /// leaves alone has `lostSeconds == 0`.
    public var terrain: [LightWindowKind: ConditionsTerrain]

    public init(tier: ForecastTier? = nil, scores: [LightWindowKind: Int] = [:], pendingSources: [SourceID] = [],
                terrain: [LightWindowKind: ConditionsTerrain] = [:]) {
        self.tier = tier
        self.scores = scores
        self.pendingSources = pendingSources
        self.terrain = terrain
    }

    public static let empty = ConditionsSample()
}

/// The part of the Conditions stage the builder uses, protocol-typed so tests and previews inject a fake and the model never
/// holds the whole container. `ConditionsStore` is wrapped by `StoreConditions`.
@MainActor
public protocol BuildConditionsSource: AnyObject {
    /// The places of the trip being built (their loads outrank everything but what is on screen).
    func setActiveTrip(_ placeIDs: Set<UUID>)
    /// The places whose stops are on screen now.
    func setVisible(_ placeIDs: Set<UUID>)
    /// Asks for a place on a day. Loads already running at an equal or higher priority are left alone.
    func request(_ place: Place, day: LocalDay, priority: ConditionsPriority)
    /// What the slot has now. Reads observable state, so a model that reads it inside observation tracking hears about changes.
    func sample(placeID: UUID, day: LocalDay) -> ConditionsSample
}

/// The real thing: `ConditionsStore` seen through `BuildConditionsSource`.
@MainActor
public final class StoreConditions: BuildConditionsSource {
    private let store: ConditionsStore
    public init(_ store: ConditionsStore) { self.store = store }

    public func setActiveTrip(_ placeIDs: Set<UUID>) { store.setActiveTrip(placeIDs) }
    public func setVisible(_ placeIDs: Set<UUID>) { store.setVisible(placeIDs) }

    public func request(_ place: Place, day: LocalDay, priority: ConditionsPriority) {
        // A slot that already has a complete report is not asked for again; one that is loading keeps its load.
        switch store.state(for: place.id, day: day) {
        case .idle: store.request(place, day: day, priority: priority)
        case .loading: store.request(place, day: day, priority: priority)
        case .ready(let report): if report.tier != .complete { store.request(place, day: day, priority: priority) }
        }
    }

    public func sample(placeID: UUID, day: LocalDay) -> ConditionsSample {
        guard let report = store.state(for: placeID, day: day).report else { return .empty }
        var scores: [LightWindowKind: Int] = [:]
        for window in report.daylight.windows { if let s = window.score { scores[window.kind] = s } }
        var pending: [SourceID] = []
        for part in report.loading { if case .forecast(let id) = part { pending.append(id) } }
        return ConditionsSample(tier: report.tier, scores: scores, pendingSources: pending, terrain: ConditionsTerrain.windows(of: report))
    }
}

/// Offline packs: what the builder needs of `ConditionsService`.
public protocol OfflinePackBuilding: Sendable {
    /// Collects the trip's stops' conditions into the pack file and returns when it was built.
    func buildOfflinePack(for trip: Trip) async throws -> Date
    /// When the stored pack for a trip was built, if there is one.
    func packBuiltAt(tripID: UUID) async -> Date?
}

extension ConditionsService: OfflinePackBuilding {
    public func buildOfflinePack(for trip: Trip) async throws -> Date {
        try await buildPack(for: trip, priority: .pinnedTrip).builtAt
    }

    public func packBuiltAt(tripID: UUID) async -> Date? { pack(for: tripID)?.builtAt }
}
