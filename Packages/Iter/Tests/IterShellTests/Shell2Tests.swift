import Foundation
import SwiftUI
import Testing
import IterFeatures
import IterScreens
@testable import IterShell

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
            let shell = try ShellFixture.shell(["-IterPanel", state.panel] + Self.query)
            let screen = PanelScreen(root: shell.navigator.root, top: shell.navigator.top)
            #expect(state.screen(screen), "\(state.panel) draws \(screen)")
        }
    }

    @Test func aPlaceCardLaunchesOverItsResults() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "place", "-IterFindSelect", "saved"] + Self.query)
        #expect(shell.navigator.path.first == .results && shell.navigator.path.count == 2)
    }

    @Test func theOpenTripIsTheLastTripOrStopOnThePath() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "home"])
        #expect(shell.openTrip == nil)
        let trip = try #require(shell.models.library.trips.first?.id)
        shell.navigator.showTrip(trip)
        #expect(shell.openTrip?.tripID == trip)
        let stop = try #require(shell.openTrip?.stopIDs.first)
        shell.navigator.showStop(trip: trip, stop: stop)
        #expect(shell.openTrip?.tripID == trip, "a stop's card belongs to its trip")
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
}
