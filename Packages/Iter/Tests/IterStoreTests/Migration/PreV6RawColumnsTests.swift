import Foundation
import Testing
import IterModel
@testable import IterStore

/// The store's raw columns that came before V6: a value this build does not know reads as the column's fallback, and a merge write
/// that does not change the value writes the stored string back unchanged, a list kept whole; a merge that changes it writes his
/// value. A test per column; the trip's time-zone policy is `V6FieldsTests.anUnknownTimeZonePolicyIsKeptByAMergeThatDidNotChangeIt`.
@MainActor
@Suite struct PreV6RawColumnsTests {
    enum Column: String, CaseIterable, Sendable {
        case stopSession, stopKind, folderKind, placeCategory, placeOrigin, placeVerification, placeBestLight, placeSources

        /// A value no build knows. A list holds one entry this build knows, one it does not, or a spelling it would not write.
        var unknown: String {
            switch self {
            case .stopSession: "midday"
            case .stopKind: "ferry"
            case .folderKind: "albums"
            case .placeCategory: "cave"
            case .placeOrigin: "satellite"
            case .placeVerification: "notarised"
            case .placeBestLight: "sunset,aurora"
            case .placeSources: "osm,,wikipedia"
            }
        }

        /// What a merge that changes the value writes.
        var changed: String {
            switch self {
            case .stopSession: "night"
            case .stopKind: "waypoint"
            case .folderKind: "locations"
            case .placeCategory: "street"
            case .placeOrigin: "scout"
            case .placeVerification: "confirmed"
            case .placeBestLight: "night"
            case .placeSources: "osm"
            }
        }
    }

    /// A trip with one stop at a place of his, and a folder.
    @MainActor
    struct Fixture {
        let library: LibraryStore
        let trip: TripRecord
        let stop: StopRecord
        let place: PlaceRecord
        let folder: FolderRecord

        init() throws {
            var seconds = 1_812_000_000.0
            library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer(), clock: {
                seconds += 1
                return Date(timeIntervalSince1970: seconds)
            })
            folder = library.folders.create(name: "Summer", kind: .trips)
            trip = library.trips.create(name: "Glacier", startDay: LocalDay(year: 2027, month: 6, day: 10), dayCount: 2)
            stop = library.trips.addStop(Place(name: "Libby", coordinate: Coordinate(latitude: 48.39, longitude: -115.55),
                                               timeZoneIdentifier: "America/Denver", category: .street, origin: .user), to: trip, day: 0)
            place = try #require(stop.place)
        }

        func set(_ column: Column, to raw: String) {
            switch column {
            case .stopSession: stop.sessionRaw = raw
            case .stopKind: stop.kindRaw = raw
            case .folderKind: folder.kindRaw = raw
            case .placeCategory: place.categoryRaw = raw
            case .placeOrigin: place.originRaw = raw
            case .placeVerification: place.verificationRaw = raw
            case .placeBestLight: place.bestLightRaw = raw
            case .placeSources: place.sourcesRaw = raw
            }
        }

        func raw(_ column: Column) -> String {
            switch column {
            case .stopSession: stop.sessionRaw
            case .stopKind: stop.kindRaw
            case .folderKind: folder.kindRaw
            case .placeCategory: place.categoryRaw
            case .placeOrigin: place.originRaw
            case .placeVerification: place.verificationRaw
            case .placeBestLight: place.bestLightRaw
            case .placeSources: place.sourcesRaw
            }
        }

