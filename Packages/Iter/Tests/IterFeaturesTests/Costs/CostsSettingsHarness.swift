import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
import IterStore
@testable import IterFeatures

/// The Montana sample as the Trip Settings, road section and Stay models stand on it: the trip in an in-memory library (same trip and stop ids), the costs store seeded
/// with its fields, one undo manager as the window's, which the library and every model (the cost model too) write their steps to, and
/// the trip's cost model fed the sample's basis.
///
/// The models stamp what they write at `typedAt` (Fri, Jun 11, 2027, 6:00 AM MDT), so a stamp reads "entered Jun 11" as in DESIGN's
/// examples; the cost model reads the sample's `now` (Sat, Jun 12). The undo manager does not group by event, so each model action must
/// make its own step, as it does in the app when the run loop does not.
@MainActor
final class CostsSettingsHarness {
    let montana: MontanaCosts
    let library: LibraryStore
    let store: InMemoryCostsStore
    let undo = UndoManager()
    let costs: TripCostsModel
    let denver = TimeZone(identifier: "America/Denver")!
    let locale: Locale

    init(regional: RegionalPrices? = nil, locale: Locale = Locale(identifier: "en_US"),
         seed edit: (inout CostsSeed, MontanaCosts) -> Void = { _, _ in }) throws {
        let montana = CostsPreviewData.montana()
        let now = montana.now, typedAt = montana.typedAt
        var seed = montana.seed
        edit(&seed, montana)
        let library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer(), clock: { now })
        library.importMerging(ITERFileV2.trip(montana.trip, exportedAt: now, form: .complete))
        let store = InMemoryCostsStore(now: { typedAt }, seed: seed)
        let costs = TripCostsModel(tripID: montana.trip.id, store: store, regional: regional ?? .seeded([montana.seededAverage]),
                                   now: { now }, timeZone: TimeZone(identifier: "America/Denver")!, locale: locale,
                                   unit: DistanceUnit(locale: locale))
        costs.update(montana.basis)
        self.montana = montana
        self.locale = locale
        self.library = library
        self.store = store
        self.costs = costs
        undo.groupsByEvent = false
        library.undoManager = undo
        costs.undoManager = undo
    }

    var tripID: UUID { montana.trip.id }
    var logan: UUID { montana.stopIDs[0] }
    var lodge: UUID { montana.stopIDs[1] }
    var libby: UUID { montana.stopIDs[2] }
    var sandpoint: UUID { montana.stopIDs[3] }
    var spokane: UUID { montana.stopIDs[4] }

    /// What the models stamp a typed price with.
    var clock: @Sendable () -> Date {
        let typedAt = montana.typedAt
        return { typedAt }
    }

    func settings(_ tripID: UUID? = nil, costs: TripCostsModel? = nil) throws -> TripSettingsModel {
        try #require(TripSettingsModel(tripID: tripID ?? self.tripID, library: library, store: store, costs: costs ?? self.costs, now: clock,
                                       timeZone: denver, locale: locale, undoManager: undo))
    }

    func road(_ stopID: UUID, costs: TripCostsModel? = nil) throws -> StopRoadModel {
        try #require(StopRoadModel(tripID: tripID, stopID: stopID, library: library, store: store, costs: costs ?? self.costs, now: clock,
                                   timeZone: denver, locale: locale, undoManager: undo))
    }

    func stay(_ stopID: UUID, costs: TripCostsModel? = nil) throws -> StayModel {
        try #require(StayModel(tripID: tripID, stopID: stopID, library: library, store: store, costs: costs ?? self.costs, now: clock,
                               timeZone: denver, locale: locale, undoManager: undo))
    }

    /// A cost model for another trip in the same store.
    func costsModel(for tripID: UUID, regional: RegionalPrices) -> TripCostsModel {
        let now = montana.now
        return TripCostsModel(tripID: tripID, store: store, regional: regional, now: { now }, timeZone: denver, locale: locale,
                              unit: DistanceUnit(locale: locale), undoManager: undo)
    }

    /// This trip's cost model before its first update: no figures yet, so `update(montana.basis)` changes every output it has.
    func freshCosts() -> TripCostsModel { costsModel(for: tripID, regional: .seeded([montana.seededAverage])) }

    /// The stop as the library holds it now.
    func stop(_ id: UUID) -> Stop? { library.trips.value(id: tripID)?.stops.first { $0.id == id } }

    func stopRecord(_ id: UUID) -> StopRecord? { library.trips.trip(id: tripID)?.orderedStops.first { $0.id == id } }

    /// Another window deletes the stop: the library's write, on that window's stack, never on this one's (`undo`).
    func removeStopElsewhere(_ id: UUID) throws {
        let record = try #require(stopRecord(id))
        library.undoManager = nil
        defer { library.undoManager = undo }
        library.trips.removeStop(record)
    }

    /// Another window deletes the trip.
    func deleteTripElsewhere() throws {
        let record = try #require(library.trips.trip(id: tripID))
        library.undoManager = nil
        defer { library.undoManager = undo }
        library.trips.delete(record)
    }

    /// A write made outside the models, as one user action (the app gets the group from the run loop).
    func act<T>(_ body: () throws -> T) rethrows -> T {
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping() }
        return try body()
    }

    /// A trip's basis with every drive Iter's straight-line estimate, for a trip the sample does not lay out (the days are what matter).
    static func estimatedBasis(_ trip: Trip, names: [UUID: String]) -> TripCostBasis {
        let schedule = Scheduler().schedule(trip: trip, start: nil, windows: [:], legs: [:])
        let layout = TripDayLayout.make(trip: trip, start: nil, schedule: schedule, lights: [:], suggestions: [])
        let drives = TripCostInputs.drives(layout).count
        return TripCostBasis(trip: trip, layout: layout, legStarts: Array(repeating: nil, count: drives), pending: [],
                             driving: DrivingMinutes(perLeg: Array(repeating: nil, count: drives), perDay: Array(repeating: nil, count: trip.dayCount),
                                                     trip: nil),
                             stopNames: names, startName: nil)
    }
}
