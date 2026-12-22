import Foundation
import Testing
import IterModel
@testable import IterFeatures

/// A result that is the same place as a stop of the open trip draws only as the stop (DESIGN.md 3.2, R10-8; REVIEW-5 R5-S5: the result
/// "Dead Horse Point" drew on top of stop 4). The flattener drops a result whose place is a stop's; this is about which place a result
/// carries when the stop is not saved and the result has the catalogue's id.
@MainActor
@Suite("Results that are stops of the open trip") struct ModelLayersStopMatchTests {
    static let sample = ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                         "-IterNow", "2026-12-07T18:20:00-07:00"]
    static let fast = FindConfiguration(slowAfter: .seconds(6), tick: .seconds(3600), driveTimeCount: 10, driveTimeConcurrency: 2, lookupTimeout: .seconds(2))

    let container: AppContainer
    let library: LibraryModel
    let find: FindModel

    init() throws {
        container = try AppContainer.live(options: LaunchOptions(arguments: Self.sample), bundleID: "com.dwjames.iter.render", environment: [:])
        library = container.makeLibraryModel(timeZone: TimeZone(identifier: "America/Denver")!)
        find = container.makeFindModel(configuration: Self.fast)
    }

    func mapLayers(trip: BuildModel?) -> MapLayers {
        ModelLayers.layers(find: find, library: library, trip: trip, symbol: { $0.rawValue }, time: { start, zone in
            start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US"), timeZone: zone))
        })
    }

    /// A test's budget of turns of the main actor, shared by all its waits. It is a hang detector and not a pace (BUILD-PLAN rule 16: no
    /// wall clock): a wait of 60 s failed at load 23, and one without an end held a builder slot for as long as it was left. A turn is a
    /// 5 ms `Task.sleep`, which measures 7.6 ms here (1,000 turns took 7.6 s, twice, at a load of 8 and 7; a 10 ms sleep measured 13.3 ms
    /// at a higher one). 25,000 turns is 25,000 x 7.6 ms = 190 s, about 3.2 minutes, and the budget is still spent before the test's
    /// `.timeLimit(.minutes(5))` unless a turn takes more than 12 ms, 1.6 times what was measured. So a thing that never arrives
    /// fails at the test's own `#require` with its own message (turns, seconds, ms a turn) and not as "Time limit was exceeded".
    /// `ITER_TEST_WAIT_TURNS` replaces the budget (a mutation run that wants to see the failure in seconds); nothing in Sources reads it.
    @MainActor final class StopMatchTurnBudget {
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
    let turns = StopMatchTurnBudget()

    // MARK: The sample: "viewpoints near Canyonlands" over Canyon Country

    @Test(.timeLimit(.minutes(5))) func theSampleSearchOverTheSampleTripDrawsDeadHorsePointAndMesaArchOnlyAsTheirStops() async throws {
        let canyon = try #require(library.trips.first { $0.name == "Canyon Country" })
        let build = container.makeBuildModel(tripID: canyon.id)
        build.open()
        try #require(await turns.wait { !build.rows.isEmpty && !build.isLoadingDrives && !build.mapContent.waypoints.isEmpty },
                     "the sample trip never finished loading its rows and drives: \(turns.report)")
        find.text = "viewpoints near Canyonlands"
        find.submit()
        try #require(await turns.wait { find.phase == .finished && find.rows.count == 2 && find.rows.allSatisfy { $0.score?.value != nil } },
                     "the sample search never finished with two scored rows: \(turns.report)")

        let layers = mapLayers(trip: build)
        let trip = try #require(layers.trip)
        let stopPlaces = Set(trip.stops.compactMap(\.placeID))
        let deadHorse = try #require(layers.results.first { $0.name == "Dead Horse Point" })
        let mesa = try #require(layers.results.first { $0.name == "Mesa Arch" })
        // The setup that makes it a defect: the result row's own place is not the stop's (the catalogue's id; the stop is not saved).
        let stop = try #require(trip.stops.first { $0.name == "Dead Horse Point" })
        let own = try #require(ModelLayers.results(find: find, time: { _, _ in "" }).first { $0.name == "Dead Horse Point" })
        #expect(own.placeID != stop.placeID, "setup: the result's own place is not the stop's, so the flattener would not drop it")
        // The rule: both results are stops' places, so the map draws neither as a result.
        #expect(stopPlaces.contains(deadHorse.placeID), "Dead Horse Point is a stop of the open trip, drawn once, as the stop")
        #expect(stopPlaces.contains(mesa.placeID), "and so is Mesa Arch")
        // What the result keeps: its rank, score and its own coordinate (so the results framing is what it was).
        #expect(deadHorse.rank == 2 && deadHorse.score == own.score && deadHorse.coordinate == own.coordinate)
        // With no trip open, the same search draws them as results under their own ids.
        let closed = mapLayers(trip: nil)
        #expect(closed.results.first { $0.name == "Dead Horse Point" }?.placeID == own.placeID)
    }
}

