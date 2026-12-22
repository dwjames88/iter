import Foundation
import SwiftUI
import Testing
import IterConditions
import IterModel
import IterSources
@testable import IterFeatures
@testable import IterScreens

/// A road day drawn by the real trip screen: Montana's Sunday (SAMPLE-DATA section 6, frame 15's timeline) through `BuildModel` and `TripView`, with
/// the fixture's drives answered by a router of its own and Kootenai Falls skipped in a costs store. What it shows: Day start under the first Leave,
/// "about" times with no Park row before a stop timed forward, a numbered plate on the fuel stop and the waypoint, the skipped stop in its place
/// after the bridging leg's Leave row, and the drive on from Sandpoint with no Leave row between. The reference is `k5-trip-roadday`.
/// The trip-costs views (the fuel lines under a drive, the Costs bar, the Day pane) are not on this screen yet: nothing here draws them.
@MainActor @Suite("Timeline: the road day drawn", .serialized) struct TripTimelineReferenceTests {
    /// Answers the fixture's five drives by their end points, so the timeline reads Montana's own figures.
    private struct MontanaRouter: RoutingProvider {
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

    private func root(_ f: PanelFixture) -> some View {
        PanelRoot(models: f.models, presentation: PanelSize.presentation, showsBars: true, closesTrip: false)
    }

    /// Montana in the fixture's library, opened as the shells open a trip, on its second day.
    private func montana(_ f: PanelFixture) async -> (id: UUID, model: BuildModel)? {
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
        let store = InMemoryCostsStore(now: { PanelFixture.clock })
        guard let kootenai = library.trips.value(id: record.id)?.stops.first(where: { $0.place.name == "Kootenai Falls" })?.id else { return nil }
        var fields = store.stopCosts(kootenai)
        fields.isSkipped = true
        store.setStopCosts(fields, for: kootenai, actionName: "Skip Stop", undoManager: nil)
        model.attachCosts(store: store)
        model.selectDay(1)
        f.models.builds[record.id] = model
        model.open()
        // Every drive answered: a counted budget of turns of the main actor, not a clock.
        var turns = 0
        while (model.rows.isEmpty || model.isLoadingDrives) && turns < 200_000 { await Task.yield(); turns += 1 }
        return model.isLoadingDrives ? nil : (record.id, model)
    }

    @Test func k5TripRoadDay() async throws {
        let f = try PanelFixture()
        let opened = try #require(await montana(f))
        // The screen is what the mapping says it is: the day's rows, then the picture.
        let day = TimelineLines.lines(TripTimeline.items(day: 1, rows: opened.model.rows, locale: TimelineLines.us, unit: opened.model.header?.distanceUnit ?? .miles))
        #expect(day == [
            "8:00 AM Leave Lodge at Whitefish Lake · Day start",
            "1 h 37 min · 89.6 mi · Sample",
            "about 9:37 AM · 3 Libby",
            "9:52 AM Leave Libby · No fixed arrival",
            "Kootenai Falls · Skipped",
            "2 h 1 min · 105.3 mi · Sample",
            "about 10:53 AM · 4 Sandpoint",
            "1 h 25 min · 72.9 mi · Sample",
            "about 12:18 PM · 5 Spokane",
        ], "\(day)")
        f.navigator.apply(.trip, detent: .large, tripID: opened.id)
        try await PanelSnapshot.assertMatches(root(f), name: "k5-trip-roadday", size: CGSize(width: PanelSize.widths[0], height: 1500))
    }
}
