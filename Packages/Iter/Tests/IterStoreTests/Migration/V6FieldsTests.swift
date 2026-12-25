import Foundation
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// The V6 fields (DESIGN 1.7) through the store, its undo, the `.iter` v2 file, import and `duplicate`.
@MainActor
@Suite struct V6FieldsTests {
    static let trip = StoredTripCosts(vehicleID: UUID(), fuelBasisRaw: "custom", customMPG: 27.5, gasPriceMilli: 3199,
                                      gasPriceSetAt: Date(timeIntervalSince1970: 1_812_000_000), gasPriceGradeRaw: "premium",
                                      electricityPriceMilli: 160, dayStartMinutes: 420, dayStartOverrides: [0: 360, 2: 540],
                                      drivingLimitMinutes: 0, latestArrivalMinutes: 1320, fuelGradeRaw: "premium",
                                      transferTimingDefaultRaw: "eveningBefore", nightlyBudgetCents: 20_000, avoidTolls: true,
                                      avoidHighways: true, fuelReservePercent: 15)
    static let stop = StoredStopCosts(roleRaw: "lodging", isSkipped: true, stayNights: 2, stayTotalCents: 37_800,
                                      stayURL: "https://example.com/booking?id=WF-2231", stayConfirmation: "WF-2231",
                                      stayNotes: "Late check-in ✓\nback gate", stayMapItemID: "I6FD7AE4C1C2F0A3B", fuelPriceMilli: 3299,
                                      fuelPriceSetAt: Date(timeIntervalSince1970: 1_812_000_060), fuelPriceGradeRaw: "regular")
    static let vehicle = StoredVehicle(id: UUID(), name: "2023 Toyota Camry LE/SE", year: 2023, make: "Toyota", model: "Camry LE/SE",
                                       trim: "LE", kindRaw: "gas", fuelGradeRaw: "regular", cityMPG: 28, highwayMPG: 39, combinedMPG: 32,
                                       rangeMiles: 500, tankGallons: 15.8, epaID: 45724, isDefault: true,
                                       createdAt: Date(timeIntervalSince1970: 1_812_000_100),
                                       updatedAt: Date(timeIntervalSince1970: 1_812_000_200))

    final class Clock {
        var seconds = 1_812_100_000.0
        func now() -> Date {
            seconds += 1
            return Date(timeIntervalSince1970: seconds)
        }
    }

    /// A library with one three-day trip and two stops on its first day.
    @MainActor
    struct Fixture {
        let library: LibraryStore
        let trip: TripRecord
        let stops: [StopRecord]

        init(url: URL? = nil, clock: Clock = Clock()) throws {
            let container = try url.map { try IterStoreSchema.makeContainer(url: $0) } ?? IterStoreSchema.makeInMemoryContainer()
            library = LibraryStore(container: container, clock: { clock.now() })
            trip = library.trips.create(name: "Glacier", startDay: LocalDay(year: 2027, month: 6, day: 10), dayCount: 3)
            stops = [library.trips.addStop(Self.place("Libby"), to: trip, day: 0), library.trips.addStop(Self.place("Whitefish"), to: trip, day: 0)]
        }

        static func place(_ name: String) -> Place {
            Place(name: name, coordinate: Coordinate(latitude: 48.4, longitude: -115.5), timeZoneIdentifier: "America/Denver",
                  category: .landscape, origin: .user)
        }

        func write() {
            library.costs.setTrip(V6FieldsTests.trip, for: trip.id)
            library.costs.setStop(V6FieldsTests.stop, for: stops[1].id)
            library.costs.setVehicles([V6FieldsTests.vehicle])
        }
    }

