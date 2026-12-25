import IterModel

// Spreads the driving over his days, and moves a night to the light he asked for. Pure.
//
// Arithmetic, all in integers: each leg's seconds are rounded once to whole seconds (half away from zero; a negative or
// non-finite figure counts 0), and every later figure is exact or rounded half up once, named where it happens. The one
// floating-point value out is `NightPoint.fraction`, a position along a leg for the geometry; it decides nothing he reads.
//
// Positions are counted in HALF days: the trip's start is 0 and its end 2D. A night falls at an even position: night b
// (after day b-1) sits at 2b. A wish anchors a position: a morning wish on day d at 2d (the night before it is AT the wish
// place), an evening or night wish on day d at 2d+2 (the night after it is there), and a wish whose night must not move (no
// lodging near it) at 2d+1, inside its day. Between two anchors in route order, the nights not held by an anchor fall at
// equal fractions of that stretch's driving TIME. With no wish anchored, 36,000 s over 3 days puts the nights at 12,000 s
// and 24,000 s.
//
// One night, one place: two wishes that want the same night at different places are decided once. A
// sunrise earlier on the route than a sunset it shares a night with is out of route order (a problem); a sunset then a later
// sunrise gives the night to the sunrise and lists the sunset as seen with its night elsewhere; the same light twice
// keeps the first on the route and lists the other as not planned. A sunrise on Day 1 away from the start, or a sunset on
// the last day before the end, cannot pull a night: it sits inside its day and is listed. Nothing is dropped silently.

/// A wish's place on the route, for the splitter.
public struct DayAnchor: Hashable, Sendable {
    /// The caller's number for the wish (its index among the reading's wishes): `SplitPlan.wishDays` is keyed by it.
    public var id: Int
    /// His words for the place, for a problem's words.
    public var place: String
    /// 0 is the start of leg 0; k is the end of leg k-1.
    public var point: Int
    public var day: AnchorDay
    public var window: LightWindowKind
    /// False after the Draft found no lodging within 30 km of the wish place: the night stays where equal fractions put it.
    public var pullsNight: Bool

    public init(id: Int, place: String, point: Int, day: AnchorDay, window: LightWindowKind, pullsNight: Bool = true) {
        self.id = id
        self.place = place
        self.point = point
        self.day = day
        self.window = window
        self.pullsNight = pullsNight
    }
}

public enum AnchorDay: Hashable, Sendable {
    /// 0-based.
    case index(Int)
    /// "the last day": known once the count is.
    case last
    /// He named no day: a pulling wish takes the night nearest it.
    case free
}

/// The days, and where each night falls. Transient: derived from route lines, never stored, and not `Codable`.
public struct SplitPlan: Hashable, Sendable {
    public var dayCount: Int
    /// Set when he gave no count: the driving's days, shown "Assumed: 2 days …", or the days a wish of his names, shown
    /// "From your words" ("3 days, to include Day 3").
    public var dayCountBasis: ReadBasis?
    /// The legs' rounded seconds, summed.
    public var totalSeconds: Int
    /// `dayCount - 1` of them, in order; none when there are no legs.
    public var nights: [NightPoint]
    /// The 0-based day of each wish, by `DayAnchor.id`.
    public var wishDays: [Int: Int]
    public var warning: SplitWarning?
    public var problems: [DraftProblem]
    /// Wishes whose night could not be at their place: each is listed beside its day, never dropped silently.
    public var notHeld: [NotHeldWish]
}

/// A wish whose night is not at its place, and why. The wish keeps its day.
public struct NotHeldWish: Hashable, Sendable {
    public var id: Int
    public var place: String
    public var window: LightWindowKind
    /// 0-based.
    public var day: Int
    public var reason: Reason

    public enum Reason: Hashable, Sendable {
        /// A sunrise on Day 1 away from the start: there is no night before it (he drives there before dawn).
        case noNightBefore
        /// A sunset on the last day before the end: the trip goes on after it, so the night is not there.
        case noNightAfter
        /// An evening light whose night a later morning wish holds: the evening light is seen, the night is at `place`.
        case nightHeldBy(id: Int, place: String, window: LightWindowKind)
        /// The same light twice for one night at two places: the first on the route keeps it; this one cannot be planned.
        case sameLight(heldBy: Int, place: String, window: LightWindowKind)
    }
}

