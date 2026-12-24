import Foundation
import IterCosts
import IterDiscovery
import IterModel
import IterPlan

/// One drive of the line a corridor follows: a timeline drive item with what the corridor and the detour arithmetic need.
/// Transient: it holds stop names and Apple's road line, so it is never `Codable` (DESIGN 1.7) and lives only in memory.
public struct RouteLeg: Hashable, Sendable, Identifiable {
    /// The pair the scheduler and the planned-leg store know the drive by: the previous stop's id, or the start place's, to the
    /// arriving stop's.
    public var key: LegKey
    /// The arriving stop.
    public var toStopID: UUID { key.to }
    /// The arriving stop's day: the timeline group the drive is listed under (`TripDriveItem`, "always belongs to the day of the
    /// stop it arrives at").
    public var dayIndex: Int
    /// The day it is driven on (`TripDriveItem.drivenOnDay`): the day before for an evening-before transfer.
    public var drivenOnDay: Int
    public var fromStart: Bool
    public var fromName: String
    public var fromLocality: String
    public var toName: String
    public var toLocality: String
    public var from: Coordinate
    public var to: Coordinate
    /// The leg as the schedule used it: the planned leg, else `Leg.estimate(from:to:)`.
    public private(set) var leg: Leg
    /// The line the corridor follows: the leg's road line, else the straight line between the ends.
    public private(set) var path: [Coordinate]
    /// `path`'s length in `PolylineProjection`'s plane.
    public private(set) var lengthMeters: Double
    /// The drive's distance as the trip shows it: tenths of a mile and of a kilometre, the one rounding (IterCosts, DESIGN 6.1).
    public private(set) var tenths: Tenths
    /// The drive's minutes as the timeline shows them (`Scheduler.shownMinutes` with the drive's leave-by).
    public private(set) var shownMinutes: Int

    public var id: LegKey { key }
    public var isEstimate: Bool { leg.isEstimate }

    public init(key: LegKey, dayIndex: Int, drivenOnDay: Int, fromStart: Bool, fromName: String, fromLocality: String = "", toName: String,
                toLocality: String = "", from: Coordinate, to: Coordinate, leg: Leg, leaveBy: Date? = nil) {
        self.key = key
        self.dayIndex = dayIndex
        self.drivenOnDay = drivenOnDay
        self.fromStart = fromStart
        self.fromName = fromName
        self.fromLocality = fromLocality
        self.toName = toName
        self.toLocality = toLocality
        self.from = from
        self.to = to
        self.leg = leg
        self.path = leg.path.count >= 2 ? leg.path : [from, to]
        self.lengthMeters = PlaneLine.length(of: path)
        self.tenths = ShownDrive.tenths(meters: leg.meters)
        self.shownMinutes = Scheduler.shownMinutes(seconds: leg.seconds, leaveBy: leaveBy)
    }
}

/// The drives a corridor follows, in trip order, with their along-route offsets. Transient (see `RouteLeg`).
public struct RouteLine: Hashable, Sendable {
    public private(set) var legs: [RouteLeg]
    /// The days searched (1-day ranges for the trip's row, nil for the whole trip).
    public var days: ClosedRange<Int>?
    /// Where each leg starts along the whole line, in the plane.
    public private(set) var offsets: [Double]
    /// L = ΣLᵢ, the line's length in the plane, whole metres (rounded once, half up).
    public private(set) var lengthMeters: Int

    public init(legs: [RouteLeg], days: ClosedRange<Int>? = nil) {
        self.legs = legs
        self.days = days
        var offsets: [Double] = []
        var running = 0.0
        for leg in legs {
            offsets.append(running)
            running += leg.lengthMeters
        }
        self.offsets = offsets
        self.lengthMeters = WholeMeters.of(running)
    }

    public var isEmpty: Bool { legs.isEmpty || lengthMeters == 0 }
    /// Every drive on the line is a straight-line estimate.
    public var isAllEstimate: Bool { !legs.isEmpty && legs.allSatisfy(\.isEstimate) }
    public var hasEstimate: Bool { legs.contains(where: \.isEstimate) }

