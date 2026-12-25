import AppKit
import SwiftUI
import IterFeatures
import IterModel
import IterShell

/// When the Mac window has what `-IterPanel` asked for, and what the render copy does then (the rig's lines and the smoke run's quit).
extension Shell2 {
    // MARK: Ready

    /// Says so when the window has its content: the rig's `content-ready` line (`scripts/shot-mac.sh` waits for it), and the smoke run's
    /// `smoke: ready` with its quit (`-IterSmokeQuitAfter`), which the old window's `SmokeRun` gives the old shell.
    func announceReady(app: AppShell) async {
        let clock = ContinuousClock()
        let deadline = clock.now + SmokeRun.loadTimeout
        while !isContentReady, clock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        let timedOut = !isContentReady
        let trips = models.library.trips
        let panel = models.container.options.panel?.rawValue ?? "home"
        #if DEBUG || ITER_RIG
        // ` timeout=1` when the deadline passed with the content not ready: scripts/shot-mac.sh refuses such a line instead of shooting what is there.
        LaunchTimer.contentReady(detail: Shell2ReadyLine.detail(panel: panel, trips: trips.count, results: models.find.rows.count, timedOut: timedOut))
        #endif
        guard let quitAfter = app.smoke.quitAfter, app.smokeState == .idle else { return }
        guard isContentReady else { SmokeRun.fail(app, "the window did not finish loading in \(SmokeRun.loadTimeout.components.seconds) s"); return }
        let stops = openTrip?.stops.count ?? trips.reduce(0) { $0 + $1.stopCount }
        SmokeRun.emit(SmokeRun.readyLine(trips: trips.count, stops: stops, route: panel))
        app.smokeState = .ready
        try? await Task.sleep(for: .seconds(quitAfter))
        #if DEBUG || ITER_RIG
        SmokeRun.emit(Shell2ReadyLine.cleanExit)   // a script tells a clean exit from a crash after `smoke: ready` by this line
        #endif
        NSApp.terminate(nil)
    }
}
