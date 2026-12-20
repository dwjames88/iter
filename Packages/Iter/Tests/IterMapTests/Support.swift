import Foundation
import IterFeatures
import IterModel
import MapKit
@testable import IterMap

/// Which configuration the tests were built in, for the `map-measure:` lines.
enum BuildKind {
    static var name: String {
        #if DEBUG
        "debug"
        #else
        "release"
        #endif
    }
}

enum Fixtures {
    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)

    static func result(_ id: UUID = UUID(), rank: Int = 1, score: Int? = 58, at c: Coordinate = moab, saved: Bool = false,
                       low: Bool = false, window: LightWindowKind? = .goldenMorning) -> ResultPin {
        ResultPin(placeID: id, coordinate: c, name: "Mesa Arch", accessibilityTitle: "Mesa Arch, sunrise 7:24 AM tomorrow, score 58, Good",
                  rank: rank, score: score, window: window, timeText: "7:24 AM", isLowConfidence: low, isSaved: saved)
    }

    static func saved(_ id: UUID = UUID(), at c: Coordinate = moab, own: Bool = false) -> SavedPin {
        SavedPin(placeID: id, coordinate: c, name: "Spot", symbolName: own ? "mappin" : "mountain.2", isOwnSpot: own)
    }

    static func trip(stops: [(UUID?, Int, Int)] = [], legs: [LegValue] = [], activeDay: Int? = 0) -> (TripLayer, [StopPin]) {
        let trip = UUID()
        let pins = stops.enumerated().map { i, s in
            StopPin(tripID: trip, stopID: UUID(), placeID: s.0, coordinate: Coordinate(latitude: 38.5 + Double(i) * 0.01, longitude: -109.5),
                    name: "Stop \(i + 1)", number: s.1, day: s.2)
        }
        return (TripLayer(tripID: trip, activeDay: activeDay, stops: pins, legs: legs), pins)
    }

    /// 2,000 result pins spread over a square, by the rig's own sequence.
    static func results(_ n: Int, span: Double = 0.5) -> [ResultPin] {
        var rng = SplitMix64(seed: 0x17E2_2026)
        return (0..<n).map { i in
            let c = Coordinate(latitude: moab.latitude + (Double.unit(&rng) - 0.5) * span,
                               longitude: moab.longitude + (Double.unit(&rng) - 0.5) * span / 0.78)
            return ResultPin(placeID: MapDebugHandle.id(i), coordinate: c, name: "P\(i)", rank: i + 1, score: Int(Double.unit(&rng) * 100),
                             window: .goldenEvening, timeText: "7:24 AM")
        }
    }
}

/// A camera for the clusterer's tests: one point is `mapPointsPerPoint` map points (bucket `bucket`, a zoom of about 10), centred on Moab.
enum Camera {
    static let bucket = -40
    static let mapPointsPerPoint = 1024.0
    static let centre = MKMapPoint(MapKitBridge.coordinate(Fixtures.moab))

    /// The map point `dx` points right and `dy` points down of the centre.
    static func point(_ dx: Double, _ dy: Double) -> MKMapPoint {
        MKMapPoint(x: centre.x + dx * mapPointsPerPoint, y: centre.y + dy * mapPointsPerPoint)
    }

    static func coordinate(_ dx: Double, _ dy: Double) -> Coordinate {
        let c = point(dx, dy).coordinate
        return Coordinate(latitude: c.latitude, longitude: c.longitude)
    }

    /// What the clusterer is told for a view `width` x `height` points whose centre is `dx`, `dy` points from the centre, `zoom`
    /// buckets finer than the tests' bucket (and half a bucket from its edges, so rounding cannot move it to the next).
    static func camera(width: Double = 1280, height: Double = 820, dx: Double = 0, dy: Double = 0, zoom: Int = 0) -> ClusterEngine.Camera {
        let pointsPerMapPoint = pow(2, (Double(bucket + zoom) + 0.5) / PinClusterer.bucketsPerZoomLevel)
        let c = point(dx, dy)
        let w = width / pointsPerMapPoint, h = height / pointsPerMapPoint
        return ClusterEngine.Camera(visible: MKMapRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h), pointsPerMapPoint: pointsPerMapPoint)
    }

    /// `n` places scattered over `width` x `height` points around the centre, by the rig's own sequence.
    static func scatter(_ n: Int, width: Double = 1280, height: Double = 820, seed: UInt64 = 0x17E2_2026) -> [Coordinate] {
        var rng = SplitMix64(seed: seed)
        return (0..<n).map { _ in coordinate((Double.unit(&rng) - 0.5) * width, (Double.unit(&rng) - 0.5) * height) }
    }

    /// Result pins on those coordinates, ranked in order, with a score each.
    static func results(_ coordinates: [Coordinate]) -> [ResultPin] {
        coordinates.enumerated().map { i, c in
            ResultPin(placeID: MapDebugHandle.id(i), coordinate: c, name: "P\(i)", rank: i + 1, score: (i * 37) % 101, window: .goldenEvening, timeText: "7:24 AM")
        }
    }

    /// The specs the flattener makes of them (and of anything else in `layers`).
    static func specs(_ layers: MapLayers, selection: MapSelection? = nil) -> [AnnotationSpec] {
        AnnotationFlattener(layers: layers, selection: selection, visibleRegion: nil).specs()
    }
}

extension Fixtures {
    /// `n` results on a grid `gap` points apart at `Camera`'s zoom, `columns` wide, around the camera's centre: no two of them collide.
    static func grid(_ n: Int, gap: Double = 100, columns: Int = 6) -> [ResultPin] {
        let rows = (n + columns - 1) / columns
        return Camera.results((0..<n).map { i in
            Camera.coordinate((Double(i % columns) - Double(columns - 1) / 2) * gap, (Double(i / columns) - Double(rows - 1) / 2) * gap)
        })
    }
}

extension MapController {
    /// Puts the camera on `Camera`'s zoom (`zoom` buckets finer) around Moab and has the clusterer hand over for it, as the delegate
    /// does when it moves.
    func look(zoom: Int = 0) {
        let size = mapView.bounds.size
        let camera = Camera.camera(width: Double(size.width), height: Double(size.height), zoom: zoom)
        mapView.setVisibleMapRect(camera.visible, animated: false)
        cameraMoved()
    }
}
