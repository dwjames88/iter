import Foundation
import IterCosts
import IterModel
import IterPlan

/// Siri's resolution (WP9, brief 3.3): which trip, which day, which stop, which night and which place a request means now. Pure: every
/// "now" is a parameter, nothing is read, fetched or written, and no word is made here (the words are `VoiceText`'s). Ambiguity is never
/// guessed: where several fit and nothing says which, the answer is a question with its candidates as a value (W11).
public enum VoiceResolver {
    /// The most candidates a follow-up lists (3.3 row 5, "up to 5 matches"); the rest are not offered by voice.
    public static let maxChoices = 5

    // MARK: Which trip

    /// A request about now (rows 1, 3 and 5: the next move, tonight, a stop on today's route): the trip Go is running; else the trip
    /// whose days hold today, the pinned one among several, a question among several with none or more than one pinned; else no trip,
    /// with why (`VoiceEmpty`).
    public static func tripNow(_ trips: [TripSummaryFacts], running: UUID?, today: LocalDay) -> TripResolution {
        if let pick = runningPick(trips, running) { return .trip(pick) }
        if let dated = dated(trips, on: today) { return dated }
        return .none(empty(trips, today: today))
    }

    /// A question about a day (row 2): the trip Go is running; else the trip whose days hold the asked day; else, for a later day, the
    /// trip whose days hold today (the asked day then falls outside it) and then your next trip (3.3 rule 3); else no trip. Ours: the asked
    /// day is looked for before today, so "tomorrow" on the last day of one trip finds the trip that starts tomorrow. For today this is
    /// exactly `tripNow`.
    public static func tripForDay(_ trips: [TripSummaryFacts], running: UUID?, today: LocalDay, day: RelativeDay) -> TripResolution {
        if let pick = runningPick(trips, running) { return .trip(pick) }
        if let dated = dated(trips, on: today.adding(days: day.offset)) { return dated }
        if day.offset > 0 {
            if let dated = dated(trips, on: today) { return dated }
            if let next = upcoming(trips, today: today).first { return .trip(TripPick(trip: next, basis: .next)) }
        }
        return .none(empty(trips, today: today))
    }

    /// A request about a trip with no date (rows 4, 6 and 9: summarize, set the gas price, open): the running trip; else today's (as
    /// `tripNow`); else the one upcoming trip, or a question among the upcoming ones, soonest first; else the one past trip, or a question
    /// among the past ones, most recent first; else no trips.
    public static func tripAny(_ trips: [TripSummaryFacts], running: UUID?, today: LocalDay) -> TripResolution {
        if let pick = runningPick(trips, running) { return .trip(pick) }
        if let dated = dated(trips, on: today) { return dated }
        for group in [upcoming(trips, today: today), past(trips, today: today)] where !group.isEmpty {
            return group.count == 1 ? .trip(TripPick(trip: group[0], basis: .only)) : .ask(Array(group.prefix(maxChoices)))
        }
        return .none(.noTrips)
    }

    // MARK: Which day

    /// The asked day in the trip (3.3): its index is today + n − the start day; outside 0…dayCount−1 it is not a day of this trip.
    public static func dayIndex(_ day: RelativeDay, trip: TripSummaryFacts, today: LocalDay) -> DayResolution {
        let date = today.adding(days: day.offset)
        let index = trip.startDay.days(until: date)
        if index < 0 { return .beforeTrip(starts: trip.startDay) }
        if index >= trip.dayCount { return .afterTrip(ends: trip.endDay) }
        return .day(index: index, date: date)
    }

    // MARK: Which stop

    /// The next stop (3.3): while Go runs, its next stop; else the first of today's stops, in the scheduler's order, whose arrival (or,
    /// with none, its leave-by) is at or after now. A stop with neither time is passed over. `today` is the device's day.
    public static func nextStop(runningNext: UUID?, schedule: TripSchedule, trip: Trip, today: LocalDay, now: Date) -> NextStopResolution {
        if let runningNext { return .stop(runningNext) }
        let index = trip.startDay.days(until: today)
        guard index >= 0, index < trip.dayCount else { return .notADay }
        let dayOf = Dictionary(trip.stops.map { ($0.id, $0.dayIndex) }, uniquingKeysWith: { first, _ in first })
        let todays = schedule.stops.filter { dayOf[$0.stopID] == index }
        let timed = todays.compactMap { stop in (stop.arriveBy ?? stop.leaveBy).map { (id: stop.stopID, at: $0) } }
        if let next = timed.first(where: { $0.at >= now }) { return .stop(next.id) }
        return timed.isEmpty && !todays.isEmpty ? .noTimes : .doneForToday
    }

    // MARK: Which night

