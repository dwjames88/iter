import Foundation
import SwiftData
import IterModel
import IterStore

/// Why the composition root could not be built.
public enum AppContainerError: Error {
    /// A non-real process asked for a store path it may not open.
    case storePlacementRefused(StorePlacement.Refusal)
    /// The one-time copy out of the old App Sandbox container failed. The app does NOT go on to open an empty store,
    /// because the next launch would then see a store and never retry the copy.
    case sandboxMigrationFailed(any Error)
    /// `StoreOpener` could not open the store (the original is untouched; see `StoreOpenError`).
    case storeOpenFailed(any Error)
}

/// Opens the library store for a `StorePlacement`. The only code that calls `StoreOpener`.
///
/// The open has two halves (R19-12, the launch gate): `openStore` does every disk step (the one-time sandbox copy, the schema read, the
/// backup, the open, the folder fix-up) and holds no main-actor state, so the app runs it OFF the main thread; `finish` makes the
/// `LibraryStore`, which reads the container's `mainContext`, and so stays on the main actor. `build` is the two in a row on the
/// caller's thread, for compositions that are already in memory (samples, tests).
@MainActor
enum StoreBuilder {
    struct Built {
        var library: LibraryStore
        var status: StoreStatus
        /// Rewrites the recovery manifest (nil in memory).
        var recoveryWriter: (@MainActor () throws -> Void)?
    }

    /// What the disk half produced: the open container and what the shell reports about it. Holds no `LibraryStore` (that is
    /// main-actor state) and nothing a thread could not carry: a `ModelContainer` is `Sendable`, and the opener is a value.
    struct Opened: Sendable {
        var container: ModelContainer
        var status: StoreStatus
        /// The opener that opened it, which rewrites the recovery manifest later (nil in memory).
        var opener: StoreOpener?
    }

    /// - Parameters:
    ///   - isRealStore: the placement is the owner's real store: backups go to the real backups folder and the one-time
    ///     sandbox migration runs first.
    static func build(placement: StorePlacement, isRealStore: Bool, bundleID: String?, backupsDirectory: URL?,
                      clock: @escaping @Sendable () -> Date) throws -> Built {
        finish(try openStore(placement: placement, isRealStore: isRealStore, bundleID: bundleID, backupsDirectory: backupsDirectory,
                             containers: .live, clock: clock), clock: clock)
    }

    /// `openStore` on a background thread. The caller's actor is free while it runs. Every error is the one `openStore` throws.
    static func openOffMain(placement: StorePlacement, isRealStore: Bool, bundleID: String?, backupsDirectory: URL?,
                            containers: StoreContainerFactory, clock: @escaping @Sendable () -> Date,
                            olderLibraryFound: (@Sendable (StoreSchemaVersion) -> Void)? = nil) async throws -> Opened {
        try await Task.detached(priority: .userInitiated) {
            try StoreBuilder.openStore(placement: placement, isRealStore: isRealStore, bundleID: bundleID, backupsDirectory: backupsDirectory,
                                       containers: containers, clock: clock, olderLibraryFound: olderLibraryFound)
        }.value
    }

    /// The `LibraryStore` over an opened container. Main actor: `LibraryStore` reads `container.mainContext`.
    static func finish(_ opened: Opened, clock: @escaping @Sendable () -> Date) -> Built {
        let library = LibraryStore(container: opened.container, clock: clock)
        guard let opener = opened.opener else { return Built(library: library, status: opened.status, recoveryWriter: nil) }
        return Built(library: library, status: opened.status, recoveryWriter: { try opener.markRecoveryNoticeShown() })
    }

    /// Every disk step, none of the main actor's state. Safe on any thread: it touches only its arguments and the files they name.
    nonisolated static func openStore(placement: StorePlacement, isRealStore: Bool, bundleID: String?, backupsDirectory: URL?,
                                      containers: StoreContainerFactory, clock: @escaping @Sendable () -> Date,
                                      olderLibraryFound: (@Sendable (StoreSchemaVersion) -> Void)? = nil) throws -> Opened {
        switch placement {
        case .inMemory:
            return Opened(container: try IterStoreSchema.makeInMemoryContainer(), status: StoreStatus(placement: placement), opener: nil)
        case .file(let url):
            if isRealStore { try migrateSandbox(bundleID: bundleID) }
            let backups = backupsDirectory ?? url.deletingLastPathComponent().appending(path: "Backups", directoryHint: .isDirectory)
            let opener = StoreOpener(storeURL: url, backupsDirectory: backups, clock: clock, containers: containers,
                                     olderLibraryFound: olderLibraryFound)
            let outcome: StoreOpenOutcome
            do { outcome = try opener.open() } catch { throw AppContainerError.storeOpenFailed(error) }
            let status = StoreStatus(placement: placement, activeURL: outcome.activeURL, recovered: outcome.recovered,
                                     backupFolder: outcome.backupFolder)
            return Opened(container: outcome.container, status: status, opener: opener)
        }
    }

    private nonisolated static func migrateSandbox(bundleID: String?) throws {
#if os(macOS)
        guard let bundleID else { return }
        do {
            try StoreLocation.migrateFromSandboxContainer(bundleIdentifier: bundleID)
        } catch {
            throw AppContainerError.sandboxMigrationFailed(error)
        }
        StoreLocation.migratePreferencesFromSandboxContainer(bundleIdentifier: bundleID)
#endif
    }
}
