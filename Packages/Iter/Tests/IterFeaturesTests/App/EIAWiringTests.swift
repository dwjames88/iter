import Foundation
import Testing
import Synchronization
import IterCosts
import IterModel
import IterSources
import IterSourcesLive
@testable import IterFeatures

/// How the container holds EIA's weekly fuel prices (DESIGN 6.6, R9-1 to R9-4, E26): the provider is built once, in the live container,
/// while its source is switched on; the sample container never builds one; the state outlines are read at the container's start. Nothing
/// here asks the network: a provider is built, never asked (the stub below answers the one test that asks it).
@MainActor
@Suite("EIA wiring") struct EIAWiringTests {
    static let render = "com.dwjames.iter.render"

    /// A live container over memory, reading `preferences` (nil: its own throwaway ones) and reporting each start of the outline read.
    static func live(preferences: Preferences? = nil, sampleData: Bool = false,
                     warmOutlines: @escaping @Sendable () throws -> Void = {}) throws -> AppContainer {
        try AppContainer.composeLive(options: LaunchOptions(inMemoryStore: true, sampleData: sampleData), bundleID: render, environment: [:],
                                     realStoreURL: FileManager.default.temporaryDirectory.appending(path: "EIAWiring-never-opened/Iter.store"),
                                     appVersion: nil, now: nil, preferences: preferences, warmOutlines: warmOutlines)
    }

    static func provider(of regional: RegionalPrices) -> (any FuelPriceProviding)? {
        if case .live(let provider) = regional { provider } else { nil }
    }

    static func seeded(_ regional: RegionalPrices) -> [RegionalAverage]? {
        if case .seeded(let averages) = regional { averages } else { nil }
    }

    static func isOff(_ regional: RegionalPrices) -> Bool {
        if case .off = regional { true } else { false }
    }

    // MARK: Item 1: what the container holds

    /// X12: EIA Rocky Mountain, regular, $3.098, the week of Mon, Jun 7, 2027, published Tue, Jun 8 (seeded, not a figure EIA published).
    private func expectTheSeededWeek(_ container: AppContainer, _ label: String) throws {
        let averages = try #require(Self.seeded(container.regionalPrices), "\(label) holds a seeded week")
        #expect(averages.count == 1, "\(label)")
        let week = try #require(averages.first)
        #expect(week.area == .padd4, "\(label)")
        #expect(week.grade == .regular, "\(label)")
        #expect(week.priceMilli == 3098, "\(label)")
        #expect(ISO8601DateFormatter().string(from: week.week) == "2027-06-07T00:00:00Z", "\(label)")
        #expect(week.published.map { ISO8601DateFormatter().string(from: $0) } == "2027-06-08T00:00:00Z", "\(label)")
        #expect(Self.provider(of: container.regionalPrices) == nil, "\(label) builds no provider")
        #expect(week == CostsPreviewData.montana().seededAverage, "\(label) is the Montana sample's week")
    }

    @Test func aSampleContainerHoldsTheSeededWeekAndNoProvider() throws {
        // Every way to make one: the test and previews' composition, the rig's, and the app's with the sample switch.
        try expectTheSeededWeek(AppContainer.test(), "AppContainer.test()")
        try expectTheSeededWeek(AppContainer.sample(), "AppContainer.sample()")
        try expectTheSeededWeek(AppContainer.live(options: LaunchOptions(inMemoryStore: true, sampleData: true), bundleID: Self.render, environment: [:]),
                                "live with -IterSampleDataEnabled YES")
    }

    @Test func aSampleContainerWithTheSwitchOnStillBuildsNoProvider() throws {
        // The sample composition never reads the switch for a provider: nothing is fetched, whatever Settings says.
        try withScratchDefaults { defaults in
            let container = try Self.live(preferences: Preferences(defaults: defaults), sampleData: true)
            try expectTheSeededWeek(container, "a sample container with EIA's switch on")
        }
    }

    @Test func aLiveContainerWithDefaultSettingsHoldsTheProvider() throws {
        let container = try AppContainer.live(options: LaunchOptions(inMemoryStore: true), bundleID: Self.render, environment: [:])
        let provider = try #require(Self.provider(of: container.regionalPrices), "a live container holds EIA's provider by default")
        #expect(provider is EIAFuelPriceProvider)
        #expect(Self.seeded(container.regionalPrices) == nil)
    }

