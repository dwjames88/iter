import Foundation
import IterModel
import IterPlan

// A stop added into a drive (DESIGN 6.1; R16-5, R17-3, R18-1, R19-2, R19-3; COORDINATION A47 (2), A49, A54). When a stop is dropped
// between two stops whose drive Iter already holds, the stop's own two drives are not yet known and the scheduler would time the day
// from two straight lines, which can read the day half an hour short. Until they answer, the day is timed from the drive Iter holds
// between the two neighbours, split where the stop lies by `Leg.estimates(splitting:at:)`, which alone decides how to split it (it
// reads the road when it is known, the straight-line excess when it is not, and Build never tests which).

extension BuildModel {
    /// The halves a plan is timed from, by the keys of the two drives of each stop that was dropped into a held drive.
    ///
    /// For each stop X in the order the scheduler is given (the trip's kept stops; the start place is the first neighbour of the first
    /// stop), with A before it and B after it: when neither Iter's drive A to X nor X to B is answered (`answered` holds only drives
    /// the router has answered, and the halves filled in so far), and `whole` returns the drive A to B Iter holds in memory, routed or
    /// estimated, the halves of that drive split at X are the two drives. Both halves are estimates (`isEstimate`), so every label that
    /// says "about", "Drives estimated" or draws a dashed stretch says it of them, and `keepLegs` never keeps them for Go.
    ///
    /// Nothing is chained: a second stop dropped into the same drive has no held drive between its neighbours (A to Y is not held), so its
    /// drives are the plain estimates the scheduler falls back to. A drive is written by at most one split: the check against the legs
    /// filled so far leaves the second of two stops whose held wholes overlap to the plain estimates.
    ///
    /// Pure: values in, values out. `whole` is a read of the fetcher's memory (`DriveFetcher.leg(for:from:to:)`), which starts no lookup.
    static func splitLegs(ordered: [Stop], start: Place?, answered: [LegKey: Leg],
                          whole: (LegKey, Coordinate, Coordinate) -> Leg?) -> [LegKey: Leg] {
        var chain: [(id: UUID, coordinate: Coordinate)] = []
        if let start { chain.append((id: start.id, coordinate: start.coordinate)) }
        chain += ordered.map { (id: $0.id, coordinate: $0.place.coordinate) }
        guard chain.count >= 3 else { return [:] }
        var filled = answered
        var halves: [LegKey: Leg] = [:]
        for index in 1..<(chain.count - 1) {
            let (before, stop, after) = (chain[index - 1], chain[index], chain[index + 1])
            let into = LegKey(before.id, stop.id), onward = LegKey(stop.id, after.id)
            guard filled[into] == nil, filled[onward] == nil,
                  let held = whole(LegKey(before.id, after.id), before.coordinate, after.coordinate) else { continue }
            let split = Leg.estimates(splitting: held, at: stop.coordinate)
            filled[into] = split.first
            filled[onward] = split.second
            halves[into] = split.first
            halves[onward] = split.second
        }
        return halves
    }
}
