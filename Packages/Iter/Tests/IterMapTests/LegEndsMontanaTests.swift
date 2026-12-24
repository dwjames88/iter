import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// What the owner saw on the iPhone with the Montana trip, Sunday selected: a thick, ruler-straight, solid line from the capsule "1 bed home" at
/// Great Falls to Whitefish, and then the road west to Libby. No drive runs Great Falls to Whitefish. The capsule is a cluster of the other day's
/// stops (the start place, Logan Pass and the lodge), drawn at its seed, Great Falls; the drive from the lodge to Libby has its first point
/// REPLACED by the cluster's coordinate (DESIGN 3.3 point 7), so its first segment runs from Great Falls to the first point of the road, 117 pt
/// of line that is no road. The camera, the stops and the roads are the app's; the road is a bent stand-in with as many points as Apple's.
@MainActor
@Suite struct LegEndsMontanaTests {
    static let tripID = UUID()
    static let places: [(name: String, lat: Double, lon: Double, number: Int, role: StopPin.Role, day: Int)] = [
        ("Great Falls", 47.50024, -111.30081, 0, .start, 0), ("Logan Pass", 48.69627, -113.71811, 1, .stop, 0),
        ("Lodge at Whitefish Lake", 48.41107, -114.33763, 2, .lodging, 0), ("Libby", 48.38829, -115.556, 3, .stop, 1),
        ("Kootenai Falls", 48.45556, -115.76472, 4, .stop, 1), ("Sandpoint", 48.27659, -116.55325, 5, .stop, 1),
        ("Spokane", 47.65878, -117.42605, 6, .stop, 1),
    ]
    /// The settled camera of the iPhone picture (`fix6-iphone-trip-day2-roads.log`): centre 44.83, -112.49, 12.96 by 10.52 degrees on 402 by 874 pt.
    static let map = CGSize(width: 402, height: 874)

    let pins: [StopPin] = places.map {
        StopPin(tripID: tripID, stopID: UUID(), coordinate: Coordinate(latitude: $0.lat, longitude: $0.lon), name: $0.name, number: $0.number, role: $0.role, day: $0.day)
    }

    /// A road between two places: `count` points bent to one side, as a stand-in for what MapKit answers.
    func road(from a: Coordinate, to b: Coordinate, count: Int = 120) -> [Coordinate] {
        (0..<count).map { i in
            let t = Double(i) / Double(count - 1), bend = sin(t * .pi * 3) * 0.04 * sin(t * .pi)
            return Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * t + (b.longitude - a.longitude) * bend,
                              longitude: a.longitude + (b.longitude - a.longitude) * t - (b.latitude - a.latitude) * bend)
        }
    }

    /// The fixture's five drives (the skipped Kootenai Falls is bridged: Libby to Sandpoint).
    func layer(activeDay: Int?, estimated: Bool = false) -> TripLayer {
        let order = [0, 1, 2, 3, 5, 6]
        var legs: [LegValue] = []
        for (a, b) in zip(order, order.dropFirst()) {
            let from = pins[a], to = pins[b]
            legs.append(LegValue(id: "\(a)-\(b)", day: to.day, path: estimated ? [from.coordinate, to.coordinate] : road(from: from.coordinate, to: to.coordinate),
                                 isEstimated: estimated, durationText: "1 h", fromStopID: from.stopID, toStopID: to.stopID))
        }
        return TripLayer(tripID: Self.tripID, activeDay: activeDay, stops: pins, legs: legs)
    }

    func camera() -> ClusterEngine.Camera {
        let (lat, lon, dLat, dLon) = (44.8331, -112.4926, 12.957, 10.523)
        let nw = MKMapPoint(CLLocationCoordinate2D(latitude: lat + dLat / 2, longitude: lon - dLon / 2))
        let se = MKMapPoint(CLLocationCoordinate2D(latitude: lat - dLat / 2, longitude: lon + dLon / 2))
        let rect = MKMapRect(x: nw.x, y: nw.y, width: se.x - nw.x, height: se.y - nw.y)
        return ClusterEngine.Camera(visible: rect, pointsPerMapPoint: Double(Self.map.width) / rect.width)
    }

    func points(_ a: Coordinate, _ b: Coordinate, _ camera: ClusterEngine.Camera) -> Double {
        { let p = MKMapPoint(MapKitBridge.coordinate(a)), q = MKMapPoint(MapKitBridge.coordinate(b)); return hypot(p.x - q.x, p.y - q.y) * camera.pointsPerMapPoint }()
    }

    @Test func whatTheOwnerSawOnSunday() throws {
        let layer = layer(activeDay: 1)
        let engine = ClusterEngine()
        engine.setPlaces(Camera.specs(MapLayers(trip: layer)), sizeFactor: 1)
        let cam = camera()
        let handed = engine.handOver(cam)
        let names = Dictionary(uniqueKeysWithValues: pins.map { ($0.stopID, "\($0.number) \($0.name)") })
        for cluster in handed.filter(\.isCluster) {
            guard case .stopCluster(let label, let otherDay) = cluster.content.kind else { continue }
            print("leg-ends: cluster \"\(label.text)\" \(label.symbols) otherDay \(otherDay) width \(Int(label.capsuleWidth)) pt at (\(cluster.coordinate.latitude), \(cluster.coordinate.longitude)); members \(cluster.clusterMembers?.count ?? 0)")
        }
        for pin in pins {
            let c = engine.stopClusters[pin.stopID]
            print("leg-ends: stop \(pin.number) \(pin.name): \(c.map { "in \($0.id.suffix(6)), drawn \(Int(points(pin.coordinate, $0.coordinate, cam))) pt from its own place" } ?? "alone")")
        }
        for leg in layer.legs {
            let drawn = RouteOverlayProvider.path(of: leg, in: layer, clusters: engine.stopClusters)
            let first = drawn.first.map { points(leg.path[0], $0, cam) } ?? 0, last = drawn.last.map { points(leg.path[leg.path.count - 1], $0, cam) } ?? 0
            print("leg-ends: leg \(leg.id) day \(leg.day): \(leg.path.count) points, drawn \(drawn.count) points, first end moved \(Int(first)) pt, last end moved \(Int(last)) pt")
        }
        // The invariant: a drawn leg is its own road. Where an end is under a cluster it may move by no more than half the capsule's width.
        for leg in layer.legs {
            let drawn = RouteOverlayProvider.path(of: leg, in: layer, clusters: engine.stopClusters)
            guard !drawn.isEmpty else { continue }
            let moved = max(points(leg.path[0], drawn[0], cam), points(leg.path[leg.path.count - 1], drawn[drawn.count - 1], cam))
            #expect(moved <= 30, "leg \(leg.id): an end of its drawn line is \(Int(moved)) pt from the place it belongs to; the line runs where no drive does")
        }
    }
}
