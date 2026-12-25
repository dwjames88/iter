import Foundation
import SwiftUI
import Testing
import IterConditions
import IterModel
import IterSources
@testable import IterFeatures
@testable import IterScreens

/// Montana as the app holds it: a trip in the fixture's library, opened through a `BuildModel` that routes with the sample's own drives. What
/// the reference and measurement tests of the trip screen draw (`TripTimelineReferenceTests`, `TripScreenLayoutTests`).
@MainActor enum TimelineLive {
    /// Answers the fixture's five drives by their end points, so the timeline reads Montana's own figures.
    struct MontanaRouter: RoutingProvider {
        var descriptor: SourceDescriptor { SampleRouting().descriptor }
        let known: [String: (meters: Double, seconds: TimeInterval)]

        private func key(_ a: Coordinate, _ b: Coordinate) -> String { "\(a.latitude),\(a.longitude)>\(b.latitude),\(b.longitude)" }

        func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
            let drive = known[key(from, to)]
            let meters = drive?.meters ?? from.distance(to: to) * 1.3
            return Route(path: [from, to], seconds: drive?.seconds ?? meters / 25, meters: meters, departing: departing, isTrafficAware: false)
        }

        func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA {
            let r = try await route(from: from, to: to, departing: departing)
            return ETA(seconds: r.seconds, arrival: departing.addingTimeInterval(r.seconds), departing: departing)
        }
    }

    /// Montana in the fixture's library (Kootenai Falls skipped in the container\'s costs store, so the trip has its 8:00 AM start), opened as the shells open a trip,
    /// on `day` (0-based; the second by default).
    static func montana(_ f: PanelFixture, day: Int = 1) async -> (id: UUID, model: BuildModel)? {
        let library = f.container.library
        let m = TimelineMontana(["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Kootenai Falls", "Sandpoint", "Spokane"])
        let start = library.places.createUserSpot(name: m.start.name, coordinate: m.start.coordinate, timeZoneIdentifier: "America/Denver").value()
        let record = library.trips.create(name: "Montana Loop", startDay: TimelineMontana.firstDay, dayCount: 2)
        library.trips.setStartPlace(record, to: start.id)
        var places: [String: Place] = [start.name: start]
        for d in TimelineMontana.definitions {
            let place = library.places.createUserSpot(name: d.name, coordinate: Coordinate(latitude: d.latitude, longitude: d.longitude), timeZoneIdentifier: d.zone.identifier).value()
            places[d.name] = place
            let stop = library.trips.addStop(place, to: record, day: d.day, session: .goldenMorning)
            library.trips.setKind(stop, to: d.kind)
            library.trips.setDwell(stop, minutes: d.dwell)
        }
        var known: [String: (meters: Double, seconds: TimeInterval)] = [:]
        for (ends, drive) in TimelineMontana.fixtureDrives {
            let names = ends.split(separator: ">").map(String.init)
            if let a = places[names[0]], let b = places[names[1]] {
                known["\(a.coordinate.latitude),\(a.coordinate.longitude)>\(b.coordinate.latitude),\(b.coordinate.longitude)"] = drive
            }
        }
        let model = BuildModel(tripID: record.id, library: library, conditions: StoreConditions(f.container.conditions), packs: f.container.conditionsService,
                               routing: MontanaRouter(known: known), now: f.container.now, legStore: nil, isSampleData: true)
        // The window attaches the container's one costs store when it hands the model out (`PanelModels.buildModel`), so the skip is written in that store.
        guard let store = f.container.costsStore,
              let kootenai = library.trips.value(id: record.id)?.stops.first(where: { $0.place.name == "Kootenai Falls" })?.id else { return nil }
        f.models.builds[record.id] = model
        _ = f.models.buildModel(for: record.id)
        var fields = store.stopCosts(kootenai)
        fields.isSkipped = true
        store.setStopCosts(fields, for: kootenai, actionName: "Skip Stop", undoManager: nil)
        model.selectDay(day)
        model.open()
        // Every drive answered: a counted budget of turns of the main actor, not a clock.
        var turns = 0
        while (model.rows.isEmpty || model.isLoadingDrives) && turns < 200_000 { await Task.yield(); turns += 1 }
        return model.isLoadingDrives ? nil : (record.id, model)
    }

    /// Montana through the app's own seed (`-IterSeedTrip montana`): a sample, in-memory container with the trip, the Camry as the default vehicle, the lodge's night and
    /// Kootenai Falls' Skip, and the sample router answering its five drives; opened on `day` (0-based) with every drive answered, in a window's own models.
    static func montanaSeeded(day: Int = 1) async throws -> (models: PanelModels, id: UUID, build: BuildModel, costs: TripCostsModel) {
        let container = try AppContainer.live(
            options: LaunchOptions(arguments: ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "montana", "-IterLocation", "47.50024,-111.30081",
                                               "-IterNow", "2027-06-12T07:30:00-06:00"]),
            bundleID: "com.dwjames.iter.render", environment: [:])
        guard case .seeded(let id, let withCosts) = MontanaSample.seedIfRequested(container), withCosts else {
            Issue.record("the Montana seed did not write the trip and its costs")
            throw CancellationError()
        }
        let models = PanelModels(container: container, navigator: AppNavigator(), deviceZone: PanelFixture.denver)
        let build = models.buildModel(for: id)
        build.selectDay(day)
        build.open()
        var turns = 0
        while (build.rows.isEmpty || build.isLoadingDrives) && turns < 400_000 { await Task.yield(); turns += 1 }
        #expect(!build.rows.isEmpty && !build.isLoadingDrives, "the five drives are answered")
        let costs = try #require(models.costsModel(for: id))
        return (models, id, build, costs)
    }
}
