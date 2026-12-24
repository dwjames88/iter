import Foundation
import IterAI
import IterModel

// What his sentence says, read by the floor (`BasicTripSentenceParser`) or by the on-device model and then checked
// (`TripSentenceValidator`). Every type in this file lives in memory for the Draft sheet and is never stored, encoded,
// exported or indexed; none can be written, on purpose, and a test fails if one gains a coding conformance. They hold his
// words only: no coordinate and nothing from Apple Maps or a geocoder. A place here is his text; the map is asked later, and
// a draft is not a trip until Create Trip.

/// A value read from his sentence, with the words it came from and how it was read.
public struct Read<Value: Hashable & Sendable>: Hashable, Sendable {
    public var value: Value
    /// The words of his sentence it came from, a range of `TripReading.text`; nil only for a value he did not write.
    public var words: Range<String.Index>?
    public var basis: ReadBasis

    /// One basis type for every `Read`, so a basis can move between values (`Read<String>.Basis` is `ReadBasis`).
    public typealias Basis = ReadBasis

    public init(_ value: Value, words: Range<String.Index>?, basis: ReadBasis = .fromWords(.asWritten)) {
        self.value = value
        self.words = words
        self.basis = basis
    }

    /// Where the value came from, as the Draft shows it under the value: from his words, or assumed.
    public var origin: ReadOrigin { basis.origin }
}

/// Where a value came from. No reading of his words is ever certain: every value he wrote is from his words (the floor's or
/// the model's reading), shown with Change; only a value he did not write is assumed. The Draft shows only `origin`.
public enum ReadBasis: Hashable, Sendable {
    /// The floor's reading of his words: the only candidate for its field in his sentence, or a place or vehicle.
    case fromWords(WordsNote)
    /// The model's reading of his words, every word of it his: a field the floor left empty, or a further stop on the way.
    /// It never replaces a reading of the floor's.
    case readByModel
    /// A value he did not write: a default the draft filled in, or a dispute's default.
    case assumed(DraftAssumption)

    /// The two origins the Draft shows.
    public var origin: ReadOrigin {
        switch self {
        case .fromWords, .readByModel: .fromYourWords
        case .assumed: .assumed
        }
    }
}

/// The line under a draft's value: "From your words" or "Assumed". Every value row carries Change whatever its origin.
public enum ReadOrigin: Hashable, Sendable {
    case fromYourWords
    case assumed
}

/// How a value was taken from his words. Some have a short detail line (`TripSentenceWords.wordsNote`).
public enum WordsNote: Hashable, Sendable {
    /// As he wrote it ("3 days", "hotels under $200", "leaving June 12, 2027", "no more than 6 hours a day").
    case asWritten
    /// A place or a vehicle: open words, which only the map or his Garage can settle.
    case openClass
    /// One word at a sentence's start read as where he starts ("Seattle to Portland"): its capital proves nothing. If it does
    /// not resolve on the map it is shown as not understood and the saved start is used.
    case originAtSentenceStart
    /// "4 nights" read as 5 days.
    case daysFromNights(nights: Int, days: Int)
    /// "a couple of days" read as 2 days.
    case coupleOfDays
    /// "a couple of nights" read as 3 days.
    case coupleOfNights
    /// "blue hour" with no morning or evening word: the evening one.
    case eveningBlueHour
    /// "golden hour" with no morning or evening word: the evening one.
    case eveningGoldenHour
    /// A date his words leave open (no year, a weekday, "this weekend", "the 12th", no start word): the day it was read as;
    /// also a day counted from his other dates.
    case openDate(LocalDay)
    /// A count from his first and last days.
    case fromDates
    /// No count in his words, and a wish of his names a later day than the driving needs: the days to include it.
    case daysForNamedDay(days: Int)
}

/// A value he did not write. Each has its words (`TripSentenceWords.assumption`).
public enum DraftAssumption: Hashable, Sendable {
    /// No day count given: the days the driving needs at the limit, ⌈T ÷ (0.9·L)⌉.
    case daysFromDriving(days: Int, drivingMinutes: Int, limitMinutes: Int?)
    /// The pace: the trip's driving limit when his words gave none; nil minutes for No limit.
    case pace(limitMinutes: Int?)
    /// Of several places by that name, the one nearest `to` was taken.
    case nearest(to: String)
    /// A default the draft filled in for a field his words did not give (the start date, the vehicle).
    case draftDefault
    /// His words gave two readings for this field (`TripReading.disputes`): the default is used until he picks one.
    case disputeDefault
}

