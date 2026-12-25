import Foundation
import CoreData
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// The committed v5 fixture store (`Fixtures/stores/v5/`): a store WRITTEN BY TODAY'S CODE (the live `IterSchemaV5` classes,
/// through `LibraryStore`'s repositories) with every V5 column set, and what it reads back as. It is the oracle for the V5 to V6
/// step: a V6 build must open a copy of it and read every record as `expected.json` says. Written once; never regenerate it
/// (see Fixtures/README.md). These tests only ever open COPIES of it, in a fresh temporary folder, and check at the end that
/// the committed bytes are untouched.
@Suite("V5 fixture store")
struct V5FixtureTests {
    // MARK: Helpers

    static func loadDump(_ name: String) throws -> V5Dump {
        try V5Dump.decode(Data(contentsOf: V5Committed.folder.appending(path: name)))
    }

    /// A copy of the committed store in a fresh sandbox folder.
    static func copyOfCommittedStore(_ label: String) throws -> URL {
        let dir = try V5Sandbox.copyStore(from: V5Committed.folder, label: label)
        let url = dir.appending(path: "Iter.store")
        try V5Sandbox.requireInsideTemp(url)
        #expect(FileManager.default.fileExists(atPath: url.path))
        return dir
    }

    static func readDump(_ container: ModelContainer, like template: V5Dump) throws -> V5Dump {
        let context = ModelContext(container)
        return try V5Dump.read(from: context, fixture: template.fixture, writtenSchemaVersion: template.writtenSchemaVersion,
                               generator: template.generator, flattenedFolderIDs: template.flattenedFolderIDs)
    }

    static func message(_ differences: [String]) -> Comment { Comment(rawValue: differences.prefix(40).joined(separator: "\n")) }

    // MARK: (a) It opens, and every record is what expected.json says

    @Test func theStoreOpensThroughThePlainContainerAndEveryRecordIsAsWritten() throws {
        try V5Committed.unchanged {
            let asWritten = try Self.loadDump("as-written.json")
            let expected = try Self.loadDump("expected.json")
            let dir = try Self.copyOfCommittedStore("plain")
            defer { try? FileManager.default.removeItem(at: dir) }
            let url = dir.appending(path: "Iter.store")
            let container = try IterStoreSchema.makeContainer(url: url)
            let context = ModelContext(container)

            // Nothing has fixed it up yet: the two nested folders are still nested, and every record is as written.
            let nested = try V5Dump.nestedFolderIDs(in: context).sorted { $0.uuidString < $1.uuidString }
            #expect(nested == asWritten.flattenedFolderIDs)
            let before = try Self.readDump(container, like: asWritten)
            let beforeDifferences = try V5DumpComparison.differences(expected: asWritten, actual: before)
            #expect(beforeDifferences.isEmpty, Self.message(beforeDifferences))

            // The fixup every open runs; with the clock the committed expected.json was made with, the result is exact.
            let flattened = try FolderFlatten.flattenFolders(in: context, now: V5FixtureData.openedAt)
            #expect(flattened == asWritten.flattenedFolderIDs.count)
            let after = try Self.readDump(container, like: expected)
            let afterDifferences = try V5DumpComparison.differences(expected: expected, actual: after)
            #expect(afterDifferences.isEmpty, Self.message(afterDifferences))
            #expect(try FolderFlatten.flattenFolders(in: context, now: V5FixtureData.openedAt) == 0, "flattening twice changes nothing")
        }
    }

    @Test func theStoreOpensThroughStoreOpenerWithABackupAndEveryRecordIsAsExpected() throws {
        try V5Committed.unchanged {
            let expected = try Self.loadDump("expected.json")
            let dir = try Self.copyOfCommittedStore("opener")
            defer { try? FileManager.default.removeItem(at: dir) }
            let url = dir.appending(path: "Iter.store")
            let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
            let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            let openedAt = V5FixtureData.openedAt
            let opener = StoreOpener(storeURL: url, backupsDirectory: backups, clock: { openedAt }, scratchDirectory: scratch)
            let outcome = try opener.open()

            // Older than this build: backed up first (the backup's contents are `V5FixtureUpgradeTests`'), no recovery, the same file.
            let backup = StoreBackup.folderName(for: openedAt, prefix: "pre-v6-")
            #expect(outcome.backupFolder?.lastPathComponent == backup)
            #expect(outcome.recovered == nil)
            #expect(outcome.activeURL == url)
            #expect(TestSupport.names(in: backups) == [backup], "one backup folder")
            #expect(TestSupport.names(in: scratch).isEmpty, "the detection copy is gone")
            #expect(!TestSupport.names(in: dir).contains { $0.hasPrefix("store-manifest") || $0.contains("recovered") })

            let actual = try Self.readDump(outcome.container, like: expected)
            let differences = try V5DumpComparison.differences(expected: expected, actual: actual)
            #expect(differences.isEmpty, Self.message(differences))
        }
    }

