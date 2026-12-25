import Foundation
import IterFeatures
import MapKit

/// Which stops lie under their cluster's picture (DESIGN.md 3.3 point 7, as ruled on 24 December; `PinClusterer+Stops` says why). A leg's
/// end is replaced by a cluster's coordinate only for these; a leg is undrawn only when both its ends are under one capsule.
extension ClusterEngine {
    /// The stops of clusters that lie under their cluster's picture at `scale` (the most zoomed-in scale of the bucket, where a member is
    /// farthest from the seed in points), by the stop.
    func underCapsules(of level: PinClusterer.Level) -> [UUID: StopCluster] {
        guard hasStops, !level.key.turned else { return [:] }
        let scale = PinClusterer.scale(ofBucket: level.bucket + 1)
        var found: [UUID: StopCluster] = [:]
        for group in level.groups where group.count > 1 && PinClusterer.stopFamilies.contains(group.family) {
            let seed = places[group.seed]
            let cluster = StopCluster(id: "cluster:\(seed.id)", coordinate: seed.coordinate)
            let box = clusterer.box(of: group)
            let at = MKMapPoint(MapKitBridge.coordinate(seed.coordinate))
            let t = PinClusterer.underTolerance
            for member in group.members {
                let p = MKMapPoint(MapKitBridge.coordinate(places[member].coordinate))
                let dx = (p.x - at.x) * scale, dy = (p.y - at.y) * scale
                guard dx >= box.minX - t, dx <= box.maxX + t, dy >= box.minY - t, dy <= box.maxY + t,
                      let id = UUID(uuidString: String(places[member].id.dropFirst("stop:".count))) else { continue }
                found[id] = cluster
            }
        }
        return found
    }
}
