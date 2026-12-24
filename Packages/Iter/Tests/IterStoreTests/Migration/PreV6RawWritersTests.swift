import Foundation
import Testing
import IterModel
@testable import IterStore

/// The merge and date writers of the raw columns that came before V6 follow the kept rule: a write that does not change the value
/// leaves the stored string as it is, and one that changes it writes his value. A place's tags and a stop's fixed arrival through a
/// merge; a trip's start day through a merge and through a change of its dates.
@MainActor
@Suite struct PreV6RawWritersTests {
    /// A start day no build writes; this build reads it as its fallback, 1970-01-01.
    static let unreadableStartDay = "2027-W23"

    /// Merges a newer copy of the fixture's trip and its place, each renamed so the merge writes them, as read from this store, with
    /// `change` applied to the values first.
    func mergeNewer(_ f: PreV6RawColumnsTests.Fixture, at seconds: Double,
                    change: (inout Trip, inout Place) -> Void = { _, _ in }) throws {
        let later = Date(timeIntervalSince1970: seconds)
        var tripValue = try #require(f.library.trips.value(id: f.trip.id))
        var placeValue = f.place.value()
        tripValue.name += " (newer)"
        tripValue.updatedAt = later
        placeValue.name += " (newer)"
        placeValue.updatedAt = later
        change(&tripValue, &placeValue)
        tripValue.stops[0].place = placeValue
        f.library.importMerging(ITERFileV2.library(trips: [tripValue], places: [placeValue], folders: [], tombstones: [],
                                                   exportedAt: later))
        #expect(f.trip.name == "Glacier (newer)" && f.place.name == "Libby (newer)", "the merge wrote the trip and the place")
    }

    @Test func aMergeThatLeavesAPlacesTagsAsTheyReadKeepsTheStoredSpelling() throws {
        let f = try PreV6RawColumnsTests.Fixture()
        f.place.tagsRaw = "dawn,,lake"
        try mergeNewer(f, at: 1_900_000_000)
        #expect(f.place.tagsRaw == "dawn,,lake")
    }

    @Test func aMergeThatChangesAPlacesTagsWritesThem() throws {
        let f = try PreV6RawColumnsTests.Fixture()
        f.place.tagsRaw = "dawn,,lake"
        try mergeNewer(f, at: 1_900_000_000) { _, place in place.tags = ["dusk"] }
        #expect(f.place.tagsRaw == "dusk")
    }

    @Test func aMergeThatLeavesAStopsArrivalAsItReadsKeepsAnArrivalThisBuildCannotRead() throws {
        let f = try PreV6RawColumnsTests.Fixture()
        f.stop.fixedArrivalISO = "21h00"
        try mergeNewer(f, at: 1_900_000_000)
        #expect(f.stop.fixedArrivalISO == "21h00")
    }

    @Test func aMergeThatChangesAStopsArrivalWritesIt() throws {
        let f = try PreV6RawColumnsTests.Fixture()
        f.stop.fixedArrivalISO = "21h00"
        try mergeNewer(f, at: 1_900_000_000) { trip, _ in trip.stops[0].fixedArrival = LocalTime(hour: 7, minute: 30) }
        #expect(f.stop.fixedArrivalISO == "07:30")
    }

    /// A change of the day count alone sets the start day the trip reads, the fallback; it must not write 1970-01-01 over a start
    /// day this build cannot read.
    @Test func changingOnlyTheDayCountKeepsAStartDayThisBuildCannotRead() throws {
        let f = try PreV6RawColumnsTests.Fixture()
        f.trip.startDayISO = Self.unreadableStartDay
        f.library.trips.setDates(f.trip, startDay: f.trip.startDay, dayCount: 3)
        #expect(f.trip.dayCount == 3, "the dates were written")
        #expect(f.trip.startDayISO == Self.unreadableStartDay)
    }

    @Test func aNewStartDayIsWrittenOverOneThisBuildCannotRead() throws {
        let f = try PreV6RawColumnsTests.Fixture()
        f.trip.startDayISO = Self.unreadableStartDay
        f.library.trips.setDates(f.trip, startDay: LocalDay(year: 2027, month: 7, day: 1), dayCount: 2)
        #expect(f.trip.startDayISO == "2027-07-01")
    }

    @Test func aMergeThatLeavesTheStartDayAsItReadsKeepsAStartDayThisBuildCannotRead() throws {
        let f = try PreV6RawColumnsTests.Fixture()
        f.trip.startDayISO = Self.unreadableStartDay
        try mergeNewer(f, at: 1_900_000_000)
        #expect(f.trip.startDayISO == Self.unreadableStartDay)
    }

    @Test func aMergeThatChangesTheStartDayWritesIt() throws {
        let f = try PreV6RawColumnsTests.Fixture()
        f.trip.startDayISO = Self.unreadableStartDay
        try mergeNewer(f, at: 1_900_000_000) { trip, _ in trip.startDay = LocalDay(year: 2027, month: 8, day: 1) }
        #expect(f.trip.startDayISO == "2027-08-01")
    }
}
