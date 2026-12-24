import Foundation
import Testing
import IterModel
@testable import IterStore

/// A trip file's two forms: the complete form carries every field; the shared form leaves
/// out the stays' link, confirmation and notes and says so in `withheld`, and an import keeps this device's values for what it withheld.
/// "A file changes only what it carries."
@MainActor
@Suite struct TripFileFormTests {
    static let booked = StoredStopCosts(roleRaw: "lodging", stayNights: 2, stayTotalCents: 37_800, stayURL: "https://example.com/booking?id=WF-2231",
                                        stayConfirmation: "WF-2231", stayNotes: "Late check-in, back gate", stayMapItemID: "I6FD7AE4C1C2F0A3B")
    static let start = LocalDay(year: 2027, month: 6, day: 10)
    static let myTrip = StoredTripCosts(gasPriceMilli: 3099, gasPriceSetAt: Date(timeIntervalSince1970: 1_811_500_000), gasPriceGradeRaw: "regular",
                                        electricityPriceMilli: 150, nightlyBudgetCents: 20_000)
    static let theirTrip = StoredTripCosts(gasPriceMilli: 3399, gasPriceSetAt: Date(timeIntervalSince1970: 1_812_500_000),
                                           gasPriceGradeRaw: "premium", electricityPriceMilli: 180, nightlyBudgetCents: 30_000)
    static let myStop = StoredStopCosts(roleRaw: "fuel", stayNights: 2, stayTotalCents: 37_800, fuelPriceMilli: 3199,
                                        fuelPriceSetAt: Date(timeIntervalSince1970: 1_811_500_060), fuelPriceGradeRaw: "regular")
    static let theirStop = StoredStopCosts(roleRaw: "fuel", stayNights: 3, stayTotalCents: 41_000, fuelPriceMilli: 3499,
                                           fuelPriceSetAt: Date(timeIntervalSince1970: 1_812_500_060), fuelPriceGradeRaw: "premium")

    /// A library holding a trip with a stay (`init(clockStart:)`, below).
    struct Side {
        let library: LibraryStore
        let tripID: UUID
        let stayID: UUID
    }

