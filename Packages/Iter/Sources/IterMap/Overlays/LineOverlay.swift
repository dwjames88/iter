import CoreGraphics
import CoreLocation
import Foundation
import IterModel
import MapKit

/// How a line is stroked. Every size is in screen points.
struct LineStyle: Hashable, Sendable {
    var width: Double
    var color: OverlayColor
    /// On and off lengths. Empty is solid.
    var dash: [Double] = []
    /// Round caps for solid and dotted lines; dashes keep square ends so their length reads as drawn.
    var roundCaps = true
    /// Points to the right of the direction of travel (DESIGN.md 3.2: where two legs of one day share a road, the later one is
    /// drawn 5 pt to its right-hand side, so the order of the day reads from the direction marks).
    var offset: Double = 0
    /// A filled dot of this diameter at the last point (the sun-now line, 3.4).
    var endDot: Double = 0
}

/// A line the map draws: a route leg, the driven part of a leg, a light-direction line. It is an `MKOverlay` of its own rather than
/// an `MKPolyline` because a leg's offset and a dot at its end are measured in screen points and so must be worked out when the line
/// is drawn, at the zoom it is drawn at; `MKPolylineRenderer` has no way to do either.
///
/// Immutable, and made only of numbers: MapKit draws overlays on a background queue.
final class LineOverlay: NSObject, MKOverlay {
    /// Which provider made it, so each provider claims only its own in `renderer(for:)`.
    let owner: String
    let points: [MKMapPoint]
    let style: LineStyle
    let coordinate: CLLocationCoordinate2D
    let boundingMapRect: MKMapRect

    init(owner: String, coordinates: [Coordinate], style: LineStyle) {
        self.owner = owner
        self.style = style
        let mapPoints = coordinates.map { MKMapPoint(CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)) }
        points = mapPoints
        var rect = MKMapRect.null
        for p in mapPoints { rect = rect.union(MKMapRect(origin: p, size: MKMapSize(width: 0, height: 0))) }
        if rect.isNull { rect = MKMapRect(origin: MKMapPoint(x: 0, y: 0), size: MKMapSize(width: 0, height: 0)) }
        // A line is wider than the box of its points. MapKit draws only the tiles that meet the bounding box, so it is grown by more
        // than the widest stroke could reach: a share of the box itself (the stroke is a fixed number of screen points, so at a far
        // zoom it is a large part of the box) and a floor for short lines.
        let pad = max(rect.size.width, rect.size.height) * 0.02 + 1500
        boundingMapRect = rect.insetBy(dx: -pad, dy: -pad)
        coordinate = MKMapPoint(x: boundingMapRect.midX, y: boundingMapRect.midY).coordinate
        super.init()
    }
}

/// Draws a `LineOverlay`: its points as one stroked path, offset to the right where asked, with a dot at the end where asked.
final class LineRenderer: MKOverlayRenderer {
    private let line: LineOverlay

    init(line: LineOverlay) {
        self.line = line
        super.init(overlay: line)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let style = line.style
        guard line.points.count >= 2, zoomScale > 0 else { return }
        let scale = Double(zoomScale)
        // The stroke is wider than the points; cull by the tile grown by the stroke.
        let reach = (style.width / 2 + abs(style.offset) + max(style.endDot, 0)) / scale
        let visible = mapRect.insetBy(dx: -reach * 2, dy: -reach * 2)
        let path = Self.path(points: line.points, offset: style.offset / scale, visible: visible, convert: { point(for: $0) })
        context.saveGState()
        context.setStrokeColor(style.color.cgColor)
        context.setLineWidth(style.width / scale)
        context.setLineJoin(.round)
        context.setLineCap(style.roundCaps ? .round : .butt)
        if !style.dash.isEmpty { context.setLineDash(phase: 0, lengths: style.dash.map { $0 / scale }) }
        context.addPath(path)
        context.strokePath()
        if style.endDot > 0, let last = line.points.last {
            let centre = point(for: line.points.count >= 2 ? Self.shifted(last, from: line.points[line.points.count - 2], by: style.offset / scale) : last)
            let r = style.endDot / 2 / scale
            context.setFillColor(style.color.cgColor)
            context.fillEllipse(in: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2))
        }
        context.restoreGState()
    }

    /// The stroked path: only the segments that meet `visible`, each point moved `offset` map points to the right of the way the
    /// line goes (along the average of the normals of the two segments that meet at it, so a bend does not tear).
    static func path(points: [MKMapPoint], offset: Double, visible: MKMapRect, convert: (MKMapPoint) -> CGPoint) -> CGPath {
        let path = CGMutablePath()
        var penDown = false
        let placed = offset == 0 ? points : offsetPoints(points, by: offset)
        for i in 1..<placed.count {
            let a = placed[i - 1], b = placed[i]
            let box = MKMapRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
            if !visible.intersects(box) { penDown = false; continue }
            if !penDown { path.move(to: convert(a)); penDown = true }
            path.addLine(to: convert(b))
        }
        return path
    }

    /// Each point moved `distance` to the right of the direction of travel. Y grows southward in map points, so the right-hand
    /// normal of a direction `(dx, dy)` is `(-dy, dx)`.
    static func offsetPoints(_ points: [MKMapPoint], by distance: Double) -> [MKMapPoint] {
        guard points.count >= 2, distance != 0 else { return points }
        func normal(_ a: MKMapPoint, _ b: MKMapPoint) -> (Double, Double)? {
            let dx = b.x - a.x, dy = b.y - a.y
            let length = (dx * dx + dy * dy).squareRoot()
            return length > 0 ? (-dy / length, dx / length) : nil
        }
        var out: [MKMapPoint] = []
        out.reserveCapacity(points.count)
        var previous: (Double, Double)?
        for i in points.indices {
            let before = i > 0 ? normal(points[i - 1], points[i]) ?? previous : nil
            let after = i + 1 < points.count ? normal(points[i], points[i + 1]) : nil
            let n: (Double, Double)
            switch (before, after) {
            case let (b?, a?):
                let sx = b.0 + a.0, sy = b.1 + a.1
                let length = (sx * sx + sy * sy).squareRoot()
                if length < 0.2 { n = a } else {
                    // The miter, kept from running away at a sharp bend.
                    let miter = min(2, 2 / length)
                    n = (sx / length * miter, sy / length * miter)
                }
            case let (b?, nil): n = b
            case let (nil, a?): n = a
            default: n = previous ?? (0, 0)
            }
            previous = before ?? after ?? previous
            out.append(MKMapPoint(x: points[i].x + n.0 * distance, y: points[i].y + n.1 * distance))
        }
        return out
    }

    static func shifted(_ last: MKMapPoint, from before: MKMapPoint, by distance: Double) -> MKMapPoint {
        guard distance != 0 else { return last }
        let dx = last.x - before.x, dy = last.y - before.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0 else { return last }
        return MKMapPoint(x: last.x - dy / length * distance, y: last.y + dx / length * distance)
    }
}
