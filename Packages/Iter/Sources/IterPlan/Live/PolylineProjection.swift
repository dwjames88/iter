import Foundation
import IterModel

/// Where a position falls against a path, in `PolylineProjection`'s plane. A value of the moment: nothing here is stored.
public struct PathProjection: Hashable, Sendable {
    /// The distance from the position to the nearest point of the path.
    public var crossTrackMeters: Double
    /// The path length from the path's start to that nearest point.
    public var alongMeters: Double
    /// The path length from that nearest point to the path's end.
    public var remainingMeters: Double
    /// The whole path's length.
    public var lengthMeters: Double
    /// The segment the nearest point is on (from `path[segmentIndex]` to `path[segmentIndex + 1]`).
    public var segmentIndex: Int
    /// Where on that segment, 0 at its start and 1 at its end.
    public var segmentFraction: Double

    public init(crossTrackMeters: Double, alongMeters: Double, remainingMeters: Double, lengthMeters: Double, segmentIndex: Int,
                segmentFraction: Double) {
        self.crossTrackMeters = crossTrackMeters
        self.alongMeters = alongMeters
        self.remainingMeters = remainingMeters
        self.lengthMeters = lengthMeters
        self.segmentIndex = segmentIndex
        self.segmentFraction = segmentFraction
    }
}

/// A point against a road line, the one derivation Go's offline ETA and the corridor search share. Pure.
///
/// Each segment is measured in its own equirectangular frame: x = Δλ·π/180·cos(φ̄)·R east and y = Δφ·π/180·R north, with φ̄ the
/// segment's mean latitude and R = 6,371,000 m. The position is projected onto every segment (t = clamp(AX·AB / |AB|², 0, 1),
/// c = |AX − t·AB|); the nearest segment wins and the first one wins a tie. There is no distance cap here: a caller that wants
/// one tests `crossTrackMeters` (`OfflineETA` keeps its 2 km). Moved verbatim from `OfflineETA.estimate(from:along:)`.
public enum PolylineProjection {
    private static let earthRadius = 6_371_000.0

    /// The projection of `position` onto `path`. nil when the path has fewer than two points or no length.
    public static func project(_ position: Coordinate, onto path: [Coordinate]) -> PathProjection? {
        guard path.count >= 2 else { return nil }
        var lengths: [Double] = []
        var frames: [Double] = []
        for (a, b) in zip(path, path.dropFirst()) {
            let cosLat = cos((a.latitude + b.latitude) / 2 * .pi / 180)
            frames.append(cosLat)
            lengths.append(vector(from: a, to: b, cosLat: cosLat).length)
        }
        let total = lengths.reduce(0, +)
        guard total > 0 else { return nil }

        var best: (index: Int, t: Double, cross: Double)?
        for i in 0..<lengths.count {
            let a = path[i]
            let ab = vector(from: a, to: path[i + 1], cosLat: frames[i])
            let ap = vector(from: a, to: position, cosLat: frames[i])
            let len2 = ab.x * ab.x + ab.y * ab.y
            let t = len2 > 0 ? min(1, max(0, (ap.x * ab.x + ap.y * ab.y) / len2)) : 0
            let dx = ap.x - t * ab.x, dy = ap.y - t * ab.y
            let cross = (dx * dx + dy * dy).squareRoot()
            if best == nil || cross < best!.cross { best = (i, t, cross) }
        }
        guard let best else { return nil }
        let along = lengths[..<best.index].reduce(0, +) + best.t * lengths[best.index]
        let remaining = (1 - best.t) * lengths[best.index] + lengths[(best.index + 1)...].reduce(0, +)
        return PathProjection(crossTrackMeters: best.cross, alongMeters: along, remainingMeters: remaining, lengthMeters: total,
                              segmentIndex: best.index, segmentFraction: best.t)
    }

    /// Metres east and north from `a` to `b`, equirectangular at the given cosine of latitude.
    private static func vector(from a: Coordinate, to b: Coordinate, cosLat: Double) -> (x: Double, y: Double, length: Double) {
        let x = (b.longitude - a.longitude) * .pi / 180 * cosLat * earthRadius
        let y = (b.latitude - a.latitude) * .pi / 180 * earthRadius
        return (x, y, (x * x + y * y).squareRoot())
    }
}
