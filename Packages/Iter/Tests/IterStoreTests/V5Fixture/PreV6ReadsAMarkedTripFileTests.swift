import Foundation
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// What a build WITHOUT V6 does with a SHARED trip file: the form that leaves a stop's booking text out and says so with a
/// top-level `withheld` marker (`~/Developer/claude/iter-trip-costs/v6/TRIP-FILE-FORMS.md` section 3).
///
/// `Fixtures/documents/v6-shaped/shared-trip-with-withheld-marker.iter` is written by hand in that form: `kind` "trip", one
/// trip with five stops that each carry a `costs` object WITHOUT `stayURL`, `stayConfirmation` and `stayNotes`, and
/// `"withheld": ["stop.costs.stayURL", "stop.costs.stayConfirmation", "stop.costs.stayNotes"]`. A build before V6 knew neither
/// the marker nor `costs`: it read the file as if both were absent, and wrote neither back out. A V6 build reads both, so what these
/// tests pin is: the file reads without error, to the marker and every `costs` object as written, and without both to the plain
/// file; it imports (as a copy, and as a merge) like the plain file but for the costs it brings; a `withheld` of any shape never
/// fails the read; and what a V6 build exports from it carries its costs, and the marker in a shared file only.
///
/// This file is self-contained on purpose: its helpers are private, so a change to another test file cannot break it.
@MainActor
@Suite("Today's build reads a shared trip file that carries a withheld marker")
struct PreV6ReadsAMarkedTripFileTests {
    nonisolated static let documentPath = "documents/v6-shaped/shared-trip-with-withheld-marker.iter"
    nonisolated static let withheldNames = ["stop.costs.stayURL", "stop.costs.stayConfirmation", "stop.costs.stayNotes"]
    /// The three stop keys the shared form leaves out: the marker's names without their `stop.costs.` prefix.
    nonisolated static let bookingKeys: Set<String> = ["stayURL", "stayConfirmation", "stayNotes"]
    nonisolated static let otherStopKeys: Set<String> = [
        "role", "isSkipped", "stayNights", "stayTotalCents", "stayMapItemID", "fuelPriceMilli", "fuelPriceSetAt", "fuelPriceGrade",
    ]
    nonisolated static let tripKeys: Set<String> = [
        "vehicleID", "fuelBasis", "customMPG", "gasPriceMilli", "gasPriceSetAt", "gasPriceGrade", "electricityPriceMilli",
        "dayStartMinutes", "dayStartOverrides", "drivingLimitMinutes", "latestArrivalMinutes", "fuelGrade", "transferTimingDefault",
        "nightlyBudgetCents", "avoidTolls", "avoidHighways", "fuelReservePercent",
    ]

    // MARK: Helpers (private)

