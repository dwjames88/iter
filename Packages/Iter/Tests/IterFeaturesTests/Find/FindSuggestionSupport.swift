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

/// A signal a test controls. A task that waits on it stays suspended until `open()`; `waiting` counts the tasks suspended on it now, which is
/// what a test waits for before opening it (so it never opens a gate nobody has reached). Cancelling a waiting task lets it go.
final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [UInt64: CheckedContinuation<Void, Never>] = [:]
    private var counter: UInt64 = 0

    var waiting: Int { lock.withLock { waiters.count } }

    func wait() async {
        let id = lock.withLock { () -> UInt64 in counter += 1; return counter }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.withLock { waiters[id] = continuation }
                // Cancelled before it was stored: the handler found nothing to resume, so let go here.
                if Task.isCancelled, let stored = lock.withLock({ waiters.removeValue(forKey: id) }) { stored.resume() }
            }
        } onCancel: {
            if let stored = lock.withLock({ waiters.removeValue(forKey: id) }) { stored.resume() }
        }
    }

    /// Lets every task waiting now go on. Tasks that arrive later wait for the next `open()`.
    func open() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in let all = Array(waiters.values); waiters = [:]; return all }
        for continuation in all { continuation.resume() }
    }
}

/// A one-way signal a test controls: once opened it stays open, so a task that arrives after `open()` goes straight on. Use it where the
/// test cannot know whether the other side has reached its wait yet (a source task the engine starts when it likes); use `Gate` where the
/// test waits for the other side to be waiting first.
final class Latch: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiters: [UInt64: CheckedContinuation<Void, Never>] = [:]
    private var counter: UInt64 = 0

    func wait() async {
        let id = lock.withLock { () -> UInt64 in counter += 1; return counter }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let goOn = lock.withLock { () -> Bool in
                    if isOpen || Task.isCancelled { return true }
                    waiters[id] = continuation
                    return false
                }
                if goOn { continuation.resume() }
            }
        } onCancel: {
            if let stored = lock.withLock({ waiters.removeValue(forKey: id) }) { stored.resume() }
        }
    }

    func open() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in isOpen = true; let all = Array(waiters.values); waiters = [:]; return all }
        for continuation in all { continuation.resume() }
    }
}
