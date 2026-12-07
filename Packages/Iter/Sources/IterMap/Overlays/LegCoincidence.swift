import Foundation
import IterFeatures
import IterModel

/// Which legs of a day share a road with an earlier leg of the same day (DESIGN.md 3.2: "Two legs of one day never share a line:
/// where their road paths coincide, the later leg is offset 5 pt to its right-hand side"). Pure geometry on stored paths, so it is
/// worked out when the trip changes, not when it is drawn.
enum LegCoincidence {
    /// How far apart two paths may be, in metres, and still be the same road.
    static let toleranceMeters = 30.0
    /// The share of the later leg's sampled points that must lie on the earlier leg.
    static let coveredShare = 0.7
    /// Points of the later leg that are tested.
    static let sampleCount = 24
    /// The offset of each further leg that shares the road, in points.
    static let offsetPoints = 5.0
    static let maximumLayers = 3

    /// The offset in points for each leg id that runs along earlier legs of its day. Legs that share nothing are absent.
    ///
    /// A leg is offset when most of it lies on the earlier legs together (an out and back is a leg that lies partly on each of two
    /// earlier ones), by one offset for each earlier leg on the road along most of it, so three trips along one road are 5 and 10 pt
    /// apart.
    static func offsets(for legs: [LegValue]) -> [String: Double] {
        var out: [String: Double] = [:]
        var byDay: [Int: [LegValue]] = [:]
        for leg in legs where leg.path.count >= 2 {
            let earlier = byDay[leg.day] ?? []
            let layers = sharedLayers(of: leg.path, with: earlier.map(\.path))
            if layers > 0 { out[leg.id] = offsetPoints * Double(min(layers, maximumLayers)) }
            byDay[leg.day, default: []].append(leg)
        }
        return out
    }

    /// How many of `others` lie on the road along most of `path` (the commonest count over its sampled points), or 0 when under
    /// `coveredShare` of the sampled points lie on any of them.
    static func sharedLayers(of path: [Coordinate], with others: [[Coordinate]]) -> Int {
        let usable = others.filter { $0.count >= 2 }
        guard path.count >= 2, !usable.isEmpty else { return 0 }
        // Local flat metres around the leg's start: exact enough for the tens of metres that matter here.
        let origin = path[0]
        let cosLat = cos(origin.latitude * .pi / 180)
        let metersPerDegree = Coordinate.earthRadiusMeters * .pi / 180
        func flat(_ c: Coordinate) -> (x: Double, y: Double) {
            ((c.longitude - origin.longitude) * metersPerDegree * cosLat, (c.latitude - origin.latitude) * metersPerDegree)
        }
        let lines = usable.map { $0.map(flat) }
        let samples = sample(path, count: sampleCount).map(flat)
        var covered = 0
        var tally: [Int: Int] = [:]
        for p in samples {
            var layers = 0
            for line in lines where isNear(p, line) { layers += 1 }
            if layers > 0 { covered += 1; tally[layers, default: 0] += 1 }
        }
        guard Double(covered) / Double(samples.count) >= coveredShare else { return 0 }
        // The commonest depth, not the deepest: where two earlier legs meet end to end, one point is near both, and that is not a
        // road with two trips on it.
        return tally.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key ?? 0
    }

    /// True when `later` runs along `earlier` for almost all of its length, in either direction.
    static func covers(_ earlier: [Coordinate], _ later: [Coordinate]) -> Bool {
        sharedLayers(of: later, with: [earlier]) > 0
    }

    private static func isNear(_ p: (x: Double, y: Double), _ line: [(x: Double, y: Double)]) -> Bool {
        for i in 1..<line.count where distance(from: p, toSegment: line[i - 1], line[i]) <= toleranceMeters { return true }
        return false
    }

    /// Up to `count` points spread evenly along the path by index (the endpoints included).
    static func sample(_ path: [Coordinate], count: Int) -> [Coordinate] {
        guard path.count > count else { return path }
        return (0..<count).map { path[$0 * (path.count - 1) / (count - 1)] }
    }

    private static func distance(from p: (x: Double, y: Double), toSegment a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        let t = lengthSquared > 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared)) : 0
        let cx = a.x + t * dx, cy = a.y + t * dy
        return ((p.x - cx) * (p.x - cx) + (p.y - cy) * (p.y - cy)).squareRoot()
    }
}
