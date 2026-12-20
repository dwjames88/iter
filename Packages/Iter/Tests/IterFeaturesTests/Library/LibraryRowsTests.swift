import Foundation
import Testing
import IterModel
import IterSources
import IterStore
@testable import IterFeatures

/// DESIGN.md E19: place rows carry `isSaved`, a score and a drive for the rows on view only, through the same score source and router
/// queue Find uses; Home lists saved places only, in the spec's order, and the order is the same on every launch.
@MainActor
@Suite("LibraryModel: rows with scores and drives (E19)") struct LibraryRowsTests {
    nonisolated static let clock = Date(timeIntervalSince1970: 1_796_692_800)   // 2026-12-07T18:20:00-07:00
    static let denver = TimeZone(identifier: "America/Denver")!
    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)

    @MainActor private struct Fixture {
        let library: LibraryStore
        let scores: FakeFindScores
        let model: LibraryModel
        let routing: StrictRouting
        let seeded: SampleLibrary.Seeded

        init(location: Coordinate? = LibraryRowsTests.moab, answer: @escaping @Sendable (Coordinate, Coordinate) -> Route? = { from, to in
            Route(path: [from, to], seconds: 600 + abs(to.latitude) * 10, meters: 1_000 + abs(to.longitude) * 100, isTrafficAware: true)
        }) throws {
            library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer())
            seeded = SampleLibrary.seed(into: library, now: LibraryRowsTests.clock)
            scores = FakeFindScores()
            routing = StrictRouting(answer: answer)
            model = LibraryModel(library: library, now: { LibraryRowsTests.clock }, timeZone: LibraryRowsTests.denver, scores: scores, routing: routing,
                                       location: location.map { FixedLocationProvider($0) })
        }
    }

    // MARK: Order (item 5)

    @Test func theSavedPlacesComeInTheSameOrderOnEveryLaunch() throws {
        // Every place the seed saves is stamped with the same fixed clock, so `updatedAt` ties and the repository falls back to random ids.
        var seen: Set<[String]> = []
        for _ in 0..<10 {
            let f = try LibraryFixture(seed: true)
            seen.insert(f.model.savedPlaces.map(\.name))
        }
        #expect(seen.count == 1, "ten fresh libraries, ten different sets of random ids, one order")
        let names = try #require(seen.first)
        #expect(names == names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, "a tie in updatedAt goes by name")
        #expect(names.count == 8, "five saved places and the three own spots: \"Show All 8\"")
    }

    @Test func aPlaceEditedLaterGoesFirstAndTheRestKeepTheirOrder() throws {
        // A clock that moves, as the real one does: each store write is a second later than the last.
        let ticking = TickingClock()
        let c = try AppContainer.test(now: { ticking() }, seed: true)
        let model = c.libraryModel(timeZone: Self.denver)
        let before = model.savedPlaces.map(\.name)
        #expect(Set(before).count == 8)
        let goblin = try #require(model.savedPlaces.first { $0.name == "Goblin Valley" })
        var rename = try #require(model.placeEdit(id: goblin.id))
        rename.name = "Goblin Valley State Park"
        #expect(model.editPlace(id: goblin.id, rename))
        let after = model.savedPlaces.map(\.name)
        #expect(after.first == "Goblin Valley State Park", "most recently changed first: an edit moves a place to the top (by design)")
        #expect(Array(after.dropFirst()) == before.filter { $0 != "Goblin Valley" }, "the others keep their order")
    }

    @Test func homeListsSavedPlacesOnlyPinnedFirstThenNearestThenName() async throws {
        let f = try Fixture()
        #expect(f.model.homePlaces.map(\.name) == ["Mesa Arch", "Delicate Arch", "Goblin Valley", "Horseshoe Bend", "Tunnel View"],
                "SAMPLE-DATA section 1: pinned Mesa Arch, then 22 min, 1 h 52, 4 h 45, 16 h 32")
        #expect(f.model.homePlaces.allSatisfy { $0.origin != .user && $0.isSaved })
        #expect(f.model.savedPlaces.count == 8 && f.model.savedPlaces.filter { $0.origin == .user }.map(\.name).sorted()
                == ["Fuel in Hanksville", "Lodging in Moab", "Lodging in Page"], "own spots stay under See All")
        #expect(f.model.homePlaces.first?.isPinned == true)
    }

    @Test func nearerBeatsAlphabeticalAndNoLocationFallsBackToName() async throws {
        let f = try Fixture(location: Self.moab)
        for (name, lat) in [("Alpha Far", 36.0), ("Zulu Near", 38.60)] {
            // Saved places found by search (origin .scout), not own spots.
            f.library.places.setSaved(Place(name: name, coordinate: Coordinate(latitude: lat, longitude: -109.5), timeZoneIdentifier: "America/Denver",
                                            category: .landscape, origin: .scout), true)
        }
        f.model.refresh()
        f.model.locationDidChange()
        let order = f.model.homePlaces.map(\.name)
        #expect(order.firstIndex(of: "Zulu Near")! < order.firstIndex(of: "Alpha Far")!, "nearest first, not A to Z")
        let blind = try Fixture(location: nil)
        #expect(blind.model.homePlaces.map(\.name) == ["Mesa Arch", "Delicate Arch", "Goblin Valley", "Horseshoe Bend", "Tunnel View"], "pinned, then by name")
    }

    // MARK: Rows on view only

    @Test func rowsNotOnViewCarryNothingAndAskForNothing() async throws {
        let f = try Fixture()
        #expect(f.model.homePlaces.allSatisfy { $0.score == nil && $0.drive == nil })
        #expect(f.scores.requests.isEmpty && f.routing.routeDestinations.isEmpty)
    }

    @Test func aRowOnViewIsAskedForOnScreenOnceAndOthersNotAtAll() async throws {
        let f = try Fixture()
        let three = Set(f.model.homePlaces.prefix(3).map(\.id))
        f.model.setVisiblePlaces(three)
        #expect(Set(f.scores.requests.map(\.placeID)) == three && f.scores.requests.allSatisfy { $0.priority == .onScreen })
        #expect(f.scores.visibleSets.last == three)
        #expect(await waitUntil(.seconds(120)) { f.model.homePlaces.prefix(3).allSatisfy { $0.drive?.isRoadRoute == true } })
        f.model.setVisiblePlaces(three)
        #expect(f.scores.requests.count == 3, "the same set again asks for nothing")
        let rest = f.model.homePlaces.dropFirst(3)
        #expect(rest.allSatisfy { $0.score == nil && $0.drive == nil })
        f.model.setVisiblePlaces(three.union([f.model.homePlaces[3].id]))
        #expect(f.scores.requests.count == 4, "only the row that came on view is new")
    }

    @Test func aScoreRowIsLoadingThenScoredWithItsOwnDayAndNextWindow() async throws {
        let f = try Fixture()
        let mesa = try #require(f.model.homePlaces.first)
        f.model.setVisiblePlaces([mesa.id])
        let loading = try #require(f.model.homePlaces.first?.score)
        #expect(loading.state == .loading && loading.value == nil, "\"–\", never a zero")
        let request = try #require(f.scores.requests.first)
        #expect(request.day == LocalDay(year: 2026, month: 12, day: 8) && loading.day == request.day, "tomorrow, by the model's clock in the place's zone")
        #expect(loading.daysFromToday(now: Self.clock) == 1)
        #expect(loading.kind == .goldenMorning && loading.start != Self.clock)
    }

    @Test func aDriveIsOneRoutesTimeAndDistanceAndNeverTheStraightLineAfterTheAnswer() async throws {
        let f = try Fixture()
        let rows = Array(f.model.homePlaces.prefix(2))
        f.model.setVisiblePlaces(Set(rows.map(\.id)))
        // At once: the straight-line estimate, labelled, with no road distance.
        for row in f.model.homePlaces.prefix(2) {
            #expect(row.drive?.basis == .straightLine && row.drive?.meters == nil && row.drive?.seconds == nil)
        }
        #expect(await waitUntil(.seconds(120)) { f.model.homePlaces.prefix(2).allSatisfy { $0.drive?.basis.isRouted == true } })
        for row in f.model.homePlaces.prefix(2) {
            let drive = try #require(row.drive)
            #expect(drive.seconds == 600 + abs(row.coordinate.latitude) * 10 && drive.meters == 1_000 + abs(row.coordinate.longitude) * 100)
            #expect(drive.basis == .liveTraffic && !drive.isEstimate)
        }
        #expect(f.routing.routeDestinations.count == 2 && f.routing.etaCalls == 0, "one request per row on view")
    }

    @Test func withNoLocationThereIsNoDriveAndNothingIsRouted() async throws {
        let f = try Fixture(location: nil)
        f.model.setVisiblePlaces(Set(f.model.homePlaces.map(\.id)))
        // Nothing can be pending: with no origin `requestVisible` returns before it makes a route task, so there is nothing to wait for.
        #expect(f.model.homePlaces.allSatisfy { $0.drive == nil } && f.routing.routeDestinations.isEmpty)
        #expect(f.scores.requests.count == 5, "scores do not need a location")
    }

    @Test func aRouterThatCannotAnswerLeavesTheLabelledEstimateNotAZero() async throws {
        let f = try Fixture(answer: { _, _ in nil })
        let ids = Set(f.model.homePlaces.prefix(2).map(\.id))
        f.model.setVisiblePlaces(ids)
        // The signal: both routes were asked for and the model recorded that neither could be answered.
        #expect(await waitUntil(.seconds(120)) { f.model.failedRoutes == ids })
        for row in f.model.homePlaces.prefix(2) { #expect(row.drive?.basis == .straightLine && (row.drive?.minutes ?? 0) >= 1 && row.drive?.meters == nil) }
    }

    @Test func movingChangesTheDrivesAndTheOrder() async throws {
        let box = LocationBox(Self.moab)
        let library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer())
        SampleLibrary.seed(into: library, now: Self.clock)
        let routing = StrictRouting(answer: { from, to in Route(path: [from, to], seconds: 60 + from.distance(to: to) / 20, meters: from.distance(to: to) * 1.2) })
        let model = LibraryModel(library: library, now: { Self.clock }, timeZone: Self.denver, scores: FakeFindScores(), routing: routing, location: box)
        model.setVisiblePlaces(Set(model.homePlaces.map(\.id)))
        #expect(await waitUntil(.seconds(120)) { model.homePlaces.allSatisfy { $0.drive?.basis.isRouted == true } })
        let atMoab = model.homePlaces.map(\.name)
        box.coordinate = Coordinate(latitude: 37.7, longitude: -119.6)   // Yosemite
        model.locationDidChange()
        #expect(await waitUntil(.seconds(120)) { model.homePlaces.allSatisfy { $0.drive?.basis.isRouted == true } })
        #expect(model.homePlaces.map(\.name) != atMoab && model.homePlaces[1].name == "Tunnel View", "pinned Mesa Arch stays first, then the nearest from Yosemite")
        #expect(routing.routeDestinations.count == 10, "five rows routed again from the new place")
    }

    @Test func changingTheScoreTargetForgetsTheScoresAndAsksForTheNewDay() async throws {
        let f = try Fixture()
        let ids = Set(f.model.homePlaces.prefix(2).map(\.id))
        f.model.setVisiblePlaces(ids)
        let before = f.scores.requests.count
        f.model.scoreTarget = FindScoreTarget(day: LocalDay(year: 2026, month: 12, day: 10), kind: .goldenEvening)
        let fresh = f.scores.requests.dropFirst(before)
        #expect(fresh.count == 2 && fresh.allSatisfy { $0.day == LocalDay(year: 2026, month: 12, day: 10) })
        #expect(Set(f.scores.cancelled) == ids)
        #expect(f.model.homePlaces.prefix(2).allSatisfy { $0.score?.kind == .goldenEvening && $0.score?.day == LocalDay(year: 2026, month: 12, day: 10) && $0.score?.value == nil })
    }

    @Test func anEditedPlaceIsScoredAgainBecauseItIsNotTheSamePlace() async throws {
        let f = try Fixture()
        // A saved place found by search: its facts are the user's to edit (a catalogue place's are not).
        let found = Place(name: "Found Overlook", coordinate: Coordinate(latitude: 38.6, longitude: -109.6), timeZoneIdentifier: "America/Denver",
                          category: .landscape, origin: .scout)
        f.library.places.setSaved(found, true)
        f.model.refresh()
        let row = try #require(f.model.homePlaces.first { $0.name == "Found Overlook" })
        f.model.setVisiblePlaces([row.id])
        let before = f.scores.requests.count
        var edit = try #require(f.model.placeEdit(id: row.id))
        edit.coordinate = Coordinate(latitude: 36.0, longitude: -112.0)
        #expect(f.model.editPlace(id: row.id, edit))
        f.model.setVisiblePlaces([row.id, f.model.homePlaces.first { $0.name == "Mesa Arch" }!.id])
        #expect(f.scores.requests.dropFirst(before).contains { $0.placeID == row.id }, "its coordinate changed, so its old score is not its score")
    }

    // MARK: Trips

    @Test func tripRowsKnowHowManyDaysAwayTheyStartByTheModelsClock() async throws {
        let f = try Fixture()
        #expect(f.model.today == LocalDay(year: 2026, month: 12, day: 7))
        let byName = Dictionary(uniqueKeysWithValues: f.model.trips.map { ($0.name, $0) })
        #expect(byName[SampleLibrary.tripName]?.daysUntilStart(from: f.model.today) == 1, "\"tomorrow\"")
        #expect(byName[SampleLibrary.springTripName]?.daysUntilStart(from: f.model.today) == 46)
        #expect(byName[SampleLibrary.springTripName]?.startDay == LocalDay(year: 2027, month: 1, day: 22), "\"Jan 22, 2027\": a year that is not the current one")
        #expect(byName[SampleLibrary.springTripName]?.endDay == LocalDay(year: 2027, month: 1, day: 24))
    }

    // MARK: The Next Trip card (DESIGN.md 2.1)

    @Test func theNextTripCardCountsToTheFirstStopsArriveByWhenThereIsNoStartPlace() throws {
        let f = try Fixture()
        let start = try #require(f.model.nextTripStart)
        #expect(f.model.nextTrip?.name == "Canyon Country" && start.tripID == f.model.nextTrip?.id)
        #expect(start.stopName == "Horseshoe Bend" && start.counts == .firstStop && start.leaveBy == nil && !start.driveIsEstimate)
        // SAMPLE-DATA section 1: park by 3:44 PM tomorrow (15:44:21), and from 6:20 PM that is 21 h 24 min.
        let expected = ISO8601DateFormatter().date(from: "2026-12-08T15:44:21-07:00")!
        #expect(start.arriveBy != nil && abs(start.arriveBy!.timeIntervalSince(expected)) < 1 && start.target == start.arriveBy)
        #expect(start.zoneIdentifier == CuratedSpots.spot(id: "horseshoe-bend")?.timeZoneIdentifier, "the stop's own zone")
        let remaining = try #require(start.secondsRemaining(at: Self.clock))
        #expect(abs(remaining - (21 * 3600 + 24 * 60 + 21)) < 1)
        #expect(start.minutesRemaining(at: Self.clock) == 21 * 60 + 24, "21 h 24 min, rounded down")
        #expect(start.arrivalDayOffset(now: Self.clock) == 1, "tomorrow")
        #expect(start.secondsRemaining(at: Self.clock.addingTimeInterval(86_400)) ?? 0 < 0, "the clock is a parameter: a day later it has passed")
    }

    @Test func theCardReadsTheSameNumberTheBuilderShowsForTheFirstStop() throws {
        var options = LaunchOptions()
        options.fixedLocation = Self.moab
        options.seedTrip = true
        let container = try AppContainer.sample(options: options, now: { Self.clock }, seed: true)
        let trip = try #require(container.library.trips.values().first { $0.name == SampleLibrary.tripName })
        let builder = container.makeBuildModel(tripID: trip.id)
        defer { builder.close() }
        let first = try #require(builder.rows.compactMap { row -> BuildStop? in if case .stop(let s) = row.kind { s } else { nil } }.first)
        let card = try #require(container.makeLibraryModel(timeZone: Self.denver).nextTripStart)
        #expect(first.name == card.stopName && first.id == card.stopID)
        #expect(first.parkAt == card.arriveBy, "one number for the first stop: the builder's park time is the card's first stop time")
    }

    @Test func withAStartPlaceTheCardCountsToLeaveByAndSaysTheDriveIsAnEstimate() throws {
        let f = try Fixture()
        let trip = try #require(f.library.trips.all().first { $0.name == SampleLibrary.tripName })
        let motel = Place(name: "Start Motel", coordinate: Self.moab, timeZoneIdentifier: "America/Denver", category: .landscape, origin: .user)
        f.library.places.setSaved(motel, true)
        f.library.trips.setStartPlace(trip, to: motel.id)
        f.model.refresh()
        let start = try #require(f.model.nextTripStart)
        #expect(start.counts == .leave && start.leaveBy != nil && start.driveIsEstimate)
        #expect(start.target == start.leaveBy, "\"Leave in\" counts to the leave-by")
        let arrive = try #require(start.arriveBy), leave = try #require(start.leaveBy)
        // leaveBy + the drive + the margin = arriveBy, the scheduler's identity (5 min + 10% of the drive).
        let bend = try #require(f.model.homePlaces.first { $0.name == "Horseshoe Bend" }).coordinate
        let drive = Leg.estimate(from: Self.moab, to: bend).seconds
        let margin = 300 + 0.1 * drive
        #expect(abs(arrive.timeIntervalSince(leave) - (drive + margin)) < 1)
    }

    @Test func aLibraryWithNoUpcomingTripHasNoCardValues() throws {
        let library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer())
        let model = LibraryModel(library: library, now: { Self.clock }, timeZone: Self.denver)
        #expect(model.nextTrip == nil && model.nextTripStart == nil)
    }
}

/// A location the test moves.
@MainActor
final class LocationBox: LocationProviding {
    var coordinate: Coordinate?
    init(_ coordinate: Coordinate?) { self.coordinate = coordinate }
    var current: Coordinate? { coordinate }
    var status: LocationStatus { .fixed }
    func start() {}
}
