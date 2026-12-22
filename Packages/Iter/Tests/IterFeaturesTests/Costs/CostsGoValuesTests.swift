import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
import IterSources
@testable import IterFeatures

/// Go's Tonight and Fuel and the Next Trip card's night line (DESIGN 7.1, 2.1, R11-5, R11-9; A20 H14) on the Montana sample at its clock
/// (SAMPLE-DATA 6) and on Canyon Country (2.5 Nights). Every booking total is the stay's whole total as typed, and each test that shows one
/// checks it against the Day panes and Summary for the same stay.
@MainActor
@Suite struct CostsGoValuesTests {
    let montana = CostsPreviewData.montana()
    var tripID: UUID { montana.trip.id }
    var lodge: UUID { montana.stopIDs[1] }
    var libby: UUID { montana.stopIDs[2] }

    func makeModel(_ seed: CostsSeed? = nil, basis: TripCostBasis? = nil, regional: RegionalPrices? = nil) -> TripCostsModel {
        CostsModelFixture.model(montana, store: CostsModelFixture.store(montana, seed: seed), regional: regional, basis: basis)
    }

    /// The lodge booked for `nights` at $189.00 a night.
    func lodgeFor(_ nights: Int) -> CostsSeed {
        var seed = montana.seed
        seed.stops[lodge]?.stayNights = nights
        seed.stops[lodge]?.stayTotalCents = 18_900 * nights
        return seed
    }

    /// Canyon Country as the app's sample builds it: no vehicle, two unpriced stays, Thursday with none (2.5 acceptance 10).
    func canyonModel() -> TripCostsModel {
        let canyon = CostsPreviewData.canyonCountryCosts(), now = canyon.now
        let model = TripCostsModel(tripID: canyon.basis.trip.id, store: InMemoryCostsStore(now: { now }), regional: .seeded([]),
                                   now: { now }, timeZone: CostsModelFixture.zone, locale: CostsModelFixture.locale, unit: .miles)
        model.update(canyon.basis)
        return model
    }

    /// The night line agrees with the core on which nights have a stay: "No place to stay" exactly on `daysWithoutStay`, and a line on the
    /// last day exactly when a stay covers its night.
    func nightsAgreeWithTheCore(_ model: TripCostsModel) throws {
        let inputs = try #require(model.inputs)
        for day in 0..<(inputs.dayCount - 1) {
            #expect((model.nightLine(dayIndex: day) == "No place to stay") == inputs.daysWithoutStay.contains(day), "day \(day)")
        }
        #expect((model.nightLine(dayIndex: inputs.dayCount - 1) != nil) == (inputs.calendarNights == inputs.dayCount))
    }

    // MARK: Tonight and the night line

