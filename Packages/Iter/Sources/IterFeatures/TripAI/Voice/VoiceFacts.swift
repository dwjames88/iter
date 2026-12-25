import Foundation
import IterCosts
import IterModel

// Siri's facts (WP9, TC10a): the values the voice service (TC10b) reads off the library, the schedule and the cost model, and the
// values the resolver hands back. Every one is transient: made for one request, spoken, and dropped. None is `Codable`, so nothing here
// can be written by accident (W3's condition: a stop's or a candidate's name may have come from Apple Maps; DESIGN 1.7).
// `TripAIVoiceGuardTests` fails if any type in this folder gains `Codable`, `Encodable` or `Decodable`.

/// Everything a "now" depends on, passed in: the clock, the device's zone and locale, and the distance unit Settings chose. No function
/// of the voice core reads the clock, the calendar, the zone or a location.
public struct VoiceContext: Hashable, Sendable {
    public var now: Date
    /// The device's zone: "today" is read in it (3.3), and a time in another offset names its zone.
    public var zone: TimeZone
    public var locale: Locale
    public var unit: DistanceUnit

    public init(now: Date, zone: TimeZone, locale: Locale, unit: DistanceUnit) {
        self.now = now
        self.zone = zone
        self.locale = locale
        self.unit = unit
    }

    public var today: LocalDay { LocalDay(now, in: zone) }
}

/// A trip as the resolver reads it: what the library lists. His words only (a name he typed and his dates).
public struct TripSummaryFacts: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var startDay: LocalDay
    public var dayCount: Int
    public var isPinned: Bool

    public init(id: UUID, name: String, startDay: LocalDay, dayCount: Int, isPinned: Bool) {
        self.id = id
        self.name = name
        self.startDay = startDay
        self.dayCount = max(1, dayCount)
        self.isPinned = isPinned
    }

    public init(_ trip: Trip) {
        self.init(id: trip.id, name: trip.name, startDay: trip.startDay, dayCount: trip.dayCount, isPinned: trip.isPinned)
    }

    public init(_ row: TripRow) {
        self.init(id: row.id, name: row.name, startDay: row.startDay, dayCount: row.dayCount, isPinned: row.isPinned)
    }

    public var endDay: LocalDay { startDay.adding(days: dayCount - 1) }
    public func contains(_ day: LocalDay) -> Bool { startDay <= day && day <= endDay }
}

/// The day a question is about (3.3 "Which day"). A static list, so a phrase may carry it (W11).
public enum RelativeDay: String, CaseIterable, Hashable, Sendable {
    case today, tomorrow, dayAfter

    /// Days after today: 0, 1, 2.
    public var offset: Int {
        switch self {
        case .today: 0
        case .tomorrow: 1
        case .dayAfter: 2
        }
    }
}

/// A trip the resolver chose, and why.
public struct TripPick: Hashable, Sendable {
    public enum Basis: Hashable, Sendable {
        /// Go is running it.
        case running
        /// Its days hold the day asked about (today, or the asked day of a day question), and it is the only such trip or the one pinned.
        case dated
        /// Your next trip, for a question about a later day (3.3 rule 3).
        case next
        /// The only trip that fits a request about a trip with no date: the one upcoming trip, else the one past trip.
        case only
    }

    public var trip: TripSummaryFacts
    public var basis: Basis

    public init(trip: TripSummaryFacts, basis: Basis) {
        self.trip = trip
        self.basis = basis
    }
}

/// Why no trip answers a request about now (each has its own sentence in `VoiceText`).
public enum VoiceEmpty: Hashable, Sendable {
    /// The library has no trip at all.
    case noTrips
    /// Every trip has ended.
    case noneComing
    /// None is under way today; this one is next.
    case notUnderWay(next: TripSummaryFacts)
    /// Several trips are under way today with none pinned, and none of them holds the asked day (D1): nothing to ask, so it is said.
    case noTripHoldsDay(RelativeDay)
}

