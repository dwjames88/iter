import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
import IterStore
@testable import IterFeatures

/// The voice core on the cost model's own values (the Montana and Canyon Country samples, the in-memory store, the seeded EIA week):
/// every figure Siri says is one the screen shows, read where the screen reads it; $50.23 made by the cost core; tonight's stay as Go
/// names it; nothing private ever spoken. The helpers below stand in for TC10b's reading of a model. Nothing here reaches the network.
@MainActor
@Suite struct TripAIVoiceSampleTests {
    typealias F = TripAIVoiceFixture
    let montana = CostsPreviewData.montana()

    func makeModel(_ seed: CostsSeed? = nil, basis: TripCostBasis? = nil) -> TripCostsModel {
        CostsModelFixture.model(montana, store: CostsModelFixture.store(montana, seed: seed), basis: basis)
    }

    /// Canyon Country's model at the sample's clock: no vehicle, regional prices off, the store empty unless `seed` says otherwise. The
    /// sample is made once and passed in: each `canyonCountryCosts()` seeds a new library, whose ids need not repeat.
    func canyonModel(_ canyon: CanyonCountryCosts, _ seed: CostsSeed = .empty) -> TripCostsModel {
        let now = canyon.now
        let model = TripCostsModel(tripID: canyon.basis.trip.id, store: InMemoryCostsStore(now: { now }, seed: seed), regional: .off,
                                   now: { now }, timeZone: F.mountain, locale: F.locale, unit: .miles)
        model.update(canyon.basis)
        return model
    }

    // MARK: Facts as TC10b reads them

    /// Row 2: the Day pane's own values for the day.
    func dayFacts(_ model: TripCostsModel, _ schedule: DayScheduleFacts, _ day: RelativeDay) -> DayDriveFacts {
        DayDriveFacts(day: day, schedule: schedule, costs: model.days[schedule.dayIndex], unit: model.unit)
    }

    /// Row 4: the Costs bar's own Fuel, Lodging and Total pairs, never the core's raw totals (REVIEW-TC10A B1).
    func totalsFacts(_ model: TripCostsModel, _ basis: TripCostBasis) throws -> TripTotalsFacts {
        let inputs = try #require(model.inputs), bar = try #require(model.bar)
        return TripTotalsFacts(trip: TripSummaryFacts(basis.trip), nights: inputs.calendarNights, distance: VoiceDistance(inputs.summary.totals),
                               drivingMinutes: basis.driving.trip, drivesEstimated: model.days.contains { $0.drivesEstimated },
                               money: [bar.fuel, bar.lodging, bar.total])
    }

    /// Row 3: the cost model's booked night (the one rule of which stay holds a night) and the resolver's case for the night.
    func tonightFacts(_ model: TripCostsModel, _ basis: TripCostBasis, night index: Int, remaining: RemainingDrive? = nil) -> TonightFacts {
        let booked = model.bookedNights.indices.contains(index) ? model.bookedNights[index] : nil
        let night: TonightFacts.Night
        switch VoiceResolver.night(index, dayCount: basis.trip.dayCount, hasStay: booked != nil) {
        case .stay:
            night = booked.map { TonightFacts.Night.stay(TonightFacts.Stay(name: $0.name, nights: $0.nights, totalCents: $0.totalCents)) }
                ?? .noStay
        case .noStay:
            night = .noStay
        case .tripEnds:
            night = .tripEnds
        }
        return TonightFacts(tripName: basis.trip.name, night: night, remaining: remaining)
    }

    /// Row 6 (REVIEW-TC3E-3 S1): his words read once, by the model's own reading and the builder `setYourPrice` writes from; the figure
    /// now from the stored fields; electric by the one rule of which refill a vehicle takes (`RefillKind.of`, roles/), decided before he
    /// is asked (N20). Nothing is written by asking.
    func gasFacts(_ model: TripCostsModel, _ store: InMemoryCostsStore, _ text: String) -> GasPriceFacts {
        let whatIf = model.fuelCents(withYourPrice: text), reading = model.yourPriceEdit(text)
        return GasPriceFacts(tripName: montana.trip.name, milli: reading.milli,
                             oldFuelCents: model.fuelCents(with: store.tripCosts(montana.trip.id)), newFuelCents: whatIf.fuelCents,
                             result: whatIf.result, isElectric: RefillKind.of(store.costingVehicle(forTrip: montana.trip.id)?.kind) == .charge)
    }