/// Where a night falls.
public struct NightPoint: Hashable, Sendable {
    /// 0 is the night after day 0 ("the end of Day 1").
    public var night: Int
    /// Driving seconds from the start of the trip to the night's point.
    public var seconds: Int
    /// The leg it falls on; the earlier leg when it falls exactly between two.
    public var leg: Int
    /// How far along that leg's driving time, 0...1; the night's point is this fraction of the leg's path length (3.2).
    public var fraction: Double
    /// The route point it falls exactly on, when it does.
    public var point: Int?
    public var reason: NightReason
}

public enum NightReason: Hashable, Sendable {
    /// Equal fractions of the stretch's driving.
    case even
    /// At a wish place: before a morning wish, after an evening one. The Draft says so beside the night.
    case atWish(id: Int, morning: Bool)
}

public enum SplitWarning: Hashable, Sendable {
    /// "3 days means 10 h of driving a day, over your 8 h limit", with Make It `suggestedDays` Days (nil when that would be
    /// more than a trip holds).
    case overLimit(days: Int, perDayMinutes: Int, limitMinutes: Int, suggestedDays: Int?)
}

public enum DaySplitter {
    /// `legs`: origin, then the via and wish places, then the destination (and the origin again for a round trip).
    /// `dayCount`: his count, within `TripReading.dayCountRange`, or nil (anything else reads as nil). `limitMinutes`: the draft's limit, else the trip's
    /// `DrivingLimit` minutes; nil for No limit.
    public static func plan(legs: [Leg], anchors: [DayAnchor], dayCount: Int?, limitMinutes: Int?) -> SplitPlan {
        let seconds = legs.map(wholeSeconds)
        var cumulative = [0]
        for s in seconds { cumulative.append(cumulative.last! + s) }
        let total = cumulative.last!
        let limit = limitMinutes.flatMap { $0 > 0 ? $0 * 60 : nil }
        let valid = anchors.filter { (0...legs.count).contains($0.point) }
        var problems: [DraftProblem] = []
        var warning: SplitWarning?
        var countBasis: ReadBasis?

        // The days.
        let days: Int
        if let given = dayCount, TripReading.dayCountRange.contains(given) {
            days = given
            // Judged on the figure shown: a day's driving rounded half up once to whole minutes (figures are worked from shown
            // figures), so the warning never reads "8 h of driving a day, over your 8 h limit". The offer is the FEWEST days
            // whose shown share is within his limit (a count he gave sets the pace; the 0.9 slack is only for no count). roundDiv(T, 60N) <= Lm  <=>  T < N(60·Lm + 30), so N = ⌊T ÷ (60·Lm + 30)⌋ + 1: ⌈T ÷ L⌉ except
            // within half a minute a day, where the shown figure decides as it does for the warning.
            let perDay = roundDiv(total, 60 * given)
            if limit != nil, let limitMinutes, perDay > limitMinutes {
                let suggested = total / (60 * limitMinutes + 30) + 1
                warning = .overLimit(days: given, perDayMinutes: perDay, limitMinutes: limitMinutes,
                                     suggestedDays: TripReading.dayCountRange.contains(suggested) ? suggested : nil)
            }
        } else {
            // With no count, 90% of his limit a day: ⌈T ÷ (0.9·L)⌉ = ⌈10T ÷ 9L⌉ in integers; at least the last day a wish names.
            let fromDriving = limit.map { max(1, ceilDiv(10 * total, 9 * $0)) } ?? 1
            let named = valid.compactMap { anchor -> Int? in
                if case .index(let d) = anchor.day { return d + 1 }
                return nil
            }.max() ?? 1
            days = max(fromDriving, named)
            countBasis = named > fromDriving ? .fromWords(.daysForNamedDay(days: days))
                : .assumed(.daysFromDriving(days: days, drivingMinutes: roundDiv(total, 60), limitMinutes: limit == nil ? nil : limitMinutes))
            if let limitMinutes, limit != nil, !TripReading.dayCountRange.contains(days) {
                problems.append(.tooMuchDriving(days: days, limitMinutes: limitMinutes))
            }
        }

        // With no legs there is no route to place a night on.
        guard !legs.isEmpty else {
            var wishDays: [Int: Int] = [:]
            for anchor in valid {
                switch anchor.day {
                case .index(let d) where (0..<days).contains(d): wishDays[anchor.id] = d
                case .last: wishDays[anchor.id] = days - 1
                case .free: wishDays[anchor.id] = 0
                default: break
                }
            }
            return SplitPlan(dayCount: days, dayCountBasis: countBasis, totalSeconds: total, nights: [], wishDays: wishDays,
                             warning: warning, problems: problems, notHeld: [])
        }

        // The anchors with a day, in route order. One on a later day earlier on the route is a problem and is left out; two
        // that want the same night at different places are decided once: see `NotHeldWish`.
        var fixed: [Mark] = []
        var free: [DayAnchor] = []
        var notHeld: [NotHeldWish] = []
        var wishDays: [Int: Int] = [:]
        for anchor in valid.sorted(by: { ($0.point, $0.id) < ($1.point, $1.id) }) {
            let day: Int
            switch anchor.day {
            case .free: free.append(anchor); continue
            case .last: day = days - 1
            case .index(let d): day = d
            }
            guard day >= 0, day < days else {
                problems.append(.dayBeyondTrip(day: day + 1, dayCount: days))
                continue
            }
            let morning = anchor.window.isMorning
            var pulls = anchor.pullsNight
            // A sunrise on Day 1 away from the start has no night before it; a sunset on the last day before the end has
            // no night after it. The wish keeps its day; its night stays where equal fractions put it, and he is told.
            if pulls, morning, day == 0, anchor.point > 0 {
                pulls = false
                notHeld.append(NotHeldWish(id: anchor.id, place: anchor.place, window: anchor.window, day: day, reason: .noNightBefore))
            }
            if pulls, !morning, day == days - 1, anchor.point < legs.count {
                pulls = false
                notHeld.append(NotHeldWish(id: anchor.id, place: anchor.place, window: anchor.window, day: day, reason: .noNightAfter))
            }
            let mark = Mark(position: position(morning: morning, pulls: pulls, day: day), seconds: cumulative[anchor.point], anchor: anchor,
                            day: day, morning: morning)
            // Out of route order: earlier on the route at a later position, or at the same night a morning wish before an evening one.
            if let blocker = fixed.last(where: {
                $0.position > mark.position || ($0.position == mark.position && $0.morning && !morning && $0.anchor!.point != anchor.point)
            }) {
                problems.append(.outOfRouteOrder(place: blocker.anchor!.place, day: blocker.day + 1, before: anchor.place, beforeDay: day + 1))
                continue
            }
            if mark.position % 2 == 0, let holder = fixed.first(where: { $0.position == mark.position }), holder.anchor!.point != anchor.point {
                if morning, !holder.morning {
                    // The morning wish holds the night before it; the evening light is still seen, its night is elsewhere.
                    fixed.removeAll { $0.anchor!.id == holder.anchor!.id }
                    notHeld.append(NotHeldWish(id: holder.anchor!.id, place: holder.anchor!.place, window: holder.anchor!.window, day: holder.day,
                                               reason: .nightHeldBy(id: anchor.id, place: anchor.place, window: anchor.window)))
                    wishDays[holder.anchor!.id] = holder.day
                    fixed.append(mark)
                } else {
                    // Two sunrises (or two sunsets) for one night: the first on the route keeps it; the other cannot be planned.
                    notHeld.append(NotHeldWish(id: anchor.id, place: anchor.place, window: anchor.window, day: day,
                                               reason: .sameLight(heldBy: holder.anchor!.id, place: holder.anchor!.place, window: holder.anchor!.window)))
                    wishDays[anchor.id] = day
                }
                continue
            }
            fixed.append(mark)
        }

        // A wish with no day takes the free night nearest it in time, then counts as anchored.
        for anchor in free where anchor.pullsNight {
            let current = layout(fixed, days: days, total: total)
            let t = cumulative[anchor.point]
            let before = fixed.filter { $0.anchor!.point <= anchor.point }.map(\.position).max() ?? 0
            let after = fixed.filter { $0.anchor!.point > anchor.point }.map(\.position).min() ?? 2 * days
            let held = Set(fixed.map(\.position))
            let candidates = (1..<max(1, days)).filter { 2 * $0 >= before && 2 * $0 <= after && !held.contains(2 * $0) }
            guard let b = candidates.min(by: { (abs(current[$0 - 1].seconds - t), $0) < (abs(current[$1 - 1].seconds - t), $1) }) else { continue }
            let morning = anchor.window.isMorning
            fixed.append(Mark(position: 2 * b, seconds: t, anchor: anchor, day: morning ? b : b - 1, morning: morning))
            fixed.sort { ($0.anchor!.point, $0.position) < ($1.anchor!.point, $1.position) }
        }

        let nights = layout(fixed, days: days, total: total).map { night in
            locate(night, cumulative: cumulative, seconds: seconds)
        }
        for mark in fixed { wishDays[mark.anchor!.id] = mark.day }
        for anchor in valid where wishDays[anchor.id] == nil {
            switch anchor.day {
            case .index(let d) where (0..<days).contains(d):
                wishDays[anchor.id] = d
            case .last:
                wishDays[anchor.id] = days - 1
            case .free:
                let t = cumulative[anchor.point]
                wishDays[anchor.id] = nights.filter { anchor.window.isMorning ? $0.seconds <= t : $0.seconds < t }.count
            default:
                break
            }
        }
        return SplitPlan(dayCount: days, dayCountBasis: countBasis, totalSeconds: total, nights: nights, wishDays: wishDays,
                         warning: warning, problems: problems, notHeld: notHeld)
    }

