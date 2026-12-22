import Foundation
import Testing
import IterCosts
import IterModel
import IterSources
@testable import IterFeatures

/// The regional averages through `FuelPriceProviding` (DESIGN 6.6, R9-2), with `CostsFakeFuelPrices` and no network: asked only while
/// open, once per grade, never for electricity; "Finding the regional price…" until a grade is answered, open or closed (REVIEW-TC3A S7);
/// an empty or old answer leaves "–" with Add Price.
@MainActor
@Suite struct CostsTripFetchTests {
    let montana = CostsPreviewData.montana()

    func makeModel(_ prices: CostsFakeFuelPrices, seed: CostsSeed? = nil, now: Date? = nil) -> (InMemoryCostsStore, TripCostsModel) {
        let store = CostsModelFixture.store(montana, seed: seed)
        return (store, CostsModelFixture.model(montana, store: store, regional: .live(prices), now: now))
    }

    @Test func liveFetchFindsThenPrices() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)], holds: true)
        let (_, model) = makeModel(prices)
        // Closed, nothing is asked, and nothing reads as unpriced either: the figure is still to be found (S7).
        let closed = try #require(model.bar)
        #expect(closed.gasLine == GasLineValue(label: "Gas price", value: "Finding the regional price…", gradeNote: nil, opensSummary: false))
        #expect(closed.fuel.value == "–" && model.isFindingRegionalPrice && prices.calls.isEmpty)
        model.open()
        let finding = try #require(model.bar)
        #expect(finding.gasLine?.value == "Finding the regional price…" && finding.fuel.value == "–")
        #expect(model.driveFuel.allSatisfy { !$0.showsAddPrice && $0.sourceLine == "Finding the regional price…" })
        #expect(model.driveFuel[0].fuelLine == "5.5 gal · –")
        #expect(await costsEventually { prices.held == 1 })
        prices.release()
        #expect(await costsEventually { model.bar?.fuel.value == "$48.64" })
        #expect(model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7" && !model.isFindingRegionalPrice)
        #expect(model.driveFuel.allSatisfy { $0.sourceLine == nil })
        #expect(prices.calls == [.regular])
        model.close()
    }

    /// Recomputes, updates, store writes and a second `open()` while the question is out ask nothing more; a new effective grade asks
    /// once more and drops the old question.
    @Test func askedOncePerGrade() async throws {
        let prices = CostsFakeFuelPrices(answer: [], holds: true)
        let (store, model) = makeModel(prices)
        model.open()
        model.update(montana.basis)
        model.update(montana.basis)
        model.open()
        var notes = store.stopCosts(montana.stopIDs[3])
        notes.stayNotes = "Bridge"
        store.setStopCosts(notes, for: montana.stopIDs[3], actionName: "Notes")
        #expect(await costsEventually { prices.held == 1 })
        for _ in 0..<50 { await Task.yield() }
        #expect(prices.calls == [.regular])
        var fields = store.tripCosts(montana.trip.id)
        fields.fuelGrade = .premium
        store.setTripCosts(fields, for: montana.trip.id, actionName: "Trip Settings")
        #expect(await costsEventually { prices.calls == [.regular, .premium] })
        #expect(prices.cancelled == 1)
        #expect(await costsEventually { prices.held == 1 })
        prices.release([CostsModelFixture.weekOfJune7(3598, grade: .premium)])
        #expect(await costsEventually { model.bar?.fuel.value == "$56.49" })
        #expect(prices.calls == [.regular, .premium])
        model.close()
    }

    /// A failed fetch brings nothing: "–" with Add Price, never a price from elsewhere, and no "Finding" once it has answered.
    @Test func failedFetchLeavesADash() async throws {
        var seed = montana.seed
        seed.lastPrices = LastPrices(gasMilli: 3098)
        let prices = CostsFakeFuelPrices(answer: [], holds: true)
        let (_, model) = makeModel(prices, seed: seed)
        model.open()
        // While the average is being found, "Use $3.098 (last used)" is not offered (REVIEW-TC3A N2).
        #expect(model.bar?.yourPrice.suggestion == nil)
        #expect(await costsEventually { prices.held == 1 })
        prices.release()
        #expect(await costsEventually { !model.isFindingRegionalPrice })
        let bar = try #require(model.bar)
        #expect(bar.fuel.value == "–" && bar.fuel.caption == "15.7 gal · 0 of 5 legs priced" && bar.gasLine == nil)
        #expect(bar.yourPrice.suggestion == "Use $3.098 (last used)")
        #expect(model.driveFuel.allSatisfy { $0.showsAddPrice && $0.sourceLine == nil } && prices.calls == [.regular])
        model.close()
    }

    /// Day 1 of a trip priced at two fuel stops, with its first leg's average still to come (REVIEW-TC3A N9): the trip names two sources;
    /// the day names the one source among its priced legs; the waiting leg's row says so and offers no Add Price.
    @Test func aDayWithAPricedAndAWaitingLeg() async throws {
        var seed = montana.seed
        seed.stops[montana.stopIDs[0]] = StopCostFields(role: .fuel, fuelPrice: TypedPrice(milli: 3150, setAt: montana.typedAt, grade: .regular))
        seed.stops[montana.stopIDs[2]]?.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        let prices = CostsFakeFuelPrices(answer: [], holds: true)
        let (_, model) = makeModel(prices, seed: seed)
        model.open()
        let bar = try #require(model.bar)
        #expect(bar.gasLine == GasLineValue(label: "Gas prices", value: "2 sources", gradeNote: nil, opensSummary: true))
        #expect(bar.fuel.value == "–" && bar.fuel.caption == "15.7 gal · 4 of 5 legs priced")
        let day = model.days[0]
        #expect(day.gasLine == GasLineValue(label: "Gas price", value: "Logan Pass, entered Jun 11", gradeNote: nil, opensSummary: false))
        #expect(day.fuel.value == "–" && day.fuel.caption == "7.3 gal · 1 of 2 legs priced")
        #expect(model.driveFuel[0].fuelLine == "5.5 gal · –" && model.driveFuel[0].sourceLine == "Finding the regional price…")
        #expect(!model.driveFuel[0].showsAddPrice)
        #expect(model.driveFuel[0].spoken == "Fuel 5.5 gallons, no data, Finding the regional price…")
        #expect(model.summary?.legs[0].fuelCaption == "–")
        #expect(model.driveFuel[1].fuelLine == "1.8 gal · $5.67 at $3.150" && model.driveFuel[1].sourceLine == nil)
        #expect(model.days[1].fuel.value == "$26.74" && model.days[1].gasLine?.value == "2 sources")
        #expect(model.driveFuel.dropFirst(2).map(\.sourceLine) == ["Logan Pass, entered Jun 11", "Libby, entered Jun 11",
                                                                   "Libby, entered Jun 11"] as [String?])
        #expect(await costsEventually { prices.held == 1 })
        prices.release()
        #expect(await costsEventually { !model.isFindingRegionalPrice })
        #expect(model.driveFuel[0].showsAddPrice && model.driveFuel[0].sourceLine == nil)
        #expect(model.driveFuel[0].fuelLine == "5.5 gal · no price" && model.summary?.legs[0].fuelCaption == "no price")
        model.close()
    }

    /// A question dropped because the grade changed is answered late with the old grade's week: that answer is not kept, and the
    /// current question can still be cancelled (the late answer must not take its place).
    @Test func aLateAnswerForAnOldGradeIsDropped() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)], holds: true)
        let (store, model) = makeModel(prices)
        model.open()
        #expect(await costsEventually { prices.held == 1 })
        var fields = store.tripCosts(montana.trip.id)
        fields.fuelGrade = .premium
        store.setTripCosts(fields, for: montana.trip.id, actionName: "Trip Settings")
        #expect(await costsEventually { prices.calls == [.regular, .premium] && prices.held == 1 })
        for _ in 0..<50 { await Task.yield() }
        #expect(model.isFindingRegionalPrice && model.bar?.fuel.value == "–")
        model.close()
        #expect(prices.cancelled == 2 && prices.held == 0)
        prices.release([CostsModelFixture.weekOfJune7(3598, grade: .premium)])
        for _ in 0..<50 { await Task.yield() }
        #expect(model.bar?.fuel.value == "–")
    }

    /// The model keeps no copy of its own: when the provider later has nothing for the grade, the legs read "–", not the week it had.
    @Test func aLaterEmptyAnswerReplacesTheKeptOne() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let (_, model) = makeModel(prices)
        model.open()
        #expect(await costsEventually { model.bar?.fuel.value == "$48.64" })
        model.close()
        prices.release([])
        model.open()
        #expect(await costsEventually { prices.calls.count == 2 && !model.isFindingRegionalPrice && model.bar?.gasLine == nil })
        #expect(model.bar?.fuel.value == "–" && model.bar?.fuel.caption == "15.7 gal · 0 of 5 legs priced")
        model.close()
    }

    /// The provider answers with what it keeps, however old (FuelPriceProviding.swift:76): past day 35 the legs read "–", not the old week.
    @Test func anOldAnswerIsNotUsed() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let (_, model) = makeModel(prices, now: Date(timeIntervalSince1970: 1_815_436_800))
        model.open()
        #expect(await costsEventually { prices.calls.count == 1 && !model.isFindingRegionalPrice })
        for _ in 0..<20 { await Task.yield() }
        #expect(model.bar?.fuel.value == "–" && model.bar?.gasLine == nil)
        model.close()
    }

    @Test func closeCancelsTheFetch() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)], holds: true)
        let (_, model) = makeModel(prices)
        model.open()
        #expect(await costsEventually { prices.held == 1 })
        let before = model.bar
        model.close()
        #expect(prices.cancelled == 1 && prices.held == 0)
        for _ in 0..<50 { await Task.yield() }
        // The cancelled question was answered with the real figure: had the model published it, Fuel would read $48.64.
        #expect(model.bar == before && model.bar?.fuel.value == "–")
    }

    /// Off means off (6.6): nothing awaited, nothing named, Summary says so. `.off` carries no provider, so no request can be made.
    @Test func offMakesNoRequest() {
        let store = CostsModelFixture.store(montana)
        let model = CostsModelFixture.model(montana, store: store, regional: .off)
        model.open()
        model.setVehicle(montana.seed.vehicles[0].vehicle.id)
        #expect(!model.isFindingRegionalPrice && model.bar?.gasLine == nil && model.bar?.fuel.value == "–")
        #expect(model.summary?.regionalOff == "Regional averages are off until their source is enabled")
        model.close()
    }

    @Test func nothingIsAskedWhileClosed() async {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let (store, model) = makeModel(prices)
        model.update(montana.basis)
        var fields = store.tripCosts(montana.trip.id)
        fields.fuelGrade = .premium
        store.setTripCosts(fields, for: montana.trip.id, actionName: "Trip Settings")
        model.update(montana.basis)
        for _ in 0..<50 { await Task.yield() }
        // Premium is not answered, so its legs are still being found, never "–" with Add Price (S7).
        #expect(prices.calls.isEmpty && model.isFindingRegionalPrice && model.bar?.fuel.value == "–")
        #expect(model.driveFuel.allSatisfy { !$0.showsAddPrice })
    }

    /// The grade asked is the costing vehicle's effective grade, never the trip's stored field alone: a Premium trip on a diesel truck asks
    /// for diesel (`costingVehicle(forTrip:)` applies a trip grade only within the vehicle's `kind.fuelGrades`, lead 03:27Z).
    @Test func aTripGradeTheVehicleCannotTakeIsNotAsked() async {
        let truck = Vehicle(name: "Diesel Truck", kind: .diesel, fuelGrade: .diesel, combinedMPG: 20)
        let seed = CostsSeed(trips: [montana.trip.id: TripCostFields(fuelGrade: .premium)], stops: montana.seed.stops,
                             vehicles: CostsModelFixture.garage(truck, at: montana.typedAt))
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3598, grade: .premium)])
        let (_, model) = makeModel(prices, seed: seed)
        model.open()
        #expect(await costsEventually { prices.calls.count == 1 && !model.isFindingRegionalPrice })
        #expect(prices.calls == [.diesel] && model.bar?.fuel.value == "–" && model.bar?.fuel.caption == "25.1 gal · 0 of 5 legs priced")
        model.close()
    }

    /// Electricity has no EIA series: an electric vehicle asks nothing, even one carrying a gas grade.
    @Test func electricAsksNothing() async {
        let ev = Vehicle(name: "Test EV", kind: .electric, kWhPer100Miles: 25.0)
        let seed = CostsSeed(trips: [montana.trip.id: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                             vehicles: CostsModelFixture.garage(ev, at: montana.typedAt))
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let (_, model) = makeModel(prices, seed: seed)
        model.open()
        for _ in 0..<50 { await Task.yield() }
        #expect(prices.calls.isEmpty && model.bar?.fuel.value == "$20.05" && !model.isFindingRegionalPrice)
        model.close()
    }
}
