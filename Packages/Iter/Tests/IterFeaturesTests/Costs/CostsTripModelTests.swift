import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
import IterSources
@testable import IterFeatures

/// The trip's cost model against SAMPLE-DATA section 6 (the Montana sample, at its clock, the device on Mountain time) and DESIGN 2.5,
/// 2.12, 4.4 and 6.6: every string the cost views show, and how a write reaches them.
@MainActor
@Suite struct CostsTripModelTests {
    let montana = CostsPreviewData.montana()
    var tripID: UUID { montana.trip.id }
    var lodge: UUID { montana.stopIDs[1] }
    var libby: UUID { montana.stopIDs[2] }
    var sandpoint: UUID { montana.stopIDs[3] }
    var spokane: UUID { montana.stopIDs[4] }
    var camry: Vehicle { montana.seed.vehicles[0].vehicle }

    func makeStore(_ seed: CostsSeed? = nil) -> InMemoryCostsStore { CostsModelFixture.store(montana, seed: seed) }

    func makeModel(_ store: InMemoryCostsStore, regional: RegionalPrices? = nil, basis: TripCostBasis? = nil, now: Date? = nil,
               unit: DistanceUnit = .miles) -> TripCostsModel {
        CostsModelFixture.model(montana, store: store, regional: regional, basis: basis, now: now, unit: unit)
    }

    /// The sample's seed with Libby's own price, $3.199 for Regular, entered Jun 11 (frame 20).
    var libbyPriced: CostsSeed {
        var seed = montana.seed
        seed.stops[libby]?.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        return seed
    }

    let formula32 = "Fuel = each leg's distance ÷ 32 mpg × that leg's price, rounded to the cent per leg; days and the trip add the rounded legs; a leg with no price makes its day's and the trip's fuel '–'."

    // MARK: The sample, case A

