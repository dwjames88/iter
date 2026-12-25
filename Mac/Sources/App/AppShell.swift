import Foundation
import IterFeatures
import IterModel
import IterShell
import IterStore

/// What the app owns once, for every window: the composition root and the models built from it. The real store is only
/// ever reached through `AppContainer.live`'s `StorePlacement`; the shell never computes a store path.
@MainActor
final class AppShell {
    let container: AppContainer
    let library: LibraryModel
    let settings: SettingsModel
    let updates: UpdateController
    let smoke: SmokeSwitches
    /// Which tab the Settings window shows; the Garage's openers set it before asking for the window.
    let settingsTab = SettingsTabSelection()
    /// What opens the Settings window. nil in the app (the window's own `openSettings` action is used); a test sets one so no test opens a real Settings window.
    var settingsOpener: (@MainActor () -> Void)?

    func openSettingsWindow(system: () -> Void) {
        if let settingsOpener { settingsOpener() } else { system() }
    }

    init(container: AppContainer, smoke: SmokeSwitches = .current, updates: UpdateController = .shared) {
        self.container = container
        self.library = container.libraryModel()
        self.settings = container.settingsModel()
        self.updates = updates
        self.smoke = smoke
        // Send files a crash left in the temporary folder: only the owner's own live on-disk launch sweeps (never a test host or the render copy).
        SendFile.sweepAtLaunch(for: container, bundleID: Bundle.main.bundleIdentifier, environment: ProcessInfo.processInfo.environment)
    }

    private var recoveryTaken = false
    /// The smoke run belongs to the first window only.
    var smokeState: SmokeState = .idle

    /// The recovery notice, once: the first window to ask gets it while the store says it still needs showing.
    func takeRecoveryNotice() -> RecoveryInfo? {
        guard !recoveryTaken, let info = container.store.recovered, info.needsNotice else { return nil }
        recoveryTaken = true
        return info
    }

    /// Where Debug actions are offered: Debug builds (which include the render copy and the test host).
    static var debugMenuAvailable: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }
}

/// Where the smoke run (`-IterSmokeQuitAfter`) is.
enum SmokeState: Equatable { case idle, waiting, ready, failed }

/// The store could not be opened. Shown in a plain window; nothing was deleted by the failed open.
struct StoreFailure: Equatable {
    var message: String
    /// The folder that holds the store's backups, for "Show Backups in Finder".
    var backupFolder: URL

    /// What the window says for any error the opener threw (never an empty library). The backups folder is a path, not a read of it.
    init(error: any Error) {
        self.init(message: StoreFailureText.message(for: error), backupFolder: StoreLocations.backupsDirectory())
    }

    init(message: String, backupFolder: URL) {
        self.message = message
        self.backupFolder = backupFolder
    }
}

/// The outcome of launching: a ready shell, or a failure the app can show instead of crashing.
enum LaunchResult {
    case ready(AppShell)
    case failed(StoreFailure)

    /// Builds the container once from the process's switches, on the calling thread. The app does NOT launch this way (it goes through
    /// `MacLaunch`, which opens the store off the main thread); this one is for tests and for in-memory launches that need the
    /// shell in the same turn. `makeContainer` is injectable so a test can force a failure.
    @MainActor
    static func launch(
        options: LaunchOptions = .current,
        bundleID: String? = Bundle.main.bundleIdentifier,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        smoke: SmokeSwitches = .current,
        makeContainer: (() throws -> AppContainer)? = nil
    ) -> LaunchResult {
        do {
            let container = try makeContainer?() ?? AppContainer.live(options: options, bundleID: bundleID, environment: environment)
            return .ready(makeShell(container, smoke: smoke))
        } catch {
            return .failed(StoreFailure(error: error))
        }
    }

    /// The shell over an open container. Location is asked at launch and nothing is gated on the answer (fixed and inert providers do
    /// nothing).
    @MainActor
    static func makeShell(_ container: AppContainer, smoke: SmokeSwitches) -> AppShell {
        container.location.start()
        #if DEBUG || ITER_RIG
        PinLoad.seedIfRequested(container)   // -IterSeedPins N (Rig/): in-memory stores only
        MontanaLoad.seedIfRequested(container)   // -IterSeedTrip montana (Rig/): in-memory stores only
        #endif
        return AppShell(container: container, smoke: smoke)
    }
}

/// The app's launch (DESIGN 2.11, R19-12): the library opens OFF the main thread behind `LaunchGate`, so the window never freezes on a
/// slow or an old library and never shows an empty one in its place.
///
/// What runs where: `AppContainer.openLive` does every disk step (the one-time sandbox copy, the schema read, the backup, the open, the
/// folder fix-up) on a background thread and makes the `LibraryStore`, the container and the shell here, on the main actor, once the
/// container exists. A `ModelContainer` is `Sendable`; the `LibraryStore` reads its `mainContext`, which is only touched here.
@MainActor
enum MacLaunch {
    /// The process's one gate: `IterApp` starts it, the scenes read it.
    static let gate = LaunchGate<AppShell>()
    /// What a Quit does while the library opens (`IterAppDelegate`): it waits for the open to end, success or failure.
    static let quitGate = QuitGate(gate)

    /// Starts the open on `gate` (once). `openContainer` is the test seam: a test's opener that holds until released, or throws; nil is
    /// the real one. `whenReady` runs once with the shell (the app starts the smoke watchdog and the updater there).
    static func begin(
        _ gate: LaunchGate<AppShell> = MacLaunch.gate,
        after delay: @escaping @MainActor @Sendable () async -> Void = LaunchGate<AppShell>.liveDelay,
        options: LaunchOptions = .current,
        bundleID: String? = Bundle.main.bundleIdentifier,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        smoke: SmokeSwitches = .current,
        openContainer: (@MainActor () async throws -> AppContainer)? = nil,
        whenReady: @escaping @MainActor (AppShell) -> Void = { _ in }
    ) {
        gate.start(after: delay) {
            let container: AppContainer
            if let openContainer { container = try await openContainer() }
            else { container = try await AppContainer.openLive(options: options, bundleID: bundleID, environment: environment, whenOlderLibrary: gate.olderLibrarySignal) }
            let shell = LaunchResult.makeShell(container, smoke: smoke)
            whenReady(shell)
            return shell
        }
    }
}

/// The words for a store that would not open.
enum StoreFailureText {
    static func message(for error: any Error) -> String {
        let detail = String(describing: error)
        return "Iter couldn't open your library. Nothing was deleted. Quit Iter, then open it again. "
            + "If this keeps happening, your backups are in the folder below.\n\n\(detail)"
    }
}