    /// The line's point `meters` along it (tile centres). nil for an empty line.
    public func point(atAlong meters: Double) -> Coordinate? {
        guard let last = legs.last else { return nil }
        for (index, leg) in legs.enumerated() where meters <= offsets[index] + leg.lengthMeters {
            return PlaneLine.point(atAlong: meters - offsets[index], on: leg.path)
        }
        return last.path.last
    }

    /// The line of a trip's timeline: its drive items in trip order, limited to `days` (by the arriving stop's
    /// day, as the timeline lists them). A drive item with no leg yet is `Leg.estimate(from:to:)`.
    public static func make(layout: TripDayLayout, days: ClosedRange<Int>? = nil) -> RouteLine {
        var legs: [RouteLeg] = []
        for group in layout.groups where days?.contains(group.index) ?? true {
            for item in group.items {
                let drive: TripDriveItem
                switch item {
                case .driveIn(let d), .drive(let d): drive = d
                case .stop, .addStop: continue
                }
                guard let entry = group.stops.first(where: { $0.id == drive.toStopID }) else { continue }
                let fromID: UUID, from: Coordinate
                if let previous = entry.previous {
                    fromID = previous.id
                    from = previous.place.coordinate
                } else if let start = entry.startPlace {
                    fromID = start.id
                    from = start.coordinate
                } else {
                    continue
                }
                let to = entry.stop.place.coordinate
                legs.append(RouteLeg(key: LegKey(fromID, entry.id), dayIndex: group.index, drivenOnDay: drive.drivenOnDay,
                                     fromStart: drive.fromStart, fromName: drive.fromName, fromLocality: drive.fromLocality,
                                     toName: entry.stop.place.name, toLocality: entry.stop.place.locality, from: from, to: to,
                                     leg: drive.leg ?? Leg.estimate(from: from, to: to), leaveBy: drive.leaveBy))
            }
        }
        return RouteLine(legs: legs, days: days)
    }

    /// The part of `line` between two places he named (with a trip open, "from" and "to" name its stops): from the first drive
    /// that leaves a stop his `from` words name, through the first drive at or after it that arrives at a stop his `to` words name.
    /// A name is his words occurring literally in a stop's name or locality (`DiscoveryNames`, the same matcher Find uses). nil
    /// `from` starts at the line's start; nil `to` runs to its end. nil when a named end is not on the line, or the two are in the
    /// wrong order.
    public static func between(_ from: String?, _ to: String?, on line: RouteLine) -> RouteLine? {
        func names(_ words: String, _ name: String, _ locality: String) -> Bool {
            DiscoveryNames.occursLiterally(words, in: name) || (!locality.isEmpty && DiscoveryNames.occursLiterally(words, in: locality))
        }
        var first = 0
        if let from {
            guard let index = line.legs.firstIndex(where: { names(from, $0.fromName, $0.fromLocality) }) else { return nil }
            first = index
        }
        var last = line.legs.count - 1
        if let to {
            guard let index = line.legs.indices.first(where: { $0 >= first && names(to, line.legs[$0].toName, line.legs[$0].toLocality) })
            else { return nil }
            last = index
        }
        guard first <= last, !line.legs.isEmpty else { return nil }
        return RouteLine(legs: Array(line.legs[first...last]), days: line.days)
    }
}

/// How a drive's figures read where the trip shows them: metres into the trip's tenths (IterCosts' rounding), and a day's driving as
/// the timeline sums it. A drive's own minutes come from the one public rule, `Scheduler.shownMinutes` (IterPlan, shown-minutes-patch).
public enum ShownDrive {
    /// Tenths of a mile and of a kilometre through IterCosts' own leg rounding (whole metres, then half up), so a detour's miles
    /// are made from the same tenths the timeline and the cost screens print. nil for a distance IterCosts calls unknown.
    public static func tenths(meters: Double) -> Tenths {
        let summary = TripCosts.compute(dayCount: 1, legs: [CostLeg(dayIndex: 0, meters: meters)], lodging: [], vehicle: nil,
                                        fuel: FuelSettings())
        return Tenths(miles: summary.legs.first?.tenthsOfMiles, kilometers: summary.legs.first?.tenthsOfKilometers)
    }