    private static func data() throws -> Data {
        try Data(contentsOf: TestSupport.fixturesRoot.appending(path: documentPath))
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private static func serialized(_ root: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    /// Every key of every object anywhere in a JSON value.
    private static func allKeys(_ value: Any) -> Set<String> {
        switch value {
        case let object as [String: Any]: Set(object.keys).union(object.values.flatMap { allKeys($0) })
        case let array as [Any]: Set(array.flatMap { allKeys($0) })
        default: []
        }
    }

    /// The same document without the marker and without the `costs` object of every trip and every stop.
    private static func plain(_ root: [String: Any]) throws -> [String: Any] {
        var out = root
        out["withheld"] = nil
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

    private static func withWithheld(_ value: Any, in root: [String: Any]) -> [String: Any] {
        var out = root
        out["withheld"] = value
        return out
    }

    /// The trips without the `costs` of each trip and each stop: what the same file without them decodes to.
    private static func costless(_ trips: [Trip]) -> [Trip] {
        trips.map { trip in
            var trip = trip
            trip.costs = nil
            trip.stops = trip.stops.map { stop in
                var stop = stop
                stop.costs = nil
                return stop
            }
            return trip
        }
    }

    /// Every trip's and stop's `costs` object, by id, as JSON.
    private static func costsByID(_ root: [String: Any]) throws -> [String: NSDictionary] {
        var out: [String: NSDictionary] = [:]
        for trip in try #require(root["trips"] as? [[String: Any]]) {
            out["trip " + (try #require(trip["id"] as? String))] = trip["costs"] as? NSDictionary
            for stop in (trip["stops"] as? [[String: Any]]) ?? [] {
                out["stop " + (try #require(stop["id"] as? String))] = stop["costs"] as? NSDictionary
            }
        }
        return out
    }

    /// The same file as `baseline` (the plain one) but for its marker and its `costs`.
    private static func sameApartFromMarkerAndCosts(_ file: ITERFileV2, _ baseline: ITERFileV2) -> Bool {
        costless(file.trips) == baseline.trips && file.places == baseline.places && file.folders == baseline.folders
            && file.tombstones == baseline.tombstones && file.kind == baseline.kind && file.exportedAt == baseline.exportedAt
    }

    private struct TempStore {
        var store: LibraryStore
        var directory: URL
        func remove() { try? FileManager.default.removeItem(at: directory) }
    }

    /// A file store at an explicit URL inside a fresh temporary folder (`V5Sandbox` refuses any other place), fixed clock.
    private static func makeStore() throws -> TempStore {
        let dir = try V5Sandbox.makeDirectory("markedtrip")
        let url = dir.appending(path: "Iter.store")
        try V5Sandbox.requireInsideTemp(url)
        let container = try IterStoreSchema.makeContainer(url: url)
        let clock = V5FixtureClock(start: V5FixtureData.clockStart)
        return TempStore(store: LibraryStore(container: container, clock: { clock.read() }), directory: dir)
    }

    /// What a trip is, without any id: the same trip imported as a copy twice has the same shape.
    private struct TripShape: Equatable {
        struct StopShape: Equatable {
            var dayIndex: Int, session: LightWindowKind, buffer: Int, note: String, driveNote: String, dwell: Int
            var fixedArrival: LocalTime?, kind: StopKind, placeName: String, latitude: Double, longitude: Double
        }

        var name: String, startDay: LocalDay, dayCount: Int, notes: String, transferTimings: [Int: TransferTiming]
        var timeZonePolicy: TimeZonePolicy, stops: [StopShape]

        init(_ trip: Trip) {
            name = trip.name; startDay = trip.startDay; dayCount = trip.dayCount; notes = trip.notes
            transferTimings = trip.transferTimings; timeZonePolicy = trip.timeZonePolicy
            stops = trip.stops.map {
                StopShape(dayIndex: $0.dayIndex, session: $0.session, buffer: $0.setUpBufferMinutes, note: $0.note,
                          driveNote: $0.driveNote, dwell: $0.dwellMinutes, fixedArrival: $0.fixedArrival, kind: $0.kind,
                          placeName: $0.place.name, latitude: $0.place.coordinate.latitude, longitude: $0.place.coordinate.longitude)
            }
        }
    }

    private static func shapes(_ store: LibraryStore) -> [TripShape] {
        store.librarySnapshot().trips.map(TripShape.init).sorted { $0.name < $1.name }
    }

    private static func byID<T>(_ items: [T], _ id: (T) -> UUID) -> [T] { items.sorted { id($0).uuidString < id($1).uuidString } }

    // MARK: The document is what the draft says a shared trip file is

    @Test func theDocumentIsASharedTripFileAndHoldsNoBookingText() throws {
        let raw = try Self.data()
        let root = try Self.object(raw)
        #expect(root["formatVersion"] as? Int == 2)
        #expect(root["kind"] as? String == "trip")
        #expect(root["withheld"] as? [String] == Self.withheldNames, "the marker is a top-level list of the three names")
        let trips = try #require(root["trips"] as? [[String: Any]])
        #expect(trips.count == 1)
        let trip = try #require(trips.first)
        #expect(Set(try #require(trip["costs"] as? [String: Any]).keys) == Self.tripKeys, "the trip's costs object is complete")
        let stops = try #require(trip["stops"] as? [[String: Any]])
        #expect(stops.count >= 2)
        var keysUsed: Set<String> = []
        for stop in stops {
            let costs = try #require(stop["costs"] as? [String: Any], "every stop has a costs object")
            #expect(costs["isSkipped"] is Bool, "isSkipped is always written")
            #expect(Set(costs.keys).isDisjoint(with: Self.bookingKeys), "the shared form leaves the three booking keys out: \(Set(costs.keys).intersection(Self.bookingKeys))")
            #expect(Set(costs.keys).isSubset(of: Self.otherStopKeys))
            keysUsed.formUnion(costs.keys)
        }
        #expect(keysUsed == Self.otherStopKeys, "every other stop key is set on some stop: \(Self.otherStopKeys.subtracting(keysUsed).sorted())")
        // Nothing of a booking is anywhere else in the file: the three names occur only inside the marker.
        let text = String(decoding: raw, as: UTF8.self)
        for key in Self.bookingKeys { #expect(text.components(separatedBy: key).count == 2, "\(key) occurs once, inside the marker") }
        #expect(!text.contains("FIXTURE-CONF") && !text.contains("example.invalid"))
    }

    // MARK: Today's decoder reads it

    @Test func todaysDecoderReadsTheMarkedDocumentWithoutError() throws {
        let raw = try Self.data()
        let file = try ITERFileV2.decode(raw)
        #expect(file.formatVersion == 2 && file.kind == .trip)
        guard case .v2(let viaDispatch) = try ITERFile.read(raw) else { Issue.record("the version dispatch did not give a v2 file"); return }
        #expect(viaDispatch == file)
        let jsonTrip = try #require((try Self.object(raw)["trips"] as? [[String: Any]])?.first)
        let trip = try #require(file.trips.first)
        #expect(file.trips.count == 1)
        #expect(trip.stops.count == (jsonTrip["stops"] as? [Any])?.count)
        #expect(trip.stops.count >= 2)
        #expect(trip.name == jsonTrip["name"] as? String)
        #expect(file.places.count == 4)
    }

    @Test func itDecodesToWhatItIsWithTheMarkerAndEveryCostsObject() throws {
        let root = try Self.object(Self.data())
        let plain = try Self.plain(root)
        #expect(Self.allKeys(root).isSuperset(of: ["withheld", "costs"]), "the original has both, so the comparison is not vacuous")
        #expect(Self.allKeys(plain).isDisjoint(with: ["withheld", "costs"]))
        let with = try ITERFileV2.decode(Self.serialized(root))
        let without = try ITERFileV2.decode(Self.serialized(plain))
        #expect(with.withheld == Self.withheldNames && without.withheld == nil, "the marker as written")
        #expect(with.unreadableCosts.trips == 0 && with.unreadableCosts.stops == 0, "every costs object is one this build reads")
        // Every costs object, key for key and value for value, as the document has it.
        let costs = try Self.costsByID(root)
        #expect(costs.count == 1 + with.trips.flatMap(\.stops).count, "the trip's and every stop's")
        #expect(try Self.costsByID(Self.object(with.encoded())) == costs)
        // Without the marker and the costs, it is the plain file. Field by field, so a failure names the field.
        #expect(with.formatVersion == without.formatVersion)
        #expect(with.kind == without.kind)
        #expect(with.exportedAt == without.exportedAt)
        #expect(with.trips.map(\.id) == without.trips.map(\.id))
        #expect(with.trips.map(\.name) == without.trips.map(\.name))
        #expect(with.trips.map(\.startDay) == without.trips.map(\.startDay))
        #expect(with.trips.map(\.dayCount) == without.trips.map(\.dayCount))
        #expect(with.trips.map(\.notes) == without.trips.map(\.notes))
        #expect(with.trips.map(\.transferTimings) == without.trips.map(\.transferTimings))
        #expect(Self.costless(with.trips).map(\.stops) == without.trips.map(\.stops), "every stop, every field, place included")
        #expect(Self.costless(with.trips) == without.trips)
        #expect(with.places == without.places)
        #expect(with.folders == without.folders)
        #expect(with.tombstones == without.tombstones)
        // The comparison can fail: one changed field in the plain document is seen.
        var changed = plain
        var trips = try #require(plain["trips"] as? [[String: Any]])
        trips[0]["notes"] = "changed"
        changed["trips"] = trips
        #expect(try ITERFileV2.decode(Self.serialized(changed)) != without)
    }

    // MARK: It imports like the plain file

    @Test func importedAsACopyItEndsLikeThePlainImport() throws {
        let raw = try Self.data()
        let withFile = try ITERFileV2.decode(raw)
        let plainFile = try ITERFileV2.decode(Self.serialized(Self.plain(Self.object(raw))))

        let with = try Self.makeStore(), without = try Self.makeStore()
        defer { with.remove(); without.remove() }
        let a = with.store.importAsCopy(.v2(withFile))
        let b = without.store.importAsCopy(.v2(plainFile))
        with.store.flush(); without.store.flush()
        #expect(with.store.lastSaveError == nil && without.store.lastSaveError == nil)
        #expect(a.count == 1 && b.count == 1)
        #expect(a.first?.stops?.count == withFile.trips.first?.stops.count)
        #expect(Set(a.map(\.id)).isDisjoint(with: Set(withFile.trips.map(\.id))), "a copy has new ids")
        // New ids are random, so compare what the trips ARE.
        let shapesWith = Self.shapes(with.store), shapesWithout = Self.shapes(without.store)
        #expect(shapesWith.count == 1)
        #expect(shapesWith == shapesWithout)
        #expect(shapesWith.first?.stops.count == withFile.trips.first?.stops.count)
        #expect(with.store.allPlaces().count == without.store.allPlaces().count)
        // The comparison can fail: a plain file with one note changed does not give the same shape.
        var changed = try Self.plain(Self.object(raw))
        var trips = try #require(changed["trips"] as? [[String: Any]])
        trips[0]["notes"] = "changed"
        changed["trips"] = trips
        let other = try Self.makeStore()
        defer { other.remove() }
        other.store.importAsCopy(.v2(try ITERFileV2.decode(Self.serialized(changed))))
        other.store.flush()
        #expect(Self.shapes(other.store) != shapesWithout)
    }

    @Test func mergedIntoAStoreItEndsLikeThePlainMergeWithItsCostsAndKeepsEveryId() throws {
        let raw = try Self.data()
        let withFile = try ITERFileV2.decode(raw)
        let plainFile = try ITERFileV2.decode(Self.serialized(Self.plain(Self.object(raw))))

        let with = try Self.makeStore(), without = try Self.makeStore()
        defer { with.remove(); without.remove() }
        let plan = with.store.importMerging(withFile)
        let plainPlan = without.store.importMerging(plainFile)
        with.store.flush(); without.store.flush()
        #expect(with.store.lastSaveError == nil && without.store.lastSaveError == nil)
        #expect(plan.trips.inserts.count == 1 && plainPlan.trips.inserts.count == 1)
        #expect(Set(with.store.trips.values().map(\.id)) == Set(withFile.trips.map(\.id)), "a merge keeps the file's ids")
        let snapshotWith = with.store.librarySnapshot(), snapshotWithout = without.store.librarySnapshot()
        // Compared by id, never by bytes: the store hands records back in no promised order. The costs apart, it is the plain merge.
        #expect(Self.byID(Self.costless(snapshotWith.trips), \.id) == Self.byID(Self.costless(snapshotWithout.trips), \.id))
        #expect(Self.byID(snapshotWith.places, \.id) == Self.byID(snapshotWithout.places, \.id))
        #expect(Self.byID(snapshotWith.folders, \.id) == Self.byID(snapshotWithout.folders, \.id))
        #expect(Self.byID(snapshotWith.tombstones, \.id) == Self.byID(snapshotWithout.tombstones, \.id))
        #expect(snapshotWith.trips.first?.stops.map(\.id) == withFile.trips.first?.stops.map(\.id), "stop ids and order as in the file")
        // And the costs are the file's, the trip's and each stop's.
        #expect(snapshotWith.trips.first?.costs == withFile.trips.first?.costs)
        #expect(snapshotWith.trips.first?.stops.map(\.costs) == withFile.trips.first?.stops.map(\.costs))
        // The comparison can fail: merge a plain file with a changed note and the trips differ.
        var changed = try Self.plain(Self.object(raw))
        var trips = try #require(changed["trips"] as? [[String: Any]])
        trips[0]["notes"] = "changed"
        changed["trips"] = trips
        let other = try Self.makeStore()
        defer { other.remove() }
        other.store.importMerging(try ITERFileV2.decode(Self.serialized(changed)))
        other.store.flush()
        #expect(Self.byID(other.store.librarySnapshot().trips, \.id) != Self.byID(snapshotWithout.trips, \.id))
    }

    // MARK: A withheld marker of any shape never fails the read

    @Test func aWithheldValueOfAnyJSONTypeNeverFailsTheReadAndChangesOnlyTheMarker() throws {
        let root = try Self.object(Self.data())
        let baseline = try ITERFileV2.decode(Self.serialized(Self.plain(root)))
        let innerCosts: [String: Any] = ["stayURL": true, "unknownKey": [1, 2, 3]]
        let nested: [String: Any] = ["stop": ["costs": innerCosts]]
        let mixed: [Any] = ["stop.costs.stayURL", 3, NSNull(), ["x": 1], [1, 2]]
        let unknownNames = ["stop.costs.noSuchField", "trip.costs.alsoUnknown", "", "stop.costs."]
        let twice = Self.withheldNames + Self.withheldNames + ["stop.costs.stayVoucher"]
        // What the marker reads as: a list of names as written; null as no marker; anything else as the three booking names, so
        // a marker this build cannot read never lets an absent booking field replace one this device holds.
        let shapes: [(String, Any, [String]?)] = [
            ("a string", "stop.costs.stayURL", Self.withheldNames),
            ("a number", 7, Self.withheldNames), ("a fraction", 2.5, Self.withheldNames), ("true", true, Self.withheldNames),
            ("null", NSNull(), nil),
            ("an empty list", [Any](), []),
            ("an object", nested, Self.withheldNames), ("an empty object", [String: Any](), Self.withheldNames),
            ("a list holding a non-string", mixed, Self.withheldNames),
            ("a list of numbers", [1, 2, 3], Self.withheldNames),
            ("a name no build knows", unknownNames, unknownNames),
            ("the right names twice and an unknown one", twice, twice),
            ("a list inside a list", [Self.withheldNames], Self.withheldNames),
        ]
        for (label, value, marker) in shapes {
            let file = try ITERFileV2.decode(Self.serialized(Self.withWithheld(value, in: Self.plain(root))))
            #expect(file.withheld == marker, "withheld = \(label)")
            #expect(Self.sameApartFromMarkerAndCosts(file, baseline), "withheld = \(label)")
            // And with the costs objects still in the file.
            let full = try ITERFileV2.decode(Self.serialized(Self.withWithheld(value, in: root)))
            #expect(full.withheld == marker && Self.sameApartFromMarkerAndCosts(full, baseline), "withheld = \(label), costs kept")
            let read = try ITERFile.read(Self.serialized(Self.withWithheld(value, in: root)))
            guard case .v2(let viaDispatch) = read else { Issue.record("withheld = \(label): not a v2 file"); continue }
            #expect(viaDispatch == full, "withheld = \(label), through ITERFile.read")
        }
        // The harness can see a failure: a file that is broken elsewhere does throw, so "does not throw" above means something.
        var broken = root
        broken["trips"] = "not a list"
        #expect(throws: ITERFileError.self) { try ITERFileV2.decode(Self.serialized(broken)) }
    }

    @Test func aMarkerIsReadOnlyFromTheDocumentsOwnKeyAndAMisplacedOneIsIgnored() throws {
        // `withheld` inside a trip, inside a stop, inside costs: a V6 build reads only the document's own key.
        let root = try Self.object(Self.data())
        let baseline = try ITERFileV2.decode(Self.serialized(Self.plain(root)))
        var moved = try Self.plain(root)
        moved["withheld"] = Self.withheldNames
        var trips = try #require(moved["trips"] as? [[String: Any]])
        trips[0]["withheld"] = Self.withheldNames
        var stops = try #require(trips[0]["stops"] as? [[String: Any]])
        for s in stops.indices { stops[s]["withheld"] = Self.withheldNames; stops[s]["costs"] = ["withheld": Self.withheldNames] }
        trips[0]["stops"] = stops
        moved["trips"] = trips
        let file = try ITERFileV2.decode(Self.serialized(moved))
        #expect(file.withheld == Self.withheldNames, "the document's own marker is read")
        #expect(Self.sameApartFromMarkerAndCosts(file, baseline), "a marker in a trip or a stop changes nothing")
        // A stop's `costs` holding only a marker is not a costs object this build reads: none, and counted.
        #expect(file.trips.first?.stops.allSatisfy { $0.costs == nil } == true)
        #expect(file.unreadableCosts.stops == stops.count && file.unreadableCosts.trips == 0)
    }

    // MARK: What a V6 build writes back out

    /// A V6 build keeps the costs it read and writes them back, every object as the document has it; the booking text was never in
    /// the file, so no form carries it; and the `withheld` marker is written in a shared trip file only. A build before V6 wrote
    /// neither the marker nor any `costs`.
    @Test func whatAV6BuildExportsFromItCarriesItsCostsAndTheMarkerOnlyInASharedFile() throws {
        let raw = try Self.data()
        let documentCosts = try Self.costsByID(Self.object(raw))
        let file = try ITERFileV2.decode(raw)
        #expect(documentCosts.count == 1 + (file.trips.first?.stops.count ?? 0), "the trip's and every stop's, so the comparison means something")
        let temp = try Self.makeStore()
        defer { temp.remove() }
        temp.store.importMerging(file)
        temp.store.flush()
        let tripID = try #require(file.trips.first?.id)
        let exports: [(String, Data, Bool)] = [
            ("one trip, shared", try #require(temp.store.exportV2(tripID: tripID, form: .shared)).encoded(), true),
            ("one trip, complete", try #require(temp.store.exportV2(tripID: tripID, form: .complete)).encoded(), false),
            ("the library", try temp.store.exportLibrary().encoded(), false),
        ]
        for (label, bytes, shared) in exports {
            let root = try Self.object(bytes)
            #expect(root["withheld"] as? [String] == (shared ? Self.withheldNames : nil), "\(label): the marker")
            #expect(try Self.costsByID(root) == documentCosts, "\(label): every costs object as the document has it")
            #expect(Self.allKeys(root).isDisjoint(with: Self.bookingKeys), "\(label): no booking text")
        }
        // Imported as a copy and exported shared: the marker, and the same costs objects under the copy's new ids.
        let copy = try Self.makeStore()
        defer { copy.remove() }
        let copied = copy.store.importAsCopy(.v2(file))
        copy.store.flush()
        let copiedID = try #require(copied.first?.id)
        let copyRoot = try Self.object(try #require(copy.store.exportV2(tripID: copiedID, form: .shared)).encoded())
        #expect(copyRoot["withheld"] as? [String] == Self.withheldNames)
        #expect(try Set(Self.costsByID(copyRoot).values) == Set(documentCosts.values))
    }
}
