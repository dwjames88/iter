import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
import IterModel
@testable import IterScreens

/// The road-trip levels of the panel (items 2 to 6 of the hosts): which screen each route is, what its bar leads with, the models they read, and what Summary's
/// moves do. Each level is reachable only with the container's costs store.
@MainActor
@Suite("Panel road-trip levels") struct PanelRoutesLevelsTests {
    // MARK: Screens and bars

    @Test func eachRouteIsItsScreenAndNeverWearsAClose() {
        let trip = UUID()
        #expect(PanelScreen(root: .home, top: .garage) == .garage)
        #expect(PanelScreen(root: .home, top: .tripVehicle(trip)) == .tripVehicle(trip))
        #expect(PanelScreen(root: .home, top: .tripSummary(trip)) == .tripSummary(trip))
        for screen in [PanelScreen.garage, .tripVehicle(trip), .tripSummary(trip)] {
            #expect(screen.barLeading(canGoBack: true, closesTrip: true) == .back, "Back, never Close, even in the inspector: \(screen)")
            #expect(screen.barLeading(canGoBack: true, closesTrip: false) == .back)
        }
        #expect(PanelScreen.trip(trip).barLeading(canGoBack: true, closesTrip: true) == .close, "the trip's own bar still shows Close")
    }

    @Test func theLevelsTitlesAreTheCostsLanesWords() throws {
        let f = try PanelFixture()
        let trip = UUID()
        #expect(f.models.levelTitle(for: .tripSummary(trip)) == "Summary")
        #expect(f.models.levelTitle(for: .tripVehicle(trip)) == "Vehicle")
        #expect(f.models.levelTitle(for: .garage) == "Garage")
        #expect(f.models.levelTitle(for: .trip(trip)) == nil && f.models.levelTitle(for: .place(trip)) == nil)
    }

    // MARK: Models

    @Test func theNavigatorKnowsWhetherTheContainerHasAStore() throws {
        let f = try PanelFixture()
        #expect(f.container.costsStore != nil && f.navigator.hasCostsStore)
        let live = try AppContainer.live(options: LaunchOptions(arguments: ["-IterInMemoryStore", "YES"]), bundleID: "com.dwjames.iter.render", environment: [:]).replacingCostsStore(with: nil)
        let models = PanelModels(container: live, navigator: AppNavigator(), deviceZone: PanelFixture.denver)
        #expect(live.costsStore == nil && !models.navigator.hasCostsStore)
    }

    @Test func theWindowHasOneGarageModelWithItsOwnUndoManager() throws {
        let f = try PanelFixture()
        let garage = try #require(f.models.garageModel())
        #expect(f.models.garageModel() === garage, "one per window")
        #expect(garage.store === f.container.costsStore, "over the container's one store")
        let manager = UndoManager()
        f.models.undoManager = manager
        #expect(garage.undoManager === manager, "a manager that arrives later reaches the model already made")
        let live = try AppContainer.live(options: LaunchOptions(arguments: ["-IterInMemoryStore", "YES"]), bundleID: "com.dwjames.iter.render", environment: [:]).replacingCostsStore(with: nil)
        #expect(PanelModels(container: live, navigator: AppNavigator()).garageModel() == nil, "no store, no Garage: nothing to show")
    }

    @Test func theVehiclePagesAreMadeWithTheWindowsManagerAndOnePerPush() throws {
        let f = try PanelFixture()
        let manager = UndoManager()
        f.models.undoManager = manager
        let first = try #require(f.models.makeVehiclePicker()), second = try #require(f.models.makeVehiclePicker())
        #expect(first !== second && first.undoManager === manager, "a new picker for each push, with this window's manager")
        #expect(f.models.makeVehicleForm(UUID()) == nil, "a vehicle that is not in the Garage has no form")
    }

    @Test func theChooserPushesItsPagesOnlyWhereTheStackCanTakeThem() throws {
        let f = try PanelFixture()
        #if os(macOS)
        #expect(!f.models.pushesGaragePages, "the Mac's inspector is not a stack: Add and Edit are the vehicle sheet")
        #else
        #expect(f.models.pushesGaragePages)
        #endif
    }

    // MARK: Summary's moves

    @Test func aDayPaneOnSummaryTapsSelectsThatDayAndPopsBackToTheTrip() throws {
        let f = try PanelFixture()
        let trip = try #require(f.canyonCountry).id
        f.navigator.showTrip(trip)
        f.navigator.openSummary(trip: trip)
        let build = f.models.buildModel(for: trip)
        let before = build.selectedDay
        let day = (before == 2) ? 1 : 2
        f.models.selectSummaryDay(trip: trip, day: day)
        #expect(build.selectedDay == day, "the tapped day is the trip's day")
        #expect(f.navigator.split.inspector.isEmpty && f.navigator.split.trip == trip, "Summary popped; the trip is still open")
    }

    // MARK: Summary reads the trip's drives

    @Test func summaryKeepsTheTripsBuildModelOpenWhileItIsTheLevel() throws {
        let f = try PanelFixture()
        let trip = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: trip)
        f.navigator.showTrip(trip)
        f.navigator.openSummary(trip: trip)
        build.close()   // what the trip's own page does as it leaves the screen under Summary
        f.models.keepBuildOpenForSummary(trip: trip)
        #expect(build.isOpen, "the drives Summary's Day panes read are fetched only while the model is open")
        build.close()
        f.models.keepBuildOpenForSummary(trip: trip)
        #expect(build.isOpen, "and again whenever something closes it while Summary is up")
    }

    @Test func withoutSummaryOnTheStackNothingIsKeptOpen() throws {
        let f = try PanelFixture()
        let trip = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: trip)
        f.navigator.showTrip(trip)
        build.close()   // the trip's build model is open for as long as the trip is (G-A item 0); closed by hand, Summary opens nothing while it is not the level
        f.models.keepBuildOpenForSummary(trip: trip)
        #expect(!build.isOpen, "Summary does not open it when it is not the level")
    }

    @Test func closingTheTripClosesTheModelSummaryKeptOpen() throws {
        let f = try PanelFixture()
        let trip = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: trip)
        f.navigator.showTrip(trip)
        f.navigator.openSummary(trip: trip)
        f.models.keepBuildOpenForSummary(trip: trip)
        #expect(build.isOpen)
        f.navigator.closeTrip()
        #expect(!build.isOpen, "no drive lookups run for a trip that is closed")
    }
}
