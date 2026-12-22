import Foundation
import Testing
import IterCosts
import IterModel
import IterSources
@testable import IterFeatures

/// The regional averages through `FuelPriceProviding` (DESIGN 6.6, R9-2), with `CostsFakeFuelPrices` and no network: asked only while
/// open, once per grade while its answer holds (an empty or old one is asked again on the next recompute), never for electricity;
/// "Finding the regional price…" until a grade is answered, open or closed; an empty or old answer leaves "–" with Add Price. Each test waits for the model's question itself (`costsAwaitQuestion`, the stub's
/// `untilAsked`/`untilHeld`), under a five-minute time limit for a real hang; only a store write reaching the open model through its
/// observation, which nothing can await, is waited for on a clock (`costsEventually`). A whole-target run keeps the main actor busy for
/// 12 to 13 seconds, so a result must not depend on how long anything took.
@MainActor
@Suite struct CostsTripFetchTests {
    let montana = CostsPreviewData.montana()

    func makeModel(_ prices: CostsFakeFuelPrices, seed: CostsSeed? = nil, now: Date? = nil) -> (InMemoryCostsStore, TripCostsModel) {
        let store = CostsModelFixture.store(montana, seed: seed)
        return (store, CostsModelFixture.model(montana, store: store, regional: .live(prices), now: now))
    }

