import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// What the owner saw on the iPhone with the Montana trip, Sunday selected: a thick, ruler-straight, solid line from the capsule "1 bed home" at
/// Great Falls to Whitefish, and then the road west to Libby. No drive runs Great Falls to Whitefish. The capsule was a cluster of the other
/// day's stops, drawn at its seed, Great Falls, and the drive from the lodge to Libby had its first point REPLACED by the cluster's coordinate
/// (DESIGN 3.3 point 7): 127 pt of line that is no road. Ruled on 24 December (P1 to P3, `ClusterEngine+Coverage`):
/// - P1: a leg's end is replaced by a cluster's coordinate only for a stop whose own point is under that cluster's picture;
/// - P2: a stop that is an end of a drawn leg and is not under a picture has a pin of its own at its own place (the day's departure in the
///   active style), lying on another picture if it must (25 December: truth over tidiness; `PinsStandAtTheirStopsTests`);
/// - P3: a leg is left undrawn only when both its ends are under the same capsule;
/// and no two pictures of one day's tier overlap. The camera, stops and roads are the app's (a bent stand-in road with as many points as Apple's).
@MainActor
@Suite struct LegEndsMontanaTests {
    static let tripID = UUID()
    static let places: [(name: String, lat: Double, lon: Double, number: Int, role: StopPin.Role, day: Int)] = [
        ("Great Falls", 47.50024, -111.30081, 0, .start, 0), ("Logan Pass", 48.69627, -113.71811, 1, .stop, 0),
        ("Lodge at Whitefish Lake", 48.41107, -114.33763, 2, .lodging, 0), ("Libby", 48.38829, -115.556, 3, .stop, 1),
        ("Sandpoint", 48.27659, -116.55325, 4, .stop, 1), ("Spokane", 47.65878, -117.42605, 5, .stop, 1),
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

    /// The fixture's drives, named by their two stops as the app's layer names them.
    func layer(activeDay: Int?, estimated: Bool = false) -> TripLayer {
        var legs: [LegValue] = []
        for (from, to) in zip(pins, pins.dropFirst()) {
            legs.append(LegValue(id: "\(from.number)-\(to.number)", day: to.day,
                                 path: estimated ? [from.coordinate, to.coordinate] : road(from: from.coordinate, to: to.coordinate),
                                 isEstimated: estimated, durationText: "1 h", fromStopID: from.stopID, toStopID: to.stopID))
        }
        return TripLayer(tripID: Self.tripID, activeDay: activeDay, stops: pins, legs: legs)
    }

    /// The picture camera, `steps` buckets (a quarter of a zoom level each) finer or coarser.
    func camera(steps: Int = 0) -> ClusterEngine.Camera {
        let (lat, lon, dLat, dLon) = (44.8331, -112.4926, 12.957, 10.523)
        let nw = MKMapPoint(CLLocationCoordinate2D(latitude: lat + dLat / 2, longitude: lon - dLon / 2))
        let se = MKMapPoint(CLLocationCoordinate2D(latitude: lat - dLat / 2, longitude: lon + dLon / 2))
        let ppm = Double(Self.map.width) / (se.x - nw.x) * pow(2, Double(steps) / 4)
        let size = MKMapSize(width: Double(Self.map.width) / ppm, height: Double(Self.map.height) / ppm)
        let centre = MKMapPoint(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        return ClusterEngine.Camera(visible: MKMapRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height),
                                    pointsPerMapPoint: ppm)
    }

    func points(_ a: Coordinate, _ b: Coordinate, _ camera: ClusterEngine.Camera) -> Double {
        let p = MKMapPoint(MapKitBridge.coordinate(a)), q = MKMapPoint(MapKitBridge.coordinate(b))
        return hypot(p.x - q.x, p.y - q.y) * camera.pointsPerMapPoint
    }

    struct Arrangement {
        var layer: TripLayer
        var engine: ClusterEngine
        var handed: [AnnotationSpec]
        var camera: ClusterEngine.Camera
    }

    func arrange(activeDay: Int?, steps: Int = 0, estimated: Bool = false) -> Arrangement {
        let layer = layer(activeDay: activeDay, estimated: estimated)
        let engine = ClusterEngine()
        engine.setPlaces(Camera.specs(MapLayers(trip: layer)), sizeFactor: 1)
        let cam = camera(steps: steps)
        return Arrangement(layer: layer, engine: engine, handed: engine.handOver(cam), camera: cam)
    }

    /// Whether two pictures lie on each other by more than `tolerance` points when the map is `scale` points per map point. A stop's pin is a
    /// circle and its capsule a stadium: the middle lines of two are nearer than their radii.
    func lie(_ a: PinClusterer.Box, _ p: MKMapPoint, _ b: PinClusterer.Box, _ q: MKMapPoint, scale: Double, tolerance: Double = 2) -> Bool {
        let ra = a.height / 2, rb = b.height / 2
        let la = max(0, (a.width - a.height) / 2), lb = max(0, (b.width - b.height) / 2)
        let dx = (q.x - p.x) * scale + (b.minX + b.maxX) / 2 - (a.minX + a.maxX) / 2
        let dy = (q.y - p.y) * scale + (b.minY + b.maxY) / 2 - (a.minY + a.maxY) / 2
        return hypot(max(0, abs(dx) - la - lb), dy) < ra + rb - tolerance
    }

    /// What is seen of a picture: a capsule's bitmap has a transparent halo of 4 pt that cannot lie on anything.
    func visible(_ spec: AnnotationSpec) -> PinClusterer.Box? {
        guard let framed = ClusterFootprints.box(of: spec.content, factor: 1) else { return nil }
        guard case .stopCluster = spec.content.kind else { return framed }
        let halo = (framed.height - Double(PinMetrics.stopClusterHeight)) / 2
        return PinClusterer.Box(minX: framed.minX + halo, maxX: framed.maxX - halo, minY: framed.minY + halo, maxY: framed.maxY - halo)
    }

    /// The box a handed stop picture covers, and where it is.
    func stopPictures(_ a: Arrangement) -> [(id: String, box: PinClusterer.Box, point: MKMapPoint)] {
        a.handed.filter { $0.id.hasPrefix("stop:") || $0.id.hasPrefix("cluster:") }.compactMap { spec in
            switch spec.content.kind {
            case .stop, .stopCluster: visible(spec).map { (spec.id, $0, MKMapPoint(MapKitBridge.coordinate(spec.coordinate))) }
            default: nil
            }
        }
    }

    /// How far outside a capsule an end may lie and still be under it (half a line's casing).
    static let underTolerance = 6.0
    static let days: [Int?] = [1, 0, nil]
    static let zooms = Array(stride(from: -12, through: 12, by: 3))

    // MARK: P1 to P3, at every zoom and for the day, the other day and all days

    @Test func aDrawnLegIsItsOwnRoadAndAnEndMovesOnlyUnderAPicture() {
        for day in Self.days {
            for steps in Self.zooms {
                let a = arrange(activeDay: day, steps: steps)
                let tag = "day \(day.map { String($0 + 1) } ?? "all"), \(steps) buckets"
                for leg in a.layer.legs {
                    let drawn = RouteOverlayProvider.path(of: leg, in: a.layer, clusters: a.engine.stopClusters)
                    guard !drawn.isEmpty else { continue }
                    let ends = a.layer.endStops(of: leg)!
                    for (own, shown, stop) in [(leg.path[0], drawn[0], ends.from), (leg.path[leg.path.count - 1], drawn[drawn.count - 1], ends.to)] where own != shown {
                        // The end is a cluster's coordinate: the stop is under that cluster's capsule.
                        let cluster = a.handed.first { $0.isCluster && $0.coordinate == shown }
                        guard let cluster, case .stopCluster(let label, _) = cluster.content.kind else {
                            Issue.record("\(tag), leg \(leg.id): an end was moved to a point that is no cluster's coordinate"); continue
                        }
                        let box = visible(cluster)!
                        let p = MKMapPoint(MapKitBridge.coordinate(stop.coordinate)), q = MKMapPoint(MapKitBridge.coordinate(shown))
                        let dx = (p.x - q.x) * a.camera.pointsPerMapPoint, dy = (p.y - q.y) * a.camera.pointsPerMapPoint
                        let slack = Self.underTolerance + 0.5
                        #expect(dx >= box.minX - slack && dx <= box.maxX + slack && dy >= box.minY - slack && dy <= box.maxY + slack,
                                "\(tag), leg \(leg.id): the end moved \(Int(hypot(dx, dy))) pt, from a stop that is not under the capsule \"\(label.text)\" (\(Int(label.capsuleWidth)) pt)")
                    }
                }
            }
        }
    }

