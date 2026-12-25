import Foundation
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// The opener's one signal that it found a library older than this build's (DESIGN 2.11, R19-12), which the launch gate turns into
/// "Updating Your Library": once per open, with the version found, before the rehearsal, the backup or the upgrade has touched anything,
/// and never for a library that is current or not there yet. Copies of the committed fixtures only.
@Suite struct OlderLibrarySignalTests {
    /// What the opener's thread saw at each call: the version, and the state of the folder at that moment.
    final class Calls: @unchecked Sendable {
        struct Call: Equatable { var version: StoreSchemaVersion; var backupsFolderExists: Bool; var storeBytesUnchanged: Bool }
        private let lock = NSLock()
        private var calls: [Call] = []
        func note(_ call: Call) { lock.lock(); calls.append(call); lock.unlock() }
        var all: [Call] { lock.lock(); defer { lock.unlock() }; return calls }
        var versions: [StoreSchemaVersion] { all.map(\.version) }
    }

    let fixedNow = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// An opener on `dir`'s store that notes what the folder looks like when it is told.
    func opener(dir: URL, calls: Calls, containers: StoreContainerFactory = .live, storeName: String = "Iter.store") throws -> StoreOpener {
        let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
        let before = try TestSupport.storeHashes(dir: dir, storeName: storeName)
        let now = fixedNow
        var opener = StoreOpener(storeURL: dir.appending(path: storeName), backupsDirectory: backups, clock: { now }, containers: containers,
                                 scratchDirectory: scratch)
        opener.olderLibraryFound = { version in
            calls.note(.init(version: version, backupsFolderExists: FileManager.default.fileExists(atPath: backups.path),
                             storeBytesUnchanged: (try? TestSupport.storeHashes(dir: dir, storeName: storeName)) == before))
        }
        return opener
    }

    @Test func aVersion5LibraryIsReportedOnceBeforeAnythingIsBackedUpOrUpgraded() throws {
        try V5Committed.unchanged {
            let copy = try V5FixtureUpgradeTests.copy("signal-v5")
            defer { copy.remove() }
            let calls = Calls()
            let o = try opener(dir: copy.dir, calls: calls)
            do {
                let outcome = try o.open()
                #expect(outcome.backupFolder != nil, "and the open went on to back it up and upgrade it")
            }
            #expect(calls.all == [.init(version: .v5, backupsFolderExists: false, storeBytesUnchanged: true)],
                    "one call, with no backup yet and the store's bytes as he left them")
            #expect(try StoreSchemaDetector.detect(storeURL: copy.url) == .v6)
        }
    }

    @Test func aVersion4LibraryIsReportedBeforeItsRehearsalAndItsBackup() throws {
        let dir = try TestSupport.copyFixtureStore("v4-realistic")
        defer { try? FileManager.default.removeItem(at: dir) }
        let calls = Calls()
        let o = try opener(dir: dir, calls: calls)
        _ = try o.open()
        #expect(calls.all == [.init(version: .v4, backupsFolderExists: false, storeBytesUnchanged: true)])
    }

    @Test func aLibraryThatIsCurrentIsNeverReportedAndNeitherIsOneNotThereYet() throws {
        try V5Committed.unchanged {
            let copy = try V5FixtureUpgradeTests.copy("signal-current")
            defer { copy.remove() }
            _ = try V5FixtureUpgradeTests.opener(copy).open()   // the upgrade: its own open is not what is counted
            let calls = Calls()
            _ = try opener(dir: copy.dir, calls: calls).open()
            #expect(calls.all.isEmpty, "the next open finds it current")

            let fresh = try V5Sandbox.makeDirectory("signal-new")
            defer { try? FileManager.default.removeItem(at: fresh) }
            let freshCalls = Calls()
            _ = try opener(dir: fresh, calls: freshCalls).open()
            #expect(freshCalls.all.isEmpty, "a library that does not exist yet is not an older one")
        }
    }

    @Test func aLibraryWhoseUpgradeFailsIsStillReportedFirst() throws {
        try V5Committed.unchanged {
            let copy = try V5FixtureUpgradeTests.copy("signal-fails")
            defer { copy.remove() }
            let calls = Calls()
            let o = try opener(dir: copy.dir, calls: calls, containers: .failingCurrent(for: copy.url))
            #expect { try o.open() } throws: { error in
                if case StoreOpenError.openFailed = error { true } else { false }
            }
            #expect(calls.versions == [.v5], "the page said Updating, and then the store failure view says why it stopped")
        }
    }

    @Test func aLibraryOpenedThroughAManifestIsReportedToo() throws {
        try V5Committed.unchanged {
            let dir = try V5Sandbox.makeDirectory("signal-manifest")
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
            let calls = Calls()
            let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            let now = fixedNow
            var o = StoreOpener(storeURL: dir.appending(path: "Iter.store"), backupsDirectory: backups, clock: { now }, scratchDirectory: scratch)
            o.olderLibraryFound = { calls.note(.init(version: $0, backupsFolderExists: false, storeBytesUnchanged: true)) }
            let outcome = try o.open()
            #expect(outcome.activeURL.lastPathComponent == activeName, "the store the manifest names is the one opened")
            #expect(calls.versions == [.v5])
        }
    }
}