    @Test func theDumpHoldsAllEightEntitiesAndDecodesWithTheOldFixtureShape() throws {
        try V5Committed.unchanged {
            for name in ["as-written.json", "expected.json"] {
                let dump = try Self.loadDump(name)
                #expect(dump.writtenSchemaVersion == "5.0.0" && dump.fixture == "v5")
                let counts = ["folders": dump.folders.count, "places": dump.places.count, "trips": dump.trips.count,
                              "stops": dump.stops.count, "tripRuns": dump.tripRuns.count, "stopVisits": dump.stopVisits.count,
                              "deletions": dump.deletions.count, "syncPeers": dump.syncPeers.count]
                for (entity, count) in counts { #expect(count > 0, "\(name): no \(entity)") }
            }
            let expected = try Self.loadDump("expected.json")
            // The shape the other fixtures use: the old comparing code's loader reads the same file.
            let old = try ExpectedStore.load("v5")
            #expect(old.folders.map(\.id) == expected.folders.map(\.id))
            #expect(old.places.map(\.id) == expected.places.map(\.id))
            #expect(old.trips.map(\.id) == expected.trips.map(\.id))
            #expect(old.stops.map(\.id) == expected.stops.map(\.id))
            #expect(old.trips.map(\.stopIDs) == expected.trips.map(\.stopIDs))
            #expect(old.flattenedFolderIDs == expected.flattenedFolderIDs)
            // Every id is a fixed one, so a second run of the writer can be compared by content.
            let ids = expected.allIDs
            #expect(ids.allSatisfy(V5FixtureData.isFixed))
            #expect(Set(ids).count == ids.count)
        }
    }

    // MARK: Every column is set

    /// The Core Data names of each entity's relationships and the dump key that carries each.
    static let relationshipKeys = ["parent": "parentID", "children": "childIDs", "trips": "tripIDs", "places": "placeIDs",
                                   "folder": "folderID", "stops": "stopIDs", "trip": "tripID", "place": "placeID"]

    /// The columns of an entity of the live model, under the names the dump uses.
    static func modelKeys(_ entity: NSEntityDescription) -> Set<String> {
        Set(entity.attributesByName.keys).union(entity.relationshipsByName.keys.compactMap { relationshipKeys[$0] })
    }

    /// (entity, the dump's keys for it, the columns of the live class that no record sets away from a fresh record's value).
    static func columnReport(_ dump: V5Dump, model: NSManagedObjectModel) throws -> [(entity: String, keys: Set<String>, neverSet: [String])] {
        func report<R: Codable>(_ entity: String, _ fresh: R, _ records: [R]) throws -> (entity: String, keys: Set<String>, neverSet: [String]) {
            let columns = model.entitiesByName[entity].map(modelKeys) ?? []
            return (entity, try V5DumpComparison.fieldNames(default: fresh, records: records),
                    try V5DumpComparison.fieldsNeverSet(default: fresh, records: records, universe: columns))
        }
        return [
            try report("FolderRecord", V5Dump.Folder(FolderRecord()), dump.folders),
            try report("PlaceRecord", V5Dump.Place(PlaceRecord()), dump.places),
            try report("TripRecord", V5Dump.Trip(TripRecord()), dump.trips),
            try report("StopRecord", V5Dump.Stop(StopRecord()), dump.stops),
            try report("TripRunRecord", V5Dump.Run(TripRunRecord()), dump.tripRuns),
            try report("StopVisitRecord", V5Dump.Visit(StopVisitRecord()), dump.stopVisits),
            try report("DeletionRecord", V5Dump.Deletion(DeletionRecord()), dump.deletions),
            try report("SyncPeerRecord", V5Dump.Peer(SyncPeerRecord()), dump.syncPeers),
        ]
    }

    @Test func everyColumnOfTheLiveV5ClassesIsDumpedAndNonDefaultOnAtLeastOneRecord() throws {
        try V5Committed.unchanged {
            // The written store, not the opened one: opening flattens the nested folders, so only this one still has parents.
            let written = try Self.loadDump("as-written.json")
            let model = try #require(V5FixtureHashes.liveModel())
            let report = try Self.columnReport(written, model: model)
            #expect(Set(report.map { $0.entity }) == Set(model.entities.compactMap(\.name)), "all eight entities")
            for item in report {
                let entity = try #require(model.entitiesByName[item.entity])
                // Every attribute and relationship of the live class has a key in the dump, and nothing else does (but `plan`).
                let modelKeys = Self.modelKeys(entity)
                #expect(entity.relationshipsByName.keys.allSatisfy { Self.relationshipKeys[$0] != nil }, "\(item.entity): a relationship the dump does not know")
                #expect(modelKeys.subtracting(item.keys).isEmpty, "\(item.entity): columns missing from the dump: \(modelKeys.subtracting(item.keys).sorted())")
                #expect(item.keys.subtracting(modelKeys).subtracting(["plan"]).isEmpty,
                        "\(item.entity): dump keys that are not columns: \(item.keys.subtracting(modelKeys).sorted())")
                // And each is non-default on some record.
                #expect(item.neverSet.isEmpty, "\(item.entity): columns no record sets away from the default: \(item.neverSet)")
            }
        }
    }

