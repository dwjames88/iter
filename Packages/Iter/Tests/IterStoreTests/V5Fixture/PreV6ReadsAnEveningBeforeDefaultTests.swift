import Foundation
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// What a build WITHOUT V6 does with a trip whose V6 default transfer timing is Evening Before.
///
/// `Fixtures/documents/v6-shaped/trip-with-evening-before-default.iter` is one trip of five days. Its `costs` object carries
/// `"transferTimingDefault": "eveningBefore"` (V6-FIELDS.md: the key `transferTimingDefault`, a string, `morning` or
/// `eveningBefore`). Its per-day `transferTimings` are written AGAINST MORNING, exactly as today's build writes them: a day
/// that is Evening Before is listed, a Morning day is not. The transfer into day index 2 is Morning, so the list is
/// `{"1", "3", "4"}`; day index 0 is the first day and has no transfer.
///
/// The keys are day indexes written as strings, as V6-FIELDS.md "Transfer timings in a file" says: "1" is the second day,
/// day 0 is never listed, and a V6 writer lists every arriving day that is not Morning Of whatever the default. So the key "2"
/// is `trip.transferTiming(intoDay: 2)`, the transfer into the third calendar day, and it is the one Morning day here.
///
/// A build without V6 read the per-day list and ignored `costs`, and so the default. A V6 build reads both: the per-day timings are
/// still what the scheduler reads (`Scheduler.swift:174`, `LiveSchedule.swift:248`, `BuildRowFactory.swift:70` all call
/// `Trip.transferTiming(intoDay:)`), so the trip behaves as it did on the day it was written, and the default is kept with it.
@MainActor
@Suite("Today's build reads a trip whose V6 default is Evening Before")
struct PreV6ReadsAnEveningBeforeDefaultTests {
    nonisolated static let documentPath = "documents/v6-shaped/trip-with-evening-before-default.iter"
    /// Arriving-day indexes that are Evening Before, i.e. the days that are listed.
    nonisolated static let listedDays = [1, 3, 4]
    nonisolated static let morningDay = 2

    // MARK: Helpers (private; this file does not depend on any other test file)

