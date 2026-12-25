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

    /// The number a stop spec draws, for printing.
    static func specsNumber(_ spec: AnnotationSpec) -> Int {
        if case .stop(let n, _, _) = spec.content.kind { return n }
        return -1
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

extension Fixtures {
    /// The probe's sample trip near Moab (`Rig/Shared/MapProbe.swift`, `MapProbeSample`): an out-and-back day with a Tight leg, the
    /// first leg selected, and a second day with an estimated leg. The same values, so what the tests see is what the probe draws.
    static func sampleTrip() -> TripLayer {
        func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))! }
        func road(_ a: Coordinate, _ b: Coordinate, points: Int = 40, bend: Double = 0.012) -> [Coordinate] {
            (0...points).map { i in
                let t = Double(i) / Double(points)
                let wobble = sin(t * .pi * 3) * bend * sin(t * .pi)
                return Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * t + wobble * 0.4,
                                  longitude: a.longitude + (b.longitude - a.longitude) * t + wobble)
            }
        }
        let lodging = Coordinate(latitude: 38.5733, longitude: -109.5498)
        let windows = Coordinate(latitude: 38.6877, longitude: -109.5360)
        let delicate = Coordinate(latitude: 38.7436, longitude: -109.5195)
        let deadHorse = Coordinate(latitude: 38.4837, longitude: -109.7410)
        let island = Coordinate(latitude: 38.4640, longitude: -109.8210)
        let needles = Coordinate(latitude: 38.2200, longitude: -109.7600)
        let tripID = id(9000)
        let a = road(lodging, windows), b = road(windows, delicate, bend: 0.006)
        let stops = [
            StopPin(tripID: tripID, stopID: id(9001), coordinate: lodging, name: "Moab Lodging", number: 0, role: .lodging, day: 0),
            StopPin(tripID: tripID, stopID: id(9002), coordinate: windows, name: "The Windows", number: 1, day: 0),
            StopPin(tripID: tripID, stopID: id(9003), coordinate: delicate, name: "Delicate Arch", number: 2, day: 0),
            StopPin(tripID: tripID, stopID: id(9004), coordinate: deadHorse, name: "Dead Horse Point", number: 1, day: 1),
            StopPin(tripID: tripID, stopID: id(9005), coordinate: island, name: "Island in the Sky", number: 2, day: 1),
            StopPin(tripID: tripID, stopID: id(9006), coordinate: needles, name: "Needles Overlook", number: 3, day: 1),
        ]
        let legs = [
            LegValue(id: "d0-l0", day: 0, path: a, durationText: "24 min"),
            LegValue(id: "d0-l1", day: 0, path: b, durationText: "18 min"),
            LegValue(id: "d0-l2", day: 0, path: Array(b.reversed()) + Array(a.reversed()), durationText: "41 min", flag: .tight, flagText: "Tight"),
            LegValue(id: "d1-l0", day: 1, path: road(lodging, deadHorse, bend: 0.02), durationText: "32 min"),
            LegValue(id: "d1-l1", day: 1, path: road(deadHorse, island, points: 20, bend: 0.01), durationText: "26 min"),
            LegValue(id: "d1-l2", day: 1, path: [island, needles], isEstimated: true, durationText: "1 h 20 min"),
        ]
        return TripLayer(tripID: tripID, activeDay: 0, stops: stops, legs: legs, selectedLegID: "d0-l1")
    }

    /// The sample trip of the app (`-IterSeedTrip YES`, "Canyon Country"): nine stops, Horseshoe Bend, a lodging in Page, Monument
    /// Valley, Dead Horse Point, a lodging in Moab, Mesa Arch, Delicate Arch, Goblin Valley and a last stop, numbered 1, 3, 4, 6, 7, 8,
    /// 9 with beds at 2 and 5, and a straight leg between each two (the planner's estimate: every point of a leg is a stop's).
    static func appTrip() -> TripLayer {
        func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))! }
        let trip = id(7000)
        let places: [(Double, Double, Int, StopPin.Role, Int)] = [
            (36.8791, -111.5104, 1, .stop, 0), (36.9147, -111.4558, 2, .lodging, 0), (36.9804, -110.1128, 3, .stop, 1),
            (38.4708, -109.7405, 4, .stop, 1), (38.5733, -109.5498, 5, .lodging, 1), (38.3890, -109.8677, 6, .stop, 2),
            (38.7436, -109.4993, 7, .stop, 2), (38.3736, -110.7132, 8, .stop, 3), (38.5733, -110.7071, 9, .stop, 3),
        ]
        let stops = places.enumerated().map { i, p in
            StopPin(tripID: trip, stopID: id(7001 + i), coordinate: Coordinate(latitude: p.0, longitude: p.1), name: "Stop \(p.2)", number: p.2, role: p.3, day: p.4)
        }
        let legs = zip(stops, stops.dropFirst()).enumerated().map { i, pair in
            LegValue(id: "leg\(i)", day: pair.0.day, path: [pair.0.coordinate, pair.1.coordinate], isEstimated: true, durationText: "1 h")
        }
        return TripLayer(tripID: trip, activeDay: nil, stops: stops, legs: legs)
    }
}

