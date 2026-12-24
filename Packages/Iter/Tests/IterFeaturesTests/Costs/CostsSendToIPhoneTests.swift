import Foundation
import Testing
import IterModel
import IterStore
@testable import IterFeatures

/// Send to iPhone writes the COMPLETE trip file, so the booking text he typed on the Mac reaches his phone; a trip the phone shares back
/// is the SHARED form, which leaves the Mac's booking text as it is. On any merge only a value replaces a value for his three booking
/// fields, so a copy that never received them cannot blank them on the way back. An import says when a file's costs could not be read.
@MainActor
@Suite struct CostsSendToIPhoneTests {
    static let booked = StoredStopCosts(roleRaw: "lodging", stayNights: 1, stayTotalCents: 18_900, stayURL: "https://example.com/b?id=WF-2231",
                                        stayConfirmation: "WF-2231", stayNotes: "Back gate after 10 PM")

    func canyon(_ side: MacToPhoneTests.Side) throws -> UUID {
        try #require(side.model.trips.first { $0.name == SampleLibrary.tripName }?.id)
    }

    func stay(_ side: MacToPhoneTests.Side, _ id: UUID) throws -> UUID {
        try #require(side.container.library.trips.trip(id: id)?.orderedStops.first?.id)
    }

    /// The bytes a `SendFile` URL holds; its folder is removed.
    func read(_ url: URL) throws -> Data {
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return try Data(contentsOf: url)
    }

