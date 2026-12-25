import Foundation
import Observation
import Testing
import IterCosts
@testable import IterFeatures

/// The undo contract every `CostsStoring` keeps (stated on `CostsStoring`), as checks on ONE store and two windows' undo managers, A and B.
/// Every store's suite runs every check on its own store, by giving `makeStore` a store holding the Montana sample (its trip, its five
/// stops, its Camry as the default), and `deleteTripOrStop`, which deletes a trip or stop from the library behind that store, with no undo
/// manager, as another window would (a suite keeps its library beside the store it makes, to delete through): `CostsUndoWindowsTests` for
/// the in-memory store, the saved store's suite for the saved one. No check needs the store's clock to move: the undo decides on values.
/// Two behaviours follow from the contract and are kept: undoing a Set Default does nothing once another window has deleted the vehicle
/// that was the default before it, and neither does redoing one; and undoing an Add does nothing once another window has added a different
/// vehicle as the default, since that cleared the added vehicle's default flag, a change to it. A vehicle is stored on a grade its kind
/// takes, else the kind's first (electricity for an electric vehicle), on every write, undo and redo.
@MainActor
struct CostsUndoContract {
    enum Check: String, CaseIterable, Sendable {
        case anEditIsUndoneInTheWindowThatMadeItAndSeenInBoth
        case aWriteWithNoManagerJoinsNoWindowsStep
        case aVehicleChangeAndTheGradeItClearsAreOneStep
        case aMultiFieldWriteIsUndoneOverALaterWriteToOneOfItsFields
        case aGroupedStepIsUndoneWholeAndKeepsAnotherWindowsOtherField
        case aDayStartIsItsOwnField
        case aTripUndoKeepsAnotherWindowsLaterFieldAndRedoesItsOwn
        case aTripFieldBothWindowsChangedTakesTheLastUndo
        case aTripFieldBothWindowsChangedTakesTheLastRedoAThenB
        case aTripFieldBothWindowsChangedTakesTheLastRedoBThenA
        case aTripWriteThatChangesNothingRegistersNothing
        case aStopUndoKeepsAnotherWindowsLaterFieldAndRedoesItsOwn
        case aStopFieldBothWindowsChangedTakesTheLastUndo
        case aStopWriteThatChangesNothingRegistersNothing
        case aVehicleUndoKeepsAnotherWindowsLaterFieldAndRedoesItsOwn
        case aVehicleFieldBothWindowsChangedTakesTheLastUndo
        case aVehicleWriteThatChangesNothingRegistersNothing
        case undoingADeleteBringsTheVehicleBackAsItWasDefaultIncluded
        case undoingAnEditToAVehicleAnotherWindowDeletedDoesNothing
        case undoingAnAddKeepsAVehicleAnotherWindowHasChangedSince
        case anUndoThatMovesTheDefaultBackOverridesALaterDefault
        case undoingAnAddThatTookTheDefaultDoesNothingOnceAnotherWindowChangedTheVehicle
        case undoingAnEditThatTookTheDefaultDoesNothingOnceAnotherWindowDeletedTheVehicle
        case undoingASetDefaultWhoseOldDefaultAnotherWindowDeletedMovesNoDate
        case undoingADeleteRestoresTheDefaultThoughTheVehiclePromotedInItsPlaceIsGone
        case undoingAnAddDoesNothingOnceAnotherWindowMadeTheVehicleTheDefault
        case undoingAnAddThatTookTheDefaultDoesNothingOnceAnotherWindowMovedTheDefault
        case undoingASetDefaultDoesNothingOnceAnotherWindowDeletedTheVehicle
        case aRedoOfAnEditThatTookTheDefaultMakesItTheDefaultThoughTheOldDefaultIsGone
        case aVehicleIsStoredOnAGradeItsKindTakes
        case aSaveOfAGradeOverAnotherWindowsKindWritesNothing
        case anUndoOfAGradeOverAnotherWindowsKindDoesNothing
        case aKindAndAGradeOneWriteChangedComeBackTogether
        case anElectricVehicleMadeGasComesBackElectric
        case everyFieldOfEachRecordIsUndoneAndRedone
        case aChargeStopIsStoredWithoutATypedPrice
        case aChargeStopTakesNoPriceBackWhenAnEarlierPriceIsUndone
        case aChargeStopTakesNoPriceBackWhenTwoWindowsUndoAcross
        case anUndoWhoseTripOrStopIsGoneDoesNothing
    }

    let montana = CostsPreviewData.montana()
    let makeStore: (MontanaCosts) -> any CostsStoring
    let deleteTripOrStop: (any CostsStoring, UUID) -> Void
    let windowA = UndoManager()
    let windowB = UndoManager()

    init(makeStore: @escaping (MontanaCosts) -> any CostsStoring, deleteTripOrStop: @escaping (any CostsStoring, UUID) -> Void) {
        self.makeStore = makeStore
        self.deleteTripOrStop = deleteTripOrStop
        windowA.groupsByEvent = false
        windowB.groupsByEvent = false
    }

    var tripID: UUID { montana.trip.id }
    var lodge: UUID { montana.stopIDs[1] }
    var libby: UUID { montana.stopIDs[2] }
    var camry: Vehicle { montana.seed.vehicles[0].vehicle }
    let van = Vehicle(name: "Van", kind: .gas, combinedMPG: 18)
    let truck = Vehicle(name: "Truck", kind: .diesel, fuelGrade: .diesel, combinedMPG: 20)

