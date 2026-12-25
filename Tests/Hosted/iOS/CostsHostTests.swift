import Foundation
import Testing
import IterFeatures
@testable import Iter

/// The EPA vehicle catalogue read from the app's code (E2's finding; ruling 19). A hosted iOS test runs in the xctest process with the app's
/// code loaded, not inside the app itself, so this proves the catalogue is found and read from the app's code on the simulator; it does not
/// read the resource bundle the installed app ships (the Mac suite does: its host is the app's own process). A sample, in-memory container makes
/// its one costs store (`container.costsStore`: the in-memory store for a sample container over memory, the saved one for every other).
@MainActor
@Suite("Costs host (iPhone)", .serialized) struct CostsHostTests {
    @Test func theCatalogueIsReadFromTheAppsCode() async throws {
        let container = try AppContainer.live(options: LaunchOptions(inMemoryStore: true, sampleData: true), bundleID: "com.dwjames.iter.render", environment: [:])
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

    @Test func theOneStoreIsTheContainersAndALiveContainerHasTheSavedOne() throws {
        let sample = try AppContainer.live(options: LaunchOptions(inMemoryStore: true, sampleData: true), bundleID: "com.dwjames.iter.render", environment: [:])
        let live = try AppContainer.live(options: LaunchOptions(inMemoryStore: true), bundleID: "com.dwjames.iter.render", environment: [:])
        #expect(sample.costsStore != nil && sample.costsStore === sample.costsStore, "two windows read one object")
        #expect(live.costsStore is LibraryCostsStore, "a live container has the saved store over its own library, so what he types is there at the next launch")
    }
}
