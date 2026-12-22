import CoreGraphics
import Foundation
import IterModel
import MapKit
import Testing
@testable import IterFeatures
@testable import IterMap

/// REVIEW-5 R5-S5 end to end, from the app's own models to the pins the map draws: the sample search over the sample trip returns
/// "Dead Horse Point", which is stop 4 of the open trip under another id, and the result's plate was drawn on the stop's circle.
@MainActor
@Suite(.serialized) struct SearchOverTripHostTests {
    static let sample = ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                         "-IterNow", "2026-12-07T18:20:00-07:00"]
    static let fast = FindConfiguration(slowAfter: .seconds(6), tick: .seconds(3600), driveTimeCount: 10, driveTimeConcurrency: 2, lookupTimeout: .seconds(2))

    /// Waits for `condition` by turns of the main actor and not by a deadline on the clock (BUILD-PLAN rule 16): on a loaded machine a
    /// 60 s deadline ran out (REVIEW: a resize test and the clusterer's timing tests failed in the same run). A turn is 5 ms of sleep, so
    /// the cap is a hang detector of well over an hour, not a pace.
    func wait(_ condition: @MainActor () -> Bool) async -> Bool {
        var turns = 0
        while !condition(), turns < 1_000_000 {
            turns += 1
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    @Test func theSampleSearchOverTheSampleTripDrawsDeadHorsePointOnlyAsStopFour() async throws {
        let container = try AppContainer.live(options: LaunchOptions(arguments: Self.sample), bundleID: "com.dwjames.iter.render", environment: [:])
        let library = container.makeLibraryModel(timeZone: TimeZone(identifier: "America/Denver")!)
        let find = container.makeFindModel(configuration: Self.fast)
        let canyon = try #require(library.trips.first { $0.name == "Canyon Country" })
        let build = container.makeBuildModel(tripID: canyon.id)
        build.open()
        #expect(await wait { !build.rows.isEmpty && !build.isLoadingDrives && !build.mapContent.waypoints.isEmpty })
        find.text = "viewpoints near Canyonlands"
        find.submit()
        #expect(await wait { find.phase == .finished && find.rows.count == 2 && find.rows.allSatisfy { $0.score?.value != nil } })

        let layers = ModelLayers.layers(find: find, library: library, trip: build, symbol: { $0.rawValue }, time: { start, zone in
            start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US"), timeZone: zone))
        })
        let stop = try #require(layers.trip?.stops.first { $0.name == "Dead Horse Point" })
        #expect(layers.results.contains { $0.name == "Dead Horse Point" }, "setup: the search returned it")

        // What the map draws: no result pin for it, and the one stop pin at its coordinate.
        let specs = AnnotationFlattener(layers: layers, selection: nil, visibleRegion: nil).specs()
        let resultNames = Set(layers.results.filter { $0.name == "Dead Horse Point" }.map { "result:\($0.placeID.uuidString)" })
        #expect(specs.filter { resultNames.contains($0.id) }.isEmpty, "Dead Horse Point is not drawn as a result")
        #expect(specs.filter { $0.id == "stop:\(stop.stopID.uuidString)" }.count == 1, "it is drawn as the stop")
        #expect(specs.filter { $0.coordinate == stop.coordinate && $0.id.hasPrefix("result:") }.isEmpty, "and nothing is a result on the stop's own coordinate")

        // And on a real map, whatever the camera: no result plate is anywhere on the stop's circle.
        let h = CameraFramingHostTests.Host(size: CGSize(width: 1280, height: 820), insets: MapInsetsPolicy.mac(.init(toolbarHeight: 52, sidebarWidth: 280, cardWidth: 0, inspectorWidth: 440)))
        defer { h.close() }
        h.session.layers = layers
        h.session.tripOpened()
        h.session.searchSubmitted()
        h.run()
        let drawn = h.controller.drawnFrames(requiredOnly: false)
        let stopFrames = drawn.filter { $0.id == "stop:\(stop.stopID.uuidString)" }.map(\.frame)
        let resultFrames = drawn.filter { h.isResult($0.id) }.map(\.frame)
        print("camera-search: stop 4 \(stopFrames), results \(resultFrames), annotations \(drawn.map(\.id))")
        for r in resultFrames { for s in stopFrames { #expect(!r.intersects(s), "a result plate \(r) is on stop 4's picture \(s)") } }
    }
}
