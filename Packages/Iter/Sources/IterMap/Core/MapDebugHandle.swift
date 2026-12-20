import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import QuartzCore

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// A handle on the window's map for the rig: seed N synthetic pins, run a scripted pan, read what the map did. It drives the real
/// path (`MapSession.layers`, then the controller's diff and apply), so what it measures is what the app does.
///
/// It is compiled in every configuration, because the rig's Release run (`scripts/bench-pins.sh`) needs it and the package is not
/// built with the app's `ITER_RIG` flag. It does nothing until something calls it; the rig's launch switches (`-IterSeedPins`,
/// `-IterPanBench`) and the code that calls it stay in `Rig/`, which is wrapped in `#if DEBUG || ITER_RIG`.
///
/// ```swift
/// guard let handle = MapDebugHandle.current else { return }
/// let seeded = handle.seedPins(count: 2_000, center: moab, span: 0.5)
/// handle.setCamera(center: moab, span: 0.5)
/// let result = await handle.runPanBench(seconds: 6)
/// print(result.line)
/// ```
@MainActor
public final class MapDebugHandle {
    let controller: MapController

    /// The handle of the most recently created map, or nil before there is one.
    public static var current: MapDebugHandle? {
        MapDebugRegistry.current.map { MapDebugHandle(controller: $0) }
    }

    init(controller: MapController) {
        self.controller = controller
    }

    public var session: MapSession? { controller.session }
    public var mapView: MKMapView { controller.mapView }

    /// Everything the controller has counted.
    public var statistics: MapStatistics { controller.refreshStatistics() }

    /// The places the map draws, each as itself or inside a cluster: what the layers hold, whatever the camera.
    public var annotationCount: Int { controller.clustering.places.count }

    /// The annotations MapKit holds now: what the clusterer handed over near the viewport (at most 250), clusters included.
    public var handedCount: Int { controller.mapView.annotations.reduce(0) { $0 + ($1 is IterAnnotation ? 1 : 0) } }

    // MARK: Seeding

    /// What the synthetic pins are.
    public enum Mix: Sendable {
        /// Result pins only, ranks 1 to N with scores: DESIGN.md 3.3's 2,000 result pins.
        case results
        /// Saved places only: the load the old rig seeded.
        case saved
        /// Mostly results, with saved places and own spots among them (`.required` annotations count for P7).
        case mixed
    }

    public struct SeedReport: Sendable {
        public var count: Int
        /// Main-thread time for the diff and apply, in milliseconds (`map.annotations.apply`, P8: at most 150).
        public var applyMilliseconds: Double
        /// Time from assigning the layers to the map being up to date, including the flatten.
        public var totalMilliseconds: Double
    }

    /// Puts `count` synthetic pins on the map, spread over a square `span` degrees of latitude on a side around `center`, by the
    /// same fixed sequence the old rig used, so every run draws the same map. Replaces any pins seeded before.
    @discardableResult
    public func seedPins(count: Int, center: Coordinate, span: Double, mix: Mix = .results) -> SeedReport {
        guard let session else { return SeedReport(count: 0, applyMilliseconds: 0, totalMilliseconds: 0) }
        let n = min(max(count, 0), 20_000)
        var rng = SplitMix64(seed: 0x17E2_2026)
        let windows = LightWindowKind.allCases
        var results: [ResultPin] = []
        var saved: [SavedPin] = []
        for i in 0..<n {
            let lat = center.latitude + (Double.unit(&rng) - 0.5) * span
            let lon = center.longitude + (Double.unit(&rng) - 0.5) * span / max(0.2, cos(center.latitude * .pi / 180))
            let c = Coordinate(latitude: lat, longitude: lon)
            let id = Self.id(i)
            let kind: Int
            switch mix {
            case .results: kind = 0
            case .saved: kind = 1
            case .mixed: kind = i % 25 == 0 ? 2 : (i % 8 == 0 ? 1 : 0)
            }
            if kind == 0 {
                let score = Int(Double.unit(&rng) * 100)
                results.append(ResultPin(placeID: id, coordinate: c, name: "Rig place \(i + 1)", accessibilityTitle: "Rig place \(i + 1), score \(score)",
                                         rank: i + 1, score: score, window: windows[i % windows.count], timeText: "7:24 AM",
                                         isLowConfidence: i % 17 == 0, isSaved: i % 13 == 0))
            } else {
                saved.append(SavedPin(placeID: id, coordinate: c, name: "Rig place \(i + 1)", symbolName: kind == 2 ? "mappin" : "mountain.2",
                                      isOwnSpot: kind == 2))
            }
        }
        let started = CACurrentMediaTime()
        session.layers.results = results
        session.layers.saved = saved
        controller.sync()
        let total = (CACurrentMediaTime() - started) * 1000
        return SeedReport(count: n, applyMilliseconds: controller.statistics.lastApplyMilliseconds, totalMilliseconds: total)
    }

