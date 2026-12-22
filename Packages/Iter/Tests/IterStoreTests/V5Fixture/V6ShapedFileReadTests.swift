import Foundation
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// Checklist item 2 of V6-RULINGS.md: a build with NO V6 code reads a V6-shaped `.iter` v2 file.
///
/// `Fixtures/documents/v6-shaped/library-with-full-costs.iter` is written by hand: every trip and every stop carries a `costs`
/// object with every key the other team's draft (`~/Developer/claude/iter-trip-costs/v6/V6-FIELDS.md`) will write, with the JSON
/// type that file gives each key. `library-with-default-costs.iter` is what a V6 build is expected to write for trips nobody
/// priced: nil optionals left out, the plain Bools kept.
///
/// What these tests PIN, on today's code: the file decodes; it decodes to exactly what it does without the `costs` objects; it
/// imports (as a copy, and as a merge); and what today's code exports from the result has no `costs` key. The last one is a
/// KNOWN LOSS, not a wish: a V5 build drops `costs` without a word, so a file that goes through an older build and comes back
/// has lost every cost field. V6-RULINGS.md decision 5 (keep-local) is the ruling that stops the newer build from blanking its
/// own costs when such a file is merged.
@MainActor
@Suite("A pre-V6 build reads a V6-shaped .iter file")
struct V6ShapedFileReadTests {
    nonisolated static let tripKeys: Set<String> = [
        "vehicleID", "fuelBasis", "customMPG", "gasPriceMilli", "gasPriceSetAt", "gasPriceGrade", "electricityPriceMilli",
        "dayStartMinutes", "dayStartOverrides", "drivingLimitMinutes", "latestArrivalMinutes", "fuelGrade", "transferTimingDefault",
        "nightlyBudgetCents", "avoidTolls", "avoidHighways", "fuelReservePercent",
    ]
    nonisolated static let stopKeys: Set<String> = [
        "role", "isSkipped", "stayNights", "stayTotalCents", "stayURL", "stayConfirmation", "stayNotes", "stayMapItemID",
        "fuelPriceMilli", "fuelPriceSetAt", "fuelPriceGrade",
    ]
    nonisolated static let documents = ["library-with-full-costs.iter", "library-with-default-costs.iter"]

    // MARK: Helpers

    static func data(_ name: String) throws -> Data {
        let folder = try #require(DocFixtures.documentsFolder, "Fixtures/documents is missing from the test bundle")
        return try Data(contentsOf: folder.appending(path: "v6-shaped/\(name)"))
    }

