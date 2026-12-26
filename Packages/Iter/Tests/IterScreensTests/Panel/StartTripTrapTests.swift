import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// A fresh reading of the code (26 Dec): in the new shell on the iPhone and iPad, the blue Start Trip on a trip that starts today or tomorrow swapped the trip for an empty "No trip
// running" tray, with the search field hidden and no control back to Home until a relaunch. No Go controller is hosted in the new shell, so nothing can ever run there. These tests do
// what the button did and what each other way into the tray did, and say what a person is left with. A trap of this kind must not be reachable: Start Trip is not offered where no
// Go is hosted, a launch state that asks for the tray with nothing to show is Home, and a tray with nothing behind it goes back to Home by itself.

@MainActor @Suite("Start Trip: no way into a tray nothing hosts", .serialized) struct StartTripTrapTests {
    private let us = TimelineLines.us

    /// What the person is left with, in one line: the navigator's root, the page it draws and what stands at the bar's leading edge.
    private func stranded(_ f: PanelFixture) -> String {
        let screen = PanelScreen(root: f.navigator.root, top: f.navigator.top)
        return "root \(f.navigator.root), page \(screen), leading control \(screen.barLeading(canGoBack: !f.navigator.path.isEmpty)), path \(f.navigator.path)"
    }

    private func canyonStartingTomorrow(_ f: PanelFixture) async throws -> UUID {
        #expect(await f.settleTrip())
        return try #require(f.canyonCountry).id   // its first day is tomorrow: Start Trip shows wherever it is offered
    }

    // MARK: The button

    @Test(arguments: [CGFloat(375), 402]) func theTripPageOffersNoStartTripWhereNoGoIsHosted(width: CGFloat) async throws {
        let f = try PanelFixture()
        let id = try await canyonStartingTomorrow(f)
        let p = try await TripScreenFrames.probe(f, id, width: width)
        #expect(p.frame("header.startTrip") == nil, "no Go controller is hosted for this window: \(p.frames.keys.sorted().filter { $0.hasPrefix("header.") })")
        #expect(p.frame("header.tripSettings") != nil, "the name line holds what it holds for a trip that starts later: Trip Settings")
    }

    /// What the button did: Go became the root and the sheet dropped to the tray. A person who pressed it was left on a page with no way back.
    @Test func whatStartTripDoesLeavesNoOneWithoutAWayBack() async throws {
        let f = try PanelFixture()
        TripView.startTrip(models: f.models)
        #expect(f.navigator.root == .home, "nothing hosts Go, so Start Trip goes nowhere: \(stranded(f))")
        #expect(PanelScreen(root: f.navigator.root, top: f.navigator.top) != .goTray, "the Go tray is not drawn: \(stranded(f))")
    }

    // MARK: The other ways into the tray

    /// `-IterPanel go` with no Go behind it (no `-IterGoSample`, no engine) is Home.
    @Test func theGoLaunchStateWithNothingToShowIsHome() async throws {
        let f = try PanelFixture()
        f.navigator.apply(.go)
        #expect(f.navigator.root == .home, "\(stranded(f))")
        #expect(PanelScreen(root: f.navigator.root, top: f.navigator.top) == .home)
    }

    /// A hosted Go (here a sample's snapshot) keeps its tray: the Go tray's own references and smoke checks draw it.
    @Test func aHostedGoKeepsItsTrayByStartTripOrByLaunchState() async throws {
        let f = try PanelFixture(goSample: .drivingMissed)
        f.navigator.apply(.go)
        #expect(f.navigator.root == .go && f.navigator.detent == .small, "\(stranded(f))")
        f.navigator.endGo()
        TripView.startTrip(models: f.models)
        #expect(f.navigator.root == .go, "a hosted Go starts: \(stranded(f))")
    }

    /// Whatever else puts Go on the navigator with nothing behind it (a Go that stopped publishing, a restored state): the tray with nothing to draw goes Home.
    @Test func aTrayWithNothingBehindItGoesBackToHome() async throws {
        let f = try PanelFixture()
        f.navigator.root = .go   // however it got there
        f.models.leaveGoIfNothingRuns()
        #expect(f.navigator.root == .home && f.navigator.path.isEmpty, "\(stranded(f))")
        let hosted = try PanelFixture(goSample: .drivingMissed)
        hosted.navigator.root = .go
        hosted.models.leaveGoIfNothingRuns()
        #expect(hosted.navigator.root == .go, "a tray with a snapshot stays")
    }
}