    /// Each day's driving minutes as the timeline shows them, from a schedule: every drive on the day it is driven
    /// (`TripStopEntry.drivenOnDay`), summed as shown.
    public static func dayMinutes(trip: Trip, start: Place?, schedule: TripSchedule) -> [Int: Int] {
        var out: [Int: Int] = [:]
        for day in TripDays.make(trip: trip, start: start, schedule: schedule, lights: [:]) {
            for entry in day.stops {
                guard let leg = entry.schedule?.legFromPrevious else { continue }
                out[entry.drivenOnDay, default: 0] += Scheduler.shownMinutes(seconds: leg.seconds, leaveBy: entry.schedule?.leaveBy)
            }
        }
        return out
    }
}

/// A distance as the trip shows it, in both units (DESIGN 6.1: tenths inside a trip; the region picks one). nil is unknown.
public struct Tenths: Hashable, Sendable {
    public var miles: Int?
    public var kilometers: Int?

    public init(miles: Int?, kilometers: Int?) {
        self.miles = miles
        self.kilometers = kilometers
    }

    /// The figure in `unit`.
    public func value(in unit: DistanceUnit) -> Int? { unit == .miles ? miles : kilometers }
}

/// A line's lengths and points in `PolylineProjection`'s plane, every segment measured by `PolylineProjection.project` itself (a segment's
/// length is the length of its own two-point path, in its own frame), so the corridor keeps no second copy of the plane.
enum PlaneLine {
    /// Each segment's length; 0 for a segment with none.
    static func segmentLengths(_ path: [Coordinate]) -> [Double] {
        zip(path, path.dropFirst()).map { PolylineProjection.project($0.1, onto: [$0.0, $0.1])?.lengthMeters ?? 0 }
    }

    /// The sum of the segments, as `PathProjection.lengthMeters` adds them. 0 for fewer than two points.
    static func length(of path: [Coordinate]) -> Double { segmentLengths(path).reduce(0, +) }

    /// The point `meters` along the path, interpolated linearly within its segment; the first point at or below 0, the last at or
    /// beyond the length. nil for an empty path.
    static func point(atAlong meters: Double, on path: [Coordinate]) -> Coordinate? {
        guard let first = path.first else { return nil }
        guard meters > 0 else { return first }
        var travelled = 0.0
        for (index, length) in segmentLengths(path).enumerated() where length > 0 {
            if travelled + length >= meters {
                let a = path[index], b = path[index + 1], t = (meters - travelled) / length
                return Coordinate(latitude: a.latitude + t * (b.latitude - a.latitude), longitude: a.longitude + t * (b.longitude - a.longitude))
            }
            travelled += length
        }
        return path.last
    }

    /// A degree of latitude in the plane (6,371,000·π/180 = 111,194.93 m): the length of one degree along a meridian.
    static let metersPerDegree: Double = length(of: [Coordinate(latitude: 0, longitude: 0), Coordinate(latitude: 1, longitude: 0)])
}

/// A distance in whole units, both systems (an estimate's form: "about the first 179 mi"). nil is unknown.
public struct WholeUnits: Hashable, Sendable {
    public var miles: Int?
    public var kilometers: Int?

    public init(miles: Int?, kilometers: Int?) {
        self.miles = miles
        self.kilometers = kilometers
    }

    /// The figure in `unit`.
    public func value(in unit: DistanceUnit) -> Int? { unit == .miles ? miles : kilometers }
}

/// The one rounding of a plane distance to whole metres (half up, once); not a number, or below 0, is 0.
enum WholeMeters {
    static func of(_ meters: Double) -> Int {
        guard meters.isFinite, meters > 0 else { return 0 }
        return Int(meters.rounded(.toNearestOrAwayFromZero))
    }
}
