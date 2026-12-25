import Foundation
import IterFeatures
import IterModel
import MapKit

/// What the pictures on the map say about the trip's stops, read at the camera that is drawn (DESIGN.md 3.3 point 7 and the rule ruled on
/// 25 December: **a pin stands at its stop; when tidiness and truth conflict, truth wins**).
///
/// For each stop of the open trip: which picture names it (a pin of its own, or a capsule whose label holds its number), how far that
/// picture's anchor is from the stop's own place, and whether the stop's own pin would lie on that picture there, which is what "the picture
/// stands at the stop" means: a capsule that is not under or against a stop's place names it where it is not.
///
/// One function reads the specs the engine hands MapKit and the camera MapKit draws, so the tests, the trace line (`pins:`, in stop numbers
/// and counts only) and a reader looking at a picture all see the same thing.
enum PinAudit {
    /// What names a stop.
    enum Picture: Equatable {
        /// A pin of its own at the stop's place.
        case pin
        /// A capsule, with the numbers of every stop it names.
        case capsule([Int])
        /// Nothing: no pin and no capsule holds it.
        case none
    }

    struct Naming: Equatable {
        var number: Int
        var stopID: UUID
        var picture: Picture
        /// Points from the stop's own place to the picture's anchor, on the map as drawn.
        var offset: Double
        /// Whether the stop's own pin would lie on that picture: a pin of its own does by being there, a capsule when it touches it.
        var stands: Bool
        /// Whether the stop's place is inside what the camera shows (a stop off the screen is named by nothing and needs nothing).
        var inView: Bool
    }

    /// How much two pictures may fail to touch, in points, before a capsule counts as standing away from a stop it names. The clusterer decides
    /// at the scale where pictures lie closest in the zoom bucket (a quarter of a zoom level wide); the camera may be anywhere in it, where
    /// the stop is up to 19 % farther from the capsule. So: 19 % of the two pictures' radii (about 8 pt for a pin and a capsule of two stops).
    /// Measured against 70 to 115 pt in the pictures of 25 December.
    static func slack(_ a: PinClusterer.Box, _ b: PinClusterer.Box) -> Double {
        (pow(2, 1 / PinClusterer.bucketsPerZoomLevel) - 1) * (a.height + b.height) / 2
    }

    static func namings(of trip: TripLayer, handed: [AnnotationSpec], camera: ClusterEngine.Camera, sizeFactor: Double = 1) -> [Naming] {
        var pins: Set<String> = []
        var capsules: [String: AnnotationSpec] = [:]
        for spec in handed {
            if let members = spec.clusterMembers {
                for member in members where member.hasPrefix("stop:") { capsules[member] = spec }
            } else if spec.id.hasPrefix("stop:") {
                pins.insert(spec.id)
            }
        }
        return trip.stops.map { stop in
            let id = "stop:\(stop.stopID.uuidString)"
            let place = MKMapPoint(MapKitBridge.coordinate(stop.coordinate))
            let inView = camera.visible.contains(place)
            if pins.contains(id) {
                return Naming(number: stop.number, stopID: stop.stopID, picture: .pin, offset: 0, stands: true, inView: inView)
            }
            guard let spec = capsules[id], case .stopCluster(_, let otherDay) = spec.content.kind else {
                return Naming(number: stop.number, stopID: stop.stopID, picture: .none, offset: .infinity, stands: false, inView: inView)
            }
            let anchor = MKMapPoint(MapKitBridge.coordinate(spec.coordinate))
            let scale = camera.pointsPerMapPoint
            let numbers = (spec.clusterMembers ?? []).compactMap { member in trip.stops.first { "stop:\($0.stopID.uuidString)" == member }?.number }
            guard let own = ClusterFootprints.box(of: PinContent(kind: .stop(number: stop.number, role: stop.role, otherDay: otherDay)), factor: sizeFactor),
                  let framed = ClusterFootprints.box(of: spec.content, factor: sizeFactor) else {
                return Naming(number: stop.number, stopID: stop.stopID, picture: .capsule(numbers), offset: hypot(place.x - anchor.x, place.y - anchor.y) * scale,
                              stands: false, inView: inView)
            }
            // What is seen of the capsule: its bitmap has a transparent halo that cannot lie on anything.
            let halo = max(0, (framed.height - Double(PinMetrics.stopClusterHeight) * sizeFactor) / 2)
            let seen = PinClusterer.Box(minX: framed.minX + halo, maxX: framed.maxX - halo, minY: framed.minY + halo, maxY: framed.maxY - halo)
            let touches = PinClusterer.lie(PinClusterer.StopPicture(box: own, x: place.x, y: place.y), PinClusterer.StopPicture(box: seen, x: anchor.x, y: anchor.y),
                                           scale: scale, tolerance: -slack(own, seen), turned: camera.turned)
            return Naming(number: stop.number, stopID: stop.stopID, picture: .capsule(numbers), offset: hypot(place.x - anchor.x, place.y - anchor.y) * scale,
                          stands: touches, inView: inView)
        }
    }

    /// The namings that are wrong: a stop in view that nothing names, or that a capsule names from where its pin would not touch it.
    static func faults(_ namings: [Naming]) -> [Naming] {
        namings.filter { $0.inView && !$0.stands }
    }

    /// The trace line: stop numbers, the points each picture stands from the stop it names, and whether that is where the stop is. Never a
    /// coordinate or a name.
    static func trace(of trip: TripLayer, handed: [AnnotationSpec], camera: ClusterEngine.Camera, sizeFactor: Double = 1) -> String {
        let all = namings(of: trip, handed: handed, camera: camera, sizeFactor: sizeFactor)
        let pins = all.filter { $0.picture == .pin }.map { "\($0.number)" }.joined(separator: ",")
        var capsules: [[Int]: [Naming]] = [:]
        for naming in all { if case .capsule(let numbers) = naming.picture { capsules[numbers, default: []].append(naming) } }
        let held = capsules.keys.sorted { $0.lexicographicallyPrecedes($1) }.map { numbers in
            let each = capsules[numbers]!.sorted { $0.number < $1.number }.map { "\($0.number) \(Int($0.offset.rounded())) pt \($0.stands ? "at" : "AWAY")" }.joined(separator: ", ")
            return "[\(numbers.map(String.init).joined(separator: ","))]: \(each)"
        }.joined(separator: " | ")
        let none = all.filter { $0.picture == .none }.map { "\($0.number)" }.joined(separator: ",")
        let away = faults(all).count
        let bucket = camera.key.bucket, phase = log2(camera.pointsPerMapPoint) * PinClusterer.bucketsPerZoomLevel - Double(bucket)
        return "pins: day \(trip.activeDay.map { String($0 + 1) } ?? "all") bucket \(bucket) at \(String(format: "%.2f", phase)) of it, scale \(String(format: "%.3f", camera.pointsPerMapPoint * 1e5))e-5 pins [\(pins)] capsules [\(held)] none [\(none)] away \(away)"
    }
}
