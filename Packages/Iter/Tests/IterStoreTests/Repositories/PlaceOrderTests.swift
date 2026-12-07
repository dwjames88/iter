import Foundation
import IterModel
import SwiftData
import Testing
@testable import IterStore

/// `savedPlaces()` and `pinned()` break a tie in their timestamp by name, then id, so no caller sees an order that depends on the
/// random ids records are given. A fixed clock (the sample, a bulk import) stamps every record with the same instant.
@MainActor
@Suite("PlaceRepository: a stable order") struct PlaceOrderTests {
    nonisolated static let fixed = Date(timeIntervalSince1970: 1_796_692_800)   // 2026-12-07T18:20:00-07:00
    static let names = ["Zulu Overlook", "alpha ridge", "Place 10", "Place 2", "Mike's Arch", "Bravo Falls"]
    /// Finder order: case-insensitive, and numbers by value.
    static let byName = ["alpha ridge", "Bravo Falls", "Mike's Arch", "Place 2", "Place 10", "Zulu Overlook"]

    private func library(clock: @escaping @Sendable () -> Date = { PlaceOrderTests.fixed }) throws -> LibraryStore {
        LibraryStore(container: try IterStoreSchema.makeInMemoryContainer(), clock: clock)
    }

    private func make(_ store: LibraryStore, names: [String]) {
        for (i, name) in names.enumerated() {
            store.places.createUserSpot(name: name, coordinate: Coordinate(latitude: 38 + Double(i) / 100, longitude: -109), timeZoneIdentifier: "America/Denver", category: .landscape)
        }
    }

    @Test func equalTimestampsGoByNameNotByRandomIDs() throws {
        var orders: Set<[String]> = []
        for _ in 0..<12 {
            let store = try library()
            make(store, names: Self.names)
            orders.insert(store.places.savedPlaces().map(\.name))
        }
        #expect(orders == [Self.byName], "twelve libraries with twelve sets of random ids, one order")
    }

    @Test func theOrderDoesNotDependOnTheOrderThePlacesWereMade() throws {
        let a = try library(), b = try library()
        make(a, names: Self.names)
        make(b, names: Self.names.reversed())
        #expect(a.places.savedPlaces().map(\.name) == b.places.savedPlaces().map(\.name))
    }

    @Test func aLaterChangeStillGoesFirstAndTheRestKeepTheirNameOrder() throws {
        let clock = TickingClock(start: Self.fixed)
        let store = try library(clock: { clock.read() })
        make(store, names: Self.names)
        // The ticking clock stamps each creation a second later than the last: newest first, as always.
        #expect(store.places.savedPlaces().map(\.name) == Self.names.reversed())
        // With a tie again (one instant for the whole list), name decides; an edit then breaks the tie for that place.
        let tied = try library()
        make(tied, names: Self.names)
        let target = try #require(tied.places.savedPlaces().first { $0.name == "Zulu Overlook" })
        #expect(tied.places.savedPlaces().last?.name == "Zulu Overlook")
        target.updatedAt = Self.fixed.addingTimeInterval(60)
        #expect(tied.places.savedPlaces().map(\.name) == ["Zulu Overlook"] + Self.byName.dropLast())
    }

    @Test func pinnedPlacesPinnedAtTheSameInstantGoByNameToo() throws {
        var orders: Set<[String]> = []
        for _ in 0..<12 {
            let store = try library()
            make(store, names: Self.names)
            for record in store.places.savedPlaces() { store.places.setPinned(record, true) }
            orders.insert(store.places.pinned().map(\.name))
        }
        #expect(orders == [Self.byName])
    }

    @Test func pinnedStillGoesInTheOrderPlacesWerePinned() throws {
        let clock = TickingClock(start: Self.fixed)
        let store = try library(clock: { clock.read() })
        make(store, names: ["B", "A", "C"])
        let byName = Dictionary(uniqueKeysWithValues: store.places.savedPlaces().map { ($0.name, $0) })
        for name in ["C", "A", "B"] { store.places.setPinned(byName[name]!, true) }
        #expect(store.places.pinned().map(\.name) == ["C", "A", "B"], "earliest pinned first, as before")
    }
}
