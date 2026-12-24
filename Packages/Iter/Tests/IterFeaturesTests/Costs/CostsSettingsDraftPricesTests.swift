import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// Trip Settings' regional rows and its "Use $3.098 (last used)" follow the DRAFT's vehicle, grade and price before Done,
/// through the cost model's `prices(with:)`; and the sheet and the trip's cost model name the same last price.
@MainActor
@Suite struct CostsSettingsDraftPricesTests {
    @Test func theRowsAndTheOfferFollowTheDraftsVehicle() throws {
        let truck = Vehicle(name: "Diesel Truck", kind: .diesel, fuelGrade: .diesel, combinedMPG: 20)
        let h = try CostsSettingsHarness { seed, montana in
            seed.vehicles.append(GarageVehicle(vehicle: truck, isDefault: false, createdAt: montana.now, updatedAt: montana.now))
            seed.lastPrices = LastPrices(gasMilli: 3150)
        }
        let camry = h.montana.seed.vehicles[0].vehicle
        let settings = try h.settings()
        #expect(settings.values.regionalRows == ["EIA Rocky Mountain average, week of Jun 7"])
        #expect(settings.values.yourPrice.suggestion == nil)
        #expect(settings.values.yourPrice.focusCaption == "Replaces the regional average on 5 legs")
        settings.setVehicle(truck.id)
        // The draft's diesel has no average (only Regular is seeded): no row names one, and the last price is offered, before Done.
        #expect(settings.values.regionalRows.isEmpty)
        #expect(settings.values.yourPrice.suggestion == "Use $3.150 (last used)" && settings.values.yourPrice.focusCaption == nil)
        // The saved trip is untouched until Done.
        #expect(h.costs.bar?.fuel.value == "$48.64" && h.store.tripCosts(h.tripID).vehicleID == nil)
        settings.setVehicle(camry.id)
        #expect(settings.values.regionalRows == ["EIA Rocky Mountain average, week of Jun 7"])
        #expect(settings.values.yourPrice.suggestion == nil)
    }

    /// The case that matters most: the trip has a typed $3.199; Use Averages in the sheet lets the average price the draft, so no last price is offered
    /// and the row names the average.
    @Test func useAveragesInTheDraftOffersNoLastPrice() throws {
        let h = try CostsSettingsHarness { seed, montana in
            seed.trips[montana.trip.id] = TripCostFields(gasPrice: TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular))
            seed.lastPrices = LastPrices(gasMilli: 3199)
        }
        let settings = try h.settings()
        #expect(settings.values.yourPrice.text == "$3.199" && settings.values.regionalRows.isEmpty)
        settings.clearYourPrice()
        #expect(settings.values.yourPrice.text == nil && settings.values.yourPrice.suggestion == nil)
        #expect(settings.values.regionalRows == ["EIA Rocky Mountain average, week of Jun 7"])
    }

    /// The accepted limit, named so nobody takes it for a bug: with live averages the model asks only for the saved trip's
    /// grade, so a grade chosen in the draft reads as still being found ("Finding the regional price…", no last-price offer) until Done,
    /// when it is asked.
    @Test(.timeLimit(.minutes(5))) func aDraftGradeTheModelWasNeverAskedForReadsAsFindingUntilDone() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098), CostsModelFixture.weekOfJune7(3598, grade: .premium)])
        let h = try CostsSettingsHarness(regional: .live(prices)) { seed, _ in seed.lastPrices = LastPrices(gasMilli: 3150) }
        h.costs.open()
        let regular = try #require(h.costs.fetchTask)
        await costsAwaitQuestion(regular)
        #expect(h.costs.bar?.fuel.value == "$48.64")
        let settings = try h.settings()
        #expect(settings.values.regionalRows == ["EIA Rocky Mountain average, week of Jun 7"])
        settings.setFuelGrade(.premium)
        #expect(settings.values.regionalRows == ["Finding the regional price…"] && settings.values.yourPrice.suggestion == nil)
        #expect(prices.calls == [.regular])
        settings.done()
        // Done refreshes the trip's cost model in the same turn (`TripSettingsModel.done`), and that recompute asks for the new grade.
        let premium = try #require(h.costs.fetchTask)
        await costsAwaitQuestion(premium)
        #expect(h.costs.bar?.fuel.value == "$56.49")
        #expect(prices.calls == [.regular, .premium])
        #expect(settings.values.regionalRows == ["EIA Rocky Mountain average, week of Jun 7"])
        h.costs.close()
    }

    /// While the trip's average is being found, the sheet says so as the Costs bar does: its Regional averages row reads "Finding the
    /// regional price…" and no last price is offered, so he does not type over an average a moment away. Once it is found, the row names
    /// its week, and still nothing is offered.
    @Test(.timeLimit(.minutes(5))) func whileTheAverageIsBeingFoundTheSheetSaysSo() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)], holds: true)
        let h = try CostsSettingsHarness(regional: .live(prices)) { seed, _ in seed.lastPrices = LastPrices(gasMilli: 3150) }
        h.costs.open()
        let question = try #require(h.costs.fetchTask)
        await prices.untilHeld()
        let settings = try h.settings()
        #expect(h.costs.bar?.gasLine?.value == "Finding the regional price…")
        #expect(settings.values.regionalRows == ["Finding the regional price…"] && settings.values.yourPrice.suggestion == nil)
        prices.release()
        await costsAwaitQuestion(question)
        #expect(settings.values.regionalRows == ["EIA Rocky Mountain average, week of Jun 7"])
        #expect(settings.values.yourPrice.suggestion == nil)
        h.costs.close()
    }

    /// An electric trip with the averages' source off has no off line in the sheet (nothing gas-shaped), and a gas vehicle chosen in the
    /// draft brings it back before Done: the sheet reads the source's state (`regionalIsOff`), not the saved trip's Summary.
    @Test func theOffLineFollowsTheDraftsVehicle() throws {
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let h = try CostsSettingsHarness(regional: .off) { seed, montana in
            let camry = montana.seed.vehicles[0].vehicle
            seed.vehicles = [GarageVehicle(vehicle: ev, isDefault: true, createdAt: montana.typedAt, updatedAt: montana.typedAt),
                             GarageVehicle(vehicle: camry, isDefault: false, createdAt: montana.now, updatedAt: montana.now)]
        }
        let settings = try h.settings()
        #expect(h.costs.summary?.regionalOff == nil && settings.values.regionalRows.isEmpty)
        settings.setVehicle(h.montana.seed.vehicles[0].vehicle.id)
        #expect(settings.values.regionalRows == ["Off until their source is enabled"])
    }

    /// One reader of "last used" (`LastPrices.milli(for:)`): the Costs bar, Summary and Trip Settings offer the same price, and both
    /// actions write it.
    @Test func theSheetAndTheModelOfferTheSamePrice() throws {
        let h = try CostsSettingsHarness(regional: .off) { seed, _ in seed.lastPrices = LastPrices(gasMilli: 3150, electricityMilli: 160) }
        let settings = try h.settings()
        #expect(settings.values.yourPrice.suggestion == "Use $3.150 (last used)")
        #expect(h.costs.bar?.yourPrice?.suggestion == "Use $3.150 (last used)" && h.costs.summary?.yourPrice.suggestion == "Use $3.150 (last used)")
        settings.useLastPrice()
        #expect(settings.values.yourPrice.text == "$3.150")
        let used = h.act { h.costs.useLastPrice() }
        #expect(used == .saved && h.costs.bar?.yourPrice?.text == "$3.150")
    }
}