    func price(_ milli: Int) -> TypedPrice { TypedPrice(milli: milli, setAt: montana.now, grade: .regular) }

    /// The trip's cost model in a window, fed the sample's plan.
    func model(_ store: any CostsStoring, _ manager: UndoManager?) -> TripCostsModel {
        let now = montana.now
        let model = TripCostsModel(tripID: tripID, store: store, regional: .seeded([montana.seededAverage]), now: { now },
                                   timeZone: CostsModelFixture.zone, locale: CostsModelFixture.locale, unit: .miles, undoManager: manager)
        model.update(montana.basis)
        return model
    }

    func trip(_ store: any CostsStoring, _ change: (inout TripCostFields) -> Void) -> TripCostFields {
        var fields = store.tripCosts(tripID)
        change(&fields)
        return fields
    }

    func stop(_ store: any CostsStoring, _ stopID: UUID, _ change: (inout StopCostFields) -> Void) -> StopCostFields {
        var fields = store.stopCosts(stopID)
        change(&fields)
        return fields
    }

    func vehicle(_ store: any CostsStoring, _ id: UUID, _ change: (inout Vehicle) -> Void) throws -> Vehicle {
        var vehicle = try #require(store.vehicles.first { $0.vehicle.id == id }?.vehicle)
        change(&vehicle)
        return vehicle
    }

    func name(_ store: any CostsStoring, _ id: UUID) -> String? { store.vehicles.first { $0.vehicle.id == id }?.vehicle.name }

    func run(_ check: Check) throws {
        let store = makeStore(montana)
        switch check {
        case .anEditIsUndoneInTheWindowThatMadeItAndSeenInBoth: editIsUndoneInItsWindow(store)
        case .aWriteWithNoManagerJoinsNoWindowsStep: noManager(store)
        case .aVehicleChangeAndTheGradeItClearsAreOneStep: vehicleAndGrade(store)
        case .aMultiFieldWriteIsUndoneOverALaterWriteToOneOfItsFields: multiField(store)
        case .aGroupedStepIsUndoneWholeAndKeepsAnotherWindowsOtherField: groupedStep(store)
        case .aDayStartIsItsOwnField: dayStarts(store)
        case .aTripUndoKeepsAnotherWindowsLaterFieldAndRedoesItsOwn: tripKeepsLaterField(store)
        case .aTripFieldBothWindowsChangedTakesTheLastUndo: tripLastUndo(store)
        case .aTripFieldBothWindowsChangedTakesTheLastRedoAThenB: tripLastRedo(store, aFirst: true)
        case .aTripFieldBothWindowsChangedTakesTheLastRedoBThenA: tripLastRedo(store, aFirst: false)
        case .aTripWriteThatChangesNothingRegistersNothing: tripNoChange(store)
        case .aStopUndoKeepsAnotherWindowsLaterFieldAndRedoesItsOwn: stopKeepsLaterField(store)
        case .aStopFieldBothWindowsChangedTakesTheLastUndo: stopLastUndo(store)
        case .aStopWriteThatChangesNothingRegistersNothing: stopNoChange(store)
        case .aVehicleUndoKeepsAnotherWindowsLaterFieldAndRedoesItsOwn: try vehicleKeepsLaterField(store)
        case .aVehicleFieldBothWindowsChangedTakesTheLastUndo: try vehicleLastUndo(store)
        case .aVehicleWriteThatChangesNothingRegistersNothing: vehicleNoChange(store)
        case .undoingADeleteBringsTheVehicleBackAsItWasDefaultIncluded: undoDelete(store)
        case .undoingAnEditToAVehicleAnotherWindowDeletedDoesNothing: try undoEditOfDeleted(store)
        case .undoingAnAddKeepsAVehicleAnotherWindowHasChangedSince: try undoAddOfChanged(store)
        case .anUndoThatMovesTheDefaultBackOverridesALaterDefault: defaultGoesBack(store)
        case .undoingAnAddThatTookTheDefaultDoesNothingOnceAnotherWindowChangedTheVehicle: try undoDefaultAddOfChanged(store)
        case .undoingAnEditThatTookTheDefaultDoesNothingOnceAnotherWindowDeletedTheVehicle: try undoDefaultEditOfDeleted(store)
        case .undoingASetDefaultWhoseOldDefaultAnotherWindowDeletedMovesNoDate: undoSetDefaultOfDeleted(store)
        case .undoingADeleteRestoresTheDefaultThoughTheVehiclePromotedInItsPlaceIsGone: undoDeleteAfterPromotedGone(store)
        case .undoingAnAddDoesNothingOnceAnotherWindowMadeTheVehicleTheDefault: undoAddOfMadeDefault(store)
        case .undoingAnAddThatTookTheDefaultDoesNothingOnceAnotherWindowMovedTheDefault: undoDefaultAddOfMovedDefault(store)
        case .undoingASetDefaultDoesNothingOnceAnotherWindowDeletedTheVehicle: undoSetDefaultOfDeletedVehicle(store)
        case .aRedoOfAnEditThatTookTheDefaultMakesItTheDefaultThoughTheOldDefaultIsGone: try redoDefaultEditAfterOldDefaultGone(store)
        case .aVehicleIsStoredOnAGradeItsKindTakes: gradeKeptToKind(store)
        case .aSaveOfAGradeOverAnotherWindowsKindWritesNothing: try gradeSavedOverKind(store)
        case .anUndoOfAGradeOverAnotherWindowsKindDoesNothing: try gradeUndoneOverKind(store)
        case .aKindAndAGradeOneWriteChangedComeBackTogether: try kindAndGradeTogether(store)
        case .anElectricVehicleMadeGasComesBackElectric: electricMadeGas(store)
        case .everyFieldOfEachRecordIsUndoneAndRedone: try everyField(store)
        case .aChargeStopIsStoredWithoutATypedPrice: chargeStored(store)
        case .aChargeStopTakesNoPriceBackWhenAnEarlierPriceIsUndone: chargeAfterPriceUndone(store)
        case .aChargeStopTakesNoPriceBackWhenTwoWindowsUndoAcross: chargeAfterCrossedUndos(store)
        case .anUndoWhoseTripOrStopIsGoneDoesNothing: undoOfGoneRecords(store)
        }
    }

