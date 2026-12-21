import CoreGraphics
import Foundation
import IterModel

/// Insets in points, leading and trailing (the map is drawn left to right here; a host mirrors them for right-to-left).
public struct MapEdgeInsets: Equatable, Sendable {
    public var top: Double
    public var leading: Double
    public var bottom: Double
    public var trailing: Double

    public static let zero = MapEdgeInsets()

    public init(top: Double = 0, leading: Double = 0, bottom: Double = 0, trailing: Double = 0) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }
}

/// The two sets of insets of DESIGN.md 3.7. They are different things and change at different times.
public struct MapInsets: Equatable, Sendable {
    /// Where MapKit places the Apple Maps mark and the Legal link: the host applies it as layout margins (iPhone, iPad) or
    /// additional safe-area insets (Mac). It changes when the panel's root changes or the text size does, not while the sheet is
    /// dragged.
    public var mark: MapEdgeInsets
    /// The part of the map the camera frames inside: the map above the sheet, between the sidebar and the inspector, less 16 and
    /// less the control column. `fit` commands run with this as their edge padding.
    public var framing: MapEdgeInsets

    public static let zero = MapInsets()

    public init(mark: MapEdgeInsets = .zero, framing: MapEdgeInsets = .zero) {
        self.mark = mark
        self.framing = framing
    }
}

/// The map view's size in points, as the host last reported it, and the part of it MapKit leaves out of its own visible area.
public struct MapViewport: Equatable, Sendable {
    public var width: Double
    public var height: Double
    /// How far in from each edge the camera must frame, whatever the shell said: the system's safe area (the status bar and home
    /// indicator, a sidebar, an inspector column) and the layout margins the shell gave MapKit, which MapKit leaves out of the area it
    /// measures its camera in, plus the 16 pt margin and, trailing, the control column (3.7). The shell's framing insets can only add
    /// to it: what the system has put over the map is covered whatever the shell passed (the iPad's inspector is such a column and its
    /// shell passes none for it). Written by the host from the area MapKit reports (`MapController.visibleArea`).
    public var free: MapEdgeInsets

    public static let zero = MapViewport(width: 0, height: 0)

    public init(width: Double, height: Double, free: MapEdgeInsets = .zero) {
        self.width = width
        self.height = height
        self.free = free
    }

    public var isEmpty: Bool { width <= 0 || height <= 0 }
}

extension GeoRegion {
    /// The larger of the two extents in metres (the longitude extent at the centre latitude). Rule 3 compares this with 200 km.
    public var spanMeters: Double {
        let metersPerDegree = Coordinate.earthRadiusMeters * .pi / 180
        let lat = latitudeDelta * metersPerDegree
        let lon = longitudeDelta * metersPerDegree * max(0.01, cos(center.latitude * .pi / 180))
        return max(lat, lon)
    }

    /// A square region `meters` on a side around `center`.
    public static func square(around center: Coordinate, meters: Double) -> GeoRegion {
        let metersPerDegree = Coordinate.earthRadiusMeters * .pi / 180
        let lat = meters / metersPerDegree
        let lon = meters / (metersPerDegree * max(0.01, cos(center.latitude * .pi / 180)))
        return GeoRegion(center: center, latitudeDelta: lat, longitudeDelta: lon)
    }
}

/// Web Mercator, the projection MapKit draws in, as pure arithmetic. The camera rules decide "is this pin inside the framing
/// area" and "how far must the map pan" with it, so they can be tested without a map. A north-up, flat map is assumed; a rotated or
/// pitched map is approximated, and the host's `fit` (which uses MapKit's own projection) is exact.
public struct MapProjection: Equatable, Sendable {
    public let region: GeoRegion
    public let viewport: MapViewport

    public init(region: GeoRegion, viewport: MapViewport) {
        self.region = region
        self.viewport = viewport
    }

    static func x(_ longitude: Double) -> Double { (longitude + 180) / 360 }
    static func y(_ latitude: Double) -> Double {
        let clamped = min(max(latitude, -85.0511), 85.0511) * .pi / 180
        return 0.5 - log(tan(.pi / 4 + clamped / 2)) / (2 * .pi)
    }
    static func longitude(_ x: Double) -> Double { x * 360 - 180 }
    static func latitude(_ y: Double) -> Double {
        let n = .pi * (1 - 2 * y)
        return atan(sinh(n)) * 180 / .pi
    }

    /// The centre of the view in Mercator units: exactly the region's centre coordinate, which is what `MKMapView.region` reports.
    private var centre: (x: Double, y: Double) { (Self.x(region.center.longitude), Self.y(region.center.latitude)) }

    /// Points per Mercator unit. Longitude is linear in Mercator x, so the longitude span is the dependable measure; the latitude
    /// span is the fallback for a degenerate one.
    var scale: Double {
        if region.longitudeDelta > 1e-9 { return viewport.width / (region.longitudeDelta / 360) }
        let dy = Self.y(region.center.latitude - region.latitudeDelta / 2) - Self.y(region.center.latitude + region.latitudeDelta / 2)
        return viewport.height / max(dy, 1e-12)
    }

    /// Where `coordinate` falls in the view, in points from its top-leading corner.
    public func point(for coordinate: Coordinate) -> CGPoint {
        let c = centre, s = scale
        return CGPoint(x: viewport.width / 2 + (Self.x(coordinate.longitude) - c.x) * s,
                       y: viewport.height / 2 + (Self.y(coordinate.latitude) - c.y) * s)
    }

