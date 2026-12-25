import IterDiscovery
import IterModel

/// A found place with where it lies and what it costs: what Results shows one row from. Transient: it holds a place from Apple,
/// so it is never `Codable` (DESIGN 1.7).
public struct AlongRow: Hashable, Sendable, Identifiable {
    public var candidate: AlongCandidate
    public var facts: AlongFacts
    /// The row's figure: what the split adds (`facts.estimate`) until its add is worked out against the day, then the figure its
    /// confirmation states (`figured(by:)`). Least Detour orders by it.
    public var detour: Detour
    /// The detour's own seconds, unrounded: the split's (`facts.addedSeconds`), then its effect's (the routed drives' once both
    /// have answered). Least Detour's second key.
    public var detourSeconds: Double

    public init(candidate: AlongCandidate, facts: AlongFacts, detour: Detour? = nil) {
        self.candidate = candidate
        self.facts = facts
        self.detour = detour ?? facts.estimate
        self.detourSeconds = facts.addedSeconds
    }

    public var id: String { candidate.id }

    /// The row with the figure its Add confirmation states: the change its add makes to the day's shown driving, from
    /// `Insertion.effect(adding:…)`, for every chip (a Viewpoints or Photo Spots row is timed by its place's default light window).
    /// With no effect (the drive is gone, or no such window that day) the row keeps what the split adds.
    public func figured(by effect: InsertionEffect?) -> AlongRow {
        guard let effect else { return self }
        var row = self
        row.detour = effect.outcome.figures.detour
        row.detourSeconds = effect.outcome.figures.detourSeconds
        return row
    }

    /// Whether the detour as shown is over his limit. nil: no limit.
    public func isOver(maxDetourMinutes: Int?) -> Bool {
        maxDetourMinutes.map { detour.shownMinutes > $0 } ?? false
    }

    /// In order: one entry per place (`AlongDedupe.merge`), then where each lies (`AlongFacts.make`,
    /// dropping any beyond the half-width), then the places already in the trip, counted for the foot. The rows keep the order in
    /// which their places first arrived; `AlongRanker.rank` orders them.
    public static func rows(from candidates: [AlongCandidate], route: RouteLine, trip: Trip, start: Place?) -> (rows: [AlongRow], inTrip: Int) {
        let placed = AlongDedupe.merge(candidates).compactMap { candidate in
            AlongFacts.make(candidate, route: route).map { AlongRow(candidate: candidate, facts: $0) }
        }
        let (kept, inTrip) = AlongDedupe.excludingStops(placed.map(\.candidate), trip: trip, start: start)
        let keptIDs = Set(kept.map(\.id))
        return (placed.filter { keptIDs.contains($0.id) }, inTrip)
    }
}

/// The Sort menu along a route, in its order (DESIGN 2.3, Results along a route): Least Detour (the default), Route Order, Best
/// Light. Whichever he picks, the order is set once; a figure or a score that changes later moves no row, it makes the order stale
/// (Sort Now).
public enum AlongOrder: Hashable, Sendable, CaseIterable {
    /// The minutes each row shows, ascending (an "On the way" row by the minutes computed, zero or less), then the detour's own
    /// seconds (the split's, or the routed drives' once both have answered), then along-route position, then name, so the order never
    /// contradicts a printed figure.
    case leastDetour
    /// Where the place lies along the route (its nearest point's distance along the whole line), the first first; then the minutes
    /// it shows, then name.
    case routeOrder
    /// The light score Results gives the place on the window it scores every row on, highest first, as Find's Best Light orders its
    /// rows; a row with no score (or one that is not a finite number) comes after every row with one; ties go in Least Detour's
    /// order (the detour standing where Find's drive stands).
    case bestLight

    /// The order a search along a route opens in.
    public static let defaultOrder = AlongOrder.leastDetour
}

/// The rows to show and how many there were.
public struct AlongRanking: Hashable, Sendable {
    public var rows: [AlongRow]
    /// Every row before the cap: the foot's "Showing 8 of 23".
    public var total: Int
    public var isCapped: Bool { rows.count < total }
}

