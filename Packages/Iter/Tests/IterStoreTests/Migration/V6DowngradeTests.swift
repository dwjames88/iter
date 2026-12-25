import Foundation
import CoreData
import SwiftData
import Testing
@testable import IterStore

/// A build that knows only V1 to V5 cannot open a store a V6 build has opened, and leaves it as it is.
@Suite struct V6DowngradeTests {
    /// What a V5 build opens with: the plan up to V5.
    enum PlanToV5: SchemaMigrationPlan {
        static var schemas: [any VersionedSchema.Type] {
            [IterSchemaV1.self, IterSchemaV2.self, IterSchemaV3.self, IterSchemaV4.self, IterSchemaV5.self]
        }
        static var stages: [MigrationStage] { Array(IterMigrationPlan.stages.dropLast()) }
    }

    /// A copy of the V5 fixture, upgraded to V6 by this build: what a V5 build would meet.
    func v6Store() throws -> (dir: URL, url: URL) {
        let dir = try V5Sandbox.copyStore(from: V5Committed.folder, label: "downgrade")
        let url = dir.appending(path: "Iter.store")
        do { _ = try IterStoreSchema.makeContainer(url: url) }
        return (dir, url)
    }

    /// (a) No earlier model is compatible with a V6 store's metadata, so a detector that knows V1 to V5 finds nothing.
    @Test func noEarlierSchemaMatchesAV6Store() throws {
        let (dir, url) = try v6Store()
        defer { try? FileManager.default.removeItem(at: dir) }
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url, options: nil)
        for version in StoreSchemaVersion.allCases where version < .v6 {
            let model = try #require(NSManagedObjectModel.makeManagedObjectModel(for: version.models))
            #expect(!model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata), "\(version)")
        }
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v6)
    }

    /// (b) A container on the V5 schema with the plan up to V5, as a V5 build makes when a manifest names a V6 file, throws and
    /// leaves the store file and its `-wal` as they were (SQLite may rewrite the `-shm` index on any open, which holds no data).
    @Test func aV5ContainerRefusesAV6StoreAndLeavesItAlone() throws {
        let (dir, url) = try v6Store()
        defer { try? FileManager.default.removeItem(at: dir) }
        let before = try TestSupport.storeHashes(dir: dir).filter { $0.key != "-shm" }
        let schema = Schema(versionedSchema: IterSchemaV5.self)
        #expect(throws: (any Error).self) {
            _ = try ModelContainer(for: schema, migrationPlan: PlanToV5.self,
                                   configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
        }
        #expect(try TestSupport.storeHashes(dir: dir).filter { $0.key != "-shm" } == before)
    }
}
