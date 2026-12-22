import Foundation
import Synchronization
import Testing
import IterModel
import IterSources
import IterStore
import IterDiscovery
import IterSourcesLive
@testable import IterFeatures

/// Waits (polling the main actor) until `condition` holds or `limit` passes. The limit is a bound, not a pace: it is long (2 minutes) because
/// another test can hold the main actor for many seconds, and a short limit would then fail a test whose signal simply has not been
/// delivered yet. A condition that holds returns at once.
@MainActor
func waitUntil(_ limit: Duration = .seconds(120), _ condition: @MainActor () -> Bool) async -> Bool {
    let end = ContinuousClock.now + limit
    while ContinuousClock.now < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

/// Waits for the model to apply work it started on the main actor that nothing can be awaited for: an event of the engine's stream
/// reaching the rows, a score answer coming back through an observation hop (`Task { @MainActor }` in `watchScores`, no handle). Yields
/// first, then 1 ms naps, until `condition` holds or the test is cancelled. No clock judges the wait: the 1 ms is a pace, and the only bound
/// is the test's `.timeLimit`, which cancels the test and so ends the loop. Every test that uses it carries `.timeLimit(.minutes(5))` (the
/// limit's own clock also counts the whole target's main-actor backlog, 12 to 13 seconds on the Mac today). `waitUntil` above is the
/// older bounded poll (120 s) the other Find tests still use. Shape of `costsEventually` (Costs/CostsTripModelSupport.swift) without its
/// 60 s deadline.
@MainActor
func untilApplied(_ condition: @MainActor () -> Bool) async -> Bool {
    var attempt = 0
    while !Task.isCancelled {
        if condition() { return true }
        if attempt < 40 { await Task.yield() } else { try? await Task.sleep(for: .milliseconds(1)) }
        attempt += 1
    }
    return condition()
}

/// Waits for the search the model started to end: its own `runTask`, which finishes when the engine's stream does, with the places and
/// statuses applied and the run finished (`finishRun`). No clock. A cancelled test (its time limit passed) cancels the run, which ends its
/// loop, so a gate nobody opened ends the wait instead of hanging it, and the test goes on to fail on what it reads.
@MainActor
func awaitRun(of model: FindModel) async {
    guard let run = model.runTask else { return }
    await withTaskCancellationHandler {
        await run.value
    } onCancel: {
        run.cancel()
    }
}

/// The model's monotonic clock (`FindConfiguration.monotonic`), moved only by the test: what makes a source "slow" is time passing on
/// the model's own clock, so a test sets the time instead of waiting for it. `rebuildChips()` (which the model's tick calls every 20 ms of
/// wall time) reads it again at once.
final class ManualUptime: @unchecked Sendable {
    private let seconds = Mutex<TimeInterval>(1000)
    func now() -> TimeInterval { seconds.withLock { $0 } }
    func advance(by delta: TimeInterval) { seconds.withLock { $0 += delta } }
}

/// The fixtures' sources with descriptors that time out after an hour. `DiscoveryConfiguration.timeout(for:)` is
/// `min(sourceTimeoutOverride, descriptor.timeout)` and the fixtures' descriptors say 20 s, so an override of 3600 s alone still ended a
/// gated or hanging source after 20 s of wall time: in a whole-target run, or while a simulator boots, the main actor is busy for longer
/// than that, and the engine's timeout judged the test (6-roles-IterFeaturesTests.log: Apple Maps timed out, `sources ["OpenStreetMap
/// (Overpass)"]`, 31 s). A test that gates a source builds its engine here, so the order is the test's and no timeout is in it.
enum PatientSources {
    static let hour: Duration = .seconds(3600)

    static var configuration: DiscoveryConfiguration {
        var config = FindFixtures.fastConfiguration
        config.sourceTimeoutOverride = hour
        return config
    }

    static var geocoder: FindFixtures.FixtureGeocoder {
        var g = FindFixtures.FixtureGeocoder()
        g.descriptor = FindFixtures.descriptor(.appleGeocoder, "Apple Maps", kinds: [.geocode], timeout: hour)
        return g
    }

    static var photos: FindFixtures.PhotoSource {
        var p = FindFixtures.PhotoSource()
        p.descriptor = FindFixtures.descriptor(FindFixtures.commons, "Wikimedia Commons", kinds: [.photoEvidence], timeout: hour)
        return p
    }

    static var gazetteerDescriptor: SourceDescriptor {
        FindFixtures.descriptor(FindFixtures.osm, "OpenStreetMap (Overpass)", kinds: [.gazetteer], timeout: hour)
    }

    static var placeSearchDescriptor: SourceDescriptor {
        FindFixtures.descriptor(.appleSearch, "Apple Maps", kinds: [.places], timeout: hour)
    }

    static func gazetteer(_ places: [PlaceCandidate] = FindFixtures.osmPlaces()) -> FindFixtures.Gazetteer {
        FindFixtures.Gazetteer(descriptor: gazetteerDescriptor, places: places)
    }

    static func placeSearch(_ places: [PlaceCandidate] = FindFixtures.mapKitPlaces()) -> FindFixtures.PlaceSearch {
        var p = FindFixtures.PlaceSearch(places: places)
        p.descriptor = placeSearchDescriptor
        return p
    }

    static func engine(gazetteer: any GazetteerProvider, placeSearch: any PlaceSearchProvider) -> DiscoveryEngine {
        DiscoveryEngine(providers: DiscoveryProviders(geocoders: [geocoder], gazetteers: [gazetteer], placeSearch: [placeSearch], photoEvidence: [photos]),
                        model: nil, clock: SystemSourceClock(), configuration: configuration)
    }
}

/// An OpenStreetMap-style gazetteer that answers only when the test lets it (`gate.open()`), and, unlike a `hangs` fixture, goes on when the
/// test is cancelled, so nothing sleeps for an hour behind a finished test.
struct GatedGazetteer: GazetteerProvider {
    var descriptor = PatientSources.gazetteerDescriptor
    var places = FindFixtures.osmPlaces()
    var gate: Latch
    func candidates(in area: DiscoveryArea, features: Set<FeatureKind>, limit: Int) async throws -> [PlaceCandidate] {
        await gate.wait()
        return places
    }
}

/// A runner the test drives by hand: each `run` hands back a stream the test feeds, and records the request.
final class ControlledRunner: DiscoveryRunning, @unchecked Sendable {
    private struct State {
        var requests: [DiscoveryRequest] = []
        var continuations: [AsyncStream<DiscoveryEvent>.Continuation] = []
    }
    private let state = Mutex(State())

    func run(_ request: DiscoveryRequest) -> AsyncStream<DiscoveryEvent> {
        let (stream, continuation) = AsyncStream<DiscoveryEvent>.makeStream()
        state.withLock { $0.requests.append(request); $0.continuations.append(continuation) }
        return stream
    }

    var requests: [DiscoveryRequest] { state.withLock { $0.requests } }
    func send(_ event: DiscoveryEvent, to run: Int) { _ = state.withLock { $0.continuations[run] }.yield(event) }
    func finish(_ run: Int) { state.withLock { $0.continuations[run] }.finish() }
}

/// The real engine, counting how many searches went to it.
final class CountingRunner: DiscoveryRunning, @unchecked Sendable {
    let engine: DiscoveryEngine
    private let count = Mutex(0)
    init(_ engine: DiscoveryEngine) { self.engine = engine }
    var runs: Int { count.withLock { $0 } }
    func run(_ request: DiscoveryRequest) -> AsyncStream<DiscoveryEvent> {
        count.withLock { $0 += 1 }
        return engine.run(request)
    }
}

@MainActor
struct Rig {
    let library: LibraryStore
    let undo = UndoManager()
    let preferences = Preferences.ephemeral()
    let routing: any RoutingProvider
    let model: FindModel
    let runner: any DiscoveryRunning

    static let fastFind = FindConfiguration(slowAfter: .milliseconds(150), tick: .milliseconds(20), driveTimeCount: 10, driveTimeConcurrency: 2,
                                            lookupTimeout: .seconds(2))

    init(runner: (any DiscoveryRunning)? = nil, location: Coordinate? = FindFixtures.moab, routing: any RoutingProvider = FindFixtures.Routing(),
         placeSearch: any PlaceSearchProvider = FindFixtures.PlaceSearch(), geocoder: any IterSources.Geocoder = FindFixtures.FixtureGeocoder(),
         streetLevel: (any StreetLevelImageryProvider)? = FindFixtures.StreetLevel(coveredNear: FindFixtures.mesaArch),
         configuration: FindConfiguration = Rig.fastFind, undoable: Bool = false, scores: (any FindScoreSource)? = nil,
         now: @escaping @Sendable () -> Date = { FindFixtures.retrievedAt }, completer: (any SearchCompleting)? = nil,
         recents: RecentSearches? = nil, classic: Bool = false) throws {
        library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer())
        undo.groupsByEvent = false
        if undoable { library.undoManager = undo }
        library.actionName = { $0.rawValue }
        self.routing = routing
        let used = runner ?? FindFixtures.engine()
        self.runner = used
        let provider: any LocationProviding = location.map { FixedLocationProvider($0) as any LocationProviding } ?? InertLocationProvider()
        model = FindModel(discovery: used, placeSearch: placeSearch, geocoder: geocoder, routing: routing, streetLevel: streetLevel,
                          magnetic: WorldMagneticModelProvider(), gridReference: MGRSProvider(), library: library, preferences: preferences,
                          location: provider, now: now, configuration: configuration, scores: scores, completer: completer, recents: recents)
        // The bounded wait of the sort never passes by itself in a test: the order is set when what it needs has arrived, or when a test
        // lets the wait pass through `sortSettleDelay`. Nothing here depends on how long a test takes.
        model.sortSettleWait = .seconds(3600)
        // The old screens' rules: the engine's order and each place's own window (the Maps-style Results are the default).
        if classic {
            model.sort = nil
            model.scoreTarget = .next
        }
    }

    /// One user action = one undo group (the app gets this from the run loop).
    func act<T>(_ body: () -> T) -> T {
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping() }
        return body()
    }

    func search() async {
        model.text = FindFixtures.query
        model.askIter()
        _ = await waitUntil { model.phase == .finished }
    }
}
