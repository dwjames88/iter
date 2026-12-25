import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// The storage seam before V6 (WP5-6-BRIEF section C): the in-memory store's writes, undo and Garage rules, the one container place
/// that makes it, and the field types' one conversions (the driving limit, the effective grade, a role and its kind).
@MainActor
@Suite struct CostsStoreTests {
    let clock = CostsTestClock()
    let undo = UndoManager()
    let tripID = UUID()

    init() {
        undo.groupsByEvent = false
    }

    /// A write made for `undo` must be inside `act`: there is no run loop here to open and close the undo groups.
    func makeStore() -> InMemoryCostsStore {
        let clock = self.clock
        return InMemoryCostsStore(now: { clock() })
    }

    /// One user action is one undo group, as the run loop makes it in the app.
    func act(_ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    func car(_ name: String, kind: Vehicle.Kind = .gas, grade: Vehicle.FuelGrade = .regular) -> Vehicle {
        Vehicle(name: name, kind: kind, fuelGrade: grade, combinedMPG: kind == .electric ? nil : 30, kWhPer100Miles: kind == .electric ? 25 : nil)
    }

    @Test func writesBumpTheRevisionOnce() {
        let store = makeStore()
        let stopID = UUID()
        store.setTripCosts(TripCostFields(nightlyBudgetCents: 20_000), for: tripID, actionName: "Trip Settings")
        #expect(store.revision == 1)
        store.setStopCosts(StopCostFields(role: .fuel), for: stopID, actionName: "Kind")
        store.saveVehicle(car("Van"), makeDefault: false, actionName: CostsWords.addVehicle)
        store.setLastPrice(milli: 3098, for: .gallons)
        #expect(store.revision == 4)
        // The same value again is not a write.
        store.setTripCosts(TripCostFields(nightlyBudgetCents: 20_000), for: tripID, actionName: "Trip Settings")
        store.setLastPrice(milli: 3098, for: .gallons)
        #expect(store.revision == 4)
        #expect(store.tripCosts(tripID).nightlyBudgetCents == 20_000)
        #expect(store.stopCosts(stopID).role == .fuel)
        #expect(store.lastPrices == LastPrices(gasMilli: 3098))
        #expect(store.tripCosts(UUID()) == .empty)
    }

    @Test func undoRestoresAStopsFields() {
        let store = makeStore()
        let libby = UUID()
        let typed = TypedPrice(milli: 3199, setAt: CostsPreviewData.montanaNow, grade: .regular)
        act { store.setStopCosts(StopCostFields(role: .fuel), for: libby, actionName: "Kind", undoManager: undo) }
        act { store.setStopCosts(StopCostFields(role: .fuel, fuelPrice: typed), for: libby, actionName: "Price Here", undoManager: undo) }
        #expect(undo.undoActionName == "Price Here")
        undo.undo()
        #expect(store.stopCosts(libby) == StopCostFields(role: .fuel))
        #expect(store.revision == 3)
        undo.redo()
        #expect(store.stopCosts(libby).fuelPrice == typed)
        undo.undo()
        undo.undo()
        #expect(store.stopCosts(libby) == .empty)
        #expect(store.revision == 6)
    }

    @Test func theFirstVehicleSavedIsTheDefault() {
        let store = makeStore()
        let van = car("Van")
        store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle)
        store.saveVehicle(car("Camry"), makeDefault: false, actionName: CostsWords.addVehicle)
        #expect(store.vehicles.map { $0.isDefault } == [true, false] as [Bool])
        #expect(store.vehicles[0].createdAt < store.vehicles[1].createdAt)
        // Saving it again keeps its place and its creation, and moves its update; turning the default off alone leaves it the default.
        let created = store.vehicles[0].createdAt
        var renamed = van
        renamed.name = "Camper Van"
        store.saveVehicle(renamed, makeDefault: false, actionName: CostsWords.editVehicle)
        #expect(store.vehicles.map { $0.vehicle.name } == ["Camper Van", "Camry"] as [String])
        #expect(store.vehicles[0].isDefault)
        #expect(store.vehicles[0].createdAt == created)
        #expect(store.vehicles[0].updatedAt > created)
    }