    // MARK: Row 6, the gas price

    /// $50.23 is the core's, and both figures of the confirmation come before anything is written, through the bar's own path: 3.199 as
    /// the trip's price reprices the five legs, each rounded to the cent, 1759 + 576 + 896 + 1056 + 736 (not 15.7 gal × $3.199 = $50.22;
    /// DESIGN 6.1). Asking writes nothing; once confirmed and written, the model shows the same figure.
    @Test func fiftyDollarsTwentyThreeComesFromTheCostCore() async throws {
        let store = CostsModelFixture.store(montana)
        let model = CostsModelFixture.model(montana, store: store)
        #expect(await costsEventually { model.inputs?.summary.totals.fuelCents == 4864 })
        let facts = gasFacts(model, store, "3.199")
        #expect(facts.milli == 3199 && facts.oldFuelCents == 4864 && facts.newFuelCents == 5023 && facts.asksToConfirm)
        #expect(store.tripCosts(montana.trip.id).gasPrice == nil && model.inputs?.summary.totals.fuelCents == 4864)
        #expect(VoiceText.gasPriceConfirmation(facts)
                == "Set Montana Loop's gas price to 3 dollars 19.9 cents per gallon? Fuel becomes 50 dollars 23 cents instead of 48 dollars 64 cents.")
        #expect(model.setYourPrice("3.199") == .saved)
        #expect(await costsEventually { model.inputs?.summary.totals.fuelCents == 5023 })
        #expect(model.inputs?.summary.legs.map(\.fuelCents) == [1759, 576, 896, 1056, 736])
        #expect(VoiceText.gasPriceSet(facts) == "Gas is now 3 dollars 19.9 cents per gallon for Montana Loop. Fuel 50 dollars 23 cents.")
    }

    /// The other answers, each from a real model: live averages on a model never opened (no figure now, REVIEW-TC3E-3 S2: the caller
    /// opens and waits; this is what is said if the answer never comes); no vehicle (no figure after either); a figure out of the field's
    /// range (refused in the spoken form, nothing asked, nothing written); an electric trip (refused, nothing per gallon).
    @Test func theGasPriceAnswersFromTheModelsOwnFigures() {
        let liveStore = CostsModelFixture.store(montana)
        let live = CostsModelFixture.model(montana, store: liveStore,
                                           regional: .live(CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])))
        #expect(VoiceText.gasPriceConfirmation(gasFacts(live, liveStore, "3.199"))
                == "Set Montana Loop's gas price to 3 dollars 19.9 cents per gallon? Fuel becomes 50 dollars 23 cents.")
        var noVehicle = montana.seed
        noVehicle.vehicles = []
        let bareStore = CostsModelFixture.store(montana, seed: noVehicle)
        let bare = CostsModelFixture.model(montana, store: bareStore)
        #expect(VoiceText.gasPriceConfirmation(gasFacts(bare, bareStore, "3.199"))
                == "Set Montana Loop's gas price to 3 dollars 19.9 cents per gallon? Fuel would show no data.")
        let store = CostsModelFixture.store(montana)
        let model = CostsModelFixture.model(montana, store: store)
        let refused = gasFacts(model, store, "0.150")
        #expect(!refused.asksToConfirm && refused.newFuelCents == nil)
        #expect(VoiceText.gasPriceConfirmation(refused) == "Enter a price from 50 cents per gallon to 20 dollars per gallon.")
        #expect(store.tripCosts(montana.trip.id).gasPrice == nil)
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let electricSeed = CostsSeed(trips: [montana.trip.id: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                                     vehicles: CostsModelFixture.garage(ev, at: montana.typedAt))
        let evStore = CostsModelFixture.store(montana, seed: electricSeed)
        let evFacts = gasFacts(CostsModelFixture.model(montana, store: evStore), evStore, "3.199")
        #expect(evFacts.isElectric && !evFacts.asksToConfirm)
        #expect(VoiceText.gasPriceConfirmation(evFacts) == "Montana Loop's vehicle is electric; there is no gas price to set.")
    }

    /// A1 (REVIEW-11): a day's range warnings are the Day pane's own. Montana with the Camry's tank, the check on at 15% (a range of about
    /// 429 mi) and Libby, its Fuel stop, skipped: day 2 runs 501.2 mi with no stop. The warning Siri says is the one in the pane's flags for
    /// the same model (`DayPaneFlag.forDay` with `costs.fuelRangeFlags`, as `CostsFormat.dayPane` calls it), never a list passed beside it.
    @Test func theDaysRangeWarningIsThePanesOwn() async throws {
        var seed = montana.seed
        seed.vehicles[0].vehicle.tankGallons = 15.8
        seed.trips[montana.trip.id] = TripCostFields(fuelReservePercent: 15)
        seed.stops[montana.stopIDs[2]]?.isSkipped = true
        let model = makeModel(seed)
        #expect(await costsEventually { model.days.count == 2 && !model.days[1].fuelRangeFlags.isEmpty })
        let costs = model.days[1], schedule = montana.schedule[1]
        let facts = DayDriveFacts(day: .tomorrow, schedule: schedule, costs: costs, unit: model.unit)
        let pane = DayPaneFlag.forDay(schedule, costs, fuelRange: costs.fuelRangeFlags)
        let warning = DayPaneFlag.noFuelStop(.measured(tenths: 5012), range: 429, unit: .miles, refill: .fuel)
        #expect(pane.contains(warning), "the pane's flags: \(pane)")
        #expect(facts.flags == pane)
        #expect(model.days[0].fuelRangeFlags.isEmpty, "day 1 has none")
        let said = F.plain(VoiceText.dayDrive(facts, context: F.context(F.saturday1300)))
        #expect(said.contains("No fuel stop for 501.2 miles, range about 429 miles."), "\(said)")
        #expect(said == "Tomorrow, Sunday, June 13: 5 hours 3 minutes of driving, 267.8 miles, 3 stops, 1 skipped. Leave Lodge at Whitefish Lake at 8:00 AM, "
                + "arrive Spokane about 12:18 PM Pacific Time. No fuel stop for 501.2 miles, range about 429 miles. "
                + "Fuel, 26 dollars 2 cents, 8.4 gallons.", "\(said)")
    }

    /// F (REVIEW-11): an empty spoken price never clears the price he stored. The Your price field of the screen clears on an emptied text
    /// (`yourPriceEdit`, unchanged); the voice's own entry, `spokenYourPriceEdit`, reads an empty or blank reading as no price read: no fields to
    /// write, no price, and the answer asks again ("What price per gallon?"). A spoken price goes through as the screen's would.
    @Test func anEmptySpokenPriceNeverClearsHisStoredPrice() throws {
        var seed = montana.seed
        var fields = seed.trips[montana.trip.id] ?? .empty
        fields.gasPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: nil)
        seed.trips[montana.trip.id] = fields
        let model = makeModel(seed)
        let screen = model.yourPriceEdit("")
        #expect(screen.fields != nil && screen.fields?.gasPrice == nil, "the screen's emptied field clears the price: built, unchanged")
        for text in ["", "   ", "\n", " \t "] {
            let voice = model.spokenYourPriceEdit(text)
            #expect(voice.fields == nil && voice.milli == nil && voice.result == .saved, "\(text.debugDescription)")
            let facts = GasPriceFacts(tripName: "Montana Loop", milli: voice.milli, oldFuelCents: 4864, newFuelCents: nil, result: voice.result)
            #expect(!facts.asksToConfirm && VoiceText.gasPriceConfirmation(facts) == VoiceText.whatPricePerGallon)
        }
        let said = model.spokenYourPriceEdit("3.199")
        #expect(said.milli == 3199 && said.fields?.gasPrice?.milli == 3199 && said.result == .saved)
        let refused = model.spokenYourPriceEdit("21")
        #expect(refused.fields == nil && refused.milli == nil && refused.result != .saved)
    }

    // MARK: Rows 2, 3 and 4 on each sample

    /// Montana with its Camry: the day and the trip as the Day pane and the Costs bar show them.
    @Test func montanasDayAndTripAreSpokenAsTheScreenShowsThem() async throws {
        let model = makeModel()
        #expect(await costsEventually { model.inputs?.summary.totals.fuelCents == 4864 })
        #expect(F.plain(VoiceText.dayDrive(dayFacts(model, montana.schedule[1], .tomorrow), context: F.context(F.saturday1300)))
                == "Tomorrow, Sunday, June 13: 5 hours 3 minutes of driving, 267.8 miles, 3 stops, 1 skipped. Leave Lodge at Whitefish Lake at 8:00 AM, "
                + "arrive Spokane about 12:18 PM Pacific Time. Fuel, 26 dollars 2 cents, 8.4 gallons.")
        #expect(VoiceText.tripSummary(try totalsFacts(model, montana.basis), context: F.context(F.saturday0730))
                == "Montana Loop, June 12 to 13: 2 days, 1 night, 501.2 miles, 10 hours 17 minutes of driving. Fuel, 48 dollars 64 cents, "
                + "15.7 gallons. Lodging, 189 dollars, 1 night. Total, 237 dollars 64 cents.")
    }

    /// Montana with no vehicle: no Fuel is said (the screen shows "–"), and the Total is the Lodging with its caption, "lodging only".
    @Test func aTripWithNoVehicleSaysLodgingOnly() async throws {
        var seed = montana.seed
        seed.vehicles = []
        let model = makeModel(seed)
        #expect(await costsEventually { model.bar?.lodging.value == "$189.00" })
        #expect(F.plain(VoiceText.dayDrive(dayFacts(model, montana.schedule[1], .tomorrow), context: F.context(F.saturday1300)))
                == "Tomorrow, Sunday, June 13: 5 hours 3 minutes of driving, 267.8 miles, 3 stops, 1 skipped. Leave Lodge at Whitefish Lake at 8:00 AM, "
                + "arrive Spokane about 12:18 PM Pacific Time.")
        let remaining = RemainingDrive(from: "Logan Pass", minutes: try #require(montana.driving.perLeg[1]),
                                       distance: model.inputs.flatMap { VoiceDistance($0.summary.legs[1]) }, isEstimate: false)
        #expect(VoiceText.tonight(tonightFacts(model, montana.basis, night: 0, remaining: remaining), context: F.context(F.saturday1300))
                == "Tonight: Lodge at Whitefish Lake. 1 night, 189 dollars. It is 58.4 miles from Logan Pass, 1 hour 29 minutes of driving.")
        #expect(VoiceText.tripSummary(try totalsFacts(model, montana.basis), context: F.context(F.saturday0730))
                == "Montana Loop, June 12 to 13: 2 days, 1 night, 501.2 miles, 10 hours 17 minutes of driving. Lodging, 189 dollars, 1 night. "
                + "Total, 189 dollars, lodging only.")
    }

    /// Montana with the Camry and the lodge unpriced (S3): the bar's Total is the fuel alone and has no caption, so the Lodging pair, "–"
    /// with "1 night · 1 unpriced" under it, is said as the screen reads it; the Total never sounds complete.
    @Test func aTotalWithAnUnpricedStaySaysTheStayIsNotInIt() async throws {
        var seed = montana.seed
        seed.stops[montana.stopIDs[1]]?.stayTotalCents = nil
        let model = makeModel(seed)
        #expect(await costsEventually { model.bar?.total.value == "$48.64" })
        #expect(VoiceText.tripSummary(try totalsFacts(model, montana.basis), context: F.context(F.saturday0730))
                == "Montana Loop, June 12 to 13: 2 days, 1 night, 501.2 miles, 10 hours 17 minutes of driving. Fuel, 48 dollars 64 cents, "
                + "15.7 gallons. Lodging, no data, 1 night, 1 unpriced. Total, 48 dollars 64 cents.")
    }

    /// B5, from the real model with Settings in kilometres: every distance is the core's kilometre figure (the trip 806.6, day 2 431.0, the
    /// leg to the lodge 94.0), never the mile figure relabelled.
    @Test func kilometresFromTheModelAreItsKilometres() async throws {
        let model = CostsModelFixture.model(montana, store: CostsModelFixture.store(montana), unit: .kilometers)
        #expect(await costsEventually { model.inputs?.summary.totals.fuelCents == 4864 })
        let inputs = try #require(model.inputs)
        #expect(VoiceText.tripSummary(try totalsFacts(model, montana.basis), context: F.context(F.saturday0730, unit: .kilometers))
                == "Montana Loop, June 12 to 13: 2 days, 1 night, 806.6 kilometers, 10 hours 17 minutes of driving. Fuel, 48 dollars 64 cents, "
                + "15.7 gallons. Lodging, 189 dollars, 1 night. Total, 237 dollars 64 cents.")
        #expect(F.plain(VoiceText.dayDrive(dayFacts(model, montana.schedule[1], .tomorrow), context: F.context(F.saturday1300, unit: .kilometers)))
                == "Tomorrow, Sunday, June 13: 5 hours 3 minutes of driving, 431.0 kilometers, 3 stops, 1 skipped. Leave Lodge at Whitefish Lake at 8:00 AM, "
                + "arrive Spokane about 12:18 PM Pacific Time. Fuel, 26 dollars 2 cents, 8.4 gallons.")
        let remaining = RemainingDrive(from: "Logan Pass", minutes: try #require(montana.driving.perLeg[1]),
                                       distance: VoiceDistance(inputs.summary.legs[1]), isEstimate: false)
        #expect(VoiceText.tonight(tonightFacts(model, montana.basis, night: 0, remaining: remaining), context: F.context(F.saturday1300, unit: .kilometers))
                == "Tonight: Lodge at Whitefish Lake. 1 night, 189 dollars. It is 94.0 kilometers from Logan Pass, 1 hour 29 minutes of driving.")
        #expect(VoiceDistance(inputs.summary.legs[1]) == F.toLodge && VoiceDistance(inputs.summary.totals) == F.wholeTrip)
    }

    /// Canyon Country (no vehicle, its two stays unpriced, every drive an estimate): the header's 432.7 mi as it shows it; the Costs bar's
    /// "–" for Fuel (under it only Choose Vehicle) and Total left out, never "Lodging 0 dollars" (REVIEW-TC10A B1), and Lodging's "–" said
    /// with its caption as the screen reads it; Thursday as its Day pane shows it, the pane's own distance included; each night's answer,
    /// Wednesday's unpriced stay, Thursday's night with no stay, and Friday, the trip's last day.
    @Test func canyonCountrySaysWhatItsScreensShow() throws {
        let canyon = CostsPreviewData.canyonCountryCosts(), model = canyonModel(canyon)
        let atClock = F.context(canyon.now.timeIntervalSince1970)
        #expect(VoiceText.tripSummary(try totalsFacts(model, canyon.basis), context: atClock)
                == "Canyon Country, December 8 to 11: 4 days, 3 nights, 432.7 miles, 9 hours 55 minutes of driving. Drives estimated. "
                + "Lodging, no data, 2 nights, 2 unpriced.")
        let wednesdayNoon = F.context(1_796_842_800)   // Wed Dec 9, 2026, 12:00 PM MST
        let thursdayDistance = model.days[2].distanceSpoken
        #expect(thursdayDistance.hasSuffix(" miles") && model.days[2].distance != CostsText.unknown)
        #expect(F.plain(VoiceText.dayDrive(dayFacts(model, canyon.thursday, .tomorrow), context: wednesdayNoon))
                == "Tomorrow, Thursday, December 10: 1 hour 35 minutes of driving, \(thursdayDistance), 2 stops. Leave Lodging in Moab at 6:08 AM, "
                + "arrive Delicate Arch 2:54 PM. No place to stay. Drives estimated.")
        #expect(VoiceText.tonight(tonightFacts(model, canyon.basis, night: 1), context: wednesdayNoon)
                == "Tonight: Lodging in Moab. 1 night, no price.")
        #expect(VoiceText.tonight(tonightFacts(model, canyon.basis, night: 2), context: wednesdayNoon)
                == "No place to stay tonight on Canyon Country.")
        #expect(VoiceText.tonight(tonightFacts(model, canyon.basis, night: 3), context: wednesdayNoon)
                == "Canyon Country ends today, with no stay tonight.")
        #expect(model.tonight(dayIndex: 2, arrival: nil, arrivalZone: nil, arrivalIsAbout: false)?.noPlaceToStay == true)
        #expect(model.tonight(dayIndex: 3, arrival: nil, arrivalZone: nil, arrivalIsAbout: false) == nil)
    }

    /// No qualifier the screen does not show (the lead, 07:00Z): Canyon Country's header shows "432.7 mi" and "9 h 55 min" plain and says
    /// the drives are estimated once, in its readiness line; so the summary says both figures plain and "Drives estimated." right after
    /// them, and no "about" anywhere.
    @Test func canyonCountrysFiguresCarryNoQualifier() throws {
        let canyon = CostsPreviewData.canyonCountryCosts(), model = canyonModel(canyon)
        let sentence = VoiceText.tripSummary(try totalsFacts(model, canyon.basis), context: F.context(canyon.now.timeIntervalSince1970))
        #expect(sentence.contains("432.7 miles, 9 hours 55 minutes of driving. Drives estimated."))
        #expect(!sentence.contains("about"))
        #expect(!F.plain(VoiceText.dayDrive(dayFacts(model, canyon.thursday, .tomorrow), context: F.context(1_796_842_800))).contains("about"))
    }

    /// A stay of three nights from Page: its third night is still Page's, whichever stay began it (REVIEW-TC10A N4: the cost model's one
    /// rule, read; Moab holds the shared second night as the later stay).
    @Test func aLaterNightOfALongStayNamesItsStay() throws {
        let canyon = CostsPreviewData.canyonCountryCosts()
        let page = try #require(canyon.basis.trip.stops.first { $0.place.name == "Lodging in Page" })
        let model = canyonModel(canyon, CostsSeed(stops: [page.id: StopCostFields(stayNights: 3)]))
        let context = F.context(canyon.now.timeIntervalSince1970)
        #expect(VoiceText.tonight(tonightFacts(model, canyon.basis, night: 1), context: context) == "Tonight: Lodging in Moab. 1 night, no price.")
        #expect(VoiceText.tonight(tonightFacts(model, canyon.basis, night: 2), context: context) == "Tonight: Lodging in Page. 3 nights, no price.")
    }

    /// Row 1 from the real schedule: at 1:00 PM the lodge is next, left from Logan Pass by its leave-by.
    @Test func theNextMoveFromTheScheduleAndTheLegs() async throws {
        let model = makeModel()
        #expect(await costsEventually { model.inputs != nil })
        let schedule = F.schedule(montana)
        let resolved = VoiceResolver.nextStop(runningNext: nil, schedule: schedule, trip: montana.trip, today: F.day(6, 12),
                                              now: Date(timeIntervalSince1970: F.saturday1300))
        guard case .stop(let next) = resolved, let index = montana.stopIDs.firstIndex(of: next), index > 0 else {
            Issue.record("no next stop at 1:00 PM: \(resolved)")
            return
        }
        let timing = try #require(schedule.schedule(for: next))
        let facts = NextMoveFacts(tripName: montana.trip.name, from: montana.stopNames[montana.stopIDs[index - 1]], to: montana.stopNames[next] ?? "",
                                  leave: timing.leaveBy.map { VoiceTime($0, zone: F.mountain) }, leaveWord: .by,
                                  driveMinutes: montana.driving.perLeg[index], distance: model.inputs.flatMap { VoiceDistance($0.summary.legs[index]) },
                                  arrive: timing.arriveBy.map { VoiceTime($0, zone: F.mountain, isAbout: true) }, isEstimate: false)
        #expect(F.plain(VoiceText.nextMove(facts, context: F.context(F.saturday1300)))
                == "Leave Logan Pass by 1:45 PM for Lodge at Whitefish Lake: 1 hour 29 minutes, 58.4 miles, arrive about 3:14 PM.")
    }

    // MARK: Row 3, tonight, against Go

    /// Tonight is the cost model's booked night: Saturday's lodge, with no confirmation said; Sunday, the last day with no stay, is the
    /// trip's end, where Go's Tonight is absent (REVIEW-TC10A B2).
    @Test func tonightIsTheCostModelsBookedNight() async throws {
        let model = makeModel()
        #expect(await costsEventually { model.bookedNights.count == 2 })
        let remaining = RemainingDrive(from: "Logan Pass", minutes: try #require(montana.driving.perLeg[1]),
                                       distance: model.inputs.flatMap { VoiceDistance($0.summary.legs[1]) }, isEstimate: false)
        #expect(VoiceText.tonight(tonightFacts(model, montana.basis, night: 0, remaining: remaining), context: F.context(F.saturday1300))
                == "Tonight: Lodge at Whitefish Lake. 1 night, 189 dollars. It is 58.4 miles from Logan Pass, 1 hour 29 minutes of driving.")
        #expect(VoiceText.tonight(tonightFacts(model, montana.basis, night: 1), context: F.context(F.sunday1153))
                == "Montana Loop ends today, with no stay tonight.")
    }

    /// Two stays share night 2 (the lodge for 2 nights, Libby for 1): the later one, as Go's Tonight names it (R12-5), and the later in the
    /// scheduler's order, not the stored array's (R13-10): with Libby stored before the lodge, still Libby.
    @Test func aSharedNightNamesTheLaterStayAsGoDoes() async throws {
        let lodge = montana.stopIDs[1], libby = montana.stopIDs[2]
        var basis = montana.basis
        basis.trip.stops[2].kind = .lodging
        var seed = montana.seed
        seed.stops[lodge]?.stayNights = 2
        seed.stops[lodge]?.stayTotalCents = 30_001
        seed.stops[libby] = StopCostFields(role: .lodging, stayNights: 1, stayTotalCents: 12_000)
        var swapped = basis
        swapped.trip.stops.swapAt(1, 2)
        for stored in [basis, swapped] {
            let model = makeModel(seed, basis: stored)
            #expect(await costsEventually { model.bookedNights.count == 2 })
            #expect(VoiceText.tonight(tonightFacts(model, stored, night: 0), context: F.context(F.saturday1300))
                    == "Tonight: Lodge at Whitefish Lake. 2 nights, 300 dollars 1 cent.")
            #expect(VoiceText.tonight(tonightFacts(model, stored, night: 1), context: F.context(F.sunday1153)) == "Tonight: Libby. 1 night, 120 dollars.")
            #expect(model.tonight(dayIndex: 1, arrival: nil, arrivalZone: nil, arrivalIsAbout: false)?.booking?.hasPrefix("Libby") == true)
        }
    }

    /// "Tonight" keeps the calendar rule because Go's does (the lead, 05:58Z): Go's Tonight module is given the index of the library's
    /// today, read in the device's zone and counted from the trip's start (tc4f API 3), and Siri's night must be that index on both sides
    /// of midnight. Two stays share night 2, so the two nights name different stays: at 11:59:59 PM the lodge, at 12:30 AM Libby.
    @Test func siriAndGoNameTheSameNightAcrossMidnight() async throws {
        let lodge = montana.stopIDs[1], libby = montana.stopIDs[2]
        var basis = montana.basis
        basis.trip.stops[2].kind = .lodging
        var seed = montana.seed
        seed.stops[lodge]?.stayNights = 2
        seed.stops[lodge]?.stayTotalCents = 30_001
        seed.stops[libby] = StopCostFields(role: .lodging, stayNights: 1, stayTotalCents: 12_000)
        let model = makeModel(seed, basis: basis)
        #expect(await costsEventually { model.bookedNights.count == 2 })
        for (epoch, expected) in [(F.saturdayLastSecond, lodge), (F.sunday0030, libby)] {
            let library = LibraryModel(library: LibraryStore(container: try IterStoreSchema.makeInMemoryContainer()),
                                       now: { Date(timeIntervalSince1970: epoch) }, timeZone: F.mountain)
            let goIndex = basis.trip.startDay.days(until: library.today)
            guard case .day(let siriIndex, _) = VoiceResolver.dayIndex(.today, trip: TripSummaryFacts(basis.trip), today: F.context(epoch).today)
            else {
                Issue.record("no day of the trip at \(epoch)")
                continue
            }
            #expect(siriIndex == goIndex)
            let name = try #require(montana.stopNames[expected])
            #expect(VoiceText.tonight(tonightFacts(model, basis, night: siriIndex), context: F.context(epoch)).hasPrefix("Tonight: \(name)."))
            let goBooking = model.tonight(dayIndex: goIndex, arrival: nil, arrivalZone: nil, arrivalIsAbout: false)?.booking
            #expect(goBooking?.hasPrefix(name) == true, "\(String(describing: goBooking))")
        }
    }

    /// Montana's last day, Sunday at 12:30 AM: Siri's night and Go's are the same index, and with no stay there Go shows no Tonight and
    /// Siri says the trip ends, never "No place to stay" (DESIGN 2.5, R8-1).
    @Test func theLastNightIsTheTripsEndAsGoHasNone() async throws {
        let model = makeModel()
        #expect(await costsEventually { model.bookedNights.count == 2 })
        let context = F.context(F.sunday0030)
        guard case .day(let index, _) = VoiceResolver.dayIndex(.today, trip: TripSummaryFacts(montana.trip), today: context.today) else {
            Issue.record("Sunday is not a day of the trip")
            return
        }
        #expect(index == 1 && VoiceResolver.night(index, dayCount: montana.trip.dayCount, hasStay: model.bookedNights[index] != nil) == .tripEnds)
        #expect(model.tonight(dayIndex: index, arrival: nil, arrivalZone: nil, arrivalIsAbout: false) == nil)
        #expect(VoiceText.tonight(tonightFacts(model, montana.basis, night: index), context: context) == "Montana Loop ends today, with no stay tonight.")
    }

    // MARK: Nothing private is spoken (the Iter lead, 06:28Z)

    /// Once per field of the one list: the lodge has a booking link, a confirmation number and notes, each a distinctive value. Every
    /// answer that can name that stay (tonight, the trip summary, the day summary, the next move, the add-a-stop confirmation) says none
    /// of them; the facts a LOCKED snippet is given (locked, or the system cannot tell) hold none; only the unlocked snippet carries it.
    @Test(arguments: PrivateStayField.allCases)
    func noPrivateStayFieldIsSpokenOrHandedToALockedSnippet(_ field: PrivateStayField) async throws {
        let lodge = montana.stopIDs[1]
        var lodgeFields = try #require(montana.seed.stops[lodge])
        func secret(_ field: PrivateStayField) -> String { "PRIVATE-\(field.rawValue)-7781" }
        for each in PrivateStayField.allCases {
            switch each {
            case .bookingLink: lodgeFields.stayURL = secret(each)
            case .confirmation: lodgeFields.stayConfirmation = secret(each)
            case .notes: lodgeFields.stayNotes = secret(each)
            }
        }
        var seed = montana.seed
        seed.stops[lodge] = lodgeFields
        let model = makeModel(seed)
        #expect(await costsEventually { model.bookedNights.count == 2 && model.bar != nil })
        let lodgeName = try #require(montana.stopNames[lodge])
        let tonight = tonightFacts(model, montana.basis, night: 0,
                                   remaining: RemainingDrive(from: "Logan Pass", minutes: 89, distance: F.toLodge, isEstimate: false))
        let nextMove = NextMoveFacts(tripName: montana.trip.name, from: "Logan Pass", to: lodgeName,
                                     leave: VoiceTime(F.leaveLogan, zone: F.mountain), leaveWord: .by, driveMinutes: 89, distance: F.toLodge,
                                     arrive: VoiceTime(F.arriveLodge, zone: F.mountain, isAbout: true), isEstimate: false)
        let addStop = AddStopFacts(placeName: "Whitefish", dayIndex: 0, after: "Logan Pass", before: lodgeName,
                                   effectLines: ["about 14 minutes more"], effectRemarks: ["Drives estimated"])
        let atOne = F.context(F.saturday1300)
        let spoken = [VoiceText.tonight(tonight, context: atOne),
                      VoiceText.tripSummary(try totalsFacts(model, montana.basis), context: atOne),
                      VoiceText.dayDrive(dayFacts(model, montana.schedule[0], .today), context: atOne),
                      VoiceText.nextMove(nextMove, context: atOne),
                      VoiceText.addStopConfirmation(addStop, context: atOne)]
        #expect(spoken.allSatisfy { $0.contains(lodgeName) || $0.hasPrefix("Montana Loop") }, "every answer is about this stay's trip")
        for sentence in spoken {
            #expect(!sentence.contains(secret(field)), "\(sentence)")
        }
        let details = UnlockedStayDetails(lodgeFields)
        for unlocked in [false, nil] as [Bool?] {
            let snippet = StaySnippetFacts(tonight, details: details, deviceUnlocked: unlocked)
            #expect(snippet.details == nil)
            #expect(!String(describing: snippet).contains(secret(field)))
        }
        #expect(StaySnippetFacts(tonight, details: details, deviceUnlocked: true).details?.values[field] == secret(field))
    }
}
