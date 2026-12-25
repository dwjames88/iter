import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// Hand-in 2, item b: what hand-in 1 drew and left inert is wired to the hosts' navigator calls (read on redesign-hosts-2 b859ed2a, AppNavigator.swift:103 addPrice,
// :231 openVehicleChooser, :234 openSummary, :254 openTripSettings), and the trip gets its Trip Settings button (DESIGN 2.5 Header, 546) and its More menu (545).
// A call is a no-op without a costs store, so a live library draws none of it (the lead's ruling 1 of 21:40Z): `TripView.actions` is nil there.

@MainActor @Suite("Placement: the trip's controls are wired to the navigator (hand-in 2 b)", .serialized) struct PlacementWiringTests {
    private let us = TimelineLines.us

    private func canyon() async throws -> (f: PanelFixture, id: UUID, actions: TripActions) {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let actions = try #require(TripView.actions(models: f.models, tripID: id), "a trip in a container with a costs store has its actions")
        return (f, id, actions)
    }

    // MARK: The navigator's moves

    @Test func chooseVehicleOpensTheTripsVehicleChooser() async throws {
        let (f, id, actions) = try await canyon()
        actions.chooseVehicle()
        #expect(f.navigator.path.last == .tripVehicle(id) && f.navigator.top == .tripVehicle(id), "\(f.navigator.path)")
    }

    @Test func theSummaryRowAndTheDaysPairOpenTheTripsSummary() async throws {
        let (f, id, actions) = try await canyon()
        actions.openSummary()
        #expect(f.navigator.path.last == .tripSummary(id), "\(f.navigator.path)")
    }

    @Test func tripSettingsOpensItsSheet() async throws {
        let (f, id, actions) = try await canyon()
        #expect(f.navigator.panelSheet == nil)
        actions.openTripSettings()
        #expect(f.navigator.panelSheet == .tripSettings(tripID: id))
    }

    @Test func addPriceIsOneRequestAnsweredByTheTripScreensOwnSequenceOnce() async throws {
        let (f, id, actions) = try await canyon()
        final class Log { var lines: [String] = [] }
        let log = Log()
        let sequence = AddPriceSequence(scrollTo: { log.lines.append("scroll \($0)") }, focus: { log.lines.append("focus") })
        let before = f.navigator.addPriceRequest
        actions.addPrice()
        #expect(f.navigator.addPriceRequest == before + 1 && f.navigator.addPriceTrip == id, "one tap, one request")
        #expect(log.lines.isEmpty, "the button itself starts nothing: the request is the one path")
        // What the screen does when the request changes (`.onChange(of: addPriceRequest)`): the sequence for this trip, once.
        TripView.answerAddPriceRequest(for: id, navigator: f.navigator, sequence: sequence)
        await sequence.settle()
        #expect(log.lines == ["scroll \(TripView.costsBarID)", "focus"], "\(log.lines)")
        // A request for another trip is not this screen's.
        f.navigator.addPrice(trip: UUID())
        TripView.answerAddPriceRequest(for: id, navigator: f.navigator, sequence: sequence)
        await sequence.settle()
        #expect(log.lines.count == 2, "another trip's request starts nothing here: \(log.lines)")
    }

    @Test func nothingIsWiredWithNoCostsStore() async throws {
        let f = try PanelFixture()
        let id = try #require(f.canyonCountry).id
        f.navigator.hasCostsStore = false
        #expect(TripView.actions(models: f.models, tripID: id) == nil, "a live container: no actions, so nothing to tap")
        let actions = TripActions(tripID: id, navigator: f.navigator)
        actions.chooseVehicle(); actions.openSummary(); actions.openTripSettings()
        #expect(f.navigator.path.isEmpty && f.navigator.panelSheet == nil, "the hosts' calls refuse without a store: \(f.navigator.path)")
    }

    // MARK: More ▸ Trip Settings…

    @Test func moreHoldsExactlyTheFourItemsWhereTripSettingsOpens() {
        let items = PanelTripMenuItems.items(hasTripSettings: true, locale: us)
        #expect(items.map(\.title) == ["Trip Settings…", "Duplicate", "Move to Folder", "Delete"], "\(items.map(\.title))")
        #expect(items.map(\.kind) == [.tripSettings, .duplicate, .moveToFolder, .delete] && items.last?.isDestructive == true)
        #expect(items.first?.symbol == "slider.horizontal.3")
    }

    @Test func whereTripSettingsCannotOpenMoreHoldsTheThreeThatWork() {
        // Trip Settings absorbs Rename, Change Dates and Set Start Place; with no costs store nothing answers them, so they are not offered (G-A item 5: no dead item).
        let items = PanelTripMenuItems.items(hasTripSettings: false, locale: us)
        #expect(items.map(\.title) == ["Duplicate", "Move to Folder", "Delete"], "\(items.map(\.title))")
        #expect(items.allSatisfy { $0.kind != .tripSettings })
    }

    // The two places that draw the menu (PanelRoot's bar and the iPhone page's toolbar) ask this for their closure.
    @Test func theMenusOpenerRunsOpenTripSettingsForTheOpenTripOnly() async throws {
        let (f, id, _) = try await canyon()
        let opener = try #require(PanelTripMenuItems.opener(models: f.models, trip: id), "a trip in a container with a costs store")
        opener()
        #expect(f.navigator.panelSheet == .tripSettings(tripID: id))
        #expect(PanelScreen.trip(id).openTrip == id && PanelScreen.home.openTrip == nil && PanelScreen.stop(trip: id, stop: UUID()).openTrip == nil, "only a trip's page has the menu")
        #expect(PanelTripMenuItems.opener(models: f.models, trip: PanelScreen.home.openTrip) == nil)
        f.navigator.hasCostsStore = false
        #expect(PanelTripMenuItems.opener(models: f.models, trip: id) == nil, "no store: nil, so the menu keeps today's items")
    }
}
