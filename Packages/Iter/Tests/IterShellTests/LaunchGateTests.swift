import Foundation
import Testing
import IterFeatures
@testable import IterShell

/// The launch states (DESIGN 2.11, R19-12) as a state machine, with no store and no clock: the open and the 0.5 s are both closures the test
/// releases itself, and the test waits by turns of the main actor with a counted budget (BUILD-PLAN rule 16).
@MainActor
@Suite("Launch gate", .timeLimit(.minutes(2))) struct LaunchGateTests {
    /// A one-shot release on the main actor.
    @MainActor final class Release {
        private var isOpen = false
        private var waiters: [CheckedContinuation<Void, Never>] = []
        var released: Bool { isOpen }
        func open() {
            isOpen = true
            let pending = waiters
            waiters = []
            for waiter in pending { waiter.resume() }
        }
        func wait() async {
            if isOpen { return }
            await withCheckedContinuation { waiters.append($0) }
        }
    }

    @MainActor final class Count { var value = 0 }

    struct Shell: Equatable { var id: Int }
    struct Boom: Error, Equatable {}

    /// Turns of the main actor until `condition` holds, at most `budget` of them.
    static func turns(_ budget: Int = 20_000, until condition: () -> Bool) async -> Bool {
        for _ in 0..<budget {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }

    static func settle() async { for _ in 0..<200 { await Task.yield() } }

    @Test func theWindowShowsOnlyItsGroundBeforeTheDelayAndTheMainActorIsFree() async {
        let gate = LaunchGate<Shell>()
        let delay = Release(), hold = Release()
        let entered = Count()
        gate.start(after: { await delay.wait() }, open: { entered.value += 1; await hold.wait(); return Shell(id: 1) })
        #expect(gate.kind == .starting)
        #expect(await Self.turns { entered.value == 1 }, "the open began")
        await Self.settle()   // this code runs on the main actor while the open is held: it is not blocked
        #expect(gate.kind == .starting, "under the delay: the ground and nothing else")
        #expect(gate.ready == nil && gate.failure == nil)
        delay.open()
        hold.open()
        await gate.settled()
    }

    @Test func theOpeningPageShowsOnceTheDelayPassesAndGivesWayToTheShellExactlyOnce() async {
        let gate = LaunchGate<Shell>()
        let delay = Release(), hold = Release()
        gate.start(after: { await delay.wait() }, open: { await hold.wait(); return Shell(id: 7) })
        delay.open()
        #expect(await Self.turns { gate.kind == .opening }, "the delay passed with the open still held")
        #expect(gate.ready == nil, "no shell, so no map, library view or command behind the page")
        await Self.settle()
        #expect(gate.kind == .opening)
        hold.open()
        await gate.settled()
        #expect(gate.kind == .ready)
        #expect(gate.ready == Shell(id: 7))
        await Self.settle()
        #expect(gate.kind == .ready, "the shell stays")
    }

    @Test func anOpenThatEndsBeforeTheDelayNeverShowsThePage() async {
        let gate = LaunchGate<Shell>()
        let delay = Release()
        gate.start(after: { await delay.wait() }, open: { Shell(id: 2) })
        await gate.settled()
        #expect(gate.kind == .ready)
        #expect(gate.ready == Shell(id: 2))
        delay.open()   // the delay passes late
        await Self.settle()
        #expect(gate.kind == .ready, "a late delay never brings the page back over the shell")
    }

    @Test func everyErrorEndsInTheFailureNeverInAShellOrAnEmptyLibrary() async {
        let errors: [any Error] = [
            AppContainerError.storeOpenFailed(Boom()),
            AppContainerError.sandboxMigrationFailed(Boom()),
            AppContainerError.storePlacementRefused(.pathInsideRealStoreFolder("/x")),
            Boom(),
        ]
        for error in errors {
            let gate = LaunchGate<Shell>()
            let delay = Release(), hold = Release()
            gate.start(after: { await delay.wait() }, open: { await hold.wait(); throw error })
            delay.open()
            #expect(await Self.turns { gate.kind == .opening })
            hold.open()
            await gate.settled()
            #expect(gate.kind == .failed, "\(error)")
            #expect(gate.ready == nil, "\(error)")
            #expect(gate.failure != nil, "\(error)")
            await Self.settle()
            #expect(gate.kind == .failed, "\(error): it stays")
        }
    }

    @Test func aFailureBeforeTheDelayNeverShowsThePageFirst() async {
        let gate = LaunchGate<Shell>()
        let delay = Release()
        gate.start(after: { await delay.wait() }, open: { throw Boom() })
        await gate.settled()
        #expect(gate.kind == .failed)
        delay.open()
        await Self.settle()
        #expect(gate.kind == .failed)
    }

    @Test func startingTwiceOpensOnce() async {
        let gate = LaunchGate<Shell>()
        let delay = Release()
        let opens = Count()
        gate.start(after: { await delay.wait() }, open: { opens.value += 1; return Shell(id: 3) })
        gate.start(after: { await delay.wait() }, open: { opens.value += 1; return Shell(id: 4) })
        await gate.settled()
        #expect(opens.value == 1)
        #expect(gate.ready == Shell(id: 3))
        delay.open()
    }

    @Test func anEventDuringTheOpenGetsTheShellOnceTheOpenEnds() async {
        let gate = LaunchGate<Shell>()
        let delay = Release(), hold = Release()
        gate.start(after: { await delay.wait() }, open: { await hold.wait(); return Shell(id: 5) })
        let got = Count()
        let first = Task { @MainActor in
            let shell = await gate.readyWhenSettled()
            got.value += 1
            return shell
        }
        let second = Task { @MainActor in await gate.readyWhenSettled() }
        await Self.settle()
        #expect(got.value == 0, "the event waits for the open: it is not dropped and not answered early")
        hold.open()
        #expect(await first.value == Shell(id: 5))
        #expect(await second.value == Shell(id: 5), "a second event gets the same shell")
        #expect(got.value == 1, "handled once")
        delay.open()
    }

    @Test func anEventDuringAFailedOpenGetsNothing() async {
        let gate = LaunchGate<Shell>()
        let delay = Release(), hold = Release()
        gate.start(after: { await delay.wait() }, open: { await hold.wait(); throw Boom() })
        let waiting = Task { @MainActor in await gate.readyWhenSettled() }
        await Self.settle()
        hold.open()
        #expect(await waiting.value == nil, "after a failed open the event is dropped, never answered with a shell")
        #expect(gate.isSettled)
        delay.open()
    }

    @Test func theWordsOfTheOpeningPage() {
        #expect(LaunchStatePage.openingTitle == "Opening Your Library")
        #expect(LaunchStatePage().message == nil, "Opening has no body")
    }
}
