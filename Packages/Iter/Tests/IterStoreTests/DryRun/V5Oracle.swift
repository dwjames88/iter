import Foundation
import SwiftData
import IterModel
@testable import IterStore

/// The dry run's before-picture for a store that is already at V5 (written by the rebuild's schema, not by the old app). The old code
/// (`IterFixtureGen --dump`) knows versions 1 to 4 only, so for a 5.x store the picture comes from here instead:
///
///  1. the store COPY is opened with the frozen V5 classes (`IterSchemaV5`) and no migration plan, so nothing upgrades it;
///  2. every record of all eight entities is mirrored, column for column, into an in-memory container on the live classes, so the
///     fixture proofs' own reader (`V5Dump.read`, the one that wrote and checks `Fixtures/stores/v5/as-written.json`) can dump it
///     with the same field names and the same plan conversion;
///  3. what the upgrade produced is read with the same `V5Dump.read` and compared field by field.
///
/// NOT independent of the rebuild: for a library the rebuild's V5 code wrote, this reader is the V5 code. What it does show is that
/// the upgrade changed no V5 column of any record, and gave every V6 column its default. Nothing in the comparison's output is a
/// value, a name or a note: only the entity, the field's name and a count.
enum V5Oracle {
    /// Entities and fields of a folder that the open's flatten (`FolderFlatten`) rewrites when any folder is nested.
    static let folderFieldsRewrittenByFlatten: Set<String> = ["sortOrder", "updatedAt", "parentID", "childIDs"]

    // MARK: Reading the before-picture

