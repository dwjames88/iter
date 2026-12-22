import Foundation
import Testing
import IterModel
import IterSources

/// A router that knows nothing about preferences: it implements only the two original requirements. It answers with a
/// number that depends on the call, so a test can see which method was reached.
private final class OldRouter: RoutingProvider, @unchecked Sendable {
    let descriptor = SourceCatalogue.appleDirections
    private let lock = NSLock()
    private var routeCalls = 0
    private var etaCalls = 0
    var counts: (route: Int, eta: Int) { lock.withLock { (routeCalls, etaCalls) } }

    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
        lock.withLock { routeCalls += 1 }
        return Route(path: [from, to], seconds: 700, meters: 9_000, departing: departing)
    }

    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA {
        lock.withLock { etaCalls += 1 }
        return ETA(seconds: 300, arrival: departing.addingTimeInterval(300), departing: departing)
    }
}

/// A router that honours preferences: it implements the `preferences:` forms and answers the old forms with none.
private final class PreferringRouter: RoutingProvider, @unchecked Sendable {
    let descriptor = SourceCatalogue.appleDirections
    private let lock = NSLock()
    private var seen: [RoutePreferences] = []
    var preferences: [RoutePreferences] { lock.withLock { seen } }

    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
        try await route(from: from, to: to, departing: departing, preferences: .none)
    }

    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA {
        try await eta(from: from, to: to, departing: departing, preferences: .none)
    }

    func route(from: Coordinate, to: Coordinate, departing: Date?, preferences: RoutePreferences) async throws -> Route {
        lock.withLock { seen.append(preferences) }
        return Route(path: [from, to], seconds: 100, meters: 1_000, departing: departing)
    }

    func eta(from: Coordinate, to: Coordinate, departing: Date, preferences: RoutePreferences) async throws -> ETA {
        lock.withLock { seen.append(preferences) }
        return ETA(seconds: 50, arrival: departing.addingTimeInterval(50), departing: departing)
    }
}

private let a = Coordinate(latitude: 40, longitude: -110)
private let b = Coordinate(latitude: 40.1, longitude: -110.1)
private let departing = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("RoutePreferences")
struct RoutePreferencesTests {
    @Test func theDefaultIsNeitherAvoided() {
        #expect(RoutePreferences() == RoutePreferences.none)
        #expect(!RoutePreferences().avoidTolls && !RoutePreferences().avoidHighways)
        #expect(!RoutePreferences.none.isRestricted)
        #expect(RoutePreferences(avoidTolls: true).isRestricted)
        #expect(RoutePreferences(avoidHighways: true).isRestricted)
        #expect(RoutePreferences(avoidTolls: true) != RoutePreferences(avoidHighways: true))
    }

    @Test func preferencesRoundTripThroughJSON() throws {
        let p = RoutePreferences(avoidTolls: true, avoidHighways: false)
        #expect(try JSONDecoder().decode(RoutePreferences.self, from: JSONEncoder().encode(p)) == p)
    }

    /// A conformer written before preferences existed is reached through the new form, with its own answer, for every preference.
    @Test func aRouterThatImplementsOnlyTheOldFormAnswersTheNewOne() async throws {
        let router = OldRouter()
        for preferences in [RoutePreferences.none, .init(avoidTolls: true), .init(avoidHighways: true), .init(avoidTolls: true, avoidHighways: true)] {
            let route = try await router.route(from: a, to: b, departing: departing, preferences: preferences)
            #expect(route.seconds == 700 && route.meters == 9_000 && route.departing == departing)
            let eta = try await router.eta(from: a, to: b, departing: departing, preferences: preferences)
            #expect(eta.seconds == 300 && eta.arrival == departing.addingTimeInterval(300))
        }
        #expect(router.counts.route == 4 && router.counts.eta == 4)
        // Through the protocol type, as the engine holds it.
        let held: any RoutingProvider = router
        #expect(try await held.route(from: a, to: b, departing: nil, preferences: .init(avoidTolls: true)).seconds == 700)
        #expect(router.counts.route == 5)
    }

    @Test func theOldCallStillCompilesAndIsAnsweredByTheOldMethod() async throws {
        let router = OldRouter()
        let held: any RoutingProvider = router
        #expect(try await held.route(from: a, to: b, departing: nil).seconds == 700)
        #expect(try await held.eta(from: a, to: b, departing: departing).seconds == 300)
        #expect(router.counts.route == 1 && router.counts.eta == 1)
    }

    /// A conformer that implements the new form is reached by it through the protocol type (the new form is a requirement, not an
    /// extension-only method), and its old form means "neither".
    @Test func aRouterThatHonoursPreferencesReceivesThem() async throws {
        let router = PreferringRouter()
        let held: any RoutingProvider = router
        let tolls = RoutePreferences(avoidTolls: true)
        let highways = RoutePreferences(avoidHighways: true)
        _ = try await held.route(from: a, to: b, departing: departing, preferences: tolls)
        _ = try await held.eta(from: a, to: b, departing: departing, preferences: highways)
        _ = try await held.route(from: a, to: b, departing: departing)
        _ = try await held.eta(from: a, to: b, departing: departing)
        #expect(router.preferences == [tolls, highways, .none, .none])
    }
}
