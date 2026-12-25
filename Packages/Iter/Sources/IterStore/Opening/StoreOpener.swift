import Foundation
import SwiftData
import IterModel

/// Opens the store safely (blueprint §5.3 steps 2, 3 and 5):
///
/// 1. A recovery manifest next to the store that names an existing file wins: that file is opened, never re-recovered. It is
///    detected as the store is, and backed up first if it is older than the current version.
/// 2. No store file: a fresh store at the current version, no backup.
/// 3. The store's schema is read from its metadata WITHOUT opening it with SwiftData. Already current: open, no backup.
/// 4. Older: a store from the old app (V1 to V4) is first opened with the full plan on a scratch copy; if that fails the open stops
///    with `openFailed`, no backup and no manifest are written, and the file stays as it was. Then back up (raw files, then every
///    trip as `.iter` v1 from a scratch copy). Any failure removes the partial backup and throws `StoreOpenError.backupFailed`; the
///    real store is not opened and not touched.
/// 5. Open the real store with the full plan. If that throws, the open stops with `openFailed`, whatever the version: no store is
///    rebuilt or replaced, no manifest is written, and the backup (the store's files from before the upgrade began) is kept. A store
///    from the old app that got through the first of its two stages stays at that stage; the next open carries on from there. The
///    original file is never deleted, moved or replaced.
/// 6. Every successful open runs `flattenFolders`.
public struct StoreOpener: Sendable {
    public var storeURL: URL
    public var backupsDirectory: URL
    public var clock: @Sendable () -> Date
    public var files: any StoreFileOperations
    public var containers: StoreContainerFactory
    /// Where the scratch copy for the `.iter` export is made.
    public var scratchDirectory: URL
    /// Encodes a trip as an `.iter` v1 file (injectable so a test can make the export fail).
    public var exportTrip: @Sendable (Trip, Date) throws -> Data
    /// Called once per `open()`, on the thread that runs it, with the version found, the moment the opener has found a library older than
    /// this build's and before it rehearses, backs up or upgrades anything (DESIGN 2.11, R19-12: "Updating Your Library"). Not called for a
    /// current library or for none, and not again for the same library's next open, which finds it current.
    public var olderLibraryFound: (@Sendable (StoreSchemaVersion) -> Void)?

    public init(storeURL: URL, backupsDirectory: URL,
                clock: @escaping @Sendable () -> Date = { Date() },
                files: any StoreFileOperations = DefaultStoreFileOperations(),
                containers: StoreContainerFactory = .live,
                scratchDirectory: URL = FileManager.default.temporaryDirectory,
                exportTrip: @escaping @Sendable (Trip, Date) throws -> Data = { trip, date in
                    try ITERFileV1(trip: trip, exportedAt: date).encoded()
                },
                olderLibraryFound: (@Sendable (StoreSchemaVersion) -> Void)? = nil) {
        self.storeURL = storeURL
        self.backupsDirectory = backupsDirectory
        self.clock = clock
        self.files = files
        self.containers = containers
        self.scratchDirectory = scratchDirectory
        self.exportTrip = exportTrip
        self.olderLibraryFound = olderLibraryFound
    }

    private var directory: URL { storeURL.deletingLastPathComponent() }
    private var manifestURL: URL { directory.appending(path: RecoveryManifest.fileName) }

    public func open() throws -> StoreOpenOutcome {
        StoreBackup.removeLeftoverScratch(in: scratchDirectory, now: clock())
        // 1. A recovered store, if the manifest names one that exists.
        if let manifest = readManifest() {
            let active = directory.appending(path: manifest.activeFileName)
            if files.fileExists(at: active) {
                let found = try detect(active)
                if found < .current { olderLibraryFound?(found) }
                let backup = found < .current ? try backUp(active, found: found) : nil
                let container: ModelContainer
                do { container = try containers.openCurrent(active) } catch { throw StoreOpenError.openFailed(error) }
                flatten(container)
                return StoreOpenOutcome(container: container, activeURL: active,
                                        backupFolder: backup ?? URL(filePath: manifest.backupFolder, directoryHint: .isDirectory),
                                        recovered: info(from: manifest))
            }
        }

        // 2. No store yet.
        guard files.fileExists(at: storeURL) else {
            try files.createDirectory(at: directory)
            let container: ModelContainer
            do { container = try containers.openCurrent(storeURL) } catch { throw StoreOpenError.openFailed(error) }
            flatten(container)
            return StoreOpenOutcome(container: container, activeURL: storeURL, backupFolder: nil, recovered: nil)
        }

        // 3. Which schema is it?
        let found = try detect(storeURL)

        if found == .current {
            let container: ModelContainer
            do { container = try containers.openCurrent(storeURL) } catch { throw StoreOpenError.openFailed(error) }
            flatten(container)
            return StoreOpenOutcome(container: container, activeURL: storeURL, backupFolder: nil, recovered: nil)
        }

        // 4. Older: the old app's store is opened on a copy first, then backed up before anything opens it.
        olderLibraryFound?(found)
        if found < .v5 { try rehearse(storeURL) }
        let backupFolder = try backUp(storeURL, found: found)

        // 5. Open the real store with the full plan; if that fails, stop.
        do {
            let container = try containers.openCurrent(storeURL)
            flatten(container)
            return StoreOpenOutcome(container: container, activeURL: storeURL, backupFolder: backupFolder, recovered: nil)
        } catch {
            throw StoreOpenError.openFailed(error)
        }
    }

