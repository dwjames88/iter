import Foundation
import Observation
import IterCosts
import IterModel
import IterStore

/// A lodging stop's Stay module, 2b (DESIGN 2.4): the nights and the dates they cover, the booking's total and how it reads per night,
/// the confirmation, link and notes, and the budget check. Every edit is written at once (2.8), each one undo step. No address and no
/// phone: those are Map Data, which the system place card shows through the Place ID (1.7, change 2).
///
/// The first night and the nights inside the trip are the cost core's (`TripCostInputs.stays`), read from the trip's cost model, never
/// worked out here: after an evening-before drive the stay starts the night before the stop's day, as the Day panes count it. Each write
/// refreshes that model, so the Day panes and Summary change in the same frame (4.6). Once the stop or its trip is gone (deleted in another
/// window while a field here was being typed), every write does nothing: no record, no revision, no undo step.
@MainActor @Observable
public final class StayModel {
    public let tripID: UUID
    public let stopID: UUID

    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let store: any CostsStoring
    /// The window's undo manager: each edit's step goes on it. Held weakly; a host may set it later. nil: edits register nothing.
    @ObservationIgnored public weak var undoManager: UndoManager?
    @ObservationIgnored private let costs: TripCostsModel
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let timeZone: TimeZone
    @ObservationIgnored private let locale: Locale

    /// nil when the trip or the stop no longer exists.
    public init?(tripID: UUID, stopID: UUID, library: LibraryStore, store: any CostsStoring, costs: TripCostsModel,
                 now: @escaping @Sendable () -> Date, timeZone: TimeZone, locale: Locale, undoManager: UndoManager? = nil) {
        guard library.containsStop(stopID, inTrip: tripID) else { return nil }
        self.tripID = tripID
        self.stopID = stopID
        self.library = library
        self.store = store
        self.undoManager = undoManager
        self.costs = costs
        self.now = now
        self.timeZone = timeZone
        self.locale = locale
    }

    /// nil once the stop is gone.
    public var values: StayValues? {
        _ = library.revision
        _ = store.revision
        guard let trip = library.trips.value(id: tripID), let stop = trip.stops.first(where: { $0.id == stopID }) else { return nil }
        let fields = store.stopCosts(stopID)
        let counted = costs.inputs?.stays[stopID]
        // The core's count once it has one, so the dates, the price and the budget read the nights the Day panes count.
        let nights = counted?.nights ?? max(fields.stayNights ?? 1, 1)
        let budget = store.tripCosts(tripID).nightlyBudgetCents
        return StayValues(
            nights: nights,
            // Before the cost model has counted the stop as lodging, the stop's own day.
            datesLine: CostsText.stayDates(firstNight: trip.day(counted?.firstNight ?? stop.dayIndex), nights: nights, now: now(),
                                           timeZone: timeZone, locale: locale),
            inTripNote: counted.flatMap { $0.inTrip < $0.nights ? CostsText.nightsInTrip($0.inTrip, of: $0.nights) : nil },
            total: totalField(fields.stayTotalCents, nights: nights),
            confirmation: fields.stayConfirmation ?? "",
            bookingURL: fields.stayURL ?? "",
            bookingLink: Self.bookingLink(fields.stayURL),
            notes: fields.stayNotes ?? "",
            budgetWarning: fields.stayTotalCents.flatMap { total in
                budget.flatMap { CostsText.overBudget(totalCents: total, nights: nights, budgetCents: $0, locale: locale) }
            },
            hasMapItem: fields.stayMapItemID != nil,
            hasBooking: Self.hasBooking(fields))
    }

    /// The Nights stepper, 1 to 30 (2.4); any other count is refused.
    public func setNights(_ nights: Int) {
        guard (1...30).contains(nights) else { return }
        edit(CostsWords.changeNights) { if ($0.stayNights ?? 1) != nights { $0.stayNights = nights } }
    }

    /// The Total price field: empty is unpriced; text `MoneyInput` refuses (another convention's decimal mark, more than two decimals, a
    /// total above the cost core's bound) keeps the old total and says why. Once the stop is gone, nothing is written and the result is
    /// `.saved`, so the field, which is going too, shows no message.
    public func setTotal(_ text: String) -> PriceEntryResult {
        guard library.containsStop(stopID, inTrip: tripID) else { return .saved }
        let typed = text.trimmingCharacters(in: .whitespaces)
        var cents: Int?
        if !typed.isEmpty {
            guard let parsed = MoneyInput.parse(typed, locale: locale) else { return .invalid(CostsWords.moneyRangeMessage(locale: locale)) }
            cents = parsed
        }
        edit(CostsWords.changeTotalPrice) { $0.stayTotalCents = cents }
        return .saved
    }

