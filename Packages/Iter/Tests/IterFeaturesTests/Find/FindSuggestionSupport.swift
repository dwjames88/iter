import Foundation
import Synchronization
import IterModel
import IterSources
@testable import IterFeatures

/// A completer the test drives by hand: it records every `update`, publishes lists and availability when told, and resolves from a
/// script. `FakeCompleter.failing` is the failing fake of DESIGN.md 2.2: it reports `.unavailable` instead of answering.
@MainActor
final class FakeCompleter: SearchCompleting {
    let results: AsyncStream<[SearchCompletion]>
    let availability: AsyncStream<CompletionAvailability>
    private let resultsIn: AsyncStream<[SearchCompletion]>.Continuation
    private let availabilityIn: AsyncStream<CompletionAvailability>.Continuation
    private(set) var updates: [(fragment: String, region: GeoRegion?)] = []
    private(set) var resolveCalls: [SearchCompletion] = []
    var resolved: [Place] = []
    var resolveError: (any Error)?
    /// When set, every `update` also reports this (a failing or throttled completer).
    var failsWith: CompletionAvailability.Reason?

    init() {
        (results, resultsIn) = AsyncStream.makeStream(of: [SearchCompletion].self, bufferingPolicy: .bufferingNewest(1))
        (availability, availabilityIn) = AsyncStream.makeStream(of: CompletionAvailability.self, bufferingPolicy: .bufferingNewest(1))
    }

    func update(fragment: String, region: GeoRegion?) {
        updates.append((fragment, region))
        if let failsWith { availabilityIn.yield(.unavailable(failsWith)) }
    }

    func resolve(_ completion: SearchCompletion) async throws -> [Place] {
        resolveCalls.append(completion)
        if let resolveError { throw resolveError }
        return resolved
    }

    func publish(_ list: [SearchCompletion]) { resultsIn.yield(list) }
    func report(_ state: CompletionAvailability) { availabilityIn.yield(state) }
}

/// A conformer that does not mention `availability` at all: what every completer written before the signal looks like.
@MainActor
final class SilentCompleter: SearchCompleting {
    let results = AsyncStream<[SearchCompletion]> { $0.finish() }
    func update(fragment: String, region: GeoRegion?) {}
    func resolve(_ completion: SearchCompletion) async throws -> [Place] { [] }
}

/// A router that records which of its two calls were made. `eta` fails the test that reaches it: Find asks for the whole route.
final class StrictRouting: RoutingProvider, Sendable {
    let descriptor = FindFixtures.descriptor(.appleDirections, "Apple Maps Directions", kinds: [.routing, .eta])
    private struct Calls { var routes: [Coordinate] = []; var etas = 0 }
    private let calls = Mutex(Calls())
    private let answer: @Sendable (Coordinate, Coordinate) -> Route?

    init(answer: @escaping @Sendable (Coordinate, Coordinate) -> Route?) { self.answer = answer }

    var routeDestinations: [Coordinate] { calls.withLock { $0.routes } }
    var etaCalls: Int { calls.withLock { $0.etas } }

    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
        calls.withLock { $0.routes.append(to) }
        guard let route = answer(from, to) else { throw SourceError.noSource }
        return route
    }

    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA {
        calls.withLock { $0.etas += 1 }
        throw SourceError.noSource
    }
}

/// A clock a test moves by hand; reads are safe from any thread.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ start: Date) { current = start }
    var now: Date { lock.lock(); defer { lock.unlock() }; return current }
    func set(_ date: Date) { lock.lock(); current = date; lock.unlock() }
    var reader: @Sendable () -> Date { { [self] in now } }
}
