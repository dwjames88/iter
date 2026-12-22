import Foundation
import IterModel
import IterPlan

/// What the trip's cost model takes from the plan, handed over whole: until wave 2R by tests and previews, then by B2 from
/// `BuildModel`'s recompute, where the layout is made (H7). Apple's distances pass through it in memory only (DESIGN 1.7).
public struct TripCostBasis: Equatable, Sendable {
    public var trip: Trip
    public var layout: TripDayLayout
    /// The place each drive leaves from, in `TripCostInputs.drives(layout)` order; nil where it is not known.
    public var legStarts: [Coordinate?]
    /// Stops whose incoming drive is still loading (`BuildModel.drivesPending`): every figure over that drive is unknown.
    public var pending: Set<UUID>
    public var driving: DrivingMinutes
    /// The stops' names as the trip shows them.
    public var stopNames: [UUID: String]
    /// nil: the trip has no start place.
    public var startName: String?

    public init(trip: Trip, layout: TripDayLayout, legStarts: [Coordinate?], pending: Set<UUID>, driving: DrivingMinutes,
                stopNames: [UUID: String], startName: String?) {
        self.trip = trip
        self.layout = layout
        self.legStarts = legStarts
        self.pending = pending
        self.driving = driving
        self.stopNames = stopNames
        self.startName = startName
    }
}

/// Iter's own driving time in whole minutes, as the timeline shows it, so a total is the sum of the durations shown (DESIGN 6.1). The
/// cost core has none on purpose. nil while a drive it depends on is loading.
public struct DrivingMinutes: Equatable, Sendable {
    /// One per drive, in `TripCostInputs.drives` order (a drive row's minutes).
    public var perLeg: [Int?]
    /// One per day (`BuildDayHeader.drivingShownMinutes`).
    public var perDay: [Int?]
    public var trip: Int?

    public init(perLeg: [Int?], perDay: [Int?], trip: Int?) {
        self.perLeg = perLeg
        self.perDay = perDay
        self.trip = trip
    }
}