    // MARK: The checks can fail

    @Test func theComparisonSeesAChangedValue() throws {
        try V5Committed.unchanged {
            let expected = try Self.loadDump("expected.json")
            var changed = expected
            changed.trips[0].name += " (changed)"
            changed.places[0].facing = (changed.places[0].facing ?? 0) + 1
            changed.stops[1].dwellMinutes += 1
            changed.syncPeers[0].peerName = "changed"
            changed.folders.removeLast()
            let differences = try V5DumpComparison.differences(expected: expected, actual: changed)
            print("V5 FIXTURE negative control, comparison failure lines:\n" + differences.joined(separator: "\n"))
            #expect(differences.contains { $0.hasPrefix("trip ") && $0.contains(": name ") })
            #expect(differences.contains { $0.hasPrefix("place ") && $0.contains(": facing ") })
            #expect(differences.contains { $0.hasPrefix("stop ") && $0.contains(": dwellMinutes ") })
            #expect(differences.contains { $0.hasPrefix("syncPeer ") && $0.contains(": peerName ") })
            #expect(differences.contains { $0.hasPrefix("folder ") && $0.contains("missing from the store") })
            #expect(differences.count == 5)
        }
    }

    @Test func theColumnCheckNoticesAColumnNoRecordSets() throws {
        try V5Committed.unchanged {
            var dump = try Self.loadDump("as-written.json")
            for i in dump.places.indices { dump.places[i].facing = nil; dump.places[i].horizonJSON = "" }
            for i in dump.stops.indices { dump.stops[i].dwellMinutes = 0 }
            let report = try Self.columnReport(dump, model: try #require(V5FixtureHashes.liveModel()))
            let places = try #require(report.first { $0.entity == "PlaceRecord" })
            let stops = try #require(report.first { $0.entity == "StopRecord" })
            print("V5 FIXTURE negative control, columns reported never set: PlaceRecord \(places.neverSet), StopRecord \(stops.neverSet)")
            #expect(places.neverSet == ["facing", "horizonJSON"])
            #expect(stops.neverSet == ["dwellMinutes"])
        }
    }

    // MARK: (c) The committed files are never modified

    @Test func theGuardNoticesAChangedOrRemovedCommittedFile() throws {
        // A copy of the committed files, so the committed ones are not touched even here.
        let dir = try V5Sandbox.makeDirectory("guard")
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeFolder = dir.appending(path: "stores/v5", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: storeFolder, withIntermediateDirectories: true)
        for name in V5Committed.storeFiles + V5Committed.dumpFiles {
            try FileManager.default.copyItem(at: try V5Committed.folder.appending(path: name), to: storeFolder.appending(path: name))
        }
        let hashes = dir.appending(path: V5Committed.hashesFileName)
        try FileManager.default.copyItem(at: try V5Committed.hashesFile, to: hashes)

        let before = V5Committed.checksums(storeFolder: storeFolder, hashesFile: hashes)
        #expect(before == (try V5Committed.checksums()), "a copy has the committed checksums")
        #expect(V5Committed.changes(from: before, to: V5Committed.checksums(storeFolder: storeFolder, hashesFile: hashes)).isEmpty)

        // One byte appended to the -shm, one file removed.
        let handle = try FileHandle(forWritingTo: storeFolder.appending(path: "Iter.store-shm"))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x00]))
        try handle.close()
        try FileManager.default.removeItem(at: storeFolder.appending(path: "expected.json"))
        let changed = V5Committed.changes(from: before, to: V5Committed.checksums(storeFolder: storeFolder, hashesFile: hashes))
        print("V5 FIXTURE negative control, the guard reports: \(changed)")
        #expect(changed == ["stores/v5/Iter.store-shm", "stores/v5/expected.json"])
    }

    @Test func theCommittedFilesAreStillTheBytesTheSuiteStartedWith() throws {
        let first = V5Committed.atFirstTouch
        #expect(first.count == V5Committed.storeFiles.count + V5Committed.dumpFiles.count + 1)
        #expect(!first.values.contains("missing"))
        #expect(V5Committed.changes(from: first, to: try V5Committed.checksums()).isEmpty)
    }
}
