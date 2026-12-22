import MapKit
import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterShell
import IterStore
@testable import Iter

/// The launch gate on the iPhone (DESIGN 2.11, R19-12): what the window holds while the library opens, with openers the test releases
/// itself and a 0.5 s the test releases itself. No real store is opened: every opener builds an in-memory sample container, or throws.
/// A hosted iOS test runs in the xctest process with the app's code loaded, not inside the app itself, so this proves the gate and the
/// views the app builds from it, not the app's own launch (`IterAppDelegate`, which is not run here).
@MainActor
@Suite("Launch gate (iPhone)", .serialized, .timeLimit(.minutes(3))) struct Shell2LaunchTests {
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

    /// What the app puts in its window for a gate (`IOSLaunchRoot`), in an offscreen window that is never made key.
    @MainActor final class LaunchWindow {
        let host: UIHostingController<IOSLaunchRoot>
        let window: UIWindow
        init(_ gate: LaunchGate<IOSShell>) {
            host = UIHostingController(rootView: IOSLaunchRoot(gate: gate))
            window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
            window.rootViewController = host
            window.isHidden = false
        }
        deinit { MainActor.assumeIsolated { window.isHidden = true } }

        func descendants<V: UIView>(_ type: V.Type) -> [V] {
            func collect(_ view: UIView) -> [V] { ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap(collect) }
            return collect(window)
        }
        var maps: [MKMapView] { descendants(MKMapView.self) }

        /// Turns of the main actor, at most `budget` of them, until `condition` holds. A turn lays the window out and lets the run loop
        /// commit; the budget is a count, and a result that never comes fails the test at its own expectation.
        func turns(_ budget: Int = 1_500, until condition: @MainActor () -> Bool) async -> Bool {
            for _ in 0..<budget {
                if condition() { return true }
                window.layoutIfNeeded()
                try? await Task.sleep(for: .milliseconds(10))
            }
            return condition()
        }
    }

    static func sampleContainer() throws -> AppContainer {
        try AppContainer.live(options: LaunchOptions(arguments: Shell2Harness<SheetPanel>.sample), bundleID: "com.dwjames.iter.render", environment: [:])
    }

    @Test func theWindowHoldsOnlyItsGroundThenTheOpeningPageThenTheShellOnce() async throws {
        let gate = LaunchGate<IOSShell>()
        let delay = Release(), hold = Release()
        let entered = Count()
        IOSLaunch.begin(gate, after: { await delay.wait() }, openContainer: {
            entered.value += 1
            await hold.wait()   // the main actor is free here: this closure is suspended, not running
            return try Self.sampleContainer()
        })
        let window = LaunchWindow(gate)

        #expect(await window.turns { entered.value == 1 }, "the open began")
        #expect(gate.kind == .starting)
        _ = await window.turns(60) { false }   // sixty more turns of the main actor with the opener still held
        #expect(gate.kind == .starting)
        #expect(window.maps.isEmpty, "under the 0.5 s: the ground and no map")

        delay.open()
        #expect(await window.turns { gate.kind == .opening }, "the 0.5 s passed with the open still held")
        #expect(gate.ready == nil && window.maps.isEmpty, "the Opening page, with no map and no library behind it")

        hold.open()
        await gate.settled()
        #expect(gate.kind == .ready)
        #expect(entered.value == 1, "the opener ran once")
        #expect(await window.turns { !window.maps.isEmpty }, "the shell shows its map")
        #expect(gate.ready?.container.store.placement == .inMemory)
    }

    @Test func anOpenThatEndsBeforeTheDelayNeverShowsThePage() async throws {
        let gate = LaunchGate<IOSShell>()
        let delay = Release()
        IOSLaunch.begin(gate, after: { await delay.wait() }, openContainer: { try Self.sampleContainer() })
        let window = LaunchWindow(gate)
        await gate.settled()
        #expect(gate.kind == .ready)
        delay.open()   // the 0.5 s passes late
        _ = await window.turns(60) { false }
        #expect(gate.kind == .ready, "a late delay never brings the page back over the shell")
        #expect(await window.turns { !window.maps.isEmpty })
    }

    @Test func everyErrorTheOpenerThrowsEndsInTheFailureViewAndNeverTheLibrary() async throws {
        let errors: [(String, any Error)] = [
            ("backupFailed", AppContainerError.storeOpenFailed(StoreOpenError.backupFailed(Boom()))),
            ("schemaDetectionFailed", AppContainerError.storeOpenFailed(StoreOpenError.schemaDetectionFailed(Boom()))),
            ("unrecognizedSchema", AppContainerError.storeOpenFailed(StoreOpenError.unrecognizedSchema)),
            ("openFailed", AppContainerError.storeOpenFailed(StoreOpenError.openFailed(Boom()))),
            ("recoveryFailed", AppContainerError.storeOpenFailed(StoreOpenError.recoveryFailed(open: Boom(), recovery: Boom()))),
            ("storePlacementRefused", AppContainerError.storePlacementRefused(.pathInsideRealStoreFolder("/x"))),
        ]
        for (label, error) in errors {
            let gate = LaunchGate<IOSShell>()
            let delay = Release(), hold = Release()
            IOSLaunch.begin(gate, after: { await delay.wait() }, openContainer: { await hold.wait(); throw error })
            let window = LaunchWindow(gate)
            delay.open()
            #expect(await window.turns { gate.kind == .opening }, "\(label)")
            hold.open()
            await gate.settled()
            #expect(gate.kind == .failed, "\(label)")
            #expect(gate.ready == nil, "\(label): no shell")
            _ = await window.turns(30) { false }
            #expect(window.maps.isEmpty, "\(label): never the library")
            let failure = IOSStoreFailure(error: try #require(gate.failure))
            #expect(failure.message.contains("Nothing was deleted."), "\(label)")
            #expect(!failure.message.contains("Nothing was changed"), "\(label)")
            #expect(failure.message.contains(String(describing: error)), "\(label): the error is shown")
        }
    }

    @Test func theFailureSaysNothingWasDeleted() {
        let message = IOSStoreFailureText.message(for: Boom())
        #expect(message.hasPrefix("Iter couldn't open your library. Nothing was deleted. Close Iter and open it again. "))
        #expect(message.contains("If this keeps happening, your backups are in the folder below."))
        #expect(!message.contains("changed") && !message.contains("Finder"))
    }
}
