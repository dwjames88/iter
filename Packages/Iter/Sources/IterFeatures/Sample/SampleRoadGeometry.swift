import Foundation
import IterModel
import IterSources
import IterSourcesLive

/// `-IterSampleRoads YES`: the sample router answering the Montana fixture's five drives with their road geometry from the live provider,
/// so a show of the sample trip draws its drives along the roads (DESIGN.md 3.4 "Route", acceptance 3.8 item 6) instead of as straight
/// segments. The fixture cannot carry the geometry: it is Apple Maps data, which Iter may keep in memory only (Attachment 6, 2.5).
///
/// - Seconds and metres stay the fixture's, so every figure of the sample is the one SAMPLE-DATA section 6 gives; only the path comes from
///   the live provider.
/// - The path is returned to the caller and goes no further than the drive fetcher's cache, in memory. This type keeps nothing (two
///   `let`s), writes nothing and logs nothing.
/// - The live provider is asked with no departure time: geometry does not depend on it, and the show's clock is months from the real one.
/// - Only the fixture's five drives ask the live provider. Every other pair is the sample's own straight-line estimate, dashed on the map.
/// - No switch, no network, a failure, or an answer with no road geometry (two points or fewer): the fixture's own answer, whose path is
///   the straight segment between its ends, which the map draws dashed (`BuildMapLeg.isEstimate`: a segment with fewer than three points).
/// - Tests and reference pictures never pass the switch; the sample router they get asks the live provider nothing.
public struct SampleRoadGeometry: RoutingProvider {
    public static let switchName = "-IterSampleRoads"

    public var descriptor: SourceDescriptor { base.descriptor }
    private let base: SampleRouting
    private let roads: any RoutingProvider

    public init(base: SampleRouting = SampleRouting(), roads: any RoutingProvider) {
        self.base = base
        self.roads = roads
    }

    /// Whether the process's arguments carry `-IterSampleRoads YES` (or true, or 1), read as `LaunchOptions` reads a flag.
    public static func isRequested(in arguments: [String]) -> Bool {
        guard let index = arguments.firstIndex(of: switchName), index + 1 < arguments.count else { return false }
        return ["yes", "true", "1"].contains(arguments[index + 1].lowercased())
    }

    /// The router a sample container is given: the plain sample router, unless the switch is there, and then the sample router with roads
    /// from `roads` (the live provider, made only when the switch is there).
    public static func routing(arguments: [String], roads: () -> any RoutingProvider = { MapKitDirections() }) -> any RoutingProvider {
        guard isRequested(in: arguments) else { return SampleRouting() }
        return SampleRoadGeometry(roads: roads())
    }

    public func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
        let answer = try await base.route(from: from, to: to, departing: departing)
        // Only a fixture drive (the sample's one routed answer) asks for roads; every other pair is an estimate and stays one.
        guard !answer.isEstimate else { return answer }
        do {
            // No departure: the road does not depend on it, and a show runs on the sample's clock, months from the real one, which MapKit
            // refuses to price (the first run on the simulator drew no road). The answer keeps the caller's departure (the fixture's).
            let road = try await roads.route(from: from, to: to, departing: nil)
            guard road.path.count > 2 else { return answer }
            var routed = answer
            routed.path = road.path
            return routed
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return answer
        }
    }

    public func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA {
        try await base.eta(from: from, to: to, departing: departing)
    }
}