        /// Merges a newer copy of the trip, its place and the folder, each renamed so the merge writes them, as read from this store;
        /// `changing` also changes `column`'s typed value.
        func mergeNewer(_ column: Column, at seconds: Double, changing: Bool) throws {
            let later = Date(timeIntervalSince1970: seconds)
            var tripValue = try #require(library.trips.value(id: trip.id))
            var placeValue = place.value()
            var folderValue = folder.value()
            tripValue.name += " (newer)"
            tripValue.updatedAt = later
            placeValue.name += " (newer)"
            placeValue.updatedAt = later
            folderValue.name += " (newer)"
            folderValue.updatedAt = later
            if changing {
                switch column {
                case .stopSession: tripValue.stops[0].session = .night
                case .stopKind: tripValue.stops[0].kind = .waypoint
                case .folderKind: folderValue.kind = .locations
                case .placeCategory: placeValue.category = .street
                case .placeOrigin: placeValue.origin = .scout
                case .placeVerification: placeValue.verification = .confirmed
                case .placeBestLight: placeValue.bestLight = [.night]
                case .placeSources: placeValue.sources = ["osm"]
                }
            }
            tripValue.stops[0].place = placeValue
            library.importMerging(ITERFileV2.library(trips: [tripValue], places: [placeValue], folders: [folderValue], tombstones: [],
                                                     exportedAt: later))
        }
    }

    @Test(arguments: Column.allCases)
    func aValueThisBuildDoesNotKnowIsKeptByAMergeThatDidNotChangeIt(_ column: Column) throws {
        let f = try Fixture()
        f.set(column, to: column.unknown)
        try f.mergeNewer(column, at: 1_900_000_000, changing: false)
        #expect(f.trip.name == "Glacier (newer)" && f.place.name == "Libby (newer)" && f.folder.name == "Summer (newer)", "the merge wrote")
        #expect(f.raw(column) == column.unknown, "kept, as stored")
        try f.mergeNewer(column, at: 1_900_000_100, changing: true)
        #expect(f.raw(column) == column.changed, "his change is written")
    }

    // MARK: The place editor's typed setters

    func place(_ f: Fixture, category: String? = nil, bestLight: String? = nil) -> PlaceRecord {
        let place = f.library.places.createUserSpot(name: "Overlook", coordinate: Coordinate(latitude: 38.5, longitude: -109.5),
                                                    timeZoneIdentifier: "America/Denver")
        if let category { place.categoryRaw = category }
        if let bestLight { place.bestLightRaw = bestLight }
        return place
    }

    @Test func aRenameKeepsACategoryThisBuildDoesNotKnow() throws {
        let f = try Fixture()
        let place = place(f, category: "cave")
        var edit = PlaceEdit(place)
        edit.name = "Overlook, renamed"
        #expect(f.library.places.editPlace(place, edit))
        #expect(place.name == "Overlook, renamed" && place.categoryRaw == "cave")
    }

    @Test func aChangeOfTheCategoryWritesHisOverOneThisBuildDoesNotKnow() throws {
        let f = try Fixture()
        let place = place(f, category: "cave")
        var edit = PlaceEdit(place)
        edit.category = .street
        #expect(f.library.places.editPlace(place, edit))
        #expect(place.categoryRaw == "street")
    }

    @Test func aRenameKeepsABestLightEntryThisBuildDoesNotKnow() throws {
        let f = try Fixture()
        let place = place(f, bestLight: "sunset,aurora")
        var edit = PlaceEdit(place)
        edit.name = "Overlook, renamed"
        #expect(f.library.places.editPlace(place, edit))
        #expect(place.name == "Overlook, renamed" && place.bestLightRaw == "sunset,aurora")
    }

    @Test func aChangeOfTheBestLightWritesHisOverAnEntryThisBuildDoesNotKnow() throws {
        let f = try Fixture()
        let place = place(f, bestLight: "sunset,aurora")
        var edit = PlaceEdit(place)
        edit.bestLight = [.night]
        #expect(f.library.places.editPlace(place, edit))
        #expect(place.bestLightRaw == "night")
    }

    // MARK: Every setter that writes a raw column from a typed value

    /// Each writes only when the typed value differs from what the stored string reads as.
    enum Setter: String, CaseIterable, Sendable {
        case placeOrigin, placeTags, stopSession, stopKind, stopFixedArrival, folderKind, placeSources, placeVerification

        /// A value this build does not know, or a spelling it would not write.
        var unknown: String {
            switch self {
            case .placeOrigin: "satellite"
            case .placeTags: "dawn,,lake"
            case .stopSession: "midday"
            case .stopKind: "ferry"
            case .stopFixedArrival: "21h00"
            case .folderKind: "albums"
            case .placeSources: "osm,,wikipedia"
            case .placeVerification: "notarised"
            }
        }

        /// What a real change writes.
        var changed: String {
            switch self {
            case .placeOrigin: "scout"
            case .placeTags: "dawn"
            case .stopSession: "night"
            case .stopKind: "waypoint"
            case .stopFixedArrival: "21:00"
            case .folderKind: "locations"
            case .placeSources: "osm"
            case .placeVerification: "confirmed"
            }
        }
    }

    func store(_ raw: String, for setter: Setter, in f: Fixture) {
        switch setter {
        case .placeOrigin: f.place.originRaw = raw
        case .placeTags: f.place.tagsRaw = raw
        case .stopSession: f.stop.sessionRaw = raw
        case .stopKind: f.stop.kindRaw = raw
        case .stopFixedArrival: f.stop.fixedArrivalISO = raw
        case .folderKind: f.folder.kindRaw = raw
        case .placeSources: f.place.sourcesRaw = raw
        case .placeVerification: f.place.verificationRaw = raw
        }
    }

    func stored(_ setter: Setter, in f: Fixture) -> String {
        switch setter {
        case .placeOrigin: f.place.originRaw
        case .placeTags: f.place.tagsRaw
        case .stopSession: f.stop.sessionRaw
        case .stopKind: f.stop.kindRaw
        case .stopFixedArrival: f.stop.fixedArrivalISO
        case .folderKind: f.folder.kindRaw
        case .placeSources: f.place.sourcesRaw
        case .placeVerification: f.place.verificationRaw
        }
    }

    /// Sets the field through its setter: to what it reads as now, or to a real change.
    func set(_ setter: Setter, in f: Fixture, changing: Bool) {
        switch setter {
        case .placeOrigin: f.place.origin = changing ? .scout : f.place.origin
        case .placeTags: f.place.tags = changing ? ["dawn"] : f.place.tags
        case .stopSession: f.stop.session = changing ? .night : f.stop.session
        case .stopKind: f.stop.kind = changing ? .waypoint : f.stop.kind
        case .stopFixedArrival: f.stop.fixedArrival = changing ? LocalTime(hour: 21, minute: 0) : f.stop.fixedArrival
        case .folderKind: f.folder.kind = changing ? .locations : f.folder.kind
        case .placeSources: f.library.places.setSources(f.place, to: changing ? [SourceID("osm")] : f.place.value().sources)
        case .placeVerification:
            f.library.places.setVerification(f.place, to: changing ? .confirmed : Verification(rawValue: f.place.verificationRaw))
        }
    }

    @Test(arguments: Setter.allCases)
    func aSetterThatLeavesTheValueAsItReadsKeepsTheStoredString(_ setter: Setter) throws {
        let f = try Fixture()
        store(setter.unknown, for: setter, in: f)
        set(setter, in: f, changing: false)
        #expect(stored(setter, in: f) == setter.unknown)
    }

    @Test(arguments: Setter.allCases)
    func aSetterThatChangesTheValueWritesHis(_ setter: Setter) throws {
        let f = try Fixture()
        store(setter.unknown, for: setter, in: f)
        set(setter, in: f, changing: true)
        #expect(stored(setter, in: f) == setter.changed)
    }
}
