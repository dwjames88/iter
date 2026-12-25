import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// P7 without MapKit's layout: where every annotation the map holds is drawn, from its coordinate through the map's own
/// projection and its bitmap's anchor and size, and whether two of them overlap. In a test process MapKit does not move a view for
/// a later camera (see `MapViewLayoutTests`), so the views' frames cannot be read; this is the check on what the clusterer decided.
/// With MapKit's layout live it is the probe's dump (`-IterMapProbeDump YES`, docs/redesign/MAP-PERF.md).
///
/// Direction marks and light labels are not counted: they are `.high` and MapKit hides one where it comes within a few points of a
/// `.required` annotation, by design.
@MainActor
@Suite struct ClusterPlacementTests {
    let phone = CGSize(width: 390, height: 844)

    func fiveCameras() -> [(Coordinate, Double)] {
        [(Fixtures.moab, 0.5), (Fixtures.moab, 0.25), (Fixtures.moab, 0.1),
         (Coordinate(latitude: Fixtures.moab.latitude + 0.1, longitude: Fixtures.moab.longitude - 0.12), 0.3),
         (Coordinate(latitude: Fixtures.moab.latitude - 0.12, longitude: Fixtures.moab.longitude + 0.1), 0.06)]
    }

    /// The session is returned with the controller, which holds it weakly.
    func controller(_ size: CGSize) -> (session: MapSession, controller: MapController) {
        let session = MapSession()
        let c = MapController(session: session, showsUserLocation: false)
        c.mapView.frame = CGRect(origin: .zero, size: size)
        return (session, c)
    }

    /// The frames, in the view's points, of the `.required` annotations whose pictures touch the view.
    func frames(_ c: MapController) -> [(id: String, frame: CGRect)] { c.drawnFrames() }

    /// The pairs of drawn annotations that overlap by more than `tolerance` points both ways.
    func overlaps(_ c: MapController, tolerance: Double = 2) -> [String] {
        let all = frames(c)
        var pairs: [String] = []
        for i in all.indices {
            for j in all.indices where j > i {
                let r = all[i].frame.intersection(all[j].frame)
                if !r.isNull, r.width > tolerance, r.height > tolerance {
                    pairs.append("\(all[i].id.prefix(24)) vs \(all[j].id.prefix(24)) by \(Int(r.width))x\(Int(r.height))")
                }
            }
        }
        return pairs
    }

    // MARK: North up

    @Test func noTwoDrawnAnnotationsOverlapByMoreThanTwoPointsAtFiveCameraPositions() {
        let (session, c) = controller(phone)
        _ = session
        defer { c.tearDown() }
        let handle = MapDebugHandle(controller: c)
        handle.seedPins(count: 2000, center: Fixtures.moab, span: 0.5, mix: .mixed)
        for (centre, span) in fiveCameras() {
            c.mapView.setRegion(MapKitBridge.region(GeoRegion(center: centre, latitudeDelta: span, longitudeDelta: span)), animated: false)
            c.cameraMoved()
            let pairs = overlaps(c)
            print("map-measure: P7 from specs, camera span \(span) deg: \(frames(c).count) drawn, \(pairs.count) overlapping pairs over 2 pt")
            #expect(pairs.isEmpty, "\(pairs.prefix(6))")
            #expect(!frames(c).isEmpty)
        }
    }

