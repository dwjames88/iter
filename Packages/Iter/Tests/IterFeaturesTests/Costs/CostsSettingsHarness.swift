import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
import IterStore
@testable import IterFeatures

/// The Montana sample as the Trip Settings, road section and Stay models stand on it: the trip in an in-memory library (same trip and stop ids), the costs store seeded
/// with its fields, one undo manager as the window's, which the library and every model (the cost model too) write their steps to, and
/// the trip's cost model fed the sample's basis. `libraryUndo` gives the library another window's manager instead.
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
    /// Another window's manager, which the library holds between the models' steps in place of `undo`.
    let otherWindow: UndoManager?
    let costs: TripCostsModel
    let denver = TimeZone(identifier: "America/Denver")!
    let locale: Locale

    init(regional: RegionalPrices? = nil, libraryUndo: UndoManager? = nil, locale: Locale = Locale(identifier: "en_US"),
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
        otherWindow = libraryUndo
        undo.groupsByEvent = false
        library.undoManager = self.libraryUndo
        costs.undoManager = undo
    }

    /// The manager the library holds between the models' steps: `undo`, or another window's.
    var libraryUndo: UndoManager { otherWindow ?? undo }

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

    /// Trip Settings over `counting`, a counting view of this harness's store.
    func settings(counting: CostsCountingStore) throws -> TripSettingsModel {
        try #require(TripSettingsModel(tripID: tripID, library: library, store: counting, costs: costs, now: clock, timeZone: denver,
                                       locale: locale, undoManager: undo))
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
        defer { library.undoManager = libraryUndo }
        library.trips.removeStop(record)
    }

    /// Another window deletes the trip.
    func deleteTripElsewhere() throws {
        let record = try #require(library.trips.trip(id: tripID))
        library.undoManager = nil
        defer { library.undoManager = libraryUndo }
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

/// The harness's store as one sheet sees it, counting how often the sheet asks it for the trip's costs. The sheet asks once each time it
/// looks at the trip as stored, in the same look as the library's trip, so this counts those looks. `afterRead` runs once, just after
/// the next one: another window writing while the sheet is being drawn.
@MainActor
final class CostsCountingStore: CostsStoring {
    let inner: InMemoryCostsStore
    private(set) var tripReads = 0
    var afterRead: (() -> Void)?

    init(_ inner: InMemoryCostsStore) { self.inner = inner }

    var revision: Int { inner.revision }

    func tripCosts(_ tripID: UUID) -> TripCostFields {
        let fields = inner.tripCosts(tripID)
        tripReads += 1
        if let afterRead {
            self.afterRead = nil
            afterRead()
        }
        return fields
    }

    func setTripCosts(_ fields: TripCostFields, for tripID: UUID, actionName: String, undoManager: UndoManager?) {
        inner.setTripCosts(fields, for: tripID, actionName: actionName, undoManager: undoManager)
    }

    func stopCosts(_ stopID: UUID) -> StopCostFields { inner.stopCosts(stopID) }

    func setStopCosts(_ fields: StopCostFields, for stopID: UUID, actionName: String, undoManager: UndoManager?) {
        inner.setStopCosts(fields, for: stopID, actionName: actionName, undoManager: undoManager)
    }

    var vehicles: [GarageVehicle] { inner.vehicles }

    func saveVehicle(_ vehicle: Vehicle, makeDefault: Bool, actionName: String, undoManager: UndoManager?) {
        inner.saveVehicle(vehicle, makeDefault: makeDefault, actionName: actionName, undoManager: undoManager)
    }

    func deleteVehicle(id: UUID, actionName: String, undoManager: UndoManager?) {
        inner.deleteVehicle(id: id, actionName: actionName, undoManager: undoManager)
    }

    var lastPrices: LastPrices { inner.lastPrices }

    func setLastPrice(milli: Int, for unit: EnergyUnit) { inner.setLastPrice(milli: milli, for: unit) }
}