/// The rule on handmade pins: the same folded name AND within the radius saved places are matched with, the nearest stop, and only a
/// stop that has a place behind it.
@MainActor
@Suite("Which place a result carries when a trip is open") struct StopPlacesRuleTests {
    static let canyon = Coordinate(latitude: 38.4708, longitude: -109.7405)

    func pin(_ name: String, at c: Coordinate, id: UUID = UUID(), rank: Int = 1) -> ResultPin {
        ResultPin(placeID: id, coordinate: c, name: name, rank: rank, score: 55, window: .goldenMorning, timeText: "7:23 AM")
    }

    func stop(_ name: String, at c: Coordinate, place: UUID? = UUID(), tripID: UUID = UUID()) -> StopPin {
        StopPin(tripID: tripID, stopID: UUID(), placeID: place, coordinate: c, name: name, number: 1, day: 0)
    }

    func trip(_ stops: [StopPin]) -> TripLayer { TripLayer(tripID: stops.first?.tripID ?? UUID(), activeDay: 0, stops: stops, legs: []) }

    @Test func aResultTakesThePlaceOfTheStopThatHasItsNameAndItsPlace() {
        let s = stop("Dead Horse Point", at: Self.canyon)
        let r = pin("Dead Horse Point", at: PathGeometry.destination(from: Self.canyon, bearing: 90, meters: 120))
        let out = ModelLayers.stopPlaces(in: [r], of: trip([s]))
        #expect(out.map(\.placeID) == [s.placeID!])
        // Nothing else changes: the rank, the score, the name and the result's own coordinate (the results framing is what it was).
        var expected = r
        expected.placeID = s.placeID!
        #expect(out == [expected])
    }

    @Test func theRadiusIsTheOneSavedPlacesAreMatchedWithAndTheNameIsFolded() {
        #expect(FindModel.samePlaceRadiusMeters == 1_500)
        let s = stop("Dead Horse Point State Park", at: Self.canyon)
        let near = pin("DEAD HORSE POINT STATE PARK (overlook)", at: PathGeometry.destination(from: Self.canyon, bearing: 0, meters: 1_490))
        let far = pin("Dead Horse Point State Park", at: PathGeometry.destination(from: Self.canyon, bearing: 0, meters: 1_510))
        let out = ModelLayers.stopPlaces(in: [near, far], of: trip([s]))
        #expect(out[0].placeID == s.placeID, "1,490 m, and the name folded as a saved place's is (case, a bracketed note)")
        #expect(out[1].placeID == far.placeID, "1,510 m is another place of the same name")
        // The accents and the punctuation fold as well.
        let accented = pin("Déad Horse-Point", at: Self.canyon)
        let accentedStop = stop("Dead Horse Point", at: Self.canyon)
        #expect(ModelLayers.stopPlaces(in: [accented], of: trip([accentedStop])).first?.placeID == accentedStop.placeID, "accents and punctuation fold too")
    }

    @Test func anotherNameAtTheStopsPointIsAnotherPlace() {
        let s = stop("Dead Horse Point", at: Self.canyon)
        let other = pin("Mesa Arch", at: Self.canyon)
        #expect(ModelLayers.stopPlaces(in: [other], of: trip([s])) == [other])
        let empty = pin("   ", at: Self.canyon)
        #expect(ModelLayers.stopPlaces(in: [empty], of: trip([stop("   ", at: Self.canyon)])) == [empty], "a name that folds to nothing matches nothing")
    }

    @Test func theNearestStopOfTheSameNameWinsAndAStopWithNoPlaceMatchesNothing() {
        let near = stop("Lodging in Moab", at: Self.canyon), far = stop("Lodging in Moab", at: PathGeometry.destination(from: Self.canyon, bearing: 0, meters: 900))
        let r = pin("Lodging in Moab", at: PathGeometry.destination(from: Self.canyon, bearing: 0, meters: 700))
        #expect(ModelLayers.stopPlaces(in: [r], of: trip([near, far])).first?.placeID == far.placeID, "700 m from the first stop and 200 m from the second: the second")
        let r2 = pin("Lodging in Moab", at: PathGeometry.destination(from: Self.canyon, bearing: 0, meters: 100))
        #expect(ModelLayers.stopPlaces(in: [r2], of: trip([near, far])).first?.placeID == near.placeID)
        let unplaced = stop("Lodging in Moab", at: Self.canyon, place: nil)
        #expect(ModelLayers.stopPlaces(in: [r2], of: trip([unplaced])) == [r2])
    }

    @Test func aResultThatIsAlreadyTheStopsPlaceAndAnEmptyTripAreLeftAlone() {
        let s = stop("Mesa Arch", at: Self.canyon)
        let same = pin("Mesa Arch", at: Self.canyon, id: s.placeID!)
        #expect(ModelLayers.stopPlaces(in: [same], of: trip([s])) == [same])
        let r = pin("Mesa Arch", at: Self.canyon)
        #expect(ModelLayers.stopPlaces(in: [r], of: nil) == [r])
        #expect(ModelLayers.stopPlaces(in: [], of: trip([s])).isEmpty)
        #expect(ModelLayers.stopPlaces(in: [r], of: trip([])) == [r])
    }
}
