import CoreGraphics
import CoreLocation
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// The camera the clusterer is given (`ClusterEngine.Camera`): north up and flat, turned, tilted by the 3D control (55 degrees) and
/// to the most the map allows, and where a corner of the view has no coordinate. Each is checked against the map's own projection:
/// the picture of one place must not lie on another's wherever the two are drawn.
@MainActor
@Suite struct ClusterCameraTests {
    let phone = CGSize(width: 466, height: 678)
    let desktop = CGSize(width: 1280, height: 820)

    /// A map with no session: the camera does not need one.
    func controller(_ size: CGSize, pitch: Double = 0, heading: Double = 0, distance: Double = 800) -> MapController {
        let c = MapController(session: MapSession(), showsUserLocation: false)
        c.mapView.frame = CGRect(origin: .zero, size: size)
        c.mapView.setCamera(MKMapCamera(lookingAtCenter: MapKitBridge.coordinate(Fixtures.moab), fromDistance: distance, pitch: pitch, heading: heading), animated: false)
        return c
    }

    /// The footprint every picture must keep clear of in map points, at one place on screen: how far from a picture's anchor a
    /// neighbour's anchor must be, along each map axis, so the two pictures (a `w` x `h` box around the anchor) do not touch on screen.
    func needed(_ c: MapController, at q: CGPoint, w: Double, h: Double) -> (x: Double, y: Double)? {
        let map = c.mapView
        let a = map.convert(q, toCoordinateFrom: map), bx = map.convert(CGPoint(x: q.x + 1, y: q.y), toCoordinateFrom: map)
        let by = map.convert(CGPoint(x: q.x, y: q.y + 1), toCoordinateFrom: map)
        guard [a, bx, by].allSatisfy({ CLLocationCoordinate2DIsValid($0) }) else { return nil }
        let pa = MKMapPoint(a), px = MKMapPoint(bx), py = MKMapPoint(by)
        return (abs(px.x - pa.x) * w + abs(py.x - pa.x) * h, abs(px.y - pa.y) * w + abs(py.y - pa.y) * h)
    }

    /// What the clusterer takes two of one family to need apart, in map points, at `camera`.
    func assumed(_ camera: ClusterEngine.Camera, w: Double, h: Double) -> (x: Double, y: Double) {
        let scale = PinClusterer.scale(ofBucket: PinClusterer.bucket(pointsPerMapPoint: camera.pointsPerMapPoint))
        return camera.turned ? (hypot(w, h) / scale, hypot(w, h) / scale) : (w / scale, h / scale)
    }

    // MARK: The projection

    @Test func theAssumedSeparationHoldsEverywhereOnScreenNorthUpTurnedAndTilted() throws {
        let f = ClusterFootprints.all(factor: 1)["result"]!
        for size in [phone, desktop] {
            for pitch in [0.0, 45, 55, 60] {
                for heading in [0.0, 45, 90, 200] {
                    let c = controller(size, pitch: pitch, heading: heading)
                    let camera = try #require(c.clusterCamera(), "no camera at pitch \(pitch), heading \(heading)")
                    let (ax, ay) = assumed(camera, w: f.width, h: f.height)
                    var worst = 0.0
                    for i in 0...6 {
                        for j in 0...6 {
                            guard let (nx, ny) = needed(c, at: CGPoint(x: size.width * Double(i) / 6, y: size.height * Double(j) / 6), w: f.width, h: f.height) else { continue }
                            worst = max(worst, nx / ax, ny / ay)
                        }
                    }
                    #expect(worst <= 1.02, "\(Int(size.width))x\(Int(size.height)) pitch \(pitch) heading \(heading): the pictures need \(String(format: "%.2f", worst)) times what the clusterer assumes")
                    #expect(camera.turned == (pitch > 0.5 || heading.truncatingRemainder(dividingBy: 360) > 0.5))
                }
            }
        }
    }

    @Test func theMapAllowsAtMostSixtyDegreesAtTwoKilometresAndMoreCloserIn() {
        // What the tests below can reach: the pitch the map really takes at the altitudes the 3D control is used at.
        let high = controller(phone, pitch: 80, distance: 2_000).mapView.camera.pitch
        let low = controller(phone, pitch: 80, distance: 200).mapView.camera.pitch
        print("map-measure: the most pitch MapKit takes, asked 80 degrees: \(high) at 2 km, \(low) at 200 m")
        #expect(high >= 55 && high <= 80 && low >= high)
    }

    // MARK: Identity