    @Test func undoRestoresATripsFieldsAndContentsRoundTrip() {
        let store = makeStore()
        let typed = TypedPrice(milli: 3199, setAt: CostsPreviewData.montanaNow, grade: .regular)
        let fields = TripCostFields(gasPrice: typed, drivingLimitMinutes: DrivingLimit.noLimit.stored)
        act { store.setTripCosts(fields, for: tripID, actionName: "Trip Settings", undoManager: undo) }
        act { store.saveVehicle(car("Van"), makeDefault: false, actionName: CostsWords.addVehicle, undoManager: undo) }
        store.setLastPrice(milli: 3199, for: .gallons)
        let copy = InMemoryCostsStore(now: { .distantPast }, seed: store.contents)
        #expect(copy.contents == store.contents)
        #expect(copy.tripCosts(tripID) == fields)
        undo.undo()
        undo.undo()
        #expect(store.tripCosts(tripID) == .empty)
        #expect(store.vehicles.isEmpty)
        // Not undoable: the price he typed last stays remembered.
        #expect(store.lastPrices.gasMilli == 3199)
    }

    @Test func aSeedTakesTheGaragesOrderAndOneDefault() {
        let early = Date(timeIntervalSince1970: 1_000), late = Date(timeIntervalSince1970: 2_000)
        var van = GarageVehicle(vehicle: car("Van"), isDefault: true, createdAt: late, updatedAt: late)
        var camry = GarageVehicle(vehicle: car("Camry"), isDefault: true, createdAt: early, updatedAt: early)
        let two = InMemoryCostsStore(now: { late }, seed: CostsSeed(vehicles: [van, camry]))
        #expect(two.vehicles.map { $0.vehicle.name } == ["Camry", "Van"] as [String])
        #expect(two.vehicles.map { $0.isDefault } == [true, false] as [Bool])
        van.isDefault = false
        camry.isDefault = false
        let none = InMemoryCostsStore(now: { late }, seed: CostsSeed(vehicles: [van, camry]))
        #expect(none.vehicles.map { $0.isDefault } == [true, false] as [Bool])
    }

    @Test func makingOneDefaultClearsTheOthers() {
        let store = makeStore()
        act { store.saveVehicle(car("Van"), makeDefault: false, actionName: CostsWords.addVehicle, undoManager: undo) }
        act { store.saveVehicle(car("Camry"), makeDefault: true, actionName: CostsWords.addVehicle, undoManager: undo) }
        #expect(store.vehicles.map { $0.isDefault } == [false, true] as [Bool])
        act { store.saveVehicle(store.vehicles[0].vehicle, makeDefault: true, actionName: CostsWords.setDefaultVehicle, undoManager: undo) }
        #expect(store.vehicles.map { $0.isDefault } == [true, false] as [Bool])
        #expect(undo.undoActionName == CostsWords.setDefaultVehicle)
        undo.undo()
        #expect(store.vehicles.map { $0.isDefault } == [false, true] as [Bool])
        undo.redo()
        #expect(store.vehicles.map { $0.isDefault } == [true, false] as [Bool])
    }

    @Test func deletingTheDefaultPromotesTheEarliest() {
        let store = makeStore()
        act {
            for name in ["Van", "Camry", "Leaf"] {
                store.saveVehicle(car(name), makeDefault: name == "Leaf", actionName: CostsWords.addVehicle, undoManager: undo)
            }
        }
        act { store.deleteVehicle(id: store.vehicles[2].vehicle.id, actionName: CostsWords.deleteVehicle, undoManager: undo) }
        #expect(store.vehicles.map { $0.vehicle.name } == ["Van", "Camry"] as [String])
        #expect(store.vehicles.map { $0.isDefault } == [true, false] as [Bool])
        undo.undo()
        #expect(store.vehicles.map { $0.isDefault } == [false, false, true] as [Bool])
        let before = store.revision
        store.deleteVehicle(id: UUID(), actionName: CostsWords.deleteVehicle)
        #expect(store.revision == before)
    }