    @Test func aLiveContainerWithTheSourceDisabledHoldsNothing() throws {
        try withScratchDefaults { defaults in
            let preferences = Preferences(defaults: defaults)
            preferences.disabledSources.insert(.eiaRetailFuel)
            let container = try Self.live(preferences: preferences)
            #expect(Self.isOff(container.regionalPrices), "EIA switched off: .off, and no provider")
        }
        // Switching a different source off leaves EIA's provider in place.
        try withScratchDefaults { defaults in
            let other = Preferences(defaults: defaults)
            other.disabledSources.insert(.osmOverpass)
            let container = try Self.live(preferences: other)
            #expect(Self.provider(of: container.regionalPrices) != nil)
        }
    }

    /// R13-11: Settings ▸ Sources & Credits' EIA switch is `SettingsModel.setSource(.eiaRetailFuel, enabled:)`, which writes
    /// `Preferences.disabledSources` under the defaults key `IterDisabledSources`; the container reads that same set when it is built.
    /// So the stored state and what the next container holds agree in both positions, and a running container keeps what it was built with.
    @Test func theSettingsSwitchAndTheContainerAgreeInBothPositions() throws {
        #expect(Preferences.Keys.disabledSources == "IterDisabledSources")
        try withScratchDefaults { defaults in
            func stored() -> [String] { defaults.stringArray(forKey: "IterDisabledSources") ?? [] }

            // As the owner finds it: nothing stored, the switch on.
            let first = try Self.live(preferences: Preferences(defaults: defaults))
            #expect(stored() == [])
            #expect(Self.provider(of: first.regionalPrices) != nil)
            let row = try #require(first.settingsModel().rows.first { $0.id == .eiaRetailFuel }, "Sources & Credits lists EIA")
            #expect(row.isToggleable)
            #expect(row.toggleTiming == .nextLaunch, "its row says: applies the next time Iter opens")
            #expect(row.isOn)

            // He switches it off in Settings: the stored state says so, and the running container keeps its provider until the next launch.
            first.settingsModel().setSource(.eiaRetailFuel, enabled: false)
            #expect(stored() == [SourceID.eiaRetailFuel.rawValue])
            #expect(first.settingsModel().rows.first { $0.id == .eiaRetailFuel }?.isOn == false)
            #expect(Self.provider(of: first.regionalPrices) != nil, "applies the next time Iter opens")

            // The next launch reads that state: off.
            let second = try Self.live(preferences: Preferences(defaults: defaults))
            #expect(Self.isOff(second.regionalPrices))

            // He switches it back on: stored state empty, the launch after that holds the provider again.
            second.settingsModel().setSource(.eiaRetailFuel, enabled: true)
            #expect(stored() == [])
            #expect(Self.isOff(second.regionalPrices), "applies the next time Iter opens")
            let third = try Self.live(preferences: Preferences(defaults: defaults))
            #expect(Self.provider(of: third.regionalPrices) != nil)
        }
    }

    /// The provider is made on the `http` and `cache` it is given (the container's own), and a disabled source makes none.
    @Test func theProviderIsBuiltOnTheGivenClientAndCache() async throws {
        let http = RecordingHTTP()
        let regional = LiveServices.regionalPrices(settings: SourceSettings(), http: http, cache: InMemoryBlobCache())
        let provider = try #require(Self.provider(of: regional))
        #expect(http.requests.isEmpty, "building the provider asks nothing")
        _ = await provider.prices(for: .regular)
        let sent = http.requests
        #expect(sent.count == 1)
        #expect(sent.first?.url == EIAFuelPriceProvider.url(for: .regular))
        #expect(sent.first?.source == .eiaRetailFuel)
        #expect(sent.first?.policy == SourceCatalogue.eiaRetailFuel.policy, "the request carries the descriptor's policy, so the client can apply its cap")

        let silent = RecordingHTTP()
        let off = LiveServices.regionalPrices(settings: SourceSettings(disabled: [.eiaRetailFuel]), http: silent, cache: InMemoryBlobCache())
        #expect(Self.isOff(off))
        #expect(silent.requests.isEmpty)
    }

