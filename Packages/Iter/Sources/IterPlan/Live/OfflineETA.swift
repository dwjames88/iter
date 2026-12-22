import Foundation
import IterModel

/// What is left of a planned leg, measured along its stored route line.
public struct OfflineEstimate: Codable, Hashable, Sendable {
    /// The leg's planned time scaled by `fractionRemaining`.
    public var seconds: TimeInterval
    /// The leg's planned distance scaled by `fractionRemaining`.
    public var meters: Double
    /// Remaining path length over total path length, 0...1.
    public var fractionRemaining: Double
    /// How far the position is from the route line.
    public var crossTrackMeters: Double
    /// True when the position is within `OfflineETA.maxCrossTrackMeters` of the line (always true for a returned estimate).
    public var isAlongRoute: Bool

    public init(seconds: TimeInterval, meters: Double, fractionRemaining: Double, crossTrackMeters: Double, isAlongRoute: Bool) {
        self.seconds = seconds
        self.meters = meters
        self.fractionRemaining = fractionRemaining
        self.crossTrackMeters = crossTrackMeters
        self.isAlongRoute = isAlongRoute
    }
}

/// ETA without a network: the planned leg time scaled by progress along the stored route line (blueprint §10.7). Pure.
public enum OfflineETA {
    /// Further than this from the route line and the position is not considered to be on the route.
    public static let maxCrossTrackMeters: Double = 2000

    /// Projects `position` onto `leg.path` (`PolylineProjection.project`, the one projection). Nil when the path has fewer than two
    /// points, has no length, or the position is more than `maxCrossTrackMeters` from it (the caller then falls back to a
    /// straight line).
    public static func estimate(from position: Coordinate, along leg: Leg) -> OfflineEstimate? {
        guard let projection = PolylineProjection.project(position, onto: leg.path),
              projection.crossTrackMeters <= maxCrossTrackMeters else { return nil }
        let fraction = min(1, max(0, projection.remainingMeters / projection.lengthMeters))
        return OfflineEstimate(seconds: leg.seconds * fraction, meters: leg.meters * fraction, fractionRemaining: fraction,
                               crossTrackMeters: projection.crossTrackMeters, isAlongRoute: true)
    }

    /// An ETA from `position` to `destination`: along the planned leg's route line when the position is on it, else a straight
    /// line (`Leg.estimate`, × 1.3 at 70 km/h). Departing is `now`; arrival is `now` plus the drive.
    public static func eta(from position: Coordinate, to destination: Coordinate, plannedLeg: Leg?, now: Date) -> (eta: ETA, isAlongRoute: Bool) {
        if let plannedLeg, let along = estimate(from: position, along: plannedLeg) {
            return (ETA(seconds: along.seconds, arrival: now.addingTimeInterval(along.seconds), departing: now), true)
        }
        let seconds = Leg.estimate(from: position, to: destination).seconds
        return (ETA(seconds: seconds, arrival: now.addingTimeInterval(seconds), departing: now), false)
    }
}