    /// The one Change beside a Day 1 sunrise that has no night before it: "Start a Day Earlier" (start date minus one, one
    /// more day), so the sunrise becomes Day 2's with a night before it. The caller moves the wish's anchor to the next day
    /// index (its calendar date is unchanged) and plans again. nil when the trip already has the most days a trip holds, or
    /// when the earlier start would be before today.
    public static func startADayEarlier(start: LocalDay, dayCount: Int, today: LocalDay) -> (start: LocalDay, dayCount: Int)? {
        let earlier = start.adding(days: -1)
        guard dayCount + 1 <= TripReading.dayCountRange.upperBound, earlier >= today else { return nil }
        return (earlier, dayCount + 1)
    }

    // MARK: Private

    private struct Mark {
        var position: Int
        var seconds: Int
        var anchor: DayAnchor?
        var day: Int
        var morning: Bool = false
    }

    private struct Placed {
        var night: Int
        var seconds: Int
        var mark: Mark?
    }

    /// Each leg's seconds, rounded once to whole seconds; a negative or non-finite figure counts 0.
    static func wholeSeconds(_ leg: Leg) -> Int {
        guard leg.seconds.isFinite, leg.seconds > 0 else { return 0 }
        return Int(leg.seconds.rounded(.toNearestOrAwayFromZero))
    }