/// A vehicle of his Garage as the reader may match it: its id and the name he gave it. Passed in by the model layer.
public struct GarageName: Hashable, Sendable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

/// "Today" for date words: the caller's clock reading, the device's zone and calendar. Nothing in this target reads a clock.
public struct DateContext: Hashable, Sendable {
    public var now: Date
    public var timeZone: TimeZone
    /// Its `firstWeekday` decides "next week"; dates themselves are Gregorian (`LocalDay`).
    public var calendar: Calendar

    public init(now: Date, timeZone: TimeZone, calendar: Calendar) {
        self.now = now
        self.timeZone = timeZone
        self.calendar = calendar
    }

    public var today: LocalDay { LocalDay(now, in: timeZone) }

    /// The same zone and calendar, with "today" moved to `day`: an open last day is read on or after the start.
    func startingOn(_ day: LocalDay) -> DateContext {
        DateContext(now: day.noon(in: timeZone), timeZone: timeZone, calendar: calendar)
    }
}

/// The lodging he asked for. Raw values are the model's choices (not words he sees).
public enum LodgingKind: String, CaseIterable, Hashable, Sendable {
    case hotel, motel, campground, rvPark
}

/// What he wants to see on the way. Raw values are the model's choices. Interests may add suggestions, never stops.
public enum Interest: String, CaseIterable, Hashable, Sendable {
    case photo, sights, food, parks, scenicDrives
}

/// Who read the sentence. The label is `TripSentenceWords.reader(_:)`, as Find's search says who read a search.
public enum Reader: Hashable, Sendable {
    case model
    /// The model was unavailable (`reason`), or failed or timed out (nil).
    case basic(reason: AIUnavailableReason?)
    /// No model was given at all.
    case basicNoModel
}

/// A day he named for a wish.
public enum DayRef: Hashable, Sendable {
    /// 1-based, as he said it: "day 2", "the second morning".
    case day(Int)
    /// Calendar numbering, 1 = Sunday … 7 = Saturday: "on Saturday".
    case weekday(Int)
    /// "the last day".
    case last
}

/// Light he wants at a place: "sunrise at Logan Pass on day two".
public struct WishReading: Hashable, Sendable {
    public var window: Read<LightWindowKind>
    public var place: Read<String>
    public var day: Read<DayRef>?

    public init(window: Read<LightWindowKind>, place: Read<String>, day: Read<DayRef>?) {
        self.window = window
        self.place = place
        self.day = day
    }
}

/// The vehicle his words name, matched against his Garage's names only.
public enum VehicleReading: Hashable, Sendable {
    case matched(Read<UUID>)
    /// "in my Subaru" with no Subaru in his Garage: the trip keeps his default vehicle.
    case notInGarage(words: Range<String.Index>)
    /// "in our Toyota" with two Toyotas: he chooses on the Draft.
    case several(words: Range<String.Index>, ids: [UUID])
}

/// A field of the draft, for notes, disputes and what the model said that was left out.
public enum DraftField: Hashable, Sendable, CaseIterable {
    case origin, destination, via, days, startDate, endDate, wish, vehicle, budget, drivingLimit, lodging, interests, returnToStart
}

/// His words gave two (or more) readings for one field ("3 days … 5 days total", "June 12 or June 13", "in my Camry or my
/// Tacoma", "Great Falls to Glacier, a gift from Dad", "on day 2, or day 3"). Neither is used: the field takes its default
/// and reads "Assumed", and the row offers each candidate by name as a one-tap choice beside Change.
public struct Dispute: Hashable, Sendable {
    public var field: DraftField
    /// For a wish's day: which wish (an index of `TripReading.wishes`); nil for every other field.
    public var wish: Int?
    /// In his order, each with his words.
    public var candidates: [Read<DisputeValue>]

