import Foundation
import Testing
import IterCosts
import IterModel
import IterStore
@testable import IterFeatures

// `-IterSeedTrip montana` (BUILD-PLAN, the rig's row; SAMPLE-DATA section 6): the Montana Loop in an in-memory library, and the sample
// router answering its five drives with the fixture's metres and seconds. The drives' figures are SAMPLE-DATA's table, written out here
// so a change to the fixture (`CostsPreviewData.montana()`) fails this file instead of moving the sample quietly.

private let greatFalls = Coordinate(latitude: 47.50024, longitude: -111.30081)
private let loganPass = Coordinate(latitude: 48.69627, longitude: -113.71811)
private let lodge = Coordinate(latitude: 48.41107, longitude: -114.33763)
private let libby = Coordinate(latitude: 48.38829, longitude: -115.556)
private let kootenaiFalls = Coordinate(latitude: 48.45556, longitude: -115.76472)
private let sandpoint = Coordinate(latitude: 48.27659, longitude: -116.55325)
private let spokane = Coordinate(latitude: 47.65878, longitude: -117.42605)

/// SAMPLE-DATA section 6's legs table: the two end points, metres, seconds.
private let fixtureDrives: [(from: Coordinate, to: Coordinate, meters: Double, seconds: Double)] = [
    (greatFalls, loganPass, 281_635, 13_500), (loganPass, lodge, 93_986, 5_340), (lodge, libby, 144_197, 5_820),
    (libby, sandpoint, 169_464, 7_260), (sandpoint, spokane, 117_321, 5_100),
]

@MainActor
@Suite("Montana sample: the seed switch and the router") struct MontanaSampleTests {
    // MARK: The router

    @Test func theRouterAnswersTheFixturesFiveLegsWithTheFixturesFigures() async throws {
        let router = SampleRouting()
        for drive in fixtureDrives {
            let route = try await router.route(from: drive.from, to: drive.to, departing: nil)
            #expect(route.meters == drive.meters && route.seconds == drive.seconds, "\(drive.from) to \(drive.to): \(route.meters) m, \(route.seconds) s")
            #expect(!route.isEstimate, "a fixture leg is routed, not an estimate")
            #expect(route.path == [drive.from, drive.to])
            let eta = try await router.eta(from: drive.from, to: drive.to, departing: Date(timeIntervalSince1970: 1_812_807_000))
            #expect(eta.seconds == drive.seconds && eta.arrival == eta.departing.addingTimeInterval(drive.seconds))
        }
    }

    @Test func theRoutersFiguresAreTheFixturesOwn() throws {
        let fixture = TripCostInputs.drives(CostsPreviewData.montana().layout).compactMap(\.leg)
        #expect(fixture.count == 5)
        #expect(MontanaSample.fixtureLegs.map(\.meters) == fixture.map(\.meters))
        #expect(MontanaSample.fixtureLegs.map(\.seconds) == fixture.map(\.seconds))
        #expect(MontanaSample.fixtureLegs.map(\.meters) == fixtureDrives.map(\.meters), "the table above is the fixture")
        #expect(MontanaSample.fixtureLegs.map(\.seconds) == fixtureDrives.map(\.seconds))
        #expect(MontanaSample.fixtureLegs.allSatisfy { !$0.isEstimate })
    }

    @Test func everyOtherPairIsTheStraightLineEstimateAsToday() async throws {
        let router = SampleRouting()
        // The legs either side of Kootenai Falls (before it is skipped), the reverse of a fixture leg, and two places far from Montana.
        let pairs: [(Coordinate, Coordinate)] = [(libby, kootenaiFalls), (kootenaiFalls, sandpoint), (loganPass, greatFalls),
                                                 (greatFalls, libby), (Coordinate(latitude: 38.5733, longitude: -109.5498), Coordinate(latitude: 36.9147, longitude: -111.4558))]
        for (from, to) in pairs {
            let route = try await router.route(from: from, to: to, departing: nil)
            let estimate = Leg.estimate(from: from, to: to)
            #expect(route.isEstimate && route.meters == estimate.meters && route.seconds == estimate.seconds)
        }
    }

    @Test func aFixtureLegIsFoundByItsEndPointsNotByHowTheyAreRounded() async throws {
        // The store round-trips a coordinate exactly, but a place typed in the field may differ in the last digit.
        let nearLibby = Coordinate(latitude: libby.latitude + 0.000_001, longitude: libby.longitude - 0.000_001)
        let route = try await SampleRouting().route(from: nearLibby, to: sandpoint, departing: nil)
        #expect(route.meters == 169_464 && !route.isEstimate)
        let far = Coordinate(latitude: libby.latitude + 0.01, longitude: libby.longitude)
        #expect(try await SampleRouting().route(from: far, to: sandpoint, departing: nil).isEstimate, "a kilometre away is another place")
    }

    // MARK: The switch

    private func options(_ extra: [String]) -> LaunchOptions {
        LaunchOptions(arguments: ["Iter", "-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES"] + extra)
    }