    /// a ÷ b rounded half up, for a ≥ 0 and b > 0.
    static func roundDiv(_ a: Int, _ b: Int) -> Int { (a + b / 2) / b }

    /// ⌈a ÷ b⌉ for a ≥ 0 and b > 0.
    static func ceilDiv(_ a: Int, _ b: Int) -> Int { (a + b - 1) / b }

    private static func position(morning: Bool, pulls: Bool, day: Int) -> Int {
        guard pulls else { return 2 * day + 1 }
        return morning ? 2 * day : 2 * day + 2
    }

    /// Nights 1…D-1 (as `night` 0…D-2): at an anchor holding the position, else at equal fractions of the stretch's time.
    private static func layout(_ fixed: [Mark], days: Int, total: Int) -> [Placed] {
        let marks = [Mark(position: 0, seconds: 0, anchor: nil, day: 0)] + fixed + [Mark(position: 2 * days, seconds: total, anchor: nil, day: days - 1)]
        return (1..<max(1, days)).map { b -> Placed in
            let p = 2 * b
            if let holder = fixed.first(where: { $0.position == p }) {
                return Placed(night: b - 1, seconds: holder.seconds, mark: holder)
            }
            let a = marks.last { $0.position < p }!
            let c = marks.first { $0.position > p }!
            let seconds = a.seconds + roundDiv((p - a.position) * (c.seconds - a.seconds), c.position - a.position)
            return Placed(night: b - 1, seconds: seconds, mark: nil)
        }
    }

    private static func locate(_ placed: Placed, cumulative: [Int], seconds: [Int]) -> NightPoint {
        if let anchor = placed.mark?.anchor {
            let leg = max(0, anchor.point - 1)
            return NightPoint(night: placed.night, seconds: placed.seconds, leg: leg, fraction: anchor.point == 0 ? 0 : 1, point: anchor.point,
                              reason: .atWish(id: anchor.id, morning: anchor.window.isMorning))
        }
        let t = placed.seconds
        if let p = cumulative.firstIndex(of: t) {
            return NightPoint(night: placed.night, seconds: t, leg: max(0, p - 1), fraction: p == 0 ? 0 : 1, point: p, reason: .even)
        }
        let j = cumulative.lastIndex { $0 < t } ?? 0
        let fraction = seconds.indices.contains(j) && seconds[j] > 0 ? Double(t - cumulative[j]) / Double(seconds[j]) : 0
        return NightPoint(night: placed.night, seconds: t, leg: j, fraction: fraction, point: nil, reason: .even)
    }
}
