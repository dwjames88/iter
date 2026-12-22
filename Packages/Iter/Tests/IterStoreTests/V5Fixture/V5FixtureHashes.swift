import Foundation
import CoreData
import SwiftData
@testable import IterStore

/// What `model-hashes-v5.json` records, and how to read the same things from the live classes and from a store file.
/// The file follows `model-hashes.json` (V1 to V4): per schema, the Core Data model SwiftData builds
/// (`NSManagedObjectModel.makeManagedObjectModel(for:)`): entity name, class name, `versionHash`, attributes,
/// relationships; and per store, its `NSStoreModelVersionHashes` / `NSStoreModelVersionIdentifiers` metadata.
enum V5FixtureHashes {
    /// The Core Data model of the LIVE V5 classes (`IterSchemaV5.models`), not of any frozen copy.
    static func liveModel() -> NSManagedObjectModel? { NSManagedObjectModel.makeManagedObjectModel(for: IterSchemaV5.models) }

    /// Entity name -> `versionHash` (base64) of a model.
    static func entityHashes(of model: NSManagedObjectModel) -> [String: String] {
        Dictionary(uniqueKeysWithValues: model.entities.map { ($0.name ?? "", $0.versionHash.base64EncodedString()) })
    }

    /// The metadata a store file carries about the model it was written with.
    struct StoreMetadata: Equatable {
        /// `NSStoreModelVersionHashes`, base64 by entity name.
        var hashes: [String: String]
        /// `NSStoreModelVersionIdentifiers`.
        var identifiers: [String]
        var storeType: String
        /// The other keys, by name only.
        var otherKeys: [String]
    }

    /// Reads the metadata of the store at `url` WITHOUT opening it as a container. `url` must be a copy in the sandbox.
    static func metadata(ofStoreAt url: URL) throws -> StoreMetadata {
        try V5Sandbox.requireInsideTemp(url)
        let raw = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url, options: nil)
        let hashes = (raw[NSStoreModelVersionHashesKey] as? [String: Data]) ?? [:]
        let identifiers = (raw[NSStoreModelVersionIdentifiersKey] as? [String])
            ?? (raw[NSStoreModelVersionIdentifiersKey] as? [Any])?.compactMap { $0 as? String } ?? []
        return StoreMetadata(
            hashes: hashes.mapValues { $0.base64EncodedString() }, identifiers: identifiers,
            storeType: (raw[NSStoreTypeKey] as? String) ?? "",
            otherKeys: raw.keys.filter { $0 != NSStoreModelVersionHashesKey && $0 != NSStoreModelVersionIdentifiersKey && $0 != NSStoreTypeKey }.sorted())
    }

    // MARK: Writing the file

    private static func orNull(_ text: String?) -> Any { text.map { $0 as Any } ?? NSNull() }

    private static func entityJSON(_ entity: NSEntityDescription) -> [String: Any] {
        let relationships = entity.relationshipsByName.values.sorted { $0.name < $1.name }.map { r -> [String: Any] in
            ["name": r.name, "destination": orNull(r.destinationEntity?.name), "inverse": orNull(r.inverseRelationship?.name),
             "toMany": r.isToMany, "deleteRule": Int(r.deleteRule.rawValue)]
        }
        return ["name": entity.name ?? "", "managedObjectClassName": entity.managedObjectClassName ?? "",
                "versionHash": entity.versionHash.base64EncodedString(),
                "versionHashModifier": orNull(entity.versionHashModifier),
                "attributes": entity.attributesByName.keys.sorted(), "relationships": relationships]
    }

    private static func storeJSON(_ m: StoreMetadata) -> [String: Any] {
        ["NSStoreModelVersionHashes": m.hashes, "NSStoreModelVersionIdentifiers": m.identifiers, "NSStoreType": m.storeType,
         "otherMetadataKeys": m.otherKeys]
    }

    /// The bytes of `model-hashes-v5.json`: the live classes, and the store as written and after its first open.
    static func document(model: NSManagedObjectModel, asWritten: StoreMetadata, afterOpen: StoreMetadata) throws -> Data {
        let entities = model.entities.sorted { ($0.name ?? "") < ($1.name ?? "") }
        let root: [String: Any] = [
            "generatedBy": "V5FixtureWriter (Tests/IterStoreTests/V5Fixture). Entity data from NSManagedObjectModel.makeManagedObjectModel(for:) over the LIVE IterSchemaV5.models; store metadata read from the fixture store as written and after StoreOpener's first open. Written once, never regenerated.",
            "schemas": ["IterSchemaV5": [
                "entities": entities.map(entityJSON),
                "modelVersionIdentifiers": model.versionIdentifiers.compactMap { $0 as? String }.sorted(),
                "schemaVersion": "\(IterSchemaV5.versionIdentifier.major).\(IterSchemaV5.versionIdentifier.minor).\(IterSchemaV5.versionIdentifier.patch)",
                "swiftDataSchemaEntityNames": entities.compactMap(\.name),
            ] as [String: Any]],
            "stores": ["v5": [
                "asWritten": storeJSON(asWritten), "afterOpen": storeJSON(afterOpen), "writtenSchemaVersion": "5.0.0",
            ] as [String: Any]],
        ]
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}

/// `model-hashes-v5.json` as the tests read it.
struct V5RecordedHashes: Decodable {
    struct Entity: Decodable {
        var name: String
        var versionHash: String
        var attributes: [String]
        var managedObjectClassName: String
    }

    struct Schema: Decodable {
        var entities: [Entity]
        var schemaVersion: String
        var modelVersionIdentifiers: [String]
        var swiftDataSchemaEntityNames: [String]
    }

    struct Store: Decodable {
        var NSStoreModelVersionHashes: [String: String]
        var NSStoreModelVersionIdentifiers: [String]
        var NSStoreType: String
        var otherMetadataKeys: [String]
    }

    struct StoreEntry: Decodable {
        var asWritten: Store
        var afterOpen: Store
        var writtenSchemaVersion: String
    }

    var generatedBy: String
    var schemas: [String: Schema]
    var stores: [String: StoreEntry]

    static func load(from url: URL) throws -> V5RecordedHashes {
        try JSONDecoder().decode(V5RecordedHashes.self, from: Data(contentsOf: url))
    }

    var v5: Schema { schemas["IterSchemaV5"]! }
    var entityHashes: [String: String] { Dictionary(uniqueKeysWithValues: v5.entities.map { ($0.name, $0.versionHash) }) }
}