    public init(field: DraftField, wish: Int? = nil, candidates: [Read<DisputeValue>]) {
        self.field = field
        self.wish = wish
        self.candidates = candidates
    }

    /// The Draft's order: by field (origin, destination, days, start, end, budget, limit, vehicle, wish), then by wish.
    static func inDraftOrder(_ a: Dispute, _ b: Dispute) -> Bool {
        let order: [DraftField] = [.origin, .destination, .days, .startDate, .endDate, .budget, .drivingLimit, .vehicle, .wish]
        let x = order.firstIndex(of: a.field) ?? order.count, y = order.firstIndex(of: b.field) ?? order.count
        return x != y ? x < y : (a.wish ?? 0) < (b.wish ?? 0)
    }
}

/// One candidate of a dispute.
public enum DisputeValue: Hashable, Sendable {
    case days(Int)
    case date(LocalDay)
    case cents(Int)
    case minutes(Int)
    case vehicle(UUID)
    /// Vehicle words of his that are not one Garage vehicle: several fit (`ids`), or none does (`ids` empty).
    case vehicleWords(String, ids: [UUID])
    case place(String)
    /// A wish's day.
    case day(DayRef)
}

/// What blocks Create Trip until it is resolved.
public enum DraftProblem: Hashable, Sendable {
    /// "Day 5 is not in a 3-day trip".
    case dayBeyondTrip(day: Int, dayCount: Int)
    /// "on Saturday" in a trip with no Saturday.
    case weekdayNotInTrip(weekday: Int)
    /// "Logan Pass on Day 2 comes after Glacier on Day 1": `place` is earlier on the route than `before` but on a later day.
    case outOfRouteOrder(place: String, day: Int, before: String, beforeDay: Int)
    /// With no count given, the driving needs more days than a trip holds.
    case tooMuchDriving(days: Int, limitMinutes: Int)
    /// The map found nothing for his words.
    case placeNotFound(String)
    /// Several places by that name and nothing resolved to choose by.
    case placeAmbiguous(String)
    /// The Draft's count and his last day disagree (after he changed one of them): he chooses.
    case datesDisagree(dayCount: Int, datesDayCount: Int)
}

/// Something read that he should know about; never blocks.
public enum ReadingNote: Hashable, Sendable {
    /// A figure outside its range is left out, never clamped: "90 days", "$9,000 a night", "20 hours a day".
    case outOfRange(DraftField, words: Range<String.Index>)
    /// More places on the way, or more wishes, than a draft holds: the first `kept` were read.
    case tooMany(DraftField, kept: Int)
    /// A figure he gave that the draft does not take: a total ("$600 for 3 nights", "200 dollars total", "a budget of
    /// $2,000"), never divided or guessed into a nightly budget.
    case notUsed(DraftField, words: Range<String.Index>)
}

/// Something the model said that his words do not support, shown so nothing is dropped silently.
public struct ModelDrop: Hashable, Sendable {
    public var field: DraftField
    public var said: DroppedValue
    public var reason: Reason

    public enum Reason: Hashable, Sendable {
        /// The text or number is not in his sentence, or it adds a word he did not write.
        case notInYourWords
        /// His words read this field otherwise, and his reading stands; the floor's value when it is one value.
        case differsFromYourWords(DroppedValue?)
        /// The date words are his, but they are not a date Iter can read.
        case notADate
        /// The model asked for light his words never mention.
        case noLightInYourWords
        /// The figure is his, but outside what a draft holds.
        case outOfRange
        /// The model kept part of a longer name of his ("Yellowstone" of "West Yellowstone").
        case partOfALongerName
        /// The model's vehicle words name no vehicle: a year or a trim alone ("2023", "SE").
        case notAVehicleName
        /// The model's nightly budget is a total in his words ("$600 for 3 nights").
        case aTotal
        /// His words say not to ("avoid Missoula", "no hotels").
        case negatedInYourWords
        /// His words name it, but not as the vehicle he is taking ("the Camry please", "3 days in the Sierra").
        case notSaidAsAVehicle
    }

    public init(field: DraftField, said: DroppedValue, reason: Reason) {
        self.field = field
        self.said = said
        self.reason = reason
    }
}

