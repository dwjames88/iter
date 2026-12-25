import Foundation
import IterModel
import IterPlan

/// A place one source returned for a tile. Transient: it can hold a place from Apple (its name, coordinate and Place ID), so it
/// is never `Codable` (DESIGN 1.7: nothing from Apple Maps is written anywhere but a Place ID, and only when he adds it). Nothing
/// here is stored; an add goes through the one storing path.
public struct AlongCandidate: Hashable, Sendable, Identifiable {
    /// Unique within a run (the pipeline's; a source's id and its position are enough).
    public var id: String
    public var name: String
    public var coordinate: Coordinate
    /// The Place ID (`MKMapItem` identifier), when the place came from Apple.
    public var placeID: String?
    /// His saved place's record id, when the place is one of his.
    public var savedPlaceID: UUID?
    /// The chips it answers, in chip order.
    public var kinds: [AlongKind]
    /// Where it came from, in source order.
    public var sources: [AlongSource]

    public init(id: String, name: String, coordinate: Coordinate, placeID: String? = nil, savedPlaceID: UUID? = nil, kinds: [AlongKind],
                sources: [AlongSource]) {
        self.id = id
        self.name = name
        self.coordinate = coordinate
        self.placeID = placeID
        self.savedPlaceID = savedPlaceID
        self.kinds = AlongKind.allCases.filter(kinds.contains)
        self.sources = Array(Set(sources)).sorted()
    }

    /// The kind the spread rule counts it under: its first in chip order.
    public var primaryKind: AlongKind? { kinds.first }
}

/// Where a candidate lies against the line, and what the house estimate says the detour costs. Transient: never `Codable`.
public struct AlongFacts: Hashable, Sendable {
    /// The drive it lies along (index into the line's legs) and that drive's key.
    public var legIndex: Int
    public var legKey: LegKey
    public var dayIndex: Int
    public var drivenOnDay: Int
    public var fromName: String
    public var toName: String
    /// c: the straight line from the place to the drive's line, whole metres, rounded half up once. The corridor's bound reads it.
    public var crossTrackMeters: Int
    /// Its nearest point's distance along the whole line, whole metres (the same rounding); for Route Order and the spread rule.
    public var alongMeters: Int
    /// Where on its drive the nearest point is, 0 at the start and 1 at the end. Geometry only: never shown.
    public var legFraction: Double
    /// What adding the place adds, before any schedule: the drive split where the place lies (`Leg.estimates(splitting:at:)`),
    /// less the drive (`DetourMath.added(by:replacing:)`). A row shows it until its add is worked out against the day.
    public var estimate: Detour
    /// What the split adds in seconds, unrounded: Least Detour's tie-break between rows that show the same minutes.
    public var addedSeconds: Double

    public init(legIndex: Int, legKey: LegKey, dayIndex: Int, drivenOnDay: Int, fromName: String, toName: String, crossTrackMeters: Int,
                alongMeters: Int, legFraction: Double, estimate: Detour, addedSeconds: Double) {
        self.legIndex = legIndex
        self.legKey = legKey
        self.dayIndex = dayIndex
        self.drivenOnDay = drivenOnDay
        self.fromName = fromName
        self.toName = toName
        self.crossTrackMeters = crossTrackMeters
        self.alongMeters = alongMeters
        self.legFraction = legFraction
        self.estimate = estimate
        self.addedSeconds = addedSeconds
    }

    /// The candidate projected onto every drive of the line (`PolylineProjection.project`, no cap); it belongs
    /// to the drive with the smallest c, and when another drive's c is within 1 m of that smallest, to the earliest of them in
    /// trip order. nil when no drive has a projection, or c (whole metres) is over `halfWidthMeters`.
    public static func make(_ candidate: AlongCandidate, route: RouteLine, halfWidthMeters: Int = Corridor.halfWidthMeters) -> AlongFacts? {
        var projections: [(index: Int, projection: PathProjection)] = []
        for (index, leg) in route.legs.enumerated() {
            if let projection = PolylineProjection.project(candidate.coordinate, onto: leg.path) { projections.append((index, projection)) }
        }
        guard let smallest = projections.map(\.projection.crossTrackMeters).min(),
              let chosen = projections.first(where: { $0.projection.crossTrackMeters <= smallest + 1 }) else { return nil }
        let cross = WholeMeters.of(chosen.projection.crossTrackMeters)
        guard cross <= halfWidthMeters else { return nil }
        let leg = route.legs[chosen.index]
        let p = chosen.projection
        let split = Leg.estimates(splitting: leg.leg, at: candidate.coordinate)
        return AlongFacts(legIndex: chosen.index, legKey: leg.key, dayIndex: leg.dayIndex, drivenOnDay: leg.drivenOnDay,
                          fromName: leg.fromName, toName: leg.toName, crossTrackMeters: cross,
                          alongMeters: WholeMeters.of(route.offsets[chosen.index] + p.alongMeters),
                          legFraction: p.lengthMeters > 0 ? min(1, max(0, p.alongMeters / p.lengthMeters)) : 0,
                          estimate: DetourMath.added(by: split, replacing: leg.leg),
                          addedSeconds: split.first.seconds + split.second.seconds - leg.leg.seconds)
    }
}