    @Test func turningTheMapDoesNotRegroupAndTiltingRegroupsOnlyAsTheScaleSteps() throws {
        let key = { (c: MapController) in try #require(c.clusterCamera()).key }
        let level0 = try key(controller(phone, pitch: 55, heading: 0))
        for heading in [10.0, 45, 90, 180, 270, 350] {
            #expect(try key(controller(phone, pitch: 55, heading: heading)) == level0, "the level differs at heading \(heading)")
        }
        // Flat and north up is its own mode (the exact boxes); the first degree of tilt or turn leaves it.
        #expect(try key(controller(phone)).turned == false)
        #expect(try key(controller(phone, pitch: 1)).turned && key(controller(phone, heading: 1)).turned)
        #expect(try key(controller(phone, heading: 359.8)).turned == false)
    }

    @Test func aClustersIdentityIsItsSeedsAndSurvivesTurningTheMap() throws {
        let session = MapSession()
        let c = MapController(session: session, showsUserLocation: false)
        defer { c.tearDown() }
        c.mapView.frame = CGRect(origin: .zero, size: phone)
        c.mapView.setCamera(MKMapCamera(lookingAtCenter: MapKitBridge.coordinate(Fixtures.moab), fromDistance: 20_000, pitch: 55, heading: 0), animated: false)
        MapDebugHandle(controller: c).seedPins(count: 2000, center: Fixtures.moab, span: 0.4, mix: .results)
        c.cameraMoved()
        func clusters() -> [String: Set<String>] {
            Dictionary(uniqueKeysWithValues: c.mapView.annotations.compactMap { ($0 as? IterAnnotation)?.spec }.compactMap { spec in
                spec.clusterMembers.map { (spec.id, Set($0)) }
            })
        }
        let before = clusters()
        #expect(!before.isEmpty)
        c.mapView.setCamera(MKMapCamera(lookingAtCenter: MapKitBridge.coordinate(Fixtures.moab), fromDistance: 20_000, pitch: 55, heading: 70), animated: false)
        c.cameraMoved()
        let after = clusters()
        // The same level: whatever cluster is on the map both times is the same cluster, member for member.
        let shared = before.keys.filter { after[$0] != nil }
        #expect(!shared.isEmpty && shared.allSatisfy { before[$0] == after[$0] })
    }

    // MARK: No coordinate

    /// A projection of a flat map `size` points across, 1 point = 16 map points, that has no coordinate above `horizon` points down.
    func projection(_ size: CGSize, horizon: Double) -> (CGPoint) -> CLLocationCoordinate2D {
        { p in
            guard p.y >= horizon else { return kCLLocationCoordinate2DInvalid }
            return MKMapPoint(x: 100_000_000 + p.x * 16, y: 100_000_000 + p.y * 16).coordinate
        }
    }

    @Test func aCornerWithNoCoordinateFallsBackToTheVisibleRectAndTheScaleOfWhatCanBeProjected() throws {
        let visible = MKMapRect(x: 99_000_000, y: 99_000_000, width: 3_000_000, height: 5_000_000)
        let camera = try #require(ClusterEngine.Camera(size: phone, heading: 0, pitch: 62, visibleMapRect: visible, coordinate: projection(phone, horizon: 100)))
        #expect(MKMapRectEqualToRect(camera.visible, visible), "with the top corners above the horizon the rect is MapKit's own")
        #expect(camera.turned)
        #expect(abs(camera.pointsPerMapPoint - 1.0 / 16) < 1e-4, "the scale is the one the points that can be projected have: \(camera.pointsPerMapPoint)")
        // With every corner projectable the rect is theirs.
        let all = try #require(ClusterEngine.Camera(size: phone, heading: 0, pitch: 0, visibleMapRect: visible, coordinate: projection(phone, horizon: -1)))
        #expect(abs(all.visible.size.width - phone.width * 16) < 1 && abs(all.pointsPerMapPoint - 1.0 / 16) < 1e-4 && !all.turned)
    }

    @Test func aViewWithNothingToProjectFallsBackToTheVisibleRectsWidthAndNoSizeMeansNoCamera() throws {
        let visible = MKMapRect(x: 99_000_000, y: 99_000_000, width: 4_660_000, height: 6_780_000)
        let camera = try #require(ClusterEngine.Camera(size: phone, heading: 30, pitch: 0, visibleMapRect: visible, coordinate: { _ in kCLLocationCoordinate2DInvalid }))
        #expect(MKMapRectEqualToRect(camera.visible, visible) && abs(camera.pointsPerMapPoint - phone.width / visible.size.width) < 1e-12 && camera.turned)
        #expect(ClusterEngine.Camera(size: .zero, heading: 0, pitch: 0, visibleMapRect: visible, coordinate: projection(phone, horizon: 0)) == nil)
    }
}
