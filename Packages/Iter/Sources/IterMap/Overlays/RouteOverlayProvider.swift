import Foundation
import IterFeatures
import IterModel
import MapKit

/// The trip's route (DESIGN.md 3.4): one line per leg from its stored road path, a casing under the active day's, the other days
/// thin and quiet, estimated legs straight and dashed, and in Go the part already driven in the inactive colour.
///
/// Drawn bottom to top inside `.aboveRoads`: other days, then the active day, then the selected leg, then Go. (The design table
/// lists the active day before the other days; a thin grey line over the active one would cut a stripe through it wherever two days
/// share a road, so the other days sit below. The widths and colours are the table's.)
@MainActor
final class RouteOverlayProvider: MapOverlayProviding {
    static let owner = "route"

    /// The widths of 3.4, in points.
    enum Width {
        static let activeCasing = 7.0
        static let active = 4.0
        static let selectedCasing = 8.0
        static let selected = 5.0
        static let inactive = 3.0
    }

    /// The dash of an estimated leg (3.4: "dashed 4 3").
    static let estimatedDash = [4.0, 3.0]

    /// Stacking inside the level. Gaps leave room for the providers that draw beside this one.
    enum Order {
        static let otherDays = 300
        static let activeCasing = 400
        static let active = 500
        static let selectedCasing = 600
        static let selected = 650
        static let goDrivenCasing = 700
        static let goDriven = 710
        static let goRemainingCasing = 720
        static let goRemaining = 730
    }

    private var offsetCache: (legs: [LegValue], offsets: [String: Double])?

    func overlaySpecs(for context: MapDrawContext) -> [MapOverlaySpec] {
        let palette = OverlayPalette(environment: context.environment)
        let key = OverlayPalette.key(for: context.environment)
        var specs: [MapOverlaySpec] = []

        if let trip = context.layers.trip {
            let offsets = coincidentOffsets(trip.legs)
            for leg in trip.legs where leg.path.count >= 2 {
                let path = Self.path(of: leg, in: trip, clusters: context.stopClusters)
                guard path.count >= 2 else { continue }
                let inActiveDay = trip.activeDay.map { $0 == leg.day } ?? true
                let isSelected = trip.selectedLegID == leg.id
                let offset = offsets[leg.id] ?? 0
                let dash = leg.isEstimated ? Self.estimatedDash : []
                if inActiveDay || isSelected {
                    let casingWidth = isSelected ? Width.selectedCasing : Width.activeCasing
                    let lineWidth = isSelected ? Width.selected : Width.active
                    specs.append(line("route-casing:\(leg.id)", order: isSelected ? Order.selectedCasing : Order.activeCasing,
                                      coordinates: path, key: key,
                                      style: LineStyle(width: casingWidth, color: palette.casing, dash: [], roundCaps: true, offset: offset)))
                    specs.append(line("route:\(leg.id)", order: isSelected ? Order.selected : Order.active, coordinates: path, key: key,
                                      style: LineStyle(width: lineWidth, color: palette.routeActive, dash: dash, roundCaps: dash.isEmpty,
                                                       offset: offset)))
                } else {
                    specs.append(line("route:\(leg.id)", order: Order.otherDays, coordinates: path, key: key,
                                      style: LineStyle(width: Width.inactive, color: palette.routeInactive, dash: dash,
                                                       roundCaps: dash.isEmpty, offset: offset)))
                }
            }
        }

        if let go = context.layers.go {
            if go.drivenPath.count >= 2 {
                specs.append(line("go-driven-casing", order: Order.goDrivenCasing, coordinates: go.drivenPath, key: key,
                                  style: LineStyle(width: Width.activeCasing, color: palette.casing)))
                specs.append(line("go-driven", order: Order.goDriven, coordinates: go.drivenPath, key: key,
                                  style: LineStyle(width: Width.active, color: palette.routeInactive)))
            }
            if go.remainingPath.count >= 2 {
                specs.append(line("go-remaining-casing", order: Order.goRemainingCasing, coordinates: go.remainingPath, key: key,
                                  style: LineStyle(width: Width.activeCasing, color: palette.casing)))
                specs.append(line("go-remaining", order: Order.goRemaining, coordinates: go.remainingPath, key: key,
                                  style: LineStyle(width: Width.active, color: palette.routeActive)))
            }
        }
        return specs
    }

    /// The path as drawn. A stop that is in a cluster is not drawn where it is, so the leg that ends at it ends at the cluster instead:
    /// the end of the path that is at the stop is the cluster's coordinate (the picture is above the line and hides the join), and no
    /// end of a drawn leg is left in empty map. The end is replaced and not added to: a line that went to the member's own coordinate
    /// and on to the cluster would turn there, in empty map, short of the picture (a stub beside the capsule). A leg whose two ends are
    /// in one cluster has no path at all: it is not drawn. A routed path keeps every other point it has.
    static func path(of leg: LegValue, in trip: TripLayer, clusters: [UUID: ClusterEngine.StopCluster]) -> [Coordinate] {
        guard !clusters.isEmpty, leg.path.count > 1, let ends = trip.endStops(of: leg) else { return leg.path }
        let from = clusters[ends.from.stopID], to = clusters[ends.to.stopID]
        if let from, let to, from.id == to.id { return [] }
        var path = leg.path
        if let from { path[0] = from.coordinate }
        if let to { path[path.count - 1] = to.coordinate }
        return path
    }

    func renderer(for overlay: any MKOverlay) -> MKOverlayRenderer? {
        guard let line = overlay as? LineOverlay, line.owner == Self.owner else { return nil }
        return LineRenderer(line: line)
    }

    // MARK: Pieces

    /// A spec for one line. Its revision holds everything the line is made from: the path, the style, and the scheme and contrast
    /// the colours were resolved for. A path of thousands of points is hashed, not compared, so a revision is cheap to hold.
    private func line(_ id: String, order: Int, coordinates: [Coordinate], key: OverlayPalette.Key, style: LineStyle) -> MapOverlaySpec {
        var hasher = Hasher()
        hasher.combine(coordinates.count)
        for c in coordinates { hasher.combine(c.latitude); hasher.combine(c.longitude) }
        let revision = LineRevision(pathHash: hasher.finalize(), style: style, key: key)
        return MapOverlaySpec(id: id, level: .aboveRoads, order: order, revision: revision) {
            LineOverlay(owner: Self.owner, coordinates: coordinates, style: style)
        }
    }

    private func coincidentOffsets(_ legs: [LegValue]) -> [String: Double] {
        if let cache = offsetCache, cache.legs == legs { return cache.offsets }
        let offsets = LegCoincidence.offsets(for: legs)
        offsetCache = (legs, offsets)
        return offsets
    }
}

/// What makes a line the same line: its path, its style, and the scheme and contrast of its colours.
struct LineRevision: Hashable {
    var pathHash: Int
    var style: LineStyle
    var key: OverlayPalette.Key
}