    /// Takes the seeded pins off.
    public func clearPins() {
        guard let session else { return }
        session.layers.results = []
        session.layers.saved = []
        controller.sync()
    }

    /// A stable UUID for the i-th synthetic place.
    nonisolated static func id(_ i: Int) -> UUID {
        UUID(uuid: (0x17, 0xE2, 0x20, 0x26, 0, 0, 0, 0, 0, 0, 0, 0, UInt8((i >> 24) & 0xFF), UInt8((i >> 16) & 0xFF), UInt8((i >> 8) & 0xFF), UInt8(i & 0xFF)))
    }

    // MARK: Camera

    /// Puts the camera on a square `span` degrees of latitude tall, unanimated, without it counting as a gesture.
    public func setCamera(center: Coordinate, span: Double) {
        controller.moveTracker.began(serial: -1, now: CACurrentMediaTime())
        let region = GeoRegion(center: center, latitudeDelta: span, longitudeDelta: span)
        controller.mapView.setRegion(MapKitBridge.region(region), animated: false)
    }

    // MARK: Layout check (P7)

    public struct Overlap: Sendable {
        public var first: String
        public var second: String
        public var width: Double
        public var height: Double
    }

    /// The frames of the annotation views that are on screen, in the map view's own coordinates, by annotation id. Clusters are
    /// named `cluster:<n members>:<family>`.
    public func visibleFrames() -> [(id: String, frame: CGRect)] {
        var out: [(String, CGRect)] = []
        let map = controller.mapView
        for case let annotation as IterAnnotation in map.annotations(in: map.visibleMapRect) {
            guard let view = map.view(for: annotation), view.superview != nil, !view.isHidden else { continue }
            let id = annotation.spec.clusterMembers.map { "cluster:\($0.count):\(annotation.spec.content.clusterFamilyName)" } ?? annotation.annotationID
            out.append((id, view.frame))
        }
        return out
    }

    /// The count check of 3.3: the places whose coordinate is in the visible rect; how many of them are in an annotation MapKit
    /// holds (as themselves or as a member of a cluster); and the annotations in the visible rect with the places they stand for (a
    /// cluster counts its members). Every place in view is covered when `covered == inView`. (A cluster drawn just inside the edge
    /// may count members just outside it, and the reverse, so `drawnCount` is close to `inView`, not equal.)
    public func placesInView() -> (inView: Int, covered: Int, drawn: Int, drawnCount: Int) {
        let map = controller.mapView
        let rect = map.visibleMapRect
        var handedMembers = Set<String>()
        for case let annotation as IterAnnotation in map.annotations {
            if let members = annotation.spec.clusterMembers { handedMembers.formUnion(members) } else { handedMembers.insert(annotation.annotationID) }
        }
        let inView = controller.clustering.places.filter { rect.contains(MKMapPoint(MapKitBridge.coordinate($0.coordinate))) }
        var drawnCount = 0, drawn = 0
        for case let annotation as IterAnnotation in map.annotations(in: rect) {
            drawn += 1
            drawnCount += annotation.spec.clusterMembers?.count ?? 1
        }
        return (inView.count, inView.filter { handedMembers.contains($0.id) }.count, drawn, drawnCount)
    }

