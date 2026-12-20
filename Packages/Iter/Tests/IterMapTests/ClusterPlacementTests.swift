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
@MainActor
@Suite struct ClusterPlacementTests {
    let size = CGSize(width: 390, height: 844)

    func fiveCameras() -> [(Coordinate, Double)] {
        [(Fixtures.moab, 0.5), (Fixtures.moab, 0.25), (Fixtures.moab, 0.1),
         (Coordinate(latitude: Fixtures.moab.latitude + 0.1, longitude: Fixtures.moab.longitude - 0.12), 0.3),
         (Coordinate(latitude: Fixtures.moab.latitude - 0.12, longitude: Fixtures.moab.longitude + 0.1), 0.06)]
    }

    /// The frames, in the view's points, of the annotations whose pictures touch the view: where the map's own projection puts each
    /// coordinate, less its bitmap's anchor.
    func frames(_ c: MapController) -> [(id: String, frame: CGRect)] {
        let view = CGRect(origin: .zero, size: size)
        return c.mapView.annotations.compactMap { $0 as? IterAnnotation }.compactMap { a in
            let pin = c.renderedPin(for: a.spec.content)
            let p = c.mapView.convert(a.coordinate, toPointTo: c.mapView)
            let frame = CGRect(x: p.x - pin.anchor.x, y: p.y - pin.anchor.y, width: pin.image.size.width, height: pin.image.size.height)
            return frame.intersects(view) ? (a.spec.clusterMembers.map { "cluster:\($0.count):\(a.spec.content.clusterFamilyName)" } ?? a.annotationID, frame) : nil
        }
    }

    @Test func noTwoDrawnAnnotationsOverlapByMoreThanTwoPointsAtFiveCameraPositions() {
        let session = MapSession()
        let c = MapController(session: session, showsUserLocation: false)
        c.mapView.frame = CGRect(origin: .zero, size: size)
        let handle = MapDebugHandle(controller: c)
        handle.seedPins(count: 2000, center: Fixtures.moab, span: 0.5, mix: .mixed)
        for (centre, span) in fiveCameras() {
            c.mapView.setRegion(MapKitBridge.region(GeoRegion(center: centre, latitudeDelta: span, longitudeDelta: span)), animated: false)
            c.cameraMoved()
            let all = frames(c)
            var worst = 0.0
            var pairs: [String] = []
            for i in all.indices {
                for j in all.indices where j > i {
                    let r = all[i].frame.intersection(all[j].frame)
                    if !r.isNull, r.width > 2, r.height > 2 {
                        worst = max(worst, Double(max(r.width, r.height)))
                        pairs.append("\(all[i].id.prefix(14)) \(Int(all[i].frame.width))x\(Int(all[i].frame.height)) vs \(all[j].id.prefix(14)) \(Int(all[j].frame.width))x\(Int(all[j].frame.height)) by \(Int(r.width))x\(Int(r.height))")
                    }
                }
            }
            print("map-measure: P7 from specs, camera span \(span) deg (rect \(Int(c.mapView.visibleMapRect.size.width)) map points wide): \(all.count) drawn, \(pairs.count) overlapping pairs over 2 pt")
            #expect(pairs.isEmpty, "\(pairs.prefix(6))")
            #expect(all.count > 0)
        }
    }
}
