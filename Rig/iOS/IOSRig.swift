#if DEBUG || ITER_RIG
import Foundation

/// The iOS shell's side of the rig: the launch timer's content-ready poll. Hooks in the shell: `IterAppDelegate`
/// (`appStarting`), `IOSLaunch.launch` (`PinLoad`) and `IOSRoot`'s `.task` (`rootAppeared`).
@MainActor
enum IOSRig {
    static func appStarting() { LaunchTimer.begin() }

    /// The root view appeared. First frame = the next commit. Content is ready when what the launch switches asked for is on
    /// screen: the open trip's Build rows (`-IterSection trip`), or the results of `-IterFindQuery` / `-IterFindQuick`; with
    /// neither, as soon as the library has loaded (the first frame).
    static func rootAppeared(_ shell: IOSShell) {
        LaunchTimer.contentAppeared()
        let switches = IOSLaunchSwitches.current
        let wantsResults = switches.findQuery?.isEmpty == false || switches.findQuick != nil
        Task { @MainActor in
            for _ in 0..<2500 {
                let tripReady = shell.openTripID.map { shell.buildModel(for: $0).rows.isEmpty == false } ?? true
                let findReady = !wantsResults || shell.find.rows.isEmpty == false
                if tripReady && findReady {
                    let detail = "tab=\(shell.tab.rawValue) trips=\(shell.library.trips.count) rows=\(shell.find.rows.count)"
                    LaunchTimer.contentReady(detail: detail)
                    await PanBench.runIfRequested(arguments: ProcessInfo.processInfo.arguments, pinCount: PinLoad.count(in: ProcessInfo.processInfo.arguments) ?? 0)
                    return
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
            LaunchTimer.contentReady(detail: "timeout=25s")
        }
    }
}
#endif
