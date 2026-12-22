import Foundation
import Testing
import IterModel
@testable import IterFeatures

/// The container's one costs store (DESIGN R14-3; the lead's ruling of 18:09Z): a stored `let` the composition sets once, so two windows read the same
/// object, a live container has none, and nothing that needs the store is reachable there.
@MainActor
@Suite("The container's costs store") struct ContainerCostsStoreTests {
    static let render = "com.dwjames.iter.render"

    static func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "iter-coststore-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func aSampleInMemoryContainerHasExactlyOneStoreAndEveryReadIsTheSameObject() throws {
        let container = try AppContainer.live(options: LaunchOptions(inMemoryStore: true, sampleData: true), bundleID: Self.render, environment: [:])
        let first = try #require(container.costsStore, "a sample in-memory container has a costs store")
        let second = try #require(container.costsStore)
        #expect(first === second, "one container, one store: every read is the same object")
        // Two windows are two readers of the container: they get the same object.
        let windowA = container.costsStore, windowB = container.costsStore
        #expect(windowA === windowB && windowA === first)
        #expect(container.costsStore?.revision == first.revision)
    }

    @Test func everySampleCompositionHasOne() throws {
        #expect(try AppContainer.test().costsStore != nil, "AppContainer.test()")
        #expect(try AppContainer.sample().costsStore != nil, "AppContainer.sample()")
        let store = try #require(try AppContainer.test().costsStore)
        #expect(store.revision == 0, "a new store is empty")
    }

    @Test func aLiveContainerHasNoneSoNothingThatNeedsOneIsReachable() throws {
        let real = try Self.scratch().appending(path: "Real/Iter.store")   // never opened: only where the real folder would be
        let inMemoryLive = try AppContainer.live(options: LaunchOptions(inMemoryStore: true), bundleID: Self.render, environment: [:], realStoreURL: real)
        #expect(inMemoryLive.dataMode == .live)
        #expect(inMemoryLive.costsStore == nil, "live data, in memory")
        let store = try Self.scratch().appending(path: "Library/Iter.store")
        let onDisk = try AppContainer.live(options: LaunchOptions(storePath: store.path), bundleID: Self.render, environment: [:], realStoreURL: real)
        #expect(onDisk.costsStore == nil, "a library on disk: his typed prices would vanish at relaunch")
        let sampleOnDisk = try AppContainer.live(options: LaunchOptions(storePath: try Self.scratch().appending(path: "Library/Iter.store").path, sampleData: true),
                                                 bundleID: Self.render, environment: [:], realStoreURL: real)
        #expect(sampleOnDisk.dataMode == .sample && sampleOnDisk.costsStore == nil, "sample data over a library on disk is still a library on disk")
    }

    @Test func twoContainersHaveTwoStores() throws {
        let a = try AppContainer.test(), b = try AppContainer.test()
        #expect(a.costsStore !== b.costsStore)
    }

    // MARK: The navigator's Add Price move

    @Test func addPriceAsksOnceEachTimeAndNamesTheTrip() {
        let navigator = AppNavigator()
        let trip = UUID(), other = UUID()
        #expect(navigator.addPriceRequest == 0 && navigator.addPriceTrip == nil)
        navigator.addPrice(trip: trip)
        #expect(navigator.addPriceRequest == 1 && navigator.addPriceTrip == trip)
        navigator.addPrice(trip: other)
        #expect(navigator.addPriceRequest == 2 && navigator.addPriceTrip == other)
    }
}
