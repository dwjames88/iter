import Foundation
import Testing
import IterGoActivity
import IterModel
@testable import IterFeatures

/// The map's layers from the models, at the fixed clock of docs/redesign/wireframes/SAMPLE-DATA.md (Mon 7 Dec 2026, 6:20 PM in Moab).
@MainActor
@Suite("Map layers from the models") struct ModelLayersTests {
    static let sample = ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                         "-IterNow", "2026-12-07T18:20:00-07:00"]
    static let fast = FindConfiguration(slowAfter: .seconds(6), tick: .seconds(3600), driveTimeCount: 10, driveTimeConcurrency: 2, lookupTimeout: .seconds(2))

    let container: AppContainer
    let library: LibraryModel
    let find: FindModel

    init(arguments: [String] = ModelLayersTests.sample) throws {
        container = try AppContainer.live(options: LaunchOptions(arguments: arguments), bundleID: "com.dwjames.iter.render", environment: [:])
        library = container.makeLibraryModel(timeZone: TimeZone(identifier: "America/Denver")!)
        find = container.makeFindModel(configuration: Self.fast)
    }

    func layers(trip: BuildModel? = nil) -> MapLayers {
        ModelLayers.layers(find: find, library: library, trip: trip, symbol: { $0.rawValue }, time: { start, zone in
            start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US"), timeZone: zone))
        })
    }

    func wait(_ condition: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(60)
        while ContinuousClock.now < end, !condition() { try? await Task.sleep(for: .milliseconds(5)) }
        return condition()
    }

    @Test func anEmptyLibraryAnEmptyFindAndNoOpenTripDrawNothing() throws {
        let empty = try ModelLayersTests(arguments: ["-IterInMemoryStore", "YES", "-IterLocation", "38.5733,-109.5498", "-IterNow", "2026-12-07T18:20:00-07:00"])
        #expect(empty.layers() == .empty)
    }

    @Test func withNothingSearchedOrOpenOnlyTheSavedPlacesAndOwnSpotsDraw() {
        let layers = layers()
        #expect(layers.results.isEmpty && layers.trip == nil && layers.areaOutline.isEmpty)
        // SAMPLE-DATA 1: five saved places and three own spots, "Show All 8".
        #expect(layers.saved.count == 8)
        #expect(Set(layers.saved.filter(\.isOwnSpot).map(\.name)) == ["Lodging in Page", "Lodging in Moab", "Fuel in Hanksville"])
        #expect(layers.saved.first { $0.name == "Mesa Arch" }?.symbolName == PlaceCategory.desert.rawValue)
    }

    @Test func eachResultRowIsOnePinRankedAsTheListIsAndTheSavedPlaceItIsDrawsOnce() async {
        find.text = "viewpoints near Canyonlands"
        find.submit()
        #expect(await wait { find.phase == .finished && find.rows.count == 2 && find.rows.allSatisfy { $0.score?.value != nil } })
        let layers = layers()
        // SAMPLE-DATA 2: Mesa Arch (sunrise, 58) and Dead Horse Point (55).
        #expect(layers.results.map(\.name) == find.rows.map(\.name) && layers.results.map(\.rank) == [1, 2])
        #expect(layers.results.map(\.score) == find.rows.map { $0.score?.value })
        #expect(layers.results.allSatisfy { $0.window == .goldenMorning && $0.timeText != nil })
        #expect(layers.results.first { $0.name == "Mesa Arch" }?.isSaved == true)
        // Mesa Arch is a saved place and a result: one pin, the result's, under the id its card opens.
        let mesa = library.savedPlaces.first { $0.name == "Mesa Arch" }
        #expect(layers.results.first { $0.name == "Mesa Arch" }?.placeID == mesa?.id)
        #expect(layers.saved.count == 7 && !layers.saved.contains { $0.name == "Mesa Arch" })
    }

    @Test func clearingTheSearchTakesTheResultPinsAway() async {
        find.text = "viewpoints near Canyonlands"
        find.submit()
        #expect(await wait { find.phase == .finished && !find.rows.isEmpty })
        find.clear()
        let layers = layers()
        #expect(layers.results.isEmpty && layers.saved.count == 8)
    }

    @Test func theOpenTripIsItsStopsNumberedAcrossTheTripAndItsLegs() async throws {
        let canyon = try #require(library.trips.first { $0.name == "Canyon Country" })
        let build = container.makeBuildModel(tripID: canyon.id)
        build.open()
        #expect(await wait { !build.rows.isEmpty && !build.isLoadingDrives && !build.mapContent.waypoints.isEmpty })
        let layers = layers(trip: build)
        let trip = try #require(layers.trip)
        // SAMPLE-DATA 1: nine stops (six light, two lodging, one fuel stop), four days; Thursday's are Mesa Arch (6) and Delicate Arch (7).
        #expect(trip.tripID == canyon.id && trip.stops.count == 9 && trip.stops.map(\.number) == Array(1...9))
        #expect(trip.stops.filter { $0.role == .lodging }.count == 2 && Set(trip.stops.map(\.day)) == [0, 1, 2, 3])
        let thursday = trip.stops.filter { $0.day == 2 }
        #expect(thursday.map(\.name).contains("Mesa Arch") && thursday.first { $0.name == "Mesa Arch" }?.number == 6)
        #expect(thursday.first { $0.name == "Delicate Arch" }?.number == 7)
        #expect(trip.stops.allSatisfy { $0.placeID != nil } && trip.activeDay == build.selectedDay)
        // Every leg is a stored road path or an estimate, and names its duration.
        #expect(!trip.legs.isEmpty && trip.legs.allSatisfy { $0.path.count >= 2 && !$0.durationText.isEmpty })
        // A saved place that is a stop of the open trip is drawn as the stop only.
        let stopPlaces = Set(trip.stops.compactMap(\.placeID))
        #expect(layers.saved.allSatisfy { !stopPlaces.contains($0.placeID) })
    }

    // MARK: Go (wireframes 07 and 08)

    func snapshot(_ sample: GoSample) -> GoSnapshot { sample.snapshot(now: sample.renderNow) }

    @Test func goDrawsYouTheLegToTheNextStopAndThatStopAlone() throws {
        let leaveSoon = snapshot(.leaveSoon)   // 4:17 PM Sat, Mesa Arch is next, you are in Moab
        let next = try #require(leaveSoon.next), here = try #require(leaveSoon.here)
        #expect(next.name == "Mesa Arch")
        let layers = try #require(ModelLayers.go(leaveSoon))
        let go = try #require(layers.go)
        #expect(go.you == here && go.nextStop == next.coordinate)
        #expect(go.remainingPath == [here, next.coordinate] && go.drivenPath.isEmpty, "the whole leg is still ahead of you")
        let trip = try #require(layers.trip)
        #expect(trip.tripID == leaveSoon.tripID && trip.activeDay == next.dayIndex)
        let stop = try #require(trip.stops.first)
        #expect(trip.stops.count == 1 && stop.stopID == next.id && stop.name == "Mesa Arch" && stop.number == next.number && stop.role == .stop)
        #expect(layers.results.isEmpty && layers.saved.isEmpty, "nothing else competes with Go on the map")
    }

    @Test func aLodgingIsDrawnAsALodging() throws {
        var lodging = snapshot(.betweenOvernight)
        lodging.next = lodging.next.map { var stop = $0; stop.kind = .lodging; return stop }
        #expect(ModelLayers.go(lodging)?.trip?.stops.first?.role == .lodging)
    }

    @Test func withNoPositionTheNextStopStandsAlone() throws {
        var lost = snapshot(.leaveSoon)
        lost.here = nil
        let go = try #require(ModelLayers.go(lost)?.go)
        #expect(go.you == nil && go.remainingPath.isEmpty && go.nextStop == lost.next?.coordinate)
    }

    @Test func idleAndFinishedRunsDrawNothingOfGo() {
        #expect(ModelLayers.go(snapshot(.idle)) == nil && ModelLayers.go(snapshot(.finished)) == nil)
        var noNext = snapshot(.leaveSoon)
        noNext.next = nil
        #expect(ModelLayers.go(noNext) == nil)
    }

    @Test func aRunningGoReplacesTheOtherLayersAndNoRunLeavesThemBe() throws {
        let running = ModelLayers.layers(find: find, library: library, trip: nil, go: snapshot(.leaveSoon), symbol: { $0.rawValue }, time: { _, _ in "" })
        #expect(running.go != nil && running.saved.isEmpty && running.trip?.stops.count == 1)
        let idle = ModelLayers.layers(find: find, library: library, trip: nil, go: snapshot(.idle), symbol: { $0.rawValue }, time: { _, _ in "" })
        #expect(idle.go == nil && idle.saved.count == 8, "an idle snapshot is no run: the saved places draw as before")
    }
}