/// What going to a place costs over the drive as planned. Transient (it may come from Apple's routes): never `Codable`.
public struct Detour: Hashable, Sendable {
    public enum Basis: Hashable, Sendable {
        /// An estimate: "about", and never a distance (DESIGN 6.1).
        case estimated
        /// Two directions requests (step 9): minutes and tenths from the legs' shown figures.
        case routed
    }

    public var basis: Basis
    /// The minutes more, as shown: whole minutes, may be 0 or (routed) below 0, which both read "On the way".
    public var minutes: Int
    /// The distance more, routed only, in tenths of a mile and of a kilometre; nil for an estimate.
    public var tenths: Tenths?

    public init(basis: Basis, minutes: Int, tenths: Tenths? = nil) {
        self.basis = basis
        self.minutes = minutes
        self.tenths = basis == .routed ? tenths : nil
    }

    /// "On the way", never "0 min" (DESIGN 6.1).
    public var isOnTheWay: Bool { minutes <= 0 }
    /// The minutes the order compares: as shown, so "On the way" is 0 whatever its sign.
    public var shownMinutes: Int { max(0, minutes) }
}

/// The detour's two clockless figures, for a row before its add is worked out against the day.
public enum DetourMath {
    /// What a split adds (`Leg.estimates(splitting:at:)`), before any schedule: its two halves less the drive they replace, in
    /// minutes by the scheduler's rule for a drive with no clock time (`Scheduler.shownMinutes(seconds:leaveBy:)`, rounded half up
    /// once). Both halves are estimates, so it reads "about" with no distance, and 0 or less is "On the way". Where the road is
    /// known that is the house's detour rule for the place's distance off the road; where it is not, the straight-line excess.
    public static func added(by split: (first: Leg, second: Leg), replacing whole: Leg) -> Detour {
        Detour(basis: .estimated,
               minutes: Scheduler.shownMinutes(seconds: split.first.seconds + split.second.seconds - whole.seconds, leaveBy: nil))
    }

    /// A row's figure once its own two drives are fetched, from shown figures: each of A→X, X→B rounded to tenths and to whole minutes first, the
    /// baseline A→B as the timeline shows it (`RouteLeg.tenths`, `.shownMinutes`), then the subtraction. A new route has no
    /// leave-by yet, so its minutes are its seconds rounded half up (the timeline's rule without one). nil, so the estimate
    /// stays, when the baseline or either route is an estimate, or a distance is unknown. This is the ROW's figure once its own
    /// two drives are fetched, before any schedule exists; an Add confirmation reads only its distance, and takes its minutes from
    /// the day's two schedules (`InsertionFigures.detour`), so the two can differ by a minute at a clock boundary.
    public static func routed(toCandidate: Route, fromCandidate: Route, baseline: RouteLeg) -> Detour? {
        guard !baseline.isEstimate, !toCandidate.isEstimate, !fromCandidate.isEstimate else { return nil }
        let out = ShownDrive.tenths(meters: toCandidate.meters), back = ShownDrive.tenths(meters: fromCandidate.meters)
        guard let outMiles = out.miles, let backMiles = back.miles, let baseMiles = baseline.tenths.miles,
              let outKm = out.kilometers, let backKm = back.kilometers, let baseKm = baseline.tenths.kilometers else { return nil }
        let minutes = Scheduler.shownMinutes(seconds: toCandidate.seconds, leaveBy: nil) + Scheduler.shownMinutes(seconds: fromCandidate.seconds, leaveBy: nil)
            - baseline.shownMinutes
        return Detour(basis: .routed, minutes: minutes,
                      tenths: Tenths(miles: outMiles + backMiles - baseMiles, kilometers: outKm + backKm - baseKm))
    }

    /// Integer division rounding half up for n ≥ 0, d > 0 (IterCosts' `roundDiv`, which is private there).
    static func roundDiv(_ n: Int, _ d: Int) -> Int { (2 * n + d) / (2 * d) }
}
