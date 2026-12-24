import Foundation
import Testing
@testable import IterFeatures
import IterScreens
@testable import IterShell

/// When a launch panel is ready to draw (the rig and the smoke run wait for it): Results with no query is its empty state, ready at once.
@MainActor
@Suite("Shell2, ready") struct ShellReadyTests {
    static let query = "viewpoints near Canyonlands"

    private func wait(_ limit: Duration = .seconds(30), _ condition: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now + limit
        while ContinuousClock.now < end, !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        return condition()
    }

    @Test func resultsWithNoQueryIsContentReadyShowingItsEmptyState() throws {
        let shell = try ShellFixture.shell(["-IterPanel", "results"])
        #expect(shell.navigator.top == .results)
        #expect(shell.models.find.phase == .idle, "no query was given and none is invented")
        #expect(shell.models.find.rows.isEmpty && shell.isContentReady, "the empty state is all Results will draw, so it is ready")
    }

    /// RV2-S2: a failed or cancelled search is not ready, so a smoke run that waits for it fails, as it did at the base.
    @Test(arguments: [FindPhase.failed("offline"), .cancelled, .lookingUp, .discovering]) func resultsOfASearchThatDidNotFinishAreNotReady(_ phase: FindPhase) throws {
        let shell = try ShellFixture.shell(["-IterPanel", "results", "-IterFindQuery", Self.query])
        shell.models.find.phase = phase
        #expect(!shell.isContentReady, "\(phase) is not a screen to draw")
    }

    @Test func resultsWithAQueryIsReadyOnceTheSearchHasFinished() async throws {
        let shell = try ShellFixture.shell(["-IterPanel", "results", "-IterFindQuery", Self.query])
        #expect(!shell.isContentReady, "the search is running")
        #expect(await wait { shell.isContentReady })
        #expect(shell.models.find.phase == .finished && !shell.models.find.rows.isEmpty)
    }

    @Test func theOtherLaunchPanelsAreReadyWhenTheyHaveWhatTheyDraw() async throws {
        #expect(try ShellFixture.shell(["-IterPanel", "home"]).isContentReady)
        #expect(try ShellFixture.shell(["-IterPanel", "go"]).isContentReady)
        let trip = try ShellFixture.shell(["-IterPanel", "trip"])
        #expect(await wait { trip.isContentReady }, "a trip is ready when its rows are")
        #expect(trip.openTrip?.rows.isEmpty == false)
    }
}