    static func object(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// The same document with the `costs` object of every trip and every stop removed.
    static func withoutCosts(_ root: [String: Any]) throws -> [String: Any] {
        var out = root
        var trips = try #require(root["trips"] as? [[String: Any]])
        for t in trips.indices {
            trips[t]["costs"] = nil
            var stops = (trips[t]["stops"] as? [[String: Any]]) ?? []
            for s in stops.indices { stops[s]["costs"] = nil }
            trips[t]["stops"] = stops
        }
        out["trips"] = trips
        return out
    }

    static func serialized(_ root: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]) }

    /// Every key of every object anywhere in a JSON value.
    static func allKeys(_ value: Any) -> Set<String> {
        switch value {
        case let object as [String: Any]: Set(object.keys).union(object.values.flatMap { allKeys($0) })
        case let array as [Any]: Set(array.flatMap { allKeys($0) })
        default: []
        }
    }

    struct TempStore {
        var store: LibraryStore
        var directory: URL
        func remove() { try? FileManager.default.removeItem(at: directory) }
    }

    /// A file store at an explicit URL inside a fresh temporary folder, with a fixed clock.
    static func makeStore() throws -> TempStore {
        let dir = try V5Sandbox.makeDirectory("v6shaped")
        let url = dir.appending(path: "Iter.store")
        try V5Sandbox.requireInsideTemp(url)
        let container = try IterStoreSchema.makeContainer(url: url)
        let clock = V5FixtureClock(start: V5FixtureData.clockStart)
        return TempStore(store: LibraryStore(container: container, clock: { clock.read() }), directory: dir)
    }

    static func counts(_ store: LibraryStore) -> [Int] {
        [store.allTrips().count, store.allPlaces().count, store.allFolders().count,
         (try? store.context.fetch(FetchDescriptor<StopRecord>()).count) ?? -1,
         (try? store.context.fetch(FetchDescriptor<DeletionRecord>()).count) ?? -1]
    }

    // MARK: The documents themselves

    @Test func theFullDocumentCarriesEveryKeyOfTheDraftOnEveryTripAndStop() throws {
        let root = try Self.object(Self.data("library-with-full-costs.iter"))
        #expect(root["formatVersion"] as? Int == 2)
        let trips = try #require(root["trips"] as? [[String: Any]])
        #expect(trips.count == 2)
        var stopCount = 0
        for trip in trips {
            let costs = try #require(trip["costs"] as? [String: Any], "every trip has a costs object")
            #expect(Set(costs.keys) == Self.tripKeys)
            for stop in try #require(trip["stops"] as? [[String: Any]]) {
                stopCount += 1
                let stopCosts = try #require(stop["costs"] as? [String: Any], "every stop has a costs object")
                #expect(Set(stopCosts.keys) == Self.stopKeys)
            }
        }
        #expect(stopCount == 5)
    }

    @Test func theDefaultDocumentHasTheCostsObjectsAV6WriterLeavesForUnpricedTrips() throws {
        let root = try Self.object(Self.data("library-with-default-costs.iter"))
        let trip = try #require((root["trips"] as? [[String: Any]])?.first)
        #expect(Set(try #require(trip["costs"] as? [String: Any]).keys) == ["avoidHighways", "avoidTolls", "dayStartOverrides"])
        for stop in try #require(trip["stops"] as? [[String: Any]]) {
            #expect(Set(try #require(stop["costs"] as? [String: Any]).keys) == ["isSkipped"])
        }
    }

    // MARK: Today's code reads it

    @Test(arguments: V6ShapedFileReadTests.documents)
    func todaysDecoderReadsIt(name: String) throws {
        let data = try Self.data(name)
        let file = try ITERFileV2.decode(data)
        #expect(file.formatVersion == 2 && file.kind == .library)
        guard case .v2(let viaDispatch) = try ITERFile.read(data) else { Issue.record("the version dispatch did not give a v2 file"); return }
        #expect(viaDispatch == file)
        let root = try Self.object(data)
        let jsonTrips = try #require(root["trips"] as? [[String: Any]])
        #expect(file.trips.count == jsonTrips.count)
        #expect(file.trips.map { $0.stops.count } == jsonTrips.map { ($0["stops"] as? [Any])?.count ?? -1 })
        #expect(file.trips.allSatisfy { !$0.name.isEmpty && !$0.stops.isEmpty })
    }

    @Test(arguments: V6ShapedFileReadTests.documents)
    func itDecodesToExactlyWhatItIsWithoutTheCostsObjects(name: String) throws {
        let root = try Self.object(Self.data(name))
        let stripped = try Self.withoutCosts(root)
        let strippedKeys = Self.allKeys(stripped)
        #expect(!strippedKeys.contains("costs"))
        #expect(Self.allKeys(root).contains("costs"), "the original really has costs objects, so the comparison is not vacuous")
        let with = try ITERFileV2.decode(Self.serialized(root))
        let without = try ITERFileV2.decode(Self.serialized(stripped))
        #expect(with == without)
        #expect(with.trips == without.trips)
        #expect(with.places == without.places)
        #expect(with.folders == without.folders)
        #expect(with.tombstones == without.tombstones)
        // Re-encoding gives the same bytes: nothing of `costs` is held anywhere.
        #expect(try with.encoded() == without.encoded())
    }

    @Test(arguments: V6ShapedFileReadTests.documents)
    func itImportsAsACopyAndMergesIntoAStoreInATempFolder(name: String) throws {
        let data = try Self.data(name)
        let withFile = try ITERFileV2.decode(data)
        let withoutFile = try ITERFileV2.decode(Self.serialized(Self.withoutCosts(Self.object(data))))

        // As a copy: new trips, every stop kept.
        let copy = try Self.makeStore()
        defer { copy.remove() }
        let copied = copy.store.importAsCopy(.v2(withFile))
        copy.store.flush()
        #expect(copied.count == withFile.trips.count)
        #expect(copied.map { $0.stops?.count ?? 0 }.sorted() == withFile.trips.map(\.stops.count).sorted())
        #expect(copy.store.lastSaveError == nil)
        #expect(Set(copied.map(\.id)).isDisjoint(with: Set(withFile.trips.map(\.id))), "a copy has new ids")

        // As a merge: the ids are kept, and the store ends exactly as if the file had no costs objects.
        let with = try Self.makeStore(), without = try Self.makeStore()
        defer { with.remove(); without.remove() }
        let plan = with.store.importMerging(withFile)
        without.store.importMerging(withoutFile)
        with.store.flush(); without.store.flush()
        #expect(plan.trips.inserts.count == withFile.trips.count)
        #expect(with.store.lastSaveError == nil && without.store.lastSaveError == nil)
        #expect(Set(with.store.trips.values().map(\.id)) == Set(withFile.trips.map(\.id)))
        #expect(Self.counts(with.store) == Self.counts(without.store))
        let fixed = Date(timeIntervalSince1970: 0)
        with.store.clock = { fixed }
        without.store.clock = { fixed }
        // The export lists records in whatever order the store returns them, which is not promised: compare by id.
        let a = try ITERFileV2.decode(with.store.exportLibrary().encoded())
        let b = try ITERFileV2.decode(without.store.exportLibrary().encoded())
        func byID<T>(_ items: [T], _ id: (T) -> UUID) -> [T] { items.sorted { id($0).uuidString < id($1).uuidString } }
        #expect(byID(a.trips, \.id) == byID(b.trips, \.id))
        #expect(byID(a.places, \.id) == byID(b.places, \.id))
        #expect(byID(a.folders, \.id) == byID(b.folders, \.id))
        #expect(byID(a.tombstones, \.id) == byID(b.tombstones, \.id))
        #expect(a.trips.count == withFile.trips.count)
    }

    /// THE KNOWN LOSS (V6-RULINGS.md decision 5 and its Q5 risk): today's code keeps nothing of `costs`, so what it exports from
    /// a V6-shaped file has no `costs` key and none of the V6 key names. A file that goes through a pre-V6 build and back has
    /// lost its cost fields, silently. This test pins that as a fact; it is not an endorsement.
    @Test(arguments: V6ShapedFileReadTests.documents)
    func whatTodaysCodeExportsFromItHasNoCostsKeyAtAll(name: String) throws {
        let file = try ITERFileV2.decode(Self.data(name))
        let temp = try Self.makeStore()
        defer { temp.remove() }
        temp.store.importMerging(file)
        temp.store.flush()
        let exported = try temp.store.exportLibrary().encoded()
        let keys = Self.allKeys(try JSONSerialization.jsonObject(with: exported))
        #expect(!keys.contains("costs"))
        #expect(keys.isDisjoint(with: Self.tripKeys.union(Self.stopKeys)), "no V6 key survives the round trip: \(keys.intersection(Self.tripKeys.union(Self.stopKeys)))")
        // And a single-trip export of the same data.
        let tripID = try #require(file.trips.first?.id)
        let single = try #require(temp.store.exportV2(tripID: tripID)).encoded()
        let singleKeys = Self.allKeys(try JSONSerialization.jsonObject(with: single))
        #expect(!singleKeys.contains("costs") && singleKeys.isDisjoint(with: Self.tripKeys.union(Self.stopKeys)))
    }

    /// A V6 writer may change the shape of `costs` (an array, a string, null, new nested keys); today's reader must not care.
    @Test func costsOfAnyJSONTypeIsIgnored() throws {
        let root = try Self.object(Self.data("library-with-full-costs.iter"))
        let baseline = try ITERFileV2.decode(Self.serialized(Self.withoutCosts(root)))
        let nested: [String: Any] = ["unknownKey": ["deep": [1, 2]]]
        let shapes: [Any] = ["text", 7, 2.5, true, NSNull(), [1, 2, 3], [String: Any](), nested]
        for shape in shapes {
            var changed = root
            var trips = try #require(root["trips"] as? [[String: Any]])
            for t in trips.indices {
                trips[t]["costs"] = shape
                var stops = (trips[t]["stops"] as? [[String: Any]]) ?? []
                for s in stops.indices { stops[s]["costs"] = shape }
                trips[t]["stops"] = stops
            }
            changed["trips"] = trips
            let file = try ITERFileV2.decode(Self.serialized(changed))
            #expect(file == baseline, "costs = \(shape)")
        }
    }

    // MARK: A newer format version

    @Test func aFormatVersion3DocumentIsRefusedWithTheUnsupportedVersionErrorAndWritesNothing() throws {
        var root = try Self.object(Self.data("library-with-full-costs.iter"))
        root["formatVersion"] = 3
        let data = try Self.serialized(root)
        #expect(throws: ITERFileError.unsupportedVersion(3)) { try ITERFile.read(data) }
        #expect(throws: ITERFileError.unsupportedVersion(3)) { try ITERFileV2.decode(data) }

        let temp = try Self.makeStore()
        defer { temp.remove() }
        let before = (Self.counts(temp.store), temp.store.revision, temp.store.saveCount)
        #expect(before.0 == [0, 0, 0, 0, 0])
        let storeFile = temp.directory.appending(path: "Iter.store")
        temp.store.flush()
        let bytesBefore = try TestSupport.sha256(storeFile)
        // The only way a file reaches the store is a decoded `ITERFile`; there is none, so no import can run.
        var imported = false
        do {
            let file = try ITERFile.read(data)
            imported = true
            temp.store.importMerging(file)
        } catch let error as ITERFileError {
            #expect(error == .unsupportedVersion(3))
        }
        temp.store.flush()
        #expect(!imported)
        #expect(Self.counts(temp.store) == before.0)
        #expect(temp.store.revision == before.1 && temp.store.saveCount == before.2)
        #expect(temp.store.lastSaveError == nil)
        #expect(!temp.store.context.hasChanges)
        #expect(try TestSupport.sha256(storeFile) == bytesBefore, "the store file is byte for byte as it was")
    }
}
