import Foundation
import Testing
import IterModel
import IterSources
@testable import IterFeatures

// `-IterSampleRoads YES`: the Montana fixture's five drives take their road path from the live provider and nothing else (the data rule:
// Apple Maps geometry is in memory only). The live provider is a stub that counts what it is asked; nothing here touches the network.

private let greatFalls = Coordinate(latitude: 47.50024, longitude: -111.30081)
private let loganPass = Coordinate(latitude: 48.69627, longitude: -113.71811)
private let libby = Coordinate(latitude: 48.38829, longitude: -115.556)
private let kootenaiFalls = Coordinate(latitude: 48.45556, longitude: -115.76472)
private let sandpoint = Coordinate(latitude: 48.27659, longitude: -116.55325)

/// A stand-in for Apple's directions: a bent road between the ends, with figures that are NOT the fixture's, counting its calls.
private final class StubRoads: RoutingProvider, @unchecked Sendable {
    let descriptor = SampleRouting().descriptor
    private let lock = NSLock()
    private var asked: [Coordinate] = []
    private var departures: [Date?] = []
    var failure: (any Error)?
    var points = 40
    /// MapKit refuses a departure it cannot price (a date months away from the real clock); a show runs on the sample's clock.
    var rejectsADeparture = false

    var callCount: Int { lock.withLock { asked.count } }
    var departingAsked: [Date?] { lock.withLock { departures } }

    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
        lock.withLock { asked.append(from); departures.append(departing) }
        if let failure { throw failure }
        if rejectsADeparture, departing != nil { throw SourceError.http(status: 400, excerpt: "no directions for that departure") }
        return Route(path: Self.bentRoad(from: from, to: to, points: points), seconds: 1, meters: 2, departing: departing,
                     isTrafficAware: true, isEstimate: false)
    }

    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA {
        lock.withLock { asked.append(from) }
        return ETA(seconds: 1, arrival: departing.addingTimeInterval(1), departing: departing)
    }

    /// `points` points from `from` to `to`, bent sideways by a tenth of the drive in the middle.
    static func bentRoad(from: Coordinate, to: Coordinate, points: Int) -> [Coordinate] {
        (0..<points).map { i in
            let t = Double(i) / Double(points - 1)
            let bend = sin(t * .pi) * 0.1
            return Coordinate(latitude: from.latitude + (to.latitude - from.latitude) * t + (to.longitude - from.longitude) * bend,
                              longitude: from.longitude + (to.longitude - from.longitude) * t - (to.latitude - from.latitude) * bend)
        }
    }
}