    // MARK: Which window

    func editIsUndoneInItsWindow(_ store: any CostsStoring) {
        let a = model(store, windowA), b = model(store, windowB)
        let told = CostsUndoFlag()
        withObservationTracking { _ = store.revision } onChange: { told.set() }
        costsStep(windowA) { _ = a.setYourPrice("3.199") }
        #expect(told.isSet, "every window's model watches the one store")
        #expect(windowA.canUndo && windowA.undoActionName == "Change Gas Price")
        #expect(!windowB.canUndo, "never on the other window's stack")
        b.refresh()
        #expect(b.bar == a.bar && store.tripCosts(tripID).gasPrice?.milli == 3199)
        let untold = CostsUndoFlag()
        withObservationTracking { _ = store.revision } onChange: { untold.set() }
        windowA.undo()
        #expect(untold.isSet && store.tripCosts(tripID).gasPrice == nil)
        a.refresh()
        b.refresh()
        #expect(b.bar == a.bar && windowA.canRedo && !windowB.canRedo)
    }

    func noManager(_ store: any CostsStoring) {
        let a = model(store, windowA), plain = model(store, nil)
        // A writes first, so a store that kept the last manager it was given would be holding A's.
        costsStep(windowA) { _ = a.setYourPrice("3.199") }
        // A step open on A while a model with no manager writes: nothing of the write may land on A, so none of A's Undos takes it back.
        costsStep(windowA) { _ = plain.setBasis(.highway) }
        while windowA.canUndo { windowA.undo() }
        #expect(store.tripCosts(tripID).fuelBasis == .highway && store.tripCosts(tripID).gasPrice == nil && !windowB.canUndo)
    }

    func vehicleAndGrade(_ store: any CostsStoring) {
        let a = model(store, windowA)
        store.setTripCosts(TripCostFields(fuelGrade: .premium), for: tripID, actionName: "Fuel Grade", undoManager: nil)
        store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        costsStep(windowA) { a.setVehicle(van.id) }
        #expect(store.tripCosts(tripID) == TripCostFields(vehicleID: van.id))
        windowA.undo()
        #expect(store.tripCosts(tripID) == TripCostFields(fuelGrade: .premium), "the vehicle and the grade it cleared, in one undo")
    }

    // MARK: Fields changed together, and per-day starts

    func multiField(_ store: any CostsStoring) {
        let a = model(store, windowA)
        store.setTripCosts(TripCostFields(fuelGrade: .premium), for: tripID, actionName: "Fuel Grade", undoManager: nil)
        store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        costsStep(windowA) { a.setVehicle(van.id) }
        costsStep(windowB) {
            store.setTripCosts(trip(store) { $0.fuelGrade = .midgrade }, for: tripID, actionName: "Fuel Grade", undoManager: windowB)
        }
        windowA.undo()
        // A's one write changed the vehicle and the grade, so both go back: B's Midgrade, written since, is lost (the last undo wins).
        #expect(store.tripCosts(tripID) == TripCostFields(fuelGrade: .premium))
    }

    func groupedStep(_ store: any CostsStoring) {
        let libbyBefore = store.stopCosts(libby)
        costsStep(windowA) {
            store.setTripCosts(trip(store) { $0.gasPrice = price(3199); $0.nightlyBudgetCents = 20_000 }, for: tripID,
                               actionName: "Trip Settings", undoManager: windowA)
            store.setStopCosts(stop(store, libby) { $0.fuelPrice = price(3099) }, for: libby, actionName: "Trip Settings", undoManager: windowA)
        }
        costsStep(windowB) {
            store.setTripCosts(trip(store) { $0.nightlyBudgetCents = 25_000; $0.fuelBasis = .highway }, for: tripID,
                               actionName: "Trip Settings", undoManager: windowB)
        }
        windowA.undo()
        #expect(store.tripCosts(tripID) == TripCostFields(fuelBasis: .highway), "A's price and budget back; B's basis stays")
        #expect(store.stopCosts(libby) == libbyBefore, "the whole step is undone together")
    }