    @Test func aLegIsUndrawnOnlyWhenBothEndsAreUnderOneCapsule() {
        for day in Self.days {
            for steps in Self.zooms {
                let a = arrange(activeDay: day, steps: steps)
                for leg in a.layer.legs {
                    let ends = a.layer.endStops(of: leg)!
                    let drawn = !RouteOverlayProvider.path(of: leg, in: a.layer, clusters: a.engine.stopClusters).isEmpty
                    let from = a.engine.stopClusters[ends.from.stopID], to = a.engine.stopClusters[ends.to.stopID]
                    let sameCapsule = from != nil && from?.id == to?.id
                    #expect(drawn == !sameCapsule, "day \(day.map { String($0 + 1) } ?? "all"), \(steps) buckets, leg \(leg.id): drawn \(drawn), both ends under one capsule \(sameCapsule)")
                }
            }
        }
    }

    // MARK: P2

    @Test func theDayTwoLegStartsAtTheLodgeWhichIsDrawnAsThatDaysStop() throws {
        let a = arrange(activeDay: 1)
        let lodge = pins[2]
        let leg = try #require(a.layer.legs.first { $0.id == "2-3" })
        let drawn = RouteOverlayProvider.path(of: leg, in: a.layer, clusters: a.engine.stopClusters)
        #expect(drawn.first == leg.path.first, "the drive's first point is the lodge's own, not a capsule's coordinate")
        let pin = try #require(a.handed.first { $0.id == "stop:\(lodge.stopID.uuidString)" }, "the lodge has a pin of its own")
        guard case .stop(_, _, let otherDay) = pin.content.kind else { Issue.record("the lodge is a stop pin"); return }
        #expect(!otherDay, "it is the place the day leaves from: drawn as the day's, not dimmed")
        #expect(pin.priority == .required)
    }

