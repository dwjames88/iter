import Foundation
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// The library's own undo and the V6 cost columns: a record that still exists gets back only the
/// cost fields the undone step changed, so an edit that changed none writes none and a cost written after it survives its undo and
/// redo; a record the undo re-creates comes back whole, its cost columns included.
@MainActor
@Suite struct LibraryUndoCostsTests {
    /// Every library edit that touches a trip.
    enum Edit: String, CaseIterable, Sendable {
        case renameTrip, notes, dates, pin, startPlace, transferTiming, addStop, removeOtherStop, moveStop, reorder, stopKind, stopNote,
             stopSession, stopDriveNote, stopBuffer, stopDwell, stopFixedArrival, duplicate, newFolderWithTrip, deleteFolder, moveTrips, deleteOtherPlace, mergeImportOfTheName
    }

    static let price = StoredStopCosts(roleRaw: "fuel", fuelPriceMilli: 3299, fuelPriceSetAt: Date(timeIntervalSince1970: 1_812_000_060),
                                       fuelPriceGradeRaw: "regular")
    static let tripCosts = StoredTripCosts(gasPriceMilli: 3199, gasPriceSetAt: Date(timeIntervalSince1970: 1_812_000_000),
                                           gasPriceGradeRaw: "regular", dayStartOverrides: [1: 420], nightlyBudgetCents: 20_000,
                                           avoidTolls: true, fuelReservePercent: 15)

    /// Two unfiled trips, "Glacier" (3 days, three stops on day 0, each at its own place) and "Banff", an empty trips folder, and a place
    /// of his for the start; made with no undo manager, so only the step under test is on `undo`. Unfiled trips are numbered from 0
    /// downwards, so a duplicate renumbers, and so touches, the original too (`LibraryStore+Helpers.swift:54-60`).
    @MainActor
    struct Fixture {
        let library: LibraryStore
        let trip: TripRecord
        let other: TripRecord
        let folder: FolderRecord
        let stops: [StopRecord]
        let home: PlaceRecord
        let undo = UndoManager()

        init() throws {
            var seconds = 1_812_100_000.0
            library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer(), clock: {
                seconds += 1
                return Date(timeIntervalSince1970: seconds)
            })
            trip = library.trips.create(name: "Glacier", startDay: LocalDay(year: 2027, month: 6, day: 10), dayCount: 3)
            other = library.trips.create(name: "Banff", startDay: LocalDay(year: 2027, month: 7, day: 1), dayCount: 2)
            folder = library.folders.create(name: "Summer", kind: .trips)
            stops = ["Libby", "Whitefish", "Polebridge"].map { [library, trip] name in
                library.trips.addStop(Place(name: name, coordinate: Coordinate(latitude: 48.4, longitude: -115.5),
                                            timeZoneIdentifier: "America/Denver", category: .street, origin: .user), to: trip, day: 0)
            }
            home = library.places.createUserSpot(name: "Home", coordinate: Coordinate(latitude: 47.5, longitude: -111.3),
                                                 timeZoneIdentifier: "America/Denver")
            undo.groupsByEvent = false
            library.undoManager = undo
        }

        /// The stops this edit leaves in place, whose cost columns must survive.
        func survivors(_ edit: Edit) -> [StopRecord] { edit == .removeOtherStop || edit == .deleteOtherPlace ? Array(stops.prefix(2)) : stops }