    func dayStarts(_ store: any CostsStoring) {
        store.setTripCosts(TripCostFields(dayStartOverrides: [3: 300]), for: tripID, actionName: "Trip Settings", undoManager: nil)
        costsStep(windowA) {
            store.setTripCosts(TripCostFields(dayStartOverrides: [2: 420]), for: tripID, actionName: "Trip Settings", undoManager: windowA)
        }
        costsStep(windowB) {
            store.setTripCosts(trip(store) { $0.dayStartOverrides[5] = 360 }, for: tripID, actionName: "Trip Settings", undoManager: windowB)
        }
        windowA.undo()
        #expect(store.tripCosts(tripID).dayStartOverrides == [3: 300, 5: 360], "day 2 removed, day 3 back, B's day 5 kept")
        windowA.redo()
        #expect(store.tripCosts(tripID).dayStartOverrides == [2: 420, 5: 360], "A's day 2 again, day 3 gone again, day 5 kept")
    }

    // MARK: A trip's record

    func tripKeepsLaterField(_ store: any CostsStoring) {
        let a = model(store, windowA), b = model(store, windowB)
        costsStep(windowA) { _ = a.setYourPrice("3.199") }
        costsStep(windowB) { _ = b.setBasis(.highway) }
        windowA.undo()
        #expect(store.tripCosts(tripID).gasPrice == nil && store.tripCosts(tripID).fuelBasis == .highway)
        windowA.redo()
        #expect(store.tripCosts(tripID).gasPrice?.milli == 3199 && store.tripCosts(tripID).fuelBasis == .highway)
    }

    func tripLastUndo(_ store: any CostsStoring) {
        let a = model(store, windowA), b = model(store, windowB)
        costsStep(windowA) { _ = a.setYourPrice("3.199") }
        costsStep(windowB) { _ = b.setYourPrice("3.299") }
        windowA.undo()
        #expect(store.tripCosts(tripID).gasPrice == nil, "A's undo: the price as it was before A's write")
        windowB.undo()
        #expect(store.tripCosts(tripID).gasPrice?.milli == 3199, "B's undo: the price as it was before B's write")
    }

    func tripLastRedo(_ store: any CostsStoring, aFirst: Bool) {
        let a = model(store, windowA), b = model(store, windowB)
        costsStep(windowA) { _ = a.setYourPrice("3.199") }
        costsStep(windowB) { _ = b.setYourPrice("3.299") }
        windowA.undo()
        windowB.undo()
        let order = aFirst ? [windowA, windowB] : [windowB, windowA]
        for window in order { window.redo() }
        // A redo puts back its own write's value, so the last redo's own price stands, whichever window redoes last.
        #expect(store.tripCosts(tripID).gasPrice?.milli == (aFirst ? 3299 : 3199))
    }

    func tripNoChange(_ store: any CostsStoring) {
        let revision = store.revision
        store.setTripCosts(store.tripCosts(tripID), for: tripID, actionName: "Fuel Grade", undoManager: windowA)
        store.setTripCosts(store.tripCosts(tripID), for: tripID, actionName: "Fuel Grade", undoManager: windowB)
        #expect(store.revision == revision && !windowA.canUndo && !windowB.canUndo)
    }

    // MARK: A stop's record

    func stopKeepsLaterField(_ store: any CostsStoring) {
        let before = store.stopCosts(libby)
        costsStep(windowA) { store.setStopCosts(stop(store, libby) { $0.fuelPrice = price(3199) }, for: libby, actionName: "Price Here", undoManager: windowA) }
        costsStep(windowB) { store.setStopCosts(stop(store, libby) { $0.isSkipped = true }, for: libby, actionName: "Skip", undoManager: windowB) }
        windowA.undo()
        var expected = before
        expected.isSkipped = true
        #expect(store.stopCosts(libby) == expected)
        windowA.redo()
        expected.fuelPrice = price(3199)
        #expect(store.stopCosts(libby) == expected)
    }

    func stopLastUndo(_ store: any CostsStoring) {
        costsStep(windowA) { store.setStopCosts(stop(store, libby) { $0.fuelPrice = price(3199) }, for: libby, actionName: "Price Here", undoManager: windowA) }
        costsStep(windowB) { store.setStopCosts(stop(store, libby) { $0.fuelPrice = price(3299) }, for: libby, actionName: "Price Here", undoManager: windowB) }
        windowA.undo()
        #expect(store.stopCosts(libby).fuelPrice == nil)
        windowB.undo()
        #expect(store.stopCosts(libby).fuelPrice == price(3199))
    }

    func stopNoChange(_ store: any CostsStoring) {
        let revision = store.revision
        store.setStopCosts(store.stopCosts(libby), for: libby, actionName: "Kind", undoManager: windowA)
        store.setStopCosts(store.stopCosts(libby), for: libby, actionName: "Kind", undoManager: windowB)
        #expect(store.revision == revision && !windowA.canUndo && !windowB.canUndo)
    }

    // MARK: A vehicle

    func vehicleKeepsLaterField(_ store: any CostsStoring) throws {
        let renamed = try vehicle(store, camry.id) { $0.name = "Daily" }
        costsStep(windowA) { store.saveVehicle(renamed, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowA) }
        let tank = try vehicle(store, camry.id) { $0.tankGallons = 13.2 }
        costsStep(windowB) { store.saveVehicle(tank, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowB) }
        windowA.undo()
        #expect(name(store, camry.id) == camry.name && store.vehicles.first?.vehicle.tankGallons == 13.2)
        windowA.redo()
        #expect(name(store, camry.id) == "Daily" && store.vehicles.first?.vehicle.tankGallons == 13.2 && store.vehicles.first?.isDefault == true)
    }