/// Order, cap and spread.
public enum AlongRanker {
    /// Never more rows than this, whatever the preference.
    public static let maximumRows = 20
    /// Two rows of a kind within this distance along the route are enough until the rest are placed.
    public static let spreadMeters = 40_000
    public static let perKindInSpread = 2

    /// Drops every row over his detour limit (`maxDetourMinutes`, the sentence's "within 10 minutes"; nil is none), sorts the rest,
    /// then walks them and skips a row when `perKindInSpread` rows of its kind (`primaryKind`) are already taken within
    /// ±`spreadMeters` along the route; the places left under the cap are filled from the skipped rows in order. The rows shown are
    /// in the sort's order. `cap` is clamped to 0…20 (min(20, `preferences.resultCap`)). `total` counts the rows within the limit.
    /// `lightScores` are Results' scores by row id, read only by Best Light; a row missing from them has no score.
    public static func rank(_ rows: [AlongRow], order: AlongOrder, cap: Int, maxDetourMinutes: Int?,
                            lightScores: [AlongRow.ID: Double] = [:]) -> AlongRanking {
        let limit = min(maximumRows, max(0, cap))
        let within = rows.filter { !$0.isOver(maxDetourMinutes: maxDetourMinutes) }
        let sorted = within.sorted { precedes($0, $1, order: order, scores: lightScores) }
        var taken: [AlongRow] = []
        var skipped: [AlongRow] = []
        for row in sorted where taken.count < limit {
            let crowd = taken.filter {
                $0.candidate.primaryKind == row.candidate.primaryKind && abs($0.facts.alongMeters - row.facts.alongMeters) <= spreadMeters
            }
            if crowd.count >= perKindInSpread { skipped.append(row) } else { taken.append(row) }
        }
        for row in skipped where taken.count < limit { taken.append(row) }
        return AlongRanking(rows: taken.sorted { precedes($0, $1, order: order, scores: lightScores) }, total: within.count)
    }

    /// The order is set once: a routed detour that lands later moves no row, it only makes the shown order stale
    /// (Results' Sort Now). True when ranking `rows` now would show different rows or a different order from `shown`.
    /// A row shown before its routed detour landed over the limit stays where it is, marked (`AlongRow.isOver`,
    /// `AlongWords.overDetourLimit`), and the order becomes stale.
    public static func isStale(shown: [AlongRow.ID], rows: [AlongRow], order: AlongOrder, cap: Int, maxDetourMinutes: Int?,
                               lightScores: [AlongRow.ID: Double] = [:]) -> Bool {
        rank(rows, order: order, cap: cap, maxDetourMinutes: maxDetourMinutes, lightScores: lightScores).rows.map(\.id) != shown
    }

    static func precedes(_ a: AlongRow, _ b: AlongRow, order: AlongOrder, scores: [AlongRow.ID: Double] = [:]) -> Bool {
        let minutes = (a.detour.shownMinutes, b.detour.shownMinutes)
        let along = (a.facts.alongMeters, b.facts.alongMeters)
        switch order {
        case .leastDetour:
            if a.detour.minutes != b.detour.minutes { return a.detour.minutes < b.detour.minutes }
            if a.detourSeconds != b.detourSeconds { return a.detourSeconds < b.detourSeconds }
            if along.0 != along.1 { return along.0 < along.1 }
        case .routeOrder:
            if along.0 != along.1 { return along.0 < along.1 }
            if minutes.0 != minutes.1 { return minutes.0 < minutes.1 }
        case .bestLight:
            // A score that is not a finite number is no score.
            let score = (scores[a.id].flatMap { $0.isFinite ? $0 : nil }, scores[b.id].flatMap { $0.isFinite ? $0 : nil })
            if score.0 != score.1 {
                guard let x = score.0 else { return false }
                guard let y = score.1 else { return true }
                return x > y
            }
            return precedes(a, b, order: .leastDetour)
        }
        let names = (DiscoveryNames.normalise(a.candidate.name), DiscoveryNames.normalise(b.candidate.name))
        if names.0 != names.1 { return names.0 < names.1 }
        return a.id < b.id
    }
}
