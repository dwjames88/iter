import Foundation
import Testing
@testable import IterFeatures
import IterModel
@testable import IterScreens

/// The window's cost models over the container's one store (item 1): one cost model per open trip, made with the window's undo manager and attached
/// to the trip's build model before it opens; two windows share the store and nothing else; a trip that closes lets its model go.
@MainActor
@Suite("Panel costs host") struct PanelRoutesCostsTests {
    /// One user action as one undo group, as the run loop makes it in the app (`groupsByEvent` is off in these tests).
    static func step(_ manager: UndoManager, _ body: () -> Void) {
        manager.beginUndoGrouping()
        body()
        manager.endUndoGrouping()
    }

    static func manager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        return manager
    }

    /// A second window on the fixture's container: its own navigator and models.
    static func secondWindow(of f: PanelFixture) -> PanelModels {
        PanelModels(container: f.container, navigator: AppNavigator(), find: f.container.makeFindModel(configuration: PanelFixture.fast), deviceZone: PanelFixture.denver)
    }

    // MARK: Made per open trip, attached before it opens

    @Test func aTripGetsOneCostModelAttachedBeforeTheTripOpens() throws {
        let f = try PanelFixture()
        let id = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: id)
        let costs = try #require(f.models.costsModel(for: id), "a sample in-memory container has a store, so the trip has a cost model")
        #expect(!build.isOpen, "attached before open()")
        #expect(build.costsModel === costs, "the build model plans with this window's cost model")
        #expect(f.models.buildModel(for: id) === build && f.models.costsModel(for: id) === costs, "asking again makes nothing new")
        #expect(costs.store === f.container.costsStore, "over the container's one store")
    }

    @Test func aLiveContainerMakesNoneAndAttachesNothing() throws {
        let container = try AppContainer.live(options: LaunchOptions(arguments: ["-IterInMemoryStore", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                                                                                   "-IterNow", "2026-12-07T18:20:00-07:00"]),
                                              bundleID: "com.dwjames.iter.render", environment: [:]).replacingCostsStore(with: nil)
        #expect(container.dataMode == .live && container.costsStore == nil)
        let models = PanelModels(container: container, navigator: AppNavigator(), deviceZone: PanelFixture.denver)
        let trip = try #require(models.library.trips.first)
        let build = models.buildModel(for: trip.id)
        #expect(models.costsModel(for: trip.id) == nil, "no store, no cost model")
        #expect(models.showsCosts(for: trip.id) == nil)
        #expect(build.costsStore == nil && build.costsModel == nil, "nothing attached: the plan is as it was before the costs")
    }

    // MARK: Two windows

    @Test func twoWindowsShareTheStoreAndEachHasItsOwnModel() throws {
        let f = try PanelFixture()
        let id = try #require(f.canyonCountry).id
        let other = Self.secondWindow(of: f)
        let mine = try #require(f.models.costsModel(for: id)), theirs = try #require(other.costsModel(for: id))
        #expect(mine !== theirs, "each window has its own model of the trip")
        #expect(mine.store === theirs.store && mine.store === f.container.costsStore, "and both read the one store")
        #expect(mine.setYourPrice("3.25") == .saved)
        #expect(f.container.costsStore?.tripCosts(id).gasPrice?.milli == 3250, "a write in one window is in the store the other reads")
    }

    @Test func aCostEditInOneWindowIsNotOnTheOthersUndo() throws {
        let f = try PanelFixture()
        let id = try #require(f.canyonCountry).id
        let other = Self.secondWindow(of: f)
        let managerA = Self.manager(), managerB = Self.manager()
        f.models.undoManager = managerA
        other.undoManager = managerB
        let a = try #require(f.models.costsModel(for: id)), b = try #require(other.costsModel(for: id))
        #expect(a.undoManager === managerA && b.undoManager === managerB)
        Self.step(managerA) { _ = a.setYourPrice("3.25") }
        #expect(managerA.canUndo, "the edit is on its own window's Undo")
        #expect(!managerB.canUndo, "and not on the other window's")
        Self.step(managerB) { _ = b.setYourPrice("3.40") }
        #expect(managerB.canUndo, "B's edit is on B's Undo")
        managerB.undo()
        #expect(f.container.costsStore?.tripCosts(id).gasPrice?.milli == 3250, "B's Undo took back B's edit only: A's price is back")
        #expect(managerA.canUndo, "and A's edit is still on A's own Undo")
        managerA.undo()
        #expect(f.container.costsStore?.tripCosts(id).gasPrice == nil, "A's Undo takes back A's")
    }

    @Test func theWindowsManagerReachesModelsMadeBeforeItArrivedAndAfter() throws {
        let f = try PanelFixture()
        let id = try #require(f.canyonCountry).id
        let before = try #require(f.models.costsModel(for: id))
        #expect(before.undoManager == nil, "made before the window had a manager")
        let manager = Self.manager()
        f.models.undoManager = manager
        #expect(before.undoManager === manager, "it takes the window's as soon as it arrives")
        let trip = try #require(f.models.library.trips.first { $0.id != id })
        #expect(try #require(f.models.costsModel(for: trip.id)).undoManager === manager, "and a model made after has it from the start")
    }

    // MARK: Closing

    @Test func closingTheTripDetachesAndClosesItsModel() throws {
        let f = try PanelFixture()
        let id = try #require(f.canyonCountry).id
        f.navigator.showTrip(id)
        let build = f.models.buildModel(for: id)
        weak var probe = try #require(f.models.showsCosts(for: id))
        #expect(probe?.isOpen == true, "open while a screen shows its figures")
        f.navigator.closeTrip()
        #expect(f.models.costs[id] == nil, "the window let go of it")
        #expect(probe == nil, "nothing else holds it: closed and gone")
        #expect(build.costsModel == nil, "the build model is detached from it (it held it weakly)")
        // Opening the trip again makes a new one and attaches it.
        f.navigator.showTrip(id)
        _ = f.models.buildModel(for: id)
        let again = try #require(f.models.costsModel(for: id))
        #expect(build.costsModel === again, "attached again before the trip opens")
    }

    @Test func openingAnotherTripClosesTheFirstOnesModel() throws {
        let f = try PanelFixture()
        let first = try #require(f.canyonCountry).id
        let second = try #require(f.models.library.trips.first { $0.id != first }).id
        f.navigator.showTrip(first)
        _ = f.models.showsCosts(for: first)
        #expect(f.models.costs[first] != nil)
        f.navigator.showTrip(second)
        #expect(f.models.costs[first] == nil, "one trip is open at a time: the first one's model closed with it")
    }

    @Test func backFromTheTripOnThePhoneClosesItToo() throws {
        let f = try PanelFixture()
        let id = try #require(f.canyonCountry).id
        f.navigator.showTrip(id)
        _ = f.models.showsCosts(for: id)
        f.navigator.back()
        #expect(f.navigator.split.trip == nil)
        #expect(f.models.costs[id] == nil)
    }

    @Test func aPlaceCardOverTheTripKeepsTheModel() throws {
        let f = try PanelFixture()
        let id = try #require(f.canyonCountry).id
        f.navigator.showTrip(id)
        let costs = try #require(f.models.showsCosts(for: id))
        let stop = try #require(f.models.buildModel(for: id).stops.first)
        f.navigator.showStop(trip: id, stop: stop.id)
        #expect(f.models.costs[id] === costs && costs.isOpen, "a stop's card is over the trip, which is still open")
    }

    // MARK: Opened while a screen shows its figures

    @Test func theModelOpensOnTheFirstScreenAndClosesWhenTheLastHasGone() throws {
        let f = try PanelFixture()
        let id = try #require(f.canyonCountry).id
        let costs = try #require(f.models.costsModel(for: id))
        #expect(!costs.isOpen)
        f.models.showsCosts(for: id)
        f.models.showsCosts(for: id)
        #expect(costs.isOpen)
        f.models.hidesCosts(for: id)
        #expect(costs.isOpen, "one screen still shows its figures")
        f.models.hidesCosts(for: id)
        #expect(!costs.isOpen, "none does")
        f.models.hidesCosts(for: id)   // an extra one is harmless
        #expect(!costs.isOpen)
        f.models.showsCosts(for: id)
        #expect(costs.isOpen, "and it opens again")
    }
}
