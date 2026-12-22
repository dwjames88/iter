import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// `fuelCents(with:)`: the trip's fuel as it would be with other trip fields, for a confirmation before a write (Siri's gas price
/// confirmation). The same path as the shown figure: with the stored fields it IS the bar's Fuel, in every state the samples have.
@MainActor
@Suite struct CostsFuelBeforeWritingTests {
    let montana = CostsPreviewData.montana()
    var tripID: UUID { montana.trip.id }
    let en = Locale(identifier: "en_US")

    /// The bar's Fuel as the cents would show it: the money form, or the dash.
    func shown(_ cents: Int?) -> String { cents.map { CostsText.money(cents: $0, locale: en) } ?? CostsText.unknown }

    @Test func withTheStoredFieldsItIsTheShownFuel() throws {
        var libbyPriced = montana.seed
        libbyPriced.stops[montana.stopIDs[2]]?.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        var noVehicle = montana.seed
        noVehicle.vehicles = []
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let electric = CostsSeed(trips: [tripID: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                                 vehicles: CostsModelFixture.garage(ev, at: montana.typedAt))
        var partly = montana.basis
        partly.legStarts[4] = nil
        let states: [(CostsSeed, TripCostBasis?, String)] = [
            (montana.seed, nil, "$48.64"), (libbyPriced, nil, "$49.21"), (noVehicle, nil, "–"), (electric, nil, "$20.05"), (montana.seed, partly, "–"),
        ]
        for (seed, basis, expected) in states {
            let store = CostsModelFixture.store(montana, seed: seed)
            let model = CostsModelFixture.model(montana, store: store, basis: basis)
            let fuel = model.fuelCents(with: store.tripCosts(tripID))
            #expect(shown(fuel) == expected && model.bar?.fuel.value == expected, "\(expected)")
            #expect(fuel == model.inputs?.summary.totals.fuelCents)
        }
        // The other sample, Canyon Country: no vehicle, so no fuel figure.
        let canyon = CostsPreviewData.canyonCountryCosts(), now = Date(timeIntervalSince1970: 1_796_692_800)
        let store = InMemoryCostsStore(now: { now })
        let model = TripCostsModel(tripID: canyon.basis.trip.id, store: store, regional: .off, now: { now }, timeZone: CostsModelFixture.zone,
                                   locale: en, unit: .miles)
        model.update(canyon.basis)
        #expect(model.fuelCents(with: store.tripCosts(canyon.basis.trip.id)) == nil && model.bar?.fuel.value == "–")
    }

    /// The Montana vector: $3.199 for the trip gives 1759 + 576 + 896 + 1056 + 736 = 5,023 cents, against 4,864 now; once written, the bar
    /// shows the same figure.
    @Test func aTypedTripPriceIsCostedBeforeItIsWritten() {
        let store = CostsModelFixture.store(montana), model = CostsModelFixture.model(montana, store: store)
        var fields = store.tripCosts(tripID)
        #expect(model.fuelCents(with: fields) == 4864)
        fields.gasPrice = TypedPrice(milli: 3199, setAt: montana.now, grade: .regular)
        #expect(model.fuelCents(with: fields) == 5023)
        let whatIf = model.fuelCents(withYourPrice: "3.199")
        #expect(whatIf.result == .saved && whatIf.fuelCents == 5023)
        #expect(model.setYourPrice("3.199") == .saved && model.bar?.fuel.value == "$50.23")
    }

    /// The figure said before the write is the figure the write shows, because both come from one builder. Every
    /// sample state, several inputs: grade kept (Montana, Regular), grade changed (a Premium trip on the Regular Camry), no vehicle, an
    /// electric vehicle, Canyon Country; a price, another, an emptied field, unreadable text, a figure out of the unit's range.
    @Test func theWhatIfIsWhatTheWriteShows() {
        var premium = montana.seed
        premium.trips[tripID] = TripCostFields(fuelGrade: .premium)
        var noVehicle = montana.seed
        noVehicle.vehicles = []
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let electric = CostsSeed(trips: [tripID: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                                 vehicles: CostsModelFixture.garage(ev, at: montana.typedAt))
        let inputs = ["3.199", "2.750", "", "abc", "0.150"]
        var checked = 0
        for (name, seed) in [("Montana", montana.seed), ("Premium trip", premium), ("no vehicle", noVehicle), ("electric", electric)] {
            for input in inputs {
                let store = CostsModelFixture.store(montana, seed: seed), model = CostsModelFixture.model(montana, store: store)
                let whatIf = model.fuelCents(withYourPrice: input)
                let result = model.setYourPrice(input)
                #expect(whatIf.result == result, "\(name), \(input)")
                if result == .saved {
                    #expect(shown(whatIf.fuelCents) == model.bar?.fuel.value, "\(name), \(input)")
                } else {
                    #expect(whatIf.fuelCents == nil, "\(name), \(input)")
                }
                checked += result == .saved ? 1 : 0
            }
        }
        // The grade changed: the Premium trip has no Premium average, so "–" until his price, which is recorded as Premium and prices it.
        let store = CostsModelFixture.store(montana, seed: premium), model = CostsModelFixture.model(montana, store: store)
        #expect(model.bar?.fuel.value == "–" && model.fuelCents(withYourPrice: "3.199").fuelCents == 5023)
        // Canyon Country: no vehicle, so no figure, before or after.
        let canyon = CostsPreviewData.canyonCountryCosts(), now = Date(timeIntervalSince1970: 1_796_692_800)
        let canyonStore = InMemoryCostsStore(now: { now })
        let canyonModel = TripCostsModel(tripID: canyon.basis.trip.id, store: canyonStore, regional: .off, now: { now },
                                         timeZone: CostsModelFixture.zone, locale: en, unit: .miles)
        canyonModel.update(canyon.basis)
        let canyonWhatIf = canyonModel.fuelCents(withYourPrice: "3.199")
        #expect(canyonWhatIf.result == canyonModel.setYourPrice("3.199") && canyonWhatIf.fuelCents == nil && canyonModel.bar?.fuel.value == "–")
        // Gas: "3.199", "2.750" and "" are taken and "abc", "0.150" refused; electric: only "" and "0.150" are taken.
        #expect(checked == 3 + 3 + 3 + 2)
    }

    /// With live averages, a model that was never opened has no regional answer, so a trip priced by the average has
    /// no fuel figure (nil); a typed trip price still has one, since it outranks the average. Open and answered, the stored fields give
    /// the shown 4,864.
    @Test(.timeLimit(.minutes(5))) func liveAveragesNeedAnOpenAnsweredModel() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let store = CostsModelFixture.store(montana)
        let model = CostsModelFixture.model(montana, store: store, regional: .live(prices))
        #expect(model.isFindingRegionalPrice && model.fuelCents(with: store.tripCosts(tripID)) == nil)
        #expect(model.fuelCents(withYourPrice: "3.199").fuelCents == 5023)
        model.open()
        let question = try #require(model.fetchTask)
        await costsAwaitQuestion(question)
        #expect(!model.isFindingRegionalPrice)
        #expect(model.fuelCents(with: store.tripCosts(tripID)) == 4864 && model.bar?.fuel.value == "$48.64")
        model.close()
    }

    /// A leg with no price makes the trip's fuel unknown, as the bar's dash: nil, never a partial sum.
    @Test func anUnpricedLegGivesNil() {
        var basis = montana.basis
        basis.legStarts[4] = nil
        let store = CostsModelFixture.store(montana), model = CostsModelFixture.model(montana, store: store, basis: basis)
        #expect(model.fuelCents(with: store.tripCosts(tripID)) == nil)
        // Priced, the same leg is counted: a trip price prices every leg.
        var fields = store.tripCosts(tripID)
        fields.gasPrice = TypedPrice(milli: 3199, setAt: montana.now, grade: .regular)
        #expect(model.fuelCents(with: fields) == 5023)
    }

    /// Asking writes nothing: no revision, no stored change, no undo step, and the shown figures stay.
    @Test func askingWritesNothing() {
        let store = CostsModelFixture.store(montana), model = CostsModelFixture.model(montana, store: store)
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        let revision = store.revision, before = store.tripCosts(tripID), bar = model.bar
        var fields = before
        fields.gasPrice = TypedPrice(milli: 3199, setAt: montana.now, grade: .regular)
        // Outside any undo group, on purpose: a registration here would raise "must begin a group before registration" and stop the
        // test process, which fails loudly; none may happen, so none is caught.
        _ = model.fuelCents(with: fields)
        _ = model.fuelCents(withYourPrice: "3.199")
        #expect(store.revision == revision && store.tripCosts(tripID) == before && model.bar == bar)
        #expect(!undo.canUndo)
    }
}
