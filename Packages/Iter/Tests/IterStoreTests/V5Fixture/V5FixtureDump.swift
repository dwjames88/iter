import Foundation
import SwiftData
import IterModel
@testable import IterStore

/// `as-written.json` and `expected.json` of the v5 fixture: every column of every record of all eight V5 entities, read
/// with raw fetches (no repository). The four entities `ExpectedStore` knows keep its key names, so
/// `ExpectedStore.load("v5")` still decodes the file (it ignores the keys it does not know). Dates are
/// `timeIntervalSinceReferenceDate` numbers, UUIDs are uppercase strings, arrays are sorted by id, except a trip's
/// `stopIDs` (in `orderedStops` order). A key whose value is nil is absent.
struct V5Dump: Codable, Equatable {
    var fixture: String
    var writtenSchemaVersion: String
    var generator: String
    /// The folders that are nested in the written store (and lose their parent when it is opened).
    var flattenedFolderIDs: [UUID]
    var folders: [Folder]
    var places: [Place]
    var trips: [Trip]
    var stops: [Stop]
    var tripRuns: [Run]
    var stopVisits: [Visit]
    var deletions: [Deletion]
    var syncPeers: [Peer]

    struct Folder: Codable, Equatable {
        var id: UUID, name: String, kindRaw: String, sortOrder: Double, createdAt: Double, updatedAt: Double
        var isPinned: Bool, pinnedAt: Double?, parentID: UUID?, childIDs: [UUID], tripIDs: [UUID], placeIDs: [UUID]
    }

    struct Place: Codable, Equatable {
        var id: UUID, curatedID: String?, originRaw: String, externalID: String?, name: String, locality: String
        var latitude: Double, longitude: Double, timeZoneIdentifier: String, categoryRaw: String, bestLightRaw: String
        var facing: Double?, blurb: String, notes: String, walkInMinutes: Int?, elevationMeters: Double?
        var popularity: Int, tagsRaw: String, isSaved: Bool, createdAt: Double, updatedAt: Double
        var folderID: UUID?, sortOrder: Double, isPinned: Bool, pinnedAt: Double?
        var sourcesRaw: String, citationsJSON: String, verificationRaw: String, discoveredAt: Double?, horizonJSON: String
        var stopIDs: [UUID]
    }

    struct Trip: Codable, Equatable {
        var id: UUID, name: String, startDayISO: String, dayCount: Int, notes: String, createdAt: Double, updatedAt: Double
        var folderID: UUID?, sortOrder: Double, isPinned: Bool, pinnedAt: Double?, transferTimingsRaw: String
        var startPlaceID: UUID?, timeZonePolicyRaw: String
        var stopIDs: [UUID]
        var plan: ITERFileV1.TripDTO?
    }

    struct Stop: Codable, Equatable {
        var id: UUID, dayIndex: Int, sortOrder: Double, sessionRaw: String, setUpBufferMinutes: Int, note: String
        var driveNote: String, dwellMinutes: Int, fixedArrivalISO: String, kindRaw: String
        var tripID: UUID?, placeID: UUID?
    }

    struct Run: Codable, Equatable {
        var id: UUID, tripID: UUID, stateRaw: String, startedAt: Double?, endedAt: Double?, currentStopID: UUID?
        var updatedAt: Double
    }

    struct Visit: Codable, Equatable {
        var id: UUID, runID: UUID, stopID: UUID, statusRaw: String
        var departedForAt: Double?, arrivedAt: Double?, leftAt: Double?, plannedLeaveBy: Double?, plannedArrival: Double?
        var updatedAt: Double
    }

    struct Deletion: Codable, Equatable {
        var id: UUID, entityRaw: String, entityID: UUID, deletedAt: Double
    }

    struct Peer: Codable, Equatable {
        var id: UUID, peerName: String, lastSyncAt: Double?, lastSentToken: String, pairingKeyRef: String
    }

