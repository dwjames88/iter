import Foundation
import IterPlan

/// A stop's three distances (web SPEC §5.6, R17): "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls". All in tenths of a
/// mile or of a kilometer (`unit`) and all sums of the legs as they show (RP21). A sum is nil from the first leg with no result on;
/// "today" starts again each day.
public struct ThreeDistances: Hashable, Sendable {
    /// The drive into the stop; nil for the trip's first stop when it has no start place.
    public let fromPrevious: Int?
    /// What was driven on the stop's own day up to it. A drive made the evening before (`TripDriveItem.drivenOnDay`) is the earlier day's.
    public let today: Int?
    public let fromStart: Int?
    public let unit: DistanceUnit
    /// Where the drive into the stop leaves from: the previous stop's name, or the start place's.
    public let previousName: String?
    /// The trip's start place; nil when it has none.
    public let startName: String?

    public init(fromPrevious: Int?, today: Int?, fromStart: Int?, unit: DistanceUnit, previousName: String?, startName: String?) {
        self.fromPrevious = fromPrevious
        self.today = today
        self.fromStart = fromStart
        self.unit = unit
        self.previousName = previousName
        self.startName = startName
    }

    /// One per stop of the layout, by stop id. `legs` are the costs of `TripCostInputs.drives(layout)`, in that order (`TripCostSummary.legs`);
    /// a drive past the end of `legs` has no cost yet, so what it adds to is unknown.
    public static func make(layout: TripDayLayout, legs: [LegCosts], unit: DistanceUnit) -> [UUID: ThreeDistances] {
        let drives = TripCostInputs.drives(layout)
        let tenths: [Int?] = drives.indices.map { $0 < legs.count ? (unit == .miles ? legs[$0].tenthsOfMiles : legs[$0].tenthsOfKilometers) : nil }
        let startName = drives.first.flatMap { $0.fromStart ? $0.fromName : nil }
        var result: [UUID: ThreeDistances] = [:]
        for group in layout.groups {
            for stop in group.stops {
                let upTo = drives.firstIndex { $0.toStopID == stop.id }.map { $0 + 1 } ?? 0
                result[stop.id] = ThreeDistances(
                    fromPrevious: upTo > 0 ? tenths[upTo - 1] : nil,
                    today: sum((0..<upTo).filter { drives[$0].drivenOnDay == group.index }.map { tenths[$0] }),
                    fromStart: sum(Array(tenths.prefix(upTo))), unit: unit, previousName: upTo > 0 ? drives[upTo - 1].fromName : nil, startName: startName)
            }
        }
        return result
    }
}

/// The sum of the parts, nil if any is unknown.
private func sum(_ parts: [Int?]) -> Int? {
    let known = parts.compactMap { $0 }
    return known.count == parts.count ? known.reduce(0, +) : nil
}