extension MapController {
    /// The frames, in the view's points, of the annotations whose pictures touch the view: where the map's own projection puts each
    /// coordinate, less its bitmap's anchor. `required` keeps to the ones MapKit never hides (the others yield where they collide).
    func drawnFrames(requiredOnly required: Bool = true) -> [(id: String, frame: CGRect)] {
        let view = mapView.bounds
        return mapView.annotations.compactMap { $0 as? IterAnnotation }.filter { !required || $0.spec.priority == .required }.compactMap { a in
            let pin = renderedPin(for: a.spec.content)
            let p = mapView.convert(a.coordinate, toPointTo: mapView)
            let frame = CGRect(x: p.x - pin.anchor.x, y: p.y - pin.anchor.y, width: pin.image.size.width, height: pin.image.size.height)
            let id = a.spec.clusterMembers.map { "cluster:\($0.count):\(a.spec.content.clusterFamilyName)" } ?? a.annotationID
            return frame.intersects(view) ? (id, frame) : nil
        }
    }

    /// `drawnFrames`, less each bitmap's transparent margins (a selected pin's name block is 160 pt wide whatever the name's width): the ink,
    /// which is what a fit centres and holds inside the room (`RenderedPin.inkLeft`).
    func drawnInk() -> [(id: String, frame: CGRect)] {
        let view = mapView.bounds
        return mapView.annotations.compactMap { $0 as? IterAnnotation }.compactMap { a in
            let pin = renderedPin(for: a.spec.content)
            let p = mapView.convert(a.coordinate, toPointTo: mapView)
            let frame = CGRect(x: p.x - pin.inkLeft, y: p.y - pin.anchor.y, width: pin.inkLeft + pin.inkRight, height: pin.image.size.height)
            let id = a.spec.clusterMembers.map { "cluster:\($0.count):\(a.spec.content.clusterFamilyName)" } ?? a.annotationID
            return frame.intersects(view) ? (id, frame) : nil
        }
    }

    /// The views' frames of trip stops and clusters of trip stops: what a leg may end under.
    func stopFrames() -> [CGRect] {
        drawnFrames().filter { $0.id.hasPrefix("stop:") || $0.id.hasSuffix(":stop") || $0.id.hasSuffix(":stopOtherDay") }.map(\.frame)
    }

    /// The first and last point of every route line the map holds, in the view's points.
    func routeEnds() -> [(line: Int, point: CGPoint)] {
        var ends: [(Int, CGPoint)] = []
        for (i, line) in mapView.overlays.compactMap({ $0 as? LineOverlay }).filter({ $0.owner == RouteOverlayProvider.owner }).enumerated() {
            for end in [line.points.first, line.points.last].compactMap({ $0 }) { ends.append((i, mapView.convert(end.coordinate, toPointTo: mapView))) }
        }
        return ends
    }

    /// Every point of every route line the map holds, the ends and the corners, in the view's points.
    func routeVertices() -> [(line: Int, point: CGPoint)] {
        var all: [(Int, CGPoint)] = []
        for (i, line) in mapView.overlays.compactMap({ $0 as? LineOverlay }).filter({ $0.owner == RouteOverlayProvider.owner }).enumerated() {
            for p in line.points { all.append((i, mapView.convert(p.coordinate, toPointTo: mapView))) }
        }
        return all
    }

    /// The route lines the map holds (a leg is a casing and a line, or one line).
    var routeLineCount: Int { mapView.overlays.compactMap { $0 as? LineOverlay }.filter { $0.owner == RouteOverlayProvider.owner }.count }
}

extension MapController {
    /// Empties the map before its test ends. MapKit keeps a map alive until the run loop turns, and a test that spins the run loop
    /// (`MacHostTests`) then lets the leftover map's annotation timer make views for annotations whose delegate is gone: AppKit traps on
    /// the marker view it makes (`NSViewValidateSize`, seen as SIGTRAP in the whole-suite run). A map with nothing on it has nothing to make.
    func tearDown() {
        mapView.removeAnnotations(mapView.annotations)
        mapView.removeOverlays(mapView.overlays)
    }
}