    private func detect(_ url: URL) throws -> StoreSchemaVersion {
        let found: StoreSchemaVersion?
        do { found = try StoreSchemaDetector.detectOnCopy(storeURL: url, scratchDirectory: scratchDirectory) } catch { throw StoreOpenError.schemaDetectionFailed(error) }
        guard let found else { throw StoreOpenError.unrecognizedSchema }
        return found
    }

    /// Opens a copy of the store with the full plan in the scratch folder, and removes the copy on every path. A failure is
    /// `openFailed`: the store itself was never opened.
    private func rehearse(_ url: URL) throws {
        let fm = FileManager.default
        let copy = scratchDirectory.appending(path: "iter-backup-scratch-rehearsal-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: copy) }
        do {
            try fm.createDirectory(at: copy, withIntermediateDirectories: true)
            for name in StoreBackup.storeItemNames(for: url) {
                let source = url.deletingLastPathComponent().appending(path: name)
                if fm.fileExists(atPath: source.path) { try fm.copyItem(at: source, to: copy.appending(path: name)) }
            }
            try autoreleasepool { _ = try containers.openCurrent(copy.appending(path: url.lastPathComponent)) }
        } catch {
            throw StoreOpenError.openFailed(error)
        }
    }

    private func backUp(_ url: URL, found: StoreSchemaVersion) throws -> URL {
        let backup = StoreBackup(storeURL: url, backupsDirectory: backupsDirectory, scratchDirectory: scratchDirectory,
                                 files: files, containers: containers, exportTrip: exportTrip, now: clock())
        do { return try backup.make(foundVersion: found) } catch { throw StoreOpenError.backupFailed(error) }
    }

    /// Marks the one-time recovery notice as shown (rewrites the manifest). No-op when there is no manifest.
    public func markRecoveryNoticeShown() throws {
        guard var manifest = readManifest() else { return }
        manifest.noticeShown = true
        try files.write(try RecoveryManifest.encoder().encode(manifest), to: manifestURL)
    }

    // MARK: - Recovery

    /// Not reached: a failed open stops (step 5). Kept in case rebuilding from the backup is wanted back.
    private func recover(from backupFolder: URL, openError: any Error) throws -> StoreOpenOutcome {
        let fm = FileManager.default
        let now = clock()
        let base = storeURL.deletingPathExtension().lastPathComponent
        var name = "\(base)-recovered-\(StoreBackup.timestamp(now)).store"
        var n = 2
        while files.fileExists(at: directory.appending(path: name)) {
            name = "\(base)-recovered-\(StoreBackup.timestamp(now))-\(n).store"
            n += 1
        }
        let recoveredURL = directory.appending(path: name)
        func discardRecovered() {
            for item in StoreBackup.storeItemNames(for: recoveredURL) { try? fm.removeItem(at: directory.appending(path: item)) }
        }
        do {
            let container = try containers.openCurrent(recoveredURL)
            let result = try RecoveryImporter.importBackup(from: backupFolder, into: container, files: files, now: now)
            let manifest = RecoveryManifest(activeFileName: name, originalFileName: storeURL.lastPathComponent,
                                            backupFolder: backupFolder.path, recoveredAt: now, noticeShown: false,
                                            skippedFiles: result.skipped)
            try files.write(try RecoveryManifest.encoder().encode(manifest), to: manifestURL)
            flatten(container)
            return StoreOpenOutcome(container: container, activeURL: recoveredURL, backupFolder: backupFolder,
                                    recovered: info(from: manifest))
        } catch {
            discardRecovered()
            throw StoreOpenError.recoveryFailed(open: openError, recovery: error)
        }
    }

    private func readManifest() -> RecoveryManifest? {
        guard files.fileExists(at: manifestURL), let data = try? files.read(manifestURL) else { return nil }
        return try? RecoveryManifest.decoder().decode(RecoveryManifest.self, from: data)
    }

    private func info(from manifest: RecoveryManifest) -> RecoveryInfo {
        RecoveryInfo(activeURL: directory.appending(path: manifest.activeFileName),
                     originalURL: directory.appending(path: manifest.originalFileName),
                     backupFolder: URL(filePath: manifest.backupFolder, directoryHint: .isDirectory),
                     recoveredAt: manifest.recoveredAt, noticeShown: manifest.noticeShown, skippedFiles: manifest.skippedFiles)
    }

    /// Runs the per-open fixup. Not fatal: a failure here leaves the folders as they were and the next open retries.
    private func flatten(_ container: ModelContainer) {
        let context = ModelContext(container)
        _ = try? FolderFlatten.flattenFolders(in: context, now: clock())
    }
}
