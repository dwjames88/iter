import Foundation
import CoreData
import SwiftData
import Testing
@testable import IterStore

/// Three things are compared, entity by entity: the LIVE V5 classes (`IterSchemaV5`), the recorded file
/// (`model-hashes-v5.json`, recorded once from those classes on the pre-V6 tree), and the committed store's own metadata
/// (`NSStoreModelVersionHashes`, written by SwiftData when the fixture was written). When V6 lands, `IterSchemaV5` becomes a
/// frozen copy; the same comparison then proves the copy has exactly the hashes the real V5 files carry.
@Suite("V5 fixture hashes")
struct V5FixtureHashTests {
    static let entities = ["DeletionRecord", "FolderRecord", "PlaceRecord", "StopRecord", "StopVisitRecord", "SyncPeerRecord",
                           "TripRecord", "TripRunRecord"]

    @Test func theLiveClassesTheRecordedFileAndTheStoreAgreeEntityByEntity() throws {
        try V5Committed.unchanged {
            let model = try #require(V5FixtureHashes.liveModel())
            let live = V5FixtureHashes.entityHashes(of: model)
            let recorded = try V5RecordedHashes.load(from: V5Committed.hashesFile)
            let dir = try V5Sandbox.copyStore(from: V5Committed.folder, label: "hashes")
            defer { try? FileManager.default.removeItem(at: dir) }
            let store = try V5FixtureHashes.metadata(ofStoreAt: dir.appending(path: "Iter.store"))
            let entry = try #require(recorded.stores["v5"])

            #expect(Set(live.keys) == Set(Self.entities), "the live classes have exactly the eight V5 entities")
            #expect(Set(recorded.entityHashes.keys) == Set(Self.entities), "the recorded file has all eight")
            #expect(Set(store.hashes.keys) == Set(Self.entities), "the store's metadata names all eight")
            #expect(Set(entry.asWritten.NSStoreModelVersionHashes.keys) == Set(Self.entities))
            for entity in Self.entities {
                #expect(live[entity] == recorded.entityHashes[entity], "\(entity): live class \(live[entity] ?? "nil") vs recorded file \(recorded.entityHashes[entity] ?? "nil")")
                #expect(entry.asWritten.NSStoreModelVersionHashes[entity] == store.hashes[entity],
                        "\(entity): recorded store metadata vs the committed store \(store.hashes[entity] ?? "nil")")
                #expect(live[entity] == store.hashes[entity], "\(entity): live class vs the committed store's own metadata")
                #expect(entry.afterOpen.NSStoreModelVersionHashes[entity] == store.hashes[entity], "\(entity): the first open does not change the hash")
            }
            // The attributes recorded for each entity are the live ones.
            for entity in recorded.v5.entities {
                let live = try #require(model.entitiesByName[entity.name])
                #expect(entity.attributes == live.attributesByName.keys.sorted(), "\(entity.name): attributes")
                #expect(entity.managedObjectClassName == (live.managedObjectClassName ?? ""), "\(entity.name): class name")
            }
        }
    }

    @Test func theStoreIsAtVersion500AndEverythingSaysSo() throws {
        try V5Committed.unchanged {
            let recorded = try V5RecordedHashes.load(from: V5Committed.hashesFile)
            let entry = try #require(recorded.stores["v5"])
            let dir = try V5Sandbox.copyStore(from: V5Committed.folder, label: "version")
            defer { try? FileManager.default.removeItem(at: dir) }
            let url = dir.appending(path: "Iter.store")
            let store = try V5FixtureHashes.metadata(ofStoreAt: url)
            #expect(store.identifiers == ["5.0.0"], "the committed store's NSStoreModelVersionIdentifiers")
            #expect(entry.asWritten.NSStoreModelVersionIdentifiers == ["5.0.0"] && entry.afterOpen.NSStoreModelVersionIdentifiers == ["5.0.0"])
            #expect(entry.writtenSchemaVersion == "5.0.0" && recorded.v5.schemaVersion == "5.0.0")
            #expect(IterSchemaV5.versionIdentifier == Schema.Version(5, 0, 0))
            #expect(store.storeType == "SQLite" && entry.asWritten.NSStoreType == "SQLite")
            // The detector, which compares the store's hashes with each schema's model, says V5.
            let scratch = try V5Sandbox.makeDirectory("version-scratch")
            defer { try? FileManager.default.removeItem(at: scratch) }
            #expect(try StoreSchemaDetector.detectOnCopy(storeURL: url, scratchDirectory: scratch) == .v5)
            let model = try #require(V5FixtureHashes.liveModel())
            let raw = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url, options: nil)
            #expect(model.isConfiguration(withName: nil, compatibleWithStoreMetadata: raw))
        }
    }

    @Test func theRecordedHashesFileCannotMatchAChangedModel() throws {
        // A negative control on the comparison itself: one changed hash, in memory, is reported for that entity and no other.
        let model = try #require(V5FixtureHashes.liveModel())
        let live = V5FixtureHashes.entityHashes(of: model)
        var tampered = try V5RecordedHashes.load(from: V5Committed.hashesFile).entityHashes
        let recordedStop = tampered["StopRecord"] ?? ""
        tampered["StopRecord"] = (recordedStop.first == "A" ? "B" : "A") + String(recordedStop.dropFirst())
        let differing = Self.entities.filter { live[$0] != tampered[$0] }
        print("V5 FIXTURE negative control, hash comparison reports: \(differing)")
        #expect(differing == ["StopRecord"])
    }
}