/// A value as the words file shows it in a drop.
public enum DroppedValue: Hashable, Sendable {
    case text(String)
    case days(Int)
    case nights(Int)
    case dayNumber(Int)
    case dollars(Int)
    case cents(Int)
    case hours(Int)
    case minutes(Int)
    case lodging(LodgingKind)
    case interest(Interest)
    case returnTrip
    case light(place: String)
    case startDay(LocalDay)
}

/// His sentence, read.
public struct TripReading: Hashable, Sendable {
    /// His sentence exactly; every `words` range indexes it.
    public let text: String
    public var origin: Read<String>?
    public var destination: Read<String>?
    /// In his order, at most `maxVia`.
    public var via: [Read<String>]
    /// Within `dayCountRange`.
    public var dayCount: Read<Int>?
    public var startDay: Read<LocalDay>?
    /// His last day, when he gave one ("returning June 15", "June 12 to 15"); with a start it gives the count.
    public var endDay: Read<LocalDay>?
    /// At most `maxWishes`.
    public var wishes: [WishReading]
    public var vehicle: VehicleReading?
    /// 100…500,000 cents ($1.00 to $5,000.00 a night).
    public var nightlyBudgetCents: Read<Int>?
    public var lodgingKinds: [LodgingKind]
    /// 60…960 in whole hours here (the driving limit's half hours hold them all).
    public var drivingLimitMinutes: Read<Int>?
    public var returnToStart: Read<Bool>?
    public var interests: [Interest]
    /// Fields his words gave two readings for; each such field is nil here.
    public var disputes: [Dispute]
    /// His words nobody understood, shown.
    public var unread: [Range<String.Index>]
    public var notes: [ReadingNote]
    /// What the model said that his words do not support, shown; at most `maxDrops`, the rest counted.
    public var droppedFromModel: [ModelDrop]
    /// How many more the model said that were left out, past `maxDrops`.
    public var droppedFromModelOmitted: Int = 0
    public var reader: Reader
    /// Blocks Create while any is open. Computed with this reading's own count and start; call `openProblems(dayCount:startDay:)`
    /// again when the Draft changes them.
    public var problems: [DraftProblem]

    public static let maxVia = 8
    public static let maxWishes = 6
    /// The one day range of a trip (Trip Settings' Days: 1 to 60). The reader, the schema, the validator, the
    /// splitter and every line that states the range read it from here.
    public static let dayCountRange = 1...60
    /// Nights are days less one: derived, never written separately.
    public static let nightCountRange = (dayCountRange.lowerBound - 1)...(dayCountRange.upperBound - 1)
    public static let budgetCentsRange = 100...500_000
    public static let drivingLimitRange = 60...960
    /// At most this many of the model's left-out values are listed, each text cut at his sentence's length.
    public static let maxDrops = 8
    public static let dropTextLimit = 60

    public init(text: String, reader: Reader = .basic(reason: nil)) {
        self.text = text
        via = []
        wishes = []
        lodgingKinds = []
        interests = []
        disputes = []
        unread = []
        notes = []
        droppedFromModel = []
        self.reader = reader
        problems = []
    }

    /// The words of `range` exactly as he wrote them.
    public func words(_ range: Range<String.Index>) -> String { String(text[range]) }

    public var unreadWords: [String] { unread.map { words($0) } }

    /// The vehicle chosen by his words, when exactly one of his Garage's matched.
    public var vehicleID: Read<UUID>? { if case .matched(let read) = vehicle { read } else { nil } }

    public var returns: Bool { returnToStart?.value ?? false }

    /// The dispute for `field`, if his words gave it two readings.
    public func dispute(_ field: DraftField) -> Dispute? { disputes.first { $0.field == field && $0.wish == nil } }

    /// The dispute over wish `index`'s day, if his words gave it two.
    public func wishDispute(_ index: Int) -> Dispute? { disputes.first { $0.field == .wish && $0.wish == index } }

    /// Nothing at all was read.
    public var readsNothing: Bool {
        origin == nil && destination == nil && via.isEmpty && dayCount == nil && startDay == nil && endDay == nil && wishes.isEmpty
            && vehicle == nil && nightlyBudgetCents == nil && lodgingKinds.isEmpty && drivingLimitMinutes == nil && returnToStart == nil
            && interests.isEmpty && disputes.isEmpty
    }

