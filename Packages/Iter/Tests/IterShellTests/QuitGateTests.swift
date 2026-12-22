import Foundation
import Testing
import IterFeatures
@testable import IterShell

/// Quit while the library opens (DESIGN 2.11, R19-12): later while the open runs, now once it has ended, and the reply sent exactly once, for
/// a success and for a failure. The open is a closure the test releases itself.
@MainActor
@Suite("Quit gate", .timeLimit(.minutes(2))) struct QuitGateTests {
    struct Shell: Equatable { var id: Int }
    struct Boom: Error {}

    @MainActor final class Release {
        private var isOpen = false
        private var waiters: [CheckedContinuation<Void, Never>] = []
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

    static func turns(_ budget: Int = 20_000, until condition: () -> Bool) async -> Bool {
        for _ in 0..<budget {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }

    static func heldGate(failing: Bool = false) -> (LaunchGate<Shell>, Release) {
        let gate = LaunchGate<Shell>(), hold = Release()
        gate.start(after: { await Release().wait() }, open: {
            await hold.wait()
            if failing { throw Boom() }
            return Shell(id: 1)
        })
        return (gate, hold)
    }

    @Test func quitWaitsWhileTheOpenRunsAndRepliesOnceItEnds() async {
        let (gate, hold) = Self.heldGate()
        let quit = QuitGate(gate)
        let replies = Count()
        #expect(quit.shouldTerminate(reply: { replies.value += 1 }) == .later)
        for _ in 0..<200 { await Task.yield() }
        #expect(replies.value == 0, "nothing is sent while the open runs")
        hold.open()
        await gate.settled()
        #expect(await Self.turns { replies.value == 1 }, "the reply goes when the open ends")
        for _ in 0..<200 { await Task.yield() }
        #expect(replies.value == 1)
    }

    @Test func quitAskedTwiceWhileTheOpenRunsRepliesOnce() async {
        let (gate, hold) = Self.heldGate()
        let quit = QuitGate(gate)
        let replies = Count()
        #expect(quit.shouldTerminate(reply: { replies.value += 1 }) == .later)
        #expect(quit.shouldTerminate(reply: { replies.value += 1 }) == .later)
        hold.open()
        await gate.settled()
        #expect(await Self.turns { replies.value >= 1 })
        for _ in 0..<200 { await Task.yield() }
        #expect(replies.value == 1, "exactly once")
    }

    @Test func quitIsImmediateOnceTheOpenHasEnded() async {
        let (gate, hold) = Self.heldGate()
        hold.open()
        await gate.settled()
        let quit = QuitGate(gate)
        let replies = Count()
        #expect(quit.shouldTerminate(reply: { replies.value += 1 }) == .now)
        for _ in 0..<200 { await Task.yield() }
        #expect(replies.value == 0, "an immediate answer sends no reply of its own")
    }

    @Test func aFailedOpenAlsoLetsTheQuitGo() async {
        let (gate, hold) = Self.heldGate(failing: true)
        let quit = QuitGate(gate)
        let replies = Count()
        #expect(quit.shouldTerminate(reply: { replies.value += 1 }) == .later)
        hold.open()
        await gate.settled()
        #expect(gate.kind == .failed)
        #expect(await Self.turns { replies.value == 1 }, "success or failure, the reply goes")
        #expect(quit.shouldTerminate(reply: { replies.value += 1 }) == .now)
    }
}
