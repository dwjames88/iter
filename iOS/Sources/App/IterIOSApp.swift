import SwiftUI
import UIKit
import IterFeatures
import IterShell
import IterStore
import IterUI

@main
struct IterIOSApp: App {
    @UIApplicationDelegateAdaptor(IterAppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            IOSLaunchRoot(gate: IOSLaunch.gate)
        }
    }
}

/// What the window shows for each phase of the launch (DESIGN 2.11, R19-12): the ground, the Opening page after 0.5 s, the shell, or the
/// store failure view for any error. Nothing that needs the library exists in any phase but `ready`.
struct IOSLaunchRoot: View {
    let gate: LaunchGate<IOSShell>

    var body: some View {
        switch gate.phase {
        case .starting: LaunchGround()
        case .opening: LaunchStatePage()
        case .updating: LaunchStatePage.updating()
        case .ready(let shell):
            if shell.container.options.shell == .new {
                Shell2Root(old: shell)   // the default (`LaunchOptions.shell`); `-IterShell old` is the old root below
            } else {
                #if DEBUG || ITER_RIG
                if MapProbe.isRequested { MapProbeRoot() } else { IOSRoot(shell: shell) }   // -IterMapProbe (Rig/)
                #else
                IOSRoot(shell: shell)
                #endif
            }
        case .failed(let error): IOSStoreFailureView(failure: IOSStoreFailure(error: error))
        }
    }
}

/// Runs before any scene: installs Go's background task and notification delegate.
final class IterAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        #if DEBUG || ITER_RIG
        MainActor.assumeIsolated { IOSRig.appStarting() }   // render and timing rig (Rig/): launch timer
        #endif
        // Starts the library's open and returns: it runs on a background thread, behind the Opening page after 0.5 s. Go's hooks ask for
        // the shell lazily and wait for the open to end (`shellWhenOpen`), so a notification action or a background refresh that arrives
        // while the library opens is handled once, after it.
        MainActor.assumeIsolated { IOSLaunch.begin() }
        MainActor.assumeIsolated { GoLaunchHooks.install(shell: { await IOSLaunch.shellWhenOpen() }) }
        return true
    }
}

/// The store could not be opened. Shown instead of crashing; nothing was deleted by the failed open.
struct IOSStoreFailure: Equatable {
    var message: String
    var backupFolder: URL

    /// What the window says for any error the opener threw (never an empty library). The backups folder is a path, not a read of it.
    init(error: any Error) {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false))
            ?? URL.applicationSupportDirectory
        self.init(message: IOSStoreFailureText.message(for: error),
                  backupFolder: StoreLocations.backupsDirectory(applicationSupportDirectory: support))
    }

    init(message: String, backupFolder: URL) {
        self.message = message
        self.backupFolder = backupFolder
    }
}

enum IOSLaunchResult {
    case ready(IOSShell)
    case failed(IOSStoreFailure)
}

/// Builds the shell once per process, reachable from the App and the app delegate (which runs before any scene).
///
/// The library opens OFF the main thread: `AppContainer.openLive` does every disk step (the schema read, the backup, the open, the folder
/// fix-up) on a background thread and makes the `LibraryStore`, the container and the shell here, on the main actor, once the container
/// exists. A `ModelContainer` is `Sendable`; the `LibraryStore` reads its `mainContext`, which is only touched on the main actor.
@MainActor
enum IOSLaunch {
    /// The process's one gate: the app delegate starts it, the scene reads it.
    static let gate = LaunchGate<IOSShell>()

    /// The shell once the open has ended, waiting for it while it runs; nil when it failed. Go's hooks ask here (a notification action, a
    /// background refresh), so an event that arrives while the library opens is handled once after it, and dropped only for a failed open.
    static func shellWhenOpen(_ gate: LaunchGate<IOSShell> = IOSLaunch.gate) async -> IOSShell? { await gate.readyWhenSettled() }

    /// The launch switches, plus (Debug builds only) the Settings switch for sample data, which takes effect on next launch.
    static func options(from base: LaunchOptions = .current, defaults: UserDefaults = .standard) -> LaunchOptions {
        var options = base
        #if DEBUG
        if defaults.bool(forKey: "IterDebugSampleData") { options.sampleData = true }
        #endif
        return options
    }

    /// The app's clock: the real one, or `-IterNow` (in-memory runs only) so a screenshot can pin the time of day.
    static func clock(_ options: LaunchOptions) -> @Sendable () -> Date {
        guard let fixed = options.fixedNow else { return { Date() } }
        return { fixed }
    }

    /// Starts the open on `gate` (once). `openContainer` is the test seam: a test's opener that holds until released, or throws; nil is
    /// the real one.
    static func begin(_ gate: LaunchGate<IOSShell> = IOSLaunch.gate,
                      after delay: @escaping @MainActor @Sendable () async -> Void = LaunchGate<IOSShell>.liveDelay,
                      openContainer: (@MainActor () async throws -> AppContainer)? = nil) {
        gate.start(after: delay) {
            let container: AppContainer
            if let openContainer { container = try await openContainer() }
            else {
                let launchOptions = Self.options()
                container = try await AppContainer.openLive(options: launchOptions, bundleID: Bundle.main.bundleIdentifier,
                                                            environment: ProcessInfo.processInfo.environment, now: Self.clock(launchOptions),
                                                            whenOlderLibrary: gate.olderLibrarySignal)
            }
            return makeShell(container)
        }
    }

    /// The shell over an open container.
    static func makeShell(_ container: AppContainer) -> IOSShell {
        // Location is asked at launch (When In Use); nothing is gated on the answer. Fixed and inert providers never prompt.
        container.location.start()
        #if DEBUG || ITER_RIG
        PinLoad.seedIfRequested(container)   // -IterSeedPins N (Rig/): in-memory stores only
        MontanaLoad.seedIfRequested(container)   // -IterSeedTrip montana (Rig/): in-memory stores only
        #endif
        let shell = IOSShell(container: container)
        shell.apply(.current)
        return shell
    }

    /// Builds the container once on the calling thread. The app does NOT launch this way (it goes through `begin`); this one is for
    /// tests, which need the result in the same turn. `makeContainer` is injectable so a test can force a failure.
    static func launch(makeContainer: (() throws -> AppContainer)? = nil) -> IOSLaunchResult {
        do {
            let container = try makeContainer?() ?? AppContainer.live(options: options(), bundleID: Bundle.main.bundleIdentifier,
                                                                    environment: ProcessInfo.processInfo.environment,
                                                                    now: Self.clock(options()))
            return .ready(makeShell(container))
        } catch {
            return .failed(IOSStoreFailure(error: error))
        }
    }
}

enum IOSStoreFailureText {
    static func message(for error: any Error) -> String {
        "Iter couldn't open your library. Nothing was deleted. Close Iter and open it again. "
            + "If this keeps happening, your backups are in the folder below.\n\n\(String(describing: error))"
    }
}
