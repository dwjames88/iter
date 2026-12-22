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

    let formula32 = "Fuel = each leg's gallons × that leg's price, rounded to the cent. Gallons = the leg's distance ÷ 32 mpg, rounded to a tenth. Days and the trip add the rounded legs; a leg with no price makes its day's and the trip's fuel '–'."

    // MARK: The sample, case A

    @Test func montanaCostsBar() throws {
        let bar = try #require(makeModel(makeStore()).bar)
        #expect(bar.fuel == CostPairValue(label: "Fuel", value: "$48.64", caption: "15.7 gal",
                                           spoken: "Fuel, 48 dollars 64 cents, 15.7 gallons"))
        #expect(bar.lodging == CostPairValue(label: "Lodging", value: "$189.00", caption: "1 night", spoken: "Lodging, 189 dollars, 1 night"))
        #expect(bar.total == CostPairValue(label: "Total", value: "$237.64", caption: nil, spoken: "Total, 237 dollars 64 cents"))
        #expect(bar.gasLine == GasLineValue(label: "Gas price", value: "EIA Rocky Mountain average, week of Jun 7", gradeNote: nil,
                                            opensSummary: false))
        #expect(bar.yourPrice == PriceFieldValue(label: "Your price", text: nil, prompt: "Add", unit: "per gallon", caption: nil,
                                                 showsUseAverages: false, suggestion: nil, gradeNote: nil, spokenLabel: "Gas price",
                                                 spokenValue: "none entered, per gallon",
                                                 focusCaption: "Replaces the regional average on 5 legs"))
    }

    @Test func montanaHeader() {
        #expect(makeModel(makeStore()).header == TripHeaderCostValues(days: "2 · 1 night", distance: "501.2 mi"))
    }

    @Test func montanaDays() throws {
        let days = makeModel(makeStore()).days
        try #require(days.count == 2)
        #expect(days[0] == DayCostValues(
            dayIndex: 0, distance: "233.4 mi", distanceSpoken: "233.4 miles",
            fuel: CostPairValue(label: "Fuel", value: "$22.62", caption: "7.3 gal",
                                spoken: "Fuel, 22 dollars 62 cents, 7.3 gallons"),
            lodging: CostPairValue(label: "Lodging", value: "$189.00", caption: nil, spoken: "Lodging, 189 dollars"),
            dayTotal: CostPairValue(label: "Day total", value: "$211.62", caption: nil, spoken: "Day total, 211 dollars 62 cents"),
            gasLine: nil, noPlaceToStay: false, drivesEstimated: false, drivingMinutes: 314, driving: "5\u{00A0}h 14\u{00A0}min",
            drivingSpoken: "5 hours 14 minutes"))
        #expect(days[1] == DayCostValues(
            dayIndex: 1, distance: "267.8 mi", distanceSpoken: "267.8 miles",
            fuel: CostPairValue(label: "Fuel", value: "$26.02", caption: "8.4 gal",
                                spoken: "Fuel, 26 dollars 2 cents, 8.4 gallons"),
            lodging: CostPairValue(label: "Lodging", value: "–", caption: nil, spoken: "Lodging, no data"),
            dayTotal: CostPairValue(label: "Day total", value: "$26.02", caption: nil, spoken: "Day total, 26 dollars 2 cents"),
            gasLine: nil, noPlaceToStay: false, drivesEstimated: false, drivingMinutes: 303, driving: "5\u{00A0}h 3\u{00A0}min",
            drivingSpoken: "5 hours 3 minutes"))
    }

    @Test func montanaDriveFuel() {
        let rows = makeModel(makeStore()).driveFuel
        #expect(rows.map(\.toStopID) == montana.stopIDs)
        #expect(rows.map(\.fuelLine) == ["5.5 gal · $17.04 at $3.098", "1.8 gal · $5.58 at $3.098", "2.8 gal · $8.67 at $3.098",
                                         "3.3 gal · $10.22 at $3.098", "2.3 gal · $7.13 at $3.098"] as [String?])
        #expect(rows.allSatisfy { $0.sourceLine == nil && $0.sourceLines.isEmpty && !$0.showsAddPrice })
        #expect(rows.first?.spoken == "Fuel 5.5 gallons, 17 dollars 4 cents, at 3 dollars 9.8 cents per gallon")
    }

    @Test func threeDistancesSandpoint() {
        #expect(makeModel(makeStore()).threeDistances[sandpoint] == "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls")
    }

    @Test func summaryMontana() throws {
        let model = makeModel(makeStore()), summary = try #require(model.summary)
        #expect(summary.vehicleRow == "2023 Toyota Camry LE/SE · 32 mpg combined" && !summary.showsChooseVehicle)
        #expect(summary.vehicleRowLines == ["2023 Toyota Camry LE/SE", "32 mpg combined"])
        #expect(summary.vehicleRowSpoken == "2023 Toyota Camry LE/SE, 32 miles per gallon combined")
        #expect(summary.economy == [EconomyOption(basis: .combined, title: "Combined", value: "32", isSelected: true),
                                    EconomyOption(basis: .highway, title: "Highway", value: "39", isSelected: false),
                                    EconomyOption(basis: .custom, title: "Custom", value: nil, isSelected: false)])
        #expect(summary.customEconomy == PriceFieldValue.customEconomy(mpg: nil, locale: CostsModelFixture.locale))
        #expect(summary.customEconomy?.text == nil && summary.customEconomy?.unit == "mpg")
        #expect(summary.phevNote == nil && summary.regionalOff == nil)
        #expect(summary.yourPrice == model.bar?.yourPrice)
        #expect(summary.sources == [SourceRowValue(title: "EIA Rocky Mountain average · $3.098", detail: "week of Jun 7 · legs 1–5", gradeNote: nil,
                                                   spoken: "EIA Rocky Mountain average, week of Jun 7, 3 dollars 9.8 cents per gallon, legs 1 to 5")])
        #expect(summary.days == model.days)
        #expect(summary.totals == StatRowValue(distance: "501.2 mi", drivingMinutes: 617, driving: "10\u{00A0}h 17\u{00A0}min", fuel: "$48.64",
                                               fuelCaption: nil, lodging: "$189.00",
                                               total: "$237.64", totalCaption: nil, spoken: "Total, Distance 501.2 miles, Driving 10 hours 17 minutes, Fuel 48 dollars 64 cents, Lodging 189 dollars, Total 237 dollars 64 cents"))
        #expect(summary.legs.map(\.title) == ["1 · Great Falls → Logan Pass", "2 · Logan Pass → Lodge at Whitefish Lake",
                                              "3 · Lodge at Whitefish Lake → Libby", "4 · Libby → Sandpoint", "5 · Sandpoint → Spokane"])
        #expect(summary.legs[0] == LegRowValue(title: "1 · Great Falls → Logan Pass", distance: "175.0 mi", driveMinutes: 225, fuel: "$17.04",
                                               fuelCaption: "5.5 gal at $3.098", spoken: "Leg 1, Great Falls to Logan Pass, Distance 175.0 miles, Drive 3 hours 45 minutes, Fuel 17 dollars 4 cents, 5.5 gallons at 3 dollars 9.8 cents per gallon"))
        #expect(summary.legs[4] == LegRowValue(title: "5 · Sandpoint → Spokane", distance: "72.9 mi", driveMinutes: 85, fuel: "$7.13",
                                               fuelCaption: "2.3 gal at $3.098", spoken: "Leg 5, Sandpoint to Spokane, Distance 72.9 miles, Drive 1 hour 25 minutes, Fuel 7 dollars 13 cents, 2.3 gallons at 3 dollars 9.8 cents per gallon"))
        #expect(summary.legTotals == StatRowValue(distance: "501.2 mi", drivingMinutes: 617, driving: "10\u{00A0}h 17\u{00A0}min", fuel: "$48.64",
                                                  fuelCaption: "15.7 gal",
                                                  lodging: nil, total: nil, totalCaption: nil, spoken: "Total, Distance 501.2 miles, Drive 10 hours 17 minutes, Fuel 48 dollars 64 cents, 15.7 gallons"))
        #expect(summary.lodging == [LodgingRowValue(stopID: lodge, title: "Lodge at Whitefish Lake · 1 night · $189.00",
                                                    line: "Lodge at Whitefish Lake · 1 night", amount: "$189.00", note: nil,
                                                    showsAddPrice: false, spoken: "Lodge at Whitefish Lake, 1 night, 189 dollars")])
        #expect(summary.lodgingTotal == "$189.00" && summary.lodgingTotalSpoken == "Total, 189 dollars")
        #expect(summary.economy.map(\.segmentTitle) == ["Combined 32", "Highway 39", "Custom"])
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
        #expect(rows.map(\.sourceLines) == [[], [], ["EIA Rocky Mountain average,", "week of Jun 7"], ["Libby,", "entered Jun 11"],
                                            ["Libby,", "entered Jun 11"]])
        #expect(rows[2].fuelLine == "2.8 gal · $8.67 at $3.098")
        #expect(rows[3].fuelLine == "3.3 gal · $10.56 at $3.199" && rows[4].fuelLine == "2.3 gal · $7.36 at $3.199")
        #expect(rows[3].spoken == "Fuel 3.3 gallons, 10 dollars 56 cents, at 3 dollars 19.9 cents per gallon, Libby, entered Jun 11")
        #expect(model.summary?.sources == [
            SourceRowValue(title: "EIA Rocky Mountain average · $3.098", detail: "week of Jun 7 · legs 1–3", gradeNote: nil,
                           spoken: "EIA Rocky Mountain average, week of Jun 7, 3 dollars 9.8 cents per gallon, legs 1 to 3"),
            SourceRowValue(title: "Libby · $3.199", detail: "entered Jun 11 · legs 4–5", gradeNote: nil,
                           spoken: "Libby, entered Jun 11, 3 dollars 19.9 cents per gallon, legs 4 to 5"),
        ])
    }

    /// 2.5 acceptance 13 and DESIGN 6.1's worked figure: $3.199 typed for the trip gives $50.23, the sum of the rounded legs.
    @Test func typedTripPriceReprices() throws {
        let store = makeStore(), model = makeModel(store)
        #expect(model.setYourPrice("3.199") == .saved)
        let bar = try #require(model.bar)
        #expect(bar.fuel.value == "$50.23" && bar.total.value == "$239.23")
        #expect(bar.yourPrice?.text == "$3.199" && bar.yourPrice?.showsUseAverages == true)
        #expect(bar.gasLine?.value == "Your price, entered Jun 12")
        #expect(model.days.map(\.fuel.value) == ["$23.35", "$26.88"])
        #expect(model.driveFuel[0].fuelLine == "5.5 gal · $17.59 at $3.199")
        #expect(model.summary?.yourPrice.caption == "entered Jun 12")
        #expect(model.summary?.sources.map(\.spoken) == ["Your price, entered Jun 12, 3 dollars 19.9 cents per gallon, legs 1 to 5"])
        #expect(store.tripCosts(tripID).gasPrice == TypedPrice(milli: 3199, setAt: montana.now, grade: .regular))
        #expect(store.lastPrices == LastPrices(gasMilli: 3199))
        model.clearYourPrice()
        #expect(model.bar?.fuel.value == "$48.64" && model.bar?.yourPrice?.text == nil && model.bar?.yourPrice?.showsUseAverages == false)
        #expect(model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        #expect(store.tripCosts(tripID).gasPrice == nil)
    }

    @Test func invalidPriceKeepsTheOld() {
        let store = makeStore(), model = makeModel(store)
        let before = model.bar, revision = store.revision
        #expect(model.setYourPrice("21") == .invalid("Enter a price from $0.500 to $20.000"))
        // The one reading of a result for every field: its message, nil when saved.
        #expect(model.setYourPrice("21").message == "Enter a price from $0.500 to $20.000" && PriceEntryResult.saved.message == nil)
        #expect(model.setYourPrice("abc") == .invalid("Enter a price from $0.500 to $20.000"))
        #expect(model.bar == before && store.revision == revision && store.lastPrices == LastPrices())
    }

    /// R12-5: an emptied price field clears that price, as Trip Settings' does; nothing is written when nothing is stored.
    @Test func anEmptiedFieldClearsThePrice() throws {
        let store = makeStore(), model = makeModel(store)
        let revision = store.revision
        #expect(model.setYourPrice("  ") == .saved && store.revision == revision)
        #expect(model.setYourPrice("3.199") == .saved && store.tripCosts(tripID).gasPrice != nil)
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        costsStep(undo) { #expect(model.setYourPrice("") == .saved) }
        #expect(store.tripCosts(tripID).gasPrice == nil && store.lastPrices == LastPrices(gasMilli: 3199))
        // The same path as the field's Clear (`clearYourPrice()`): a gas price emptied is undone as Use Averages.
        #expect(undo.undoActionName == "Use Averages")
        #expect(model.bar?.fuel.value == "$48.64" && model.bar?.yourPrice?.text == nil)
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let electric = makeStore(CostsSeed(trips: [tripID: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                                           vehicles: CostsModelFixture.garage(ev, at: montana.typedAt)))
        #expect(makeModel(electric).setYourPrice(" ") == .saved && electric.tripCosts(tripID).electricityPriceMilli == nil)
    }

    @Test func gradeGuardOnTheTripPrice() throws {
        let truck = Vehicle(name: "Diesel Truck", kind: .diesel, fuelGrade: .diesel, combinedMPG: 20)
        let seed = CostsSeed(trips: [tripID: TripCostFields(gasPrice: TypedPrice(milli: 3098, setAt: montana.typedAt, grade: .regular))],
                             stops: montana.seed.stops, vehicles: CostsModelFixture.garage(truck, at: montana.typedAt))
        let bar = try #require(makeModel(makeStore(seed)).bar)
        #expect(bar.yourPrice?.gradeNote == "Your $3.098 was for Regular")
        #expect(bar.yourPrice?.text == "$3.098" && bar.yourPrice?.showsUseAverages == true)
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
        // Libby's Regular price, passed over for Premium, is said in the source row's sentence too.
        #expect(model.summary?.sources.map(\.spoken)
                == ["EIA Rocky Mountain average, week of Jun 7, 3 dollars 59.8 cents per gallon, legs 1 to 5, 3 dollars 19.9 cents per gallon was for Regular"])
        #expect(store.vehicles.map(\.vehicle.fuelGrade) == [.regular])
        model.close()
    }

    @Test func aLegWithNoPrice() throws {
        let model = makeModel(makeStore(), regional: .off), bar = try #require(model.bar)
        #expect(bar.fuel == CostPairValue(label: "Fuel", value: "–", caption: "15.7 gal · 0 of 5 legs priced",
                                           spoken: "Fuel, no data, 15.7 gallons, 0 of 5 legs priced"))
        #expect(bar.total.value == "–" && bar.lodging.value == "$189.00" && bar.gasLine == nil && !model.isFindingRegionalPrice)
        // With a vehicle, an unpriced leg makes Fuel and Total "–" at every level (Total is the Lodging alone only with no vehicle).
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
        // Partly priced, the Total is "–" with no "lodging only": that caption is the no-vehicle state's alone.
        #expect(bar.total.caption == nil && model.days.allSatisfy { $0.dayTotal.caption == nil })
        #expect(bar.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        #expect(model.days[1].fuel.caption == "8.4 gal · 2 of 3 legs priced")
        #expect(model.driveFuel[4].fuelLine == "2.3 gal · no price" && model.driveFuel[4].showsAddPrice)
        #expect(model.summary?.legs[4].fuel == "–" && model.summary?.legs[4].fuelCaption == "no price")
    }

    @Test func lastUsedOfferedOnlyWhereNoAverageServes() {
        var seed = montana.seed
        seed.lastPrices = LastPrices(gasMilli: 3098)
        #expect(makeModel(makeStore(seed), regional: .off).bar?.yourPrice?.suggestion == "Use $3.098 (last used)")
        #expect(makeModel(makeStore(seed), regional: .off).summary?.yourPrice.suggestion == "Use $3.098 (last used)")
        #expect(makeModel(makeStore(seed)).bar?.yourPrice?.suggestion == nil)
        seed.trips[tripID] = TripCostFields(gasPrice: TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular))
        #expect(makeModel(makeStore(seed), regional: .off).bar?.yourPrice?.suggestion == nil)
    }

    /// 6.6, R8-3: the seeded week reads "latest available" from day 10 and is used through day 35.
    @Test func latestAvailableAndDay35() throws {
        let day10 = makeModel(makeStore(), now: Date(timeIntervalSince1970: 1_813_190_400))
        #expect(day10.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7, latest available")
        #expect(day10.bar?.fuel.value == "$48.64")
        #expect(day10.summary?.sources.first?.detail == "week of Jun 7, latest available · legs 1–5")
        #expect(day10.summary?.sources.first?.spoken
                == "EIA Rocky Mountain average, week of Jun 7, latest available, 3 dollars 9.8 cents per gallon, legs 1 to 5")
        #expect(makeModel(makeStore(), now: Date(timeIntervalSince1970: 1_815_436_799)).bar?.fuel.value == "$48.64")
        let day36 = try #require(makeModel(makeStore(), now: Date(timeIntervalSince1970: 1_815_436_800)).bar)
        #expect(day36.fuel.value == "–" && day36.fuel.caption == "15.7 gal · 0 of 5 legs priced" && day36.gasLine == nil)
    }

    // MARK: Vehicles

    /// No vehicle and no stay priced: Total is Lodging's dash, so no caption; "lodging only" names a figure, never a dash.
    @Test func noVehicleAndNoPricedStayIsADashWithNoCaption() throws {
        var seed = montana.seed
        seed.vehicles = []
        seed.stops[lodge]?.stayTotalCents = nil
        let model = makeModel(makeStore(seed)), bar = try #require(model.bar)
        #expect(bar.total == CostPairValue(label: "Total", value: "–", caption: nil, spoken: "Total, no data"))
        #expect(model.days.map(\.dayTotal.caption) == [nil, nil] as [String?] && model.summary?.totals.totalCaption == nil)
    }

    @Test func noVehicle() throws {
        var seed = montana.seed
        seed.vehicles = []
        let model = makeModel(makeStore(seed)), bar = try #require(model.bar)
        #expect(bar.fuel == CostPairValue(label: "Fuel", value: "–", caption: "Choose Vehicle", captionIsAction: true, spoken: "Fuel, no data"))
        // No price field on the bar with no vehicle (2.5, frame 10); Summary still takes one.
        #expect(bar.gasLine == nil && bar.yourPrice == nil)
        // Total is the Lodging alone, and says so: "lodging only", spoken with the total.
        #expect(bar.total == CostPairValue(label: "Total", value: "$189.00", caption: "lodging only", spoken: "Total, 189 dollars, lodging only"))
        #expect(model.driveFuel.allSatisfy { $0.fuelLine == nil && !$0.showsAddPrice && $0.spoken == nil })
        #expect(model.days[0].fuel == CostPairValue(label: "Fuel", value: "–", caption: nil, spoken: "Fuel, no data"))
        // With no vehicle a Day's Total is its Lodging, as the bar's is (2.5), so the Days add up to the totals row.
        #expect(model.days.map(\.dayTotal.value) == ["$189.00", "–"])
        // A day with a stay says "lodging only"; day 2, no stay and no vehicle, is a dash with no caption.
        #expect(model.days.map(\.dayTotal.caption) == ["lodging only", nil] as [String?])
        #expect(model.days[0].dayTotal.spoken == "Day total, 189 dollars, lodging only" && model.days[1].dayTotal.spoken == "Day total, no data")
        let summary = try #require(model.summary)
        #expect(summary.totals.total == "$189.00" && summary.totals.totalCaption == "lodging only" && summary.legTotals.totalCaption == nil)
        #expect(summary.totals.spoken.hasSuffix("Lodging 189 dollars, Total 189 dollars, lodging only"))
        #expect(summary.vehicleRow == "Choose Vehicle" && summary.showsChooseVehicle && summary.economy.isEmpty && summary.foot.isEmpty)
        // The Choose Vehicle form has no row lines; the button says itself.
        #expect(summary.vehicleRowLines.isEmpty && summary.vehicleRowSpoken == "Choose Vehicle")
        // No economy choices, so no Custom field either.
        #expect(summary.customEconomy == nil)
        #expect(summary.yourPrice.label == "Your price" && summary.yourPrice.unit == "per gallon")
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
        // No vehicle: the Total is the Lodging alone, and a "–" has no caption (no drive enters it, and "lodging only" names a figure).
        #expect(bar.total.value == "–" && bar.total.caption == nil && bar.gasLine == nil)
        #expect(model.days.map(\.noPlaceToStay) == [false, false, true, false])
        let thursday = model.days[2]
        #expect(thursday.distance == "68.8 mi" && thursday.drivesEstimated)
        #expect([thursday.fuel.value, thursday.lodging.value, thursday.dayTotal.value] == ["–", "–", "–"])
    }

    /// The Total's caption over estimated drives, by whether a vehicle is chosen (a total OVER an estimate says so). With no vehicle the
    /// Total is the Lodging alone and no drive enters it: priced, it says "lodging only", never "drives estimated"; a "–" says nothing
    /// (`canyonCountryState`). With a vehicle the Fuel enters it, so it says "drives estimated". A day's Total names no estimate: the
    /// day's own estimate is its Drives estimated flag.
    @Test func theTotalNamesAnEstimateOnlyWhenADriveEntersIt() throws {
        let canyon = CostsPreviewData.canyonCountryCosts()
        let now = canyon.now
        let lodging = canyon.basis.trip.stops.filter { $0.kind == .lodging }.map(\.id)
        #expect(lodging.count == 2)
        let stays = Dictionary(uniqueKeysWithValues: zip(lodging, [15_000, 18_000]).map {
            ($0, StopCostFields(role: .lodging, stayNights: 1, stayTotalCents: $1))
        })
        func model(_ seed: CostsSeed) -> TripCostsModel {
            let model = TripCostsModel(tripID: canyon.basis.trip.id, store: InMemoryCostsStore(now: { now }, seed: seed),
                                       regional: .seeded([]), now: { now }, timeZone: CostsModelFixture.zone,
                                       locale: CostsModelFixture.locale, unit: .miles)
            model.update(canyon.basis)
            return model
        }
        // Every Canyon Country drive is an estimate: the sample has no routed leg.
        let unvehicled = model(CostsSeed(stops: stays))
        #expect(unvehicled.days.allSatisfy { $0.drivesEstimated })
        let bar = try #require(unvehicled.bar)
        #expect(bar.lodging.value == "$330.00" && bar.total.value == "$330.00" && bar.total.caption == "lodging only")
        #expect(unvehicled.days.map(\.dayTotal.caption) == ["lodging only", "lodging only", nil, nil] as [String?])
        let typed = TypedPrice(milli: 3_499, setAt: now, grade: .regular)
        let vehicled = model(CostsSeed(trips: [canyon.basis.trip.id: TripCostFields(gasPrice: typed)], stops: stays,
                                       vehicles: CostsModelFixture.garage(camry, at: now)))
        let priced = try #require(vehicled.bar)
        #expect(priced.fuel.value != "–" && priced.total.value != "–" && priced.total.caption == "drives estimated")
        #expect(vehicled.days.allSatisfy { $0.dayTotal.caption == nil })
    }

    @Test func electric() throws {
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let seed = CostsSeed(trips: [tripID: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                             vehicles: CostsModelFixture.garage(ev, at: montana.typedAt))
        let store = makeStore(seed), model = makeModel(store), bar = try #require(model.bar)
        #expect(bar.fuel == CostPairValue(label: "Fuel", value: "$20.05", caption: "125.3 kWh",
                                           spoken: "Fuel, 20 dollars 5 cents, 125.3 kilowatt hours"))
        #expect(bar.total.value == "$209.05" && bar.gasLine == nil)
        #expect(bar.yourPrice == PriceFieldValue(label: "Your price", text: "$0.160", prompt: "Add", unit: "per kWh", caption: nil,
                                                 showsUseAverages: false, suggestion: nil, gradeNote: nil,
                                                 spokenLabel: "Electricity price", spokenValue: "16 cents per kilowatt hour"))
        #expect(model.driveFuel[0].fuelLine == "43.8 kWh · $7.01 at $0.160" && model.driveFuel[0].sourceLine == nil)
        let summary = try #require(model.summary)
        #expect(summary.vehicleRow == "Test EV · 25.0 kWh/100 mi" && summary.economy.isEmpty && summary.sources.isEmpty)
        #expect(summary.vehicleRowLines == ["Test EV", "25.0 kWh/100 mi"]
                && summary.vehicleRowSpoken == "Test EV, 25.0 kilowatt hours per 100 miles")
        #expect(summary.customEconomy == nil, "nothing gas-shaped for an electric vehicle, not even an mpg field")
        #expect(summary.foot == ["Fuel = each leg's kWh × that leg's price, rounded to the cent. kWh = the leg's distance × 25.0 kWh/100 mi, rounded to a tenth. Days and the trip add the rounded legs; a leg with no price makes its day's and the trip's fuel '–'."])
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
        #expect(bar.fuel.value == "$29.75" && bar.fuel.caption == "9.6 gal" && bar.yourPrice?.unit == "per gallon")
        #expect(bar.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        #expect(model.summary?.phevNote == "Costed on gas only.")
        #expect(model.summary?.vehicleRow == "2024 Toyota Prius Prime · 52 mpg combined")
        #expect(model.summary?.foot.last == "Source: U.S. Energy Information Administration, published Tue, Jun 8")
    }

    @Test func customEconomy() throws {
        let store = makeStore(), model = makeModel(store)
        #expect(model.setBasis(.custom, customText: "27.5") == .saved)
        #expect(model.summary?.vehicleRow == "2023 Toyota Camry LE/SE · 27.5 mpg custom" && model.summary?.customEconomy?.text == "27.5")
        #expect(model.summary?.vehicleRowSpoken == "2023 Toyota Camry LE/SE, 27.5 miles per gallon custom")
        #expect(model.summary?.economy.map(\.isSelected) == [false, false, true])
        #expect(model.bar?.fuel.value == "$56.69" && model.bar?.fuel.caption == "18.3 gal")
        #expect(model.summary?.foot.first == formula32.replacingOccurrences(of: "÷ 32 mpg", with: "÷ 27.5 mpg"))
        #expect(model.setBasis(.custom, customText: "250") == .invalid("Enter mpg from 1.0 to 200.0"))
        #expect(store.tripCosts(tripID).customMPG == 27.5)
        #expect(model.setBasis(.highway) == .saved)
        #expect(model.summary?.vehicleRow == "2023 Toyota Camry LE/SE · 39 mpg highway" && store.tripCosts(tripID).customMPG == 27.5)
    }

    /// An emptied Custom field clears the figure in the model, as an emptied price field clears its price; Custom cannot
    /// stand without a figure, so the trip goes back to Combined. With none stored, nothing is written.
    @Test func anEmptiedCustomFieldClearsTheFigure() throws {
        let store = makeStore(), model = makeModel(store)
        let revision = store.revision
        #expect(model.setBasis(.custom, customText: "") == .saved && store.revision == revision)
        #expect(model.setBasis(.custom, customText: "27.5") == .saved && store.tripCosts(tripID).fuelBasis == .custom)
        #expect(model.setBasis(.custom, customText: "  ") == .saved)
        #expect(store.tripCosts(tripID).customMPG == nil && store.tripCosts(tripID).fuelBasis == nil)
        #expect(model.summary?.economy.map(\.isSelected) == [true, false, false] && model.summary?.customEconomy?.text == nil)
        #expect(model.bar?.fuel.value == "$48.64")
        // With no figure stored, an emptied field beside another basis still chooses it.
        #expect(model.setBasis(.highway, customText: "") == .saved && store.tripCosts(tripID).fuelBasis == .highway)
    }

    /// The formula foot's worked example: 175.0 mi at 32 mpg is 5.5 gal, rounded to a tenth, and 5.5 × $3.098 is 1,704
    /// cents. Without the tenth-of-a-gallon step (distance ÷ mpg × price) it would be 1,694, so the foot names the tenth, as DESIGN
    /// 2.12 words it.
    @Test func theFormulaFootsVector() throws {
        let model = makeModel(makeStore()), leg = try #require(model.summary?.legs.first)
        #expect(leg.distance == "175.0 mi" && leg.fuelCaption == "5.5 gal at $3.098" && leg.fuel == "$17.04")
        #expect(model.summary?.economy.first { $0.isSelected }?.segmentTitle == "Combined 32")
        let cost = try #require(model.inputs?.summary.legs.first)
        #expect(cost.tenthsOfMiles == 1750 && cost.energyTenths == 55 && cost.fuelCents == 1704)
        // Distance ÷ mpg × price with no tenth-of-a-gallon step: 1750 × 3098 ÷ 3200 = 1,694.2, rounded half up.
        #expect((1750 * 3098 * 2 + 3200) / (2 * 3200) == 1694 && cost.fuelCents != 1694)
        // The foot names both roundings, so following it on this leg gives the leg's figure.
        #expect(model.summary?.foot.first == formula32)
        #expect(formula32.contains("rounded to a tenth") && formula32.contains("÷ 32 mpg"))
    }

    /// His own figure keeps its decimal however round (`CostsText.customMPG`); EPA figures stay whole.
    @Test func customThirtyKeepsItsDecimal() throws {
        let store = makeStore(), model = makeModel(store)
        #expect(model.setBasis(.custom, customText: "30") == .saved)
        #expect(store.tripCosts(tripID).customMPG == 30)
        let summary = try #require(model.summary)
        #expect(summary.vehicleRow == "2023 Toyota Camry LE/SE · 30.0 mpg custom" && summary.customEconomy?.text == "30.0")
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

    /// "Use $3.199 (last used)" (2.13) writes the remembered price as a typed one: same grade rule, same undo name, nothing remembered anew
    /// by it.
    @Test func useLastPriceWritesTheRememberedPrice() throws {
        var seed = montana.seed
        seed.lastPrices = LastPrices(gasMilli: 3199)
        let undo = UndoManager()
        undo.groupsByEvent = false
        let now = montana.now
        let store = InMemoryCostsStore(now: { now }, seed: seed)
        let model = makeModel(store, regional: .off)
        model.undoManager = undo
        #expect(model.bar?.yourPrice?.suggestion == "Use $3.199 (last used)" && model.summary?.yourPrice.suggestion == "Use $3.199 (last used)")
        undo.beginUndoGrouping()
        #expect(model.useLastPrice() == .saved)
        undo.endUndoGrouping()
        #expect(store.tripCosts(tripID).gasPrice == TypedPrice(milli: 3199, setAt: montana.now, grade: .regular))
        #expect(undo.undoActionName == "Change Gas Price" && store.lastPrices == LastPrices(gasMilli: 3199))
        #expect(model.bar?.fuel.value == "$50.23" && model.bar?.yourPrice?.text == "$3.199" && model.bar?.yourPrice?.suggestion == nil)
        undo.undo()
        #expect(store.tripCosts(tripID).gasPrice == nil)
    }

    @Test func useLastPriceWithNothingRemembered() {
        let store = makeStore(), model = makeModel(store, regional: .off), revision = store.revision
        #expect(model.bar?.yourPrice?.suggestion == nil)
        #expect(model.useLastPrice() == .invalid("Enter a price from $0.500 to $20.000"))
        #expect(store.revision == revision && store.tripCosts(tripID).gasPrice == nil)
    }

    /// An electric vehicle's last price is the kWh one, under the kWh price's undo name.
    @Test func useLastPriceElectric() throws {
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let undo = UndoManager()
        undo.groupsByEvent = false
        let now = montana.now
        let seed = CostsSeed(stops: montana.seed.stops, vehicles: CostsModelFixture.garage(ev, at: montana.typedAt),
                             lastPrices: LastPrices(gasMilli: 3098, electricityMilli: 150))
        let store = InMemoryCostsStore(now: { now }, seed: seed), model = makeModel(store)
        model.undoManager = undo
        #expect(model.bar?.yourPrice?.suggestion == "Use $0.150 (last used)")
        undo.beginUndoGrouping()
        #expect(model.useLastPrice() == .saved)
        undo.endUndoGrouping()
        #expect(store.tripCosts(tripID).electricityPriceMilli == 150 && store.tripCosts(tripID).gasPrice == nil)
        #expect(undo.undoActionName == "Change Electricity Price" && model.bar?.fuel.value == "$18.80")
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
                                                           line: "Lodge at Whitefish Lake · 2 nights", amount: "$378.00",
                                                           note: "2 of 3 nights in this trip", showsAddPrice: false,
                                                           spoken: "Lodge at Whitefish Lake, 2 nights, 378 dollars, 2 of 3 nights in this trip")])
        #expect(model.summary?.lodgingTotal == "$378.00" && model.summary?.lodgingTotalSpoken == "Total, 378 dollars")
    }

    @Test func unpricedLodgingRow() throws {
        var seed = montana.seed
        seed.stops[lodge]?.stayTotalCents = nil
        let model = makeModel(makeStore(seed)), bar = try #require(model.bar)
        #expect(model.summary?.lodging == [LodgingRowValue(stopID: lodge, title: "Lodge at Whitefish Lake · 1 night · no price",
                                                           line: "Lodge at Whitefish Lake · 1 night", amount: "–", note: nil,
                                                           showsAddPrice: true, spoken: "Lodge at Whitefish Lake, 1 night, no price")])
        #expect(bar.lodging.value == "–" && bar.lodging.caption == "1 night · 1 unpriced" && model.summary?.lodgingTotal == "–")
        #expect(model.summary?.lodgingTotalSpoken == "Total, no data")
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

    /// A stop whose name holds a comma: its source's two lines break after the name, not inside it, on the drive row and in Go's Fuel;
    /// the one-line sentence is unchanged.
    @Test func aStopNamedWithACommaWrapsAfterItsName() throws {
        var basis = montana.basis
        basis.stopNames[libby] = "Libby, Montana"
        let model = makeModel(makeStore(libbyPriced), basis: basis)
        #expect(model.driveFuel[3].sourceLine == "Libby, Montana, entered Jun 11")
        #expect(model.driveFuel[3].sourceLines == ["Libby, Montana,", "entered Jun 11"])
        let fuel = try #require(model.fuel(forDriveAt: 3, priceHere: nil))
        #expect(fuel.source == "Libby, Montana, entered Jun 11" && fuel.sourceLines == ["Libby, Montana,", "entered Jun 11"])
    }

    /// A Fuel stop he skips prices nothing: Libby's $3.199 is passed by, so frame 20 reads as case A.
    @Test func aSkippedFuelStopPricesNothing() throws {
        var seed = libbyPriced
        seed.stops[libby]?.isSkipped = true
        let model = makeModel(makeStore(seed))
        #expect(model.bar?.fuel.value == "$48.64" && model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        #expect(model.driveFuel[3].fuelLine == "3.3 gal · $10.22 at $3.098")
    }

    /// A stored role yields to a kind changed elsewhere: Libby stored as Fuel with $3.199, then made Lodging in the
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

    /// Nothing gas-shaped for an electric vehicle: with the averages' source off, its Summary does not say they are off; a gas
    /// vehicle's does.
    @Test func anElectricTripWithTheSourceOffSaysNothingOfAverages() throws {
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let seed = CostsSeed(trips: [tripID: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                             vehicles: CostsModelFixture.garage(ev, at: montana.typedAt))
        let model = makeModel(makeStore(seed), regional: .off)
        #expect(model.summary?.regionalOff == nil && model.regionalIsOff && model.bar?.fuel.value == "$20.05")
        #expect(makeModel(makeStore(), regional: .off).summary?.regionalOff == "Regional averages are off until their source is enabled")
    }

    /// The Your price field's focus caption: the legs a typed trip price would take over from a regional average. Not a Fuel
    /// stop's own legs (they outrank it), not a leg still being found, none for an electric vehicle or once a price is typed.
    @Test func focusCaptionCountsTheLegsAnAverageNowPrices() throws {
        #expect(makeModel(makeStore()).bar?.yourPrice?.focusCaption == "Replaces the regional average on 5 legs")
        #expect(makeModel(makeStore()).summary?.yourPrice.focusCaption == "Replaces the regional average on 5 legs")
        #expect(makeModel(makeStore(libbyPriced)).bar?.yourPrice?.focusCaption == "Replaces the regional average on 3 legs")
        var oneLeg = libbyPriced
        oneLeg.stops[montana.stopIDs[0]] = StopCostFields(role: .fuel, fuelPrice: TypedPrice(milli: 3150, setAt: montana.typedAt, grade: .regular))
        #expect(makeModel(makeStore(oneLeg)).bar?.yourPrice?.focusCaption == "Replaces the regional average on 1 leg")
        // A Fuel stop's price in another grade is passed over (6.6), so its legs are on the average and count; so do a skipped stop's.
        var otherGrade = montana.seed
        otherGrade.stops[libby]?.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .premium)
        #expect(makeModel(makeStore(otherGrade)).bar?.yourPrice?.focusCaption == "Replaces the regional average on 5 legs")
        var skipped = libbyPriced
        skipped.stops[libby]?.isSkipped = true
        #expect(makeModel(makeStore(skipped)).bar?.yourPrice?.focusCaption == "Replaces the regional average on 5 legs")
        let typed = makeModel(makeStore())
        #expect(typed.setYourPrice("3.199") == .saved && typed.bar?.yourPrice?.focusCaption == nil)
        #expect(makeModel(makeStore(), regional: .off).bar?.yourPrice?.focusCaption == nil)
        #expect(makeModel(makeStore(), regional: .live(CostsFakeFuelPrices(answer: [], holds: true))).bar?.yourPrice?.focusCaption == nil)
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        var electric = montana.seed
        electric.vehicles = CostsModelFixture.garage(ev, at: montana.typedAt)
        #expect(makeModel(makeStore(electric)).bar?.yourPrice?.focusCaption == nil)
    }

    /// Custom with no figure is refused, as Trip Settings refuses it: the basis stays. A trip stored that way by another
    /// writer reads the basis alone and no formula, its figures unknown.
    @Test func customWithNoFigure() throws {
        let store = makeStore(), model = makeModel(store), revision = store.revision
        #expect(model.setBasis(.custom) == .invalid("Enter mpg from 1.0 to 200.0"))
        #expect(store.revision == revision && model.summary?.vehicleRow == "2023 Toyota Camry LE/SE · 32 mpg combined")
        var seed = montana.seed
        seed.trips[tripID] = TripCostFields(fuelBasis: .custom)
        let stored = makeModel(makeStore(seed))
        let summary = try #require(stored.summary)
        #expect(summary.vehicleRow == "2023 Toyota Camry LE/SE · Custom" && summary.customEconomy?.text == nil)
        #expect(summary.vehicleRowLines == ["2023 Toyota Camry LE/SE", "Custom"] && summary.vehicleRowSpoken == "2023 Toyota Camry LE/SE, Custom")
        #expect(summary.foot == ["Source: U.S. Energy Information Administration, published Tue, Jun 8",
                                 "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy."])
        #expect(stored.bar?.fuel.value == "–" && stored.bar?.fuel.caption == nil)
    }

    /// His trip price, passed over for its grade while an average prices the legs, is noted once, under Your price, not under the gas
    /// line too.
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
        #expect(bar.yourPrice?.gradeNote == "Your $3.098 was for Regular")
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
            LodgingRowValue(stopID: lodge, title: "Lodge at Whitefish Lake · 2 nights · $300.01", line: "Lodge at Whitefish Lake · 2 nights",
                            amount: "$300.01", note: nil, showsAddPrice: false,
                            spoken: "Lodge at Whitefish Lake, 2 nights, 300 dollars 1 cent"),
            LodgingRowValue(stopID: libby, title: "Libby · 1 night · $120.00", line: "Libby · 1 night", amount: "$120.00", note: nil,
                            showsAddPrice: false,
                            spoken: "Libby, 1 night, 120 dollars"),
        ])
        #expect(summary.lodgingTotal == "$420.01" && model.bar?.lodging.caption == "2 nights" && model.header?.days == "2 · 2 nights")
        #expect(model.days.map(\.lodging.value) == ["$150.01", "$270.00"])
        #expect(model.days.map(\.dayTotal.value) == ["$172.63", "$296.02"] && model.bar?.total.value == "$468.65")
    }

    /// R13-1: a sum of driving time stays hours and minutes at any size, never "2 days", on the Day pane, in
    /// Summary's Days and By Leg totals, shown and spoken; the values carry it so no view formats a total itself.
    @Test func aLongDrivingTotalIsHoursAndMinutes() throws {
        var basis = montana.basis
        basis.driving.perDay = [3130, 303]
        basis.driving.trip = 3433
        let model = makeModel(makeStore(), basis: basis), summary = try #require(model.summary)
        #expect(model.days[0].driving == "52\u{00A0}h 10\u{00A0}min" && model.days[0].drivingSpoken == "52 hours 10 minutes")
        #expect(summary.totals.driving == "57\u{00A0}h 13\u{00A0}min" && summary.legTotals.driving == "57\u{00A0}h 13\u{00A0}min")
        #expect(summary.totals.spoken.contains("Driving 57 hours 13 minutes") && summary.legTotals.spoken.contains("Drive 57 hours 13 minutes"))
        basis.driving.perDay = [nil, 303]
        #expect(makeModel(makeStore(), basis: basis).days[0].driving == "–")
    }

    /// The Lodging caption's two figures are one unit, nights. A night is unpriced when a stay covering it has no price, a
    /// shared night once, so "unpriced" never exceeds "nights" (the stays' own count, 2 + 1, read "2 nights · 3 unpriced").
    @Test func theLodgingCaptionCountsEachNightOnce() throws {
        var basis = montana.basis
        basis.trip.stops[2].kind = .lodging
        func caption(lodgeCents: Int?, libbyCents: Int?) -> String? {
            var seed = montana.seed
            seed.stops[lodge]?.stayNights = 2
            seed.stops[lodge]?.stayTotalCents = lodgeCents
            seed.stops[libby] = StopCostFields(role: .lodging, stayNights: 1, stayTotalCents: libbyCents)
            return makeModel(makeStore(seed), basis: basis).bar?.lodging.caption
        }
        #expect(caption(lodgeCents: nil, libbyCents: nil) == "2 nights · 2 unpriced")
        // Night 1 has a priced stay (the lodge) and an unpriced one (Libby): it is unpriced, and night 0 is priced.
        #expect(caption(lodgeCents: 30_001, libbyCents: nil) == "2 nights · 1 unpriced")
        #expect(caption(lodgeCents: nil, libbyCents: 12_000) == "2 nights · 2 unpriced")
        #expect(caption(lodgeCents: 30_001, libbyCents: 12_000) == "2 nights")
    }

    /// `refresh()` re-reads the store with the plan it has; before the first `update` it does nothing.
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
        #expect(model.days[0].distanceSpoken == "no data")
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
        #expect(model.days.map(\.distanceSpoken) == ["375.6 kilometers", "431.0 kilometers"])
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
