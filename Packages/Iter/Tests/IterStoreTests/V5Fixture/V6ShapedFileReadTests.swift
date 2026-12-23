import Foundation
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// A V6-shaped `.iter` v2 file, read by a build that has the cost fields.
///
/// `Fixtures/documents/v6-shaped/library-with-full-costs.iter` is written by hand: every trip and every stop carries a `costs`
/// object with every cost key, with the JSON type each key has in a file. `library-with-default-costs.iter` is what a build writes
/// for trips nobody priced: nil optionals left out, the plain Bools kept. A build without the cost fields was shown, before they
/// landed, to read both and to drop `costs` on its next export.
///
/// What these tests pin: the file decodes; every cost key is read and written back as the document has it; it imports as a copy and
/// as a merge with every cost field, and a library or single-trip export carries them (the shared form without the stays' booking
/// text); a `costs` value this build cannot read is taken as no `costs`, so a merge leaves this device's costs as they are, and it
/// is counted; and a file this build cannot read whole (a newer format, a time-zone policy it does not know) writes nothing.
@MainActor
@Suite("A V6 build reads a V6-shaped .iter file")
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

    /// Every trip's and every stop's `costs` object, by "trip <id>" and "stop <id>".
    static func costsByID(_ root: [String: Any]) throws -> [String: NSDictionary] {
        var out: [String: NSDictionary] = [:]
        for trip in try #require(root["trips"] as? [[String: Any]]) {
            out["trip " + (try #require(trip["id"] as? String))] = trip["costs"] as? NSDictionary
            for stop in (trip["stops"] as? [[String: Any]]) ?? [] {
                out["stop " + (try #require(stop["id"] as? String))] = stop["costs"] as? NSDictionary
            }
        }
        return out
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

    /// Every key of every `costs` object is read: written back by this build, each object is the document's own, key for key and
    /// value for value. Everything else in the file reads as it does without the `costs` objects.
    @Test(arguments: V6ShapedFileReadTests.documents)
    func everyCostKeyIsReadAndWrittenBackAsTheDocumentHasIt(name: String) throws {
        let data = try Self.data(name)
        let root = try Self.object(data)
        let file = try ITERFileV2.decode(data)
        #expect(try Self.costsByID(Self.object(file.encoded())) == Self.costsByID(root))
        #expect(try Self.costsByID(root).count == file.trips.count + file.trips.map(\.stops.count).reduce(0, +), "not vacuous")
        let without = try ITERFileV2.decode(Self.serialized(Self.withoutCosts(root)))
        #expect(file.places == without.places && file.folders == without.folders && file.tombstones == without.tombstones)
        let stripped = file.trips.map { trip -> Trip in
            var trip = trip
            trip.costs = nil
            trip.stops = trip.stops.map { stop in
                var stop = stop
                stop.costs = nil
                return stop
            }
            return trip
        }
        #expect(stripped == without.trips)
    }

    /// Imported as a copy, every cost field comes along; merged, the ids are kept and a library export gives back every `costs`
    /// object as the document has it. Exports are compared by id, never by bytes: a store returns records in no promised order.
    @Test(arguments: V6ShapedFileReadTests.documents)
    func itImportsAsACopyAndAsAMergeWithEveryCostField(name: String) throws {
        let data = try Self.data(name)
        let file = try ITERFileV2.decode(data)

        let copy = try Self.makeStore()
        defer { copy.remove() }
        let copied = copy.store.importAsCopy(.v2(file))
        copy.store.flush()
        #expect(copied.count == file.trips.count && copy.store.lastSaveError == nil)
        #expect(Set(copied.map(\.id)).isDisjoint(with: Set(file.trips.map(\.id))), "a copy has new ids")
        #expect(Set(copied.map(\.costs)) == Set(file.trips.compactMap(\.costs)))
        #expect(copied.flatMap { $0.orderedStops.map(\.costs) }.count == file.trips.flatMap(\.stops).count)
        #expect(Set(copied.flatMap { $0.orderedStops.map(\.costs) }) == Set(file.trips.flatMap(\.stops).compactMap(\.costs)))

        let merged = try Self.makeStore()
        defer { merged.remove() }
        let plan = merged.store.importMerging(file)
        merged.store.flush()
        #expect(plan.trips.inserts.count == file.trips.count && merged.store.lastSaveError == nil)
        #expect(Set(merged.store.trips.values().map(\.id)) == Set(file.trips.map(\.id)))
        let exported = try Self.object(merged.store.exportLibrary().encoded())
        #expect(try Self.costsByID(exported) == Self.costsByID(Self.object(data)))

        // Everything but the costs is what a merge of the same file without them gives, compared by id.
        let without = try Self.makeStore()
        defer { without.remove() }
        without.store.importMerging(try ITERFileV2.decode(Self.serialized(Self.withoutCosts(Self.object(data)))))
        without.store.flush()
        let a = try ITERFileV2.decode(merged.store.exportLibrary().encoded())
        let b = try ITERFileV2.decode(without.store.exportLibrary().encoded())
        func byID<T>(_ items: [T], _ id: (T) -> UUID) -> [T] { items.sorted { id($0).uuidString < id($1).uuidString } }
        #expect(byID(a.places, \.id) == byID(b.places, \.id))
        #expect(byID(a.folders, \.id) == byID(b.folders, \.id))
        #expect(byID(a.tombstones, \.id) == byID(b.tombstones, \.id))
        #expect(Self.counts(merged.store) == Self.counts(without.store))
    }

    /// A single trip leaves with its costs: the complete form with every key, the shared form with every key but the stays' link,
    /// confirmation and notes, which it names as withheld.
    @Test(arguments: V6ShapedFileReadTests.documents)
    func aSingleTripExportCarriesItsCosts(name: String) throws {
        let data = try Self.data(name)
        let file = try ITERFileV2.decode(data)
        let original = try Self.costsByID(Self.object(data))
        let temp = try Self.makeStore()
        defer { temp.remove() }
        temp.store.importMerging(file)
        temp.store.flush()
        let trip = try #require(file.trips.first)
        let complete = try Self.object(try #require(temp.store.exportV2(tripID: trip.id, form: .complete)).encoded())
        let shared = try Self.object(try #require(temp.store.exportV2(tripID: trip.id, form: .shared)).encoded())
        let completeCosts = try Self.costsByID(complete), sharedCosts = try Self.costsByID(shared)
        #expect(completeCosts.count == 1 + trip.stops.count && sharedCosts.count == completeCosts.count)
        for (key, value) in completeCosts { #expect(original[key] == value, "\(key)") }
        let withheld = ["stayURL", "stayConfirmation", "stayNotes"]
        for (key, value) in sharedCosts {
            let expected = try #require(original[key]?.mutableCopy() as? NSMutableDictionary)
            if key.hasPrefix("stop ") { expected.removeObjects(forKeys: withheld) }
            #expect(expected.isEqual(value), "\(key)")
        }
        #expect(complete["withheld"] == nil)
        #expect(shared["withheld"] as? [String] == withheld.map { "stop.costs." + $0 })
    }

    /// A `costs` value this build cannot read reads as no `costs` at all, which a merge takes as "leave this device's costs as they
    /// are", and it is counted for the import's report (a count, nothing of the file's content). That is a value of another JSON type,
    /// and an object holding none of the keys a writer always writes (`{}`, or only keys this build does not know).
    @Test func aCostsValueThisBuildCannotReadIsReadAsNone() throws {
        let root = try Self.object(Self.data("library-with-full-costs.iter"))
        let baseline = try ITERFileV2.decode(Self.serialized(Self.withoutCosts(root)))
        func replacingCosts(with shape: Any) throws -> Data {
            var changed = root
            var trips = try #require(root["trips"] as? [[String: Any]])
            for t in trips.indices {
                trips[t]["costs"] = shape
                var stops = (trips[t]["stops"] as? [[String: Any]]) ?? []
                for s in stops.indices { stops[s]["costs"] = shape }
                trips[t]["stops"] = stops
            }
            changed["trips"] = trips
            return try Self.serialized(changed)
        }
        let trips = baseline.trips.count, stops = baseline.trips.map(\.stops.count).reduce(0, +)
        let shapes: [Any] = ["text", 7, 2.5, true, [1, 2, 3]]
        for shape in shapes {
            let file = try ITERFileV2.decode(replacingCosts(with: shape))
            #expect(file.trips == baseline.trips && file.places == baseline.places, "costs = \(shape)")
            #expect(file.unreadableCosts.trips == trips && file.unreadableCosts.stops == stops, "costs = \(shape)")
        }
        // null is no `costs`, as an absent key is: nothing to count.
        let null = try ITERFileV2.decode(replacingCosts(with: NSNull()))
        #expect(null.trips == baseline.trips && null.unreadableCosts.trips == 0 && null.unreadableCosts.stops == 0)
        let objects: [[String: Any]] = [[:], ["unknownKey": ["deep": [1, 2]]]]
        for shape in objects {
            let file = try ITERFileV2.decode(replacingCosts(with: shape))
            #expect(file.trips == baseline.trips, "costs = \(shape)")
            #expect(file.unreadableCosts.trips == trips && file.unreadableCosts.stops == stops, "costs = \(shape)")
        }
        #expect(stops > trips && trips == 2, "not vacuous")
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

    /// A trip whose time-zone policy this build does not know: the whole file is refused and nothing is written. Read as Spot, it
    /// would silently change every time shown for that trip.
    @Test func aTimeZonePolicyThisBuildDoesNotKnowIsRefusedWholeAndWritesNothing() throws {
        var root = try Self.object(Self.data("library-with-full-costs.iter"))
        var trips = try #require(root["trips"] as? [[String: Any]])
        #expect(trips[0]["timeZonePolicy"] as? String == "spot", "the key the change replaces is there")
        trips[0]["timeZonePolicy"] = "home"
        root["trips"] = trips
        let data = try Self.serialized(root)
        #expect(throws: (any Error).self) { try ITERFile.read(data) }

        let temp = try Self.makeStore()
        defer { temp.remove() }
        let before = (Self.counts(temp.store), temp.store.revision, temp.store.saveCount)
        let storeFile = temp.directory.appending(path: "Iter.store")
        temp.store.flush()
        let bytesBefore = try TestSupport.sha256(storeFile)
        var imported = false
        do {
            let file = try ITERFile.read(data)
            imported = true
            temp.store.importMerging(file)
        } catch {}
        temp.store.flush()
        #expect(!imported)
        #expect(Self.counts(temp.store) == before.0)
        #expect(temp.store.revision == before.1 && temp.store.saveCount == before.2)
        #expect(try TestSupport.sha256(storeFile) == bytesBefore, "the store file is byte for byte as it was")
    }
}