    @Test func tonightWhitefish() throws {
        let model = makeModel(), arrive = montana.schedule[0].arrive, zone = montana.schedule[0].arriveZone
        #expect(model.tonight(dayIndex: 0, arrival: arrive, arrivalZone: zone)
                == TonightValue(title: "Tonight", booking: "Lodge at Whitefish Lake · WF-2231 · $189.00", noPlaceToStay: false,
                                arrival: arrive, arrivalZone: zone))
        #expect(model.nightLine(dayIndex: 0) == "Lodge at Whitefish Lake · $189.00")
        // One night: the booking's total is the Day pane's Lodging and Summary's row.
        #expect(model.days[0].lodging.value == "$189.00" && model.summary?.lodging.first?.title == "Lodge at Whitefish Lake · 1 night · $189.00")
        try nightsAgreeWithTheCore(model)
    }

    /// Three nights wholly inside a 4-day trip: "· 3 nights · $567.00" every night of it (DESIGN 7.1, 2.1, R11-5); the Day panes show each
    /// night's $189.00 and Summary the three.
    @Test func tonightThreeNights() throws {
        var basis = montana.basis
        basis.trip.dayCount = 4
        let model = makeModel(lodgeFor(3), basis: basis)
        for day in 0..<3 {
            #expect(model.tonight(dayIndex: day, arrival: nil, arrivalZone: nil)?.booking == "Lodge at Whitefish Lake · WF-2231 · 3 nights · $567.00")
        }
        #expect(model.nightLine(dayIndex: 1) == "Lodge at Whitefish Lake · 3 nights · $567.00")
        #expect(model.tonight(dayIndex: 3, arrival: nil, arrivalZone: nil) == nil && model.nightLine(dayIndex: 3) == nil)
        #expect(model.days.map(\.lodging.value) == ["$189.00", "$189.00", "$189.00", "–"])
        #expect(model.summary?.lodging.first?.title == "Lodge at Whitefish Lake · 3 nights · $567.00" && model.summary?.lodging.first?.note == nil)
        try nightsAgreeWithTheCore(model)
    }

    /// A stay running past the trip's last night is still described as booked, its own nights and its whole total (lead 03:51Z); the
    /// in-trip share is Summary's: $378.00 for 2 of the 3 nights, and with the $189.00 past the trip that is the booking.
    @Test func tonightPastTheTripsEnd() throws {
        let model = makeModel(lodgeFor(3))
        let booking = "Lodge at Whitefish Lake · WF-2231 · 3 nights · $567.00"
        #expect(model.tonight(dayIndex: 0, arrival: nil, arrivalZone: nil)?.booking == booking)
        #expect(model.tonight(dayIndex: 1, arrival: nil, arrivalZone: nil)?.booking == booking)
        #expect(model.nightLine(dayIndex: 1) == "Lodge at Whitefish Lake · 3 nights · $567.00")
        #expect(model.summary?.lodging.first?.title == "Lodge at Whitefish Lake · 2 nights · $378.00")
        #expect(model.summary?.lodging.first?.note == "2 of 3 nights in this trip")
        let stay = try #require(model.inputs?.stays[lodge]), outside = try #require(model.inputs?.outside[lodge])
        #expect(stay.cents.map { $0 + (outside.cents ?? 0) } == 56_700)
        try nightsAgreeWithTheCore(model)
    }

    @Test func tonightAbsentOnTheLastDay() throws {
        let model = makeModel()
        #expect(model.tonight(dayIndex: 1, arrival: nil, arrivalZone: nil) == nil && model.nightLine(dayIndex: 1) == nil)
        #expect(model.tonight(dayIndex: 2, arrival: nil, arrivalZone: nil) == nil && model.nightLine(dayIndex: -1) == nil)
        try nightsAgreeWithTheCore(model)
    }

    /// Canyon Country: Page and Moab unpriced, so the name alone (2.1 acceptance 8: "Tomorrow night  Lodging in Page"); Thursday has none.
    @Test func tonightNoPlaceToStay() throws {
        let model = canyonModel()
        #expect(model.tonight(dayIndex: 2, arrival: nil, arrivalZone: nil)
                == TonightValue(title: "Tonight", booking: nil, noPlaceToStay: true, arrival: nil, arrivalZone: nil))
        #expect(model.nightLine(dayIndex: 2) == "No place to stay")
        #expect(model.nightLine(dayIndex: 0) == "Lodging in Page" && model.nightLine(dayIndex: 1) == "Lodging in Moab")
        #expect(model.tonight(dayIndex: 0, arrival: nil, arrivalZone: nil)?.booking == "Lodging in Page")
        #expect(model.tonight(dayIndex: 3, arrival: nil, arrivalZone: nil) == nil && model.nightLine(dayIndex: 3) == nil)
        try nightsAgreeWithTheCore(model)
    }

    /// Whitefish for 2 nights and Libby for 1 share night 1 (REVIEW-TC3D N1, the intended difference between a share and a booking): the
    /// Day pane's Lodging is both stays' shares, $150.00 + $120.00, while Go and Home name the later booking, the bed reached last.
    @Test func aSharedNightIsBothSharesOnTheDayPaneButTheLaterBookingOnGo() throws {
        var basis = montana.basis
        basis.trip.stops[2].kind = .lodging
        var seed = montana.seed
        seed.stops[lodge]?.stayNights = 2
        seed.stops[lodge]?.stayTotalCents = 30_001
        seed.stops[libby] = StopCostFields(role: .lodging, stayNights: 1, stayTotalCents: 12_000)
        let model = makeModel(seed, basis: basis)
        #expect(model.tonight(dayIndex: 0, arrival: nil, arrivalZone: nil)?.booking == "Lodge at Whitefish Lake · WF-2231 · 2 nights · $300.01")
        #expect(model.tonight(dayIndex: 1, arrival: nil, arrivalZone: nil)?.booking == "Libby · $120.00")
        #expect(model.nightLine(dayIndex: 1) == "Libby · $120.00")
        #expect(model.days[1].lodging.value == "$270.00")
        try nightsAgreeWithTheCore(model)
    }

    /// The lines follow the store through the model's recompute: a new confirmation while open, a removed total and a blank confirmation
    /// on `refresh()` (REVIEW-TC3D N2: blanks are no confirmation).
    @Test func tonightFollowsTheStore() async throws {
        let store = CostsModelFixture.store(montana), model = CostsModelFixture.model(montana, store: store)
        model.open()
        var fields = store.stopCosts(lodge)
        fields.stayConfirmation = "WF-2232"
        store.setStopCosts(fields, for: lodge, actionName: "Edit Stay")
        #expect(await costsEventually {
            model.tonight(dayIndex: 0, arrival: nil, arrivalZone: nil)?.booking == "Lodge at Whitefish Lake · WF-2232 · $189.00"
        })
        model.close()
        fields.stayTotalCents = nil
        fields.stayConfirmation = "   "
        store.setStopCosts(fields, for: lodge, actionName: "Edit Stay")
        model.refresh()
        #expect(model.tonight(dayIndex: 0, arrival: nil, arrivalZone: nil)?.booking == "Lodge at Whitefish Lake")
        #expect(model.nightLine(dayIndex: 0) == "Lodge at Whitefish Lake" && model.days[0].lodging.value == "–")
    }

    // MARK: Fuel

    /// SAMPLE-DATA 6: the drive from Logan Pass, and its source named even though the drive row does not name it (6.6).
    @Test func fuelFromLoganPass() {
        let model = makeModel()
        #expect(model.fuel(forDriveAt: 1, priceHere: nil)
                == FuelModuleValue(title: "Fuel", line: "1.8 gal · $5.58 at $3.098", source: "EIA Rocky Mountain average, week of Jun 7",
                                   priceHere: nil, showsChooseVehicle: false))
        #expect(model.driveFuel[1].sourceLine == nil)
    }

    /// Frame 20: leaving Libby, a Fuel stop, with its Price here field from `StopRoadModel`; every leg names its own source.
    @Test func fuelAtAFuelStop() {
        var seed = montana.seed
        seed.stops[libby]?.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        let model = makeModel(seed)
        let field = PriceFieldValue(label: "Regular", text: "$3.199", prompt: "Add", unit: "per gallon", caption: "Entered Jun 11 · used on 2 legs",
                                    showsUseAverages: false, suggestion: nil, gradeNote: nil, spokenLabel: "Gas price",
                                    spokenValue: "3 dollars 19.9 cents per gallon")
        #expect(model.fuel(forDriveAt: 3, priceHere: field)
                == FuelModuleValue(title: "Fuel", line: "3.3 gal · $10.56 at $3.199", source: "Libby, entered Jun 11", priceHere: field,
                                   showsChooseVehicle: false))
        #expect(model.fuel(forDriveAt: 0, priceHere: nil)?.source == "EIA Rocky Mountain average, week of Jun 7")
    }

    @Test func fuelChooseVehicle() {
        var seed = montana.seed
        seed.vehicles = []
        #expect(makeModel(seed).fuel(forDriveAt: 1, priceHere: nil)
                == FuelModuleValue(title: "Fuel", line: nil, source: nil, priceHere: nil, showsChooseVehicle: true))
    }

    /// A host that does not open the model sees "Finding the regional price…" for as long as it shows the line, and nothing is asked
    /// (REVIEW-TC3D S3: a host must `open()`); the line is the drive row's "5.5 gal · –", never "no price" (S1).
    @Test(.timeLimit(.minutes(5))) func aClosedModelWithLiveAveragesShowsFindingAndMakesNoRequest() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let model = makeModel(regional: .live(prices))
        // No question was started, so none can be asked later: the model starts every question synchronously, in `fetchIfNeeded` called from
        // `recompute`, and a closed model arms no observation (`armObservation`). Read straight after the call; nothing to wait for.
        #expect(model.askedGrade == nil && model.fetchTask == nil)
        #expect(model.fuel(forDriveAt: 0, priceHere: nil)
                == FuelModuleValue(title: "Fuel", line: "5.5 gal · –", source: "Finding the regional price…", priceHere: nil,
                                   showsChooseVehicle: false))
        #expect(model.driveFuel[0].fuelLine == "5.5 gal · –" && model.bar?.gasLine?.value == "Finding the regional price…")
        #expect(prices.calls.isEmpty)
        model.open()
        let question = try #require(model.fetchTask)
        await costsAwaitQuestion(question)
        #expect(model.fuel(forDriveAt: 0, priceHere: nil)?.line == "5.5 gal · $17.04 at $3.098")
        #expect(prices.calls == [.regular])
        model.close()
    }

    /// A leg with no price and nothing being found: the core's "no price" and no source (REVIEW-TC3D N4).
    @Test func fuelWithNoPrice() {
        #expect(makeModel(regional: .off).fuel(forDriveAt: 0, priceHere: nil)
                == FuelModuleValue(title: "Fuel", line: "5.5 gal · no price", source: nil, priceHere: nil, showsChooseVehicle: false))
    }

    /// After a skipped Fuel stop the leg takes the next price in 6.6's order, and the module names that one (REVIEW-TC3D N4).
    @Test func fuelAfterASkippedFuelStop() {
        var seed = montana.seed
        seed.stops[libby]?.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        seed.stops[libby]?.isSkipped = true
        #expect(makeModel(seed).fuel(forDriveAt: 3, priceHere: nil)
                == FuelModuleValue(title: "Fuel", line: "3.3 gal · $10.22 at $3.098", source: "EIA Rocky Mountain average, week of Jun 7",
                                   priceHere: nil, showsChooseVehicle: false))
    }

    /// A plug-in hybrid is costed on gas: a gas line and its source (REVIEW-TC3D N4).
    @Test func fuelPlugInHybrid() {
        let prime = Vehicle(name: "2024 Toyota Prius Prime", kind: .plugInHybrid, fuelGrade: .regular, combinedMPG: 52, kWhPer100Miles: 26)
        var seed = montana.seed
        seed.vehicles = CostsModelFixture.garage(prime, at: montana.typedAt)
        #expect(makeModel(seed).fuel(forDriveAt: 0, priceHere: nil)
                == FuelModuleValue(title: "Fuel", line: "3.4 gal · $10.53 at $3.098", source: "EIA Rocky Mountain average, week of Jun 7",
                                   priceHere: nil, showsChooseVehicle: false))
    }

    /// A drive still loading has no figure: "–", with the source of the price it will take.
    @Test func fuelWhileTheDriveLoads() {
        var basis = montana.basis
        basis.pending = [lodge]
        #expect(makeModel(basis: basis).fuel(forDriveAt: 1, priceHere: nil)
                == FuelModuleValue(title: "Fuel", line: "–", source: "EIA Rocky Mountain average, week of Jun 7", priceHere: nil,
                                   showsChooseVehicle: false))
    }

    /// An electric vehicle: the kWh line, and no source (its price has no date, and an electric trip names none).
    @Test func fuelElectric() {
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let seed = CostsSeed(trips: [tripID: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                             vehicles: CostsModelFixture.garage(ev, at: montana.typedAt))
        #expect(makeModel(seed).fuel(forDriveAt: 0, priceHere: nil)
                == FuelModuleValue(title: "Fuel", line: "43.8 kWh · $7.01 at $0.160", source: nil, priceHere: nil, showsChooseVehicle: false))
    }

    /// Before the first `update`, and for a day or a drive the trip does not have, nothing.
    @Test func nothingBeforeTheFirstUpdateOrOutsideTheTrip() {
        let now = montana.now
        let fresh = TripCostsModel(tripID: tripID, store: CostsModelFixture.store(montana), regional: .off, now: { now },
                                   timeZone: CostsModelFixture.zone, locale: CostsModelFixture.locale, unit: .miles)
        #expect(fresh.tonight(dayIndex: 0, arrival: nil, arrivalZone: nil) == nil && fresh.nightLine(dayIndex: 0) == nil)
        #expect(fresh.fuel(forDriveAt: 0, priceHere: nil) == nil)
        #expect(makeModel().fuel(forDriveAt: 5, priceHere: nil) == nil && makeModel().fuel(forDriveAt: -1, priceHere: nil) == nil)
    }
}