    @Test func everyEndOfADrawnLegHasAPinOrIsUnderOrBesideTheCapsuleItIsIn() {
        // At every zoom, with no exemption: a stop that is in a capsule is beside it (its own pin would touch the capsule, which is why it is in
        // it), and a stop that is not has a pin of its own, on another picture if it must (25 December: truth over tidiness).
        for day in Self.days {
            for steps in Self.zooms {
                let a = arrange(activeDay: day, steps: steps)
                for leg in a.layer.legs {
                    guard !RouteOverlayProvider.path(of: leg, in: a.layer, clusters: a.engine.stopClusters).isEmpty else { continue }
                    let ends = a.layer.endStops(of: leg)!
                    for stop in [ends.from, ends.to] where a.camera.visible.contains(MKMapPoint(MapKitBridge.coordinate(stop.coordinate))) {
                        let tag = "day \(day.map { String($0 + 1) } ?? "all"), \(steps) buckets, leg \(leg.id), stop \(stop.number)"
                        if a.handed.contains(where: { $0.id == "stop:\(stop.stopID.uuidString)" }) { continue }   // a pin of its own
                        let capsule = a.handed.first { spec in spec.isCluster && (spec.clusterMembers ?? []).contains("stop:\(stop.stopID.uuidString)") }
                        guard let capsule else { Issue.record("\(tag): no pin and in no capsule"); continue }
                        let box = visible(capsule)!
                        let own = ClusterFootprints.box(of: PinContent(kind: .stop(number: stop.number, role: stop.role, otherDay: stop.day != day)), factor: 1)!
                        let p = MKMapPoint(MapKitBridge.coordinate(stop.coordinate)), q = MKMapPoint(MapKitBridge.coordinate(capsule.coordinate))
                        // Beside it: its own pin would touch the capsule (at the bucket's coarse end, where pictures are closest).
                        #expect(lie(own, p, box, q, scale: PinClusterer.scale(ofBucket: a.camera.key.bucket)),
                                "\(tag): the line ends \(Int(points(stop.coordinate, capsule.coordinate, a.camera))) pt from the capsule it is in, with no pin of its own")
                    }
                }
            }
        }
    }

    // MARK: No two pictures overlap

    /// Whether a stop picture is the other days' (dimmed): a pin or a capsule.
    func isOtherDay(_ spec: AnnotationSpec?) -> Bool {
        switch spec?.content.kind {
        case .stop(_, _, let other)?: other
        case .stopCluster(_, let other)?: other
        default: false
        }
    }

    @Test func noTwoStopPicturesOfOneTierOverlapFromThreeBucketsOutAndIn() {
        // Further out the whole trip is a few dozen points across and two families' capsules cannot keep clear of each other: as before. The
        // day's pictures and the other days' lie on each other where a stop's own pin must stand where it is (25 December: truth over tidiness,
        // the one on top is `AnnotationSpec.zOrder`); two of one tier do not.
        for day in Self.days {
            for steps in Self.zooms where steps >= -3 {
                let a = arrange(activeDay: day, steps: steps)
                let pictures = stopPictures(a)
                for (i, p) in pictures.enumerated() {
                    for q in pictures[(i + 1)...] where isOtherDay(a.handed.first { $0.id == p.id }) == isOtherDay(a.handed.first { $0.id == q.id }) {
                        #expect(!lie(p.box, p.point, q.box, q.point, scale: a.camera.pointsPerMapPoint),
                                "day \(day.map { String($0 + 1) } ?? "all"), \(steps) buckets: \(p.id.suffix(6)) and \(q.id.suffix(6)) overlap")
                    }
                }
            }
        }
    }

    // MARK: A far member is released

    @Test func aMemberWhosePinWouldNotTouchTheCapsuleHasAPinOfItsOwn() throws {
        let id = UUID()
        func stop(_ n: Int, _ dx: Double, _ dy: Double) -> StopPin {
            StopPin(tripID: id, stopID: UUID(), coordinate: Camera.coordinate(dx, dy), name: "S\(n)", number: n, role: .stop, day: 0)
        }
        // One stop, and two 70 pt away that lie on each other: the widest capsule groups all three, the capsule of the two is 41 pt wide.
        let seed = stop(1, 0, 0), a = stop(2, 70, 0), b = stop(3, 74, 4)
        let layer = TripLayer(tripID: id, activeDay: 0, stops: [seed, a, b], legs: [])
        let engine = ClusterEngine()
        engine.setPlaces(Camera.specs(MapLayers(trip: layer)), sizeFactor: 1)
        let handed = engine.handOver(Camera.camera())
        let ids = Set(handed.map(\.id))
        #expect(ids.contains("stop:\(seed.stopID.uuidString)"), "the first stop is a pin of its own: nothing is near it")
        let cluster = try #require(handed.first { $0.isCluster })
        #expect(cluster.clusterMembers?.count == 2 && cluster.coordinate == a.coordinate, "the other two are one capsule, at their own place")
        #expect(engine.stopClusters[seed.stopID] == nil && engine.stopClusters[a.stopID]?.id == engine.stopClusters[b.stopID]?.id)
    }

    @Test func aMemberUnderTheCapsuleStaysInIt() {
        let id = UUID()
        func stop(_ n: Int, _ dx: Double) -> StopPin { StopPin(tripID: id, stopID: UUID(), coordinate: Camera.coordinate(dx, 0), name: "S\(n)", number: n, role: .stop, day: 0) }
        let one = stop(1, 0), two = stop(2, 14)
        let layer = TripLayer(tripID: id, activeDay: 0, stops: [one, two], legs: [])
        let engine = ClusterEngine()
        engine.setPlaces(Camera.specs(MapLayers(trip: layer)), sizeFactor: 1)
        let handed = engine.handOver(Camera.camera())
        #expect(handed.filter(\.isCluster).count == 1 && handed.filter { $0.id.hasPrefix("stop:") }.isEmpty)
        #expect(engine.stopClusters[one.stopID] != nil && engine.stopClusters[one.stopID] == engine.stopClusters[two.stopID], "both are under the capsule")
    }
}
