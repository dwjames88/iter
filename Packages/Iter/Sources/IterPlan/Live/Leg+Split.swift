import IterModel

extension Leg {
    /// A drive split where a stop added beside it lies, while the stop's own two drives are not yet known. Both halves are estimates,
    /// drawn as `[whole.from, via]` and `[via, whole.to]`. One fact decides how the drive is split: whether Iter knows where the road
    /// is. What a row or an Add confirmation shows as the detour is what the split adds, read through the schedule.
    ///
    /// **The road is known** (`whole` is routed and its path has two or more points, of some length):
    /// - The stop is projected onto `whole.path` (`PolylineProjection.project`). This gives f, the share of the path's length up to
    ///   the nearest point, and c, the stop's distance off the road in whole metres (`DetourEstimate.wholeMeters`). Let m =
    ///   `DetourEstimate.minutes(crossTrackMeters: c)`.
    /// - The run between the road and the stop is 30·m seconds and 1.3·c metres each way.
    /// - `first` is f of the measured seconds and metres, plus one run. `second` is the measured remainder, plus one run back.
    /// - The totals are `whole.seconds + 60·m` and `whole.meters + 2.6·c` exactly. The half with the larger share is computed from its
    ///   share and the other is the total less it, so the two always add up to the totals.
    /// - A stop beyond an end of the drive projects onto that end (f = 0 or 1), so one half is the run alone.
    ///
    /// **The road is not known** (`whole` is an estimate, or it has no path, or a path of no length). A straight line between the
    /// stops is not a road, so a stop's distance from it is never read as a detour.
    /// - Let a and b be the house's straight-line estimates (`Leg.estimate`) from `whole.from` to the stop and from the stop to
    ///   `whole.to`, and d the one from end to end.
    /// - The totals are the whole plus the straight-line excess: `whole.seconds + max(0, a + b − d)` in seconds, and the same in
    ///   metres.
    /// - Both halves are the pair scaled by one ratio, total ÷ (a + b), so they keep the proportion of a to b (the same in seconds as
    ///   in metres, since an estimate's time is its distance at one speed). For an estimated whole the ratio is exactly 1 and the
    ///   halves are exactly a and b, the straight-line pair the timeline shows for two unrouted drives. A routed whole with no path
    ///   keeps its time and gains the excess.
    /// - A stop at both ends at once (a + b = 0) puts the whole total after it.
    public static func estimates(splitting whole: Leg, at via: Coordinate) -> (first: Leg, second: Leg) {
        if !whole.isEstimate, whole.path.count >= 2,
           let projection = PolylineProjection.project(via, onto: whole.path), projection.lengthMeters > 0 {
            return alongTheRoad(whole, at: via, projection)
        }
        return offAStraightLine(whole, at: via)
    }

    /// The road is known: the share along the path, plus the house's run out to the stop and back.
    private static func alongTheRoad(_ whole: Leg, at via: Coordinate, _ projection: PathProjection) -> (first: Leg, second: Leg) {
        let c = DetourEstimate.wholeMeters(offTheRoad: projection.crossTrackMeters)
        let runSeconds = 30 * Double(DetourEstimate.minutes(crossTrackMeters: c))
        let runMeters = DetourEstimate.meters(crossTrackMeters: c) / 2
        let f = min(1, max(0, projection.alongMeters / projection.lengthMeters))
        let totalSeconds = whole.seconds + 2 * runSeconds
        let totalMeters = whole.meters + 2 * runMeters

        let firstSeconds: Double, firstMeters: Double, secondSeconds: Double, secondMeters: Double
        if f >= 0.5 {
            firstSeconds = whole.seconds * f + runSeconds
            firstMeters = whole.meters * f + runMeters
            secondSeconds = totalSeconds - firstSeconds
            secondMeters = totalMeters - firstMeters
        } else {
            let rest = 1 - f
            secondSeconds = whole.seconds * rest + runSeconds
            secondMeters = whole.meters * rest + runMeters
            firstSeconds = totalSeconds - secondSeconds
            firstMeters = totalMeters - secondMeters
        }
        return (half(whole.from, via, firstSeconds, firstMeters), half(via, whole.to, secondSeconds, secondMeters))
    }

    /// The road is not known: the whole plus the straight-line excess, in the proportion of the straight-line pair.
    private static func offAStraightLine(_ whole: Leg, at via: Coordinate) -> (first: Leg, second: Leg) {
        let a = estimate(from: whole.from, to: via), b = estimate(from: via, to: whole.to)
        let direct = estimate(from: whole.from, to: whole.to)
        let pairSeconds = a.seconds + b.seconds, pairMeters = a.meters + b.meters
        let totalSeconds = whole.seconds + max(0, pairSeconds - direct.seconds)
        let totalMeters = whole.meters + max(0, pairMeters - direct.meters)
        guard pairSeconds > 0, pairMeters > 0 else {
            return (half(whole.from, via, 0, 0), half(via, whole.to, totalSeconds, totalMeters))
        }
        let ratio = totalSeconds / pairSeconds, metresRatio = totalMeters / pairMeters
        return (half(whole.from, via, a.seconds * ratio, a.meters * metresRatio),
                half(via, whole.to, b.seconds * ratio, b.meters * metresRatio))
    }

    private static func half(_ from: Coordinate, _ to: Coordinate, _ seconds: Double, _ meters: Double) -> Leg {
        Leg(from: from, to: to, seconds: seconds, meters: meters, isEstimate: true, path: [from, to])
    }
}
