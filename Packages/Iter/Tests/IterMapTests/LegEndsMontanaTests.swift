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
///   active style), unless that pin would lie on another picture;
/// - P3: a leg is left undrawn only when both its ends are under the same capsule;
/// and no two pictures overlap. The camera, stops and roads are the app's (a bent stand-in road with as many points as Apple's).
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
        for day in Self.days {
            for steps in Self.zooms {
                let a = arrange(activeDay: day, steps: steps)
                for leg in a.layer.legs {
                    guard !RouteOverlayProvider.path(of: leg, in: a.layer, clusters: a.engine.stopClusters).isEmpty else { continue }
                    let ends = a.layer.endStops(of: leg)!
                    for stop in [ends.from, ends.to] where a.camera.visible.contains(MKMapPoint(MapKitBridge.coordinate(stop.coordinate))) {
                        let tag = "day \(day.map { String($0 + 1) } ?? "all"), \(steps) buckets, leg \(leg.id), stop \(stop.number)"
                        if a.handed.contains(where: { $0.id == "stop:\(stop.stopID.uuidString)" }) { continue }   // a pin of its own
                        // Otherwise it is in a capsule: under it, or beside it, where its own pin would touch the capsule (that is why it is in it).
                        let capsule = a.handed.first { spec in spec.isCluster && (spec.clusterMembers ?? []).contains("stop:\(stop.stopID.uuidString)") }
                        guard let capsule else { Issue.record("\(tag): no pin and in no capsule"); continue }
                        let box = visible(capsule)!
                        let own = ClusterFootprints.box(of: PinContent(kind: .stop(number: stop.number, role: stop.role, otherDay: stop.day != day)), factor: 1)!
                        let p = MKMapPoint(MapKitBridge.coordinate(stop.coordinate)), q = MKMapPoint(MapKitBridge.coordinate(capsule.coordinate))
                        // Beside it: its own pin would touch the capsule (at the bucket's coarse end, where pictures are closest).
                        let coarse = PinClusterer.scale(ofBucket: a.camera.key.bucket)
                        if lie(own, p, box, q, scale: coarse) { continue }
                        // Or it has no room for a pin of its own: that pin would lie on another picture (the other family's pin at the lodge, say).
                        let blocked = stopPictures(a).contains { other in other.id != capsule.id && lie(own, p, other.box, other.point, scale: coarse) }
                        #expect(blocked, "\(tag): the line ends \(Int(points(stop.coordinate, capsule.coordinate, a.camera))) pt from the capsule it is in, with no pin of its own and room for one")
                    }
                }
            }
        }
    }

    // MARK: No two pictures overlap

    @Test func noTwoStopPicturesOverlapFromThreeBucketsOutAndIn() {
        // Further out the whole trip is a few dozen points across and two families' capsules cannot keep clear of each other: as before.
        for day in Self.days {
            for steps in Self.zooms where steps >= -3 {
                let a = arrange(activeDay: day, steps: steps)
                let pictures = stopPictures(a)
                for (i, p) in pictures.enumerated() {
                    for q in pictures[(i + 1)...] {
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

    /// What is drawn, printed, for reading an arrangement. (`Camera.specsNumber`: the stop number a spec draws.)
    @Test func printTheArrangements() {
        for (day, steps) in [(1, 0), (1, -3), (1, 3), (0, 0), (0, -3), (nil, -3)] as [(Int?, Int)] {
            let a = arrange(activeDay: day, steps: steps)
            let number = Dictionary(uniqueKeysWithValues: pins.map { ($0.stopID, $0.number) })
            print("arrangement: day \(day.map { String($0 + 1) } ?? "all"), \(steps) buckets")
            for spec in a.handed where spec.id.hasPrefix("stop:") || spec.id.hasPrefix("cluster:") {
                switch spec.content.kind {
                case .stop(let n, _, let otherDay): print("arrangement:   pin \(n)\(otherDay ? " dim" : "")")
                case .stopCluster(let label, let otherDay): print("arrangement:   capsule \"\(label.text)\" \(label.symbols) \(Int(label.capsuleWidth)) pt\(otherDay ? " dim" : "") members \((spec.clusterMembers ?? []).count) at stop \(pins.first { $0.coordinate == spec.coordinate }?.number ?? -1)")
                default: break
                }
            }
            let key = a.camera.key
            let raw = a.engine.clusterer.level(bucket: key.bucket, turned: false)
            let refined = a.engine.refined(raw).level
            func members(_ g: PinClusterer.Group) -> String { "[" + g.members.map { "\(Camera.specsNumber(a.engine.places[$0]))" }.joined(separator: ",") + "]" }
            print("arrangement:   singles stop \(a.engine.clusterer.singles["stop"].map { "\($0.width) x \($0.height)" } ?? "-"), dim \(a.engine.clusterer.singles["stop-dim"].map { "\($0.width) x \($0.height)" } ?? "-"), footprint \(a.engine.clusterer.footprints["stop"].map { "\($0.width) x \($0.height)" } ?? "-")")
            let coarse = PinClusterer.scale(ofBucket: key.bucket)
            for g in raw.groups where g.count > 1 && (g.family == "stop" || g.family == "stop-dim") {
                if steps == 0, g.family == "stop" {
                    let mem = g.members
                    for (i, x) in mem.enumerated() { for y in mem.dropFirst(i + 1) {
                        let p = a.engine.point(of: x), q = a.engine.point(of: y)
                        print("arrangement:     coarse distance \(Camera.specsNumber(a.engine.places[x]))-\(Camera.specsNumber(a.engine.places[y])): dx \(Int((q.x - p.x) * coarse)) dy \(Int((q.y - p.y) * coarse))")
                    } }
                    for k in 2...mem.count { let b = a.engine.capsule(Array(mem.prefix(k)), family: "stop"); print("arrangement:     capsule of first \(k): x \(b.minX)...\(b.maxX) y \(b.minY)...\(b.maxY)") }
                    let one = a.engine.single(of: "stop"); print("arrangement:     single x \(one.minX)...\(one.maxX) y \(one.minY)...\(one.maxY)")
                }
                let proposed = a.engine.regrouped(g, scale: coarse)
                print("arrangement:   proposed for \(g.family)\(members(g)): \(proposed.map { members($0) }.joined(separator: " ")) at coarse scale \(coarse)")
                for p in proposed {
                    let d = a.engine.picture(of: p)
                    for other in refined.groups where other.members != g.members && !proposed.contains(where: { $0.members == other.members }) {
                        let o = a.engine.picture(of: other)
                        if a.engine.overlap(d, o, scale: coarse) { print("arrangement:     proposed \(members(p)) overlaps \(other.family)\(members(other)) (box \(o.box.width) x \(o.box.height))") }
                    }
                }
            }
            print("arrangement:   raw groups \(raw.groups.map { "\($0.family)\(members($0))" }.joined(separator: " ")) refined \(refined.groups.map { "\($0.family)\(members($0))" }.joined(separator: " "))")
            print("arrangement:   under capsules: \(a.engine.stopClusters.map { "\(number[$0.key] ?? -1)" }.sorted().joined(separator: ","))")
            for (p, q) in zip(pins, pins.dropFirst()) { print("arrangement:   stops \(p.number) and \(q.number) are \(Int(points(p.coordinate, q.coordinate, a.camera))) pt apart") }
        }
    }
}