    /// The camera as the clusterer sees it: the bucket and the scale (points per map point) it works from, beside what
    /// `bounds.width / visibleMapRect.width` would say (on the iPhone the two differ by a fifth, see `clusterCamera()`), the points
    /// the map view is wide, the pitch and the heading.
    public func clusterCameraDescription() -> String {
        let map = controller.mapView
        let camera = controller.clusterCamera()
        let rect = map.visibleMapRect
        func f(_ x: Double) -> String { String(format: "%.6f", x) }
        return "bucket=\(camera.map { String(PinClusterer.bucket(pointsPerMapPoint: $0.pointsPerMapPoint)) } ?? "none") "
            + "points-per-map-point clusterer=\(camera.map { f($0.pointsPerMapPoint) } ?? "none") bounds-over-visible-rect=\(f(rect.size.width > 0 ? map.bounds.width / rect.size.width : 0)) "
            + "bounds=\(Int(map.bounds.width))x\(Int(map.bounds.height)) pitch=\(map.camera.pitch) heading=\(map.camera.heading)"
    }

    /// How many of the views on screen are not where their coordinate and their bitmap's anchor put them (more than 1.5 pt off):
    /// the views MapKit has not moved for the camera it has now, as a count, of those checked, and the first one.
    public func misplacedViews() -> (misplaced: Int, checked: Int, example: String) {
        let map = controller.mapView
        var misplaced = 0, checked = 0
        var example = ""
        for case let annotation as IterAnnotation in map.annotations(in: map.visibleMapRect) {
            guard let view = map.view(for: annotation), view.superview != nil, !view.isHidden else { continue }
            let pin = controller.renderedPin(for: annotation.spec.content)
            let p = map.convert(annotation.coordinate, toPointTo: map)
            let expected = CGRect(x: p.x - pin.anchor.x, y: p.y - pin.anchor.y, width: pin.image.size.width, height: pin.image.size.height)
            checked += 1
            if abs(view.frame.minX - expected.minX) > 1.5 || abs(view.frame.minY - expected.minY) > 1.5 || abs(view.frame.width - expected.width) > 1.5 {
                misplaced += 1
                if example.isEmpty { example = "\(annotation.annotationID.prefix(20)) frame \(view.frame) expected \(expected)" }
            }
        }
        return (misplaced, checked, example)
    }

    /// Pairs of visible annotation frames that overlap by more than `tolerance` points in both directions (P7: 2 pt). The views'
    /// own frames are the bitmaps' sizes, not the 44-point touch areas.
    public func overlaps(tolerance: Double = 2) -> [Overlap] {
        let frames = visibleFrames().sorted { $0.frame.minX < $1.frame.minX }
        var out: [Overlap] = []
        for i in frames.indices {
            for j in (i + 1)..<max(i + 1, frames.count) {
                if frames[j].frame.minX >= frames[i].frame.maxX - tolerance { break }
                let r = frames[i].frame.intersection(frames[j].frame)
                if !r.isNull, Double(r.width) > tolerance, Double(r.height) > tolerance {
                    out.append(Overlap(first: frames[i].id, second: frames[j].id, width: Double(r.width), height: Double(r.height)))
                }
            }
        }
        return out
    }

    // MARK: The scripted pan

    /// What a pan measured. `line` is the rig's `iter-pan:` line, field for field, so `scripts/bench-pins.sh` reads it unchanged.
    public struct PanResult: Sendable {
        public var pins: Int
        public var seconds: Double
        public var frames: Int
        public var fps: Double
        public var nominalMilliseconds: Double
        public var medianMilliseconds: Double
        public var p95Milliseconds: Double
        public var p99Milliseconds: Double
        public var maxMilliseconds: Double
        public var hitches: Int
        public var hitchMillisecondsPerSecond: Double
        public var mainBusyMillisecondsPerSecond: Double
        /// Every frame interval in milliseconds, in order, for a histogram (the rig prints it beside the line).
        public var intervalsMilliseconds: [Double] = []

        public var line: String {
            func f(_ x: Double, _ d: Int = 1) -> String { String(format: "%.\(d)f", x) }
            return "iter-pan: pins=\(pins) seconds=\(f(seconds)) frames=\(frames) fps=\(f(fps)) nominal-ms=\(f(nominalMilliseconds)) "
                + "interval-ms median=\(f(medianMilliseconds)) p95=\(f(p95Milliseconds)) p99=\(f(p99Milliseconds)) max=\(f(maxMilliseconds)) "
                + "hitches=\(hitches) hitch-ms-per-s=\(f(hitchMillisecondsPerSecond)) main-busy-ms-per-s=\(f(mainBusyMillisecondsPerSecond))"
        }
    }

