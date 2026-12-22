import Foundation
import Testing
import IterFeatures
@testable import Iter

/// The EPA vehicle catalogue read inside the app (E2's finding; ruling 19): the Mac host is the app's own process with its resource bundles,
/// so the bundled year files are found where the shipped app keeps them. A sample, in-memory container makes its one costs store (a live container has none: `container.costsStore` is nil outside a sample in-memory container).
@MainActor
@Suite("Costs host (Mac)", .serialized) struct CostsHostTests {
    @Test func theCatalogueIsReadInsideTheApp() async throws {
        let container = try AppContainer.live(options: LaunchOptions(inMemoryStore: true, sampleData: true), bundleID: Snapshot.renderBundleID, environment: [:])
        let store = try #require(container.costsStore, "a sample in-memory container has a costs store")
        let picker = try #require(container.makeVehiclePickerModel(store: store, undoManager: nil))
        await picker.open()
        #expect(picker.failure == nil && !picker.years.isEmpty, "the years came from the bundled catalogue")
        await picker.choose(year: 2023)
        #expect(picker.makes.contains("Toyota"))
        await picker.choose(make: "Toyota")
        #expect(picker.models.contains("Camry LE/SE"))
        await picker.choose(model: "Camry LE/SE")
        #expect(picker.failure == nil)
        #expect(picker.trims.map(\.id) == [45724, 47513], "the 2023 Toyota Camry LE/SE, EPA record 45724, is among the trims")
        #expect(picker.trims.first?.detail == "28 city · 39 highway · 32 combined · Regular")
    }

    @Test func theOneStoreIsTheContainersAndALiveContainerHasNone() throws {
        let sample = try AppContainer.live(options: LaunchOptions(inMemoryStore: true, sampleData: true), bundleID: Snapshot.renderBundleID, environment: [:])
        let live = try AppContainer.live(options: LaunchOptions(inMemoryStore: true), bundleID: Snapshot.renderBundleID, environment: [:])
        #expect(sample.costsStore != nil && sample.costsStore === sample.costsStore, "two windows read one object")
        #expect(live.costsStore == nil, "a live container has none, so nothing that needs it is reachable there")
    }

    @Test func theHostsOwnLaunchHasNoStoreBecauseItIsLive() async throws {
        await MacLaunch.gate.settled()
        let container = try #require(MacLaunch.gate.ready?.container, "the host's own launch, in memory")
        #expect(container.dataMode == .live && container.costsStore == nil)
    }
}