    /// The id of every record of every entity.
    var allIDs: [UUID] {
        var ids: [UUID] = []
        ids += folders.map(\.id)
        ids += places.map(\.id)
        ids += trips.map(\.id)
        ids += stops.map(\.id)
        ids += tripRuns.map(\.id)
        ids += stopVisits.map(\.id)
        ids += deletions.map(\.id)
        ids += syncPeers.map(\.id)
        return ids
    }

    // MARK: Encoding

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    func encoded() throws -> Data { try Self.encoder().encode(self) }

    static func decode(_ data: Data) throws -> V5Dump { try JSONDecoder().decode(V5Dump.self, from: data) }

    // MARK: Reading a store

    /// Every record of the store behind `context`, with raw fetches. Nothing is written.
    static func read(from context: ModelContext, fixture: String, writtenSchemaVersion: String, generator: String,
                     flattenedFolderIDs: [UUID]) throws -> V5Dump {
        func byID<R>(_ records: [R], _ id: (R) -> UUID) -> [R] { records.sorted { id($0).uuidString < id($1).uuidString } }
        return V5Dump(
            fixture: fixture, writtenSchemaVersion: writtenSchemaVersion, generator: generator,
            flattenedFolderIDs: flattenedFolderIDs.sorted { $0.uuidString < $1.uuidString },
            folders: byID(try context.fetch(FetchDescriptor<FolderRecord>()), \.id).map(Folder.init),
            places: byID(try context.fetch(FetchDescriptor<PlaceRecord>()), \.id).map(Place.init),
            trips: byID(try context.fetch(FetchDescriptor<TripRecord>()), \.id).map(Trip.init),
            stops: byID(try context.fetch(FetchDescriptor<StopRecord>()), \.id).map(Stop.init),
            tripRuns: byID(try context.fetch(FetchDescriptor<TripRunRecord>()), \.id).map(Run.init),
            stopVisits: byID(try context.fetch(FetchDescriptor<StopVisitRecord>()), \.id).map(Visit.init),
            deletions: byID(try context.fetch(FetchDescriptor<DeletionRecord>()), \.id).map(Deletion.init),
            syncPeers: byID(try context.fetch(FetchDescriptor<SyncPeerRecord>()), \.id).map(Peer.init))
    }

    /// The folders of the store that have a parent.
    static func nestedFolderIDs(in context: ModelContext) throws -> [UUID] {
        try context.fetch(FetchDescriptor<FolderRecord>()).filter { $0.parent != nil }.map(\.id)
    }
}

// MARK: - Record initialisers (also used on a fresh record, to know what "default" is)

private func seconds(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate }
private func sortedIDs<R>(_ records: [R]?, _ id: (R) -> UUID) -> [UUID] {
    (records ?? []).map(id).sorted { $0.uuidString < $1.uuidString }
}

extension V5Dump.Folder {
    init(_ r: FolderRecord) {
        self.init(id: r.id, name: r.name, kindRaw: r.kindRaw, sortOrder: r.sortOrder, createdAt: seconds(r.createdAt),
                  updatedAt: seconds(r.updatedAt), isPinned: r.isPinned, pinnedAt: r.pinnedAt.map(seconds), parentID: r.parent?.id,
                  childIDs: sortedIDs(r.children, \.id), tripIDs: sortedIDs(r.trips, \.id), placeIDs: sortedIDs(r.places, \.id))
    }
}

extension V5Dump.Place {
    init(_ r: PlaceRecord) {
        self.init(id: r.id, curatedID: r.curatedID, originRaw: r.originRaw, externalID: r.externalID, name: r.name,
                  locality: r.locality, latitude: r.latitude, longitude: r.longitude, timeZoneIdentifier: r.timeZoneIdentifier,
                  categoryRaw: r.categoryRaw, bestLightRaw: r.bestLightRaw, facing: r.facing, blurb: r.blurb, notes: r.notes,
                  walkInMinutes: r.walkInMinutes, elevationMeters: r.elevationMeters, popularity: r.popularity,
                  tagsRaw: r.tagsRaw, isSaved: r.isSaved, createdAt: seconds(r.createdAt), updatedAt: seconds(r.updatedAt),
                  folderID: r.folder?.id, sortOrder: r.sortOrder, isPinned: r.isPinned, pinnedAt: r.pinnedAt.map(seconds),
                  sourcesRaw: r.sourcesRaw, citationsJSON: r.citationsJSON, verificationRaw: r.verificationRaw,
                  discoveredAt: r.discoveredAt.map(seconds), horizonJSON: r.horizonJSON, stopIDs: sortedIDs(r.stops, \.id))
    }
}