    func vehicleLastUndo(_ store: any CostsStoring) throws {
        let one = try vehicle(store, camry.id) { $0.name = "One" }
        costsStep(windowA) { store.saveVehicle(one, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowA) }
        let two = try vehicle(store, camry.id) { $0.name = "Two" }
        costsStep(windowB) { store.saveVehicle(two, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowB) }
        windowA.undo()
        #expect(name(store, camry.id) == camry.name)
        windowB.undo()
        #expect(name(store, camry.id) == "One")
    }

    func vehicleNoChange(_ store: any CostsStoring) {
        let revision = store.revision
        store.saveVehicle(camry, makeDefault: true, actionName: CostsWords.editVehicle, undoManager: windowA)
        store.deleteVehicle(id: UUID(), actionName: CostsWords.deleteVehicle, undoManager: windowB)
        #expect(store.revision == revision && !windowA.canUndo && !windowB.canUndo, "the same vehicle saved again is not a write")
    }

    func undoDelete(_ store: any CostsStoring) {
        costsStep(windowB) { store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: windowB) }
        costsStep(windowA) { store.deleteVehicle(id: camry.id, actionName: CostsWords.deleteVehicle, undoManager: windowA) }
        let promoted = store.vehicles.map { $0.isDefault }
        #expect(store.vehicles.map { $0.vehicle.name } == ["Van"] && promoted == [true])
        windowA.undo()
        let names = store.vehicles.map { $0.vehicle.name }, defaults = store.vehicles.map { $0.isDefault }
        #expect(names == [camry.name, "Van"] && defaults == [true, false], "back in its place, the default again; B's Van stays")
    }

    func undoEditOfDeleted(_ store: any CostsStoring) throws {
        store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        let renamed = try vehicle(store, van.id) { $0.name = "Camper" }
        costsStep(windowA) { store.saveVehicle(renamed, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowA) }
        costsStep(windowB) { store.deleteVehicle(id: van.id, actionName: CostsWords.deleteVehicle, undoManager: windowB) }
        let revision = store.revision
        windowA.undo()
        #expect(store.vehicles.map { $0.vehicle.id } == [camry.id] && store.revision == revision, "the Van stays deleted")
        #expect(!windowA.canRedo, "nothing was written, so no redo was registered")
    }

    func undoAddOfChanged(_ store: any CostsStoring) throws {
        costsStep(windowA) { store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: windowA) }
        let tank = try vehicle(store, van.id) { $0.tankGallons = 25 }
        costsStep(windowB) { store.saveVehicle(tank, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowB) }
        windowA.undo()
        #expect(store.vehicles.map { $0.vehicle.name } == [camry.name, "Van"], "B's later edit is not thrown away")
        #expect(!windowA.canRedo, "nothing was written, so no redo was registered")
        windowB.undo()
        #expect(store.vehicles.last?.vehicle == van, "B's own undo still takes back B's edit")
    }

    func defaultGoesBack(_ store: any CostsStoring) {
        store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        store.saveVehicle(truck, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        costsStep(windowA) { store.deleteVehicle(id: camry.id, actionName: CostsWords.deleteVehicle, undoManager: windowA) }
        costsStep(windowB) { store.saveVehicle(truck, makeDefault: true, actionName: CostsWords.setDefaultVehicle, undoManager: windowB) }
        windowA.undo()
        // A's delete moved the default (to the Van), so its undo moves it back to the Camry, over B's later Truck: the last undo wins.
        let defaults = store.vehicles.filter { $0.isDefault }.map { $0.vehicle.name }
        #expect(defaults == [camry.name])
    }

    /// A adds the Van as the default; B sets its tank (it stays the default); A undoes. The add's undo does nothing, default included.
    func undoDefaultAddOfChanged(_ store: any CostsStoring) throws {
        costsStep(windowA) { store.saveVehicle(van, makeDefault: true, actionName: CostsWords.addVehicle, undoManager: windowA) }
        let tank = try vehicle(store, van.id) { $0.tankGallons = 25 }
        costsStep(windowB) { store.saveVehicle(tank, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowB) }
        let revision = store.revision, kept = store.vehicles
        windowA.undo()
        #expect(store.vehicles == kept && store.revision == revision, "the Van stays, and stays the default")
        #expect(!windowA.canRedo, "nothing was written, so no redo was registered")
    }

    /// The Truck is the default. A renames the Van and makes it the default; B deletes it, so the default goes to the earliest, the
    /// Camry; A undoes. The edit's undo does nothing: the default does not go back to the Truck.
    func undoDefaultEditOfDeleted(_ store: any CostsStoring) throws {
        store.saveVehicle(truck, makeDefault: true, actionName: CostsWords.addVehicle, undoManager: nil)
        store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        let camper = try vehicle(store, van.id) { $0.name = "Camper" }
        costsStep(windowA) { store.saveVehicle(camper, makeDefault: true, actionName: CostsWords.editVehicle, undoManager: windowA) }
        costsStep(windowB) { store.deleteVehicle(id: van.id, actionName: CostsWords.deleteVehicle, undoManager: windowB) }
        let revision = store.revision, kept = store.vehicles
        windowA.undo()
        #expect(store.vehicles == kept && store.revision == revision, "the Camper stays deleted, and the Camry stays the default")
        #expect(!windowA.canRedo, "nothing was written, so no redo was registered")
    }

    /// The Van is the default. A sets the Camry as the default (its date moves); B deletes the Van; A undoes. The old default is gone,
    /// so the Camry stays the default, and putting back its date alone would be a change he cannot see: nothing is written.
    func undoSetDefaultOfDeleted(_ store: any CostsStoring) {
        store.saveVehicle(van, makeDefault: true, actionName: CostsWords.addVehicle, undoManager: nil)
        costsStep(windowA) { store.saveVehicle(camry, makeDefault: true, actionName: CostsWords.setDefaultVehicle, undoManager: windowA) }
        costsStep(windowB) { store.deleteVehicle(id: van.id, actionName: CostsWords.deleteVehicle, undoManager: windowB) }
        let revision = store.revision, kept = store.vehicles
        windowA.undo()
        #expect(store.vehicles == kept && store.revision == revision, "no date moved")
        #expect(!windowA.canRedo, "nothing was written, so no redo was registered")
    }

    /// A deletes the Camry, the default, so the Van takes the default; B deletes the Van; A undoes. The Van's only change in A's write
    /// was the default flag, so its being gone does not stop the Camry coming back as the default.
    func undoDeleteAfterPromotedGone(_ store: any CostsStoring) {
        store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        store.saveVehicle(truck, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        costsStep(windowA) { store.deleteVehicle(id: camry.id, actionName: CostsWords.deleteVehicle, undoManager: windowA) }
        costsStep(windowB) { store.deleteVehicle(id: van.id, actionName: CostsWords.deleteVehicle, undoManager: windowB) }
        windowA.undo()
        #expect(store.vehicles.map { $0.vehicle.name } == [camry.name, "Truck"] && store.vehicles.map(\.isDefault) == [true, false])
    }

    /// A adds the Van; B makes it the default; A undoes. B's Set Default is a change to the Van, so the add's undo does nothing.
    func undoAddOfMadeDefault(_ store: any CostsStoring) {
        costsStep(windowA) { store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: windowA) }
        costsStep(windowB) { store.saveVehicle(van, makeDefault: true, actionName: CostsWords.setDefaultVehicle, undoManager: windowB) }
        let revision = store.revision, kept = store.vehicles
        windowA.undo()
        #expect(store.vehicles == kept && store.revision == revision, "the Van stays, and stays the default")
        #expect(!windowA.canRedo, "nothing was written, so no redo was registered")
    }

    /// A adds the Van as the default; B makes the Camry the default again; A undoes. Moving the default off the Van is a change to the
    /// Van, so the add's undo does nothing.
    func undoDefaultAddOfMovedDefault(_ store: any CostsStoring) {
        costsStep(windowA) { store.saveVehicle(van, makeDefault: true, actionName: CostsWords.addVehicle, undoManager: windowA) }
        costsStep(windowB) { store.saveVehicle(camry, makeDefault: true, actionName: CostsWords.setDefaultVehicle, undoManager: windowB) }
        let revision = store.revision, kept = store.vehicles
        windowA.undo()
        #expect(store.vehicles == kept && store.revision == revision, "the Van stays, and the Camry stays the default")
        #expect(!windowA.canRedo, "nothing was written, so no redo was registered")
    }

    /// The Truck is the default. A makes the Van the default (its fields unchanged); B deletes it, so the default goes to the earliest,
    /// the Camry; A undoes. The Set Default's undo does nothing: the default does not go back to the Truck.
    func undoSetDefaultOfDeletedVehicle(_ store: any CostsStoring) {
        store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        store.saveVehicle(truck, makeDefault: true, actionName: CostsWords.addVehicle, undoManager: nil)
        costsStep(windowA) { store.saveVehicle(van, makeDefault: true, actionName: CostsWords.setDefaultVehicle, undoManager: windowA) }
        costsStep(windowB) { store.deleteVehicle(id: van.id, actionName: CostsWords.deleteVehicle, undoManager: windowB) }
        let revision = store.revision, kept = store.vehicles
        windowA.undo()
        #expect(store.vehicles == kept && store.revision == revision, "the Van stays deleted, and the Camry stays the default")
        #expect(!windowA.canRedo, "nothing was written, so no redo was registered")
    }

    /// The Truck is the default. A renames the Van "Camper" and makes it the default, then undoes; B deletes the Truck, so the Camry takes
    /// the default; A redoes. The redo puts back its own write, the default included: the Camper is the default.
    func redoDefaultEditAfterOldDefaultGone(_ store: any CostsStoring) throws {
        store.saveVehicle(truck, makeDefault: true, actionName: CostsWords.addVehicle, undoManager: nil)
        store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        let camper = try vehicle(store, van.id) { $0.name = "Camper" }
        costsStep(windowA) { store.saveVehicle(camper, makeDefault: true, actionName: CostsWords.editVehicle, undoManager: windowA) }
        windowA.undo()
        costsStep(windowB) { store.deleteVehicle(id: truck.id, actionName: CostsWords.deleteVehicle, undoManager: windowB) }
        windowA.redo()
        #expect(store.vehicles.map { $0.vehicle.name } == [camry.name, "Camper"] && store.vehicles.map(\.isDefault) == [false, true])
    }

    // MARK: A vehicle's grade is one its kind takes

    /// Each is stored on a grade its kind takes: a Diesel on Premium on Diesel, a Hybrid on Diesel on Regular, an Electric on Premium on
    /// electricity.
    func gradeKeptToKind(_ store: any CostsStoring) {
        let cases: [(Vehicle.Kind, Vehicle.FuelGrade, Vehicle.FuelGrade)] = [(.diesel, .premium, .diesel), (.hybrid, .diesel, .regular),
                                                                              (.electric, .premium, .electricity)]
        for (kind, grade, kept) in cases {
            var car = van
            car.kind = kind
            car.fuelGrade = grade
            store.saveVehicle(car, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: nil)
            #expect(store.vehicles.first { $0.vehicle.id == van.id }?.vehicle.fuelGrade == kept, "\(kind) on \(grade)")
        }
    }

    /// B makes the Camry a Diesel; A, whose form opened on it as Gas, saves Premium onto it (its one change, onto the vehicle as it stands).
    /// That is a Diesel on Premium, which is stored as the Diesel on Diesel that stands: nothing is written and no step registered.
    func gradeSavedOverKind(_ store: any CostsStoring) throws {
        let diesel = try vehicle(store, camry.id) { $0.kind = .diesel; $0.fuelGrade = .diesel }
        costsStep(windowB) { store.saveVehicle(diesel, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowB) }
        let premium = try vehicle(store, camry.id) { $0.fuelGrade = .premium }
        let revision = store.revision, kept = store.vehicles
        costsStep(windowA) { store.saveVehicle(premium, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowA) }
        #expect(store.vehicles == kept && store.revision == revision, "a Diesel stays on Diesel")
        #expect(windowA.undoActionName.isEmpty, "no step")
    }

    /// A puts the Camry on Premium; B makes it a Diesel; A undoes. Regular back on a Diesel is stored as Diesel, which stands: nothing is
    /// written and no redo registered.
    func gradeUndoneOverKind(_ store: any CostsStoring) throws {
        let premium = try vehicle(store, camry.id) { $0.fuelGrade = .premium }
        costsStep(windowA) { store.saveVehicle(premium, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowA) }
        let diesel = try vehicle(store, camry.id) { $0.kind = .diesel; $0.fuelGrade = .diesel }
        costsStep(windowB) { store.saveVehicle(diesel, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowB) }
        let revision = store.revision, kept = store.vehicles
        windowA.undo()
        #expect(store.vehicles == kept && store.revision == revision, "a Diesel stays on Diesel")
        #expect(!windowA.canRedo, "nothing was written, so no redo was registered")
    }

    /// One write that changed both the kind and the grade goes back whole: the Camry on Premium made Electric comes back Gas on Premium,
    /// and the redo makes it Electric on electricity again.
    func kindAndGradeTogether(_ store: any CostsStoring) throws {
        let premium = try vehicle(store, camry.id) { $0.fuelGrade = .premium }
        store.saveVehicle(premium, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: nil)
        let electric = try vehicle(store, camry.id) { $0.kind = .electric; $0.fuelGrade = .electricity; $0.kWhPer100Miles = 25 }
        costsStep(windowA) { store.saveVehicle(electric, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowA) }
        windowA.undo()
        #expect(store.vehicles.first?.vehicle == premium)
        windowA.redo()
        #expect(store.vehicles.first?.vehicle == electric)
    }

    /// An Electric made Gas on Regular in one window comes back Electric on electricity when that window undoes.
    func electricMadeGas(_ store: any CostsStoring) {
        let leaf = Vehicle(name: "Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 30)
        store.saveVehicle(leaf, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: nil)
        var gas = leaf
        gas.kind = .gas
        gas.fuelGrade = .regular
        gas.combinedMPG = 30
        costsStep(windowA) { store.saveVehicle(gas, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowA) }
        #expect(store.vehicles.last?.vehicle == gas)
        windowA.undo()
        #expect(store.vehicles.last?.vehicle == leaf)
    }

    // MARK: A Charge stop holds no typed price

    /// A Charge stop holds no typed price, whoever writes it and whichever undo or redo lands on it.
    func chargeStored(_ store: any CostsStoring) {
        let before = store.stopCosts(libby)
        costsStep(windowA) {
            store.setStopCosts(StopCostFields(role: .charge, fuelPrice: price(3199)), for: libby, actionName: "Kind", undoManager: windowA)
        }
        #expect(store.stopCosts(libby) == StopCostFields(role: .charge), "stored without the price")
        windowA.undo()
        #expect(store.stopCosts(libby) == before)
    }

    /// A types a price; B makes the stop Charge, which clears it; A undoes its price.
    func chargeAfterPriceUndone(_ store: any CostsStoring) {
        store.setStopCosts(StopCostFields(role: .fuel, fuelPrice: price(3099)), for: libby, actionName: "Price Here", undoManager: nil)
        costsStep(windowA) {
            store.setStopCosts(stop(store, libby) { $0.fuelPrice = price(3199) }, for: libby, actionName: "Price Here", undoManager: windowA)
        }
        costsStep(windowB) {
            store.setStopCosts(stop(store, libby) { $0.role = .charge; $0.fuelPrice = nil }, for: libby, actionName: "Kind", undoManager: windowB)
        }
        let revision = store.revision
        windowA.undo()
        // A's undo would put back $3.099 on a Charge stop: the store keeps none, so it writes nothing and leaves A no redo.
        #expect(store.stopCosts(libby) == StopCostFields(role: .charge) && store.revision == revision)
        #expect(!windowA.canUndo && !windowA.canRedo, "A's stacks are left empty, with no step that does nothing")
        windowB.undo()
        #expect(store.stopCosts(libby) == StopCostFields(role: .fuel, fuelPrice: price(3199)), "B's undo restores what B's write replaced")
        windowB.redo()
        #expect(store.stopCosts(libby) == StopCostFields(role: .charge))
        store.setStopCosts(stop(store, libby) { $0.role = .fuel }, for: libby, actionName: "Kind", undoManager: nil)
        #expect(store.stopCosts(libby).fuelPrice == nil, "a later Charge to Fuel shows no price")
    }

    /// A makes a priced Fuel stop Charge; B makes it Fuel again (role only); A undoes; B undoes.
    func chargeAfterCrossedUndos(_ store: any CostsStoring) {
        store.setStopCosts(StopCostFields(role: .fuel, fuelPrice: price(3199)), for: libby, actionName: "Price Here", undoManager: nil)
        costsStep(windowA) {
            store.setStopCosts(stop(store, libby) { $0.role = .charge; $0.fuelPrice = nil }, for: libby, actionName: "Kind", undoManager: windowA)
        }
        costsStep(windowB) {
            store.setStopCosts(stop(store, libby) { $0.role = .fuel }, for: libby, actionName: "Kind", undoManager: windowB)
        }
        windowA.undo()
        #expect(store.stopCosts(libby) == StopCostFields(role: .fuel, fuelPrice: price(3199)))
        windowB.undo()
        // B's undo makes the stop Charge again; the price A's undo put back does not stay on it.
        #expect(store.stopCosts(libby) == StopCostFields(role: .charge))
        #expect(windowA.canRedo && windowB.canRedo, "both undos wrote, so both redos are there")
        windowB.redo()
        #expect(store.stopCosts(libby) == StopCostFields(role: .fuel), "a later Charge to Fuel shows no price")
        windowA.redo()
        #expect(store.stopCosts(libby) == StopCostFields(role: .charge))
    }

    // MARK: A trip or stop that is gone

    /// A types a trip price and a price at Libby; the trip and the stop are then deleted; A undoes both. Nothing is written onto a trip
    /// or stop that is gone, and no redo is registered.
    func undoOfGoneRecords(_ store: any CostsStoring) {
        let a = model(store, windowA)
        costsStep(windowA) { _ = a.setYourPrice("3.199") }
        costsStep(windowA) {
            store.setStopCosts(stop(store, libby) { $0.fuelPrice = price(3099) }, for: libby, actionName: "Price Here", undoManager: windowA)
        }
        #expect(store.tripCosts(tripID).gasPrice?.milli == 3199 && store.stopCosts(libby).fuelPrice == price(3099) && windowA.canUndo,
                "both prices were written")
        deleteTripOrStop(store, libby)
        deleteTripOrStop(store, tripID)
        #expect(store.tripCosts(tripID) == .empty && store.stopCosts(libby) == .empty, "the trip and the stop are gone")
        let revision = store.revision
        windowA.undo()
        windowA.undo()
        #expect(store.revision == revision && store.tripCosts(tripID) == .empty && store.stopCosts(libby) == .empty)
        #expect(!windowA.canRedo, "nothing was written, so no redo was registered")
    }

    // MARK: Every field

    func everyField(_ store: any CostsStoring) throws {
        let tripBefore = store.tripCosts(tripID), lodgeBefore = store.stopCosts(lodge)
        let trip = TripCostFields(vehicleID: camry.id, fuelBasis: .custom, customMPG: 27.5, fuelGrade: .premium, gasPrice: price(3199),
                                  electricityPriceMilli: 160, dayStartMinutes: 420, dayStartOverrides: [1: 360], drivingLimitMinutes: 600,
                                  latestArrivalMinutes: 1_200, transferTimingDefault: .eveningBefore, nightlyBudgetCents: 20_000,
                                  fuelReservePercent: 17, avoidTolls: true, avoidHighways: true)
        let stay = StopCostFields(role: .lodging, isSkipped: true, stayNights: 2, stayTotalCents: 27_900, stayURL: "https://example.com/stay",
                                  stayConfirmation: "ABC123", stayNotes: "Late check-in", stayMapItemID: "I1234", fuelPrice: price(3199))
        costsStep(windowA) {
            store.setTripCosts(trip, for: tripID, actionName: "Trip Settings", undoManager: windowA)
            store.setStopCosts(stay, for: lodge, actionName: "Edit Stay", undoManager: windowA)
        }
        let everything = Vehicle(id: camry.id, name: "All", year: 2020, make: "M", model: "X", trim: "T", kind: .diesel, fuelGrade: .diesel,
                                 cityMPG: 20, highwayMPG: 30, combinedMPG: 24, kWhPer100Miles: 30, rangeMiles: 40, tankGallons: 20, epaID: 1)
        costsStep(windowA) { store.saveVehicle(everything, makeDefault: false, actionName: CostsWords.editVehicle, undoManager: windowA) }
        windowA.undo()
        #expect(store.vehicles.first?.vehicle == camry)
        windowA.undo()
        #expect(store.tripCosts(tripID) == tripBefore && store.stopCosts(lodge) == lodgeBefore)
        windowA.redo()
        windowA.redo()
        #expect(store.tripCosts(tripID) == trip && store.stopCosts(lodge) == stay && store.vehicles.first?.vehicle == everything)
    }
}

/// Set once from an observation's change handler, read on the test's actor.
final class CostsUndoFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}