    @Test func theSwitchIsReadFromItsRawValueAndLeavesTheCanyonCountrySeedAlone() {
        #expect(MontanaSample.isRequested(in: ["Iter", "-IterSeedTrip", "montana"]))
        #expect(MontanaSample.isRequested(in: ["Iter", "-IterSeedTrip", "Montana"]), "any case")
        #expect(!MontanaSample.isRequested(in: ["Iter", "-IterSeedTrip", "YES"]), "YES is the Canyon Country sample")
        #expect(!MontanaSample.isRequested(in: ["Iter", "-IterSeedTrip"]))
        #expect(!MontanaSample.isRequested(in: ["Iter", "-IterSeedPins", "montana"]))
        #expect(!MontanaSample.isRequested(in: []))
        // `LaunchOptions` reads "montana" as not YES, so the Canyon Country seed does not run beside it.
        #expect(!LaunchOptions(arguments: ["-IterSeedTrip", "montana"]).seedTrip)
        #expect(LaunchOptions(arguments: ["-IterSeedTrip", "YES"]).seedTrip)
    }

    @Test func aLaunchWithTheSwitchOnAnInMemoryStoreHoldsTheMontanaLoopAndNothingElse() throws {
        let container = try AppContainer.sample(options: options(["-IterSeedTrip", "montana"]), now: { montanaClock })
        #expect(container.library.trips.all().count == 0, "nothing is seeded until the rig's call")
        let outcome = MontanaSample.seedIfRequested(container)
        guard case .seeded(let tripID) = outcome else { Issue.record("expected a seeded trip, got \(outcome)"); return }

        #expect(container.library.trips.all().count == 1, "one trip, and not the Canyon Country sample beside it")
        let trip = try #require(container.library.trips.value(id: tripID))
        #expect(trip.name == "Montana Loop" && trip.name == CostsPreviewData.montana().trip.name)
        #expect(trip.startDay == LocalDay(year: 2027, month: 6, day: 12) && trip.dayCount == 2)
        let startID = try #require(trip.startPlaceID)
        let start = try #require(container.library.places.place(id: startID)?.value())
        #expect(start.name == "Great Falls" && start.coordinate == greatFalls)

        // The stops in order, with Kootenai Falls between Libby and Sandpoint, each in its zone, kind and time spent.
        let stops = trip.stops
        #expect(stops.map(\.place.name) == ["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Kootenai Falls", "Sandpoint", "Spokane"])
        #expect(stops.map(\.dayIndex) == [0, 0, 1, 1, 1, 1])
        #expect(stops.map(\.place.coordinate) == [loganPass, lodge, libby, kootenaiFalls, sandpoint, spokane])
        #expect(stops.map(\.place.timeZoneIdentifier) == ["America/Denver", "America/Denver", "America/Denver", "America/Denver",
                                                          "America/Los_Angeles", "America/Los_Angeles"])
        #expect(stops.map(\.kind) == [.waypoint, .lodging, .waypoint, .waypoint, .waypoint, .waypoint])
        #expect(stops.map(\.dwellMinutes) == [120, 0, 15, 45, 0, 0])
    }

    @Test func nothingFromAppleMapsIsSeeded() throws {
        let container = try AppContainer.sample(options: options(["-IterSeedTrip", "montana"]), now: { montanaClock })
        MontanaSample.seedIfRequested(container)
        let trip = try #require(container.library.trips.values().first)
        let start = try #require(trip.startPlaceID.flatMap { container.library.places.place(id: $0)?.value() })
        let places = trip.stops.map(\.place) + [start]
        #expect(places.count == 7)
        #expect(places.allSatisfy { $0.origin == .user }, "every place is the sample's own: no Apple Maps origin, no Place ID")
    }

    @Test func aLaunchWithoutTheSwitchSeedsNothing() throws {
        let container = try AppContainer.sample(options: options([]), now: { montanaClock })
        #expect(MontanaSample.seedIfRequested(container) == .notRequested)
        #expect(container.library.trips.all().count == 0)
        let canyon = try AppContainer.sample(options: options(["-IterSeedTrip", "YES"]), now: { montanaClock })
        #expect(MontanaSample.seedIfRequested(canyon) == .notRequested)
        #expect(canyon.library.trips.all().count == 3, "YES is the Canyon Country sample's three trips, seeded by the container")
    }

    @Test func aFileStoreRefusesTheSwitchAndStaysEmpty() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("iter-rig-montana-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("rig.store").path
        let launch = LaunchOptions(arguments: ["Iter", "-IterStorePath", path, "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "montana"])
        #expect(!launch.inMemoryStore)
        let container = try AppContainer.live(options: launch, bundleID: "com.dwjames.iter.render", environment: [:])
        let outcome = MontanaSample.seedIfRequested(container)
        guard case .refused(let why) = outcome else { Issue.record("expected a refusal, got \(outcome)"); return }
        #expect(why.contains("-IterInMemoryStore"))
        #expect(container.library.trips.all().count == 0, "a file store gets no seed")
    }

    @Test func theSeedDoesNotTouchTheCostsHalfYet() throws {
        // The fixture's vehicle, prices and Kootenai Falls' Skip live in the container's costs store, which is not on this branch.
        // Until it is, the seeded trip's Kootenai Falls is an ordinary stop, and the seed says so in its outcome.
        let container = try AppContainer.sample(options: options(["-IterSeedTrip", "montana"]), now: { montanaClock })
        #expect(MontanaSample.costsHalfIsSeeded == false)
        #expect(MontanaSample.seedIfRequested(container) != .notRequested)
    }
}

private let montanaClock = CostsPreviewData.montanaNow