    /// Every record of the V5 store at `storeURL`, read with the frozen V5 classes. `storeURL` must be a COPY: SQLite may rewrite the
    /// `-shm` and checkpoint the `-wal` of whatever it opens. Nothing is saved to it.
    static func readBefore(storeURL: URL) throws -> V5Dump {
        let schema = Schema(versionedSchema: IterSchemaV5.self)
        let source = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)])
        let from = ModelContext(source)
        let mirror = try IterStoreSchema.makeInMemoryContainer()
        let to = ModelContext(mirror)

        var folders: [PersistentIdentifier: FolderRecord] = [:]
        var places: [PersistentIdentifier: PlaceRecord] = [:]
        var trips: [PersistentIdentifier: TripRecord] = [:]
        let frozenFolders = try from.fetch(FetchDescriptor<IterSchemaV5.FolderRecord>())
        let nested = frozenFolders.filter { $0.parent != nil }.map(\.id)
        for f in frozenFolders {
            let r = FolderRecord(id: f.id)
            to.insert(r)
            r.name = f.name; r.kindRaw = f.kindRaw; r.sortOrder = f.sortOrder; r.createdAt = f.createdAt; r.updatedAt = f.updatedAt
            r.isPinned = f.isPinned; r.pinnedAt = f.pinnedAt
            folders[f.persistentModelID] = r
        }
        for f in frozenFolders { if let parent = f.parent { folders[f.persistentModelID]?.parent = folders[parent.persistentModelID] } }
        for p in try from.fetch(FetchDescriptor<IterSchemaV5.PlaceRecord>()) {
            let r = PlaceRecord(id: p.id)
            to.insert(r)
            r.curatedID = p.curatedID; r.originRaw = p.originRaw; r.externalID = p.externalID; r.name = p.name; r.locality = p.locality
            r.latitude = p.latitude; r.longitude = p.longitude; r.timeZoneIdentifier = p.timeZoneIdentifier; r.categoryRaw = p.categoryRaw
            r.bestLightRaw = p.bestLightRaw; r.facing = p.facing; r.blurb = p.blurb; r.notes = p.notes; r.walkInMinutes = p.walkInMinutes
            r.elevationMeters = p.elevationMeters; r.popularity = p.popularity; r.tagsRaw = p.tagsRaw; r.isSaved = p.isSaved
            r.createdAt = p.createdAt; r.updatedAt = p.updatedAt; r.sortOrder = p.sortOrder; r.isPinned = p.isPinned; r.pinnedAt = p.pinnedAt
            r.sourcesRaw = p.sourcesRaw; r.citationsJSON = p.citationsJSON; r.verificationRaw = p.verificationRaw
            r.discoveredAt = p.discoveredAt; r.horizonJSON = p.horizonJSON
            r.folder = p.folder.flatMap { folders[$0.persistentModelID] }
            places[p.persistentModelID] = r
        }
        for t in try from.fetch(FetchDescriptor<IterSchemaV5.TripRecord>()) {
            let r = TripRecord(id: t.id)
            to.insert(r)
            r.name = t.name; r.startDayISO = t.startDayISO; r.dayCount = t.dayCount; r.notes = t.notes; r.createdAt = t.createdAt
            r.updatedAt = t.updatedAt; r.sortOrder = t.sortOrder; r.isPinned = t.isPinned; r.pinnedAt = t.pinnedAt
            r.transferTimingsRaw = t.transferTimingsRaw; r.startPlaceID = t.startPlaceID; r.timeZonePolicyRaw = t.timeZonePolicyRaw
            r.folder = t.folder.flatMap { folders[$0.persistentModelID] }
            trips[t.persistentModelID] = r
        }
        for s in try from.fetch(FetchDescriptor<IterSchemaV5.StopRecord>()) {
            let r = StopRecord(id: s.id)
            to.insert(r)
            r.dayIndex = s.dayIndex; r.sortOrder = s.sortOrder; r.sessionRaw = s.sessionRaw; r.setUpBufferMinutes = s.setUpBufferMinutes
            r.note = s.note; r.driveNote = s.driveNote; r.dwellMinutes = s.dwellMinutes; r.fixedArrivalISO = s.fixedArrivalISO
            r.kindRaw = s.kindRaw
            r.trip = s.trip.flatMap { trips[$0.persistentModelID] }
            r.place = s.place.flatMap { places[$0.persistentModelID] }
        }
        for x in try from.fetch(FetchDescriptor<IterSchemaV5.TripRunRecord>()) {
            let r = TripRunRecord(id: x.id)
            to.insert(r)
            r.tripID = x.tripID; r.stateRaw = x.stateRaw; r.startedAt = x.startedAt; r.endedAt = x.endedAt
            r.currentStopID = x.currentStopID; r.updatedAt = x.updatedAt
        }
        for x in try from.fetch(FetchDescriptor<IterSchemaV5.StopVisitRecord>()) {
            let r = StopVisitRecord(id: x.id)
            to.insert(r)
            r.runID = x.runID; r.stopID = x.stopID; r.statusRaw = x.statusRaw; r.departedForAt = x.departedForAt
            r.arrivedAt = x.arrivedAt; r.leftAt = x.leftAt; r.plannedLeaveBy = x.plannedLeaveBy
            r.plannedArrival = x.plannedArrival; r.updatedAt = x.updatedAt
        }
        for x in try from.fetch(FetchDescriptor<IterSchemaV5.DeletionRecord>()) {
            let r = DeletionRecord(id: x.id)
            to.insert(r)
            r.entityRaw = x.entityRaw; r.entityID = x.entityID; r.deletedAt = x.deletedAt
        }
        for x in try from.fetch(FetchDescriptor<IterSchemaV5.SyncPeerRecord>()) {
            let r = SyncPeerRecord(id: x.id)
            to.insert(r)
            r.peerName = x.peerName; r.lastSyncAt = x.lastSyncAt; r.lastSentToken = x.lastSentToken; r.pairingKeyRef = x.pairingKeyRef
        }
        try to.save()
        return try V5Dump.read(from: ModelContext(mirror), fixture: "dry-run", writtenSchemaVersion: "5.0.0",
                               generator: "V5Oracle: the frozen V5 classes, read on a copy", flattenedFolderIDs: nested)
    }

    /// The four-entity shape the old comparing code (`StoreComparison.compareLibrary`, the backup checks) takes. A V5 dump decodes as
    /// one: it keeps the old key names and the extra keys are ignored.
    static func expectedStore(from dump: V5Dump) throws -> ExpectedStore {
        try JSONDecoder().decode(ExpectedStore.self, from: try dump.encoded())
    }

    // MARK: Comparing, with no content in the output

    /// Every field of every record of both dumps. A difference carries the entity, the record's id and the field's NAME (a path
    /// inside a plan, with no index); never a value, a name or a note. `checks` counts the record-by-field pairs looked at.
    static func compare(expected: V5Dump, actual: V5Dump) throws -> (checks: Int, differences: [StoreDifference], skipped: [String]) {
        var checks = 0
        var differences: [StoreDifference] = []
        var skipped: [String] = []
        let someNested = !expected.flattenedFolderIDs.isEmpty

        func tree<R: Encodable>(_ record: R) throws -> [String: Any] {
            (try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any]) ?? [:]
        }
        func same(_ a: Any?, _ b: Any?) -> Bool {
            switch (a, b) {
            case (nil, nil): true
            case let (x as NSObject, y as NSObject): x.isEqual(y)
            default: false
            }
        }
        func name(_ path: String) -> String { path.replacingOccurrences(of: "\\[[0-9]+\\]", with: "", options: .regularExpression) }
        func note(_ entity: String, _ id: UUID, _ field: String) {
            differences.append(StoreDifference(entity: entity, id: id.uuidString, label: nil, field: field, before: "(not shown)", after: "(not shown)"))
        }
        func walk(_ entity: String, _ id: UUID, _ path: String, _ a: Any?, _ b: Any?) {
            switch (a, b) {
            case let (x as [String: Any], y as [String: Any]):
                for key in Set(x.keys).union(y.keys).sorted() { walk(entity, id, "\(path).\(key)", x[key], y[key]) }
            case let (x as [Any], y as [Any]):
                if x.count != y.count { note(entity, id, name(path) + ".count") }
                for i in 0..<min(x.count, y.count) { walk(entity, id, "\(path)[\(i)]", x[i], y[i]) }
            default:
                if !same(a, b) { note(entity, id, name(path)) }
            }
        }
        func run<R: Codable>(_ entity: String, _ want: [R], _ got: [R], id: (R) -> UUID, skip: Set<String> = []) throws {
            let wantByID = Dictionary(want.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a })
            let gotByID = Dictionary(got.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a })
            if want.count != wantByID.count || got.count != gotByID.count { note(entity, UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, "duplicate id") }
            checks += 1
            for missing in Set(wantByID.keys).subtracting(gotByID.keys).sorted(by: { $0.uuidString < $1.uuidString }) { note(entity, missing, "record missing after the upgrade") }
            for extra in Set(gotByID.keys).subtracting(wantByID.keys).sorted(by: { $0.uuidString < $1.uuidString }) { note(entity, extra, "record not there before the upgrade") }
            for key in wantByID.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
                guard let w = wantByID[key], let g = gotByID[key] else { continue }
                let wt = try tree(w), gt = try tree(g)
                for field in Set(wt.keys).union(gt.keys).sorted() where !skip.contains(field) {
                    checks += 1
                    walk(entity, key, field, wt[field], gt[field])
                }
            }
        }

        if expected.writtenSchemaVersion != actual.writtenSchemaVersion { note("store", UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, "writtenSchemaVersion") }
        if someNested {
            skipped.append("folder sortOrder/updatedAt/parentID/childIDs: \(expected.flattenedFolderIDs.count) nested folder(s) are flattened and the folders renumbered by the open, so those four fields are not compared")
        }
        try run("folder", expected.folders, actual.folders, id: \.id, skip: someNested ? folderFieldsRewrittenByFlatten : [])
        try run("place", expected.places, actual.places, id: \.id)
        try run("trip", expected.trips, actual.trips, id: \.id)
        try run("stop", expected.stops, actual.stops, id: \.id)
        try run("tripRun", expected.tripRuns, actual.tripRuns, id: \.id)
        try run("stopVisit", expected.stopVisits, actual.stopVisits, id: \.id)
        try run("deletion", expected.deletions, actual.deletions, id: \.id)
        try run("syncPeer", expected.syncPeers, actual.syncPeers, id: \.id)
        return (checks, differences, skipped)
    }
}

extension V5Dump {
    /// Records per entity, all eight.
    var entityCounts: [String: Int] {
        ["folders": folders.count, "places": places.count, "trips": trips.count, "stops": stops.count, "tripRuns": tripRuns.count,
         "stopVisits": stopVisits.count, "deletions": deletions.count, "syncPeers": syncPeers.count]
    }
}