    @Test(.timeLimit(.minutes(5))) func liveFetchFindsThenPrices() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)], holds: true)
        let (_, model) = makeModel(prices)
        // Closed, nothing is asked, and nothing reads as unpriced either: the figure is still to be found.
        let closed = try #require(model.bar)
        #expect(closed.gasLine == GasLineValue(label: "Gas price", value: "Finding the regional price…", gradeNote: nil, opensSummary: false))
        #expect(closed.fuel.value == "–" && model.isFindingRegionalPrice && prices.calls.isEmpty)
        model.open()
        let question = try #require(model.fetchTask)
        let finding = try #require(model.bar)
        #expect(finding.gasLine?.value == "Finding the regional price…" && finding.fuel.value == "–")
        #expect(model.driveFuel.allSatisfy { !$0.showsAddPrice && $0.sourceLine == "Finding the regional price…" })
        #expect(model.driveFuel[0].fuelLine == "5.5 gal · –")
        await prices.untilHeld()
        prices.release()
        await costsAwaitQuestion(question)
        #expect(model.bar?.fuel.value == "$48.64")
        #expect(model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7" && !model.isFindingRegionalPrice)
        #expect(model.driveFuel.allSatisfy { $0.sourceLine == nil })
        #expect(prices.calls == [.regular])
        model.close()
    }

    /// Recomputes, updates, store writes and a second `open()` while the question is out ask nothing more; a new effective grade asks
    /// once more and drops the old question; an answer with a current week holds, and later recomputes ask nothing.
    @Test(.timeLimit(.minutes(5))) func askedOncePerGradeWhileItsAnswerHolds() async throws {
        let prices = CostsFakeFuelPrices(answer: [], holds: true)
        let (store, model) = makeModel(prices)
        model.open()
        let first = try #require(model.fetchTask)
        model.update(montana.basis)
        model.update(montana.basis)
        model.open()
        var notes = store.stopCosts(montana.stopIDs[3])
        notes.stayNotes = "Bridge"
        store.setStopCosts(notes, for: montana.stopIDs[3], actionName: "Notes")
        // A real write (an equal one is dropped without a revision), so the wait below has a recompute to wait for.
        #expect(store.revision != model.seenRevision)
        await prices.untilHeld()
        // The write reaches the open model through its observation, which no test can await: wait for that recompute, then see it
        // started no question of its own.
        #expect(await costsEventually { model.seenRevision == store.revision })
        #expect(prices.calls == [.regular] && model.fetchTask == first)
        var fields = store.tripCosts(montana.trip.id)
        fields.fuelGrade = .premium
        store.setTripCosts(fields, for: montana.trip.id, actionName: "Trip Settings")
        await prices.untilAsked(2)
        #expect(prices.calls == [.regular, .premium] && prices.cancelled == 1)
        let second = try #require(model.fetchTask)
        #expect(second != first)
        await costsAwaitQuestion(first)
        await prices.untilHeld()
        prices.release([CostsModelFixture.weekOfJune7(3598, grade: .premium)])
        await costsAwaitQuestion(second)
        #expect(model.bar?.fuel.value == "$56.49")
        // The answer holds (a current week), so later recomputes start no question; the model starts one synchronously in
        // `fetchIfNeeded`, so `fetchTask` read straight after the calls says so.
        model.refresh()
        model.update(montana.basis)
        #expect(model.fetchTask == nil && prices.calls == [.regular, .premium])
        model.close()
    }

    /// Opened without signal, the trip is not stuck on "–" until he leaves and returns. An empty answer (offline, failed, or a
    /// call that joined another grade's attempt) does not hold, so the next recompute asks again and the provider spaces the requests.
    /// Nothing is asked while a question is out, and the recompute an answer brings asks nothing, so an empty answer cannot loop.
    @Test(.timeLimit(.minutes(5))) func anEmptyAnswerIsAskedAgainByTheNextRecompute() async throws {
        let prices = CostsFakeFuelPrices(answer: [], holds: true)
        let (_, model) = makeModel(prices)
        model.open()
        let first = try #require(model.fetchTask)
        await prices.untilHeld()
        model.refresh()
        model.update(montana.basis)
        // A new question would replace `fetchTask` synchronously.
        #expect(model.fetchTask == first && prices.calls == [.regular], "nothing while the question is out")
        prices.release()
        await costsAwaitQuestion(first)
        // `received` recomputes before it lets the grade be asked again, so its own recompute starts no question.
        #expect(!model.isFindingRegionalPrice && model.fetchTask == nil && prices.calls == [.regular], "the answer's own recompute asks nothing")
        #expect(model.bar?.fuel.value == "–" && model.driveFuel.allSatisfy(\.showsAddPrice))
        model.refresh()
        let second = try #require(model.fetchTask)
        await prices.untilHeld()
        #expect(prices.calls == [.regular, .regular])
        // Asked again, it still reads "–" with Add Price, not "Finding": the grade has had an answer.
        #expect(!model.isFindingRegionalPrice && model.bar?.fuel.value == "–")
        prices.release([CostsModelFixture.weekOfJune7(3098)])
        await costsAwaitQuestion(second)
        #expect(model.bar?.fuel.value == "$48.64")
        model.close()
    }

    /// The bound on the re-ask: with a provider that always answers with nothing that holds, empty or only a week older than 7 days
    /// each time, N recomputes make at most N questions, one each, and an answer makes none. A loop would show here as
    /// calls racing past the recompute count.
    @Test(.timeLimit(.minutes(5)), arguments: [false, true])
    func aProviderThatNeverHoldsIsAskedAtMostOncePerRecompute(withAnOldWeek: Bool) async throws {
        let prices = CostsFakeFuelPrices(answer: withAnOldWeek ? [week(Self.may24, 3050)] : [])
        let (_, model) = makeModel(prices)
        model.open()
        let first = try #require(model.fetchTask)
        await costsAwaitQuestion(first)
        // `fetchTask` is nil once the answer has been taken in, and the answer's own recompute started none.
        #expect(prices.calls.count == 1 && model.fetchTask == nil)
        for recomputes in 2...5 {
            model.refresh()
            let question = try #require(model.fetchTask)
            await costsAwaitQuestion(question)
            #expect(prices.calls.count == recomputes && model.fetchTask == nil)
        }
        model.close()
    }

    // MARK: An answer holds only with a current week (R13-9)

    /// Mondays, 00:00 UTC, as EIA dates a week: May 3 (40 days before the sample's clock, past day 35), May 24 (19 days: "latest
    /// available"), Jun 14 (the Monday after the sample's week).
    static let may3: TimeInterval = 1_809_302_400, may24: TimeInterval = 1_811_116_800, june14: TimeInterval = 1_812_931_200

    func week(_ monday: TimeInterval, _ milli: Int) -> FuelPrice {
        FuelPrice(area: .padd4, grade: .regular, priceMilli: milli, week: Date(timeIntervalSince1970: monday),
                  published: Date(timeIntervalSince1970: monday + 86_400))
    }

    /// Opened without signal on a kept week past day 35: the resolver drops it, so "–"; the next recompute asks again and takes the
    /// current week once there is one, without the trip being closed and reopened.
    @Test(.timeLimit(.minutes(5))) func aKeptWeekPastDay35IsAskedAgain() async throws {
        let prices = CostsFakeFuelPrices(answer: [week(Self.may3, 3050)])
        let (_, model) = makeModel(prices)
        model.open()
        let first = try #require(model.fetchTask)
        await costsAwaitQuestion(first)
        #expect(prices.calls.count == 1 && model.fetchTask == nil)
        #expect(model.bar?.fuel.value == "–" && model.bar?.gasLine == nil)
        prices.setAnswer([CostsModelFixture.weekOfJune7(3098)])
        model.refresh()
        let second = try #require(model.fetchTask)
        await costsAwaitQuestion(second)
        #expect(model.bar?.fuel.value == "$48.64")
        #expect(prices.calls == [.regular, .regular])
        model.close()
    }

    /// An older week within 35 days prices the trip as "latest available", and does not hold: nothing is asked while a question is out,
    /// the next recompute asks, and the current week then holds.
    @Test(.timeLimit(.minutes(5))) func anOlderWeekIsUsedAndAskedAgain() async throws {
        let prices = CostsFakeFuelPrices(answer: [week(Self.may24, 3050)], holds: true)
        let (_, model) = makeModel(prices)
        model.open()
        let first = try #require(model.fetchTask)
        await prices.untilHeld()
        model.refresh()
        #expect(model.fetchTask == first && prices.calls == [.regular], "nothing while the question is out")
        prices.release()
        await costsAwaitQuestion(first)
        #expect(model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of May 24, latest available")
        #expect(model.fetchTask == nil && prices.calls == [.regular], "the answer's own recompute asks nothing")
        model.refresh()
        let second = try #require(model.fetchTask)
        await prices.untilHeld()
        #expect(prices.calls == [.regular, .regular])
        prices.release([CostsModelFixture.weekOfJune7(3098)])
        await costsAwaitQuestion(second)
        #expect(model.bar?.fuel.value == "$48.64")
        #expect(model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        model.refresh()
        #expect(model.fetchTask == nil && prices.calls == [.regular, .regular], "a current week holds")
        model.close()
    }

    /// On a Monday before EIA publishes, last week's figure is exactly 7 days old: it prices the trip and does not hold, so the new
    /// week is taken on a later recompute (6.6 (a): a newer week is due AT Monday 00:00:00 UTC).
    @Test(.timeLimit(.minutes(5))) func lastWeekOnAMondayIsAskedAgain() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let (_, model) = makeModel(prices, now: Date(timeIntervalSince1970: Self.june14))
        model.open()
        let first = try #require(model.fetchTask)
        await costsAwaitQuestion(first)
        #expect(prices.calls.count == 1 && model.fetchTask == nil)
        #expect(model.bar?.fuel.value == "$48.64" && model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 7")
        prices.setAnswer([week(Self.june14, 3150)])
        model.refresh()
        let second = try #require(model.fetchTask)
        await costsAwaitQuestion(second)
        #expect(model.bar?.gasLine?.value == "EIA Rocky Mountain average, week of Jun 14")
        // 55, 18, 28, 33 and 23 tenths of a gallon at $3.150: 1733 + 567 + 882 + 1040 + 725 cents.
        #expect(model.bar?.fuel.value == "$49.47" && prices.calls == [.regular, .regular])
        model.close()
    }

    /// A failed fetch brings nothing: "–" with Add Price, never a price from elsewhere, and no "Finding" once it has answered.
    @Test(.timeLimit(.minutes(5))) func failedFetchLeavesADash() async throws {
        var seed = montana.seed
        seed.lastPrices = LastPrices(gasMilli: 3098)
        let prices = CostsFakeFuelPrices(answer: [], holds: true)
        let (_, model) = makeModel(prices, seed: seed)
        model.open()
        let question = try #require(model.fetchTask)
        // While the average is being found, "Use $3.098 (last used)" is not offered.
        #expect(model.bar?.yourPrice?.suggestion == nil)
        await prices.untilHeld()
        prices.release()
        await costsAwaitQuestion(question)
        #expect(!model.isFindingRegionalPrice)
        let bar = try #require(model.bar)
        #expect(bar.fuel.value == "–" && bar.fuel.caption == "15.7 gal · 0 of 5 legs priced" && bar.gasLine == nil)
        #expect(bar.yourPrice?.suggestion == "Use $3.098 (last used)")
        #expect(model.driveFuel.allSatisfy { $0.showsAddPrice && $0.sourceLine == nil } && prices.calls == [.regular])
        model.close()
    }

    /// Day 1 of a trip priced at two fuel stops, with its first leg's average still to come: the trip names two sources;
    /// the day names the one source among its priced legs; the waiting leg's row says so and offers no Add Price.
    @Test(.timeLimit(.minutes(5))) func aDayWithAPricedAndAWaitingLeg() async throws {
        var seed = montana.seed
        seed.stops[montana.stopIDs[0]] = StopCostFields(role: .fuel, fuelPrice: TypedPrice(milli: 3150, setAt: montana.typedAt, grade: .regular))
        seed.stops[montana.stopIDs[2]]?.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        let prices = CostsFakeFuelPrices(answer: [], holds: true)
        let (_, model) = makeModel(prices, seed: seed)
        model.open()
        let question = try #require(model.fetchTask)
        let bar = try #require(model.bar)
        #expect(bar.gasLine == GasLineValue(label: "Gas prices", value: "2 sources", gradeNote: nil, opensSummary: true))
        #expect(bar.fuel.value == "–" && bar.fuel.caption == "15.7 gal · 4 of 5 legs priced")
        let day = model.days[0]
        #expect(day.gasLine == GasLineValue(label: "Gas price", value: "Logan Pass, entered Jun 11", gradeNote: nil, opensSummary: false))
        #expect(day.fuel.value == "–" && day.fuel.caption == "7.3 gal · 1 of 2 legs priced")
        #expect(model.driveFuel[0].fuelLine == "5.5 gal · –" && model.driveFuel[0].sourceLine == "Finding the regional price…")
        #expect(model.driveFuel[0].sourceLines == ["Finding the regional price…"])
        #expect(!model.driveFuel[0].showsAddPrice)
        #expect(model.driveFuel[0].spoken == "Fuel 5.5 gallons, no data, Finding the regional price…")
        #expect(model.summary?.legs[0].fuelCaption == "–")
        #expect(model.driveFuel[1].fuelLine == "1.8 gal · $5.67 at $3.150" && model.driveFuel[1].sourceLine == nil)
        #expect(model.days[1].fuel.value == "$26.74" && model.days[1].gasLine?.value == "2 sources")
        #expect(model.driveFuel.dropFirst(2).map(\.sourceLine) == ["Logan Pass, entered Jun 11", "Libby, entered Jun 11",
                                                                   "Libby, entered Jun 11"] as [String?])
        await prices.untilHeld()
        prices.release()
        await costsAwaitQuestion(question)
        #expect(!model.isFindingRegionalPrice)
        #expect(model.driveFuel[0].showsAddPrice && model.driveFuel[0].sourceLine == nil && model.driveFuel[0].sourceLines.isEmpty)
        #expect(model.driveFuel[0].fuelLine == "5.5 gal · no price" && model.summary?.legs[0].fuelCaption == "no price")
        model.close()
    }

    /// A question dropped because the grade changed is answered late with the old grade's week: that answer is not kept, and the
    /// current question can still be cancelled (the late answer must not take its place).
    @Test(.timeLimit(.minutes(5))) func aLateAnswerForAnOldGradeIsDropped() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)], holds: true)
        let (store, model) = makeModel(prices)
        model.open()
        let regular = try #require(model.fetchTask)
        await prices.untilHeld()
        var fields = store.tripCosts(montana.trip.id)
        fields.fuelGrade = .premium
        store.setTripCosts(fields, for: montana.trip.id, actionName: "Trip Settings")
        await prices.untilAsked(2)
        await prices.untilHeld()
        let premium = try #require(model.fetchTask)
        #expect(prices.calls == [.regular, .premium] && prices.held == 1 && premium != regular)
        // The Regular question, cancelled, was answered with its week and has ended: had the model taken that late answer, `received`
        // would have cleared `fetchTask`, and Premium is still being found.
        await costsAwaitQuestion(regular)
        #expect(model.fetchTask == premium && model.isFindingRegionalPrice && model.bar?.fuel.value == "–")
        // A cancelled question is answered with the stub's answer, now Premium's own week: published, it would read $56.49 and end "Finding…".
        prices.setAnswer([CostsModelFixture.weekOfJune7(3598, grade: .premium)])
        let before = model.bar
        model.close()
        #expect(prices.cancelled == 2 && prices.held == 0)
        await costsAwaitQuestion(premium)
        #expect(model.bar == before && model.bar?.fuel.value == "–")
    }

    /// The model keeps no copy of its own: when the provider later has nothing for the grade, the legs read "–", not the week it had.
    @Test(.timeLimit(.minutes(5))) func aLaterEmptyAnswerReplacesTheKeptOne() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let (_, model) = makeModel(prices)
        model.open()
        let first = try #require(model.fetchTask)
        await costsAwaitQuestion(first)
        #expect(model.bar?.fuel.value == "$48.64")
        model.close()
        prices.setAnswer([])
        model.open()
        let second = try #require(model.fetchTask)
        await costsAwaitQuestion(second)
        #expect(prices.calls.count == 2 && !model.isFindingRegionalPrice && model.bar?.gasLine == nil)
        #expect(model.bar?.fuel.value == "–" && model.bar?.fuel.caption == "15.7 gal · 0 of 5 legs priced")
        model.close()
    }

    /// The provider answers with what it keeps, however old (FuelPriceProviding.swift:76): past day 35 the legs read "–", not the old week.
    @Test(.timeLimit(.minutes(5))) func anOldAnswerIsNotUsed() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let (_, model) = makeModel(prices, now: Date(timeIntervalSince1970: 1_815_436_800))
        model.open()
        let question = try #require(model.fetchTask)
        await costsAwaitQuestion(question)
        #expect(prices.calls.count == 1 && !model.isFindingRegionalPrice)
        #expect(model.bar?.fuel.value == "–" && model.bar?.gasLine == nil)
        model.close()
    }

    @Test(.timeLimit(.minutes(5))) func closeCancelsTheFetch() async throws {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)], holds: true)
        let (_, model) = makeModel(prices)
        model.open()
        let question = try #require(model.fetchTask)
        await prices.untilHeld()
        let before = model.bar
        model.close()
        #expect(prices.cancelled == 1 && prices.held == 0)
        // The cancelled question was answered with the real figure and has ended: had the model published it, Fuel would read $48.64.
        await costsAwaitQuestion(question)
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

    @Test func nothingIsAskedWhileClosed() {
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let (store, model) = makeModel(prices)
        model.update(montana.basis)
        var fields = store.tripCosts(montana.trip.id)
        fields.fuelGrade = .premium
        store.setTripCosts(fields, for: montana.trip.id, actionName: "Trip Settings")
        model.update(montana.basis)
        // No question was started, so none can be asked later: the model starts every question synchronously, in `fetchIfNeeded` called from
        // `recompute`, and a closed model arms no observation (`armObservation`). Read straight after the call; nothing to wait for.
        #expect(model.askedGrade == nil && model.fetchTask == nil && !model.observing)
        // Premium is not answered, so its legs are still being found, never "–" with Add Price.
        #expect(prices.calls.isEmpty && model.isFindingRegionalPrice && model.bar?.fuel.value == "–")
        #expect(model.driveFuel.allSatisfy { !$0.showsAddPrice })
    }

    /// The grade asked is the costing vehicle's effective grade, never the trip's stored field alone: a Premium trip on a diesel truck asks
    /// for diesel (`costingVehicle(forTrip:)` applies a trip grade only within the vehicle's `kind.fuelGrades`).
    @Test(.timeLimit(.minutes(5))) func aTripGradeTheVehicleCannotTakeIsNotAsked() async throws {
        let truck = Vehicle(name: "Diesel Truck", kind: .diesel, fuelGrade: .diesel, combinedMPG: 20)
        let seed = CostsSeed(trips: [montana.trip.id: TripCostFields(fuelGrade: .premium)], stops: montana.seed.stops,
                             vehicles: CostsModelFixture.garage(truck, at: montana.typedAt))
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3598, grade: .premium)])
        let (_, model) = makeModel(prices, seed: seed)
        model.open()
        let question = try #require(model.fetchTask)
        await costsAwaitQuestion(question)
        #expect(!model.isFindingRegionalPrice)
        #expect(prices.calls == [.diesel] && model.bar?.fuel.value == "–" && model.bar?.fuel.caption == "25.1 gal · 0 of 5 legs priced")
        model.close()
    }

    /// Electricity has no EIA series: an electric vehicle asks nothing, even one carrying a gas grade.
    @Test func electricAsksNothing() {
        let ev = Vehicle(name: "Test EV", kind: .electric, kWhPer100Miles: 25.0)
        let seed = CostsSeed(trips: [montana.trip.id: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                             vehicles: CostsModelFixture.garage(ev, at: montana.typedAt))
        let prices = CostsFakeFuelPrices(answer: [CostsModelFixture.weekOfJune7(3098)])
        let (_, model) = makeModel(prices, seed: seed)
        model.open()
        // No question was started, so none can be asked later: the model starts every question synchronously, in `fetchIfNeeded` called
        // from `recompute`, whose guard turns an electric vehicle away. Read straight after `open()`; nothing to wait for.
        #expect(model.askedGrade == nil && model.fetchTask == nil)
        #expect(prices.calls.isEmpty && model.bar?.fuel.value == "$20.05" && !model.isFindingRegionalPrice)
        model.close()
    }
}