    /// The coordinate under a point of the view.
    public func coordinate(at point: CGPoint) -> Coordinate {
        let c = centre, s = scale
        return Coordinate(latitude: Self.latitude(c.y + (point.y - viewport.height / 2) / s),
                          longitude: Self.longitude(c.x + (point.x - viewport.width / 2) / s))
    }

    /// The viewport less the framing insets: where the camera wants things to be.
    public func framingRect(_ insets: MapEdgeInsets) -> CGRect {
        let rect = CGRect(x: insets.leading, y: insets.top,
                          width: viewport.width - insets.leading - insets.trailing,
                          height: viewport.height - insets.top - insets.bottom)
        return rect.width > 1 && rect.height > 1 ? rect : CGRect(x: 0, y: 0, width: viewport.width, height: viewport.height)
    }

    /// True when every coordinate's point, with `footprint` around it, is inside the rect.
    public func contains(_ coordinates: [Coordinate], in rect: CGRect, footprint: MapEdgeInsets = .zero) -> Bool {
        contains(coordinates.map { ($0, footprint) }, in: rect)
    }

    /// True when every pin's picture, its `footprint` around its coordinate, is inside the rect. Callers add the room to spare to the
    /// footprints (`MapPicture.withSpare`): a coordinate on screen is not a pin on screen.
    public func contains(_ pins: [(coordinate: Coordinate, footprint: MapEdgeInsets)], in rect: CGRect) -> Bool {
        pins.allSatisfy { pin in
            let p = point(for: pin.coordinate), footprint = pin.footprint
            // Half a point of slack: a pan that lands the footprint exactly on the edge counts as inside.
            return p.x - footprint.leading >= rect.minX - 0.5 && p.x + footprint.trailing <= rect.maxX + 0.5
                && p.y - footprint.top >= rect.minY - 0.5 && p.y + footprint.bottom <= rect.maxY + 0.5
        }
    }

    /// The new centre of the map after the smallest pan that brings `coordinate` and its footprint (the pin, and its name under it)
    /// inside `rect`; nil when it is inside already. If the footprint is larger than the rect in a direction, it is centred in
    /// that direction.
    public func centerAfterSmallestPan(revealing coordinate: Coordinate, footprint: MapEdgeInsets, in rect: CGRect) -> Coordinate? {
        let p = point(for: coordinate)
        func shift(low: Double, high: Double, lower: Double, upper: Double, centre: Double) -> Double {
            if high - low > upper - lower { return (lower + upper) / 2 - centre }
            if low < lower { return lower - low }
            if high > upper { return upper - high }
            return 0
        }
        let dx = shift(low: p.x - footprint.leading, high: p.x + footprint.trailing, lower: rect.minX, upper: rect.maxX, centre: p.x)
        let dy = shift(low: p.y - footprint.top, high: p.y + footprint.bottom, lower: rect.minY, upper: rect.maxY, centre: p.y)
        guard abs(dx) > 0.5 || abs(dy) > 0.5 else { return nil }
        // The content moves by (dx, dy) on screen, so the centre moves the other way.
        return self.coordinate(at: CGPoint(x: viewport.width / 2 - dx, y: viewport.height / 2 - dy))
    }

    /// The new centre that puts `coordinate` at the middle of `rect`.
    public func centerPutting(_ coordinate: Coordinate, atCenterOf rect: CGRect) -> Coordinate {
        let p = point(for: coordinate)
        return self.coordinate(at: CGPoint(x: viewport.width / 2 - (rect.midX - p.x), y: viewport.height / 2 - (rect.midY - p.y)))
    }
}

/// Distances along a stored road path.
public enum PathGeometry {
    /// The point halfway along the path by distance, and the bearing of the segment it falls on. Nil for fewer than two points.
    public static func midpoint(of path: [Coordinate]) -> (coordinate: Coordinate, bearing: Double)? {
        guard path.count >= 2 else { return nil }
        var lengths: [Double] = []
        var total = 0.0
        for i in 1..<path.count {
            let d = path[i - 1].distance(to: path[i])
            lengths.append(d)
            total += d
        }
        guard total > 0 else { return (path[0], 0) }
        var remaining = total / 2
        for i in 0..<lengths.count {
            if remaining <= lengths[i] || i == lengths.count - 1 {
                let t = lengths[i] > 0 ? min(1, remaining / lengths[i]) : 0
                let a = path[i], b = path[i + 1]
                let c = Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * t, longitude: a.longitude + (b.longitude - a.longitude) * t)
                return (c, a.bearing(to: b))
            }
            remaining -= lengths[i]
        }
        return nil
    }

    /// The coordinate `meters` from `origin` along `bearing` (great circle).
    public static func destination(from origin: Coordinate, bearing: Double, meters: Double) -> Coordinate {
        let δ = meters / Coordinate.earthRadiusMeters
        let θ = bearing * .pi / 180
        let φ1 = origin.latitude * .pi / 180, λ1 = origin.longitude * .pi / 180
        let φ2 = asin(sin(φ1) * cos(δ) + cos(φ1) * sin(δ) * cos(θ))
        let λ2 = λ1 + atan2(sin(θ) * sin(δ) * cos(φ1), cos(δ) - sin(φ1) * sin(φ2))
        return Coordinate(latitude: φ2 * 180 / .pi, longitude: ((λ2 * 180 / .pi) + 540).truncatingRemainder(dividingBy: 360) - 180)
    }
}
