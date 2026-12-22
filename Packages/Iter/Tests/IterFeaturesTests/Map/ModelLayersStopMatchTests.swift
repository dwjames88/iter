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

    // MARK: The sample: "viewpoints near Canyonlands" over Canyon Country

    @Test func theSampleSearchOverTheSampleTripDrawsDeadHorsePointAndMesaArchOnlyAsTheirStops() async throws {
        let canyon = try #require(library.trips.first { $0.name == "Canyon Country" })
        let build = container.makeBuildModel(tripID: canyon.id)
        build.open()
        #expect(await wait { !build.rows.isEmpty && !build.isLoadingDrives && !build.mapContent.waypoints.isEmpty })
        find.text = "viewpoints near Canyonlands"
        find.submit()
        #expect(await wait { find.phase == .finished && find.rows.count == 2 && find.rows.allSatisfy { $0.score?.value != nil } })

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
