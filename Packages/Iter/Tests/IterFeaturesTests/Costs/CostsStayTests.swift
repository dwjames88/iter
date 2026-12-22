import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// The Stay module, 2b (DESIGN 2.4, 2.5 Nights) on the Montana lodge: the dates line, the price as it reads per night,
/// the budget check for the whole stay, nights past the trip, the exact day shares, and every edit written at once as a named step.
@MainActor
@Suite struct CostsStayTests {
    @Test func stayWhitefish() throws {
        let h = try CostsSettingsHarness()
        let stay = try h.stay(h.lodge)
        let values = try #require(stay.values)
        #expect(values.nights == 1 && values.datesLine == "Sat, Jun 12 → Sun, Jun 13 · 1 night")
        #expect(values.total.label == "Total price" && values.total.text == "$189.00" && values.total.unit == "$189.00 per night")
        #expect(values.total.spokenLabel == "Total price" && values.total.spokenValue == "189 dollars per night" && values.total.prompt == "Add")
        #expect(values.confirmation == "WF-2231" && values.inTripNote == nil && values.budgetWarning == nil && !values.hasMapItem)
        h.act {
            h.store.setTripCosts(TripCostFields(nightlyBudgetCents: 20_000), for: h.tripID, actionName: "Trip Settings", undoManager: h.undo)
        }
        #expect(stay.values?.budgetWarning == nil)
        #expect(stay.setTotal("212") == .saved)
        #expect(stay.values?.budgetWarning == "Over your $200.00 a night budget by $12.00")
        #expect(h.undo.undoActionName == "Change Total Price")
        h.undo.undo()
        #expect(stay.values?.total.text == "$189.00" && stay.values?.budgetWarning == nil)
    }

    @Test func anEveningBeforeDriveDatesTheStayFromTheNightBefore() throws {
        // Libby is the lodging and Whitefish a waypoint, and the drive into day 2 is made the evening before: Libby's night is Jun 12.
        let h = try CostsSettingsHarness()
        try h.road(h.lodge).setRole(.waypoint)
        try h.road(h.libby).setRole(.lodging)
        let record = try #require(h.library.trips.trip(id: h.tripID))
        h.act { h.library.trips.setTransferTiming(record, intoDay: 1, to: .eveningBefore) }
        let trip = try #require(h.library.trips.value(id: h.tripID))
        let libby = try h.stay(h.libby)
        // Until the cost model counts Libby as lodging, the stop's own day.
        #expect(libby.values?.datesLine == "Sun, Jun 13 → Mon, Jun 14 · 1 night")
        h.costs.update(CostsSettingsHarness.estimatedBasis(trip, names: h.montana.stopNames))
        #expect(h.costs.inputs?.stays[h.libby]?.firstNight == 0)
        #expect(libby.values?.datesLine == "Sat, Jun 12 → Sun, Jun 13 · 1 night")
        // The Day panes count that night on day 1, the day the line starts.
        #expect(h.costs.inputs?.summary.days.map { $0.nights } == [1, 0])
    }