        func perform(_ edit: Edit) {
            undo.beginUndoGrouping()
            switch edit {
            case .renameTrip: library.trips.rename(trip, to: "Glacier and Banff")
            case .notes: library.trips.setNotes(trip, to: "Book the lodge")
            case .dates: library.trips.setDates(trip, startDay: LocalDay(year: 2027, month: 6, day: 11), dayCount: 3)
            case .pin: library.trips.setPinned(trip, true)
            case .startPlace: library.trips.setStartPlace(trip, to: home.id)
            case .transferTiming: library.trips.setTransferTiming(trip, intoDay: 1, to: .eveningBefore)
            case .addStop:
                library.trips.addStop(Place(name: "Eureka", coordinate: Coordinate(latitude: 48.9, longitude: -115.0),
                                            timeZoneIdentifier: "America/Denver", category: .street, origin: .user), to: trip, day: 1)
            case .removeOtherStop: library.trips.removeStop(stops[2])
            case .moveStop: library.trips.moveStop(stops[0], toDay: 1, index: nil)
            case .reorder: library.trips.reorder(day: 0, in: trip, to: [stops[2].id, stops[0].id, stops[1].id])
            case .stopKind: library.trips.setKind(stops[1], to: .lodging)
            case .stopNote: library.trips.setNote(stops[0], to: "Fill up here")
            case .stopSession: library.trips.setSession(stops[0], to: .night)
            case .stopDriveNote: library.trips.setDriveNote(stops[0], to: "Gravel after the bridge")
            case .stopBuffer: library.trips.setBuffer(stops[0], minutes: 35)
            case .stopDwell: library.trips.setDwell(stops[0], minutes: 15)
            case .stopFixedArrival: library.trips.setFixedArrival(stops[0], to: LocalTime(hour: 7, minute: 30))
            case .duplicate: library.trips.duplicate(trip)
            case .newFolderWithTrip: library.folders.create(name: "Montana", kind: .trips, trips: [trip])
            case .deleteFolder:
                library.undoManager = nil
                library.folders.moveTrips([trip], to: folder, index: nil)
                library.undoManager = undo
                library.folders.delete(folder)
            case .moveTrips: library.folders.moveTrips([trip], to: folder, index: nil)
            case .deleteOtherPlace: if let place = stops[2].place { library.places.deletePlace(place) }
            case .mergeImportOfTheName:
                // A newer trip from his other device with the same costs: the import changes no cost field.
                if var newer = library.trips.value(id: trip.id) {
                    newer.name = "Glacier (phone)"
                    newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
                    library.importMerging(ITERFileV2.library(trips: [newer], places: [], folders: [], tombstones: [],
                                                             exportedAt: newer.updatedAt))
                }
            }
            undo.endUndoGrouping()
        }

        /// A cost written after the edit, as another window would (no manager: it is not on this window's stack).
        func writeCosts(_ edit: Edit) {
            library.costs.setTrip(LibraryUndoCostsTests.tripCosts, for: trip.id)
            for stop in survivors(edit) { library.costs.setStop(LibraryUndoCostsTests.price, for: stop.id) }
        }

