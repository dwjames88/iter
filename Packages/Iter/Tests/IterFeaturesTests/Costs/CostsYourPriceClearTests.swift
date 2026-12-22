import Foundation
import Testing
import IterCosts
@testable import IterFeatures

/// Your price in the Costs bar and Summary, emptied (DESIGN 4.6, 6.6): an emptied field clears the price it edits, for the trip's vehicle,
/// gas or electricity, by the same path as `clearYourPrice()`; after that the drives read exactly as on a trip with no price typed, and
/// one Undo puts the price and the figures back. The Montana sample, with its cost model written to directly, as the bar writes.
@MainActor
@Suite struct CostsYourPriceClearTests {
    let montana = CostsPreviewData.montana()
    var tripID: UUID { montana.trip.id }
    let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)

    /// The sample with an electric vehicle and, when given, its typed price per kWh.
    func electricStore(priceMilli: Int?) -> InMemoryCostsStore {
        CostsModelFixture.store(montana, seed: CostsSeed(trips: [tripID: TripCostFields(electricityPriceMilli: priceMilli)],
                                                         stops: montana.seed.stops, vehicles: CostsModelFixture.garage(ev, at: montana.typedAt)))
    }

    /// A window's manager that leaves grouping to the caller, as each test makes one user action one step.
    func windowUndo() -> UndoManager {
        let undo = UndoManager()
        undo.groupsByEvent = false
        return undo
    }

    @Test func anEmptiedElectricPriceIsClearedAndTheDrivesReadAsWithNone() throws {
        let undo = windowUndo()
        let store = electricStore(priceMilli: 160), model = CostsModelFixture.model(montana, store: store)
        model.undoManager = undo
        let none = CostsModelFixture.model(montana, store: electricStore(priceMilli: nil))
        #expect(model.bar?.fuel.value == "$20.05" && model.driveFuel[0].fuelLine == "43.8 kWh · $7.01 at $0.160")
        // Spaces only, as an emptied field sends: one step that clears the kWh price.
        costsStep(undo) { #expect(model.setYourPrice("  ") == .saved) }
        #expect(store.tripCosts(tripID).electricityPriceMilli == nil && undo.undoActionName == "Change Electricity Price")
        // Every figure is the one an electric trip with no price typed shows, and these are its words.
        #expect(model.bar == none.bar && model.driveFuel == none.driveFuel && model.summary == none.summary)
        #expect(model.bar?.fuel.value == "–" && model.bar?.total.value == "–")
        #expect(model.driveFuel[0].fuelLine == "43.8 kWh · no price")
        #expect(model.bar?.yourPrice?.text == nil && model.bar?.yourPrice?.spokenValue == "none entered, per kilowatt hour")
        // One Undo puts the price back, and with it the figures.
        undo.undo()
        model.refresh()
        #expect(store.tripCosts(tripID).electricityPriceMilli == 160 && model.bar?.fuel.value == "$20.05")
        #expect(model.driveFuel[0].fuelLine == "43.8 kWh · $7.01 at $0.160")
    }

    /// The field's Clear on an electric trip clears the same price an emptied field does: one path for both.
    @Test func clearingYourPriceOnAnElectricTripClearsItsKilowattHourPrice() throws {
        let undo = windowUndo()
        let store = electricStore(priceMilli: 160), model = CostsModelFixture.model(montana, store: store)
        model.undoManager = undo
        costsStep(undo) { model.clearYourPrice() }
        #expect(store.tripCosts(tripID).electricityPriceMilli == nil && undo.undoActionName == "Change Electricity Price")
        #expect(model.bar?.fuel.value == "–")
        undo.undo()
        #expect(store.tripCosts(tripID).electricityPriceMilli == 160)
        // With no price typed, emptying the field writes nothing and registers nothing. It is called outside a group on purpose: a group
        // left empty still counts as a step on the manager, which is the test's own doing, not the model's.
        let empty = electricStore(priceMilli: nil), unpriced = CostsModelFixture.model(montana, store: empty)
        let quiet = windowUndo()
        unpriced.undoManager = quiet
        #expect(unpriced.setYourPrice("") == .saved)
        #expect(empty.revision == 0 && !quiet.canUndo)
    }

    /// A gas trip's emptied field clears its typed gas price as Use Averages does (it was refused before), and its legs take the
    /// regional average again; one Undo puts the typed price back.
    @Test func aGasTripsEmptiedPriceIsClearedAsUseAveragesDoes() throws {
        let undo = windowUndo()
        let store = CostsModelFixture.store(montana), model = CostsModelFixture.model(montana, store: store)
        model.undoManager = undo
        costsStep(undo) { #expect(model.setYourPrice("3.199") == .saved) }
        #expect(model.bar?.fuel.value == "$50.23")
        costsStep(undo) { #expect(model.setYourPrice("") == .saved) }
        #expect(store.tripCosts(tripID).gasPrice == nil && undo.undoActionName == "Use Averages")
        #expect(model.bar?.fuel.value == "$48.64" && model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        undo.undo()
        model.refresh()
        #expect(store.tripCosts(tripID).gasPrice?.milli == 3199 && model.bar?.fuel.value == "$50.23")
    }

    /// A plug-in hybrid is costed on gas: an emptied Your price clears its gas price, and its stored kWh price, read by nothing, stays.
    @Test func aPlugInHybridsEmptiedPriceClearsOnlyItsGasPrice() {
        let prius = Vehicle(name: "2024 Toyota Prius Prime", kind: .plugInHybrid, fuelGrade: .regular, combinedMPG: 52, kWhPer100Miles: 26)
        let typed = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        let store = CostsModelFixture.store(montana, seed: CostsSeed(trips: [tripID: TripCostFields(gasPrice: typed, electricityPriceMilli: 160)],
                                                                     stops: montana.seed.stops, vehicles: CostsModelFixture.garage(prius, at: montana.typedAt)))
        let model = CostsModelFixture.model(montana, store: store), undo = windowUndo()
        model.undoManager = undo
        costsStep(undo) { #expect(model.setYourPrice("") == .saved) }
        #expect(store.tripCosts(tripID).gasPrice == nil && store.tripCosts(tripID).electricityPriceMilli == 160)
        #expect(undo.undoActionName == "Use Averages")
    }

    /// The clear is one step each way: after emptying, Undo puts the typed price and its figures back and Redo clears it again, each
    /// under the step's own name: "Change Electricity Price" on an electric trip, "Use Averages" on a gas trip.
    @Test func undoAndRedoOfAnEmptiedPriceAreOneStepEach() {
        let electric = windowUndo()
        let evStore = electricStore(priceMilli: 160), evModel = CostsModelFixture.model(montana, store: evStore)
        evModel.undoManager = electric
        costsStep(electric) { #expect(evModel.setYourPrice("") == .saved) }
        #expect(evStore.tripCosts(tripID).electricityPriceMilli == nil && evModel.bar?.fuel.value == "–")
        electric.undo()
        evModel.refresh()
        #expect(evStore.tripCosts(tripID).electricityPriceMilli == 160 && evModel.bar?.fuel.value == "$20.05")
        // The one step was the clear: nothing is left to undo, and Redo names it.
        #expect(!electric.canUndo && electric.redoActionName == "Change Electricity Price")
        electric.redo()
        evModel.refresh()
        #expect(evStore.tripCosts(tripID).electricityPriceMilli == nil && evModel.bar?.fuel.value == "–")
        #expect(electric.undoActionName == "Change Electricity Price" && !electric.canRedo)

        let gas = windowUndo()
        let store = CostsModelFixture.store(montana), model = CostsModelFixture.model(montana, store: store)
        model.undoManager = gas
        costsStep(gas) { #expect(model.setYourPrice("3.199") == .saved) }
        costsStep(gas) { #expect(model.setYourPrice("") == .saved) }
        #expect(store.tripCosts(tripID).gasPrice == nil && model.bar?.fuel.value == "$48.64")
        gas.undo()
        model.refresh()
        #expect(store.tripCosts(tripID).gasPrice?.milli == 3199 && model.bar?.fuel.value == "$50.23")
        // One step back: the typed price's own step is next to undo, and Redo names the clear.
        #expect(gas.undoActionName == "Change Gas Price" && gas.redoActionName == "Use Averages")
        gas.redo()
        model.refresh()
        #expect(store.tripCosts(tripID).gasPrice == nil && model.bar?.fuel.value == "$48.64")
        #expect(gas.undoActionName == "Use Averages" && !gas.canRedo)
    }
}