    /// Moves the map's centre along the rig's sine path (east and west, 40 % of the width each way, two cycles) as a function of
    /// the clock, on every display-link tick, and returns the frame intervals. A slow frame shows as a long interval.
    ///
    /// This measures main-thread frame pacing while the camera moves, as the rig's `-IterPanBench` does: it does not measure GPU
    /// time, and the pan is `setCenter`, not a finger. The moves are not counted as the user's gestures.
    public func runPanBench(seconds: Double = 6) async -> PanResult {
        let pins = annotationCount
        return await withCheckedContinuation { continuation in
            let driver = PanDriver(controller: controller, seconds: min(max(seconds, 1), 120), pins: pins) { result in
                continuation.resume(returning: result)
            }
            driver.start()
        }
    }
}

/// The display-link driver of the scripted pan.
@MainActor
private final class PanDriver: NSObject {
    let controller: MapController
    let seconds: Double
    let pins: Int
    let finish: (MapDebugHandle.PanResult) -> Void
    let baseLatitude: Double
    let baseLongitude: Double
    let amplitude: Double
    var started: CFTimeInterval = 0
    var last: CFTimeInterval = 0
    var intervals: [Double] = []
    var busy = 0.0
    var nominal = 1.0 / 60
    var link: CADisplayLink?
    var keepAlive: PanDriver?

    init(controller: MapController, seconds: Double, pins: Int, finish: @escaping (MapDebugHandle.PanResult) -> Void) {
        self.controller = controller
        self.seconds = seconds
        self.pins = pins
        self.finish = finish
        let map = controller.mapView
        baseLatitude = map.centerCoordinate.latitude
        baseLongitude = map.centerCoordinate.longitude
        amplitude = map.region.span.longitudeDelta * 0.4
    }

    func start() {
        keepAlive = self
        controller.isBenchmarking = true
        #if canImport(UIKit)
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        nominal = 1.0 / Double(max(1, UIScreen.main.maximumFramesPerSecond))
        link.add(to: .main, forMode: .common)
        #else
        let link = controller.mapView.displayLink(target: self, selector: #selector(tick(_:)))
        nominal = 1.0 / Double(max(1, NSScreen.main?.maximumFramesPerSecond ?? 60))
        link.add(to: .main, forMode: .common)
        #endif
        self.link = link
    }

    @objc func tick(_ link: CADisplayLink) {
        let t0 = CACurrentMediaTime()
        if started == 0 { started = link.timestamp; last = link.timestamp }
        let elapsed = link.timestamp - started
        if elapsed > 0 { intervals.append(link.timestamp - last) }
        last = link.timestamp
        if elapsed >= seconds { complete(link); return }
        let phase = sin(2 * .pi * 2 * elapsed / seconds)
        controller.mapView.setCenter(CLLocationCoordinate2D(latitude: baseLatitude, longitude: baseLongitude + amplitude * phase), animated: false)
        busy += CACurrentMediaTime() - t0
    }

    func complete(_ link: CADisplayLink) {
        link.invalidate()
        controller.isBenchmarking = false
        let sorted = intervals.sorted()
        func pct(_ p: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] * 1000 }
        let total = max(last - started, 0.001)
        let excess = intervals.reduce(0.0) { $0 + max(0, $1 - nominal) } * 1000
        let result = MapDebugHandle.PanResult(
            pins: pins, seconds: total, frames: intervals.count, fps: Double(intervals.count) / total, nominalMilliseconds: nominal * 1000,
            medianMilliseconds: pct(0.5), p95Milliseconds: pct(0.95), p99Milliseconds: pct(0.99), maxMilliseconds: (sorted.last ?? 0) * 1000,
            hitches: intervals.filter { $0 > nominal * 1.5 }.count, hitchMillisecondsPerSecond: excess / total,
            mainBusyMillisecondsPerSecond: busy * 1000 / total, intervalsMilliseconds: intervals.map { $0 * 1000 })
        keepAlive = nil
        finish(result)
    }
}

/// A small deterministic generator, so the same N always lands on the same coordinates (the rig's own sequence).
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension Double {
    static func unit(_ rng: inout SplitMix64) -> Double { Double(rng.next() >> 11) / Double(1 << 53) }
}