    /// The probe's own P7 case: the sample trip (stops, legs, the selected leg's label and the Tight leg's) under 2,000 mixed pins, at
    /// the five cameras, on a phone, a bigger phone and a Mac window. Before leg labels moved off the stops at the end of a short
    /// leg this was three overlaps at the first camera on the iPhone.
    @Test func theSampleTripsLabelsAndStopsDoNotOverlapAtFiveCameraPositions() {
        for size in [phone, CGSize(width: 466, height: 678), CGSize(width: 1280, height: 820)] {
            let (session, c) = controller(size)
            defer { c.tearDown() }
            session.layers.trip = Fixtures.sampleTrip()
            MapDebugHandle(controller: c).seedPins(count: 2000, center: Fixtures.moab, span: 0.5, mix: .mixed)
            for (centre, span) in fiveCameras() {
                c.mapView.setRegion(MapKitBridge.region(GeoRegion(center: centre, latitudeDelta: span, longitudeDelta: span)), animated: false)
                c.cameraMoved()
                let drawn = frames(c)
                // A family that has no free place anywhere (2,000 pins on a phone at 0.5 degrees: every gap is narrower than a result's
                // plate) starts one cluster where it covers something (`PinClusterer.level`); the overlaps of that one cluster are what there
                // is no room for, and which camera leaves a free gap is luck. Since 25 December every stop of the trip stands at its own
                // place, so there is one pin more in the way.
                let lone = drawn.filter { $0.id.hasSuffix(":result") }.map { String($0.id.prefix(24)) }
                let forced = lone.count == 1 && !drawn.contains { $0.id.hasPrefix("result:") } ? lone : []
                let pairs = overlaps(c).filter { pair in !forced.contains { pair.contains($0) } }
                print("map-measure: P7 sample trip, \(Int(size.width))x\(Int(size.height)), span \(span) deg: \(drawn.count) drawn (\(drawn.filter { $0.id.hasPrefix("leg-label") }.count) leg labels, \(drawn.filter { $0.id.hasPrefix("stop") }.count) stops), \(pairs.count) overlapping pairs over 2 pt; longest level \(String(format: "%.1f", c.clustering.statistics.longestMainLevelMilliseconds)) ms (Debug)")
                #expect(pairs.isEmpty, "\(Int(size.width)) pt wide, span \(span): \(pairs.prefix(6))")
            }
        }
    }

    // MARK: Turned and tilted

    /// The 3D control tilts to 55 degrees, the map takes up to 60 at street altitudes and more below that, and two fingers turn it:
    /// 2,000 mixed pins in a 4 km square, seen from 2.5 km, on a phone and in a Mac window. Before the clusterer took the projection's
    /// smallest scale and made every picture a circle of its corners, a tilted map had pictures lying on each other (needing 2.7
    /// times the vertical room at 60 degrees, 2.9 times at 55 degrees turned 45).
    @Test func noTwoDrawnAnnotationsOverlapWhenTheMapIsTiltedOrTurned() {
        for size in [CGSize(width: 466, height: 678), CGSize(width: 1280, height: 820)] {
            let (session, c) = controller(size)
            _ = session
            defer { c.tearDown() }
            let handle = MapDebugHandle(controller: c)
            // 2.5 km up over a 4 km square, at 0, 55 and 60 degrees (the phone's view takes 35 at most from there), and 250 m up
            // over a 500 m square at 65 and 70 degrees and the most the map takes, 75: 2,000 pins either way.
            for (pitch, distance, span) in [(0.0, 2_500.0, 0.04), (55, 2_500, 0.04), (60, 2_500, 0.04), (65, 250, 0.005), (70, 250, 0.005), (75, 250, 0.005)] {
                handle.seedPins(count: 2000, center: Fixtures.moab, span: span, mix: .mixed)
                for heading in [0.0, 45, 90, 200] {
                    c.mapView.setCamera(MKMapCamera(lookingAtCenter: MapKitBridge.coordinate(Fixtures.moab), fromDistance: distance, pitch: pitch, heading: heading), animated: false)
                    c.cameraMoved()
                    let pairs = overlaps(c)
                    print("map-measure: P7 tilted/turned, \(Int(size.width))x\(Int(size.height)), pitch \(String(format: "%.0f", c.mapView.camera.pitch)) heading \(Int(heading)): \(frames(c).count) drawn, \(pairs.count) overlapping pairs over 2 pt")
                    // At 75 degrees the horizon is in view and the ground near it is squeezed to nothing: no scale keeps pictures apart
                    // there, so the clusterer uses the smallest the rest of the view has and a pair or two at the horizon may touch.
                    let allowed = pitch >= 75 ? 2 : 0
                    #expect(pairs.count <= allowed, "\(Int(size.width)) pt wide, pitch \(pitch), heading \(heading): \(pairs.prefix(6))")
                    #expect(!frames(c).isEmpty)
                }
            }
        }
    }
}