    /// New Trip shows "Iter could not read all of that on this device. Fill in the rest below." when words remain unread or no
    /// destination was found, whoever read the sentence.
    public var couldNotReadAll: Bool {
        !unread.isEmpty || destination == nil
    }

    public var blocksCreate: Bool { !problems.isEmpty }

    /// The 0-based day `ref` names in a trip of `dayCount` days from `startDay`; nil when it names none of its days or the
    /// trip's count or start is not known yet.
    public static func dayIndex(_ ref: DayRef, dayCount: Int?, startDay: LocalDay?) -> Int? {
        switch ref {
        case .day(let n):
            guard n >= 1, let dayCount, n <= dayCount else { return nil }
            return n - 1
        case .last:
            return dayCount.map { $0 - 1 }
        case .weekday(let weekday):
            guard let startDay, let dayCount else { return nil }
            return (0..<dayCount).first { DateWords.weekday(of: startDay.adding(days: $0)) == weekday }
        }
    }

    /// The problems of this reading's wishes and dates, against a count and start (the reading's own, or the Draft's after a
    /// change).
    public func openProblems(dayCount: Int?, startDay: LocalDay?) -> [DraftProblem] {
        var out: [DraftProblem] = []
        for wish in wishes {
            guard let ref = wish.day?.value else { continue }
            switch ref {
            case .day(let n):
                if let dayCount, n > dayCount { out.append(.dayBeyondTrip(day: n, dayCount: dayCount)) }
            case .weekday(let weekday):
                if startDay != nil, dayCount != nil, Self.dayIndex(ref, dayCount: dayCount, startDay: startDay) == nil {
                    out.append(.weekdayNotInTrip(weekday: weekday))
                }
            case .last:
                break
            }
        }
        if let last = endDay?.value, let startDay, let dayCount {
            let fromDates = startDay.days(until: last) + 1
            if fromDates != dayCount { out.append(.datesDisagree(dayCount: dayCount, datesDayCount: fromDates)) }
        }
        return out
    }

    /// His dates and his count made one. A start and a last day give the count (`WordsNote.fromDates`), and a
    /// count of his that disagrees with them is a dispute; dates that cannot be one trip give no last day, and its words are
    /// shown. A last day and a count give the start, counted back, never before `today`.
    mutating func reconcileDates(today: LocalDay) {
        guard let last = endDay else { return }
        if let start = startDay {
            let days = start.value.days(until: last.value) + 1
            guard Self.dayCountRange.contains(days) else {
                endDay = nil
                if let words = last.words, !unread.contains(words) {
                    unread.append(words)
                    unread.sort { $0.lowerBound < $1.lowerBound }
                }
                return
            }
            let lower = [start.words?.lowerBound, last.words?.lowerBound].compactMap { $0 }.min()
            let upper = [start.words?.upperBound, last.words?.upperBound].compactMap { $0 }.max()
            let datesWords = lower.flatMap { l in upper.map { l..<$0 } }
            if let count = dayCount, count.value != days, dispute(.days) == nil {
                disputes.append(Dispute(field: .days, candidates: [
                    Read(.days(count.value), words: count.words, basis: count.basis),
                    Read(.days(days), words: datesWords, basis: .fromWords(.fromDates)),
                ]))
                disputes.sort(by: Dispute.inDraftOrder)
                dayCount = nil
                return
            }
            guard dayCount == nil, dispute(.days) == nil else { return }
            dayCount = Read(days, words: datesWords, basis: .fromWords(.fromDates))
        } else if let count = dayCount, dispute(.startDate) == nil {
            let start = last.value.adding(days: -(count.value - 1))
            guard start >= today else { return }
            startDay = Read(start, words: last.words, basis: .fromWords(.openDate(start)))
        }
    }

    /// `problems` recomputed from this reading's own count and start.
    mutating func refreshProblems() {
        problems = openProblems(dayCount: dayCount?.value, startDay: startDay?.value)
    }
}