    /// Text that is only spaces or new lines is stored as none, as an emptied figure is.
    public func setConfirmation(_ text: String) { edit(CostsWords.changeConfirmation) { $0.stayConfirmation = Self.text(text) } }

    public func setBookingURL(_ text: String) { edit(CostsWords.changeBookingLink) { $0.stayURL = Self.text(text) } }

    public func setNotes(_ text: String) { edit(CostsWords.changeNotes) { $0.stayNotes = Self.text(text) } }

    /// Remove Booking: the total, confirmation, link and notes go. The nights stay: they are how long he stays there, and a stay exists
    /// without a booking, so removing one never leaves a night with no place to stay. The Place ID stays: it is the stay's place.
    public func removeBooking() {
        guard Self.hasBooking(store.stopCosts(stopID)) else { return }
        edit(CostsWords.removeBooking) {
            $0.stayTotalCents = nil
            $0.stayURL = nil
            $0.stayConfirmation = nil
            $0.stayNotes = nil
        }
    }

    /// The Total price field (2.4, 2b): the total, and beside it how it reads per night, "$189.00 per night" or, when it does not divide
    /// evenly, "$500.00 for 3 nights" (no unit when unpriced). Spoken, empty: "none entered, per night", or "none entered, for 3 nights".
    private func totalField(_ cents: Int?, nights: Int) -> PriceFieldValue {
        PriceFieldValue(
            label: CostsWords.totalPriceRow,
            text: cents.map { CostsText.money(cents: $0, locale: locale) },
            prompt: CostsWords.addPrompt,
            unit: cents.map { CostsText.stayPrice(totalCents: $0, nights: nights, locale: locale) } ?? "",
            caption: nil,
            showsUseAverages: false,
            suggestion: nil,
            gradeNote: nil,
            spokenLabel: CostsWords.totalPriceRow,
            // The kit does not speak a field's unit, so the value carries the line beside it.
            spokenValue: CostsWords.stayTotalSpoken(totalCents: cents, nights: nights))
    }

    /// Something Remove Booking would remove: a total, a link, a confirmation or notes; never the nights. Text that is only spaces
    /// (stored by another holder) is no booking: it shows nothing to remove.
    private static func hasBooking(_ fields: StopCostFields) -> Bool {
        fields.stayTotalCents != nil || [fields.stayURL, fields.stayConfirmation, fields.stayNotes].contains { text($0 ?? "") != nil }
    }

    /// Typed text as it is stored: nil when it is only spaces or new lines.
    private static func text(_ typed: String) -> String? {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : typed
    }

    /// The link the Booking link opens: what he typed when it is an http or https address with a host; with no scheme at all, https in
    /// front, when its host has a dot and the text no space ("booking.com/abc", as he would paste it from an address bar). Anything else
    /// opens nothing: a bare word, another scheme (`javascript:`, `file:`, `tel:`), and any text that could open a host other than the
    /// one he reads: a user name or password ("booking.com@evil.example/x" opens evil.example), or a backslash anywhere.
    static func bookingLink(_ text: String?) -> URL? {
        guard let typed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !typed.isEmpty,
              !typed.contains(where: { $0.isWhitespace || $0 == "\\" }) else { return nil }
        let hasScheme = typed.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) != nil
        guard var parts = URLComponents(string: hasScheme ? typed : "https://\(typed)"),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              parts.user == nil, parts.password == nil, let host = parts.host else { return nil }
        // Every label holds a letter or digit, so a host is never only dots; a dotless host ("localhost") only with a typed scheme.
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.allSatisfy({ $0.contains { $0.isLetter || $0.isNumber } }), hasScheme || labels.count >= 2 else { return nil }
        parts.scheme = scheme
        return parts.url
    }

    /// One edit as one named step, only while the stop is in its trip and the trip in the library.
    private func edit(_ actionName: String, _ change: (inout StopCostFields) -> Void) {
        guard library.containsStop(stopID, inTrip: tripID) else { return }
        store.editStopCosts(stopID, actionName, undoing: undoManager, refreshing: costs, change)
    }
}

extension AppContainer {
    /// A lodging stop's Stay module over this container's library; nil when the trip or the stop is gone.
    /// `undoManager`: the window's (`@Environment(\.undoManager)`); each edit's step goes on it.
    public func makeStayModel(tripID: UUID, stopID: UUID, store: any CostsStoring, costs: TripCostsModel,
                              undoManager: UndoManager?) -> StayModel? {
        StayModel(tripID: tripID, stopID: stopID, library: library, store: store, costs: costs, now: now, timeZone: .autoupdatingCurrent,
                  locale: .autoupdatingCurrent, undoManager: undoManager)
    }
}
