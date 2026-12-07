import Foundation
import IterFeatures
import IterModel
import MapKit

/// The light-direction lines of the selected place (DESIGN.md 3.4), over the labels' level so the rays cross the map but never a
/// pin's name. The labels at their ends are annotations (Core); this draws the lines to the same end points.
///
/// Each line runs from the place for 0.42 of the visible map's shorter side and is worked out when the camera settles, never
/// during a gesture (`dependsOnSettledCamera`). Over 300 km of visible span they hide, because they would mean nothing there.
@MainActor
final class LightLinesOverlayProvider: MapOverlayProviding {
    static let owner = "light"
    var dependsOnSettledCamera: Bool { true }

    enum Order {
        static let casing = 100
        static let line = 200
    }

    /// A great circle from the place, as points: a geodesic, so a long ray curves as it should.
    private static let steps = 12

    func overlaySpecs(for context: MapDrawContext) -> [MapOverlaySpec] {
        guard let light = context.layers.lightDirection, let region = context.visibleRegion,
              region.spanMeters <= AnnotationFlattener.lightDirectionMaximumSpanMeters else { return [] }
        let palette = OverlayPalette(environment: context.environment)
        let key = OverlayPalette.key(for: context.environment)
        let metersPerDegree = Coordinate.earthRadiusMeters * .pi / 180
        let shorter = min(region.latitudeDelta * metersPerDegree, region.longitudeDelta * metersPerDegree * cos(region.center.latitude * .pi / 180))
        // Rounded to 10 m so a settle that moved the span by a hair does not put every line back.
        let length = (shorter * AnnotationFlattener.lightLineFraction / 10).rounded() * 10
        guard length > 0 else { return [] }

        var specs: [MapOverlaySpec] = []
        for line in light.lines {
            let style = Self.style(for: line.kind, palette: palette)
            let path = Self.path(from: light.origin, bearing: line.bearing, meters: length)
            if let casing = style.casing {
                specs.append(spec("light-casing:\(line.kind.rawValue)", order: Order.casing, origin: light.origin, bearing: line.bearing,
                                  length: length, key: key, style: casing, path: path))
            }
            specs.append(spec("light:\(line.kind.rawValue)", order: Order.line, origin: light.origin, bearing: line.bearing, length: length,
                              key: key, style: style.line, path: path))
        }
        return specs
    }

    func renderer(for overlay: any MKOverlay) -> MKOverlayRenderer? {
        guard let line = overlay as? LineOverlay, line.owner == Self.owner else { return nil }
        return LineRenderer(line: line)
    }

    struct Styles {
        var line: LineStyle
        var casing: LineStyle?
    }

    /// The table of 3.4.
    static func style(for kind: LightLine.Kind, palette: OverlayPalette) -> Styles {
        switch kind {
        case .sunrise, .sunset:
            return Styles(line: LineStyle(width: 2.5, color: palette.sun), casing: LineStyle(width: 5.5, color: palette.casing))
        case .sunNow:
            return Styles(line: LineStyle(width: 4, color: palette.sun, endDot: 10), casing: LineStyle(width: 7, color: palette.casing))
        case .moonrise, .moonset:
            return Styles(line: LineStyle(width: 2, color: palette.moon, dash: [2, 5], roundCaps: false), casing: nil)
        case .milkyWayCore:
            return Styles(line: LineStyle(width: 2, color: palette.moon, dash: [1, 4], roundCaps: true), casing: nil)
        }
    }

    static func path(from origin: Coordinate, bearing: Double, meters: Double) -> [Coordinate] {
        (0...steps).map { PathGeometry.destination(from: origin, bearing: bearing, meters: meters * Double($0) / Double(steps)) }
    }

    private func spec(_ id: String, order: Int, origin: Coordinate, bearing: Double, length: Double, key: OverlayPalette.Key,
                      style: LineStyle, path: [Coordinate]) -> MapOverlaySpec {
        let revision = LightRevision(origin: [origin.latitude, origin.longitude], bearing: bearing, length: length, style: style, key: key)
        return MapOverlaySpec(id: id, level: .aboveLabels, order: order, revision: revision) {
            LineOverlay(owner: Self.owner, coordinates: path, style: style)
        }
    }
}

struct LightRevision: Hashable {
    var origin: [Double]
    var bearing: Double
    var length: Double
    var style: LineStyle
    var key: OverlayPalette.Key
}
