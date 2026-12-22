import Foundation
import IterModel
import IterPlan

/// The drives the builder worked out for one trip, handed to Go so it starts from them (BLUEPRINT §10.7): planned leave-by and
/// arrival times with no further request, and a road line to measure progress against. They come from Apple Maps, so they are
/// kept in memory only and never written anywhere (Apple Maps terms, Attachment 6, 2.5): `PlannedLegs` is not `Codable`. Keyed
/// by the stop ids Build and Go both use (the first leg starts at the trip's start place id), plus the drive mode. A leg is only
/// trusted while the places it joins are still where they were (`legs(for:start:)`).
public struct PlannedLegs: Equatable, Sendable {
    /// The only mode the builder asks for today; kept so a walking or cycling plan could sit beside it later.
    public static let drivingMode = "driving"

    public struct Entry: Equatable, Sendable {
        public var from: UUID
        public var to: UUID
        public var mode: String
        /// When this drive was last computed (kept while the drive is unchanged).
        public var computedAt: Date
        public var leg: Leg

        public init(from: UUID, to: UUID, mode: String = PlannedLegs.drivingMode, computedAt: Date, leg: Leg) {
            self.from = from
            self.to = to
            self.mode = mode
            self.computedAt = computedAt
            self.leg = leg
        }

        public var key: LegKey { LegKey(from, to) }
    }

    public var tripID: UUID
    public var entries: [Entry]

    public init(tripID: UUID, entries: [Entry]) {
        self.tripID = tripID
        self.entries = entries
    }

    /// The driving legs that still fit the trip: both ends are a stop (or the start place) of `trip` and the stored leg begins and
    /// ends within `tolerance` metres of where those places are now. Anything else is dropped, so Go routes it itself.
    public func legs(for trip: Trip, start: Place?, tolerance: Double = 50) -> [LegKey: Leg] {
        var places: [UUID: Coordinate] = [:]
        for stop in trip.stops { places[stop.id] = stop.place.coordinate }
        if let start { places[start.id] = start.coordinate }
        var out: [LegKey: Leg] = [:]
        for entry in entries where entry.mode == Self.drivingMode {
            guard let a = places[entry.from], let b = places[entry.to],
                  a.distance(to: entry.leg.from) <= tolerance, b.distance(to: entry.leg.to) <= tolerance else { continue }
            out[entry.key] = entry.leg
        }
        return out
    }
}

/// Where a trip's planned legs are held for the length of the session.
public protocol PlannedLegStoring: Sendable {
    func load(tripID: UUID) -> PlannedLegs?
    func save(_ legs: PlannedLegs)
}

/// Keeps legs in memory: the app's only store, shared by Build (which writes) and Go (which reads) in one process. A relaunch
/// starts empty; Go then uses straight-line estimates, labelled, until a route answers.
public final class InMemoryPlannedLegStore: PlannedLegStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var all: [UUID: PlannedLegs] = [:]
    public private(set) var saveCount = 0

    public init() {}

    public func load(tripID: UUID) -> PlannedLegs? { lock.withLock { all[tripID] } }

    public func save(_ legs: PlannedLegs) {
        lock.withLock {
            all[legs.tripID] = legs
            saveCount += 1
        }
    }
}
