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
        #if DEBUG || ITER_RIG
        openRequestedStop()
        #endif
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

    #if DEBUG || ITER_RIG
    /// `-IterOpenStop N` (the render copy's, for the one picture no other switch reaches): the open trip's Nth stop, 1-based, with its card
    /// pushed in the inspector, as a tap on its row does.
    private func openRequestedStop() {
        let arguments = models.container.options.arguments
        guard let i = arguments.firstIndex(of: "-IterOpenStop"), i + 1 < arguments.count, let n = Int(arguments[i + 1]),
              let trip = openTrip, trip.stops.indices.contains(n - 1) else { return }
        models.openStop(trip: trip.tripID, stop: trip.stops[n - 1].id)
        navigator.showStop(trip: trip.tripID, stop: trip.stops[n - 1].id)
    }
    #endif
}
