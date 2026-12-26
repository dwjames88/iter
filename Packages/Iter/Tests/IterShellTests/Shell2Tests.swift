import Foundation
import Observation
import SwiftUI
import Testing
import IterFeatures
import IterScreens
@testable import IterShell

/// Set from an observation's `onChange`, which is `@Sendable`.
private final class Flag: @unchecked Sendable { var value = false }

/// What every window owns: the models, the one session, the launch states, the open trip and the parts of the path a stack draws.
@MainActor
@Suite("Shell2") struct Shell2Tests {
    static let query = ["-IterFindQuery", "viewpoints near Canyonlands"]

    @Test func eachLaunchPanelReachesItsScreen() throws {
        let states: [(panel: String, screen: (PanelScreen) -> Bool)] = [
            ("home", { $0 == .home }), ("suggest", { $0 == .suggestions }), ("results", { $0 == .results }),
            ("place", { if case .place = $0 { true } else { false } }),
            ("trip", { if case .trip = $0 { true } else { false } }), ("go", { $0 == .goTray }),
        ]
        for state in states {
            // The Go tray is drawn only where a Go is hosted: the sample's snapshot is one.
            let shell = try ShellFixture.shell(["-IterPanel", state.panel] + (state.panel == "go" ? ["-IterGoSample", "drivingMissed"] : []) + Self.query)
            let screen = PanelScreen(root: shell.navigator.root, top: shell.navigator.top)
            #expect(state.screen(screen), "\(state.panel) draws \(screen)")
        }
    }

    /// `-IterPanel go` with no Go behind it is Home, not a tray with no way back (26 Dec).
    @Test func theGoLaunchPanelWithNoGoBehindItIsHome() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "go"] + Self.query)
        #expect(PanelScreen(root: shell.navigator.root, top: shell.navigator.top) == .home)
    }

    @Test func aPlaceCardLaunchesOverItsResults() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "place", "-IterFindSelect", "saved"] + Self.query)
        #expect(shell.navigator.path.first == .results && shell.navigator.path.count == 2)
    }

    @Test func theOpenTripIsTheOneTripOnThePath() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "home"])
        #expect(shell.openTrip == nil)
        let trips = shell.models.library.trips.map(\.id)
        let trip = try #require(trips.first), other = try #require(trips.dropFirst().first)
        shell.navigator.showTrip(trip)
        #expect(shell.openTrip?.tripID == trip)
        let stop = try #require(shell.openTrip?.stopIDs.first)
        shell.navigator.showStop(trip: trip, stop: stop)
        #expect(shell.openTrip?.tripID == trip, "a stop's card belongs to its trip")
        shell.navigator.showTrip(other)
        #expect(shell.openTrip?.tripID == other && shell.navigator.split.trip == other, "one trip is open at a time, and the map, the title and the inspector read the same one")
        #expect(shell.navigator.path == [.trip(other)])
        shell.navigator.path = [.results]
        #expect(shell.openTrip == nil)
    }

    @Test func theSheetDetentSwitchIsReadWhereThereIsASheet() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "home", "-IterSheetDetent", "small"])
        #if os(macOS)
        #expect(shell.navigator.detent == .medium, "the Mac has no detent, so the switch is not read")
        #else
        #expect(shell.navigator.detent == .small)
        #endif
    }

    @Test func clockLocaleIsTheSwitchsOrTheSystems() throws {
        #expect(ShellFixture.options(["-IterClock", "12"]).clockLocale.identifier == "en_US")
        #expect(ShellFixture.options(["-IterClock", "24"]).clockLocale.identifier == "en_US@hours=h23")
        #expect(ShellFixture.options().clockLocale == .autoupdatingCurrent)
    }

    // MARK: A part of the path as a stack's binding

    @Test func aPartOfThePathIsWrittenBackIntoTheWholeAndAnUnchangedPartWritesNothing() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "home"])
        let sidebar = shell.levels(\.sidebar)
        #expect(sidebar.wrappedValue.isEmpty)
        sidebar.wrappedValue = [.results]
        #expect(shell.navigator.path == [.results] && sidebar.wrappedValue == [.results])
        sidebar.wrappedValue = [.results, .allTrips]
        #expect(shell.navigator.path == [.results, .allTrips])
        let written = Flag()
        withObservationTracking { _ = shell.navigator.path } onChange: { written.value = true }
        sidebar.wrappedValue = [.results, .allTrips]
        #expect(!written.value, "the same levels written again do not touch the navigator's path")
        sidebar.wrappedValue = []
        #expect(shell.navigator.path.isEmpty)
    }
}