    @Test func montanaCostsBar() throws {
        let bar = try #require(makeModel(makeStore()).bar)
        #expect(bar.fuel == CostPairValue(label: "Fuel", value: "$48.64", caption: "15.7 gal",
                                           spoken: "Fuel, 48 dollars 64 cents, 15.7 gallons at 3.098 dollars a gallon"))
        #expect(bar.lodging == CostPairValue(label: "Lodging", value: "$189.00", caption: "1 night", spoken: "Lodging, 189 dollars, 1 night"))
        #expect(bar.total == CostPairValue(label: "Total", value: "$237.64", caption: nil, spoken: "Total, 237 dollars 64 cents"))
        #expect(bar.gasLine == GasLineValue(label: "Gas price", value: "EIA Rocky Mountain average, week of Jun 7", gradeNote: nil,
                                            opensSummary: false))
        #expect(bar.yourPrice == PriceFieldValue(label: "Your price", text: nil, prompt: "Add", unit: "per gallon", caption: nil,
                                                 showsUseAverages: false, suggestion: nil, gradeNote: nil, spokenLabel: "Gas price",
                                                 spokenValue: "none entered, per gallon"))
    }

    @Test func montanaHeader() {
        #expect(makeModel(makeStore()).header == TripHeaderCostValues(days: "2 · 1 night", distance: "501.2 mi"))
    }

    @Test func montanaDays() throws {
        let days = makeModel(makeStore()).days
        try #require(days.count == 2)
        #expect(days[0] == DayCostValues(
            dayIndex: 0, distance: "233.4 mi",
            fuel: CostPairValue(label: "Fuel", value: "$22.62", caption: "7.3 gal",
                                spoken: "Fuel, 22 dollars 62 cents, 7.3 gallons at 3.098 dollars a gallon"),
            lodging: CostPairValue(label: "Lodging", value: "$189.00", caption: nil, spoken: "Lodging, 189 dollars"),
            dayTotal: CostPairValue(label: "Day total", value: "$211.62", caption: nil, spoken: "Day total, 211 dollars 62 cents"),
            gasLine: nil, noPlaceToStay: false, drivesEstimated: false, drivingMinutes: 314))
        #expect(days[1] == DayCostValues(
            dayIndex: 1, distance: "267.8 mi",
            fuel: CostPairValue(label: "Fuel", value: "$26.02", caption: "8.4 gal",
                                spoken: "Fuel, 26 dollars 2 cents, 8.4 gallons at 3.098 dollars a gallon"),
            lodging: CostPairValue(label: "Lodging", value: "–", caption: nil, spoken: "Lodging, no data"),
            dayTotal: CostPairValue(label: "Day total", value: "$26.02", caption: nil, spoken: "Day total, 26 dollars 2 cents"),
            gasLine: nil, noPlaceToStay: false, drivesEstimated: false, drivingMinutes: 303))
    }

    @Test func montanaDriveFuel() {
        let rows = makeModel(makeStore()).driveFuel
        #expect(rows.map(\.toStopID) == montana.stopIDs)
        #expect(rows.map(\.fuelLine) == ["5.5 gal · $17.04 at $3.098", "1.8 gal · $5.58 at $3.098", "2.8 gal · $8.67 at $3.098",
                                         "3.3 gal · $10.22 at $3.098", "2.3 gal · $7.13 at $3.098"] as [String?])
        #expect(rows.allSatisfy { $0.sourceLine == nil && !$0.showsAddPrice })
        #expect(rows.first?.spoken == "Fuel 5.5 gallons, 17 dollars 4 cents, at 3 dollars 9.8 cents a gallon")
    }

    @Test func threeDistancesSandpoint() {
        #expect(makeModel(makeStore()).threeDistances[sandpoint] == "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls")
    }

    @Test func summaryMontana() throws {
        let model = makeModel(makeStore()), summary = try #require(model.summary)
        #expect(summary.vehicleRow == "2023 Toyota Camry LE/SE · 32 mpg combined" && !summary.showsChooseVehicle)
        #expect(summary.economy == [EconomyOption(basis: .combined, title: "Combined", value: "32", isSelected: true),
                                    EconomyOption(basis: .highway, title: "Highway", value: "39", isSelected: false),
                                    EconomyOption(basis: .custom, title: "Custom", value: nil, isSelected: false)])
        #expect(summary.customText == nil && summary.phevNote == nil && summary.regionalOff == nil)
        #expect(summary.yourPrice == model.bar?.yourPrice)
        #expect(summary.sources == [SourceRowValue(title: "EIA Rocky Mountain average · $3.098", detail: "week of Jun 7 · legs 1–5", gradeNote: nil)])
        #expect(summary.days == model.days)
        #expect(summary.totals == StatRowValue(distance: "501.2 mi", drivingMinutes: 617, fuel: "$48.64", fuelCaption: nil, lodging: "$189.00",
                                               total: "$237.64", spoken: "Total, Distance 501.2 miles, Driving 10 hours 17 minutes, Fuel 48 dollars 64 cents, Lodging 189 dollars, Total 237 dollars 64 cents"))
        #expect(summary.legs.map(\.title) == ["1 · Great Falls → Logan Pass", "2 · Logan Pass → Lodge at Whitefish Lake",
                                              "3 · Lodge at Whitefish Lake → Libby", "4 · Libby → Sandpoint", "5 · Sandpoint → Spokane"])
        #expect(summary.legs[0] == LegRowValue(title: "1 · Great Falls → Logan Pass", distance: "175.0 mi", driveMinutes: 225, fuel: "$17.04",
                                               fuelCaption: "5.5 gal at $3.098", spoken: "Leg 1, Great Falls to Logan Pass, Distance 175.0 miles, Drive 3 hours 45 minutes, Fuel 17 dollars 4 cents, 5.5 gallons at 3.098 dollars a gallon"))
        #expect(summary.legs[4] == LegRowValue(title: "5 · Sandpoint → Spokane", distance: "72.9 mi", driveMinutes: 85, fuel: "$7.13",
                                               fuelCaption: "2.3 gal at $3.098", spoken: "Leg 5, Sandpoint to Spokane, Distance 72.9 miles, Drive 1 hour 25 minutes, Fuel 7 dollars 13 cents, 2.3 gallons at 3.098 dollars a gallon"))
        #expect(summary.legTotals == StatRowValue(distance: "501.2 mi", drivingMinutes: 617, fuel: "$48.64", fuelCaption: "15.7 gal",
                                                  lodging: nil, total: nil, spoken: "Total, Distance 501.2 miles, Drive 10 hours 17 minutes, Fuel 48 dollars 64 cents, 15.7 gallons"))
        #expect(summary.lodging == [LodgingRowValue(stopID: lodge, title: "Lodge at Whitefish Lake · 1 night · $189.00", note: nil,
                                                    showsAddPrice: false)])
        #expect(summary.lodgingTotal == "$189.00")
        #expect(summary.foot == [formula32, "Source: U.S. Energy Information Administration, published Tue, Jun 8",
                                 "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy."])
    }

    /// 2.12 acceptance 3 and 2.5 acceptance 12: By Leg's columns add up to its totals row, which equals the Days totals; the days add up
    /// to the trip.
    @Test func summaryByLegSumsToTotals() throws {
        let model = makeModel(makeStore()), summary = try #require(model.summary), costs = try #require(model.inputs).summary
        let en = CostsModelFixture.locale
        #expect(CostsText.distance(miles: costs.legs.compactMap(\.tenthsOfMiles).reduce(0, +), kilometers: nil, unit: .miles, locale: en)
                == summary.legTotals.distance)
        #expect(CostsText.money(cents: costs.legs.compactMap(\.fuelCents).reduce(0, +), locale: en) == summary.legTotals.fuel)
        #expect(CostsText.energy(tenths: costs.legs.compactMap(\.energyTenths).reduce(0, +), unit: .gallons, locale: en)
                == summary.legTotals.fuelCaption)
        #expect(summary.legs.map(\.driveMinutes) == montana.driving.perLeg)
        #expect(montana.driving.perLeg.compactMap { $0 }.reduce(0, +) == summary.legTotals.drivingMinutes)
        #expect(summary.legTotals.distance == summary.totals.distance && summary.legTotals.fuel == summary.totals.fuel
                && summary.legTotals.drivingMinutes == summary.totals.drivingMinutes)
        #expect(CostsText.money(cents: costs.days.compactMap(\.fuelCents).reduce(0, +), locale: en) == summary.totals.fuel)
        #expect(CostsText.money(cents: costs.days.compactMap(\.totalCents).reduce(0, +), locale: en) == summary.totals.total)
        #expect(CostsText.distance(miles: costs.days.compactMap(\.tenthsOfMiles).reduce(0, +), kilometers: nil, unit: .miles, locale: en)
                == model.header?.distance)
    }

    // MARK: Prices (6.6)

    @Test func mixedPricesFrame20() throws {
        let model = makeModel(makeStore(libbyPriced)), bar = try #require(model.bar)
        #expect(bar.fuel.value == "$49.21" && bar.fuel.caption == "15.7 gal" && bar.fuel.spoken == "Fuel, 49 dollars 21 cents, 15.7 gallons")
        #expect(bar.total.value == "$238.21")
        #expect(bar.gasLine == GasLineValue(label: "Gas prices", value: "2 sources", gradeNote: nil, opensSummary: true))
        let days = model.days
        #expect(days[0].gasLine == GasLineValue(label: "Gas price", value: "EIA Rocky Mountain average, week of Jun 7", gradeNote: nil,
                                                opensSummary: false))
        #expect(days[0].fuel.value == "$22.62")
        #expect(days[1].gasLine == GasLineValue(label: "Gas prices", value: "2 sources", gradeNote: nil, opensSummary: false))
        #expect(days[1].fuel.value == "$26.59" && days[1].dayTotal.value == "$26.59")
        let rows = model.driveFuel
        #expect(rows.map(\.sourceLine) == [nil, nil, "EIA Rocky Mountain average, week of Jun 7", "Libby, entered Jun 11",
                                           "Libby, entered Jun 11"] as [String?])
        #expect(rows[2].fuelLine == "2.8 gal · $8.67 at $3.098")
        #expect(rows[3].fuelLine == "3.3 gal · $10.56 at $3.199" && rows[4].fuelLine == "2.3 gal · $7.36 at $3.199")
        #expect(rows[3].spoken == "Fuel 3.3 gallons, 10 dollars 56 cents, at 3 dollars 19.9 cents a gallon, Libby, entered Jun 11")
        #expect(model.summary?.sources == [
            SourceRowValue(title: "EIA Rocky Mountain average · $3.098", detail: "week of Jun 7 · legs 1–3", gradeNote: nil),
            SourceRowValue(title: "Libby · $3.199", detail: "entered Jun 11 · legs 4–5", gradeNote: nil),
        ])
    }

    /// 2.5 acceptance 13 and DESIGN 6.1's worked figure: $3.199 typed for the trip gives $50.23, the sum of the rounded legs.
    @Test func typedTripPriceReprices() throws {
        let store = makeStore(), model = makeModel(store)
        #expect(model.setYourPrice("3.199") == .saved)
        let bar = try #require(model.bar)
        #expect(bar.fuel.value == "$50.23" && bar.total.value == "$239.23")
        #expect(bar.yourPrice.text == "$3.199" && bar.yourPrice.showsUseAverages)
        #expect(bar.gasLine?.value == "Your price, entered Jun 12")
        #expect(model.days.map(\.fuel.value) == ["$23.35", "$26.88"])
        #expect(model.driveFuel[0].fuelLine == "5.5 gal · $17.59 at $3.199")
        #expect(model.summary?.yourPrice.caption == "entered Jun 12")
        #expect(store.tripCosts(tripID).gasPrice == TypedPrice(milli: 3199, setAt: montana.now, grade: .regular))
        #expect(store.lastPrices == LastPrices(gasMilli: 3199))
        model.clearYourPrice()
        #expect(model.bar?.fuel.value == "$48.64" && model.bar?.yourPrice.text == nil && model.bar?.yourPrice.showsUseAverages == false)
        #expect(model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        #expect(store.tripCosts(tripID).gasPrice == nil)
    }

    @Test func invalidPriceKeepsTheOld() {
        let store = makeStore(), model = makeModel(store)
        let before = model.bar, revision = store.revision
        #expect(model.setYourPrice("21") == .invalid("Enter a price from $0.500 to $20.000"))
        #expect(model.setYourPrice("abc") == .invalid("Enter a price from $0.500 to $20.000"))
        #expect(model.bar == before && store.revision == revision && store.lastPrices == LastPrices())
    }

    @Test func gradeGuardOnTheTripPrice() throws {
        let truck = Vehicle(name: "Diesel Truck", kind: .diesel, fuelGrade: .diesel, combinedMPG: 20)
        let seed = CostsSeed(trips: [tripID: TripCostFields(gasPrice: TypedPrice(milli: 3098, setAt: montana.typedAt, grade: .regular))],
                             stops: montana.seed.stops, vehicles: CostsModelFixture.garage(truck, at: montana.typedAt))
        let bar = try #require(makeModel(makeStore(seed)).bar)
        #expect(bar.yourPrice.gradeNote == "Your $3.098 was for Regular")
        #expect(bar.yourPrice.text == "$3.098" && bar.yourPrice.showsUseAverages)
        #expect(bar.fuel.value == "–" && bar.fuel.caption == "25.1 gal · 0 of 5 legs priced")
        #expect(bar.gasLine == nil)
    }

    /// Waits for the model's own question, not a clock: in a whole-target run this answer once came after a ten-second wait had given up.
    @Test(.timeLimit(.minutes(5))) func tripGradeOverridesTheVehicle() async throws {
        var seed = libbyPriced
        seed.trips[tripID] = TripCostFields(fuelGrade: .premium)
        let store = makeStore(seed), prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3598, grade: .premium)])
        let model = makeModel(store, regional: .live(prices))
        model.open()
        let question = try #require(model.fetchTask)
        await costsAwaitQuestion(question)
        #expect(model.bar?.fuel.value == "$56.49")
        #expect(prices.calls == [.premium])
        #expect(model.bar?.gasLine == GasLineValue(label: "Gas price", value: "EIA Rocky Mountain average, week of Jun 7",
                                                   gradeNote: "$3.199 was for Regular", opensSummary: false))
        #expect(model.driveFuel[3].fuelLine == "3.3 gal · $11.87 at $3.598")
        #expect(store.vehicles.map(\.vehicle.fuelGrade) == [.regular])
        model.close()
    }

    @Test func aLegWithNoPrice() throws {
        let model = makeModel(makeStore(), regional: .off), bar = try #require(model.bar)
        #expect(bar.fuel == CostPairValue(label: "Fuel", value: "–", caption: "15.7 gal · 0 of 5 legs priced",
                                           spoken: "Fuel, no data, 15.7 gallons, 0 of 5 legs priced"))
        #expect(bar.total.value == "–" && bar.lodging.value == "$189.00" && bar.gasLine == nil && !model.isFindingRegionalPrice)
        // With a vehicle, an unpriced leg makes Fuel and Total "–" at every level (S1 is the no-vehicle case only).
        #expect(model.days.map(\.dayTotal.value) == ["–", "–"])
        #expect(model.driveFuel.allSatisfy { $0.showsAddPrice })
        #expect(model.driveFuel[0].fuelLine == "5.5 gal · no price" && model.driveFuel[0].spoken == "Fuel 5.5 gallons, no price")
        #expect(model.summary?.regionalOff == "Regional averages are off until their source is enabled")
        #expect(model.summary?.legs[0].fuel == "–" && model.summary?.legs[0].fuelCaption == "no price")
        #expect(model.summary?.foot == [formula32, "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy."])
    }

    @Test func partlyPricedDay() throws {
        let model = makeModel(makeStore(libbyPriced), regional: .off)
        #expect(model.bar?.fuel.caption == "15.7 gal · 2 of 5 legs priced")
        let day = model.days[1]
        #expect(day.fuel.value == "–" && day.fuel.caption == "8.4 gal · 2 of 3 legs priced" && day.dayTotal.value == "–")
        #expect(day.gasLine == nil)
        #expect(model.driveFuel.map(\.showsAddPrice) == [true, true, true, false, false])
        #expect(model.driveFuel[3].fuelLine == "3.3 gal · $10.56 at $3.199" && model.driveFuel[4].fuelLine == "2.3 gal · $7.36 at $3.199")
    }

    /// "15.7 gal · 4 of 5 legs priced" (2.5): the last leg leaves from a place with no state (outside the US), so no average serves it.
    @Test func partlyPricedTrip() throws {
        var basis = montana.basis
        basis.legStarts[4] = nil
        let model = makeModel(makeStore(), basis: basis), bar = try #require(model.bar)
        #expect(bar.fuel.value == "–" && bar.fuel.caption == "15.7 gal · 4 of 5 legs priced" && bar.total.value == "–")
        #expect(bar.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        #expect(model.days[1].fuel.caption == "8.4 gal · 2 of 3 legs priced")
        #expect(model.driveFuel[4].fuelLine == "2.3 gal · no price" && model.driveFuel[4].showsAddPrice)
        #expect(model.summary?.legs[4].fuel == "–" && model.summary?.legs[4].fuelCaption == "no price")
    }

    @Test func lastUsedOfferedOnlyWhereNoAverageServes() {
        var seed = montana.seed
        seed.lastPrices = LastPrices(gasMilli: 3098)
        #expect(makeModel(makeStore(seed), regional: .off).bar?.yourPrice.suggestion == "Use $3.098 (last used)")
        #expect(makeModel(makeStore(seed), regional: .off).summary?.yourPrice.suggestion == "Use $3.098 (last used)")
        #expect(makeModel(makeStore(seed)).bar?.yourPrice.suggestion == nil)
        seed.trips[tripID] = TripCostFields(gasPrice: TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular))
        #expect(makeModel(makeStore(seed), regional: .off).bar?.yourPrice.suggestion == nil)
    }

    /// 6.6, R8-3: the seeded week reads "latest available" from day 10 and is used through day 35.
    @Test func latestAvailableAndDay35() throws {
        let day10 = makeModel(makeStore(), now: Date(timeIntervalSince1970: 1_813_190_400))
        #expect(day10.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7, latest available")
        #expect(day10.bar?.fuel.value == "$48.64")
        #expect(day10.summary?.sources.first?.detail == "week of Jun 7, latest available · legs 1–5")
        #expect(makeModel(makeStore(), now: Date(timeIntervalSince1970: 1_815_436_799)).bar?.fuel.value == "$48.64")
        let day36 = try #require(makeModel(makeStore(), now: Date(timeIntervalSince1970: 1_815_436_800)).bar)
        #expect(day36.fuel.value == "–" && day36.fuel.caption == "15.7 gal · 0 of 5 legs priced" && day36.gasLine == nil)
    }

    // MARK: Vehicles

    @Test func noVehicle() throws {
        var seed = montana.seed
        seed.vehicles = []
        let model = makeModel(makeStore(seed)), bar = try #require(model.bar)
        #expect(bar.fuel == CostPairValue(label: "Fuel", value: "–", caption: "Choose Vehicle", captionIsAction: true, spoken: "Fuel, no data"))
        #expect(bar.gasLine == nil)
        #expect(bar.total == CostPairValue(label: "Total", value: "$189.00", caption: nil, spoken: "Total, 189 dollars"))
        #expect(model.driveFuel.allSatisfy { $0.fuelLine == nil && !$0.showsAddPrice && $0.spoken == nil })
        #expect(model.days[0].fuel == CostPairValue(label: "Fuel", value: "–", caption: nil, spoken: "Fuel, no data"))
        // With no vehicle a Day's Total is its Lodging, as the bar's is (2.5; lead 03:34Z S1), so the Days add up to the totals row.
        #expect(model.days.map(\.dayTotal.value) == ["$189.00", "–"])
        #expect(model.days[0].dayTotal.spoken == "Day total, 189 dollars")
        let summary = try #require(model.summary)
        #expect(summary.totals.total == "$189.00")
        #expect(summary.vehicleRow == "Choose Vehicle" && summary.showsChooseVehicle && summary.economy.isEmpty && summary.foot.isEmpty)
        #expect(summary.legs[0].fuel == "–" && summary.legs[0].fuelCaption == "–" && summary.legTotals.fuelCaption == nil)
    }

    /// 2.5 acceptance 10: the sample trip's cost state (X1, X2).
    @Test func canyonCountryState() throws {
        let canyon = CostsPreviewData.canyonCountryCosts()
        let now = canyon.now
        let model = TripCostsModel(tripID: canyon.basis.trip.id, store: InMemoryCostsStore(now: { now }), regional: .seeded([]),
                                   now: { now }, timeZone: CostsModelFixture.zone, locale: CostsModelFixture.locale, unit: .miles)
        model.update(canyon.basis)
        #expect(model.header == TripHeaderCostValues(days: "4 · 3 nights", distance: "432.7 mi"))
        let bar = try #require(model.bar)
        #expect(bar.fuel.value == "–" && bar.fuel.caption == "Choose Vehicle" && bar.fuel.captionIsAction)
        #expect(bar.lodging == CostPairValue(label: "Lodging", value: "–", caption: "2 nights · 2 unpriced",
                                             spoken: "Lodging, no data, 2 nights, 2 unpriced"))
        #expect(bar.total.value == "–" && bar.total.caption == "drives estimated" && bar.gasLine == nil)
        #expect(model.days.map(\.noPlaceToStay) == [false, false, true, false])
        let thursday = model.days[2]
        #expect(thursday.distance == "68.8 mi" && thursday.drivesEstimated)
        #expect([thursday.fuel.value, thursday.lodging.value, thursday.dayTotal.value] == ["–", "–", "–"])
    }

    @Test func electric() throws {
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let seed = CostsSeed(trips: [tripID: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                             vehicles: CostsModelFixture.garage(ev, at: montana.typedAt))
        let store = makeStore(seed), model = makeModel(store), bar = try #require(model.bar)
        #expect(bar.fuel == CostPairValue(label: "Fuel", value: "$20.05", caption: "125.3 kWh",
                                           spoken: "Fuel, 20 dollars 5 cents, 125.3 kilowatt hours at 0.160 dollars a kilowatt hour"))
        #expect(bar.total.value == "$209.05" && bar.gasLine == nil)
        #expect(bar.yourPrice == PriceFieldValue(label: "Your price", text: "$0.160", prompt: "Add", unit: "per kWh", caption: nil,
                                                 showsUseAverages: false, suggestion: nil, gradeNote: nil,
                                                 spokenLabel: "Electricity price", spokenValue: "16 cents per kilowatt hour"))
        #expect(model.driveFuel[0].fuelLine == "43.8 kWh · $7.01 at $0.160" && model.driveFuel[0].sourceLine == nil)
        let summary = try #require(model.summary)
        #expect(summary.vehicleRow == "Test EV · 25.0 kWh/100 mi" && summary.economy.isEmpty && summary.sources.isEmpty)
        #expect(summary.foot == ["Fuel = each leg's distance × 25.0 kWh/100 mi × that leg's price, rounded to the cent per leg; days and the trip add the rounded legs; a leg with no price makes its day's and the trip's fuel '–'."])
        #expect(model.setYourPrice("2.5") == .invalid("Enter a price from $0.010 to $2.000"))
        #expect(model.setYourPrice("0.15") == .saved)
        #expect(model.bar?.fuel.value == "$18.80")
        #expect(store.tripCosts(tripID).electricityPriceMilli == 150 && store.tripCosts(tripID).gasPrice == nil)
        #expect(store.lastPrices == LastPrices(electricityMilli: 150))
    }

    @Test func plugInHybrid() throws {
        let prime = Vehicle(name: "2024 Toyota Prius Prime", kind: .plugInHybrid, fuelGrade: .regular, combinedMPG: 52, kWhPer100Miles: 26)
        var seed = montana.seed
        seed.vehicles = CostsModelFixture.garage(prime, at: montana.typedAt)
        let model = makeModel(makeStore(seed)), bar = try #require(model.bar)
        #expect(bar.fuel.value == "$29.75" && bar.fuel.caption == "9.6 gal" && bar.yourPrice.unit == "per gallon")
        #expect(bar.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        #expect(model.summary?.phevNote == "Costed on gas only.")
        #expect(model.summary?.vehicleRow == "2024 Toyota Prius Prime · 52 mpg combined")
        #expect(model.summary?.foot.last == "Source: U.S. Energy Information Administration, published Tue, Jun 8")
    }

    @Test func customEconomy() throws {
        let store = makeStore(), model = makeModel(store)
        #expect(model.setBasis(.custom, customText: "27.5"))
        #expect(model.summary?.vehicleRow == "2023 Toyota Camry LE/SE · 27.5 mpg custom" && model.summary?.customText == "27.5")
        #expect(model.summary?.economy.map(\.isSelected) == [false, false, true])
        #expect(model.bar?.fuel.value == "$56.69" && model.bar?.fuel.caption == "18.3 gal")
        #expect(model.summary?.foot.first == formula32.replacingOccurrences(of: "÷ 32 mpg", with: "÷ 27.5 mpg"))
        #expect(!model.setBasis(.custom, customText: "250"))
        #expect(store.tripCosts(tripID).customMPG == 27.5)
        #expect(model.setBasis(.highway))
        #expect(model.summary?.vehicleRow == "2023 Toyota Camry LE/SE · 39 mpg highway" && store.tripCosts(tripID).customMPG == 27.5)
    }

    /// His own figure keeps its decimal however round (lead 03:23Z, core patch `custom:`); EPA figures stay whole.
    @Test func customThirtyKeepsItsDecimal() throws {
        let store = makeStore(), model = makeModel(store)
        #expect(model.setBasis(.custom, customText: "30"))
        #expect(store.tripCosts(tripID).customMPG == 30)
        let summary = try #require(model.summary)
        #expect(summary.vehicleRow == "2023 Toyota Camry LE/SE · 30.0 mpg custom" && summary.customText == "30.0")
        #expect(summary.foot.first == formula32.replacingOccurrences(of: "÷ 32 mpg", with: "÷ 30.0 mpg"))
        #expect(summary.economy.map(\.value) == ["32", "39", nil] as [String?])
        #expect(model.bar?.fuel.value == "$51.43" && model.bar?.fuel.caption == "16.6 gal")
    }

    /// A vehicle chosen in the trip takes its own grade: the trip's grade is cleared in the same undo step.
    @Test func aNewVehicleTakesItsOwnGrade() throws {
        let truck = Vehicle(name: "Diesel Truck", kind: .diesel, fuelGrade: .diesel, combinedMPG: 20)
        var seed = montana.seed
        seed.vehicles.append(GarageVehicle(vehicle: truck, isDefault: false, createdAt: montana.now, updatedAt: montana.now))
        seed.trips[tripID] = TripCostFields(fuelGrade: .premium)
        let undo = UndoManager()
        undo.groupsByEvent = false
        let now = montana.now
        let store = InMemoryCostsStore(now: { now }, seed: seed), model = makeModel(store)
        model.undoManager = undo
        #expect(model.inputs?.vehicle?.fuelGrade == .premium)
        undo.beginUndoGrouping()
        model.setVehicle(truck.id)
        undo.endUndoGrouping()
        #expect(store.tripCosts(tripID) == TripCostFields(vehicleID: truck.id))
        #expect(undo.undoActionName == "Change Vehicle")
        #expect(model.inputs?.vehicle?.name == "Diesel Truck" && model.inputs?.vehicle?.fuelGrade == .diesel)
        undo.undo()
        #expect(store.tripCosts(tripID) == TripCostFields(fuelGrade: .premium))
        model.update(montana.basis)
        #expect(model.inputs?.vehicle?.name == "2023 Toyota Camry LE/SE" && model.inputs?.vehicle?.fuelGrade == .premium)
    }

    /// Each action is one undo step under its own name; a kWh price never says Gas.
    @Test func undoNames() {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let now = montana.now
        let store = InMemoryCostsStore(now: { now }, seed: montana.seed), model = makeModel(store)
        model.undoManager = undo
        func step(_ change: () -> Void) {
            undo.beginUndoGrouping()
            change()
            undo.endUndoGrouping()
        }
        step { _ = model.setYourPrice("3.199") }
        #expect(undo.undoActionName == "Change Gas Price")
        step { model.clearYourPrice() }
        #expect(undo.undoActionName == "Use Averages")
        step { _ = model.setBasis(.highway) }
        #expect(undo.undoActionName == "Change Economy")
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        step { store.saveVehicle(ev, makeDefault: true, actionName: "Add Vehicle", undoManager: undo) }
        step { _ = model.setYourPrice("0.15") }
        #expect(undo.undoActionName == "Change Electricity Price")
        undo.undo()
        #expect(store.tripCosts(tripID).electricityPriceMilli == nil && store.tripCosts(tripID).fuelBasis == .highway)
    }

    // MARK: Nights (2.5, R8-1, R8-2)

    @Test func stayPastTheTrip() throws {
        var seed = montana.seed
        seed.stops[lodge]?.stayNights = 3
        seed.stops[lodge]?.stayTotalCents = 56_700
        let model = makeModel(makeStore(seed)), bar = try #require(model.bar)
        #expect(model.header?.days == "2 · 2 nights")
        #expect(bar.lodging.value == "$378.00" && bar.lodging.caption == "2 nights" && bar.total.value == "$426.64")
        #expect(model.days.map(\.dayTotal.value) == ["$211.62", "$215.02"])
        #expect(model.days[1].lodging.value == "$189.00")
        #expect(model.summary?.lodging == [LodgingRowValue(stopID: lodge, title: "Lodge at Whitefish Lake · 2 nights · $378.00",
                                                           note: "2 of 3 nights in this trip", showsAddPrice: false)])
        #expect(model.summary?.lodgingTotal == "$378.00")
    }

    @Test func unpricedLodgingRow() throws {
        var seed = montana.seed
        seed.stops[lodge]?.stayTotalCents = nil
        let model = makeModel(makeStore(seed)), bar = try #require(model.bar)
        #expect(model.summary?.lodging == [LodgingRowValue(stopID: lodge, title: "Lodge at Whitefish Lake · 1 night · no price", note: nil,
                                                           showsAddPrice: true)])
        #expect(bar.lodging.value == "–" && bar.lodging.caption == "1 night · 1 unpriced" && model.summary?.lodgingTotal == "–")
        #expect(bar.total.value == "$48.64")
    }

    /// 2.5 acceptance 16.
    @Test func spokaneStay() throws {
        var basis = montana.basis
        basis.trip.stops[4].kind = .lodging
        var seed = montana.seed
        seed.stops[spokane] = StopCostFields(role: .lodging, stayTotalCents: 12_000)
        let model = makeModel(makeStore(seed), basis: basis), bar = try #require(model.bar)
        #expect(model.header?.days == "2 · 2 nights")
        #expect(bar.lodging.value == "$309.00" && bar.lodging.caption == "2 nights" && bar.total.value == "$357.64")
        #expect(model.days[1].lodging.value == "$120.00")
    }

    /// A Fuel stop he skips prices nothing (REVIEW-TC3A S2): Libby's $3.199 is passed by, so frame 20 reads as case A.
    @Test func aSkippedFuelStopPricesNothing() throws {
        var seed = libbyPriced
        seed.stops[libby]?.isSkipped = true
        let model = makeModel(makeStore(seed))
        #expect(model.bar?.fuel.value == "$48.64" && model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        #expect(model.driveFuel[3].fuelLine == "3.3 gal · $10.22 at $3.098")
    }

    /// A stored role yields to a kind changed elsewhere (REVIEW-TC3C S3): Libby stored as Fuel with $3.199, then made Lodging in the
    /// builder, is a stay, and its pump price prices nothing.
    @Test func aStoredRoleYieldsToTheKind() throws {
        #expect(StopRole.of(.waypoint, stored: .fuel) == .fuel && StopRole.of(.lodging, stored: .fuel) == .lodging)
        #expect(StopRole.of(.light, stored: nil) == .photo && StopRole.of(.waypoint, stored: .lodging) == .waypoint)
        var basis = montana.basis
        basis.trip.stops[2].kind = .lodging
        let model = makeModel(makeStore(libbyPriced), basis: basis)
        #expect(model.bar?.fuel.value == "$48.64" && model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        #expect(model.summary?.lodging.map(\.title) == ["Lodge at Whitefish Lake · 1 night · $189.00", "Libby · 1 night · no price"])
    }

    /// Custom chosen before he types a figure: the basis named alone, no formula (REVIEW-TC3A N4), and the figures unknown.
    @Test func customWithNoFigure() throws {
        let model = makeModel(makeStore())
        #expect(model.setBasis(.custom))
        let summary = try #require(model.summary)
        #expect(summary.vehicleRow == "2023 Toyota Camry LE/SE · Custom" && summary.customText == nil)
        #expect(summary.foot == ["Source: U.S. Energy Information Administration, published Tue, Jun 8",
                                 "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy."])
        #expect(model.bar?.fuel.value == "–" && model.bar?.fuel.caption == nil)
    }

    /// His trip price, passed over for its grade while an average prices the legs, is noted once, under Your price, not under the gas
    /// line too (REVIEW-TC3A N1).
    @Test func theTripPricesGradeNoteIsSaidOnce() throws {
        let truck = Vehicle(name: "Diesel Truck", kind: .diesel, fuelGrade: .diesel, combinedMPG: 20)
        let seed = CostsSeed(trips: [tripID: TripCostFields(gasPrice: TypedPrice(milli: 3098, setAt: montana.typedAt, grade: .regular))],
                             stops: montana.seed.stops, vehicles: CostsModelFixture.garage(truck, at: montana.typedAt))
        let diesel = RegionalAverage(area: .padd4, grade: .diesel, priceMilli: 3899, week: montana.seededAverage.week,
                                     published: montana.seededAverage.published)
        let bar = try #require(makeModel(makeStore(seed), regional: .seeded([diesel])).bar)
        #expect(bar.fuel.value == "$97.87")
        #expect(bar.gasLine == GasLineValue(label: "Gas price", value: "EIA Rocky Mountain average, week of Jun 7", gradeNote: nil,
                                            opensSummary: false))
        #expect(bar.yourPrice.gradeNote == "Your $3.098 was for Regular")
    }

    /// Whitefish for 2 nights ($300.01) and Libby for 1 ($120.00) share night 1: each Summary row is the core's own count
    /// (`TripCostInputs.stays`), and the rows, the days and the bar add up.
    @Test func twoStaysShareANight() throws {
        var basis = montana.basis
        basis.trip.stops[2].kind = .lodging
        var seed = montana.seed
        seed.stops[lodge]?.stayNights = 2
        seed.stops[lodge]?.stayTotalCents = 30_001
        seed.stops[libby] = StopCostFields(role: .lodging, stayNights: 1, stayTotalCents: 12_000)
        let model = makeModel(makeStore(seed), basis: basis), summary = try #require(model.summary)
        #expect(summary.lodging == [
            LodgingRowValue(stopID: lodge, title: "Lodge at Whitefish Lake · 2 nights · $300.01", note: nil, showsAddPrice: false),
            LodgingRowValue(stopID: libby, title: "Libby · 1 night · $120.00", note: nil, showsAddPrice: false),
        ])
        #expect(summary.lodgingTotal == "$420.01" && model.bar?.lodging.caption == "2 nights" && model.header?.days == "2 · 2 nights")
        #expect(model.days.map(\.lodging.value) == ["$150.01", "$270.00"])
        #expect(model.days.map(\.dayTotal.value) == ["$172.63", "$296.02"] && model.bar?.total.value == "$468.65")
    }

    /// `refresh()` re-reads the store with the plan it has (REVIEW-TC3A S4); before the first `update` it does nothing.
    @Test func refreshRereadsTheStore() {
        let store = makeStore(), now = montana.now
        let fresh = TripCostsModel(tripID: tripID, store: store, regional: .off, now: { now }, timeZone: CostsModelFixture.zone,
                                   locale: CostsModelFixture.locale, unit: .miles)
        fresh.refresh()
        #expect(fresh.bar == nil && fresh.summary == nil && fresh.inputs == nil)
        let model = makeModel(store)
        var libbyFields = store.stopCosts(libby)
        libbyFields.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        store.setStopCosts(libbyFields, for: libby, actionName: "Price Here")
        #expect(model.bar?.fuel.value == "$48.64")
        model.refresh()
        #expect(model.bar?.fuel.value == "$49.21")
    }

    // MARK: Loading, empty, metric

    /// L5: a drive loading makes every figure over it "–", and its row has no fuel line.
    @Test func aDriveLoading() throws {
        var basis = montana.basis
        basis.pending = [lodge]
        let model = makeModel(makeStore(), basis: basis), bar = try #require(model.bar)
        #expect(bar.fuel == CostPairValue(label: "Fuel", value: "–", caption: nil, spoken: "Fuel, no data"))
        #expect(bar.total.value == "–" && bar.lodging.value == "$189.00" && model.header?.distance == "–")
        #expect(model.days[0].distance == "–" && model.days[0].fuel.caption == nil && model.days[0].dayTotal.value == "–")
        #expect(model.days[1].fuel.value == "$26.02")
        #expect(model.driveFuel[1].fuelLine == nil && !model.driveFuel[1].showsAddPrice && model.driveFuel[1].spoken == nil)
        #expect(model.threeDistances[lodge] == "– from Logan Pass · – today · – from Great Falls")
        #expect(model.summary?.legs[1] == LegRowValue(title: "2 · Logan Pass → Lodge at Whitefish Lake", distance: "–", driveMinutes: 89,
                                                      fuel: "–", fuelCaption: "–",
                                                      spoken: "Leg 2, Logan Pass to Lodge at Whitefish Lake, Distance no data, Drive 1 hour 29 minutes, Fuel no data"))
    }

    @Test func emptyTrip() throws {
        let trip = Trip(name: "Empty", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: 2)
        let basis = TripCostBasis(trip: trip, layout: TripDayLayout(groups: []), legStarts: [], pending: [],
                                  driving: DrivingMinutes(perLeg: [], perDay: [0, 0], trip: 0), stopNames: [:], startName: nil)
        let now = montana.now
        let model = TripCostsModel(tripID: trip.id, store: InMemoryCostsStore(now: { now }, seed: CostsSeed(vehicles: montana.seed.vehicles)),
                                   regional: .off, now: { now }, timeZone: CostsModelFixture.zone, locale: CostsModelFixture.locale,
                                   unit: .miles)
        #expect(model.bar == nil && model.header == nil && model.summary == nil)
        model.update(basis)
        #expect(model.bar == nil)
        #expect(model.header == TripHeaderCostValues(days: "2 · 1 night", distance: "0.0 mi"))
        let summary = try #require(model.summary)
        #expect(summary.vehicleRow == "2023 Toyota Camry LE/SE · 32 mpg combined" && summary.economy.count == 3)
        #expect(summary.regionalOff == "Regional averages are off until their source is enabled")
        #expect(summary.days.isEmpty && summary.legs.isEmpty && summary.lodging.isEmpty && summary.sources.isEmpty && summary.foot.isEmpty)
        #expect(model.driveFuel.isEmpty && model.threeDistances.isEmpty)
    }

    @Test func metricRegion() throws {
        let model = makeModel(makeStore(), unit: .kilometers)
        #expect(model.header?.distance == "806.6 km")
        #expect(model.days.map(\.distance) == ["375.6 km", "431.0 km"])
        #expect(model.bar?.fuel.value == "$48.64" && model.bar?.fuel.caption == "15.7 gal")
        #expect(model.threeDistances[sandpoint] == "169.5 km from Libby · 313.7 km today · 689.3 km from Great Falls")
        #expect(model.summary?.legs[0].distance == "281.6 km" && model.summary?.legTotals.distance == "806.6 km")
    }

    // MARK: Writes and the store

    @Test func storeChangeRecomputes() async throws {
        let store = makeStore(), model = makeModel(store)
        model.open()
        var libbyFields = store.stopCosts(libby)
        libbyFields.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        store.setStopCosts(libbyFields, for: libby, actionName: "Price Here")
        #expect(model.bar?.fuel.value == "$48.64")
        #expect(await costsEventually { model.bar?.fuel.value == "$49.21" })
        model.close()
    }

    /// Closed, nothing watches the store: the writer calls `update`, which re-reads the store even with the same basis.
    @Test func closedModelWaitsForUpdate() throws {
        let store = makeStore(), model = makeModel(store)
        var libbyFields = store.stopCosts(libby)
        libbyFields.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        store.setStopCosts(libbyFields, for: libby, actionName: "Price Here")
        // No observation is armed, so no recompute can come later: a closed model never arms one (`armObservation`'s guard), and
        // `observing` is set synchronously when it does. Read straight after the write; nothing to wait for.
        #expect(!model.observing)
        #expect(model.bar?.fuel.value == "$48.64")
        model.update(montana.basis)
        #expect(model.bar?.fuel.value == "$49.21")
    }

    @Test func nothingStoredFromApple() {
        let store = makeStore(), model = makeModel(store)
        _ = model.setYourPrice("3.199")
        model.setBasis(.custom, customText: "27.5")
        model.setVehicle(camry.id)
        model.clearYourPrice()
        model.open()
        model.update(montana.basis)
        model.close()
        let expected = CostsSeed(trips: [tripID: TripCostFields(vehicleID: camry.id, fuelBasis: .custom, customMPG: 27.5)],
                                 stops: montana.seed.stops, vehicles: montana.seed.vehicles, lastPrices: LastPrices(gasMilli: 3199))
        #expect(store.contents == expected)
        let now = montana.now
        #expect(InMemoryCostsStore(now: { now }, seed: store.contents).contents == expected)
    }

    @Test func containerMakesTheModelOnlyWithAStore() throws {
        let container = try AppContainer.test()
        let store = try #require(container.makeCostsStore())
        #expect(container.makeTripCostsModel(tripID: tripID, store: store, regional: .off, locale: CostsModelFixture.locale, undoManager: nil) != nil)
        #expect(container.makeTripCostsModel(tripID: tripID, store: nil, regional: .off, undoManager: nil) == nil)
    }
}