/// What a request that needs a trip resolves to. Ambiguity is never guessed: several that fit equally give `ask`, with the candidates in
/// the order Siri lists them (at most `VoiceResolver.maxChoices`), and their names are spoken only in that follow-up (W11).
public enum TripResolution: Hashable, Sendable {
    case trip(TripPick)
    case ask([TripSummaryFacts])
    case none(VoiceEmpty)
}

/// Where the asked day falls in the chosen trip (3.3 "Which day").
public enum DayResolution: Hashable, Sendable {
    case day(index: Int, date: LocalDay)
    /// The trip has no such day: it starts later.
    case beforeTrip(starts: LocalDay)
    /// The trip has no such day: it ends (or ended) earlier.
    case afterTrip(ends: LocalDay)
}

/// Which of today's stops is next (3.3 "Which stop").
public enum NextStopResolution: Hashable, Sendable {
    case stop(UUID)
    /// Every timed stop of today is behind him.
    case doneForToday
    /// Today has stops, and none has a time to compare with now.
    case noTimes
    /// Today is not a day of the trip.
    case notADay
}

/// A distance as the cost core figures it, in BOTH units (B5 of REVIEW-TC10A): tenths of a mile and tenths of a kilometre, each worked
/// once from the exact metres by the core (`TripCosts`: miles × 10 from metres × 10000 / 1609344, kilometres × 10 from metres / 100), so
/// a kilometre figure is never a converted mile one. No spoken fact holds a distance as a bare number: the words pick the unit from the
/// request's `VoiceContext.unit`, in one place (`VoiceText`), so a figure cannot be spoken in a unit it was not worked in.
public struct VoiceDistance: Hashable, Sendable {
    public let tenthsOfMiles: Int
    public let tenthsOfKilometers: Int

    /// For a figure already worked in both units elsewhere (the find-stops core's routed detour, `Tenths`).
    public init(tenthsOfMiles: Int, tenthsOfKilometers: Int) {
        self.tenthsOfMiles = tenthsOfMiles
        self.tenthsOfKilometers = tenthsOfKilometers
    }

    /// A leg's (the drive row's); nil while it has no figure.
    public init?(_ leg: LegCosts) {
        guard let miles = leg.tenthsOfMiles, let kilometers = leg.tenthsOfKilometers else { return nil }
        self.init(tenthsOfMiles: miles, tenthsOfKilometers: kilometers)
    }

    /// The trip's (the header's Distance).
    public init?(_ totals: TripTotals) {
        guard let miles = totals.tenthsOfMiles, let kilometers = totals.tenthsOfKilometers else { return nil }
        self.init(tenthsOfMiles: miles, tenthsOfKilometers: kilometers)
    }

    /// Several legs' shown figures added in each unit (a sum of the shown leaves, never a rounded total); nil if one has none.
    public init?(adding legs: [LegCosts]) {
        let all = legs.compactMap { VoiceDistance($0) }
        guard all.count == legs.count, !legs.isEmpty else { return nil }
        self.init(tenthsOfMiles: all.reduce(0) { $0 + $1.tenthsOfMiles }, tenthsOfKilometers: all.reduce(0) { $0 + $1.tenthsOfKilometers })
    }

    /// The figure in `unit`, the one reading of it.
    func tenths(in unit: DistanceUnit) -> Int { unit == .miles ? tenthsOfMiles : tenthsOfKilometers }
}

/// A clock time as Siri says it: the instant, the zone it is read in, and whether it is an "about" time.
public struct VoiceTime: Hashable, Sendable {
    public var instant: Date
    public var zone: TimeZone
    public var isAbout: Bool

    public init(_ instant: Date, zone: TimeZone, isAbout: Bool = false) {
        self.instant = instant
        self.zone = zone
        self.isAbout = isAbout
    }
}

/// Row 1, the next move. From the schedule (not running) or from Go's snapshot (running).
public struct NextMoveFacts: Hashable, Sendable {
    /// "Leave Logan Pass by 1:45 PM" for a leave-by; "Leave Lodge at Whitefish Lake at 8:00 AM" for a day's start.
    public enum LeaveWord: Hashable, Sendable { case by, at }

