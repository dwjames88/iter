import Foundation
import CoreData
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// V5 to V6 on the committed V5 fixture (`Fixtures/stores/v5/`, written by the V5 build with every V5 column set): the oracle for
/// the upgrade. Every test opens COPIES in a fresh temporary folder (`V5Sandbox`, which refuses any other place) and checks at the
/// end that the committed files are untouched. What a V5 open of the fixture gives is `expected.json`; a V6 open must give the
/// same for every V5 column, and the default for every V6 column. That the frozen V5 copy carries the fixture's own hashes is
/// `V5FixtureHashTests`.
@Suite("V5 fixture to V6")
struct V5FixtureUpgradeTests {
    /// The clock `expected.json` was made with: the folders an open flattens are stamped with it.
    static let openedAt = V5FixtureData.openedAt
    static var backupName: String { StoreBackup.folderName(for: openedAt, prefix: "pre-v6-") }

    struct Copy {
        let dir: URL
        var url: URL { dir.appending(path: "Iter.store") }
        var backups: URL { dir.appending(path: "Backups", directoryHint: .isDirectory) }
        var scratch: URL { dir.appending(path: "scratch", directoryHint: .isDirectory) }
        func remove() { try? FileManager.default.removeItem(at: dir) }
    }

    /// A copy of the committed store in a fresh sandbox folder, with an empty scratch folder beside it.
    static func copy(_ label: String) throws -> Copy {
        let copy = Copy(dir: try V5Sandbox.copyStore(from: V5Committed.folder, label: label))
        try V5Sandbox.requireInsideTemp(copy.url)
        try FileManager.default.createDirectory(at: copy.scratch, withIntermediateDirectories: true)
        return copy
    }

    static func opener(_ copy: Copy, files: any StoreFileOperations = DefaultStoreFileOperations(),
                       containers: StoreContainerFactory = .live,
                       exportTrip: (@Sendable (Trip, Date) throws -> Data)? = nil) -> StoreOpener {
        let now = openedAt
        if let exportTrip {
            return StoreOpener(storeURL: copy.url, backupsDirectory: copy.backups, clock: { now }, files: files, containers: containers,
                               scratchDirectory: copy.scratch, exportTrip: exportTrip)
        }
        return StoreOpener(storeURL: copy.url, backupsDirectory: copy.backups, clock: { now }, files: files, containers: containers,
                           scratchDirectory: copy.scratch)
    }

    static func expected() throws -> V5Dump {
        try V5Dump.decode(Data(contentsOf: V5Committed.folder.appending(path: "expected.json")))
    }