    @Test func overBudgetIsForTheWholeStay() throws {
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(nightlyBudgetCents: 20_000) }
        let stay = try h.stay(h.lodge)
        stay.setNights(3)
        #expect(stay.setTotal("636") == .saved)
        #expect(stay.values?.budgetWarning == "Over your $200.00 a night budget by $36.00 for 3 nights")
        // $500.00 is under 3 × $200.00 (2.4 acceptance 11).
        #expect(stay.setTotal("500") == .saved)
        #expect(stay.values?.total.unit == "$500.00 for 3 nights" && stay.values?.budgetWarning == nil)
    }

    @Test func stayThreeNightsRunsPastTheTrip() throws {
        let h = try CostsSettingsHarness()
        let stay = try h.stay(h.lodge)
        stay.setNights(3)
        #expect(h.undo.undoActionName == "Change Nights")
        #expect(stay.setTotal("567") == .saved)
        let values = try #require(stay.values)
        #expect(values.datesLine == "Sat, Jun 12 → Tue, Jun 15 · 3 nights")
        #expect(values.inTripNote == "2 of 3 nights in this trip")
        #expect(values.total.text == "$567.00" && values.total.unit == "$189.00 per night" && values.total.spokenValue == "567 dollars, 189 dollars per night")
        // Two of its nights are in the trip (2.12's worked example).
        #expect(h.costs.bar?.lodging.value == "$378.00")
    }

    @Test func unevenTotalReadsWithItsNightsAndTheDaySharesAreExact() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        settings.setDayCount(3)
        settings.done()
        let trip = try #require(h.library.trips.value(id: h.tripID))
        let stay = try h.stay(h.lodge)
        stay.setNights(3)
        #expect(stay.setTotal("500") == .saved)
        let total = try #require(stay.values?.total)
        #expect(total.text == "$500.00" && total.unit == "$500.00 for 3 nights" && total.spokenValue == "500 dollars for 3 nights")
        // On the 3-day trip the lodge's three nights are days 1, 2 and 3, the last day's night covered.
        h.costs.update(CostsSettingsHarness.estimatedBasis(trip, names: h.montana.stopNames))
        #expect(stay.values?.inTripNote == nil)
        let shares = h.costs.days.map { $0.lodging.value }
        #expect(shares == ["$166.67", "$166.67", "$166.66"])
        let cents = try #require(h.costs.inputs).summary.days.map { $0.lodgingCents }
        #expect(cents == [16_667, 16_667, 16_666] as [Int?])
        #expect(cents.compactMap { $0 }.reduce(0, +) == 50_000)
        #expect(h.costs.bar?.lodging.value == "$500.00")
    }

    @Test func nightsAreOneToThirty() throws {
        let h = try CostsSettingsHarness()
        let stay = try h.stay(h.lodge)
        stay.setNights(0)
        stay.setNights(31)
        #expect(stay.values?.nights == 1 && h.store.revision == 0)
        stay.setNights(30)
        #expect(stay.values?.nights == 30 && h.undo.undoActionName == "Change Nights")
        h.undo.undo()
        // The nights shown are the core's: in the app the open cost model follows an Undo by its own observation.
        h.costs.refresh()
        #expect(stay.values?.nights == 1)
    }

    @Test func storedNightsOutsideTheRangeReadAsTheCoreCountsThem() throws {
        // 0 nights from another holder: the core counts one, and so do the dates, the price and the budget.
        let h = try CostsSettingsHarness { seed, montana in
            seed.stops[montana.stopIDs[1]]?.stayNights = 0
            seed.trips[montana.trip.id] = TripCostFields(nightlyBudgetCents: 18_000)
        }
        let values = try #require(try h.stay(h.lodge).values)
        #expect(values.nights == 1 && values.datesLine == "Sat, Jun 12 → Sun, Jun 13 · 1 night" && values.total.unit == "$189.00 per night")
        #expect(values.budgetWarning == "Over your $180.00 a night budget by $9.00")
    }

    @Test func stayTotalEntry() throws {
        let h = try CostsSettingsHarness()
        let stay = try h.stay(h.lodge)
        let message = "Enter an amount up to $10,000,000,000.00"
        for refused in ["189,50", "10000000000.01", "189.005", "abc"] {
            #expect(stay.setTotal(refused) == .invalid(message), "\(refused)")
        }
        #expect(stay.values?.total.text == "$189.00" && h.store.revision == 0 && !h.undo.canUndo)
        #expect(stay.setTotal("$1,234.56") == .saved)
        #expect(stay.values?.total.text == "$1,234.56" && stay.values?.total.unit == "$1,234.56 per night")
        #expect(stay.values?.total.spokenValue == "1234 dollars 56 cents per night")
        // The top edge is taken.
        #expect(stay.setTotal("10000000000") == .saved)
        #expect(h.store.stopCosts(h.lodge).stayTotalCents == 1_000_000_000_000)
        // Empty is unpriced: no price beside the field, and Summary's row reads "no price" with Add Price. The field itself is
        // never "no price": it says the one empty-field sentence with the unit its filled form speaks for its nights.
        #expect(stay.setTotal("$189") == .saved && stay.setTotal("  ") == .saved && stay.values?.total.text == nil)
        #expect(stay.setTotal("") == .saved)
        let unpriced = try #require(stay.values?.total)
        #expect(unpriced.text == nil && unpriced.unit == "" && unpriced.spokenValue == "none entered, per night")
        let row = try #require(h.costs.summary?.lodging.first)
        #expect(row.title == "Lodge at Whitefish Lake · 1 night · no price" && row.showsAddPrice)
        stay.setNights(3)
        #expect(stay.values?.total.spokenValue == "none entered, for 3 nights")
    }

    @Test func bookingTextIsWrittenAtOnce() throws {
        let h = try CostsSettingsHarness()
        let stay = try h.stay(h.lodge)
        stay.setConfirmation("WF-2232")
        #expect(h.store.stopCosts(h.lodge).stayConfirmation == "WF-2232" && h.undo.undoActionName == "Change Confirmation")
        stay.setBookingURL("https://example.com/booking/2232")
        #expect(h.undo.undoActionName == "Change Booking Link")
        stay.setNotes("Late check-in")
        #expect(h.undo.undoActionName == "Change Notes")
        let values = try #require(stay.values)
        #expect(values.confirmation == "WF-2232" && values.bookingURL == "https://example.com/booking/2232" && values.notes == "Late check-in")
        stay.setNotes("")
        #expect(h.store.stopCosts(h.lodge).stayNotes == nil)
        h.undo.undo()
        #expect(h.store.stopCosts(h.lodge).stayNotes == "Late check-in")
    }

    @Test func removeBookingClears() throws {
        let h = try CostsSettingsHarness { seed, montana in seed.stops[montana.stopIDs[1]]?.stayMapItemID = "I6E2A1B4C3D5" }
        let stay = try h.stay(h.lodge)
        stay.setNights(2)
        stay.setNotes("Late check-in")
        stay.removeBooking()
        let values = try #require(stay.values)
        #expect(values.total.text == nil && values.total.unit == "" && values.confirmation == "")
        #expect(values.bookingURL == "" && values.notes == "" && values.budgetWarning == nil)
        // The place stays the stay's: its Place ID and its role are not the booking, nor are the nights he stays there.
        #expect(values.hasMapItem && h.store.stopCosts(h.lodge).role == .lodging)
        #expect(values.nights == 2 && h.store.stopCosts(h.lodge).stayNights == 2)
        #expect(values.total.spokenValue == "none entered, for 2 nights")
        #expect(h.undo.undoActionName == "Remove Booking")
        h.undo.undo()
        h.costs.refresh()
        let restored = try #require(stay.values)
        #expect(restored.total.text == "$189.00" && restored.confirmation == "WF-2231" && restored.nights == 2 && restored.notes == "Late check-in")
    }

    @Test func hasBookingIsWhatRemoveBookingWouldRemove() throws {
        let h = try CostsSettingsHarness()
        let stay = try h.stay(h.lodge)
        // The lodge: a total and a confirmation.
        #expect(stay.values?.hasBooking == true)
        stay.removeBooking()
        #expect(stay.values?.hasBooking == false && h.undo.undoActionName == "Remove Booking")
        // Nothing left to remove: no write, no second step.
        let revision = h.store.revision
        stay.removeBooking()
        #expect(h.store.revision == revision)
        // Nights alone are no booking, one or more: there is nothing for Remove Booking to remove.
        let bare = try CostsSettingsHarness { seed, montana in seed.stops[montana.stopIDs[1]] = StopCostFields(role: .lodging, stayNights: 1) }
        #expect(try bare.stay(bare.lodge).values?.hasBooking == false)
        try bare.stay(bare.lodge).setNights(2)
        #expect(try bare.stay(bare.lodge).values?.hasBooking == false)
    }

    @Test func theBookingLinkOpensOnlyWebAddresses() throws {
        let opens = ["https://example.com/booking/2232": "https://example.com/booking/2232",
                     "http://localhost:8080/stay": "http://localhost:8080/stay",
                     "booking.com/abc": "https://booking.com/abc",
                     "  www.example.com/a?b=c  ": "https://www.example.com/a?b=c"]
        for (typed, link) in opens { #expect(StayModel.bookingLink(typed)?.absoluteString == link, "\(typed)") }
        // The scheme is read in any case.
        #expect(StayModel.bookingLink("HTTPS://Example.com") != nil && StayModel.bookingLink("Http://example.com/x") != nil)
        for typed in ["", "booking", "booking .com", "javascript:alert(1)", "file:///etc/passwd", "tel:+15551234", "https://", "mailto:a@b.com"] {
            #expect(StayModel.bookingLink(typed) == nil, "\(typed)")
        }
        let h = try CostsSettingsHarness()
        let stay = try h.stay(h.lodge)
        #expect(stay.values?.bookingLink == nil)
        stay.setBookingURL("booking.com/wf-2231")
        #expect(stay.values?.bookingURL == "booking.com/wf-2231" && stay.values?.bookingLink?.absoluteString == "https://booking.com/wf-2231")
    }

    @Test func textThatIsOnlySpacesIsNoBooking() throws {
        // Typed: stored as none.
        let h = try CostsSettingsHarness { seed, montana in seed.stops[montana.stopIDs[1]] = StopCostFields(role: .lodging) }
        let stay = try h.stay(h.lodge)
        stay.setConfirmation("   ")
        stay.setBookingURL(" \n ")
        stay.setNotes("\t")
        let fields = h.store.stopCosts(h.lodge)
        #expect(fields.stayConfirmation == nil && fields.stayURL == nil && fields.stayNotes == nil && h.store.revision == 0)
        // Stored by another holder: no booking, and Remove Booking writes nothing.
        let other = try CostsSettingsHarness { seed, montana in
            seed.stops[montana.stopIDs[1]] = StopCostFields(role: .lodging, stayURL: "  ", stayConfirmation: " ", stayNotes: "\n")
        }
        let spaces = try other.stay(other.lodge)
        #expect(spaces.values?.hasBooking == false)
        spaces.removeBooking()
        #expect(other.store.revision == 0 && !other.undo.canUndo)
    }

    @Test func bookingLinkVectors() {
        // Each input tried, and what it opens.
        let opens: [(String, String)] = [
            ("  https://booking.com/x  ", "https://booking.com/x"),
            ("https://booking.com/x\n", "https://booking.com/x"),
            ("HTTPS://booking.com", "https://booking.com"),
            ("http://localhost:8080/stay", "http://localhost:8080/stay"),
            ("127.0.0.1/x", "https://127.0.0.1/x"),
            ("booking.com/abc", "https://booking.com/abc"),
        ]
        for (typed, link) in opens { #expect(StayModel.bookingLink(typed)?.absoluteString == link, "\(typed)") }
        let opensNothing = [
            "https://booking.com/\nabc", "https://booking.com/\tx", "https://booking.com/\u{00A0}x", "https://booking.com/\u{2028}x",
            "https:/x", "https:///x", "https:booking.com", "//evil.example",
            "javascript://booking.com/%0aalert(1)", "JaVaScRiPt:alert(1)", "  javascript:alert(1)", "java\nscript:alert(1)",
            "\u{200B}javascript:alert(1)",
            "data:text/html,<script>alert(1)</script>", "blob:https://booking.com/1", "about:blank", "file:///etc/passwd", "tel:+15551234",
            "sms:+15551234", "mailto:a@b.com", "ftp://booking.com", "itms-services://?action=download-manifest",
            // A host of dots.
            ".", "https://.", "https://..", "https://...",
            // A user name or password, or a backslash.
            "user:pass@host", "https://user:pass@booking.com", "booking.com@evil.example/x", "https://booking.com\\@evil.example",
            "booking.com:8080/x", "localhost/x", "https://booking.com:abc/", "booking",
        ]
        for typed in opensNothing { #expect(StayModel.bookingLink(typed) == nil, "\(typed)") }
        // Internationalised hosts: Foundation may refuse or encode them; whichever it does, never a scheme but https.
        for typed in ["bücher.de/x", "https://例え.jp", "https://bооking.com"] {
            #expect(StayModel.bookingLink(typed).map { $0.scheme == "https" } ?? true, "\(typed)")
        }
    }

    @Test func noAddressOrPhone() throws {
        let h = try CostsSettingsHarness()
        let values = try #require(try h.stay(h.lodge).values)
        let labels = Mirror(reflecting: values).children.compactMap { $0.label }
        #expect(labels == ["nights", "datesLine", "inTripNote", "total", "confirmation", "bookingURL", "bookingLink", "notes", "budgetWarning",
                           "hasMapItem", "hasBooking"])
        #expect(!labels.contains { $0.localizedCaseInsensitiveContains("address") || $0.localizedCaseInsensitiveContains("phone") })
    }

    @Test func aStopThatIsGoneHasNoStay() throws {
        let h = try CostsSettingsHarness()
        #expect(StayModel(tripID: h.tripID, stopID: UUID(), library: h.library, store: h.store, costs: h.costs, now: h.clock, timeZone: h.denver,
                          locale: h.locale) == nil)
    }
}