    @Test func macBookingTextReachesThePhoneAndSurvivesARoundTrip() throws {
        let mac = try MacToPhoneTests.Side(seed: true), phone = try MacToPhoneTests.Side(seed: false)
        let id = try canyon(mac)
        let stayID = try stay(mac, id)
        mac.container.library.costs.setStop(Self.booked, for: stayID)

        let sent = try read(try #require(try SendFile.trip(id, from: mac.model)))
        let sentFile = try ITERFileV2.decode(sent)
        #expect(sentFile.withheld == nil)
        #expect(sentFile.trips.first?.stops.first { $0.id == stayID }?.costs?.stayConfirmation == "WF-2231")
        _ = try phone.model.importLibrary(sent)
        #expect(phone.container.library.costs.stop(stayID) == Self.booked)

        // The phone renames the trip and shares it back: the Mac takes the name and keeps its booking text.
        phone.model.renameTrip(id, to: "Canyon Country, from the phone")
        let back = try #require(try phone.model.exportTrip(id, form: .shared))
        #expect(try ITERFileV2.decode(back.data).trips.first?.stops.first { $0.id == stayID }?.costs?.stayConfirmation == nil)
        let summary = try mac.model.importLibrary(back.data)
        #expect(summary.tripsUpdated == 1)
        #expect(mac.model.trip(id: id)?.name == "Canyon Country, from the phone")
        #expect(mac.container.library.costs.stop(stayID) == Self.booked)
        #expect(phone.container.library.costs.stop(stayID) == Self.booked)
    }

    /// He books on the phone and shares the trip to the Mac (the shared form, without the booking text); the Mac edits it and sends it
    /// back complete, as Send to iPhone or as the whole library. The phone's booking text is kept; a value the Mac does carry replaces
    /// the phone's.
    @Test(arguments: [false, true])
    func bookingTextTypedOnThePhoneSurvivesTheTripComingBackComplete(asTheLibrary: Bool) throws {
        let phone = try MacToPhoneTests.Side(seed: true), mac = try MacToPhoneTests.Side(seed: false)
        let id = try canyon(phone)
        let stayID = try stay(phone, id)
        phone.container.library.costs.setStop(Self.booked, for: stayID)
        _ = try mac.model.importLibrary(try #require(try phone.model.exportTrip(id, form: .shared)).data)
        #expect(mac.container.library.costs.stop(stayID)?.stayConfirmation == nil, "the Mac's copy never received it")

        func sendBack() throws -> Data {
            if asTheLibrary { return try read(try SendFile.library(mac.model)) }
            return try read(try #require(try SendFile.trip(id, from: mac.model)))
        }
        mac.model.renameTrip(id, to: "Canyon Country, edited on the Mac")
        let summary = try phone.model.importLibrary(try sendBack())
        #expect(summary.tripsUpdated == 1 && phone.model.trip(id: id)?.name == "Canyon Country, edited on the Mac")
        #expect(phone.container.library.costs.stop(stayID) == Self.booked)

        var macBooking = try #require(mac.container.library.costs.stop(stayID))
        macBooking.stayConfirmation = "MAC-1"
        mac.container.library.costs.setStop(macBooking, for: stayID)
        mac.model.renameTrip(id, to: "Canyon Country, edited again")
        _ = try phone.model.importLibrary(try sendBack())
        var expected = Self.booked
        expected.stayConfirmation = "MAC-1"
        #expect(phone.container.library.costs.stop(stayID) == expected)
    }

    /// THE KNOWN LIMIT, pinned so nobody takes it for a bug or cures half of it: "Clearing a booking's link, confirmation or notes on one
    /// device does not clear it on the other, and a later Send to iPhone or library file from the other device, once the trip has
    /// changed there, brings it back: clear it on both." Both devices hold a confirmation; he clears it on the phone and the trip goes
    /// to the Mac, which keeps its value (an empty field never replaces one). He edits the trip on the Mac and it comes back complete,
    /// as Send to iPhone or as the whole library: the Mac's value fills the phone's empty field again.
    @Test(arguments: [false, true])
    func aClearedBookingFieldComesBackFromTheOtherDevice(asTheLibrary: Bool) throws {
        let mac = try MacToPhoneTests.Side(seed: true), phone = try MacToPhoneTests.Side(seed: false)
        let id = try canyon(mac)
        let stayID = try stay(mac, id)
        mac.container.library.costs.setStop(Self.booked, for: stayID)
        _ = try phone.model.importLibrary(try read(try #require(try SendFile.trip(id, from: mac.model))))
        #expect(phone.container.library.costs.stop(stayID) == Self.booked, "both devices hold it")

        var cleared = Self.booked
        cleared.stayConfirmation = nil
        phone.container.library.costs.setStop(cleared, for: stayID)
        phone.model.renameTrip(id, to: "Canyon Country, from the phone")
        _ = try mac.model.importLibrary(try #require(try phone.model.exportTrip(id, form: .complete)).data)
        #expect(mac.model.trip(id: id)?.name == "Canyon Country, from the phone", "the Mac took his other edit")
        #expect(mac.container.library.costs.stop(stayID)?.stayConfirmation == Self.booked.stayConfirmation, "and kept its value")

        mac.model.renameTrip(id, to: "Canyon Country, edited on the Mac")
        let back: Data
        if asTheLibrary {
            back = try read(try SendFile.library(mac.model))
        } else {
            back = try read(try #require(try SendFile.trip(id, from: mac.model)))
        }
        _ = try phone.model.importLibrary(back)
        #expect(phone.model.trip(id: id)?.name == "Canyon Country, edited on the Mac")
        #expect(phone.container.library.costs.stop(stayID)?.stayConfirmation == Self.booked.stayConfirmation,
                "the value he cleared on the phone is back")
    }

    /// The Mac's file for `id`, with every `costs` value of its trips and stops replaced by `shape`.
    func unreadable(_ data: Data, shape: Any = "unreadable") throws -> (data: Data, trips: Int, stops: Int) {
        var root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var trips = try #require(root["trips"] as? [[String: Any]])
        var stopCount = 0
        for t in trips.indices {
            trips[t]["costs"] = shape
            var stops = (trips[t]["stops"] as? [[String: Any]]) ?? []
            for s in stops.indices { stops[s]["costs"] = shape }
            stopCount += stops.count
            trips[t]["stops"] = stops
        }
        root["trips"] = trips
        return (try JSONSerialization.data(withJSONObject: root), trips.count, stopCount)
    }

    /// A trip already here: its costs and its stops' are kept, and the import says so, with counts and nothing of the file's content.
    @Test func costsThisBuildCannotReadAreCountedAndTheseAreKept() throws {
        let mac = try MacToPhoneTests.Side(seed: true), phone = try MacToPhoneTests.Side(seed: false)
        let id = try canyon(mac)
        _ = try phone.model.importLibrary(try #require(try mac.model.exportTrip(id, form: .complete)).data)
        let stayID = try stay(phone, id)
        let mine = StoredStopCosts(roleRaw: "lodging", stayNights: 1, stayTotalCents: 18_900)
        phone.container.library.costs.setStop(mine, for: stayID)

        mac.model.renameTrip(id, to: "Canyon Country, renamed")
        let file = try unreadable(try #require(try mac.model.exportTrip(id, form: .complete)).data)
        let summary = try phone.model.importLibrary(file.data)
        #expect(summary.tripsUpdated == 1 && file.stops > 0)
        #expect(summary.tripsWithUnreadableCosts == 1 && summary.stopsWithUnreadableCosts == file.stops)
        #expect(summary.tripsThatKeptTheirCosts == 1 && summary.stopsThatKeptTheirCosts == file.stops)
        #expect(phone.model.trip(id: id)?.name == "Canyon Country, renamed")
        #expect(phone.container.library.costs.stop(stayID) == mine, "this device's costs are kept")
        #expect(ImportText.summary(summary, fileName: "x") == "Updated 1 trip. Costs in this file could not be read. Yours were kept.")
        var clean = summary
        clean.tripsWithUnreadableCosts = 0
        clean.stopsWithUnreadableCosts = 0
        clean.tripsThatKeptTheirCosts = 0
        clean.stopsThatKeptTheirCosts = 0
        #expect(ImportText.summary(clean, fileName: "x") == "Updated 1 trip.")
    }

    /// A trip the merge adds, and a copy, had no costs here to keep: the first sentence alone.
    @Test(arguments: [false, true])
    func anAddedTripOrACopySaysOnlyThatTheCostsCouldNotBeRead(asCopy: Bool) throws {
        let mac = try MacToPhoneTests.Side(seed: true), phone = try MacToPhoneTests.Side(seed: false)
        let file = try unreadable(try #require(try mac.model.exportTrip(try canyon(mac), form: .complete)).data)
        let summary = try phone.model.importLibrary(file.data, asCopy: asCopy)
        #expect(summary.tripsAdded == 1)
        #expect(summary.tripsWithUnreadableCosts == 1 && summary.stopsWithUnreadableCosts == file.stops)
        #expect(summary.tripsThatKeptTheirCosts == 0 && summary.stopsThatKeptTheirCosts == 0)
        let text = ImportText.summary(summary, fileName: "x")
        #expect(text.hasSuffix(" Costs in this file could not be read.") && !text.contains("Yours were kept."))
    }

    /// A library file with a trip already here and trips that are new: both counted, and the second sentence for the one that kept
    /// its costs.
    @Test func aFileWithBothKindsCountsBothAndSaysYoursWereKept() throws {
        let mac = try MacToPhoneTests.Side(seed: true), phone = try MacToPhoneTests.Side(seed: false)
        let id = try canyon(mac)
        _ = try phone.model.importLibrary(try #require(try mac.model.exportTrip(id, form: .complete)).data)
        let here = try #require(phone.container.library.trips.trip(id: id)?.orderedStops.count)
        mac.model.renameTrip(id, to: "Canyon Country, renamed")
        let file = try unreadable(try mac.model.exportLibrary().data)
        #expect(file.trips > 1, "the sample library holds more than the one trip")
        let summary = try phone.model.importLibrary(file.data)
        #expect(summary.tripsWithUnreadableCosts == file.trips && summary.stopsWithUnreadableCosts == file.stops)
        #expect(summary.tripsThatKeptTheirCosts == 1 && summary.stopsThatKeptTheirCosts == here)
        #expect(ImportText.summary(summary, fileName: "x").hasSuffix(" Costs in this file could not be read. Yours were kept."))
    }
}