    public var tripName: String
    /// Where he leaves from: the stop before the next one, or the trip's start place. nil when nothing is known of it.
    public var from: String?
    public var to: String
    public var leave: VoiceTime?
    public var leaveWord: LeaveWord
    /// The leg's shown minutes and distance (the drive row's figures), said plain whether the drive is estimated or not; an estimate adds the
    /// screen's own word, "The drive is estimated." (rule 4). A distance of zero or less is not spoken.
    public var driveMinutes: Int?
    public var distance: VoiceDistance?
    public var arrive: VoiceTime?
    /// A straight-line or offline estimate (R11-9): its figures stay plain and the answer adds "The drive is estimated."
    public var isEstimate: Bool
    /// Go says he is driving to `to` now: there is nothing to leave.
    public var onTheRoad: Bool

    public init(tripName: String, from: String?, to: String, leave: VoiceTime?, leaveWord: LeaveWord, driveMinutes: Int?, distance: VoiceDistance?,
                arrive: VoiceTime?, isEstimate: Bool, onTheRoad: Bool = false) {
        self.tripName = tripName
        self.from = from
        self.to = to
        self.leave = leave
        self.leaveWord = leaveWord
        self.driveMinutes = driveMinutes
        self.distance = distance
        self.arrive = arrive
        self.isEstimate = isEstimate
        self.onTheRoad = onTheRoad
    }
}

/// Row 2, a day's drive: the day as its Day pane has it. `schedule` is the foundation's `DayScheduleFacts` (`DayScheduleFacts.make`,
/// seam-dayfacts), `costs` the cost model's `DayCostValues` for the same day (`TripCostsModel.days[d]`), and `unit` the distance unit that
/// model works in (`TripCostsModel.unit`), the one `costs.distanceSpoken` is written in; the answer says that Distance only in the
/// request's unit (`VoiceContext.unit`, the one unit every answer reads). Every figure said is one the pane shows, read where the pane
/// reads it: the Driving (`costs.drivingSpoken`), the Distance (`costs.distanceSpoken`), the Stops pair, the Fuel pair (`costs.fuel`,
/// left out where it shows "–") and the day's flags, the fuel range warnings among them (`costs.fuelRangeFlags`, as `CostsFormat.dayPane`
/// passes them to `DayPaneFlag.forDay`).
public struct DayDriveFacts: Hashable, Sendable {
    public var day: RelativeDay
    public var schedule: DayScheduleFacts
    public var costs: DayCostValues
    public var unit: DistanceUnit

    public init(day: RelativeDay, schedule: DayScheduleFacts, costs: DayCostValues, unit: DistanceUnit) {
        self.day = day
        self.schedule = schedule
        self.costs = costs
        self.unit = unit
    }

    /// Every flag of the day, through the Day pane's one call (seam-flags): its order, its one Drives estimated note and the range
    /// warnings of `costs.fuelRangeFlags`.
    public var flags: [DayPaneFlag] { DayPaneFlag.forDay(schedule, costs, fuelRange: costs.fuelRangeFlags) }
}

/// A drive still to make, summed from the legs as shown (3.3 row 3). nil once he is there: a drive of 0 minutes is not said.
public struct RemainingDrive: Hashable, Sendable {
    /// The stop he measures from; nil is his own position along the planned line ("from here").
    public var from: String?
    public var minutes: Int
    public var distance: VoiceDistance?
    public var isEstimate: Bool

    public init(from: String?, minutes: Int, distance: VoiceDistance?, isEstimate: Bool) {
        self.from = from
        self.minutes = minutes
        self.distance = distance
        self.isEstimate = isEstimate
    }
}

/// Which night "tonight" is (3.3 "Which night", B2 of REVIEW-TC10A): a booked stay (the cost model's `bookedNights[d]`, the one rule of
/// which stay holds a night); a night before the last day that no stay covers ("No place to stay", DESIGN 2.5); or the last day's night
/// with no stay, the normal end of a trip, never flagged and never "No place to stay" (2.5, R8-1; Go's Tonight is absent there).
public enum NightResolution: Hashable, Sendable {
    case stay
    case noStay
    case tripEnds
}

