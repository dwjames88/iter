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

    /// A test's budget of turns of the main actor, shared by all its waits. It is a hang detector and not a pace (BUILD-PLAN rule 16: no
    /// wall clock): a wait of 60 s failed at load 23, and one without an end held a builder slot for as long as it was left. A turn is a
    /// 5 ms `Task.sleep`, which measures 7.6 ms here (1,000 turns took 7.6 s, twice, at a load of 8 and 7; a 10 ms sleep measured 13.3 ms
    /// at a higher one). 25,000 turns is 25,000 x 7.6 ms = 190 s, about 3.2 minutes, and the budget is still spent before the test's
    /// `.timeLimit(.minutes(5))` unless a turn takes more than 12 ms, 1.6 times what was measured. So a thing that never arrives
    /// fails at the test's own `#require` with its own message (turns, seconds, ms a turn) and not as "Time limit was exceeded".
    /// `ITER_TEST_WAIT_TURNS` replaces the budget (a mutation run that wants to see the failure in seconds); nothing in Sources reads it.
    @MainActor final class TurnBudget {
        static let defaultTurns = 25_000
        private(set) var left = ProcessInfo.processInfo.environment["ITER_TEST_WAIT_TURNS"].flatMap { Int($0) } ?? defaultTurns
        private(set) var spent = 0
        private var started: ContinuousClock.Instant?
        private var ended: ContinuousClock.Instant?

        /// Waits for `condition`; false when the budget ran out first.
        func wait(_ condition: @MainActor () -> Bool) async -> Bool {
            started = started ?? .now
            while !condition(), left > 0 {
                left -= 1
                spent += 1
                try? await Task.sleep(for: .milliseconds(5))
            }
            let done = condition()
            if !done { ended = .now }
            return done
        }

        /// What a failed wait says: the turns spent and what they measured (for the message only: nothing waits on it).
        var report: String {
            guard let started, let ended else { return "the wait is still within its budget" }
            let seconds = Double((ended - started).components.seconds) + Double((ended - started).components.attoseconds) / 1e18
            return "gave up after \(spent) turns, \(String(format: "%.1f", seconds)) s (\(String(format: "%.2f", seconds * 1000 / Double(max(spent, 1)))) ms a turn)"
        }
    }
    let turns = TurnBudget()

    @Test(.timeLimit(.minutes(5))) func theSampleSearchOverTheSampleTripDrawsDeadHorsePointOnlyAsStopFour() async throws {
        let container = try AppContainer.live(options: LaunchOptions(arguments: Self.sample), bundleID: "com.dwjames.iter.render", environment: [:])
        let library = container.makeLibraryModel(timeZone: TimeZone(identifier: "America/Denver")!)
        let find = container.makeFindModel(configuration: Self.fast)
        let canyon = try #require(library.trips.first { $0.name == "Canyon Country" })
        let build = container.makeBuildModel(tripID: canyon.id)
        build.open()
        try #require(await turns.wait { !build.rows.isEmpty && !build.isLoadingDrives && !build.mapContent.waypoints.isEmpty },
                     "the sample trip never finished loading its rows and drives: \(turns.report)")
        find.text = "viewpoints near Canyonlands"
        find.submit()
        try #require(await turns.wait { find.phase == .finished && find.rows.count == 2 && find.rows.allSatisfy { $0.score?.value != nil } },
                     "the sample search never finished with two scored rows: \(turns.report)")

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
        h.session.searchSubmitted(search: 1)
        h.run()
        let drawn = h.controller.drawnFrames(requiredOnly: false)
        let stopFrames = drawn.filter { $0.id == "stop:\(stop.stopID.uuidString)" }.map(\.frame)
        let resultFrames = drawn.filter { h.isResult($0.id) }.map(\.frame)
        print("camera-search: stop 4 \(stopFrames), results \(resultFrames), annotations \(drawn.map(\.id))")
        for r in resultFrames { for s in stopFrames { #expect(!r.intersects(s), "a result plate \(r) is on stop 4's picture \(s)") } }
    }
}
