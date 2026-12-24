import Foundation
import IterCosts
import IterModel
import IterPlan

/// One square search area along the line. Transient (derived from Apple's road line): never `Codable`.
public struct CorridorTile: Hashable, Sendable, Identifiable {
    public var index: Int
    /// The tile's centre, s_k metres along the line.
    public var alongMeters: Int
    public var center: Coordinate
    /// The square of half-side `CorridorPlan.halfSideMeters`, widened 1% for the curvature inside a tile.
    public var region: GeoRegion

    public var id: Int { index }
}

/// Where a run searches. Transient: never `Codable`.
public struct CorridorPlan: Hashable, Sendable {
    public enum Limit: Hashable, Sendable {
        /// Every metre of the line is inside a tile.
        case none
        /// MapKit's radius is smaller than a tile and 36 requests reach only `coveredMeters` of the line.
        case partial
        /// MapKit's radius is not more than the half-width: no tile can hold the corridor's width.
        case radiusTooSmall
    }

    public var tiles: [CorridorTile]
    /// w, Δ and r, whole metres.
    public var halfWidthMeters: Int
    public var spacingMeters: Int
    public var halfSideMeters: Int
    /// g: the Apple requests per tile.
    public var groups: Int
    /// n·g: Apple requests for the run, never over `Corridor.requestCap`.
    public var requestCount: Int
    /// L, and how much of it the tiles cover.
    public var lengthMeters: Int
    public var coveredMeters: Int
    public var limit: Limit
    /// The tiles Find's open sources run on: at most 4, spread evenly, ⌊(k + ½)·n/4⌋ for k = 0…3, without repeats.
    public var openSourceTileIndexes: [Int]

    /// The covered part of the road, in whole miles and kilometres ("Searched about the first 179 mi"), nil unless `limit`
    /// is `.partial`. The road metres of every drive wholly covered, plus the cut drive's road metres in proportion to the plane
    /// metres covered, rounded once to whole metres and once to the whole unit (half up). A proportion, so it is never shown in tenths.
    public var coveredWhole: WholeUnits?
}

/// The corridor's tiles: squares along the line that together hold every point within the half-width of it.
public enum Corridor {
    /// w: a place more than this from the line is not along it.
    public static let halfWidthMeters = 8_000
    /// Δ before the request budget widens it.
    public static let spacingMeters = 40_000
    /// Apple requests per run, across all groups.
    public static let requestCap = 36
    /// Find's open sources run on at most this many tiles.
    public static let openSourceTiles = 4

    /// The tiles: Δ = 40,000 m, n = max(1, ⌈L/Δ⌉) and r = ⌈Δ/2⌉ + w, so a square of half-side r round each centre
    /// s_k = min(L, ⌊Δ(2k+1)/2⌋) holds every point within w of the line. When n·g > 36, n is cut to ⌊36/g⌋ and Δ widened to
    /// ⌈L/n⌉. When MapKit's radius is smaller than r, r = maxRadius and Δ = 2(maxRadius − w), and the 36 requests reach only the
    /// first n·Δ metres. An empty line or no groups gives no tiles.
    public static func plan(_ line: RouteLine, groups: Int, maxRadiusMeters: Int? = nil) -> CorridorPlan {
        let w = halfWidthMeters, length = line.lengthMeters
        func empty(_ limit: CorridorPlan.Limit) -> CorridorPlan {
            CorridorPlan(tiles: [], halfWidthMeters: w, spacingMeters: spacingMeters, halfSideMeters: spacingMeters / 2 + w,
                         groups: max(0, groups), requestCount: 0, lengthMeters: length, coveredMeters: 0, limit: limit,
                         openSourceTileIndexes: [], coveredWhole: nil)
        }
        guard groups > 0, groups <= requestCap, !line.isEmpty else { return empty(.none) }
        let most = requestCap / groups
        var spacing = spacingMeters
        var count = max(1, ceilDiv(length, spacing))
        if count > most {
            count = most
            spacing = ceilDiv(length, count)
            count = max(1, ceilDiv(length, spacing))
        }
        var halfSide = ceilDiv(spacing, 2) + w
        var covered = length
        var limit = CorridorPlan.Limit.none
        if let maxRadius = maxRadiusMeters, maxRadius < halfSide {
            guard maxRadius > w else { return empty(.radiusTooSmall) }
            halfSide = maxRadius
            spacing = 2 * (maxRadius - w)
            count = max(1, ceilDiv(length, spacing))
            if count > most {
                count = most
                covered = min(length, count * spacing)
                if covered < length { limit = .partial }
            }
        }
        let latitudeDelta = 2 * Double(halfSide) * 1.01 / metersPerDegree
        let tiles: [CorridorTile] = (0..<count).compactMap { k in
            let along = min(length, spacing * (2 * k + 1) / 2)
            guard let center = line.point(atAlong: Double(along)) else { return nil }
            let longitudeDelta = latitudeDelta / cos(center.latitude * .pi / 180)
            return CorridorTile(index: k, alongMeters: along, center: center,
                                region: GeoRegion(center: center, latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta))
        }
        var spread: [Int] = []
        for k in 0..<openSourceTiles {
            let index = (2 * k + 1) * count / (2 * openSourceTiles)
            if !spread.contains(index) { spread.append(index) }
        }
        return CorridorPlan(tiles: tiles, halfWidthMeters: w, spacingMeters: spacing, halfSideMeters: halfSide, groups: groups,
                            requestCount: count * groups, lengthMeters: length, coveredMeters: covered, limit: limit,
                            openSourceTileIndexes: spread,
                            coveredWhole: limit == .partial ? roadWhole(ofFirst: covered, on: line) : nil)
    }

    /// A degree of latitude in `PolylineProjection`'s plane: 6,371,000·π/180 = 111,194.93 m.
    public static var metersPerDegree: Double { PlaneLine.metersPerDegree }

    /// The road distance of the first `planeMeters` of the line, in whole miles and kilometres: the road metres of every drive wholly
    /// covered plus the cut drive's road metres in proportion, rounded once to whole metres and once to the whole unit (half up).
    static func roadWhole(ofFirst planeMeters: Int, on line: RouteLine) -> WholeUnits {
        var meters = 0.0
        for (index, leg) in line.legs.enumerated() {
            let end = line.offsets[index] + leg.lengthMeters
            guard leg.leg.meters.isFinite, leg.leg.meters >= 0 else { return WholeUnits(miles: nil, kilometers: nil) }
            if Double(planeMeters) >= end {
                meters += leg.leg.meters
                continue
            }
            let fraction = leg.lengthMeters > 0 ? max(0, Double(planeMeters) - line.offsets[index]) / leg.lengthMeters : 0
            meters += leg.leg.meters * fraction
            break
        }
        let whole = WholeMeters.of(meters)
        return WholeUnits(miles: DetourMath.roundDiv(whole * 1_000, 1_609_344), kilometers: DetourMath.roundDiv(whole, 1_000))
    }

    static func ceilDiv(_ a: Int, _ b: Int) -> Int { (a + b - 1) / b }
}