        func costsKept(_ edit: Edit) -> Bool {
            library.costs.trip(trip.id) == LibraryUndoCostsTests.tripCosts
                && survivors(edit).allSatisfy { library.costs.stop($0.id) == LibraryUndoCostsTests.price }
        }
    }

    @Test(arguments: Edit.allCases)
    func anEditsUndoAndRedoWriteNoCostColumn(_ edit: Edit) throws {
        let f = try Fixture()
        f.perform(edit)
        #expect(f.undo.canUndo, "the edit is a step")
        f.writeCosts(edit)
        f.undo.undo()
        #expect(f.costsKept(edit), "undo")
        f.undo.redo()
        #expect(f.costsKept(edit), "redo")
    }

    /// The same two windows the other way: a cost written BEFORE the edit and undone since is not brought back by the edit's undo.
    @Test(arguments: [Edit.renameTrip, .stopKind, .duplicate])
    func anEditsUndoDoesNotBringBackACostUndoneSince(_ edit: Edit) throws {
        let f = try Fixture()
        f.writeCosts(edit)
        f.perform(edit)
        f.library.costs.setTrip(StoredTripCosts(), for: f.trip.id)
        for stop in f.survivors(edit) { f.library.costs.setStop(StoredStopCosts(), for: stop.id) }
        f.undo.undo()
        #expect(f.library.costs.trip(f.trip.id) == StoredTripCosts())
        #expect(f.survivors(edit).allSatisfy { f.library.costs.stop($0.id) == StoredStopCosts() })
    }

    @Test func undoingATripsDeleteBringsBackEveryCostColumn() throws {
        let f = try Fixture()
        f.writeCosts(.renameTrip)
        let tripID = f.trip.id, stopIDs = f.stops.map(\.id)
        f.undo.beginUndoGrouping()
        f.library.trips.delete(f.trip)
        f.undo.endUndoGrouping()
        #expect(f.library.costs.trip(tripID) == nil)
        f.undo.undo()
        #expect(f.library.costs.trip(tripID) == Self.tripCosts)
        #expect(stopIDs.allSatisfy { f.library.costs.stop($0) == Self.price })
        f.undo.redo()
        #expect(f.library.costs.trip(tripID) == nil)
    }

    /// The removed stop (or the stop at a deleted place) comes back with its cost columns; the trip and the other stops keep the costs
    /// written since.
    @Test(arguments: [Edit.removeOtherStop, .deleteOtherPlace])
    func undoingAStopsRemovalBringsBackItsCostColumns(_ edit: Edit) throws {
        let f = try Fixture()
        let removed = f.stops[2].id
        f.library.costs.setStop(Self.price, for: removed)
        f.perform(edit)
        #expect(f.library.costs.stop(removed) == nil)
        f.writeCosts(edit)
        f.undo.undo()
        #expect(f.library.costs.stop(removed) == Self.price)
        #expect(f.costsKept(edit))
    }

    /// A duplicate's redo re-creates the copy with the costs it was made with.
    @Test func aDuplicatesRedoBringsTheCopyBackWithItsCosts() throws {
        let f = try Fixture()
        f.writeCosts(.duplicate)
        f.undo.beginUndoGrouping()
        let copyID = f.library.trips.duplicate(f.trip).id
        f.undo.endUndoGrouping()
        f.undo.undo()
        #expect(f.library.costs.trip(copyID) == nil)
        f.undo.redo()
        #expect(f.library.costs.trip(copyID) == Self.tripCosts)
    }

    /// A merge import that updated a trip's costs: its undo puts back the fields the import changed, and keeps a cost written since in a
    /// field the import did not change.
    @Test func undoingAMergeImportRestoresTheCostsItChanged() throws {
        let f = try Fixture()
        f.library.costs.setTrip(Self.tripCosts, for: f.trip.id)
        var newer = try #require(f.library.trips.value(id: f.trip.id))
        newer.name = "Glacier (phone)"
        newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        newer.costs?.gasPriceMilli = 3399
        f.undo.beginUndoGrouping()
        f.library.importMerging(ITERFileV2.library(trips: [newer], places: [], folders: [], tombstones: [], exportedAt: newer.updatedAt))
        f.undo.endUndoGrouping()
        #expect(f.trip.name == "Glacier (phone)" && f.library.costs.trip(f.trip.id)?.gasPriceMilli == 3399)
        var later = try #require(f.library.costs.trip(f.trip.id))
        later.latestArrivalMinutes = 1_260
        f.library.costs.setTrip(later, for: f.trip.id)
        f.undo.undo()
        var expected = Self.tripCosts
        expected.latestArrivalMinutes = 1_260
        #expect(f.trip.name == "Glacier" && f.library.costs.trip(f.trip.id) == expected)
        f.undo.redo()
        expected.gasPriceMilli = 3399
        #expect(f.library.costs.trip(f.trip.id) == expected)
    }

    /// A date change that drops a day's start: its undo brings the start back, and keeps a start another window changed since on a
    /// day that stayed.
    @Test func undoingADateChangeBringsBackTheDayStartsItDropped() throws {
        let f = try Fixture()
        f.library.costs.setTrip(StoredTripCosts(dayStartOverrides: [0: 360, 2: 540]), for: f.trip.id)
        f.undo.beginUndoGrouping()
        f.library.trips.setDates(f.trip, startDay: LocalDay(year: 2027, month: 6, day: 10), dayCount: 2)
        f.undo.endUndoGrouping()
        #expect(f.library.costs.trip(f.trip.id)?.dayStartOverrides == [0: 360])
        f.library.costs.setTrip(StoredTripCosts(dayStartOverrides: [0: 300]), for: f.trip.id)
        f.undo.undo()
        #expect(f.library.costs.trip(f.trip.id)?.dayStartOverrides == [0: 300, 2: 540])
    }

    /// Each day's start is its own field: restored as one field with the rest, the undo above would write back day 0's 360 over the
    /// 300 another window set since, and this expectation would fail.
    @Test func aDayStartIsItsOwnFieldInTheLibrarysUndo() {
        let before = StoredTripCosts(dayStartOverrides: [0: 360, 2: 540]), after = StoredTripCosts(dayStartOverrides: [0: 360])
        let current = StoredTripCosts(dayStartOverrides: [0: 300])
        let undone = before.restoring(over: after, onto: current)
        #expect(undone.dayStartOverrides == [0: 300, 2: 540])
        #expect(after.restoring(over: before, onto: undone).dayStartOverrides == [0: 300])
    }

    /// Each list names every stored field once, so no cost column is left out of a library undo.
    @Test func eachStoredFieldListNamesEveryFieldOnce() {
        let trip = StoredTripCosts.fields.flatMap(\.paths), stop = StoredStopCosts.fields.flatMap(\.paths)
        #expect(Set(trip).count == trip.count && trip.count == Mirror(reflecting: StoredTripCosts()).children.count)
        #expect(Set(stop).count == stop.count && stop.count == Mirror(reflecting: StoredStopCosts()).children.count)
        #expect(StoredTripCosts(nightlyBudgetCents: 1).restoring(over: nil, onto: StoredTripCosts(nightlyBudgetCents: 2)).nightlyBudgetCents == 1)
    }
}