    static func versionIdentifiers(of url: URL) throws -> [String]? {
        try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url, options: nil)[NSStoreModelVersionIdentifiersKey]
            as? [String]
    }

    /// Every V5 column of all eight entities as `expected.json` says; every V6 column at its default; no vehicle.
    static func assertUpgraded(_ container: ModelContainer, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let expected = try Self.expected()
        let context = ModelContext(container)
        let actual = try V5Dump.read(from: context, fixture: expected.fixture, writtenSchemaVersion: expected.writtenSchemaVersion,
                                     generator: expected.generator, flattenedFolderIDs: expected.flattenedFolderIDs)
        let differences = try V5DumpComparison.differences(expected: expected, actual: actual)
        #expect(differences.isEmpty, Comment(rawValue: differences.prefix(40).joined(separator: "\n")), sourceLocation: sourceLocation)
        let trips = try context.fetch(FetchDescriptor<TripRecord>())
        let stops = try context.fetch(FetchDescriptor<StopRecord>())
        #expect(trips.count == expected.trips.count && stops.count == expected.stops.count, sourceLocation: sourceLocation)
        #expect(trips.allSatisfy { Self.atLiteralDefaults($0) }, "every V6 trip column at its default", sourceLocation: sourceLocation)
        #expect(stops.allSatisfy { Self.atLiteralDefaults($0) }, "every V6 stop column at its default", sourceLocation: sourceLocation)
        #expect(try context.fetchCount(FetchDescriptor<VehicleRecord>()) == 0, "no vehicle", sourceLocation: sourceLocation)
    }

    /// Every V6 column of a trip at the literal default the migration must give it: nil, "" or false.
    static func atLiteralDefaults(_ t: TripRecord) -> Bool {
        guard t.vehicleID == nil, t.fuelBasisRaw == nil, t.customMPG == nil, t.gasPriceMilli == nil, t.gasPriceSetAt == nil,
              t.gasPriceGradeRaw == nil, t.electricityPriceMilli == nil, t.dayStartMinutes == nil else { return false }
        guard t.dayStartOverridesRaw == "", t.drivingLimitMinutes == nil, t.latestArrivalMinutes == nil, t.fuelGradeRaw == nil,
              t.transferTimingDefaultRaw == nil, t.nightlyBudgetCents == nil, t.fuelReservePercent == nil else { return false }
        return !t.avoidTolls && !t.avoidHighways
    }

    static func atLiteralDefaults(_ s: StopRecord) -> Bool {
        guard s.roleRaw == nil, !s.isSkipped, s.stayNights == nil, s.stayTotalCents == nil, s.stayURL == nil,
              s.stayConfirmation == nil else { return false }
        return s.stayNotes == nil && s.stayMapItemID == nil && s.fuelPriceMilli == nil && s.fuelPriceSetAt == nil && s.fuelPriceGradeRaw == nil
    }

    /// A failed rehearsal or backup, before the store itself is opened, left the copy as it was: its bytes, still V5, no backup
    /// folder, nothing in the scratch folder, no recovered store and no manifest.
    static func assertUntouched(_ copy: Copy, _ before: [String: String?], sourceLocation: SourceLocation = #_sourceLocation) throws {
        #expect(try TestSupport.storeHashes(dir: copy.dir) == before, "the store's bytes", sourceLocation: sourceLocation)
        let backups = FileManager.default.fileExists(atPath: copy.backups.path) ? TestSupport.names(in: copy.backups) : []
        #expect(backups.isEmpty, "a backup folder was left: \(backups)", sourceLocation: sourceLocation)
        #expect(TestSupport.names(in: copy.scratch).isEmpty, "the scratch folder is empty", sourceLocation: sourceLocation)
        #expect(!TestSupport.names(in: copy.dir).contains { $0.contains("recovered") || $0 == RecoveryManifest.fileName },
                sourceLocation: sourceLocation)
        #expect(try StoreSchemaDetector.detect(storeURL: copy.url) == .v5, sourceLocation: sourceLocation)
    }

    // MARK: The upgrade

    /// Through the opener, as the app opens a store: a backup first, then the upgrade.
    @Test func theOpenerBacksUpTheFixtureThenUpgradesItAndEveryRecordIsAsExpected() throws {
        try V5Committed.unchanged {
            let copy = try Self.copy("upgrade")
            defer { copy.remove() }
            let expected = try Self.expected()
            let before = try TestSupport.storeHashes(dir: copy.dir)
            do {
                let outcome = try Self.opener(copy).open()
                let folder = try #require(outcome.backupFolder)
                #expect(folder.lastPathComponent == Self.backupName && outcome.recovered == nil && outcome.activeURL == copy.url)
                #expect(try TestSupport.storeHashes(dir: folder) == before, "the backup's raw files are the copy's, as before the open")
                let info = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: "backup.json")))
                    as? [String: Any])
                #expect(info["schemaVersionFound"] as? String == "5.0.0")
                let expectedCounts: [String: Int] = [
                    "trips": expected.trips.count, "stops": expected.stops.count, "places": expected.places.count,
                    "folders": expected.folders.count, "runs": expected.tripRuns.count, "visits": expected.stopVisits.count,
                    "tombstones": expected.deletions.count, "syncPeers": expected.syncPeers.count, "vehicles": 0,
                ]
                #expect(info["counts"] as? [String: Int] == expectedCounts)
                #expect(TestSupport.names(in: folder).filter { $0.hasSuffix(".iter") }.count == expected.trips.count, "one file per trip")
                #expect(TestSupport.names(in: copy.scratch).isEmpty, "nothing is left in the scratch folder")
                try Self.assertUpgraded(outcome.container)
            }
            #expect(try Self.versionIdentifiers(of: copy.url) == ["6.0.0"])
            #expect(try StoreSchemaDetector.detect(storeURL: copy.url) == .v6)
            let again = try Self.opener(copy).open()
            #expect(again.backupFolder == nil && TestSupport.names(in: copy.backups) == [Self.backupName], "no second backup")
            try Self.assertUpgraded(again.container)
        }
    }

    /// The full plan alone, with no opener, gives the same records once the fixup every open runs has run with `expected.json`'s
    /// clock.
    @Test func thePlainContainerUpgradesTheFixtureToTheSameRecords() throws {
        try V5Committed.unchanged {
            let copy = try Self.copy("plain")
            defer { copy.remove() }
            do {
                let container = try IterStoreSchema.makeContainer(url: copy.url)
                _ = try FolderFlatten.flattenFolders(in: ModelContext(container), now: Self.openedAt)
                try Self.assertUpgraded(container)
            }
            #expect(try Self.versionIdentifiers(of: copy.url) == ["6.0.0"])
        }
    }

    /// A recovery manifest names a copy of the fixture (a store the V5 app recovered): it is backed up before it is upgraded.
    @Test func aManifestNamingTheFixtureBacksItUpBeforeTheUpgrade() throws {
        try V5Committed.unchanged {
            let dir = try V5Sandbox.makeDirectory("manifest")
            defer { try? FileManager.default.removeItem(at: dir) }
            let activeName = "Iter-recovered-2026-11-30-120000.store"
            for suffix in ["", "-wal", "-shm"] {
                let from = try V5Committed.folder.appending(path: "Iter.store" + suffix)
                guard FileManager.default.fileExists(atPath: from.path) else { continue }
                try FileManager.default.copyItem(at: from, to: dir.appending(path: activeName + suffix))
            }
            let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
            let manifest = RecoveryManifest(activeFileName: activeName, originalFileName: "Iter.store",
                                            backupFolder: backups.appending(path: "pre-v5-2026-11-30-120000").path,
                                            recoveredAt: V5FixtureData.clockStart, noticeShown: true, skippedFiles: [])
            try RecoveryManifest.encoder().encode(manifest).write(to: dir.appending(path: RecoveryManifest.fileName))
            let before = try TestSupport.storeHashes(dir: dir, storeName: activeName)
            let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            let now = Self.openedAt
            do {
                let outcome = try StoreOpener(storeURL: dir.appending(path: "Iter.store"), backupsDirectory: backups, clock: { now },
                                              scratchDirectory: scratch).open()
                #expect(outcome.activeURL.lastPathComponent == activeName)
                #expect(outcome.backupFolder?.lastPathComponent == Self.backupName, "the open reports the backup it just made")
                try Self.assertUpgraded(outcome.container)
            }
            let folder = backups.appending(path: Self.backupName, directoryHint: .isDirectory)
            #expect(try TestSupport.storeHashes(dir: folder, storeName: activeName) == before)
            #expect(try StoreSchemaDetector.detect(storeURL: dir.appending(path: activeName)) == .v6)
        }
    }

    // MARK: One backup, and no leftovers

    /// A V5 store whose open fails is backed up once while its bytes are unchanged: a second failed open makes no second backup, and
    /// the open that succeeds reports the backup it relied on.
    @Test func aStoreWhoseOpenFailsIsBackedUpOnceWhileItsBytesAreUnchanged() throws {
        try V5Committed.unchanged {
            let copy = try Self.copy("one-backup")
            defer { copy.remove() }
            let failing = StoreContainerFactory.failingCurrent(for: copy.url)
            for _ in 0..<2 {
                #expect { try Self.opener(copy, containers: failing).open() } throws: { error in
                    if case StoreOpenError.openFailed = error { true } else { false }
                }
            }
            #expect(TestSupport.names(in: copy.backups) == [Self.backupName], "one backup for the same bytes")
            let outcome = try Self.opener(copy).open()
            #expect(outcome.backupFolder?.lastPathComponent == Self.backupName)
            try Self.assertUpgraded(outcome.container)
        }
    }

    /// Bytes that differ from the newest backup's are backed up again.
    @Test func aStoreWhoseBytesDifferFromItsNewestBackupIsBackedUpAgain() throws {
        try V5Committed.unchanged {
            let copy = try Self.copy("changed")
            defer { copy.remove() }
            let failing = StoreContainerFactory.failingCurrent(for: copy.url)
            #expect { try Self.opener(copy, containers: failing).open() } throws: { _ in true }
            let saved = copy.backups.appending(path: Self.backupName).appending(path: "Iter.store")
            let handle = try FileHandle(forWritingTo: saved)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data([0]))
            try handle.close()
            #expect { try Self.opener(copy, containers: failing).open() } throws: { _ in true }
            #expect(TestSupport.names(in: copy.backups) == [Self.backupName, Self.backupName + "-2"])
        }
    }

    /// Copies a crash left in the scratch folder are removed at the next open once more than an hour old. A fresh one (another
    /// open's, still in use) and anything else stay.
    @Test func leftoverDetectionAndBackupCopiesAreRemovedAtTheNextOpen() throws {
        let dir = try V5Sandbox.makeDirectory("sweep")
        defer { try? FileManager.default.removeItem(at: dir) }
        let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
        let now = Date()
        func make(_ name: String, age: TimeInterval) throws -> URL {
            let url = scratch.appending(path: name, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: url.path)
            return url
        }
        let oldDetect = try make("iter-detect-OLD", age: 7_200), oldBackup = try make("iter-backup-scratch-OLD", age: 7_200)
        let fresh = try make("iter-detect-FRESH", age: 60), other = try make("keep-me", age: 7_200)
        _ = try StoreOpener(storeURL: dir.appending(path: "Iter.store"), backupsDirectory: dir.appending(path: "Backups", directoryHint: .isDirectory),
                            clock: { now }, scratchDirectory: scratch).open()
        let fm = FileManager.default
        #expect(!fm.fileExists(atPath: oldDetect.path) && !fm.fileExists(atPath: oldBackup.path))
        #expect(fm.fileExists(atPath: fresh.path) && fm.fileExists(atPath: other.path))
    }

    // MARK: When it fails, nothing of his is touched

    /// The rehearsal (the V6 open of the backup's scratch copy) fails: `backupFailed`, and the store is as it was.
    @Test func aRehearsalThatFailsLeavesTheFixtureUntouched() throws {
        try V5Committed.unchanged {
            let copy = try Self.copy("rehearsal")
            defer { copy.remove() }
            let before = try TestSupport.storeHashes(dir: copy.dir)
            let scratchRoot = copy.scratch.standardizedFileURL.path + "/"
            let rehearsalFails = StoreContainerFactory(
                openCurrent: { url in
                    if url.standardizedFileURL.path.hasPrefix(scratchRoot) { throw InjectedFailure(label: "rehearsal") }
                    return try StoreContainerFactory.live.openCurrent(url)
                },
                openLegacyV4: StoreContainerFactory.live.openLegacyV4)
            #expect { try Self.opener(copy, containers: rehearsalFails).open() } throws: { error in
                if case StoreOpenError.backupFailed = error { true } else { false }
            }
            try Self.assertUntouched(copy, before)
        }
    }

    /// The rehearsal passes and the real open fails: `openFailed`, no recovered store and no manifest, and the backup made before the
    /// attempt kept; the opener adds no change of its own (the store's bytes, still V5). The injected failure comes before anything
    /// migrates, so this does not show what a real failed migration leaves.
    @Test func aRealOpenThatFailsAfterTheRehearsalStopsAndKeepsTheBackup() throws {
        try V5Committed.unchanged {
            let copy = try Self.copy("real-open")
            defer { copy.remove() }
            let before = try TestSupport.storeHashes(dir: copy.dir)
            #expect { try Self.opener(copy, containers: .failingCurrent(for: copy.url)).open() } throws: { error in
                if case StoreOpenError.openFailed = error { true } else { false }
            }
            #expect(try TestSupport.storeHashes(dir: copy.dir) == before)
            #expect(TestSupport.names(in: copy.backups) == [Self.backupName], "the backup is kept")
            #expect(TestSupport.names(in: copy.scratch).isEmpty)
            #expect(!TestSupport.names(in: copy.dir).contains { $0.contains("recovered") || $0 == RecoveryManifest.fileName })
            #expect(try StoreSchemaDetector.detect(storeURL: copy.url) == .v5)
        }
    }

    /// Each file failure the older stores' backup is tested for, at the same point of the V5 backup.
    enum FileFailure: String, CaseIterable, Sendable {
        /// Copies 1 to 3 are the store's raw files; 4 to 6 the rehearsal's scratch copy.
        case copyTheStore, copyTheWAL, copyTheSHM, copyForTheRehearsal
        /// Each raw file is copied under a temporary name, then renamed.
        case rename
        /// The scratch copy is removed, then the marker, last.
        case removeTheMarker
        /// Writes: the marker, then one per trip.
        case writeATripFile
        /// The second trip's file.
        case exportATrip

        var failFrom: [FlakyFileOperations.Operation: Int] {
            switch self {
            case .copyTheStore: [.copy: 1]
            case .copyTheWAL: [.copy: 2]
            case .copyTheSHM: [.copy: 3]
            case .copyForTheRehearsal: [.copy: 5]
            case .rename: [.move: 2]
            case .removeTheMarker: [.remove: 2]
            case .writeATripFile: [.write: 3]
            case .exportATrip: [:]
            }
        }
    }

    @Test(arguments: FileFailure.allCases)
    func aFileFailureDuringTheBackupLeavesTheFixtureUntouched(_ failure: FileFailure) throws {
        try V5Committed.unchanged {
            let copy = try Self.copy("file-\(failure.rawValue)")
            defer { copy.remove() }
            let before = try TestSupport.storeHashes(dir: copy.dir)
            let exported = Counter()
            let opener = failure == .exportATrip
                ? Self.opener(copy, exportTrip: { trip, date in
                    if exported.next() == 2 { throw InjectedFailure(label: "export") }
                    return try ITERFileV1(trip: trip, exportedAt: date).encoded()
                })
                : Self.opener(copy, files: FlakyFileOperations(failFrom: failure.failFrom))
            #expect { try opener.open() } throws: { error in
                if case StoreOpenError.backupFailed = error { true } else { false }
            }
            try Self.assertUntouched(copy, before)
        }
    }
}