    private static func data() throws -> Data {
        try Data(contentsOf: TestSupport.fixturesRoot.appending(path: documentPath))
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private static func serialized(_ root: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    private static func allKeys(_ value: Any) -> Set<String> {
        switch value {
        case let object as [String: Any]: Set(object.keys).union(object.values.flatMap { allKeys($0) })
        case let array as [Any]: Set(array.flatMap { allKeys($0) })
        default: []
        }
    }

    private static func withoutCosts(_ root: [String: Any]) throws -> [String: Any] {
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

    private struct TempStore {
        var store: LibraryStore
        var directory: URL
        func remove() { try? FileManager.default.removeItem(at: directory) }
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

    private static func makeStore() throws -> TempStore {
        let dir = try V5Sandbox.makeDirectory("eveningbefore")
        let url = dir.appending(path: "Iter.store")
        try V5Sandbox.requireInsideTemp(url)
        let container = try IterStoreSchema.makeContainer(url: url)
        let clock = V5FixtureClock(start: V5FixtureData.clockStart)
        return TempStore(store: LibraryStore(container: container, clock: { clock.read() }), directory: dir)
    }

    /// The timing into each day index 0...6 (two past the trip's last day), through the accessor the app uses.
    private static func timings(_ read: (Int) -> TransferTiming) -> [TransferTiming] { (0...6).map(read) }

    nonisolated static let expectedTimings: [TransferTiming] = [
        .morning, .eveningBefore, .morning, .eveningBefore, .eveningBefore, .morning, .morning,
    ]

    // MARK: The document

    @Test func theDocumentCarriesTheDefaultInCostsAndTheListedDaysAgainstMorning() throws {
        let root = try Self.object(Self.data())
        #expect(root["formatVersion"] as? Int == 2 && root["kind"] as? String == "trip")
        let trip = try #require((root["trips"] as? [[String: Any]])?.first)
        #expect((trip["dayCount"] as? Int ?? 0) >= 4)
        let costs = try #require(trip["costs"] as? [String: Any])
        #expect(costs["transferTimingDefault"] as? String == "eveningBefore", "the V6 default is Evening Before")
        // Against Morning: the Morning day is NOT listed, the others are, and nothing is written as "morning".
        let listed = try #require(trip["transferTimings"] as? [String: String])
        #expect(Set(listed.keys) == Set(Self.listedDays.map(String.init)))
        #expect(listed[String(Self.morningDay)] == nil, "the Morning day is not listed")
        #expect(listed.values.allSatisfy { $0 == "eveningBefore" })
        let stops = try #require(trip["stops"] as? [[String: Any]])
        #expect(stops.count >= 4)
        #expect(stops.allSatisfy { ($0["costs"] as? [String: Any])?["isSkipped"] is Bool })
    }

    // MARK: Today's decoder reads it

    @Test func todaysDecoderReadsItWithoutError() throws {
        let raw = try Self.data()
        let file = try ITERFileV2.decode(raw)
        #expect(file.formatVersion == 2 && file.kind == .trip)
        guard case .v2(let viaDispatch) = try ITERFile.read(raw) else { Issue.record("the version dispatch did not give a v2 file"); return }
        #expect(viaDispatch == file)
        let trip = try #require(file.trips.first)
        #expect(file.trips.count == 1 && trip.dayCount == 5 && trip.stops.count == 5)
    }

    @Test func theTripHasEveningBeforeOnTheListedDaysAndMorningOnDay2() throws {
        let trip = try #require(try ITERFileV2.decode(Self.data()).trips.first)
        // `Trip.transferTiming(intoDay:)`: the accessor the scheduler, the live schedule and Build's rows all call.
        let read = Self.timings { trip.transferTiming(intoDay: $0) }
        #expect(read == Self.expectedTimings, "into days 0 to 6: \(read)")
        for day in Self.listedDays { #expect(trip.transferTiming(intoDay: day) == .eveningBefore, "day \(day)") }
        #expect(trip.transferTiming(intoDay: Self.morningDay) == .morning, "day 2 is Morning")
        #expect(trip.transferTiming(intoDay: 0) == .morning, "the first day has no transfer")
        #expect(trip.transferTimings == [1: .eveningBefore, 3: .eveningBefore, 4: .eveningBefore])
        // Today's reader holds nothing of the default: the stored per-day list is the whole story.
        #expect(trip.transferTimings[Self.morningDay] == nil)
    }

    @Test func itDecodesToWhatItIsWithItsCostsAndWithoutThemToTheCostlessFile() throws {
        let root = try Self.object(Self.data())
        let stripped = try Self.withoutCosts(root)
        #expect(Self.allKeys(root).contains("costs") && Self.allKeys(root).contains("transferTimingDefault"))
        #expect(!Self.allKeys(stripped).contains("costs"))
        let with = try ITERFileV2.decode(Self.serialized(root))
        let without = try ITERFileV2.decode(Self.serialized(stripped))
        #expect(with.trips.first?.costs?.transferTimingDefaultRaw == "eveningBefore", "a V6 build reads the default")
        #expect(with.unreadableCosts.trips == 0 && with.unreadableCosts.stops == 0, "every costs object is one this build reads")
        #expect(Self.costless(with.trips) == without.trips)
        #expect(with.trips.map(\.transferTimings) == without.trips.map(\.transferTimings))
        #expect(with.places == without.places)
        // The comparison can fail: take Morning day 2 off the stripped copy's neighbour and the two differ.
        var changed = stripped
        var trips = try #require(stripped["trips"] as? [[String: Any]])
        trips[0]["transferTimings"] = ["1": "eveningBefore", "2": "eveningBefore", "3": "eveningBefore", "4": "eveningBefore"]
        changed["trips"] = trips
        let other = try ITERFileV2.decode(Self.serialized(changed))
        #expect(other != without)
        #expect(other.trips.first?.transferTiming(intoDay: Self.morningDay) == .eveningBefore)
    }

    // MARK: The store keeps the per-day list and the default

    @Test func mergedIntoAStoreTheDaysAreTheSameThroughTheRecordsOwnAccessorAndTheDefaultIsKept() throws {
        let raw = try Self.data()
        let file = try ITERFileV2.decode(raw)
        let temp = try Self.makeStore()
        defer { temp.remove() }
        temp.store.importMerging(file)
        temp.store.flush()
        #expect(temp.store.lastSaveError == nil)
        let tripID = try #require(file.trips.first?.id)
        let record = try #require(temp.store.tripRecord(id: tripID))
        // The record keeps each day's own choice against the trip's default: the one day that differs from Evening Before is day 2,
        // Morning; its accessor gives the same answers as the file's list.
        #expect(record.transferTimingsRaw == "2:morning")
        #expect(Self.timings { record.transferTiming(intoDay: $0) } == Self.expectedTimings)
        #expect(record.transferTimingDefaultRaw == "eveningBefore", "the default is kept")
        let value = try #require(temp.store.trips.value(id: tripID))
        #expect(Self.timings { value.transferTiming(intoDay: $0) } == Self.expectedTimings)

        // What a V6 build writes back: the same per-day list, and the default in the trip's costs.
        let exported = try #require(temp.store.exportV2(tripID: tripID, form: .complete)).encoded()
        let root = try Self.object(exported)
        let trip = try #require((root["trips"] as? [[String: Any]])?.first)
        #expect(trip["transferTimings"] as? [String: String] == ["1": "eveningBefore", "3": "eveningBefore", "4": "eveningBefore"])
        #expect((trip["costs"] as? [String: Any])?["transferTimingDefault"] as? String == "eveningBefore", "the default is written back")
        let again = try #require(try ITERFileV2.decode(exported).trips.first)
        #expect(Self.timings { again.transferTiming(intoDay: $0) } == Self.expectedTimings)
    }
}
