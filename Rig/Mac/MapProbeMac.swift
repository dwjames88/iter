#if DEBUG || ITER_RIG
import AppKit
import Foundation
import SwiftUI

/// The Mac window of `-IterMapProbe YES` (see `Rig/Shared/MapProbe.swift`). It stands in for `MainWindow`, so it also does the two
/// things `MainWindow` does for the rig: prints the launch timer's lines (what `scripts/shot-mac.sh` waits for) and tells the smoke
/// watchdog the window loaded, then quits after `-IterSmokeQuitAfter` seconds as the smoke run does.
struct MapProbeWindow: View {
    let shell: AppShell

    var body: some View {
        MapProbeView(config: MapProbe.Config()) { detail in
            LaunchTimer.contentReady(detail: detail)
            if shell.smokeState == .idle || shell.smokeState == .waiting {
                shell.smokeState = .ready
                if let quitAfter = shell.smoke.quitAfter {
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(quitAfter))
                        NSApp.terminate(nil)
                    }
                }
            }
        }
        .onAppear { LaunchTimer.contentAppeared() }
    }
}
#endif