    /// Which night "tonight" is, for day `index` of a trip of `dayCount` days (3.3; DESIGN 2.5 and R8-1). `hasStay` is whether the cost
    /// model books a stay that night (`TripCostsModel.bookedNights[index] != nil`): that model alone decides which stay holds a night, the
    /// later one in the scheduler's order when two share it (R12-5, R13-10), so this repeats none of it (REVIEW-TC10A N4). A night with no
    /// stay is "No place to stay" only before the last day; the last day's is the trip's end, as Go's Tonight is absent there.
    public static func night(_ index: Int, dayCount: Int, hasStay: Bool) -> NightResolution {
        if hasStay { return .stay }
        return index >= dayCount - 1 ? .tripEnds : .noStay
    }

    // MARK: Which place

    /// The place "Add a stop" means: none, the one found, or a question among up to five, by least detour, then name, then id. A place
    /// found twice (the same id) is one candidate.
    public static func place(_ candidates: [AddStopCandidate]) -> PlaceResolution {
        var seen = Set<String>()
        let unique = candidates.filter { seen.insert($0.id).inserted }
        let ordered = unique.sorted { ($0.detour.minutes, $0.name, $0.id) < ($1.detour.minutes, $1.name, $1.id) }
        switch ordered.count {
        case 0: return .none
        case 1: return .one(ordered[0])
        default: return .ask(Array(ordered.prefix(maxChoices)))
        }
    }

    // MARK: What an addition raises

    /// The flags an addition would raise on its day (section 5: "any flag raised"), in DESIGN 2.5's order. A kind the day did not have
    /// is raised; so is each further flag of a kind it had, as a second range warning (2.5: two range warnings are two lines), taken as
    /// those not on the day before (REVIEW-TC10A N7). "Drives estimated" is a note, not a warning, and is never raised.
    public static func raised(before: [DayPaneFlag], after: [DayPaneFlag]) -> [DayPaneFlag] {
        let warnings = after.filter { $0.role != .note }
        var raised: [DayPaneFlag] = []
        for rank in Set(warnings.map(\.rank)).sorted() {
            let had = before.filter { $0.rank == rank }, has = warnings.filter { $0.rank == rank }
            let extra = has.count - had.count
            guard extra > 0 else { continue }
            let fresh = has.filter { !had.contains($0) }
            raised += fresh.count >= extra ? Array(fresh.prefix(extra)) : Array(has.suffix(extra))
        }
        return DayPaneFlag.ordered(raised)
    }

    // MARK: Orders

    /// `LibraryModel`'s upcoming trips (`LibraryModel.swift:144`): ending today or later, by start day, then name, then id.
    static func upcoming(_ trips: [TripSummaryFacts], today: LocalDay) -> [TripSummaryFacts] {
        trips.filter { $0.endDay >= today }.sorted { libraryKey($0) < libraryKey($1) }
    }

    /// `LibraryModel`'s past trips (`LibraryModel.swift:145`): ended before today, most recent first.
    static func past(_ trips: [TripSummaryFacts], today: LocalDay) -> [TripSummaryFacts] {
        trips.filter { $0.endDay < today }.sorted { libraryKey($0) > libraryKey($1) }
    }

    private static func libraryKey(_ trip: TripSummaryFacts) -> (LocalDay, String, String) {
        (trip.startDay, trip.name, trip.id.uuidString)
    }

    private static func runningPick(_ trips: [TripSummaryFacts], _ running: UUID?) -> TripPick? {
        guard let running, let trip = trips.first(where: { $0.id == running }) else { return nil }
        return TripPick(trip: trip, basis: .running)
    }

    /// The trips whose days hold `day` (3.3 rule 2): one is the trip; among several, the one pinned; otherwise a question, pinned first,
    /// then by start, name and id. nil when none holds it.
    private static func dated(_ trips: [TripSummaryFacts], on day: LocalDay) -> TripResolution? {
        let holding = trips.filter { $0.contains(day) }.sorted { a, b in
            a.isPinned != b.isPinned ? a.isPinned : libraryKey(a) < libraryKey(b)
        }
        guard let first = holding.first else { return nil }
        if holding.count == 1 { return .trip(TripPick(trip: first, basis: .dated)) }
        let pinned = holding.filter(\.isPinned)
        if pinned.count == 1 { return .trip(TripPick(trip: pinned[0], basis: .dated)) }
        return .ask(Array(holding.prefix(maxChoices)))
    }

    private static func empty(_ trips: [TripSummaryFacts], today: LocalDay) -> VoiceEmpty {
        if trips.isEmpty { return .noTrips }
        if let next = upcoming(trips, today: today).first { return .notUnderWay(next: next) }
        return .noneComing
    }
}
