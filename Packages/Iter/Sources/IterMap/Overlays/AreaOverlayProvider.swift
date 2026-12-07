import Foundation
import IterFeatures
import IterModel
import MapKit

/// The searched area (DESIGN.md 3.4): each ring a polygon with no fill, a 1.5 pt ink line dashed 6 4 over a 4 pt casing, so the edge
/// reads over satellite and over the pale standard map alike.
@MainActor
final class AreaOverlayProvider: MapOverlayProviding {
    enum Part: Sendable { case casing, edge }

    struct Style: Hashable, Sendable {
        var part: Part
        var palette: OverlayPalette.Key
    }

    static let casingWidth = 4.0
    static let edgeWidth = 1.5
    static let edgeDash: [NSNumber] = [6, 4]

    enum Order {
        static let casing = 200
        static let edge = 210
    }

    /// The part and scheme each polygon was made for, by object, so a renderer can be told what to draw without subclassing
    /// `MKPolygon`.
    private let styles = NSMapTable<MKPolygon, StyleBox>.weakToStrongObjects()
    private final class StyleBox { let style: Style; let palette: OverlayPalette; init(_ s: Style, _ p: OverlayPalette) { style = s; palette = p } }

    func overlaySpecs(for context: MapDrawContext) -> [MapOverlaySpec] {
        let rings = context.layers.areaOutline.filter { $0.count >= 3 }
        guard !rings.isEmpty else { return [] }
        let palette = OverlayPalette(environment: context.environment)
        let key = OverlayPalette.key(for: context.environment)
        var specs: [MapOverlaySpec] = []
        var hasher = Hasher()
        for ring in rings { hasher.combine(ring.count); for c in ring { hasher.combine(c.latitude); hasher.combine(c.longitude) } }
        let shape = hasher.finalize()
        for (part, order, name) in [(Part.casing, Order.casing, "area-casing"), (.edge, Order.edge, "area")] {
            let style = Style(part: part, palette: key)
            for (i, ring) in rings.enumerated() {
                specs.append(MapOverlaySpec(id: "\(name):\(i)", level: .aboveRoads, order: order, revision: AreaRevision(shape: shape, style: style)) { [weak self] in
                    var coordinates = ring.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                    let polygon = MKPolygon(coordinates: &coordinates, count: coordinates.count)
                    self?.styles.setObject(StyleBox(style, palette), forKey: polygon)
                    return polygon
                })
            }
        }
        return specs
    }

    func renderer(for overlay: any MKOverlay) -> MKOverlayRenderer? {
        guard let polygon = overlay as? MKPolygon, let box = styles.object(forKey: polygon) else { return nil }
        let renderer = MKPolygonRenderer(polygon: polygon)
        renderer.fillColor = nil
        renderer.lineJoin = .round
        switch box.style.part {
        case .casing:
            renderer.strokeColor = PlatformColors.color(box.palette.casing)
            renderer.lineWidth = Self.casingWidth
        case .edge:
            renderer.strokeColor = PlatformColors.color(box.palette.ink)
            renderer.lineWidth = Self.edgeWidth
            renderer.lineDashPattern = Self.edgeDash
            renderer.lineCap = .butt
        }
        return renderer
    }
}

struct AreaRevision: Hashable {
    var shape: Int
    var style: AreaOverlayProvider.Style
}