@Suite("Montana sample: road geometry for a show (-IterSampleRoads)") struct SampleRoadGeometryTests {
    static let fixtureDrives: [(from: Coordinate, to: Coordinate)] = MontanaSample.fixtureLegs.map { ($0.from, $0.to) }

    @Test func withTheSwitchTheFixturesFiveDrivesTakeOnlyTheirPathFromTheLiveProvider() async throws {
        let roads = StubRoads()
        let router = SampleRoadGeometry(roads: roads)
        #expect(Self.fixtureDrives.count == 5)
        for (index, drive) in Self.fixtureDrives.enumerated() {
            let fixture = MontanaSample.fixtureLegs[index]
            let route = try await router.route(from: drive.from, to: drive.to, departing: nil)
            #expect(route.path == StubRoads.bentRoad(from: drive.from, to: drive.to, points: 40), "drive \(index + 1): the path is the live provider's")
            #expect(route.seconds == fixture.seconds && route.meters == fixture.meters, "drive \(index + 1): the figures are the fixture's, not the live ones")
            #expect(!route.isEstimate)
        }
        #expect(roads.callCount == 5)
    }

    /// The show runs on the sample's clock (`-IterNow`, a June day), which the real clock is months away from, and the Build model asks for a drive
    /// with its departure time. MapKit would refuse that; the first run of the switch on the simulator drew no road for it. Geometry does not
    /// depend on the departure, so the live provider is asked with none, and the answer keeps the departure the caller asked with.
    @Test func theLiveProviderIsAskedWithNoDepartureWhateverTheShowsClockSays() async throws {
        let roads = StubRoads()
        roads.rejectsADeparture = true
        let june = Date(timeIntervalSince1970: 1_812_807_000)
        let drive = Self.fixtureDrives[0]
        let route = try await SampleRoadGeometry(roads: roads).route(from: drive.from, to: drive.to, departing: june)
        #expect(route.path == StubRoads.bentRoad(from: drive.from, to: drive.to, points: 40), "the road came back although the caller's departure is one MapKit would refuse")
        #expect(route.departing == june && route.meters == MontanaSample.fixtureLegs[0].meters)
        #expect(roads.departingAsked == [nil], "asked once, with no departure: \(roads.departingAsked)")
    }

    @Test func anyOtherPairIsTheSampleEstimateAndTheLiveProviderIsNotAsked() async throws {
        let roads = StubRoads()
        let router = SampleRoadGeometry(roads: roads)
        for (from, to) in [(libby, kootenaiFalls), (kootenaiFalls, sandpoint), (loganPass, greatFalls)] {
            let route = try await router.route(from: from, to: to, departing: nil)
            let estimate = Leg.estimate(from: from, to: to)
            #expect(route.isEstimate && route.path == [from, to] && route.meters == estimate.meters)
        }
        #expect(roads.callCount == 0)
        let eta = try await router.eta(from: greatFalls, to: loganPass, departing: Date(timeIntervalSince1970: 1_812_807_000))
        #expect(eta.seconds == MontanaSample.fixtureLegs[0].seconds, "an ETA is the fixture's too")
        #expect(roads.callCount == 0, "an ETA never asks for roads")
    }

    @Test func aFailureOrAnAnswerWithNoRoadLeavesTheFixturesOwnAnswer() async throws {
        let drive = Self.fixtureDrives[0], fixture = MontanaSample.fixtureLegs[0]
        let failing = StubRoads()
        failing.failure = SourceError.noSource
        let none = try await SampleRoadGeometry(roads: failing).route(from: drive.from, to: drive.to, departing: nil)
        #expect(none.path == [drive.from, drive.to] && none.seconds == fixture.seconds && none.meters == fixture.meters && !none.isEstimate)
        #expect(failing.callCount == 1)
        let bare = StubRoads()
        bare.points = 2
        let two = try await SampleRoadGeometry(roads: bare).route(from: drive.from, to: drive.to, departing: nil)
        #expect(two.path == [drive.from, drive.to], "a two-point answer has no road in it: the fixture's answer stays")
    }

    @Test func withoutTheSwitchTheSampleRouterAsksTheLiveProviderNothing() async throws {
        let roads = StubRoads()
        var made = 0
        let router = SampleRoadGeometry.routing(arguments: ["Iter", "-IterSampleDataEnabled", "YES"], roads: { made += 1; return roads })
        #expect(router is SampleRouting, "the plain sample router")
        #expect(made == 0, "the live provider is not even made")
        let drive = Self.fixtureDrives[0]
        let route = try await router.route(from: drive.from, to: drive.to, departing: nil)
        #expect(route.path == [drive.from, drive.to])
        #expect(roads.callCount == 0)
        // The sample services a container is made with, in this process (no switch among the test runner's arguments).
        #expect(!SampleRoadGeometry.isRequested(in: ProcessInfo.processInfo.arguments))
    }

    @MainActor @Test func aSampleContainerWithoutTheSwitchIsGivenThePlainSampleRouter() throws {
        let container = try AppContainer.sample(options: LaunchOptions(arguments: ["Iter", "-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES"]))
        #expect(container.routing is SampleRouting, "the services a sample container is made with ask the live provider nothing")
    }

    @Test func theSwitchIsReadLikeALaunchFlag() {
        let name = SampleRoadGeometry.switchName
        #expect(name == "-IterSampleRoads")
        #expect(SampleRoadGeometry.isRequested(in: ["Iter", name, "YES"]) && SampleRoadGeometry.isRequested(in: ["Iter", name, "true"]) && SampleRoadGeometry.isRequested(in: ["Iter", name, "1"]))
        #expect(!SampleRoadGeometry.isRequested(in: ["Iter", name, "NO"]) && !SampleRoadGeometry.isRequested(in: ["Iter", name]) && !SampleRoadGeometry.isRequested(in: ["Iter"]))
        let roads = StubRoads()
        let router = SampleRoadGeometry.routing(arguments: ["Iter", name, "YES"], roads: { roads })
        #expect(router is SampleRoadGeometry)
    }
}
