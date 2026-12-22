import Foundation
import Testing
import IterGo
import IterGoActivity
import IterModel
import IterSources

// Part A of the route preferences (DESIGN.md R12-1): Go's routing calls carry what the refresher was given. Nothing here reads a
// trip; the engine hands over the preferences it was built with.

/// Records, for every call, whether it was a route or an ETA and the preferences it carried. The old forms are answered as
/// "neither", as a router that honours preferences does.
private final class RecordingRouting: RoutingProvider, @unchecked Sendable {
    struct Call: Equatable, Sendable {
        var isRoute: Bool
        var preferences: RoutePreferences
    }

    let descriptor = SourceCatalogue.appleDirections
    private let lock = NSLock()
    private var recorded: [Call] = []
    var calls: [Call] { lock.withLock { recorded } }

    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
        try await route(from: from, to: to, departing: departing, preferences: .none)
    }

    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA {
        try await eta(from: from, to: to, departing: departing, preferences: .none)
    }

    func route(from: Coordinate, to: Coordinate, departing: Date?, preferences: RoutePreferences) async throws -> Route {
        lock.withLock { recorded.append(Call(isRoute: true, preferences: preferences)) }
        return Route(path: [from, to], seconds: 600, meters: 10_000, departing: departing)
    }

    func eta(from: Coordinate, to: Coordinate, departing: Date, preferences: RoutePreferences) async throws -> ETA {
        lock.withLock { recorded.append(Call(isRoute: false, preferences: preferences)) }
        return ETA(seconds: 600, arrival: departing.addingTimeInterval(600), departing: departing)
    }
}

private let t0 = Date(timeIntervalSince1970: 2_000_000)
private let origin = Coordinate(latitude: 36, longitude: -118)
private let stopA = (id: UUID(), coordinate: Coordinate(latitude: 36.5, longitude: -118.5))
private let driving = ETARefreshContext(phase: .driving)
private func fix() -> LocationFix { LocationFix(coordinate: origin, accuracyM: 5, timestamp: t0) }

@MainActor
@Suite("Go, route preferences")
struct GoRoutePreferencesTests {
    @Test func theRefresherAsksWithWhatItWasGiven() async {
        let both = RoutePreferences(avoidTolls: true, avoidHighways: true)
        let clock = ManualClock(t0), router = RecordingRouting()
        let refresher = ETARefresher(routing: router, clock: clock, preferences: both)
        #expect(refresher.preferences == both)
        #expect(refresher.forceRefresh(from: fix(), to: stopA, context: driving))
        await refresher.settle()
        #expect(refresher.requestRoute(from: fix(), to: stopA, context: driving))
        await refresher.settle()
        clock.advance(by: 600)
        #expect(refresher.refreshIfDue(from: fix(), to: stopA, context: driving))
        await refresher.settle()
        #expect(router.calls == [.init(isRoute: false, preferences: both), .init(isRoute: true, preferences: both),
                                 .init(isRoute: false, preferences: both)])
    }

    @Test func givenNothingTheRefresherAsksForNeither() async {
        let clock = ManualClock(t0), router = RecordingRouting()
        let refresher = ETARefresher(routing: router, clock: clock)
        #expect(refresher.preferences == .none)
        #expect(refresher.forceRefresh(from: fix(), to: stopA, context: driving))
        await refresher.settle()
        #expect(refresher.requestRoute(from: fix(), to: stopA, context: driving))
        await refresher.settle()
        #expect(router.calls == [.init(isRoute: false, preferences: .none), .init(isRoute: true, preferences: .none)])
    }

    /// A change takes effect on the next call: the request already made keeps what it was made with.
    @Test func aChangeOfPreferencesTakesEffectOnTheNextCall() async {
        let clock = ManualClock(t0), router = RecordingRouting()
        let refresher = ETARefresher(routing: router, clock: clock)
        #expect(refresher.forceRefresh(from: fix(), to: stopA, context: driving))
        await refresher.settle()
        refresher.preferences = RoutePreferences(avoidHighways: true)
        clock.advance(by: 600)
        #expect(refresher.refreshIfDue(from: fix(), to: stopA, context: driving))
        await refresher.settle()
        refresher.preferences = .none
        clock.advance(by: 600)
        #expect(refresher.refreshIfDue(from: fix(), to: stopA, context: driving))
        await refresher.settle()
        #expect(router.calls.map(\.preferences) == [.none, RoutePreferences(avoidHighways: true), .none])
    }

    /// The engine builds its refresher from what it is given, so every routing call of a run carries it.
    @Test func theEngineHandsItsPreferencesToTheRouter() async {
        let preferences = RoutePreferences(avoidTolls: true)
        let world = SimWorld([SimStopSpec(name: "S1", eastKm: 50, session: .goldenMorning, window: (10, 11))])
        let clock = ManualClock(simH(6)), router = RecordingRouting()
        let engine = GoEngine(GoEngineDependencies(
            clock: clock, routing: router, conditions: SimConditions(clock: clock, world: world),
            location: ScriptedLocation(clock: clock, authorization: .whenInUse), notifications: FakeNotificationScheduler(),
            activity: FakeLiveActivityController(clock: { clock.now }), snapshotStore: InMemorySnapshotStore(),
            widgetReloader: FakeWidgetReloader(), persistence: InMemoryRunPersistence(), engineState: InMemoryEngineStateStore(),
            power: FixedPower(), background: FakeBackgroundScheduler()), routePreferences: preferences)
        await engine.start(world.input, at: nil, alreadyThere: false)
        await engine.perform(.leaveNow)
        for _ in 0..<20 where router.calls.isEmpty {
            clock.advance(by: 60)
            await engine.ingest(.fix(LocationFix(coordinate: world.home.coordinate, accuracyM: 5, timestamp: clock.now)))
            await engine.tick()
            await engine.settle()
        }
        engine.stop()
        #expect(!router.calls.isEmpty, "the engine made no routing call in 20 minutes of driving")
        #expect(router.calls.allSatisfy { $0.preferences == preferences })
    }

    @Test func anEngineBuiltWithoutPreferencesAsksForNeither() async {
        let world = SimWorld([SimStopSpec(name: "S1", eastKm: 50, session: .goldenMorning, window: (10, 11))])
        let clock = ManualClock(simH(6)), router = RecordingRouting()
        let engine = GoEngine(GoEngineDependencies(
            clock: clock, routing: router, conditions: SimConditions(clock: clock, world: world),
            location: ScriptedLocation(clock: clock, authorization: .whenInUse), notifications: FakeNotificationScheduler(),
            activity: FakeLiveActivityController(clock: { clock.now }), snapshotStore: InMemorySnapshotStore(),
            widgetReloader: FakeWidgetReloader(), persistence: InMemoryRunPersistence(), engineState: InMemoryEngineStateStore(),
            power: FixedPower(), background: FakeBackgroundScheduler()))
        await engine.start(world.input, at: nil, alreadyThere: false)
        await engine.perform(.leaveNow)
        for _ in 0..<20 where router.calls.isEmpty {
            clock.advance(by: 60)
            await engine.ingest(.fix(LocationFix(coordinate: world.home.coordinate, accuracyM: 5, timestamp: clock.now)))
            await engine.tick()
            await engine.settle()
        }
        engine.stop()
        #expect(!router.calls.isEmpty, "the engine made no routing call in 20 minutes of driving")
        #expect(router.calls.allSatisfy { $0.preferences == .none })
    }
}
