import CoreGraphics
import Foundation
import IterFeatures
import MapKit
import QuartzCore

/// `-IterMapCameraTrace YES` (a launch switch the rig passes, read once): one `iter-camera:` line on standard output for everything
/// that decides where the camera is, so a wrong framing can be read from the log and not guessed: the map's size, the insets the
/// shell gave it, each command it ran with the area it framed in, and where the camera settled and who moved it. Off, it costs a
/// boolean test.
enum CameraTrace {
    static let isOn = UserDefaults.standard.bool(forKey: "IterMapCameraTrace")

    static func log(_ text: @autoclosure () -> String) {
        guard isOn else { return }
        print(String(format: "iter-camera: t=%.3f ", CACurrentMediaTime().truncatingRemainder(dividingBy: 1000)) + text())
        fflush(stdout)
    }

    static func text(_ i: MapEdgeInsets) -> String { "(t \(g(i.top)) l \(g(i.leading)) b \(g(i.bottom)) r \(g(i.trailing)))" }
    static func text(_ r: MKCoordinateRegion) -> String {
        "centre \(String(format: "%.4f,%.4f", r.center.latitude, r.center.longitude)) span \(String(format: "%.3f x %.3f", r.span.latitudeDelta, r.span.longitudeDelta))"
    }
    static func text(_ r: CGRect) -> String { "(\(g(r.minX)), \(g(r.minY)), \(g(r.width)) x \(g(r.height)))" }
    private static func g(_ v: Double) -> String { String(format: "%g", (v * 10).rounded() / 10) }
}

extension CameraTrace {
    /// The route as it is about to be drawn, in numbers only (stop numbers, point counts: no coordinate and no name of anything): which stops
    /// the clusters hold, and for each leg, from stop to stop, its day, the points its road has, whether it is an estimate, whether it is drawn
    /// and whether an end of it was moved to a cluster. A line the owner cannot explain is read here.
    @MainActor static func routes(of trip: TripLayer, clusters: [UUID: ClusterEngine.StopCluster]) -> String {
        let number = Dictionary(trip.stops.map { ($0.stopID, $0.number) }, uniquingKeysWith: { first, _ in first })
        var byCluster: [String: [Int]] = [:]
        for (stop, cluster) in clusters { byCluster[cluster.id, default: []].append(number[stop] ?? -1) }
        let held = byCluster.values.map { $0.sorted().map(String.init).joined(separator: ",") }.sorted().joined(separator: " | ")
        let legs = trip.legs.map { leg -> String in
            let ends = trip.endStops(of: leg).map { "\($0.from.number)>\($0.to.number)" } ?? "?"
            let drawn = RouteOverlayProvider.path(of: leg, in: trip, clusters: clusters)
            var state = drawn.isEmpty ? "not drawn" : "drawn \(drawn.count)"
            if !drawn.isEmpty, drawn.first != leg.path.first { state += " start moved" }
            if !drawn.isEmpty, drawn.last != leg.path.last { state += " end moved" }
            return "\(ends) day \(leg.day + 1) \(leg.path.count) points\(leg.isEstimated ? " estimate" : "") \(state)"
        }.joined(separator: "; ")
        return "routes: day \(trip.activeDay.map { String($0 + 1) } ?? "all") clusters [\(held)] legs [\(legs)]"
    }
}

extension MapController {
    /// Where the coordinates of the places that cluster lie on the map now, by family: the box round them, in the view's points.
    func traceBoxes() -> String {
        // The part of the view the map's `visibleMapRect` covers, and the safe area MapKit was given: where the camera is centred.
        let vr = mapView.visibleMapRect
        func at(_ x: Double, _ y: Double) -> CGPoint { mapView.convert(MKMapPoint(x: x, y: y).coordinate, toPointTo: mapView) }
        let (a, b) = (at(vr.minX, vr.minY), at(vr.maxX, vr.maxY))
        var boxes: [String: CGRect] = ["visibleMapRect": CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)]
        #if canImport(UIKit)
        let safe = "\(mapView.safeAreaInsets) layoutMargins \(mapView.layoutMargins)"
        #else
        let safe = "\(mapView.safeAreaInsets) additional \(mapView.additionalSafeAreaInsets)"
        #endif
        CameraTrace.log("safe \(safe)")
        for place in clustering.places {
            guard let family = place.clusterFamily else { continue }
            let p = mapView.convert(MapKitBridge.coordinate(place.coordinate), toPointTo: mapView)
            let r = CGRect(x: p.x, y: p.y, width: 0, height: 0)
            boxes[family] = boxes[family].map { $0.union(r) } ?? r
        }
        return boxes.sorted { $0.key < $1.key }.map { "\($0.key) \(CameraTrace.text($0.value))" }.joined(separator: " ")
    }
}
