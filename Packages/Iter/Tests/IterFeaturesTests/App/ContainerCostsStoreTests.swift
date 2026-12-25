import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// The container's one costs store (DESIGN R14-3; the lead's ruling of 18:09Z): a stored `let` the composition sets once, so two windows read the same
/// object, and every container over a library he keeps has the saved one, so what he types is there at the next launch.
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

    @Test func aContainerOverALibraryHeKeepsHasTheSavedStoreNotTheInMemoryOne() throws {
        let real = try Self.scratch().appending(path: "Real/Iter.store")   // never opened: only where the real folder would be
        let inMemoryLive = try AppContainer.live(options: LaunchOptions(inMemoryStore: true), bundleID: Self.render, environment: [:], realStoreURL: real)
        #expect(inMemoryLive.dataMode == .live)
        #expect(inMemoryLive.costsStore is LibraryCostsStore, "live data, in memory")
        let store = try Self.scratch().appending(path: "Library/Iter.store")
        let onDisk = try AppContainer.live(options: LaunchOptions(storePath: store.path), bundleID: Self.render, environment: [:], realStoreURL: real)
        #expect(onDisk.costsStore is LibraryCostsStore, "a library on disk: what he types is there at the next launch")
        let sampleOnDisk = try AppContainer.live(options: LaunchOptions(storePath: try Self.scratch().appending(path: "Library/Iter.store").path, sampleData: true),
                                                 bundleID: Self.render, environment: [:], realStoreURL: real)
        #expect(sampleOnDisk.dataMode == .sample && sampleOnDisk.costsStore is LibraryCostsStore,
                "sample data over a library on disk is still a library on disk")
        #expect(onDisk.costsStore === onDisk.costsStore && onDisk.costsStore !== inMemoryLive.costsStore, "one per container")
    }

    /// The point of the saved store: a live container opened twice on the same file gives back what the first one wrote, a price, a vehicle
    /// and a stay, and two containers never share a store.
    @Test func aLiveContainerOpenedTwiceOnOneFileGivesBackWhatWasWrittenAndTwoContainersNeverShareAStore() throws {
        let real = try Self.scratch().appending(path: "Real/Iter.store")
        let path = try Self.scratch().appending(path: "Library/Iter.store").path
        let options = LaunchOptions(storePath: path, sampleData: true)
        let typed = TypedPrice(milli: 3490, setAt: Date(timeIntervalSince1970: 1_800_000_000), grade: .regular)
        let van = Vehicle(name: "Van", kind: .gas, combinedMPG: 18)
        let tripID: UUID, stopID: UUID
        let firstStore: any CostsStoring
        do {
            let first = try AppContainer.live(options: options, bundleID: Self.render, environment: [:], realStoreURL: real)
            let costs = try #require(first.costsStore)
            firstStore = costs
            let place = first.library.places.createUserSpot(name: "Lodge", locality: "Whitefish, MT", coordinate: Coordinate(latitude: 48.4, longitude: -114.3),
                                                           timeZoneIdentifier: "America/Denver", category: .urban)
            let trip = first.library.trips.create(name: "Test Loop", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: 2)
            let stop = first.library.trips.addStop(place.value(), to: trip, day: 0)
            tripID = trip.id
            stopID = stop.id
            costs.setTripCosts(TripCostFields(gasPrice: typed), for: tripID, actionName: "Change Gas Price")
            costs.saveVehicle(van, makeDefault: true, actionName: CostsWords.addVehicle)
            costs.setStopCosts(StopCostFields(role: .lodging, stayNights: 2, stayTotalCents: 31_000, stayConfirmation: "WF-2231"), for: stopID, actionName: "Stay")
            first.library.flush()
        }
        let second = try AppContainer.live(options: options, bundleID: Self.render, environment: [:], realStoreURL: real)
        let costs = try #require(second.costsStore)
        #expect(costs !== firstStore, "a new container, a new store")
        #expect(costs.tripCosts(tripID).gasPrice == typed)
        #expect(costs.vehicles.map(\.vehicle) == [van] && costs.vehicles.first?.isDefault == true)
        #expect(costs.stopCosts(stopID) == StopCostFields(role: .lodging, stayNights: 2, stayTotalCents: 31_000, stayConfirmation: "WF-2231"))
        // Another library on disk knows none of it, and a write in one container is not in the other's store.
        let other = try AppContainer.live(options: LaunchOptions(storePath: try Self.scratch().appending(path: "Library/Iter.store").path, sampleData: true),
                                          bundleID: Self.render, environment: [:], realStoreURL: real)
        #expect(other.costsStore !== costs && other.costsStore?.vehicles.isEmpty == true && other.costsStore?.tripCosts(tripID) == .empty)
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