    // MARK: Item 2: the pin (E26, R9-3)

    /// The provider the container builds runs on EIA's catalogue entry, and that entry carries the response cap and no retries, so the
    /// provider never runs in the app without them. `maxBodyBytes: 131_072` is the trip-costs team's registration follow-up (TC5, G8);
    /// until it is on `rebuild` this test fails on its `maxBodyBytes` line, which is its job.
    @Test func theProviderTheContainerBuildsCarriesEIAsRequestPolicy() throws {
        let container = try AppContainer.live(options: LaunchOptions(inMemoryStore: true), bundleID: Self.render, environment: [:])
        let provider = try #require(Self.provider(of: container.regionalPrices))
        #expect(provider.descriptor == SourceCatalogue.eiaRetailFuel)
        #expect(provider.descriptor.id == .eiaRetailFuel)
        #expect(provider.descriptor.policy.maxBodyBytes == 131_072, "EIA's descriptor caps a response at 128 KiB (E26)")
        #expect(provider.descriptor.policy.maxRetries == 0, "one attempt is one request (6.6): no automatic retry")
    }

    // MARK: Item 3: the outline table is read at the container's start

    private struct Warm: Sendable { let onMainThread: Bool, priority: TaskPriority }

    /// The first report from the read the container's start scheduled, or nil if none comes within `seconds`.
    private func firstWarm(_ stream: AsyncStream<Warm>, within seconds: Double = 30) async -> Warm? {
        await withTaskGroup(of: Warm?.self) { group in
            group.addTask { var iterator = stream.makeAsyncIterator(); return await iterator.next() }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    @Test func theContainersStartSchedulesOneReadOffTheMainActor() async throws {
        for sampleData in [false, true] {
            let (stream, reports) = AsyncStream.makeStream(of: Warm.self)
            let calls = Mutex(0)
            let container = try Self.live(sampleData: sampleData, warmOutlines: {
                calls.withLock { $0 += 1 }
                reports.yield(Warm(onMainThread: Thread.isMainThread, priority: Task.currentPriority))
            })
            let warm = try #require(await firstWarm(stream), "the start of a \(sampleData ? "sample" : "live") container reads the table")
            #expect(!warm.onMainThread, "never on the main actor")
            #expect(warm.priority == .utility)
            #expect(calls.withLock { $0 } == 1, "once")
            _ = container
        }
    }

    @Test func aTableThatCannotBeReadIsNotFatal() async throws {
        let (stream, reports) = AsyncStream.makeStream(of: Warm.self)
        let container = try Self.live(warmOutlines: {
            reports.yield(Warm(onMainThread: Thread.isMainThread, priority: Task.currentPriority))
            throw StateOutlinesError.missing
        })
        _ = try #require(await firstWarm(stream), "the read ran, and threw")
        // The container is whole: nothing was surfaced, and the cost models still start.
        #expect(Self.provider(of: container.regionalPrices) != nil)
        #expect(container.dataMode == .live)
    }

    @Test func theAppsReadOfTheTableIsTheBundledTablesFirstRead() throws {
        // The hook a real start schedules throws only when the bundled table cannot be read.
        try AppContainer.warmStateOutlines()
        #expect(try StateOutlines.stateCode(latitude: 46.8721, longitude: -113.9940) == "MT")
    }
}

/// A fresh defaults suite for one test, emptied when the body ends (the standard defaults are never touched).
@MainActor private func withScratchDefaults<T>(_ body: (UserDefaults) throws -> T) throws -> T {
    let name = "iter.eiawiring.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defaults.removePersistentDomain(forName: name)
    defer { defaults.removePersistentDomain(forName: name) }
    return try body(defaults)
}

/// An HTTP client that answers every request with an empty 200 and keeps what it was asked.
private final class RecordingHTTP: HTTPClient {
    private let seen = Mutex<[SourceRequest]>([])
    var requests: [SourceRequest] { seen.withLock { $0 } }

    func send(_ request: SourceRequest) async throws -> SourceResponse {
        seen.withLock { $0.append(request) }
        return SourceResponse(status: 200, body: Data(), url: request.url, receivedAt: Date(timeIntervalSince1970: 0))
    }
}
