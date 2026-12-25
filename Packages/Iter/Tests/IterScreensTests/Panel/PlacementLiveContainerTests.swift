import Foundation
import SwiftUI
import Testing
import IterConditions
import IterModel
import IterSources
import IterUI
@testable import IterFeatures
@testable import IterScreens

// BUILD-PLAN:334: "no screen reachable in a live container is backed by `InMemoryCostsStore`". A live container has no costs store, so the trip draws nothing that
// shows or needs a cost (the lead's ruling 1 of 21:40Z): no bar, no fuel lines, no Days tap; the header keeps Stops; the Day pane still replaces the title
// and draws its schedule half alone (the owner's "a pane with each day info including mileage and timing"), with no cost pair standing as a dash.
// The container is a real live composition (live data adapters, an in-memory library, the sample trip seeded). Its trip's build model is made here with the
// sample's router and conditions, so nothing in these tests reaches a network.

@MainActor @Suite("Placement: a live container draws no cost figure or control", .serialized) struct PlacementLiveContainerTests {
    private let us = TimelineLines.us

    private func live() async throws -> (models: PanelModels, id: UUID, build: BuildModel) {
        let container = try AppContainer.live(options: LaunchOptions(arguments: ["-IterInMemoryStore", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                                                                                   "-IterNow", "2026-12-07T18:20:00-07:00"]),
                                              bundleID: "com.dwjames.iter.render", environment: [:]).replacingCostsStore(with: nil)
        try #require(container.costsStore == nil, "a live container has no costs store: stop here if it has one")
        let sample = try PanelFixture()
        let models = PanelModels(container: container, navigator: AppNavigator(), deviceZone: PanelFixture.denver)
        let trip = try #require(models.library.trips.first { $0.name == "Canyon Country" })
        let build = BuildModel(tripID: trip.id, library: container.library, conditions: StoreConditions(sample.container.conditions), packs: sample.container.conditionsService,
                               routing: SampleRouting(), now: container.now, legStore: nil, isSampleData: false)
        models.builds[trip.id] = build
        build.selectDay(2)
        build.open()
        var turns = 0
        while (build.rows.isEmpty || build.isLoadingDrives) && turns < 400_000 { await Task.yield(); turns += 1 }
        #expect(!build.rows.isEmpty && !build.isLoadingDrives, "the trip is planned")
        return (models, trip.id, build)
    }

    @Test func noCostModelIsMadeAndNothingCostRelatedIsDrawn() async throws {
        let (models, id, _) = try await live()
        #expect(models.costsModel(for: id) == nil && models.showsCosts(for: id) == nil)
        let p = try await TripScreenFrames.probe(models: models, id, width: 402)
        #expect(p.frame("header.pair.Dates.value") != nil, "the trip is drawn: \(p.frames.keys.sorted())")
        // The bar (and the price field and gas line in it), a drive's fuel lines and Add Price: none.
        #expect(p.frame("trip.costsBar") == nil && p.frame("costs.yourPrice") == nil && p.frame("costs.gasLine") == nil)
        #expect(p.frame("drive.lines") == nil && p.frame("drive.fuelLine") == nil && p.names(withPrefix: "drive.").filter { $0.hasSuffix(".fuel") }.isEmpty)
    }

    @Test func theHeaderKeepsStopsAndHasNoDaysPair() async throws {
        let (models, id, _) = try await live()
        let p = try await TripScreenFrames.probe(models: models, id, width: 402)
        #expect(p.frame("header.pair.Stops.value") != nil && p.frame("header.pair.Days.value") == nil, "\(p.frames.keys.sorted())")
    }

    @Test func theDayPaneDrawsItsScheduleHalfAloneWithNoCostPairAndNoDash() async throws {
        let (models, id, build) = try await live()
        let pane = try #require(TripView.dayPane(day: 2, build: build, costs: nil, deviceZone: PanelFixture.denver, today: models.library.today, locale: us))
        let v = pane.values(locale: us)
        #expect(v.title.hasPrefix("Day 3 · Thu") && v.route == "Lodging in Moab → Delicate Arch", "\(v.title), \(String(describing: v.route))")
        #expect(v.facts.map(\.label) == ["Leave", "Arrive", "Driving", "Distance", "Stops"], "the schedule's pairs only: \(v.facts.map(\.label))")
        func text(_ label: String) -> String? { v.facts.first { $0.label == label }.map { TimelineLines.plain($0.value) } }
        #expect(text("Leave") == "6:08 AM" && text("Driving") == "1 h 35 min" && text("Distance") == "68.8 mi", "\(v.facts)")
        #expect(v.gasLine == nil && !v.flags.contains { $0.title == "No place to stay" }, "no cost flag either: \(v.flags.map(\.title))")
        let p = try await TripScreenFrames.probe(models: models, id, width: 402)
        #expect(p.frame("trip.dayPane") != nil && p.frame("day.pair.Leave.value") != nil && p.frame("day.pair.Stops.value") != nil, "\(p.frames.keys.sorted())")
        #expect(["Fuel", "Lodging", "Day total"].allSatisfy { p.frame("day.pair.\($0).value") == nil }, "no cost pair, and no dash for one")
    }

    @Test func noActionsAndTodaysMoreMenuWithNoStore() async throws {
        let (models, id, _) = try await live()
        #expect(TripView.actions(models: models, tripID: id) == nil, "nothing to wire: the hosts' calls refuse without a store")
        #expect(PanelTripMenuItems.items(hasTripSettings: false, locale: us).map(\.title) == ["Duplicate", "Move to Folder", "Delete"], "Rename, Change Dates and Set Start Place wait for Trip Settings in a live library")
        let p = try await TripScreenFrames.probe(models: models, id, width: 402)
        #expect(p.frame("header.tripSettings") == nil, "no Trip Settings button")
    }

    @Test func aStopsCardDrawsNeitherThisStopNorStayWithNoStore() async throws {
        let (models, id, build) = try await live()
        let stop = try #require(build.stops.first { $0.kind == .lodging })
        models.openStop(trip: id, stop: stop.id)
        let p = try await CostsSnapshot.frames(PlaceCardView(models: models, detent: .large, stop: PlaceCardStop(trip: id, stop: stop.id)).environment(\.locale, us), width: 402, height: 4_000)
        #expect(p.frame("card.actions") != nil, "the card itself is drawn")
        #expect(p.frame("card.thisStop") == nil && p.frame("card.stay") == nil && p.frame("road.kind") == nil && p.frame("stay.total") == nil, "\(p.frames.keys.sorted())")
    }

    /// Editing a stop's times is the library's, so it needs no costs store: the Timing module is on the card of a stop of a live library (G-A item 3).
    @Test func aStopsCardDrawsTheTimingModuleWithNoStore() async throws {
        let (models, id, build) = try await live()
        let stop = try #require(build.stops.first { $0.kind == .lodging })
        models.openStop(trip: id, stop: stop.id)
        let p = try await CostsSnapshot.frames(PlaceCardView(models: models, detent: .large, stop: PlaceCardStop(trip: id, stop: stop.id)).environment(\.locale, us), width: 402, height: 4_000)
        #expect(p.frame("card.timing") != nil && p.frame("timing.fixedArrival") != nil && p.frame("timing.timeAtStop") != nil, "\(p.frames.keys.sorted())")
        #expect(p.frame("card.thisStop") == nil && p.frame("card.stay") == nil, "and still nothing of the costs")
    }
}