    @Test func aTripWhoseVehicleWasDeletedReadsTheDefault() {
        let store = makeStore()
        let camry = car("Camry"), van = car("Van")
        store.saveVehicle(camry, makeDefault: true, actionName: CostsWords.addVehicle)
        store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle)
        store.setTripCosts(TripCostFields(vehicleID: van.id), for: tripID, actionName: CostsWords.changeVehicle)
        #expect(store.costingVehicle(forTrip: tripID)?.id == van.id)
        store.deleteVehicle(id: van.id, actionName: CostsWords.deleteVehicle)
        #expect(store.costingVehicle(forTrip: tripID)?.id == camry.id)
        // Read, not rewritten: the trip still names the van.
        #expect(store.tripCosts(tripID).vehicleID == van.id)
        store.deleteVehicle(id: camry.id, actionName: CostsWords.deleteVehicle)
        #expect(store.costingVehicle(forTrip: tripID) == nil)
    }

    @Test func roleFromKindAndBack() {
        let kinds: [StopKind] = [.light, .waypoint, .waypoint, .waypoint, .waypoint, .waypoint, .waypoint, .lodging]
        #expect(StopRole.allCases == [.photo, .sight, .food, .fuel, .charge, .rest, .waypoint, .lodging] as [StopRole])
        #expect(StopRole.allCases.map { $0.stopKind } == kinds)
        #expect(StopRole.allCases.map { $0.title }
                == ["Photo", "Sight", "Food", "Fuel", "Charge", "Rest", "Waypoint", "Lodging"] as [String])
        #expect(StopRole.allCases.map { $0.symbol }
                == ["camera", "ticket", "fork.knife", "fuelpump", "ev.charger", "cup.and.saucer", "smallcircle.filled.circle", "bed.double"]
                as [String])
        #expect([StopKind.light, .lodging, .waypoint].map { StopRole.from($0) } == [.photo, .lodging, .waypoint] as [StopRole])
        #expect(StopRole.from(StopRole.photo.stopKind) == .photo)
        #expect(StopRole.allCases.map { $0.rawValue }
                == ["photo", "sight", "food", "fuel", "charge", "rest", "waypoint", "lodging"] as [String])
        // What each role refills: Fuel and Charge only.
        #expect(StopRole.allCases.map { $0.refill } == [nil, nil, nil, .fuel, .charge, nil, nil, nil] as [RefillKind?])
        // A role's refill is its raw value read as a refill: the route a stored raw role takes elsewhere.
        #expect(StopRole.allCases.allSatisfy { $0.refill == RefillKind(rawValue: $0.rawValue) })
    }

    /// An older or unmarked stop is never Fuel or Charge. Neither `from` nor `of` with nothing stored yields one; only a stored
    /// role does, and only while it agrees with the stop's kind.
    @Test func noStopRefillsUnlessMarked() {
        for kind in [StopKind.light, .lodging, .waypoint] {
            #expect(StopRole.from(kind).refill == nil && StopRole.of(kind, stored: nil).refill == nil, "\(kind)")
        }
        #expect(StopRole.of(.waypoint, stored: .charge) == .charge && StopRole.of(.waypoint, stored: .fuel) == .fuel)
        #expect(StopRole.of(.lodging, stored: .charge) == .lodging && StopRole.of(.light, stored: .charge) == .photo)
    }

    @Test func fuelBasisWords() {
        #expect(FuelBasis.allCases.map { $0.title } == ["Combined", "Highway", "Custom"] as [String])
        #expect(FuelBasis.allCases.map { $0.word } == ["combined", "highway", "custom"] as [String])
        // The Vehicle row's Custom basis (R11-4) as TC3a builds it.
        let economy = CostsText.economy(27.5, unit: .gallons, locale: Locale(identifier: "en_US"))
        #expect("\(economy) \(FuelBasis.custom.word)" == "27.5 mpg custom")
    }

    @Test func defaultDwellsAreDesigns() {
        #expect([StopRole.sight, .food, .fuel, .charge, .rest, .waypoint].map { $0.defaultDwellMinutes } == [60, 45, 15, 30, 15, 0] as [Int?])
        #expect(StopRole.photo.defaultDwellMinutes == nil)
        #expect(StopRole.lodging.defaultDwellMinutes == nil)
        #expect(StopRole.allCases.filter { $0.isDwellLocked } == [.waypoint] as [StopRole])
    }

    @Test func drivingLimitConversion() {
        #expect(DrivingLimit(stored: nil) == .minutes(480))
        #expect(DrivingLimit(stored: 0) == .noLimit)
        #expect(DrivingLimit(stored: 300) == .minutes(300))
        #expect(DrivingLimit.noLimit.stored == 0)
        #expect(DrivingLimit.minutes(480).stored == 480)
        for limit in [DrivingLimit.noLimit, .minutes(60), .minutes(480), .minutes(960)] {
            #expect(DrivingLimit(stored: limit.stored) == limit)
        }
        // Outside 2.13's half hours from 1 h to 16 h: the default, never a limit the stepper does not offer.
        for stored in [-30, 30, 45, 975, 990, 100_000] {
            #expect(DrivingLimit(stored: stored) == .minutes(480), "\(stored)")
        }
    }

    @Test func effectiveGradeIsTheTripsElseTheVehicles() {
        let camry = car("Camry"), leaf = car("Leaf", kind: .electric, grade: .electricity)
        #expect(TripCostFields.empty.effectiveGrade(for: camry) == .regular)
        let premium = TripCostFields(fuelGrade: .premium)
        #expect(premium.effectiveGrade(for: camry) == .premium)
        #expect(premium.costingVehicle(camry).fuelGrade == .premium)
        #expect(premium.costingVehicle(camry).id == camry.id)
        // An electric vehicle ignores the trip's grade.
        #expect(premium.effectiveGrade(for: leaf) == .electricity)
        #expect(premium.costingVehicle(leaf) == leaf)
        // Through the store: the trip is costed at premium; the Garage's Camry stays regular.
        let store = makeStore()
        store.saveVehicle(camry, makeDefault: true, actionName: CostsWords.addVehicle)
        store.setTripCosts(premium, for: tripID, actionName: "Fuel Grade")
        #expect(store.costingVehicle(forTrip: tripID)?.fuelGrade == .premium)
        #expect(store.vehicles[0].vehicle.fuelGrade == .regular)
        #expect(store.costingVehicle(forTrip: UUID())?.fuelGrade == .regular)
    }

    @Test func aTripsGradeIsUsedOnlyWhereTheVehicleCanTakeIt() {
        let premium = TripCostFields(fuelGrade: .premium)
        let gas = car("Camry"), diesel = car("Sprinter", kind: .diesel, grade: .diesel)
        let leaf = car("Leaf", kind: .electric, grade: .electricity)
        #expect(premium.effectiveGrade(for: gas) == .premium)
        #expect(premium.effectiveGrade(for: diesel) == .diesel)
        #expect(TripCostFields.empty.effectiveGrade(for: gas) == .regular)
        #expect(TripCostFields.empty.effectiveGrade(for: diesel) == .diesel)
        #expect(premium.effectiveGrade(for: leaf) == .electricity)
        #expect(TripCostFields(fuelGrade: .diesel).effectiveGrade(for: gas) == .regular)
        // The Garage's default becomes a diesel while the trip still says Premium: it is costed on diesel, and the field is not rewritten.
        let store = makeStore()
        store.saveVehicle(gas, makeDefault: true, actionName: CostsWords.addVehicle)
        store.setTripCosts(premium, for: tripID, actionName: "Fuel Grade")
        #expect(store.costingVehicle(forTrip: tripID)?.fuelGrade == .premium)
        store.saveVehicle(diesel, makeDefault: true, actionName: CostsWords.setDefaultVehicle)
        #expect(store.costingVehicle(forTrip: tripID)?.fuelGrade == .diesel)
        #expect(store.tripCosts(tripID).fuelGrade == .premium)
    }

    @Test func aDraftAndASavedTripAreCostedOnTheSameVehicle() {
        let store = makeStore()
        let gas = car("Camry"), diesel = car("Sprinter", kind: .diesel, grade: .diesel)
        store.saveVehicle(gas, makeDefault: true, actionName: CostsWords.addVehicle)
        store.saveVehicle(diesel, makeDefault: false, actionName: CostsWords.addVehicle)
        let drafts = [TripCostFields.empty, TripCostFields(fuelGrade: .premium), TripCostFields(vehicleID: diesel.id, fuelGrade: .premium),
                      TripCostFields(vehicleID: UUID(), fuelGrade: .midgrade)]
        for fields in drafts {
            store.setTripCosts(fields, for: tripID, actionName: "Trip Settings")
            #expect(store.costingVehicle(for: fields) == store.costingVehicle(forTrip: tripID))
        }
        #expect(store.costingVehicle(for: drafts[2])?.fuelGrade == .diesel)
        #expect(store.costingVehicle(for: drafts[3])?.fuelGrade == .midgrade)
    }

    @Test func aSampleContainerOverAnInMemoryLibraryGetsTheInMemoryStoreAndEveryOtherTheSavedOne() throws {
        let render = "com.dwjames.iter.render"
        // `AppContainer.sample` (so `.test`) and the rig's launches (-IterInMemoryStore YES -IterSampleDataEnabled YES) get one.
        #expect(try AppContainer.test().makeCostsStore() is InMemoryCostsStore)
        let rig = try AppContainer.live(options: LaunchOptions(inMemoryStore: true, sampleData: true), bundleID: render, environment: [:])
        #expect(rig.makeCostsStore() is InMemoryCostsStore)
        // Live data, or sample data without the in-memory switch (the real app given only -IterSampleDataEnabled YES keeps his library):
        // the saved store, over the container's own library.
        let live = try AppContainer.live(options: LaunchOptions(inMemoryStore: true), bundleID: render, environment: [:])
        #expect(live.makeCostsStore() is LibraryCostsStore)
        let sampleOnly = try AppContainer.live(options: LaunchOptions(sampleData: true), bundleID: render, environment: [:])
        #expect(sampleOnly.makeCostsStore() is LibraryCostsStore)
    }
}

/// A clock for the store that moves one second per reading, so `createdAt` and `updatedAt` order is deterministic.
final class CostsTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds = CostsPreviewData.montanaNow.timeIntervalSince1970

    func callAsFunction() -> Date {
        lock.withLock {
            seconds += 1
            return Date(timeIntervalSince1970: seconds)
        }
    }
}
