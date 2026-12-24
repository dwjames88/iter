import Foundation
import SwiftUI
import Testing
import IterCosts
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// Hand-in 2, TC8 item 5: a stop's card carries module 2a, This stop (the road section: Price here at a Fuel stop, the three distances, Kind, Skip this stop), after
// its actions, and a lodging stop adds 2b, Stay, after 2a (DESIGN 2.4, lines 533 and 534). Each is made once per stop from the card's own stop ids over the window's
// one cost model; a card opened from Find or Home, or in a container with no costs store, draws neither. What is asserted is what the card was laid out with
// (the frames it reports), and the values the models it made read.

@MainActor @Suite("Placement: a stop's card, This stop and Stay (item 5)", .serialized) struct PlacementStopCardTests {
    private let us = TimelineLines.us

    private func stop(_ name: String, in build: BuildModel) throws -> BuildStop { try #require(build.stops.first { $0.name == name }, "no stop \(name)") }

    /// The card of a Montana stop, laid out at 402 pt.
    private func card(_ name: String) async throws -> (m: (models: PanelModels, id: UUID, build: BuildModel, costs: TripCostsModel), stop: BuildStop, probe: LayoutProbe) {
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let s = try stop(name, in: m.build)
        m.models.openStop(trip: m.id, stop: s.id)
        #expect(m.models.find.card != nil, "the stop's place is the card")
        let view = PlaceCardView(models: m.models, detent: .large, stop: PlaceCardStop(trip: m.id, stop: s.id))
        let probe = try await CostsSnapshot.frames(view.environment(\.locale, us), width: 402, height: 4_000)
        return (m, s, probe)
    }

    // MARK: Order

    @Test func aFuelStopDrawsThisStopAfterTheActionsAndNoStay() async throws {
        let (_, _, p) = try await card("Libby")
        let actions = try #require(p.frame("card.actions"), "\(p.frames.keys.sorted())"), thisStop = try #require(p.frame("card.thisStop"))
        #expect(actions.maxY <= thisStop.minY + 0.5, "2a after the actions: \(actions), \(thisStop)")
        #expect(p.frame("road.priceHere") != nil && p.frame("road.kind") != nil && p.frame("road.skip") != nil, "a Fuel stop: Price here, Kind, Skip: \(p.frames.keys.sorted())")
        #expect(p.frame("card.stay") == nil && p.frame("stay.total") == nil, "no Stay on a waypoint")
        #expect(p.frame("road.priceHere").map { $0.minY < (p.frame("road.kind")?.minY ?? 0) } == true, "Price here comes first")
    }

    @Test func theLodgesCardAddsStayAfterThisStop() async throws {
        let (_, _, p) = try await card("Lodge at Whitefish Lake")
        let thisStop = try #require(p.frame("card.thisStop")), stay = try #require(p.frame("card.stay"), "\(p.frames.keys.sorted())")
        #expect(thisStop.maxY <= stay.minY + 0.5, "2b after 2a: \(thisStop), \(stay)")
        #expect(p.frame("stay.nights") != nil && p.frame("stay.total") != nil)
    }

    @Test func aPlaceOpenedFromFindHasNeither() async throws {
        let f = try PanelFixture()
        let place = try #require(f.mesaArch).id
        f.models.openPlace(place)
        let p = try await CostsSnapshot.frames(PlaceCardView(models: f.models, detent: .large).environment(\.locale, us), width: 402, height: 4_000)
        #expect(p.frame("card.actions") != nil && p.frame("card.thisStop") == nil && p.frame("card.stay") == nil, "\(p.frames.keys.sorted())")
    }

    @Test func canyonCountrysStopsHaveThisStopAndOnlyTheLodgingHasStay() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: id)
        for s in build.stops {
            f.models.openStop(trip: id, stop: s.id)
            let p = try await CostsSnapshot.frames(PlaceCardView(models: f.models, detent: .large, stop: PlaceCardStop(trip: id, stop: s.id)).environment(\.locale, us), width: 402, height: 4_000)
            #expect(p.frame("card.thisStop") != nil, "\(s.name): 2a is drawn")
            #expect((p.frame("card.stay") != nil) == (s.kind == .lodging), "\(s.name) (\(s.kind)): Stay only on a lodging")
        }
    }

    // MARK: The models the card makes

    @Test func theStaysBudgetLineReadsAsAcceptance11() async throws {
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let lodge = try stop("Lodge at Whitefish Lake", in: m.build)
        let store = try #require(m.models.container.costsStore)
        var trip = store.tripCosts(m.id)
        trip.nightlyBudgetCents = 20_000
        store.setTripCosts(trip, for: m.id, actionName: "Trip Settings", undoManager: nil)
        let (_, stay) = PlaceCardView.makeRoadModels(models: m.models, trip: m.id, stop: lodge.id)
        let model = try #require(stay, "the card makes a Stay model for a lodging")
        #expect(model.setTotal("189").message == nil)
        #expect(model.values?.budgetWarning == nil, "$189.00 for 1 night under $200.00: no warning, \(String(describing: model.values))")
        #expect(model.setTotal("212").message == nil)
        #expect(model.values?.budgetWarning.map(TimelineLines.plain) == "Over your $200.00 a night budget by $12.00", "\(String(describing: model.values?.budgetWarning))")
        model.setNights(3)
        #expect(model.setTotal("500").message == nil)
        #expect(model.values?.total.unit == "$500.00 for 3 nights", "\(String(describing: model.values?.total.unit))")
        #expect(model.values?.total.text == "$500.00")
    }

    @Test func aPriceTypedAtAFuelStopMovesTheBarAndTheDayInTheSameFrame() async throws {
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let libby = try stop("Libby", in: m.build)
        let (road, _) = PlaceCardView.makeRoadModels(models: m.models, trip: m.id, stop: libby.id)
        let model = try #require(road)
        let before = try #require(m.costs.bar)
        #expect(model.setPriceHere("3.199") == .saved)
        let after = try #require(m.costs.bar)
        #expect(TimelineLines.plain(after.fuel.value) == "$49.21" && TimelineLines.plain(after.total.value) == "$238.21", "bar was \(before.fuel.value) / \(before.total.value), now \(after.fuel.value) / \(after.total.value)")
        #expect(after.gasLine != nil, "the gas price line names its two sources")
        let pane = try #require(TripView.dayPane(day: 1, build: m.build, costs: m.costs, deviceZone: PanelFixture.denver, today: m.models.library.today, locale: us)).values(locale: us)
        #expect(pane.facts.first { $0.label == "Fuel" }.map { TimelineLines.plain($0.value) } == "$26.59", "Day 2's pane: \(pane.facts)")
    }

    @Test func theSkippedStopsCardHasItsSwitchOn() async throws {
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let kootenai = try stop("Kootenai Falls", in: m.build)
        let (road, _) = PlaceCardView.makeRoadModels(models: m.models, trip: m.id, stop: kootenai.id)
        #expect(try #require(road).values?.isSkipped == true)
    }

    @Test func theModelsAreMadeFromTheStopsIdsOrNotAtAll() async throws {
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let gone = PlaceCardView.makeRoadModels(models: m.models, trip: m.id, stop: UUID())
        #expect(gone.road == nil && gone.stay == nil, "a stop that is not in the trip has no models")
    }

    // The trip's page closes its build model as it leaves the screen under a pushed level; the card's road section reads the trip's drives (the three distances), so the
    // card keeps the model open while it is the pushed level (as Summary does, `keepBuildOpenForSummary`).
    @Test func aStopCardPushedOverTheTripKeepsTheTripsDrivesOpen() async throws {
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let libby = try stop("Libby", in: m.build)
        let at = PlaceCardStop(trip: m.id, stop: libby.id)
        m.build.close()
        #expect(!m.build.isOpen)
        PlaceCardView.keepBuildOpen(models: m.models, stop: at)
        #expect(!m.build.isOpen, "a card that is not the pushed level opens nothing")
        m.models.navigator.showStop(trip: m.id, stop: libby.id)
        PlaceCardView.keepBuildOpen(models: m.models, stop: at)
        #expect(m.build.isOpen, "the pushed card keeps the trip's drives open")
    }
}
