import AppKit
import MapKit
import SwiftUI
import Testing
import IterFeatures
import IterShell
import IterStore
@testable import Iter

/// The launch gate on the Mac (DESIGN 2.11, R19-12): what the window holds while the library opens, with openers the test releases itself
/// and a 0.5 s the test releases itself. No real store is opened: every opener builds an in-memory sample container, or throws.
/// What a window holds is read from its AppKit view tree (an offscreen window builds no accessibility tree): the map, the split views
/// that are the library's, and the spinner of the Opening page.
@MainActor
@Suite("Launch gate (Mac)", .serialized, .timeLimit(.minutes(3))) struct Shell2LaunchTests {
    /// A one-shot release on the main actor: the test opens it, a clock never does.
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
    struct Boom: Error {}

    private final class HiddenWindow: NSWindow {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    /// What the app puts in its window for a gate (`LaunchRoot`), in a window far outside every display, never key.
    @MainActor final class LaunchWindow {
        let window: NSWindow
        init(_ gate: LaunchGate<AppShell>) {
            window = HiddenWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820), styleMask: [.titled, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.ignoresMouseEvents = true
            window.hasShadow = false
            window.contentView = NSHostingView(rootView: LaunchRoot(gate: gate) { shell in MainWindow2(app: shell) })
            window.setFrame(NSRect(x: -30_000, y: -30_000, width: 1280, height: 820), display: false)
            window.orderBack(nil)
        }
        deinit { MainActor.assumeIsolated { window.orderOut(nil); window.close() } }

        func descendants<V: NSView>(_ type: V.Type) -> [V] {
            func collect(_ view: NSView) -> [V] { ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap(collect) }
            guard let root = window.contentView?.superview else { return [] }
            return collect(root)
        }
        var maps: [MKMapView] { descendants(MKMapView.self) }
        var splits: [NSSplitView] { descendants(NSSplitView.self) }
        var spinners: [NSProgressIndicator] { descendants(NSProgressIndicator.self) }

        /// Turns of the main actor, at most `budget` of them, until `condition` holds. A turn lays the window out and lets the run loop
        /// commit; the budget is a count, and a result that never comes fails the test at its own expectation.
        func turns(_ budget: Int = 1_500, until condition: @MainActor () -> Bool) async -> Bool {
            for _ in 0..<budget {
                if condition() { return true }
                window.contentView?.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(10))
            }
            return condition()
        }
    }

    /// A sample container over memory: what the opener returns when the test releases it.
    static func sampleContainer() throws -> AppContainer {
        try AppContainer.live(options: LaunchOptions(arguments: Window2Harness.sample), bundleID: Snapshot.renderBundleID, environment: [:])
    }

    @Test func theWindowHoldsOnlyItsGroundThenTheOpeningPageThenTheShellOnce() async throws {
        try Snapshot.requireRenderHost()
        let gate = LaunchGate<AppShell>()
        let delay = Release(), hold = Release()
        let entered = Count(), ready = Count()
        MacLaunch.begin(gate, after: { await delay.wait() }, openContainer: {
            entered.value += 1
            await hold.wait()   // the main actor is free here: this closure is suspended, not running
            return try Self.sampleContainer()
        }, whenReady: { _ in ready.value += 1 })
        let window = LaunchWindow(gate)

        // Under the 0.5 s: the ground and nothing else.
        #expect(await window.turns { entered.value == 1 }, "the open began")
        #expect(gate.kind == .starting)
        _ = await window.turns(60) { false }   // sixty more turns of the main actor with the opener still held
        #expect(gate.kind == .starting)
        #expect(window.spinners.isEmpty && window.maps.isEmpty && window.splits.isEmpty, "nothing is drawn but the ground")

        // The 0.5 s passes with the open still held: the Opening page, still no library behind it.
        delay.open()
        #expect(await window.turns { gate.kind == .opening })
        #expect(await window.turns { window.spinners.count == 1 }, "the Opening page shows one spinner")
        #expect(window.spinners.first?.isIndeterminate == true, "indeterminate, no percentage")
        #expect(window.maps.isEmpty && window.splits.isEmpty, "no map and no library view behind the page")
        #expect(gate.ready == nil)
        #expect(ready.value == 0)

        // The open ends: the shell appears, once, and the page goes.
        hold.open()
        await gate.settled()
        #expect(gate.kind == .ready)
        #expect(ready.value == 1, "the shell was made once")
        #expect(entered.value == 1, "the opener ran once")
        #expect(await window.turns { !window.maps.isEmpty && !window.splits.isEmpty }, "the shell shows its map and its library")
        #expect(window.spinners.isEmpty, "and the page is gone")
        #expect(gate.ready?.container.store.placement == .inMemory)
    }

    @Test func anOpenThatEndsBeforeTheDelayNeverShowsThePage() async throws {
        try Snapshot.requireRenderHost()
        let gate = LaunchGate<AppShell>()
        let delay = Release()
        MacLaunch.begin(gate, after: { await delay.wait() }, openContainer: { try Self.sampleContainer() })
        let window = LaunchWindow(gate)
        await gate.settled()
        #expect(gate.kind == .ready)
        #expect(await window.turns { !window.maps.isEmpty })
        #expect(window.spinners.isEmpty)
        delay.open()   // the 0.5 s passes late
        _ = await window.turns(60) { false }
        #expect(gate.kind == .ready && window.spinners.isEmpty, "a late delay never brings the page back over the shell")
    }

    @Test func everyErrorTheOpenerThrowsEndsInTheFailureViewAndNeverTheLibrary() async throws {
        try Snapshot.requireRenderHost()
        let errors: [(String, any Error)] = [
            ("backupFailed", AppContainerError.storeOpenFailed(StoreOpenError.backupFailed(Boom()))),
            ("schemaDetectionFailed", AppContainerError.storeOpenFailed(StoreOpenError.schemaDetectionFailed(Boom()))),
            ("unrecognizedSchema", AppContainerError.storeOpenFailed(StoreOpenError.unrecognizedSchema)),
            ("openFailed", AppContainerError.storeOpenFailed(StoreOpenError.openFailed(Boom()))),
            ("recoveryFailed", AppContainerError.storeOpenFailed(StoreOpenError.recoveryFailed(open: Boom(), recovery: Boom()))),
            ("sandboxMigrationFailed", AppContainerError.sandboxMigrationFailed(Boom())),
            ("storePlacementRefused", AppContainerError.storePlacementRefused(.pathInsideRealStoreFolder("/x"))),
        ]
        for (label, error) in errors {
            let gate = LaunchGate<AppShell>()
            let delay = Release(), hold = Release()
            MacLaunch.begin(gate, after: { await delay.wait() }, openContainer: { await hold.wait(); throw error })
            let window = LaunchWindow(gate)
            delay.open()
            #expect(await window.turns { gate.kind == .opening }, "\(label)")
            hold.open()
            await gate.settled()
            #expect(gate.kind == .failed, "\(label)")
            #expect(gate.ready == nil, "\(label): no shell")
            #expect(await window.turns { window.spinners.isEmpty }, "\(label): the page is gone")
            _ = await window.turns(30) { false }
            #expect(window.maps.isEmpty && window.splits.isEmpty, "\(label): never the library, empty or otherwise")
            let failure = StoreFailure(error: try #require(gate.failure))
            #expect(failure.message.contains("Nothing was deleted."), "\(label)")
            #expect(!failure.message.contains("Nothing was changed"), "\(label)")
            #expect(failure.message.contains(String(describing: error)), "\(label): the error is shown")
        }
    }

    @Test func theFailureSaysNothingWasDeleted() {
        let message = StoreFailureText.message(for: Boom())
        #expect(message.hasPrefix("Iter couldn't open your library. Nothing was deleted. Quit Iter, then open it again. "))
        #expect(message.contains("If this keeps happening, your backups are in the folder below."))
        #expect(!message.contains("changed"))
    }

    @Test func theAppDelegateLetsQuitGoOnceTheProcessGateHasEnded() async throws {
        try Snapshot.requireRenderHost()
        await MacLaunch.gate.settled()   // the host's own launch, in memory
        #expect(MacLaunch.gate.isSettled)
        #expect(IterAppDelegate().applicationShouldTerminate(NSApplication.shared) == .terminateNow)
    }

    @Test func theHostIsTheRenderCopyNeverTheOwnersApp() {
        // The process's own gate belongs to IterApp.init and opens in memory here; a test builds its own gates, so no test opens a library.
        #expect(Bundle.main.bundleIdentifier == Snapshot.renderBundleID, "the host is the render copy, never com.dwjames.iter")
        #expect(StorePlacement.isRealProcess(bundleID: Bundle.main.bundleIdentifier, environment: ProcessInfo.processInfo.environment) == false)
    }
}
