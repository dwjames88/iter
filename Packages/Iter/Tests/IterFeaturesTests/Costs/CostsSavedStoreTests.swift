import Foundation
import SwiftData
import Testing
import IterCosts
import IterModel
import IterStore
@testable import IterFeatures

/// A library holding the Montana sample's trip and its five stops under the sample's own ids, and the saved costs store over it holding
/// the sample's costs: what `CostsUndoContract` asks every store to be made from.
@MainActor
enum SavedCostsFixture {
    static func addTrip(_ montana: MontanaCosts, to library: LibraryStore) {
        let trip = TripRecord(id: montana.trip.id)
        library.context.insert(trip)
        trip.name = montana.trip.name
        trip.startDayISO = montana.trip.startDay.iso
        // The contract writes per-day starts for days 2, 3 and 5, and a trip keeps a day's start only for a day it has: seven days, the stops on the
        // sample's first two.
        trip.dayCount = max(montana.trip.dayCount, 7)
        for (index, id) in montana.stopIDs.enumerated() {
            let stop = StopRecord(id: id)
            library.context.insert(stop)
            stop.trip = trip
            stop.dayIndex = index < 2 ? 0 : 1
            stop.sortOrder = Double(index)
        }
    }

    /// The sample's costs, written the way a person's edits are (no window, so no undo step).
    static func seed(_ montana: MontanaCosts, into store: LibraryCostsStore) {
        for (id, fields) in montana.seed.stops { store.setStopCosts(fields, for: id, actionName: "Seed") }
        for (id, fields) in montana.seed.trips { store.setTripCosts(fields, for: id, actionName: "Seed") }
        for garage in montana.seed.vehicles { store.saveVehicle(garage.vehicle, makeDefault: garage.isDefault, actionName: "Seed") }
    }

    static func store(_ montana: MontanaCosts, preferences: Preferences = .ephemeral()) -> LibraryCostsStore {
        let now = montana.now
        let clock = CostsTestClock()   // a vehicle's createdAt orders the Garage: one second per reading, so a vehicle added later is later
        do {
            let library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer(), clock: { now })
            addTrip(montana, to: library)
            let store = LibraryCostsStore(library: library, preferences: preferences, now: { clock() })
            seed(montana, into: store)
            return store
        } catch {
            preconditionFailure("The in-memory library did not open: \(error)")
        }
    }

    /// What another window's delete does: the trip or the stop goes from the library, with no undo manager.
    static func deleteTripOrStop(_ store: any CostsStoring, _ id: UUID) {
        guard let library = (store as? LibraryCostsStore)?.library else { return }
        if let trip = library.trips.trip(id: id) {
            library.trips.delete(trip)
        } else if let stop = try? library.context.fetch(FetchDescriptor<StopRecord>(predicate: #Predicate { $0.id == id })).first {
            library.trips.removeStop(stop)
        }
    }
}

/// The undo contract's every check on the saved store, as `CostsUndoWindowsTests` runs it on the in-memory one, and what only a saved
/// store has: what he types is there after a relaunch, a raw column this build cannot read survives a write that did not change it, and
/// the library's own undo and a trip that is gone are read as they are.
@MainActor
@Suite struct CostsSavedStoreTests {
    @Test(arguments: CostsUndoContract.Check.allCases)
    func theSavedStoreKeepsTheUndoContract(_ check: CostsUndoContract.Check) throws {
        let contract = CostsUndoContract(makeStore: { SavedCostsFixture.store($0) }, deleteTripOrStop: SavedCostsFixture.deleteTripOrStop)
        try contract.run(check)
    }

    // MARK: A relaunch