/// Row 3, tonight. A spoken value: it has no field for a confirmation number, a booking link or a stay's notes, so no sentence can say
/// one (the Iter lead, 06:28Z: Siri never speaks them, in any intent, on any device). The unlocked snippet takes those from
/// `UnlockedStayDetails`, a separate value no `VoiceText` function accepts.
public struct TonightFacts: Hashable, Sendable {
    /// The stay as Siri may say it: the place, the nights, the price.
    public struct Stay: Hashable, Sendable {
        public var name: String
        /// The booking's own nights, as the cost model counts them.
        public var nights: Int
        /// The booking's whole total; nil when unpriced ("no price").
        public var totalCents: Int?

        public init(name: String, nights: Int, totalCents: Int?) {
            self.name = name
            self.nights = nights
            self.totalCents = totalCents
        }
    }

    public enum Night: Hashable, Sendable {
        case stay(Stay)
        case noStay
        case tripEnds
    }

    public var tripName: String
    public var night: Night
    /// nil once he is there, and with no drive to it.
    public var remaining: RemainingDrive?

    public init(tripName: String, night: Night, remaining: RemainingDrive?) {
        self.tripName = tripName
        self.night = night
        self.remaining = remaining
    }
}

/// Row 4, the trip summarised. `nights` is `TripCostInputs.calendarNights` (the Days pair's nights); `distance` the header's Distance
/// (`VoiceDistance(inputs.summary.totals)`), said as the header shows it, estimated drives or not. `money` is the Costs bar's own
/// Fuel, Lodging and Total, exactly as the model shows them (`[bar.fuel, bar.lodging, bar.total]` of `TripCostsModel.bar`), never the
/// core's raw totals: a pair the bar shows as "–" is left out, and a Total with no vehicle keeps its caption, "lodging only" (B1 of
/// REVIEW-TC10A). Empty with no cost store.
public struct TripTotalsFacts: Hashable, Sendable {
    public var trip: TripSummaryFacts
    public var nights: Int
    public var distance: VoiceDistance?
    public var drivingMinutes: Int?
    public var drivesEstimated: Bool
    public var money: [CostPairValue]

    public init(trip: TripSummaryFacts, nights: Int, distance: VoiceDistance?, drivingMinutes: Int?, drivesEstimated: Bool, money: [CostPairValue]) {
        self.trip = trip
        self.nights = nights
        self.distance = distance
        self.drivingMinutes = drivingMinutes
        self.drivesEstimated = drivesEstimated
        self.money = money
    }
}

/// One place Siri found for "Add a stop" (WP7's corridor for a kind, MapKit near the route for a name, or his saved places). Transient:
/// a found place's name and locality are Apple's and live only for this request (DESIGN 1.7; W3, W11).
public struct AddStopCandidate: Hashable, Sendable, Identifiable {
    /// A Place ID from Apple, or a saved place's id as text.
    public var id: String
    public var name: String
    public var locality: String?
    /// The day whose route it lies along.
    public var dayIndex: Int
    /// The minutes the place adds, the order of "least detour" (the core's `Detour.minutes`; 0 on the way).
    public var detourMinutes: Int
    /// The find-stops core's spoken figure line for the place's detour, handed in spoken (`AlongWords.figureLineSpoken(detour, unit:)`:
    /// "9 minutes more, 3.9 miles more", "about 7 minutes more", "On the way"); empty when none is handed over. Never composed here, so no
    /// distance of a difference is ever turned into words by this core (REVIEW-11 A2).
    public var figureLine: String

    public init(id: String, name: String, locality: String?, dayIndex: Int, detourMinutes: Int, figureLine: String) {
        self.id = id
        self.name = name
        self.locality = locality
        self.dayIndex = dayIndex
        self.detourMinutes = max(0, detourMinutes)
        self.figureLine = figureLine
    }
}