    /// One user action is one undo group, as the run loop makes it in the app.
    func act(_ undo: UndoManager, _ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    @Test func everyFieldSurvivesTheStoreFile() throws {
        let dir = try TestSupport.makeTempDirectory("iter-v6")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let ids: (trip: UUID, stop: UUID)
        do {
            let f = try Fixture(url: url)
            f.write()
            f.library.flush()
            ids = (f.trip.id, f.stops[1].id)
        }
        let reopened = LibraryStore(container: try IterStoreSchema.makeContainer(url: url))
        #expect(reopened.costs.trip(ids.trip) == Self.trip)
        #expect(reopened.costs.stop(ids.stop) == Self.stop)
        #expect(reopened.costs.vehicles() == [Self.vehicle])
        let value = try #require(reopened.trips.value(id: ids.trip))
        #expect(value.costs == Self.trip)
        #expect(value.stops.map(\.costs) == [StoredStopCosts(), Self.stop])
    }

    /// nil, 0 and a figure are three different things in storage (0 is "no limit", nil the 8 h default).
    @Test func drivingLimitNilZeroAndAFigureStayApart() throws {
        let f = try Fixture()
        for stored in [nil, 0, 300] as [Int?] {
            var costs = StoredTripCosts()
            costs.drivingLimitMinutes = stored
            f.library.costs.setTrip(costs, for: f.trip.id)
            #expect(f.library.costs.trip(f.trip.id)?.drivingLimitMinutes == stored)
            let file = try ITERFileV2.decode(try #require(f.library.exportV2(tripID: f.trip.id, form: .complete)).encoded())
            #expect(file.trips.first?.costs?.drivingLimitMinutes == stored)
        }
    }

    /// A date change drops the day starts past the new last day, as it does transfer timings, and its undo
    /// brings them back (`LibraryUndoCostsTests`).
    @Test func dayStartsAreKeptForTheTripsDaysOnly() throws {
        #expect(DayStartOverridesCodec.parse("0:420,x,5:60,2:2000,-1:5,1:360,2", dayCount: 3) == [0: 420, 1: 360])
        #expect(DayStartOverridesCodec.encode([2: 540, 0: 360, 1: 1440]) == "0:360,2:540")
        #expect(DayStartOverridesCodec.parse("0:420", dayCount: 0).isEmpty)
        let f = try Fixture()
        f.write()
        let start = LocalDay(year: 2027, month: 6, day: 10)
        f.library.trips.setDates(f.trip, startDay: start, dayCount: 2)
        #expect(f.trip.dayStartOverridesRaw == "0:360")
        f.library.trips.setDates(f.trip, startDay: start, dayCount: 3)
        #expect(f.library.costs.trip(f.trip.id)?.dayStartOverrides == [0: 360])
    }

    /// The library file and a complete trip file carry every field; a shared trip file every field but the stay's booking text.
    @Test func everyFieldSurvivesAnIterFileAndItsImport() throws {
        let f = try Fixture()
        f.write()
        let original = try #require(f.library.trips.value(id: f.trip.id))
        let libraryFile = try ITERFileV2.decode(f.library.exportLibrary().encoded())
        #expect(libraryFile.trips.first { $0.id == original.id } == original)
        var shared = original
        shared.stops[1].costs?.stayURL = nil
        shared.stops[1].costs?.stayConfirmation = nil
        shared.stops[1].costs?.stayNotes = nil
        let complete = try ITERFileV2.decode(try #require(f.library.exportV2(tripID: f.trip.id, form: .complete)).encoded())
        #expect(complete.trips == [original])
        let tripFile = try ITERFileV2.decode(try #require(f.library.exportV2(tripID: f.trip.id, form: .shared)).encoded())
        #expect(tripFile.trips == [shared])

        // Merged into another library the trip keeps its ids; imported as a copy it gets new ones and keeps every field.
        let merged = try Fixture()
        merged.library.importMerging(libraryFile)
        #expect(merged.library.trips.value(id: original.id)?.costs == Self.trip)
        #expect(merged.library.trips.value(id: original.id)?.stops.map(\.costs) == [StoredStopCosts(), Self.stop])
        let copied = try Fixture()
        let copy = try #require(copied.library.importAsCopy(.v2(libraryFile)).first { $0.name == "Glacier" }?.value())
        #expect(copy.id != original.id && copy.costs == Self.trip)
        #expect(copy.stops.map(\.costs) == [StoredStopCosts(), Self.stop])
    }

    @Test func aTripFileLeavesOutTheBookingTextAndTheLibraryFileKeepsIt() throws {
        let f = try Fixture()
        f.write()
        let tripFile = try #require(f.library.exportV2(tripID: f.trip.id, form: .shared))
        let tripStops = try TripFileFormTests.stopCosts(tripFile.encoded())
        let libraryStops = try TripFileFormTests.stopCosts(f.library.exportLibrary().encoded())
        for key in ["stayURL", "stayConfirmation", "stayNotes"] {
            #expect(!tripStops.isEmpty && tripStops.allSatisfy { $0[key] == nil }, "\(key) in a trip file")
            #expect(libraryStops.contains { $0[key] as? String != nil }, "\(key) missing from the library file")
        }
        let stop = try #require(tripFile.trips.first?.stops[1].costs)
        #expect(stop.stayTotalCents == Self.stop.stayTotalCents && stop.stayMapItemID == Self.stop.stayMapItemID && stop.stayURL == nil)
    }

    /// A file a V5 build wrote has no `costs`: it reads with none (nil), and a new trip imported from it has every field at its
    /// default. The v1 files of the old app too.
    @Test func filesWrittenBeforeV6StillImport() throws {
        let json = """
        {"formatVersion": 2, "kind": "trip", "exportedAt": "2026-12-01T10:00:00.000Z",
         "trips": [{"id": "\(UUID().uuidString)", "name": "Before V6", "startDay": "2026-11-21", "dayCount": 2,
                    "stops": [{"id": "\(UUID().uuidString)", "placeID": "B0000000-0000-0000-0000-000000000002", "dayIndex": 0,
                               "session": "night", "kind": "lodging", "dwellMinutes": 0}]}],
         "places": [{"id": "B0000000-0000-0000-0000-000000000002", "name": "P", "timeZoneIdentifier": "UTC", "category": "coast",
                     "coordinate": {"latitude": 1, "longitude": 2}}]}
        """
        let file = try ITERFileV2.decode(Data(json.utf8))
        let trip = try #require(file.trips.first)
        #expect(trip.costs == nil && trip.stops.map(\.costs) == [nil])
        let f = try Fixture()
        let imported = try #require(f.library.importAsCopy(.v2(file)).first)
        #expect(imported.costs == StoredTripCosts())
        #expect(imported.orderedStops.map(\.costs) == [StoredStopCosts()])
        for url in DocFixtures.files() {
            let records = f.library.importAsCopy(try ITERFile.read(Data(contentsOf: url)))
            #expect(records.count == 1 && records.allSatisfy { $0.costs == StoredTripCosts() }, "\(url.lastPathComponent)")
        }
    }

    /// Keep-local: a newer trip from a file written before V6 updates the trip, and leaves this device's costs
    /// on it and on each of its stops as they are.
    @Test func aMergeOfAFileWithoutCostsKeepsThisDevicesCosts() throws {
        let f = try Fixture()
        f.write()
        var newer = try #require(f.library.trips.value(id: f.trip.id))
        newer.name = "Glacier (older build)"
        newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        newer.costs = nil
        for index in newer.stops.indices { newer.stops[index].costs = nil }
        let file = try ITERFileV2.decode(ITERFileV2.library(trips: [newer], places: [], folders: [], tombstones: [],
                                                            exportedAt: newer.updatedAt).encoded())
        let trips = try #require(try TripFileFormTests.json(file.encoded())["trips"] as? [[String: Any]])
        #expect(trips.allSatisfy { $0["costs"] == nil && (($0["stops"] as? [[String: Any]]) ?? []).allSatisfy { $0["costs"] == nil } })
        f.library.importMerging(file)
        #expect(f.trip.name == "Glacier (older build)")
        #expect(f.library.costs.trip(f.trip.id) == Self.trip)
        #expect(f.library.costs.stop(f.stops[1].id) == Self.stop)
    }

    /// The other way: a newer trip from a V6 file replaces the costs, the trip's and each stop's, nil included; but an empty booking
    /// field never replaces his (only a value replaces a value).
    @Test func aMergeOfAFileWithCostsReplacesThem() throws {
        let f = try Fixture()
        f.write()
        var newer = try #require(f.library.trips.value(id: f.trip.id))
        newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        newer.costs = StoredTripCosts(nightlyBudgetCents: 15_000)
        newer.stops[1].costs = StoredStopCosts(roleRaw: "lodging", stayNights: 3)
        f.library.importMerging(ITERFileV2.library(trips: [newer], places: [], folders: [], tombstones: [], exportedAt: newer.updatedAt))
        #expect(f.library.costs.trip(f.trip.id) == StoredTripCosts(nightlyBudgetCents: 15_000))
        var expected = StoredStopCosts(roleRaw: "lodging", stayNights: 3)
        expected.stayURL = Self.stop.stayURL
        expected.stayConfirmation = Self.stop.stayConfirmation
        expected.stayNotes = Self.stop.stayNotes
        #expect(f.library.costs.stop(f.stops[1].id) == expected)
    }

    /// A day-start entry this build cannot read (a minute past 23:59 here) is kept, byte for byte, by every write that leaves the day
    /// starts as they read: a library undo of a rename, a gas-price edit, a merge. A change he makes writes his.
    @Test func aDayStartEntryThisBuildCannotReadIsKeptByEveryWriteThatLeavesTheDayStarts() throws {
        let f = try Fixture()
        f.library.costs.setTrip(StoredTripCosts(dayStartOverrides: [0: 420]), for: f.trip.id)
        f.trip.dayStartOverridesRaw = "0:420,1:9999"
        let undo = UndoManager()
        undo.groupsByEvent = false
        f.library.undoManager = undo
        act(undo) { f.library.trips.rename(f.trip, to: "Glacier, renamed") }
        undo.undo()
        #expect(f.trip.name == "Glacier" && f.trip.dayStartOverridesRaw == "0:420,1:9999", "a library undo")
        var costs = try #require(f.library.costs.trip(f.trip.id))
        costs.gasPriceMilli = 3_199
        costs.gasPriceSetAt = Date(timeIntervalSince1970: 1_812_000_000)
        f.library.costs.setTrip(costs, for: f.trip.id)
        #expect(f.trip.dayStartOverridesRaw == "0:420,1:9999", "a gas-price edit")
        var newer = try #require(f.library.trips.value(id: f.trip.id))
        newer.name = "Glacier (phone)"
        newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        act(undo) { f.library.importMerging(ITERFileV2.library(trips: [newer], places: [], folders: [], tombstones: [], exportedAt: newer.updatedAt)) }
        #expect(f.trip.name == "Glacier (phone)" && f.trip.dayStartOverridesRaw == "0:420,1:9999", "a merge that leaves them")
        costs = try #require(f.library.costs.trip(f.trip.id))
        costs.dayStartOverrides = [0: 480]
        f.library.costs.setTrip(costs, for: f.trip.id)
        #expect(f.trip.dayStartOverridesRaw == "0:480,1:9999", "his change is written, and day 1's entry it cannot read stays")
    }

    /// Changing one day's start keeps an entry this build cannot read for ANOTHER day, byte for byte and after his entries, and a second
    /// write keeps their order; changing that very day replaces it; a fragment with no day number stays whatever changes.
    @Test func aDayStartChangeKeepsTheOtherDaysEntriesThisBuildCannotRead() throws {
        let f = try Fixture()
        f.library.costs.setTrip(StoredTripCosts(dayStartOverrides: [0: 420]), for: f.trip.id)
        f.trip.dayStartOverridesRaw = "0:420,1:9999,x"
        var costs = try #require(f.library.costs.trip(f.trip.id))
        costs.dayStartOverrides = [0: 480]
        f.library.costs.setTrip(costs, for: f.trip.id)
        #expect(f.trip.dayStartOverridesRaw == "0:480,1:9999,x")
        costs.dayStartOverrides = [0: 480, 2: 540]
        f.library.costs.setTrip(costs, for: f.trip.id)
        #expect(f.trip.dayStartOverridesRaw == "0:480,2:540,1:9999,x", "a second write keeps them where they were")
        costs.dayStartOverrides = [0: 480, 1: 360, 2: 540]
        f.library.costs.setTrip(costs, for: f.trip.id)
        #expect(f.trip.dayStartOverridesRaw == "0:480,1:360,2:540,x", "his own day 1 replaces the entry it could not read")
    }

    /// A merge that changes one day's start keeps another day's entry this build cannot read.
    @Test func aMergeThatChangesOneDayStartKeepsAnotherDaysEntryThisBuildCannotRead() throws {
        let f = try Fixture()
        f.library.costs.setTrip(StoredTripCosts(dayStartOverrides: [0: 420]), for: f.trip.id)
        f.trip.dayStartOverridesRaw = "0:420,1:9999"
        var newer = try #require(f.library.trips.value(id: f.trip.id))
        newer.costs?.dayStartOverrides = [0: 450]
        newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        f.library.importMerging(ITERFileV2.library(trips: [newer], places: [], folders: [], tombstones: [], exportedAt: newer.updatedAt))
        #expect(f.trip.dayStartOverridesRaw == "0:450,1:9999")
    }

    /// A duplicate carries a day-start entry this build cannot read, as it carries every other stored string.
    @Test func aDuplicateCarriesADayStartEntryThisBuildCannotRead() throws {
        let f = try Fixture()
        f.library.costs.setTrip(StoredTripCosts(dayStartOverrides: [0: 420]), for: f.trip.id)
        f.trip.dayStartOverridesRaw = "0:420,1:9999,x"
        let copy = f.library.trips.duplicate(f.trip)
        #expect(copy.dayStartOverridesRaw == "0:420,1:9999,x")
    }

    /// A date change takes the day-start and transfer entries of the days it removes out of the stored strings, readable or not, and
    /// keeps every other entry as stored, one this build cannot read included. An entry whose day number cannot be read stays.
    @Test func aDateChangeTrimsOnlyTheDaysItRemoves() throws {
        let f = try Fixture()
        f.trip.dayStartOverridesRaw = "0:420,1:9999,2:540,x,5:9999"
        f.trip.transferTimingsRaw = "1:teleport,2:eveningBefore,y,2:teleport"
        _ = f.library.trips.setDates(f.trip, startDay: LocalDay(year: 2027, month: 6, day: 10), dayCount: 2)
        #expect(f.trip.dayStartOverridesRaw == "0:420,1:9999,x")
        #expect(f.trip.transferTimingsRaw == "1:teleport,y")
    }

    /// A time-zone policy this build does not know (the V5 fixture holds one, "home") reads as Spot, and a merge that did not change
    /// the policy writes the stored string back unchanged.
    @Test func anUnknownTimeZonePolicyIsKeptByAMergeThatDidNotChangeIt() throws {
        let f = try Fixture()
        f.trip.timeZonePolicyRaw = "home"
        var newer = try #require(f.library.trips.value(id: f.trip.id))
        #expect(newer.timeZonePolicy == .spot, "read as none")
        newer.name = "Glacier, revised"
        newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        f.library.importMerging(ITERFileV2.library(trips: [newer], places: [], folders: [], tombstones: [], exportedAt: newer.updatedAt))
        #expect(f.trip.name == "Glacier, revised")
        #expect(f.trip.timeZonePolicyRaw == "home")
    }

    /// The Charge role: one more raw value of the role column, kept through the store file, both trip files and a duplicate.
    @Test func aChargeStopRoundTrips() throws {
        let dir = try TestSupport.makeTempDirectory("iter-v6-charge")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let charge = StoredStopCosts(roleRaw: "charge")
        let ids: (trip: UUID, stop: UUID)
        do {
            let f = try Fixture(url: url)
            f.library.costs.setStop(charge, for: f.stops[0].id)
            f.library.flush()
            ids = (f.trip.id, f.stops[0].id)
        }
        let reopened = LibraryStore(container: try IterStoreSchema.makeContainer(url: url))
        #expect(reopened.costs.stop(ids.stop) == charge)
        for form in [ITERFileV2.TripForm.complete, .shared] {
            let file = try ITERFileV2.decode(try #require(reopened.exportV2(tripID: ids.trip, form: form)).encoded())
            #expect(file.trips.first?.stops.first { $0.id == ids.stop }?.costs?.roleRaw == "charge")
        }
        // In the file the role sits inside the stop's `costs` object; beside it, `kind` is one every earlier build reads.
        let data = try #require(reopened.exportV2(tripID: ids.trip, form: .shared)).encoded()
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let stops = try #require((json["trips"] as? [[String: Any]])?.first?["stops"] as? [[String: Any]])
        let stop = try #require(stops.first { $0["id"] as? String == ids.stop.uuidString })
        #expect((stop["costs"] as? [String: Any])?["role"] as? String == "charge" && stop["role"] == nil)
        #expect(StopKind(rawValue: try #require(stop["kind"] as? String)) != nil)
        let copy = reopened.trips.duplicate(try #require(reopened.trips.trip(id: ids.trip)))
        #expect(copy.orderedStops.first?.costs.roleRaw == "charge")
        reopened.flush()
    }

    @Test func duplicateCarriesTheFields() throws {
        let f = try Fixture()
        f.write()
        let copy = f.library.trips.duplicate(f.trip)
        #expect(copy.id != f.trip.id && copy.costs == Self.trip)
        #expect(copy.orderedStops.map(\.costs) == [StoredStopCosts(), Self.stop])
        #expect(Set(copy.orderedStops.map(\.id)).isDisjoint(with: f.stops.map(\.id)))
    }

    /// The library's own undo snapshots carry the fields, so undoing a delete brings a trip's, or a stop's, costs back with it.
    @Test func undoingADeleteBringsTheFieldsBack() throws {
        let f = try Fixture()
        f.write()
        let undo = UndoManager()
        undo.groupsByEvent = false
        f.library.undoManager = undo
        let tripID = f.trip.id, lodgingID = f.stops[1].id
        act(undo) { f.library.trips.removeStop(f.stops[1]) }
        #expect(f.library.costs.stop(lodgingID) == nil)
        undo.undo()
        #expect(f.library.costs.stop(lodgingID) == Self.stop)
        let trip = try #require(f.library.trips.trip(id: tripID))
        act(undo) { f.library.trips.delete(trip) }
        #expect(f.library.costs.trip(tripID) == nil)
        undo.undo()
        #expect(f.library.costs.trip(tripID) == Self.trip)
        #expect(f.library.costs.stop(lodgingID) == Self.stop)
    }

    /// Each write moves the revision once and stamps the trip; the same values again are no write. Undo is not here: it is the
    /// caller's, `LibraryCostsStore`'s, on its window's manager (`CostsStoreBehaviourTests`).
    @Test func eachWriteMovesTheRevisionOnceAndRegistersNoUndo() throws {
        let f = try Fixture()
        let undo = UndoManager()
        f.library.undoManager = undo
        let before = f.library.revision, stamp = f.trip.updatedAt
        #expect(f.library.costs.setTrip(Self.trip, for: f.trip.id))
        #expect(f.library.revision == before + 1 && f.trip.updatedAt > stamp)
        #expect(f.library.costs.setStop(Self.stop, for: f.stops[1].id))
        #expect(f.library.costs.setVehicles([Self.vehicle]))
        #expect(f.library.revision == before + 3)
        #expect(!f.library.costs.setTrip(Self.trip, for: f.trip.id))
        #expect(!f.library.costs.setStop(Self.stop, for: f.stops[1].id))
        #expect(!f.library.costs.setVehicles([Self.vehicle]))
        #expect(f.library.revision == before + 3)
        #expect(!undo.canUndo)
    }

    @Test func theGarageIsWrittenWhole() throws {
        let f = try Fixture()
        var second = Self.vehicle
        second.id = UUID()
        second.name = "Sprinter"
        second.kindRaw = "diesel"
        second.isDefault = false
        second.createdAt = Self.vehicle.createdAt.addingTimeInterval(60)
        f.library.costs.setVehicles([second, Self.vehicle])
        #expect(f.library.costs.vehicles() == [Self.vehicle, second])
        var renamed = second
        renamed.name = "Camper"
        f.library.costs.setVehicles([renamed])
        #expect(f.library.costs.vehicles() == [renamed])
        #expect(try f.library.context.fetchCount(FetchDescriptor<VehicleRecord>()) == 1)
    }

    @Test func nothingIsWrittenForATripOrStopTheLibraryDoesNotHold() throws {
        let f = try Fixture()
        let before = f.library.revision
        #expect(f.library.costs.trip(UUID()) == nil && f.library.costs.stop(UUID()) == nil)
        f.library.costs.setTrip(Self.trip, for: UUID())
        f.library.costs.setStop(Self.stop, for: UUID())
        #expect(f.library.revision == before)
        #expect(f.library.costs.trip(f.trip.id) == StoredTripCosts())
    }

    // MARK: Transfer timings in a file: every day against Morning Of

    /// A three-day trip whose default is Evening Before, day 1 set to Morning Of.
    func eveningBeforeTrip(_ f: Fixture) {
        f.library.costs.setTrip(StoredTripCosts(transferTimingDefaultRaw: "eveningBefore"), for: f.trip.id)
        f.library.trips.setTransferTiming(f.trip, intoDay: 1, to: .morning)
    }

    func timings(_ trip: TripRecord) -> [TransferTiming] { (0..<trip.dayCount).map { trip.transferTiming(intoDay: $0) } }

    /// A newer copy of the trip as a build without the cost fields sends it back: no `costs`, the days it lists.
    func mergeFromABuildWithoutCosts(_ f: Fixture, listing timings: [Int: TransferTiming], at seconds: Double) throws {
        var back = try #require(f.library.trips.value(id: f.trip.id))
        back.name += " (older build)"
        back.updatedAt = Date(timeIntervalSince1970: seconds)
        back.costs = nil
        for index in back.stops.indices { back.stops[index].costs = nil }
        back.transferTimings = timings
        f.library.importMerging(ITERFileV2.library(trips: [back], places: [], folders: [], tombstones: [], exportedAt: back.updatedAt))
    }

    /// The writer lists every day whose timing is not Morning Of, whatever the default; the default rides in `costs`.
    @Test func aFileListsEveryDaysTransferAgainstMorning() throws {
        let f = try Fixture()
        eveningBeforeTrip(f)
        #expect(f.trip.transferTimingsRaw == "1:morning" && timings(f.trip) == [.morning, .morning, .eveningBefore])
        let value = try #require(f.library.trips.value(id: f.trip.id))
        #expect(value.transferTimings == [2: .eveningBefore])
        #expect((0..<3).map { value.transferTiming(intoDay: $0) } == timings(f.trip))
        let exported = try #require(f.library.exportV2(tripID: f.trip.id, form: .complete))
        let trip = try #require((try TripFileFormTests.json(exported.encoded())["trips"] as? [[String: Any]])?.first)
        #expect(trip["transferTimings"] as? [String: String] == ["2": "eveningBefore"])
        #expect((trip["costs"] as? [String: Any])?["transferTimingDefault"] as? String == "eveningBefore")
    }

    /// Back from a build without the cost fields, the trip shows what that build showed: a day it lists takes its timing, a day it
    /// does not is Morning Of; this device's default stays. A day set back to Morning Of there (an empty list) travels.
    @Test(arguments: [false, true])
    func aTripBackFromABuildWithoutCostsShowsWhatThatBuildShowed(listEmptied: Bool) throws {
        let f = try Fixture()
        eveningBeforeTrip(f)
        try mergeFromABuildWithoutCosts(f, listing: listEmptied ? [:] : [2: .eveningBefore], at: 1_900_000_000)
        #expect(f.trip.name.hasSuffix("(older build)"))
        #expect(f.trip.transferTimingDefault == .eveningBefore)
        #expect(timings(f.trip) == (listEmptied ? [.morning, .morning, .morning] : [.morning, .morning, .eveningBefore]))
        #expect(f.trip.transferTimingsRaw == (listEmptied ? "1:morning,2:morning" : "1:morning"))
    }

    /// A trip from a build without the cost fields, imported as a copy, shows what that build showed.
    @Test func aTripFromABuildWithoutCostsImportedAsACopyShowsWhatThatBuildShowed() throws {
        let f = try Fixture()
        var sent = try #require(f.library.trips.value(id: f.trip.id))
        sent.costs = nil
        for index in sent.stops.indices { sent.stops[index].costs = nil }
        sent.transferTimings = [2: .eveningBefore]
        let other = try Fixture()
        let copy = try #require(other.library.importAsCopy(.v2(ITERFileV2.library(trips: [sent], places: [], folders: [], tombstones: [],
                                                                                    exportedAt: Date(timeIntervalSince1970: 1_900_000_000)))).first)
        #expect(timings(copy) == [.morning, .morning, .eveningBefore])
    }

    /// Between two devices with the cost fields a complete file carries the default and every day exactly.
    @Test func aCompleteFileCarriesTheDefaultAndEveryDayExactly() throws {
        let sender = try Fixture()
        eveningBeforeTrip(sender)
        let receiver = try Fixture()
        receiver.library.importMerging(try #require(sender.library.exportV2(tripID: sender.trip.id, form: .complete)))
        let arrived = try #require(receiver.library.trips.trip(id: sender.trip.id))
        #expect(arrived.transferTimingDefault == .eveningBefore && arrived.transferTimingsRaw == "1:morning")
        #expect(timings(arrived) == timings(sender.trip))
    }

    /// THE KNOWN LIMIT, pinned so nobody changes it by accident. A day whose own choice equals the trip's default is sent as following
    /// the default: if the default is later changed on the other device, that day changes with it there.
    @Test func aDaysOwnChoiceEqualToTheDefaultTravelsAsFollowingTheDefault() throws {
        let sender = try Fixture()
        sender.library.trips.setTransferTiming(sender.trip, intoDay: 2, to: .eveningBefore)
        sender.library.costs.setTrip(StoredTripCosts(transferTimingDefaultRaw: "eveningBefore"), for: sender.trip.id)
        #expect(sender.trip.transferTimingsRaw == "2:eveningBefore", "day 2's own choice, now equal to the default")
        let receiver = try Fixture()
        receiver.library.importMerging(try #require(sender.library.exportV2(tripID: sender.trip.id, form: .complete)))
        let arrived = try #require(receiver.library.trips.trip(id: sender.trip.id))
        #expect(timings(arrived) == timings(sender.trip), "both show the same when the file is sent")
        for side in [sender, receiver] {
            var costs = try #require(side.library.costs.trip(sender.trip.id))
            costs.transferTimingDefaultRaw = nil
            side.library.costs.setTrip(costs, for: sender.trip.id)
        }
        #expect(sender.trip.transferTiming(intoDay: 2) == .eveningBefore)
        #expect(arrived.transferTiming(intoDay: 2) == .morning)
    }

    /// A merge over a trip already here: a day's own choice that equals the default is kept while the merge leaves every day's timing
    /// as it was (the stored string is not rewritten), and goes when the merge changes a day. Its going changes nothing he sees.
    @Test func aMergeKeepsAnOwnChoiceEqualToTheDefaultUntilItChangesADay() throws {
        let f = try Fixture()
        f.library.trips.setTransferTiming(f.trip, intoDay: 2, to: .eveningBefore)
        f.library.costs.setTrip(StoredTripCosts(transferTimingDefaultRaw: "eveningBefore"), for: f.trip.id)
        var same = try #require(f.library.trips.value(id: f.trip.id))
        same.name = "Glacier (phone)"
        same.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        f.library.importMerging(ITERFileV2.library(trips: [same], places: [], folders: [], tombstones: [], exportedAt: same.updatedAt))
        #expect(f.trip.name == "Glacier (phone)" && f.trip.transferTimingsRaw == "2:eveningBefore")
        #expect(timings(f.trip) == [.morning, .eveningBefore, .eveningBefore])
        var changed = try #require(f.library.trips.value(id: f.trip.id))
        changed.transferTimings = [2: .eveningBefore]
        changed.updatedAt = Date(timeIntervalSince1970: 1_900_000_100)
        f.library.importMerging(ITERFileV2.library(trips: [changed], places: [], folders: [], tombstones: [], exportedAt: changed.updatedAt))
        #expect(f.trip.transferTimingsRaw == "1:morning" && timings(f.trip) == [.morning, .morning, .eveningBefore])
    }

    /// The record and the trip's value read every day the same: day 0, every day of the trip and two days past its end, under an
    /// Evening Before default and under none. Past the last day both read Morning Of; the value holds no default.
    @Test(arguments: [nil, "eveningBefore"] as [String?])
    func theRecordAndTheTripValueAgreeOnEveryDayAndTwoPastTheEnd(defaultRaw: String?) throws {
        let f = try Fixture()
        f.library.costs.setTrip(StoredTripCosts(transferTimingDefaultRaw: defaultRaw), for: f.trip.id)
        f.library.trips.setTransferTiming(f.trip, intoDay: 1, to: defaultRaw == nil ? .eveningBefore : .morning)
        let value = try #require(f.library.trips.value(id: f.trip.id))
        let days = Array(0..<(f.trip.dayCount + 2))
        #expect(days.map { f.trip.transferTiming(intoDay: $0) } == days.map { value.transferTiming(intoDay: $0) })
        #expect(f.trip.transferTiming(intoDay: f.trip.dayCount) == .morning && f.trip.transferTiming(intoDay: f.trip.dayCount + 1) == .morning)
        #expect(f.trip.transferTiming(intoDay: 2) == (defaultRaw == nil ? .morning : .eveningBefore), "a day without its own choice")
    }

    /// The Evening Before document a build without V6 is tested on (`Fixtures/documents/v6-shaped/trip-with-evening-before-default.iter`):
    /// a V6 build keeps its default, stores the one day that differs from it as that day's own choice, and writes the trip back with the
    /// document's per-day list and `costs`, key for key.
    @Test func theEveningBeforeFixtureDocumentKeepsItsDefaultAndDaysThroughTheStore() throws {
        let data = try Data(contentsOf: TestSupport.fixturesRoot.appending(path: "documents/v6-shaped/trip-with-evening-before-default.iter"))
        let file = try ITERFileV2.decode(data)
        let library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer())
        library.importMerging(file)
        let id = try #require(file.trips.first?.id)
        let record = try #require(library.trips.trip(id: id))
        #expect(record.transferTimingDefault == .eveningBefore && record.transferTimingsRaw == "2:morning")
        #expect(timings(record) == [.morning, .eveningBefore, .morning, .eveningBefore, .eveningBefore])
        let original = try #require((try TripFileFormTests.json(data)["trips"] as? [[String: Any]])?.first)
        for form in [ITERFileV2.TripForm.shared, .complete] {
            let exported = try #require(library.exportV2(tripID: id, form: form))
            let back = try #require((try TripFileFormTests.json(exported.encoded())["trips"] as? [[String: Any]])?.first)
            #expect(back["transferTimings"] as? [String: String] == original["transferTimings"] as? [String: String])
            #expect(back["costs"] as? NSDictionary == original["costs"] as? NSDictionary)
        }
    }

    /// Changing one day's transfer keeps an entry this build cannot read for ANOTHER day, byte for byte and after his entries; a merge
    /// that changes one day keeps it too; changing that very day replaces it; a fragment with no day number stays.
    @Test func aTransferChangeKeepsTheOtherDaysEntriesThisBuildCannotRead() throws {
        let f = try Fixture()
        f.trip.transferTimingsRaw = "1:teleport,x"
        f.library.trips.setTransferTiming(f.trip, intoDay: 2, to: .eveningBefore)
        #expect(f.trip.transferTimingsRaw == "2:eveningBefore,1:teleport,x")
        var newer = try #require(f.library.trips.value(id: f.trip.id))
        newer.transferTimings = [:]
        newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        f.library.importMerging(ITERFileV2.library(trips: [newer], places: [], folders: [], tombstones: [], exportedAt: newer.updatedAt))
        #expect(f.trip.transferTimingsRaw == "1:teleport,x", "a merge that sets day 2 back to Morning Of keeps day 1's entry")
        f.library.trips.setTransferTiming(f.trip, intoDay: 1, to: .eveningBefore)
        #expect(f.trip.transferTimingsRaw == "1:eveningBefore,x", "his own day 1 replaces the entry it could not read")
    }

    /// A transfer entry this build cannot read is kept by a merge that leaves the days' timings and by a library undo; a change he
    /// makes writes his.
    @Test func aTransferEntryThisBuildCannotReadIsKeptUntilATimingChanges() throws {
        let f = try Fixture()
        f.trip.transferTimingsRaw = "1:teleport,2:eveningBefore"
        var newer = try #require(f.library.trips.value(id: f.trip.id))
        newer.name = "Glacier (phone)"
        newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        f.library.importMerging(ITERFileV2.library(trips: [newer], places: [], folders: [], tombstones: [], exportedAt: newer.updatedAt))
        #expect(f.trip.name == "Glacier (phone)" && f.trip.transferTimingsRaw == "1:teleport,2:eveningBefore")
        let undo = UndoManager()
        undo.groupsByEvent = false
        f.library.undoManager = undo
        act(undo) { f.library.trips.rename(f.trip, to: "Glacier, renamed") }
        undo.undo()
        #expect(f.trip.transferTimingsRaw == "1:teleport,2:eveningBefore")
        act(undo) { f.library.trips.setTransferTiming(f.trip, intoDay: 1, to: .eveningBefore) }
        #expect(f.trip.transferTimingsRaw == "1:eveningBefore,2:eveningBefore")
    }

    /// A day follows the trip's default unless its own choice differs from it; a stored choice outlives a change of the
    /// default; a choice equal to the default is not stored.
    @Test func aDayFollowsTheTripsTransferDefaultUnlessItsOwnChoiceDiffers() throws {
        let f = try Fixture()
        func timings() -> [TransferTiming] { (0..<3).map { f.trip.transferTiming(intoDay: $0) } }
        func setDefault(_ timing: TransferTiming?) {
            var costs = f.library.costs.trip(f.trip.id) ?? StoredTripCosts()
            costs.transferTimingDefaultRaw = timing?.rawValue
            f.library.costs.setTrip(costs, for: f.trip.id)
        }
        f.library.trips.setTransferTiming(f.trip, intoDay: 2, to: .eveningBefore)
        #expect(f.trip.transferTimingsRaw == "2:eveningBefore")
        setDefault(.eveningBefore)
        #expect(timings() == [.morning, .eveningBefore, .eveningBefore])
        setDefault(nil)
        #expect(timings() == [.morning, .morning, .eveningBefore])
        setDefault(.eveningBefore)
        f.library.trips.setTransferTiming(f.trip, intoDay: 1, to: .morning)
        #expect(f.trip.transferTimingsRaw == "1:morning")
        #expect(timings() == [.morning, .morning, .eveningBefore])
        #expect(f.library.trips.value(id: f.trip.id).map { v in (0..<3).map { v.transferTiming(intoDay: $0) } } == timings())
        f.library.trips.setTransferTiming(f.trip, intoDay: 1, to: .eveningBefore)
        #expect(f.trip.transferTimingsRaw == "")
        #expect(timings() == [.morning, .eveningBefore, .eveningBefore])
    }

    @Test func aTripValuesOwnCodingCarriesTheFields() throws {
        let f = try Fixture()
        f.write()
        let value = try #require(f.library.trips.value(id: f.trip.id))
        #expect(try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(value)) == value)
    }
}