// MARK: The draft's rows

/// One row of the draft. Every value the reader can set reaches the trip through a row: its value (nil when the draft shows
/// its default), where it came from, and, for a dispute, the candidates he can choose by name. Every row carries Change.
public struct DraftRow: Hashable, Sendable {
    public var field: DraftField
    /// For a stop on the way or a wish: its index in `TripReading.via` or `.wishes`; nil for a field with one row.
    public var index: Int?
    public var value: DraftRowValue?
    /// "From your words" for a value read from his words; "Assumed" for a default, a dispute's included.
    public var origin: ReadOrigin
    /// A dispute's candidates, in his order; empty when his words gave one answer or none.
    public var candidates: [Read<DisputeValue>]
    /// His words for the value, when it has them.
    public var words: Range<String.Index>?
}

/// A row's value, as read.
public enum DraftRowValue: Hashable, Sendable {
    case place(String)
    case days(Int)
    case date(LocalDay)
    case wish(WishReading)
    case vehicle(VehicleReading)
    case cents(Int)
    case minutes(Int)
    case lodging([LodgingKind])
    case interests([Interest])
    case returns(Bool)
}

extension TripReading {
    /// Every row of the draft, in the sheet's order: one for each field, one for each stop on the way and one for each wish.
    /// The Draft renders this list and nothing else from the reading; a field added to `DraftField` does not compile here
    /// until it has its row.
    public var rows: [DraftRow] {
        DraftField.allCases.flatMap { field -> [DraftRow] in
            switch field {
            case .origin: [row(field, origin.map { Read(.place($0.value), words: $0.words, basis: $0.basis) })]
            case .destination: [row(field, destination.map { Read(.place($0.value), words: $0.words, basis: $0.basis) })]
            case .via:
                via.indices.map { i in row(field, Read(.place(via[i].value), words: via[i].words, basis: via[i].basis), index: i) }
            case .days: [row(field, dayCount.map { Read(.days($0.value), words: $0.words, basis: $0.basis) })]
            case .startDate: [row(field, startDay.map { Read(.date($0.value), words: $0.words, basis: $0.basis) })]
            case .endDate: [row(field, endDay.map { Read(.date($0.value), words: $0.words, basis: $0.basis) })]
            case .wish:
                wishes.indices.map { i in
                    row(field, Read(.wish(wishes[i]), words: wishes[i].place.words, basis: wishes[i].place.basis), index: i)
                }
            case .vehicle: [row(field, vehicle.map { v in Read(.vehicle(v), words: Self.words(of: v), basis: Self.basis(of: v)) })]
            case .budget: [row(field, nightlyBudgetCents.map { Read(.cents($0.value), words: $0.words, basis: $0.basis) })]
            case .drivingLimit: [row(field, drivingLimitMinutes.map { Read(.minutes($0.value), words: $0.words, basis: $0.basis) })]
            case .lodging: [row(field, lodgingKinds.isEmpty ? nil : Read(.lodging(lodgingKinds), words: nil))]
            case .interests: [row(field, interests.isEmpty ? nil : Read(.interests(interests), words: nil))]
            case .returnToStart: [row(field, returnToStart.map { Read(.returns($0.value), words: $0.words, basis: $0.basis) })]
            }
        }
    }

    private func row(_ field: DraftField, _ read: Read<DraftRowValue>?, index: Int? = nil) -> DraftRow {
        let disputed = field == .wish ? index.flatMap { wishDispute($0) } : self.dispute(field)
        guard let read else {
            return DraftRow(field: field, index: index, value: nil, origin: .assumed, candidates: disputed?.candidates ?? [], words: nil)
        }
        return DraftRow(field: field, index: index, value: read.value, origin: read.origin, candidates: disputed?.candidates ?? [],
                        words: read.words)
    }

    private static func words(of vehicle: VehicleReading) -> Range<String.Index>? {
        switch vehicle {
        case .matched(let read): read.words
        case .notInGarage(let words), .several(let words, _): words
        }
    }

    private static func basis(of vehicle: VehicleReading) -> ReadBasis {
        if case .matched(let read) = vehicle { return read.basis }
        return .fromWords(.openClass)
    }
}