extension V5Dump.Trip {
    init(_ r: TripRecord) {
        self.init(id: r.id, name: r.name, startDayISO: r.startDayISO, dayCount: r.dayCount, notes: r.notes,
                  createdAt: seconds(r.createdAt), updatedAt: seconds(r.updatedAt), folderID: r.folder?.id,
                  sortOrder: r.sortOrder, isPinned: r.isPinned, pinnedAt: r.pinnedAt.map(seconds),
                  transferTimingsRaw: r.transferTimingsRaw, startPlaceID: r.startPlaceID,
                  timeZonePolicyRaw: r.timeZonePolicyRaw, stopIDs: r.orderedStops.map(\.id),
                  plan: ITERFileV1(trip: r.value(), exportedAt: Date(timeIntervalSince1970: 0)).plan)
    }
}

extension V5Dump.Stop {
    init(_ r: StopRecord) {
        self.init(id: r.id, dayIndex: r.dayIndex, sortOrder: r.sortOrder, sessionRaw: r.sessionRaw,
                  setUpBufferMinutes: r.setUpBufferMinutes, note: r.note, driveNote: r.driveNote,
                  dwellMinutes: r.dwellMinutes, fixedArrivalISO: r.fixedArrivalISO, kindRaw: r.kindRaw,
                  tripID: r.trip?.id, placeID: r.place?.id)
    }
}

extension V5Dump.Run {
    init(_ r: TripRunRecord) {
        self.init(id: r.id, tripID: r.tripID, stateRaw: r.stateRaw, startedAt: r.startedAt.map(seconds),
                  endedAt: r.endedAt.map(seconds), currentStopID: r.currentStopID, updatedAt: seconds(r.updatedAt))
    }
}

extension V5Dump.Visit {
    init(_ r: StopVisitRecord) {
        self.init(id: r.id, runID: r.runID, stopID: r.stopID, statusRaw: r.statusRaw,
                  departedForAt: r.departedForAt.map(seconds), arrivedAt: r.arrivedAt.map(seconds),
                  leftAt: r.leftAt.map(seconds), plannedLeaveBy: r.plannedLeaveBy.map(seconds),
                  plannedArrival: r.plannedArrival.map(seconds), updatedAt: seconds(r.updatedAt))
    }
}

extension V5Dump.Deletion {
    init(_ r: DeletionRecord) {
        self.init(id: r.id, entityRaw: r.entityRaw, entityID: r.entityID, deletedAt: seconds(r.deletedAt))
    }
}

extension V5Dump.Peer {
    init(_ r: SyncPeerRecord) {
        self.init(id: r.id, peerName: r.peerName, lastSyncAt: r.lastSyncAt.map(seconds), lastSentToken: r.lastSentToken,
                  pairingKeyRef: r.pairingKeyRef)
    }
}

// MARK: - Comparing