/// Which place "Add a stop" means.
public enum PlaceResolution: Hashable, Sendable {
    case none
    case one(AddStopCandidate)
    /// "Which Whitefish?": up to five, by least detour, then name, then id.
    case ask([AddStopCandidate])
}

/// Row 5's confirmation, before anything is written (section 5: every suggestion shows its cost first). What Siri says of the effect is the
/// find-stops core's own spoken words and nothing of this core's (REVIEW-11 A3, rule 2): `effectLines` is
/// `AlongWords.confirmationLinesSpoken(effect, dayName:, unit:)` and `effectRemarks` is `AlongWords.confirmationNotesSpoken(effect,
/// dayName:)` of the add's `InsertionEffect`, for the request's unit, handed in already spoken and said verbatim in the core's order. The
/// lines begin with the detour's figure line and the notes end with the not-a-refill sentence (`CostsText.notARefill`), so neither is
/// carried or said again here. IterFeatures cannot import IterTripAI, so the caller (TC10b) hands the two lists over; it never composes them.
/// (The names avoid "confirmation" and "notes", the words of the private stay fields, which `TripAIVoiceGuardTests` looks for in every field name.)
public struct AddStopFacts: Hashable, Sendable {
    public var placeName: String
    public var dayIndex: Int
    /// The stops it goes between; nil at the day's start or end.
    public var after: String?
    public var before: String?
    public var effectLines: [String]
    public var effectRemarks: [String]

    public init(placeName: String, dayIndex: Int, after: String?, before: String?, effectLines: [String], effectRemarks: [String]) {
        self.placeName = placeName
        self.dayIndex = dayIndex
        self.after = after
        self.before = before
        self.effectLines = effectLines
        self.effectRemarks = effectRemarks
    }
}

/// Row 6's confirmation and result, every figure the cost model's own and nothing written to get them (REVIEW-TC3E-3 S1, S2). The
/// caller (TC10b) opens the trip's model, waits at most 10 s on `ContinuousClock` until `isFindingRegionalPrice` is false, then takes:
/// `result` and `newFuelCents` from `fuelCents(withYourPrice: text)` (the reading and the builder `setYourPrice` writes from), `milli`
/// from that same reading (`yourPriceEdit(text).milli`, IterFeatures-internal), `oldFuelCents` from `fuelCents(with: store.tripCosts(tripID))`;
/// then closes it. A nil figure is one the model did not give, and is never said.
public struct GasPriceFacts: Hashable, Sendable {
    public var tripName: String
    /// The price the model read from his words; nil when it refused them.
    public var milli: Int?
    /// The trip's fuel now; nil where the bar's Fuel reads "–" (a leg on an average not yet answered, no vehicle).
    public var oldFuelCents: Int?
    /// The trip's fuel with his price; nil where Fuel would read "–", and when refused.
    public var newFuelCents: Int?
    /// The model's reading: `.saved` is confirmed first; `.invalid` is refused with its message and nothing is asked or written.
    public var result: PriceEntryResult
    /// The trip's costing vehicle is electric (`store.costingVehicle(forTrip:)?.kind == .electric`): one price per kilowatt hour and no
    /// gas price, so the answer refuses and asks nothing. The caller checks it before asking "What price per gallon?".
    public var isElectric: Bool

    public init(tripName: String, milli: Int?, oldFuelCents: Int?, newFuelCents: Int?, result: PriceEntryResult = .saved,
                isElectric: Bool = false) {
        self.tripName = tripName
        self.milli = milli
        self.oldFuelCents = oldFuelCents
        self.newFuelCents = newFuelCents
        self.result = result
        self.isElectric = isElectric
    }

    /// Whether the answer is a question to confirm (a gas price was read): only then may the intent call `requestConfirmation`.
    public var asksToConfirm: Bool { !isElectric && result == .saved && milli != nil }
}

