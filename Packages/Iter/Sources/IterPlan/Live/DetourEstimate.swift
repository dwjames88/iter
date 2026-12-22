/// The house estimate of a detour to a place beside a drive whose road is known: from the road out to the place and back, at the
/// house's straight-line rate (`Leg.estimate`: 1.3 times the straight line, at 70 km/h). Read only by `Leg.estimates(splitting:at:)`,
/// so a row, an added stop's confirmation and the timeline all take it from the same split.
public enum DetourEstimate {
    /// A place's distance off the road in whole metres: the one rounding (half up) of a projection's cross-track distance
    /// (`PolylineProjection.project`). Every figure after it is integer arithmetic on this.
    public static func wholeMeters(offTheRoad meters: Double) -> Int {
        guard meters.isFinite, meters > 0 else { return 0 }
        return Int(meters.rounded(.toNearestOrAwayFromZero))
    }

    /// The detour's minutes as shown: out and back, 2 × 1.3 × c metres at 70 km/h, rounded half up once. In integers that is
    /// 39c ÷ 17,500: 224 m is 0, 225 m is 1, 3,000 m is 7, 8,000 m is 18.
    public static func minutes(crossTrackMeters c: Int) -> Int {
        let n = 39 * max(0, c)
        return (2 * n + 17_500) / (2 * 17_500)
    }

    /// The detour's metres, out and back: 2 × 1.3 × c = 2.6c.
    public static func meters(crossTrackMeters c: Int) -> Double { Double(26 * max(0, c)) / 10 }
}