    /// A library on disk, opened and closed as the app does at a launch.
    func sandbox() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "iter-savedcosts-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func whatHeTypesIsThereAfterARelaunch() throws {
        let montana = CostsPreviewData.montana()
        let dir = try sandbox()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let suite = "iter-savedcosts-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let van = Vehicle(name: "Van", kind: .gas, combinedMPG: 18)
        let typed = TypedPrice(milli: 3490, setAt: montana.now, grade: .regular)
        let lodge = montana.stopIDs[1], libby = montana.stopIDs[2]
        let now = montana.now
        do {
            let library = LibraryStore(container: try IterStoreSchema.makeContainer(url: url), clock: { now })
            SavedCostsFixture.addTrip(montana, to: library)
            let store = LibraryCostsStore(library: library, preferences: Preferences(defaults: defaults), now: { now })
            store.setTripCosts(TripCostFields(vehicleID: van.id, fuelBasis: .highway, gasPrice: typed, dayStartOverrides: [1: 420],
                                              drivingLimitMinutes: 0, transferTimingDefault: .eveningBefore, nightlyBudgetCents: 20_000,
                                              fuelReservePercent: 15, avoidTolls: true), for: montana.trip.id, actionName: "Trip Settings")
            store.setStopCosts(StopCostFields(role: .fuel, fuelPrice: typed), for: libby, actionName: "Price Here")
            store.setStopCosts(StopCostFields(role: .lodging, stayNights: 2, stayTotalCents: 31_000, stayURL: "https://example.com/b",
                                              stayConfirmation: "WF-2231", stayNotes: "Back gate"), for: lodge, actionName: "Stay")
            store.saveVehicle(van, makeDefault: true, actionName: CostsWords.addVehicle)
            store.setLastPrice(milli: 3490, for: .gallons)
            library.flush()
        }
        let library = LibraryStore(container: try IterStoreSchema.makeContainer(url: url), clock: { now })
        let store = LibraryCostsStore(library: library, preferences: Preferences(defaults: defaults), now: { now })
        let trip = store.tripCosts(montana.trip.id)
        #expect(trip.gasPrice == typed && trip.fuelBasis == .highway && trip.vehicleID == van.id && trip.dayStartOverrides == [1: 420])
        #expect(trip.drivingLimitMinutes == 0 && trip.transferTimingDefault == .eveningBefore && trip.nightlyBudgetCents == 20_000)
        #expect(trip.fuelReservePercent == 15 && trip.avoidTolls && !trip.avoidHighways)
        #expect(store.stopCosts(libby) == StopCostFields(role: .fuel, fuelPrice: typed))
        #expect(store.stopCosts(lodge).stayConfirmation == "WF-2231" && store.stopCosts(lodge).stayTotalCents == 31_000)
        #expect(store.vehicles.map(\.vehicle) == [van] && store.vehicles.first?.isDefault == true)
        #expect(store.lastPrices == LastPrices(gasMilli: 3490), "the last price is in Preferences, which a relaunch reads again")
    }

    // MARK: Raw columns

    @Test func aColumnThisBuildCannotReadIsWrittenBackByAWriteThatDidNotChangeIt() throws {
        let montana = CostsPreviewData.montana()
        let store = SavedCostsFixture.store(montana)
        let library = store.library
        let tripID = montana.trip.id, libby = montana.stopIDs[2]
        let when = montana.typedAt
        library.costs.setTrip(StoredTripCosts(fuelBasisRaw: "turbo", gasPriceMilli: 3100, gasPriceSetAt: when, gasPriceGradeRaw: "ultra",
                                              fuelGradeRaw: "rocket", transferTimingDefaultRaw: "someday"), for: tripID)
        library.costs.setStop(StoredStopCosts(roleRaw: "teleporter", isSkipped: false), for: libby)
        // Read as none for behaviour.
        let read = store.tripCosts(tripID)
        #expect(read.fuelBasis == nil && read.fuelGrade == nil && read.transferTimingDefault == nil)
        #expect(read.gasPrice == TypedPrice(milli: 3100, setAt: when, grade: nil), "the price reads as no grade: it applies to whatever the vehicle uses")
        #expect(store.stopCosts(libby).role == nil)

        // A write to other fields leaves every column it did not change as it was.
        store.setTripCosts({ var f = read; f.nightlyBudgetCents = 20_000; return f }(), for: tripID, actionName: "Trip Settings")
        store.setStopCosts({ var f = store.stopCosts(libby); f.isSkipped = true; return f }(), for: libby, actionName: "Skip")
        var trip = try #require(library.costs.trip(tripID))
        #expect(trip.nightlyBudgetCents == 20_000 && trip.fuelBasisRaw == "turbo" && trip.gasPriceGradeRaw == "ultra")
        #expect(trip.fuelGradeRaw == "rocket" && trip.transferTimingDefaultRaw == "someday" && trip.gasPriceMilli == 3100)
        var stop = try #require(library.costs.stop(libby))
        #expect(stop.isSkipped && stop.roleRaw == "teleporter")

        // A write that changes one of them replaces it, and only it.
        store.setTripCosts({ var f = store.tripCosts(tripID); f.fuelBasis = .highway; return f }(), for: tripID, actionName: "Economy")
        trip = try #require(library.costs.trip(tripID))
        #expect(trip.fuelBasisRaw == "highway" && trip.gasPriceGradeRaw == "ultra" && trip.fuelGradeRaw == "rocket")
        store.setStopCosts({ var f = store.stopCosts(libby); f.role = .food; return f }(), for: libby, actionName: "Kind")
        stop = try #require(library.costs.stop(libby))
        #expect(stop.roleRaw == "food" && stop.isSkipped)

        // And an undo of the first write puts back its own field and leaves the unknown ones.
        let manager = UndoManager()
        manager.groupsByEvent = false
        costsStep(manager) {
            store.setTripCosts({ var f = store.tripCosts(tripID); f.avoidHighways = true; return f }(), for: tripID, actionName: "Route", undoManager: manager)
        }
        manager.undo()
        trip = try #require(library.costs.trip(tripID))
        #expect(!trip.avoidHighways && trip.gasPriceGradeRaw == "ultra" && trip.fuelGradeRaw == "rocket" && trip.transferTimingDefaultRaw == "someday")
    }

    @Test func aVehicleOfAKindThisBuildCannotReadKeepsItsStoredKindWhenItIsRenamed() throws {
        let montana = CostsPreviewData.montana()
        let store = SavedCostsFixture.store(montana)
        let id = UUID()
        let stamp = montana.typedAt
        store.library.costs.setVehicles(store.library.costs.vehicles() + [
            StoredVehicle(id: id, name: "Hover", kindRaw: "hovercraft", fuelGradeRaw: "ozone", combinedMPG: 11, isDefault: false, createdAt: stamp, updatedAt: stamp)])
        var vehicle = try #require(store.vehicles.first { $0.vehicle.id == id }?.vehicle)
        vehicle.name = "Hover II"
        store.saveVehicle(vehicle, makeDefault: false, actionName: CostsWords.editVehicle)
        let stored = try #require(store.library.costs.vehicles().first { $0.id == id })
        #expect(stored.name == "Hover II" && stored.kindRaw == "hovercraft" && stored.fuelGradeRaw == "ozone")
        vehicle.kind = .diesel
        vehicle.fuelGrade = .diesel
        store.saveVehicle(vehicle, makeDefault: false, actionName: CostsWords.editVehicle)
        let changed = try #require(store.library.costs.vehicles().first { $0.id == id })
        #expect(changed.kindRaw == "diesel" && changed.fuelGradeRaw == "diesel")
    }

    // MARK: The library around the store

    @Test func aTripOrStopNotInTheLibraryReadsEmptyAndWritesNothing() {
        let montana = CostsPreviewData.montana()
        let store = SavedCostsFixture.store(montana)
        let stranger = UUID(), revision = store.revision
        #expect(store.tripCosts(stranger) == .empty && store.stopCosts(stranger) == .empty)
        store.setTripCosts(TripCostFields(nightlyBudgetCents: 1), for: stranger, actionName: "Trip Settings")
        store.setStopCosts(StopCostFields(isSkipped: true), for: stranger, actionName: "Skip")
        #expect(store.revision == revision && store.tripCosts(stranger) == .empty)
    }

    @Test func theLibrarysOwnUndoOfADeleteBringsTheCostsBackAndTheStoreSeesIt() throws {
        let montana = CostsPreviewData.montana()
        let store = SavedCostsFixture.store(montana)
        let library = store.library
        let manager = UndoManager()
        manager.groupsByEvent = false
        library.undoManager = manager
        let tripID = montana.trip.id, lodge = montana.stopIDs[1]
        store.setTripCosts(TripCostFields(gasPrice: TypedPrice(milli: 3490, setAt: montana.now, grade: .regular)), for: tripID, actionName: "Your price")
        let before = store.stopCosts(lodge)
        #expect(before.stayConfirmation == "WF-2231")
        let revision = store.revision
        let trip = try #require(library.trips.trip(id: tripID))
        costsStep(manager) { library.trips.delete(trip) }
        #expect(store.tripCosts(tripID) == .empty && store.stopCosts(lodge) == .empty && store.revision > revision)
        let deleted = store.revision
        manager.undo()
        #expect(store.revision > deleted, "a model that watches this store hears the library's undo")
        #expect(store.tripCosts(tripID).gasPrice?.milli == 3490, "the trip's costs come back with the trip")
        #expect(store.stopCosts(lodge) == before)
    }

    @Test func aLastPriceIsKeptInPreferencesAndCountsAsAChange() {
        let montana = CostsPreviewData.montana()
        let preferences = Preferences.ephemeral()
        let store = SavedCostsFixture.store(montana, preferences: preferences)
        let start = store.revision
        store.setLastPrice(milli: 3098, for: .gallons)
        #expect(preferences.lastGasPriceMilli == 3098 && preferences.lastElectricityPriceMilli == nil)
        #expect(store.lastPrices == LastPrices(gasMilli: 3098) && store.revision == start + 1)
        store.setLastPrice(milli: 3098, for: .gallons)
        #expect(store.revision == start + 1, "the same price again is not a write")
        store.setLastPrice(milli: 412, for: .kilowattHours)
        #expect(store.lastPrices == LastPrices(gasMilli: 3098, electricityMilli: 412))
    }
}
