import Foundation
import Testing
import IterFeatures
@testable import IterShell

/// "Updating Your Library" (DESIGN 2.11, R19-12) in the launch gate: the opener's older-library signal puts the window on the Updating page
/// at once, with no 0.5 s wait, until the open ends; a signal after it ended changes nothing. The open and the delay are closures the
/// test releases itself, and it waits by turns of the main actor with a counted budget (BUILD-PLAN rule 16).
@MainActor
@Suite("Launch gate: updating", .timeLimit(.minutes(2))) struct LaunchGateUpdatingTests {
    typealias Release = LaunchGateTests.Release
    struct Shell: Equatable { var id: Int }
    struct Boom: Error {}

    @Test func theSignalShowsUpdatingAtOnceWithNoDelayAndTheShellFollows() async {
        let gate = LaunchGate<Shell>()
        let delay = Release(), hold = Release()
        gate.start(after: { await delay.wait() }, open: { await hold.wait(); return Shell(id: 1) })
        #expect(gate.kind == .starting)
        gate.olderLibraryFound()
        #expect(gate.kind == .updating, "the delay has not passed, and the page is up")
        #expect(gate.ready == nil && gate.failure == nil && !gate.isSettled)
        delay.open()
        await LaunchGateTests.settle()
        #expect(gate.kind == .updating, "the delay passing later does not bring Opening over Updating")
        hold.open()
        await gate.settled()
        #expect(gate.kind == .ready && gate.ready == Shell(id: 1))
    }

    @Test func theSignalAfterTheOpeningPageReplacesIt() async {
        let gate = LaunchGate<Shell>()
        let delay = Release(), hold = Release()
        gate.start(after: { await delay.wait() }, open: { await hold.wait(); return Shell(id: 2) })
        delay.open()
        #expect(await LaunchGateTests.turns { gate.kind == .opening })
        gate.olderLibraryFound()
        #expect(gate.kind == .updating)
        hold.open()
        await gate.settled()
        #expect(gate.kind == .ready)
    }

    @Test func aFailedUpgradeEndsInTheFailureNotInTheEmptyLibrary() async {
        let gate = LaunchGate<Shell>()
        let hold = Release()
        gate.start(after: { await Release().wait() }, open: { await hold.wait(); throw Boom() })
        gate.olderLibraryFound()
        hold.open()
        await gate.settled()
        #expect(gate.kind == .failed && gate.ready == nil && gate.failure != nil)
    }

    @Test func aSignalAfterTheOpenEndedChangesNothing() async {
        let ready = LaunchGate<Shell>()
        ready.start(after: { await Release().wait() }, open: { Shell(id: 3) })
        await ready.settled()
        ready.olderLibraryFound()
        #expect(ready.kind == .ready && ready.ready == Shell(id: 3))
        let failed = LaunchGate<Shell>()
        failed.start(after: { await Release().wait() }, open: { throw Boom() })
        await failed.settled()
        failed.olderLibraryFound()
        #expect(failed.kind == .failed)
    }

    @Test func theSignalFromTheOpeningThreadReachesTheGate() async {
        let gate = LaunchGate<Shell>()
        let hold = Release()
        gate.start(after: { await Release().wait() }, open: { await hold.wait(); return Shell(id: 4) })
        let signal = gate.olderLibrarySignal
        Task.detached { signal() }   // the opener's thread, not the main actor
        #expect(await LaunchGateTests.turns { gate.kind == .updating }, "hopped to the main actor and changed the phase there")
        hold.open()
        await gate.settled()
        #expect(gate.kind == .ready)
    }

    @Test func aQuitOrAnEventDuringTheUpgradeWaitsForTheOpenLikeAnyOther() async {
        let gate = LaunchGate<Shell>()
        let hold = Release()
        gate.start(after: { await Release().wait() }, open: { await hold.wait(); return Shell(id: 5) })
        gate.olderLibraryFound()
        let waiter = Task { await gate.readyWhenSettled() }
        await LaunchGateTests.settle()
        #expect(gate.kind == .updating && !gate.isSettled, "still waiting: nothing handled it yet")
        hold.open()
        #expect(await waiter.value == Shell(id: 5))
    }

    @Test func theWordsAreTheDesignsAndTheBackupSentenceIsOnTheUpdatingPage() {
        #expect(LaunchStatePage.updatingTitle == "Updating Your Library")
        #expect(LaunchStatePage.updatingMessage == "Iter backs up your library, then updates it for this version. Keep Iter open until it finishes.")
        #expect(LaunchStatePage.openingTitle == "Opening Your Library")
        let page = LaunchStatePage.updating()
        #expect(page.title == LaunchStatePage.updatingTitle && page.message == LaunchStatePage.updatingMessage)
        #expect(LaunchStatePage().message == nil, "Opening has no body")
    }
}