/// Field-level comparison of two dumps, by each record's JSON (so a field added to a record type is compared without
/// being named here). Differences read "entity id (label): field expected -> actual".
enum V5DumpComparison {
    /// `ignoringUpdatedAtOf`: folders whose `updatedAt` an open restamps (the flattened ones), when the caller's clock is
    /// not the one that wrote `expected.json`.
    static func differences(expected: V5Dump, actual: V5Dump, ignoringUpdatedAtOf folderIDs: Set<UUID> = []) throws -> [String] {
        var out: [String] = []
        if expected.writtenSchemaVersion != actual.writtenSchemaVersion {
            out.append("writtenSchemaVersion \(expected.writtenSchemaVersion) -> \(actual.writtenSchemaVersion)")
        }
        if expected.flattenedFolderIDs != actual.flattenedFolderIDs {
            out.append("flattenedFolderIDs \(expected.flattenedFolderIDs) -> \(actual.flattenedFolderIDs)")
        }
        out += try compare("folder", expected.folders, actual.folders, id: \.id, label: \.name) { id, key in
            key == "updatedAt" && folderIDs.contains(id)
        }
        out += try compare("place", expected.places, actual.places, id: \.id, label: \.name)
        out += try compare("trip", expected.trips, actual.trips, id: \.id, label: \.name)
        out += try compare("stop", expected.stops, actual.stops, id: \.id, label: { _ in "" })
        out += try compare("tripRun", expected.tripRuns, actual.tripRuns, id: \.id, label: \.stateRaw)
        out += try compare("stopVisit", expected.stopVisits, actual.stopVisits, id: \.id, label: \.statusRaw)
        out += try compare("deletion", expected.deletions, actual.deletions, id: \.id, label: \.entityRaw)
        out += try compare("syncPeer", expected.syncPeers, actual.syncPeers, id: \.id, label: \.peerName)
        return out
    }

    private static func tree<R: Encodable>(_ record: R) throws -> [String: Any] {
        let data = try JSONEncoder().encode(record)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private static func text(_ value: Any?) -> String {
        guard let value else { return "nil" }
        let s = String(describing: value).replacingOccurrences(of: "\n", with: " ")
        return s.count > 90 ? String(s.prefix(90)) + "..." : s
    }

    private static func same(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case let (x as NSObject, y as NSObject): x.isEqual(y)
        default: false
        }
    }

    private static func compare<R: Codable>(_ entity: String, _ expected: [R], _ actual: [R], id: (R) -> UUID, label: (R) -> String,
                                            skip: (UUID, String) -> Bool = { _, _ in false }) throws -> [String] {
        var out: [String] = []
        let want = Dictionary(expected.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a })
        let got = Dictionary(actual.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a })
        for missing in Set(want.keys).subtracting(got.keys).sorted(by: { $0.uuidString < $1.uuidString }) {
            out.append("\(entity) \(missing) (\(label(want[missing]!))): missing from the store")
        }
        for extra in Set(got.keys).subtracting(want.keys).sorted(by: { $0.uuidString < $1.uuidString }) {
            out.append("\(entity) \(extra) (\(label(got[extra]!))): not in the expected dump")
        }
        for key in want.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let w = want[key], let g = got[key] else { continue }
            let wt = try tree(w), gt = try tree(g)
            for field in Set(wt.keys).union(gt.keys).sorted() where !skip(key, field) && !same(wt[field], gt[field]) {
                out.append("\(entity) \(key) (\(label(w))): \(field) \(text(wt[field])) -> \(text(gt[field]))")
            }
        }
        return out
    }

    // MARK: Which fields are non-default

    /// Every JSON key a fresh record or any record has (a nil value is an absent key).
    static func fieldNames<R: Codable>(default defaultRecord: R, records: [R]) throws -> Set<String> {
        Set(try tree(defaultRecord).keys).union(try records.flatMap { Set(try tree($0).keys) })
    }

    /// The keys of `defaultRecord`, of any record, and of `universe` (the columns the live class has) for which no record of
    /// `records` differs from the fresh record. A key a record leaves out is nil.
    static func fieldsNeverSet<R: Codable>(default defaultRecord: R, records: [R], universe: Set<String> = []) throws -> [String] {
        let base = try tree(defaultRecord)
        let trees = try records.map { try tree($0) }
        let keys = Set(base.keys).union(trees.flatMap(\.keys)).union(universe)
        return keys.filter { key in !trees.contains { !same($0[key], base[key]) } }.sorted()
    }
}