    /// An encoded file as JSON reads it (escapes undone), and each stop's `costs` object in it.
    static func json(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    static func stopCosts(_ data: Data) throws -> [[String: Any]] {
        ((try json(data)["trips"] as? [[String: Any]]) ?? []).flatMap { ($0["stops"] as? [[String: Any]]) ?? [] }
            .compactMap { $0["costs"] as? [String: Any] }
    }

    @Test func aSharedFileCarriesNoneOfTheThreeAndSaysSoAndACompleteFileCarriesThem() throws {
        let side = try Side(clockStart: 1_812_000_000)
        let shared = try #require(side.library.exportV2(tripID: side.tripID, form: .shared)).encoded()
        let complete = try #require(side.library.exportV2(tripID: side.tripID, form: .complete)).encoded()
        let sharedStay = try #require(Self.stopCosts(shared).first), completeStay = try #require(Self.stopCosts(complete).first)
        for field in PrivateStayField.allCases {
            #expect(sharedStay[field.rawValue] == nil, "\(field.rawValue) in a shared file")
            #expect(completeStay[field.rawValue] as? String == Self.booked[keyPath: field.storedPath], "\(field.rawValue) in a complete file")
        }
        #expect(try ITERFileV2.decode(shared).withheld == StoredStopCosts.withheldInSharedFiles)
        #expect(try ITERFileV2.decode(complete).withheld == nil)
        #expect(try Self.json(shared)["withheld"] as? [String] == StoredStopCosts.withheldInSharedFiles)
        #expect(try Self.json(complete)["withheld"] == nil)
        // Everything else of the stay travels in both.
        let stay = try #require(try ITERFileV2.decode(shared).trips.first?.stops.first?.costs)
        #expect(stay.stayTotalCents == 37_800 && stay.stayNights == 2 && stay.stayMapItemID == "I6FD7AE4C1C2F0A3B")
    }

    /// The file's trip is newer: it is applied, the three withheld fields keep this device's values, and every other field takes the
    /// file's, nil included.
    @Test func aSharedFileMergedOverAnOlderLocalTripKeepsTheLocalThree() throws {
        let sender = try Side(clockStart: 1_812_000_000)
        var local = try Side(clockStart: 1_811_000_000)
        local = Side(copying: sender, into: local)
        var phoneBooking = Self.booked
        phoneBooking.stayConfirmation = "PHONE-77"
        phoneBooking.stayNotes = nil
        local.library.costs.setStop(phoneBooking, for: sender.stayID)
        // The sender changes the total, clears the nights and renames the trip, and so is newer.
        var changed = Self.booked
        changed.stayTotalCents = 39_900
        changed.stayNights = nil
        sender.library.costs.setStop(changed, for: sender.stayID)
        sender.library.trips.rename(try #require(sender.library.trips.trip(id: sender.tripID)), to: "Glacier, revised")
        let plan = local.library.importMerging(try #require(sender.library.exportV2(tripID: sender.tripID, form: .shared)))
        #expect(plan.trips.updates.count == 1)
        #expect(local.library.trips.trip(id: sender.tripID)?.name == "Glacier, revised")
        let kept = try #require(local.library.costs.stop(sender.stayID))
        #expect(kept.stayConfirmation == "PHONE-77" && kept.stayNotes == nil && kept.stayURL == Self.booked.stayURL)
        #expect(kept.stayTotalCents == 39_900 && kept.stayNights == nil)
    }

    /// The file's trip is older: the merge applies nothing (the newer local trip wins), so the local three, and everything else, stay.
    @Test func aSharedFileMergedOverANewerLocalTripChangesNothing() throws {
        let sender = try Side(clockStart: 1_811_000_000)
        let local = Side(copying: sender, into: try Side(clockStart: 1_812_000_000))
        var phoneBooking = Self.booked
        phoneBooking.stayConfirmation = "PHONE-77"
        local.library.costs.setStop(phoneBooking, for: sender.stayID)
        let before = local.library.trips.value(id: sender.tripID)
        let plan = local.library.importMerging(try #require(sender.library.exportV2(tripID: sender.tripID, form: .shared)))
        #expect(plan.trips.updates.isEmpty)
        #expect(local.library.trips.value(id: sender.tripID) == before)
        #expect(local.library.costs.stop(sender.stayID) == phoneBooking)
    }

    /// A copy is a new trip: what the file withheld is empty on it, which is true of the copy.
    @Test func aSharedFileImportedAsACopyHasTheThreeEmpty() throws {
        let sender = try Side(clockStart: 1_812_000_000)
        let other = try Side(clockStart: 1_811_000_000)
        let copies = other.library.importAsCopy(.v2(try #require(sender.library.exportV2(tripID: sender.tripID, form: .shared))))
        let stop = try #require(copies.first?.orderedStops.first)
        var expected = Self.booked
        expected.stayURL = nil
        expected.stayConfirmation = nil
        expected.stayNotes = nil
        #expect(stop.id != sender.stayID && stop.costs == expected)
    }

    /// Driven by `PrivateStayField`: every case is left out of a shared file under its own key, named in the marker, carried by a
    /// complete file under the same key, and kept from this device on a merge. A case added there is covered here with no edit.
    @Test(arguments: PrivateStayField.allCases)
    func everyPrivateFieldIsLeftOutOfASharedFileAndKeptOnAMerge(_ field: PrivateStayField) throws {
        let sender = try Side(clockStart: 1_812_000_000)
        var costs = try #require(sender.library.costs.stop(sender.stayID))
        let secret = "secret-\(field.rawValue)-41"
        costs[keyPath: field.storedPath] = secret
        sender.library.costs.setStop(costs, for: sender.stayID)
        let shared = try #require(sender.library.exportV2(tripID: sender.tripID, form: .shared)).encoded()
        let complete = try #require(sender.library.exportV2(tripID: sender.tripID, form: .complete)).encoded()
        #expect(try Self.stopCosts(shared).allSatisfy { $0[field.rawValue] == nil })
        #expect(try Self.stopCosts(complete).first?[field.rawValue] as? String == secret, "the file key is the raw value")
        #expect(try ITERFileV2.decode(shared).withheld == PrivateStayField.allCases.map(\.withheldName))

        let local = Side(copying: sender, into: try Side(clockStart: 1_811_000_000))
        var mine = try #require(local.library.costs.stop(sender.stayID))
        mine[keyPath: field.storedPath] = "mine"
        local.library.costs.setStop(mine, for: sender.stayID)
        sender.library.trips.rename(try #require(sender.library.trips.trip(id: sender.tripID)), to: "Glacier, later")
        local.library.importMerging(try #require(sender.library.exportV2(tripID: sender.tripID, form: .shared)))
        #expect(local.library.trips.trip(id: sender.tripID)?.name == "Glacier, later")
        #expect(local.library.costs.stop(sender.stayID)?[keyPath: field.storedPath] == "mine")
    }

    /// A name this build does not know is ignored, never a failure; every cost column it stores, a trip's or a stop's, is honoured.
    @Test func anUnknownWithheldNameIsIgnored() throws {
        let side = try Side(clockStart: 1_812_000_000)
        let file = try #require(side.library.exportV2(tripID: side.tripID, form: .shared))
        var json = try #require(try JSONSerialization.jsonObject(with: file.encoded()) as? [String: Any])
        json["withheld"] = ["stop.costs.stayNotes", "trip.costs.somethingNew", "stop.photo", "trip.costs.nightlyBudgetCents"]
        let marked = try ITERFileV2.decode(try JSONSerialization.data(withJSONObject: json))
        #expect(marked.withheldCosts == ["stop.costs.stayNotes", "trip.costs.nightlyBudgetCents"])
    }

    /// A marker this build cannot read still says the file is a shared one: every private field is withheld, and a merge keeps
    /// this device's.
    /// The shared document a build without V6 is tested on (`Fixtures/documents/v6-shaped/shared-trip-with-withheld-marker.iter`),
    /// merged over the same trip here holding his booking text: his three booking fields stay, and every other cost is the file's.
    @Test func theSharedFixtureDocumentMergedOverHisTripKeepsHisBookingText() throws {
        let data = try Data(contentsOf: TestSupport.fixturesRoot.appending(path: "documents/v6-shaped/shared-trip-with-withheld-marker.iter"))
        let file = try ITERFileV2.decode(data)
        let trip = try #require(file.trips.first)
        let lodging = try #require(trip.stops.first { $0.costs?.roleRaw == "lodging" })
        let library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer())
        library.importMerging(file)
        var booked = try #require(library.costs.stop(lodging.id))
        booked.stayURL = "https://example.com/b?id=WF-2231"
        booked.stayConfirmation = "WF-2231"
        booked.stayNotes = "Late check-in"
        library.costs.setStop(booked, for: lodging.id)
        let record = try #require(library.trips.trip(id: trip.id))
        record.updatedAt = Date(timeIntervalSince1970: 0)
        library.importMerging(file)
        #expect(record.updatedAt == trip.updatedAt, "the file's newer trip was merged")
        let after = try #require(library.costs.stop(lodging.id))
        #expect(after.stayURL == booked.stayURL && after.stayConfirmation == booked.stayConfirmation && after.stayNotes == booked.stayNotes)
        var others = after
        (others.stayURL, others.stayConfirmation, others.stayNotes) = (nil, nil, nil)
        #expect(others == lodging.costs)
        #expect(library.costs.trip(trip.id) == trip.costs)
    }

    @Test func aMarkerThisBuildCannotReadWithholdsEveryPrivateField() throws {
        let sender = try Side(clockStart: 1_812_000_000)
        let local = Side(copying: sender, into: try Side(clockStart: 1_811_000_000))
        var mine = try #require(local.library.costs.stop(sender.stayID))
        mine.stayConfirmation = "mine"
        local.library.costs.setStop(mine, for: sender.stayID)
        sender.library.trips.rename(try #require(sender.library.trips.trip(id: sender.tripID)), to: "Glacier, later")
        var json = try Self.json(try #require(sender.library.exportV2(tripID: sender.tripID, form: .shared)).encoded())
        json["withheld"] = 7
        let odd = try ITERFileV2.decode(try JSONSerialization.data(withJSONObject: json))
        #expect(odd.withheldCosts == Set(StoredStopCosts.withheldInSharedFiles))
        local.library.importMerging(odd)
        #expect(local.library.trips.trip(id: sender.tripID)?.name == "Glacier, later")
        #expect(local.library.costs.stop(sender.stayID)?.stayConfirmation == "mine")
    }

    /// What a marker this build cannot read costs: the booking values the file does carry are not taken. This device's three stay as
    /// they are, an empty one included, and every other field takes the file's.
    @Test func aMarkerThisBuildCannotReadLeavesTheFilesBookingTextUntaken() throws {
        let sender = try Side(clockStart: 1_812_000_000)
        let local = Side(copying: sender, into: try Side(clockStart: 1_811_000_000))
        var mine = try #require(local.library.costs.stop(sender.stayID))
        mine.stayURL = nil
        mine.stayConfirmation = "mine"
        mine.stayNotes = "my note"
        local.library.costs.setStop(mine, for: sender.stayID)
        var theirs = Self.booked
        theirs.stayTotalCents = 41_000
        sender.library.costs.setStop(theirs, for: sender.stayID)
        sender.library.trips.rename(try #require(sender.library.trips.trip(id: sender.tripID)), to: "Glacier, later")
        var json = try Self.json(try #require(sender.library.exportV2(tripID: sender.tripID, form: .complete)).encoded())
        let carried = try #require(try Self.stopCosts(JSONSerialization.data(withJSONObject: json)).first)
        #expect(carried["stayURL"] as? String == Self.booked.stayURL && carried["stayConfirmation"] as? String == Self.booked.stayConfirmation
                && carried["stayNotes"] as? String == Self.booked.stayNotes, "the file carries his booking text")
        json["withheld"] = ["not": "a list"]
        let damaged = try ITERFileV2.decode(try JSONSerialization.data(withJSONObject: json))
        #expect(damaged.withheldCosts == Set(StoredStopCosts.withheldInSharedFiles))
        local.library.importMerging(damaged)
        #expect(local.library.trips.trip(id: sender.tripID)?.name == "Glacier, later", "the newer trip was applied")
        let after = try #require(local.library.costs.stop(sender.stayID))
        #expect(after.stayURL == nil && after.stayConfirmation == "mine" && after.stayNotes == "my note", "none of the file's three taken")
        #expect(after.stayTotalCents == 41_000, "every other field is the file's")
    }

    /// A later shared form may withhold more than the three. Every cost column this build stores, a trip's or a stop's, keeps this
    /// device's value when the file names it.
    @Test func aLaterSharedFormWithholdingMoreKeepsThoseColumnsHere() throws {
        let sender = try Side(clockStart: 1_812_000_000)
        let local = Side(copying: sender, into: try Side(clockStart: 1_811_000_000))
        local.library.costs.setTrip(StoredTripCosts(nightlyBudgetCents: 20_000), for: sender.tripID)
        var mine = try #require(local.library.costs.stop(sender.stayID))
        mine.stayTotalCents = 99_900
        local.library.costs.setStop(mine, for: sender.stayID)
        sender.library.trips.rename(try #require(sender.library.trips.trip(id: sender.tripID)), to: "Glacier, later")
        var json = try Self.json(try #require(sender.library.exportV2(tripID: sender.tripID, form: .shared)).encoded())
        var trips = try #require(json["trips"] as? [[String: Any]])
        var stops = try #require(trips[0]["stops"] as? [[String: Any]])
        var stayCosts = try #require(stops[0]["costs"] as? [String: Any])
        stayCosts["stayTotalCents"] = nil
        stops[0]["costs"] = stayCosts
        trips[0]["stops"] = stops
        json["trips"] = trips
        json["withheld"] = StoredStopCosts.withheldInSharedFiles + ["trip.costs.nightlyBudgetCents", "stop.costs.stayTotalCents"]
        local.library.importMerging(try ITERFileV2.decode(try JSONSerialization.data(withJSONObject: json)))
        #expect(local.library.trips.trip(id: sender.tripID)?.name == "Glacier, later")
        #expect(local.library.costs.trip(sender.tripID)?.nightlyBudgetCents == 20_000)
        #expect(local.library.costs.stop(sender.stayID)?.stayTotalCents == 99_900)
    }

    /// Only a value replaces a value for his three booking fields, on any merge: a complete file or a library file from a device
    /// whose copy never received them leaves this device's as they are, and a value it does carry replaces his.
    @Test(arguments: [false, true])
    func anEmptyBookingFieldNeverReplacesHisAndAValueDoes(throughTheLibraryFile: Bool) throws {
        let sender = try Side(clockStart: 1_812_000_000)
        let local = Side(copying: sender, into: try Side(clockStart: 1_811_000_000))
        var blank = try #require(sender.library.costs.stop(sender.stayID))
        blank.stayURL = nil
        blank.stayConfirmation = ""
        blank.stayNotes = "Gate code 41"
        sender.library.costs.setStop(blank, for: sender.stayID)
        sender.library.trips.rename(try #require(sender.library.trips.trip(id: sender.tripID)), to: "Glacier, later")
        let file: ITERFileV2 = try throughTheLibraryFile
            ? sender.library.exportLibrary() : #require(sender.library.exportV2(tripID: sender.tripID, form: .complete))
        local.library.importMerging(file)
        let kept = try #require(local.library.costs.stop(sender.stayID))
        #expect(local.library.trips.trip(id: sender.tripID)?.name == "Glacier, later")
        #expect(kept.stayURL == Self.booked.stayURL && kept.stayConfirmation == Self.booked.stayConfirmation, "an empty one keeps his")
        #expect(kept.stayNotes == "Gate code 41", "a value replaces a value")
    }

    /// A price's three columns.
    struct Price: Equatable {
        var milli: Int?
        var setAt: Date?
        var grade: String?
    }

    static func gasPrice(_ costs: StoredTripCosts?) -> Price {
        Price(milli: costs?.gasPriceMilli, setAt: costs?.gasPriceSetAt, grade: costs?.gasPriceGradeRaw)
    }

    static func fuelPrice(_ costs: StoredStopCosts?) -> Price {
        Price(milli: costs?.fuelPriceMilli, setAt: costs?.fuelPriceSetAt, grade: costs?.fuelPriceGradeRaw)
    }

    /// His trip here holds `myTrip` and its stay `myStop`; the sender's newer shared file holds `theirTrip` and `theirStop` and names
    /// `more` as withheld besides the three booking fields. The trip's and the stay's costs here after the merge.
    static func mergedWithholding(_ more: [String]) throws -> (trip: StoredTripCosts?, stop: StoredStopCosts?) {
        let sender = try Side(clockStart: 1_812_000_000)
        let local = Side(copying: sender, into: try Side(clockStart: 1_811_000_000))
        local.library.costs.setTrip(myTrip, for: sender.tripID)
        local.library.costs.setStop(myStop, for: sender.stayID)
        sender.library.costs.setTrip(theirTrip, for: sender.tripID)
        sender.library.costs.setStop(theirStop, for: sender.stayID)
        sender.library.trips.rename(try #require(sender.library.trips.trip(id: sender.tripID)), to: "Glacier, later")
        var json = try Self.json(try #require(sender.library.exportV2(tripID: sender.tripID, form: .shared)).encoded())
        json["withheld"] = StoredStopCosts.withheldInSharedFiles + more
        local.library.importMerging(try ITERFileV2.decode(try JSONSerialization.data(withJSONObject: json)))
        #expect(local.library.trips.trip(id: sender.tripID)?.name == "Glacier, later", "the file's trip is newer and is taken")
        return (local.library.costs.trip(sender.tripID), local.library.costs.stop(sender.stayID))
    }

    /// A price is never split: a file that withholds one column of a price (its thousandths, its date or its grade) keeps all three
    /// of this device's, for the trip's gas price and a stop's fuel price alike; the price it does not name, and every other column,
    /// is the file's.
    @Test(arguments: ["trip.costs.gasPriceMilli", "trip.costs.gasPriceSetAt", "trip.costs.gasPriceGrade",
                      "stop.costs.fuelPriceMilli", "stop.costs.fuelPriceSetAt", "stop.costs.fuelPriceGrade"])
    func aWithheldColumnOfAPriceKeepsThatWholePriceHere(_ column: String) throws {
        let after = try Self.mergedWithholding([column])
        let onTheTrip = column.hasPrefix("trip.")
        #expect(Self.gasPrice(after.trip) == Self.gasPrice(onTheTrip ? Self.myTrip : Self.theirTrip))
        #expect(Self.fuelPrice(after.stop) == Self.fuelPrice(onTheTrip ? Self.theirStop : Self.myStop))
        #expect(after.trip?.nightlyBudgetCents == Self.theirTrip.nightlyBudgetCents && after.stop?.stayNights == Self.theirStop.stayNights,
                "what the file does not withhold is the file's")
    }

    /// A withheld column that belongs to no price keeps only itself: the trip's nightly budget and the stay's nights stay this
    /// device's; every other column, both prices included, is the file's.
    @Test func aWithheldColumnOutsideAPriceKeepsOnlyItself() throws {
        let after = try Self.mergedWithholding(["trip.costs.nightlyBudgetCents", "stop.costs.stayNights"])
        #expect(after.trip?.nightlyBudgetCents == Self.myTrip.nightlyBudgetCents && after.stop?.stayNights == Self.myStop.stayNights)
        #expect(after.trip?.electricityPriceMilli == Self.theirTrip.electricityPriceMilli
                && after.stop?.stayTotalCents == Self.theirStop.stayTotalCents)
        #expect(Self.gasPrice(after.trip) == Self.gasPrice(Self.theirTrip) && Self.fuelPrice(after.stop) == Self.fuelPrice(Self.theirStop))
    }

    /// Every name a marker can give keeps this device's column: none is named and then dropped.
    @Test func everyWithheldNameKeepsItsColumn() {
        for name in StoredTripCosts.withheldNames {
            #expect(StoredTripCosts().keeping([name], from: V6FieldsTests.trip) != StoredTripCosts(), "\(name)")
        }
        for name in StoredStopCosts.withheldNames {
            #expect(StoredStopCosts().keeping([name], from: V6FieldsTests.stop) != StoredStopCosts(), "\(name)")
        }
    }

    /// Every key a trip file's `costs` objects carry can be named as withheld, and the three private fields are among them.
    @Test func everyCostKeyOfAFileCanBeWithheld() throws {
        let side = try Side(clockStart: 1_812_000_000)
        side.library.costs.setTrip(V6FieldsTests.trip, for: side.tripID)
        side.library.costs.setStop(V6FieldsTests.stop, for: side.stayID)
        let json = try Self.json(try #require(side.library.exportV2(tripID: side.tripID, form: .complete)).encoded())
        let trip = try #require((json["trips"] as? [[String: Any]])?.first)
        let tripKeys = Set(try #require(trip["costs"] as? [String: Any]).keys.map { "trip.costs." + $0 })
        let stopKeys = Set(try #require(Self.stopCosts(try JSONSerialization.data(withJSONObject: json)).first).keys.map { "stop.costs." + $0 })
        #expect(tripKeys == StoredTripCosts.withheldNames)
        #expect(stopKeys == StoredStopCosts.withheldNames)
        #expect(Set(PrivateStayField.allCases.map(\.withheldName)).isSubset(of: StoredStopCosts.withheldNames))
    }
}

extension TripFileFormTests.Side {
    /// A library with "Glacier" (2 days) and one stay, Whitefish, booked as `booked`.
    @MainActor init(clockStart: Double) throws {
        var seconds = clockStart
        let library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer(), clock: {
            seconds += 1
            return Date(timeIntervalSince1970: seconds)
        })
        let trip = library.trips.create(name: "Glacier", startDay: TripFileFormTests.start, dayCount: 2)
        let place = Place(name: "Whitefish", coordinate: Coordinate(latitude: 48.41, longitude: -114.34),
                          timeZoneIdentifier: "America/Denver", category: .street, origin: .user)
        let stayID = library.trips.addStop(place, to: trip, day: 0).id
        library.costs.setStop(TripFileFormTests.booked, for: stayID)
        self.init(library: library, tripID: trip.id, stayID: stayID)
    }

    /// `local` holding the sender's trip as it is now (same ids, through a complete library file), with the clock `local` has.
    @MainActor init(copying sender: TripFileFormTests.Side, into local: TripFileFormTests.Side) {
        let file = ITERFileV2.library(trips: sender.library.trips.values(), places: [], folders: [], tombstones: [],
                                      exportedAt: Date(timeIntervalSince1970: 1_800_000_000))
        local.library.importMerging(file)
        self.init(library: local.library, tripID: sender.tripID, stayID: sender.stayID)
    }
}