/// The two requests that open the app (W10): plain values, no URL and no navigation type. The lead's host turns one into the window
/// request it owns.
public enum VoiceOpenRequest: Hashable, Sendable {
    case showTrip(UUID)
    /// Draft Trip, with his sentence as spoken (WP8 reads it).
    case draftTrip(sentence: String)
}

/// One row of a follow-up list ("Which trip?", "Which Whitefish?"): what Siri shows and reads for a candidate. Its words come from
/// `VoiceText`; an intent hands them to its display representation and indexes nothing (W11).
public struct VoiceChoice: Hashable, Sendable {
    public var title: String
    public var subtitle: String

    public init(title: String, subtitle: String) {
        self.title = title
        self.subtitle = subtitle
    }
}

/// One of the ten App Shortcuts: the intent it runs and its phrases, with "${applicationName}" for the app's name and "${day}" or
/// "${kind}" for a static list (W11). The table is `VoiceText.shortcuts`; TC10d declares the same phrases in its provider.
public struct VoiceShortcut: Hashable, Sendable {
    public enum Intent: String, CaseIterable, Hashable, Sendable {
        case nextMove, dayDrive, tonight, tripSummary, addStop, setGasPrice, light, saveSpot, openTrip, planTrip
    }

    public var intent: Intent
    public var phrases: [String]

    public init(_ intent: Intent, _ phrases: [String]) {
        self.intent = intent
        self.phrases = phrases
    }
}

/// The stay's private booking fields, for the snippet ONLY when the device is unlocked (the Iter lead, 06:28Z): keyed by the one list
/// both the shared trip file and Siri obey (`PrivateStayField`, IterModel), so a case added to it reaches this core as a compile error
/// (`StopCostFields.value(of:)` switches over it) and is carried here, never into a sentence. No function of `VoiceText` takes this type
/// (`TripAIVoiceGuardTests`), and no spoken facts type has a field for any case of the list, so a sentence cannot say one.
public struct UnlockedStayDetails: Hashable, Sendable {
    public private(set) var values: [PrivateStayField: String]

    /// Every field of the one list that the stay has filled, and nothing else.
    public init(_ fields: StopCostFields) {
        var values: [PrivateStayField: String] = [:]
        for field in PrivateStayField.allCases {
            if let value = fields.value(of: field), !value.isEmpty { values[field] = value }
        }
        self.values = values
    }
}

extension StopCostFields {
    /// The stay's value for one private field. Exhaustive: a case added to `PrivateStayField` does not compile here until it is mapped.
    func value(of field: PrivateStayField) -> String? {
        switch field {
        case .bookingLink: stayURL
        case .confirmation: stayConfirmation
        case .notes: stayNotes
        }
    }
}

/// What a stay's snippet is given. Locked, or where the system cannot tell (`deviceUnlocked` false or nil), the spoken facts and nothing
/// more; unlocked, the private details too. The intent (TC10c) asks the system and passes its answer; it never decides by itself.
public struct StaySnippetFacts: Hashable, Sendable {
    public var spoken: TonightFacts
    public private(set) var details: UnlockedStayDetails?

    public init(_ spoken: TonightFacts, details: UnlockedStayDetails?, deviceUnlocked: Bool?) {
        self.spoken = spoken
        self.details = deviceUnlocked == true ? details : nil
    }
}

extension TripCostsModel {
    /// The price edit a spoken price goes through (F of REVIEW-11). The Your price field of the screen clears the stored price when its
    /// text is emptied (`yourPriceEdit`, built and unchanged); a voice that heard nothing must not. An empty or blank reading is no price
    /// read and none refused: no fields to write and no price, so the answer asks again (`VoiceText.whatPricePerGallon`). Any other text
    /// is `yourPriceEdit`'s own reading.
    func spokenYourPriceEdit(_ text: String) -> (result: PriceEntryResult, fields: TripCostFields?, energy: EnergyUnit, milli: Int?) {
        var edit = yourPriceEdit(text)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            edit.result = .saved
            edit.fields = nil
            edit.milli = nil
        }
        return edit
    }
}
