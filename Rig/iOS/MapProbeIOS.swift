#if DEBUG || ITER_RIG
import SwiftUI

/// The iPhone and iPad root of `-IterMapProbe YES` (see `Rig/Shared/MapProbe.swift`), standing in for `IOSRoot`: it prints the launch
/// timer's lines that `scripts/shot-ios.sh` waits for.
struct MapProbeRoot: View {
    var body: some View {
        MapProbeView(config: MapProbe.Config()) { detail in
            LaunchTimer.contentReady(detail: detail)
        }
        .onAppear { LaunchTimer.contentAppeared() }
    }
}
#endif
