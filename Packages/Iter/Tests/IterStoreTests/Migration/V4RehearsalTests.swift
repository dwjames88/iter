import Foundation
import SwiftData
import Testing
@testable import IterStore

/// A store from the old app is opened with the full plan on a scratch copy before the store itself is.
@Suite struct V4RehearsalTests {
    /// The copy cannot be opened: the open stops with `openFailed`, the store is never opened and is byte for byte as it was, still
    /// V4; no manifest, no recovered store, no backup; the copy is gone.
    @Test func anOldStoreWhoseCopyCannotBeOpenedStopsAndIsLeftAsItWas() throws {
        let dir = try TestSupport.copyFixtureStore("v4-realistic")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
        let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let before = try TestSupport.storeHashes(dir: dir)
        let real = url.standardizedFileURL
        let realOpens = Counter()
        let copyFails = StoreContainerFactory(
            openCurrent: { requested in
                guard requested.standardizedFileURL == real else { throw InjectedFailure(label: "the copy's open") }
                _ = realOpens.next()
                return try StoreContainerFactory.live.openCurrent(requested)
            },
            openLegacyV4: StoreContainerFactory.live.openLegacyV4)
        let opener = StoreOpener(storeURL: url, backupsDirectory: backups, containers: copyFails, scratchDirectory: scratch)
        #expect { try opener.open() } throws: { error in
            if case StoreOpenError.openFailed = error { true } else { false }
        }
        #expect(realOpens.value == 0, "the store itself is never opened")
        #expect(try TestSupport.storeHashes(dir: dir) == before)
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v4)
        #expect(!TestSupport.names(in: dir).contains { $0.contains("recovered") || $0 == RecoveryManifest.fileName })
        #expect(TestSupport.names(in: backups).isEmpty, "no backup")
        #expect(TestSupport.names(in: scratch).isEmpty, "the copy is removed")
    }

    /// The copy opens: the store is backed up and opened as before, and the copy is gone.
    @Test func anOldStoreWhoseCopyOpensIsBackedUpAndOpened() throws {
        let dir = try TestSupport.copyFixtureStore("v4-realistic")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
        let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let outcome = try StoreOpener(storeURL: url, backupsDirectory: backups, scratchDirectory: scratch).open()
        #expect(outcome.recovered == nil && outcome.activeURL.standardizedFileURL == url.standardizedFileURL)
        #expect(TestSupport.names(in: backups).filter { $0.hasPrefix("pre-v5-") }.count == 1)
        #expect(TestSupport.names(in: scratch).isEmpty, "the copy is removed")
    }

    /// The copy opens but the real open fails: the open stops with `openFailed`, writes no manifest, leaves no recovered store, adds no
    /// change of its own to the store's files, and keeps its one backup, made after the copy opened.
    /// It does not show what a real failed migration leaves: the injected failure throws before anything migrates.
    @Test func theOpenerAddsNoChangeOfItsOwnWhenAnOldStoresRealOpenFails() throws {
        let dir = try TestSupport.copyFixtureStore("v4-realistic")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
        let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let before = try TestSupport.storeHashes(dir: dir)
        let real = url.standardizedFileURL
        let copyOpens = Counter()
        let realFails = StoreContainerFactory(
            openCurrent: { requested in
                guard requested.standardizedFileURL != real else { throw InjectedFailure(label: "the real open") }
                _ = copyOpens.next()
                return try StoreContainerFactory.live.openCurrent(requested)
            },
            openLegacyV4: StoreContainerFactory.live.openLegacyV4)
        let opener = StoreOpener(storeURL: url, backupsDirectory: backups, containers: realFails, scratchDirectory: scratch)
        #expect { try opener.open() } throws: { error in
            if case StoreOpenError.openFailed = error { true } else { false }
        }
        #expect(copyOpens.value == 1, "the copy opened: the rehearsal passed")
        #expect(try TestSupport.storeHashes(dir: dir) == before, "the opener adds no change of its own")
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v4)
        #expect(!TestSupport.names(in: dir).contains { $0.contains("-recovered-") || $0 == RecoveryManifest.fileName })
        #expect(TestSupport.names(in: backups).count == 1 && TestSupport.names(in: backups).allSatisfy { $0.hasPrefix("pre-v5-") },
                "its one backup")
        #expect(TestSupport.names(in: scratch).isEmpty, "the copy is removed")
    }

    /// An old store whose real open got through its first stage (V4 to V5, made here by hand) and then failed stays at V5; its
    /// `pre-v5-` backup holds the store's files from before the upgrade began. The next launch carries on: the V5 store is backed up
    /// (`pre-v6-`) and upgraded, every record is what a clean upgrade of the old store gives, and both backups are kept.
    @MainActor @Test func anOldStoreLeftAtItsFirstStageCarriesOnAtTheNextLaunchAndKeepsBothBackups() throws {
        let fm = FileManager.default
        let dir = try TestSupport.copyFixtureStore("v4-realistic")
        defer { try? fm.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
        let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        let before = try TestSupport.storeHashes(dir: dir)
        let real = url.standardizedFileURL
        let firstStageThenFail = StoreContainerFactory(
            openCurrent: { requested in
                guard requested.standardizedFileURL == real else { return try StoreContainerFactory.live.openCurrent(requested) }
                try autoreleasepool {
                    let schema = Schema(versionedSchema: IterSchemaV5.self)
                    _ = try ModelContainer(for: schema, migrationPlan: V6DowngradeTests.PlanToV5.self,
                                           configurations: [ModelConfiguration(schema: schema, url: requested, cloudKitDatabase: .none)])
                }
                throw InjectedFailure(label: "the V5 to V6 stage")
            },
            openLegacyV4: StoreContainerFactory.live.openLegacyV4)
        let first = Date(timeIntervalSince1970: 1_812_000_000)
        let next = first.addingTimeInterval(86_400)
        let failing = StoreOpener(storeURL: url, backupsDirectory: backups, clock: { first }, containers: firstStageThenFail,
                                  scratchDirectory: scratch)
        #expect { try failing.open() } throws: { error in
            if case StoreOpenError.openFailed = error { true } else { false }
        }
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v5, "the first stage stays")
        let old = try #require(TestSupport.names(in: backups).first { $0.hasPrefix("pre-v5-") })
        #expect(try TestSupport.storeHashes(dir: backups.appending(path: old)) == before, "the store's files from before the upgrade began")

        let outcome = try StoreOpener(storeURL: url, backupsDirectory: backups, clock: { next }, scratchDirectory: scratch).open()
        #expect(outcome.recovered == nil && outcome.activeURL.standardizedFileURL == real)
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v6)
        #expect(outcome.backupFolder?.lastPathComponent.hasPrefix("pre-v6-") == true, "the V5 store is backed up before its upgrade")
        let kept = TestSupport.names(in: backups)
        #expect(kept.count == 2 && kept.contains(old) && kept.contains { $0.hasPrefix("pre-v6-") }, "both backups are kept")
        #expect(try TestSupport.storeHashes(dir: backups.appending(path: old)) == before)

        let cleanDir = try TestSupport.copyFixtureStore("v4-realistic")
        defer { try? fm.removeItem(at: cleanDir) }
        let clean = try StoreOpener(storeURL: cleanDir.appending(path: "Iter.store"),
                                    backupsDirectory: cleanDir.appending(path: "Backups", directoryHint: .isDirectory),
                                    clock: { next }, scratchDirectory: scratch).open()
        let carriedOn = LibraryStore(container: outcome.container, clock: { next }).librarySnapshot()
        let upgraded = LibraryStore(container: clean.container, clock: { next }).librarySnapshot()
        #expect(!carriedOn.trips.isEmpty)
        #expect(Set(carriedOn.trips) == Set(upgraded.trips) && Set(carriedOn.places) == Set(upgraded.places)
                && Set(carriedOn.folders) == Set(upgraded.folders) && Set(carriedOn.tombstones) == Set(upgraded.tombstones),
                "every record as a clean upgrade of the old store gives it")
    }

    /// For the READY, not a check: the time of the whole open and of each of its parts (detect, rehearsal, backup, upgrade with its
    /// first fetch), each on a fresh copy of the store, with the store's bytes. The store is `v4-realistic`, or the one ITER_MEASURE_STORE
    /// names (a copy is made; the named store is only read). A store at V5 is rehearsed inside its backup, so its rehearsal shows as
    /// part of the backup. Runs only when ITER_MEASURE_OPEN is set, and prints one line beginning "TIMINGS".
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ITER_MEASURE_OPEN"] != nil))
    func measureTheWholeOpenAndEachPart() throws {
        let fm = FileManager.default
        let named = ProcessInfo.processInfo.environment["ITER_MEASURE_STORE"].map { URL(filePath: $0) }
        let work = try TestSupport.makeTempDirectory("iter-measure")
        defer { try? fm.removeItem(at: work) }
        /// A fresh copy of the store in a folder of its own.
        func copy(_ name: String) throws -> URL {
            let folder = work.appending(path: name, directoryHint: .isDirectory)
            if let named {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                for item in StoreBackup.storeItemNames(for: named) {
                    let source = named.deletingLastPathComponent().appending(path: item)
                    if fm.fileExists(atPath: source.path) { try fm.copyItem(at: source, to: folder.appending(path: item)) }
                }
                return folder.appending(path: named.lastPathComponent)
            }
            let fixture = try TestSupport.copyFixtureStore("v4-realistic")
            try fm.moveItem(at: fixture, to: folder)
            return folder.appending(path: "Iter.store")
        }
        func bytes(_ folder: URL) -> Int {
            ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
                .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        }
        func ms(_ duration: Duration) -> Int { Int(duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000) }
        let clock = ContinuousClock()
        let scratch = work.appending(path: "scratch", directoryHint: .isDirectory)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)

        let parts = try copy("parts")
        let storeBytes = bytes(parts.deletingLastPathComponent())
        var found: StoreSchemaVersion?
        let detect = try clock.measure { found = try StoreSchemaDetector.detectOnCopy(storeURL: parts, scratchDirectory: scratch) }
        let version = try #require(found)
        var rehearsal: Duration? = nil
        if version < .v5 {
            let rehearsed = try copy("rehearsal")
            rehearsal = try clock.measure { try autoreleasepool { _ = try StoreContainerFactory.live.openCurrent(rehearsed) } }
        }
        let backup = try clock.measure {
            _ = try StoreBackup(storeURL: parts, backupsDirectory: work.appending(path: "Backups", directoryHint: .isDirectory),
                                scratchDirectory: scratch, files: DefaultStoreFileOperations(), containers: .live,
                                exportTrip: { trip, date in try ITERFileV1(trip: trip, exportedAt: date).encoded() }, now: Date())
                .make(foundVersion: version)
        }
        let upgrade = try clock.measure {
            try autoreleasepool {
                let container = try StoreContainerFactory.live.openCurrent(parts)
                _ = try ModelContext(container).fetchCount(FetchDescriptor<TripRecord>())
            }
        }
        let whole = try copy("whole")
        let total = try clock.measure {
            try autoreleasepool {
                let outcome = try StoreOpener(storeURL: whole, backupsDirectory: work.appending(path: "Backups2", directoryHint: .isDirectory),
                                              scratchDirectory: scratch).open()
                _ = try ModelContext(outcome.container).fetchCount(FetchDescriptor<TripRecord>())
            }
        }
        let label = named?.path ?? "v4-realistic"
        print("TIMINGS \(label): found \(version.versionString), store \(storeBytes) bytes; detect \(ms(detect)) ms; rehearsal "
              + (rehearsal.map { "\(ms($0)) ms" } ?? "inside the backup") + "; backup \(ms(backup)) ms; upgrade with first fetch "
              + "\(ms(upgrade)) ms; whole open \(ms(total)) ms")
    }
}
