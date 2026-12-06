#if DEBUG || ITER_RIG
import Foundation
import MapKit
import OSLog
import QuartzCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// `-IterPanBench [seconds]`: a scripted pan of the Find map, timed frame by frame, for measuring the cost of N pins
/// (`-IterSeedPins N`). Compiled into Debug and `ITER_RIG` builds only.
///
/// A few seconds after the content is ready it finds the `MKMapView` that SwiftUI's `Map` is built on, and on every display-link
/// tick moves the map centre along a sine path (east and west, 40 % of the view's width each way, 2 cycles) as a function of
/// the clock, so a slow frame shows as a bigger jump and a longer interval. It prints one line:
///
///     iter-pan: pins=<n> seconds=<s> frames=<f> fps=<mean> nominal-ms=<1000/refresh> interval-ms median=<m> p95=<> p99=<> max=<>
///               hitches=<frames later than 1.5x nominal> hitch-ms-per-s=<sum of excess over nominal / seconds> main-busy-ms-per-s=<..>
///
/// `hitch-ms-per-s` is Apple's "hitch time ratio" measure (under 5 is good, over 10 is bad). `main-busy` is the time spent in the
/// tick itself (the camera change and what SwiftUI does about it), not MapKit's own drawing. Also a signpost interval "pan"
/// (subsystem com.dwjames.iter, category pan). It measures main-thread frame pacing while the map moves; it does not measure GPU time.
@MainActor
enum PanBench {
    static func seconds(in arguments: [String]) -> Double? {
        guard let i = arguments.firstIndex(of: "-IterPanBench") else { return nil }
        if i + 1 < arguments.count, let s = Double(arguments[i + 1]), s > 0 { return min(s, 120) }
        return 6
    }

    private static var driver: Driver?

    /// Starts the pan after `delay` seconds (the map needs a moment to draw its first tiles and pins).
    static func runIfRequested(arguments: [String], pinCount: Int, delay: Duration = .seconds(4)) async {
        guard let seconds = seconds(in: arguments) else { return }
        try? await Task.sleep(for: delay)
        guard let map = findMap() else {
            print("iter-pan: no MKMapView found under the windows (SwiftUI's Map is not backed by one in this build)")
            fflush(stdout)
            return
        }
        let driver = Driver(map: map, seconds: seconds, pins: pinCount)
        self.driver = driver
        driver.start()
    }

    private static func findMap() -> MKMapView? {
        #if os(macOS)
        for window in NSApplication.shared.windows { if let v = window.contentView.flatMap(find) { return v } }
        #else
        for scene in UIApplication.shared.connectedScenes {
            for window in (scene as? UIWindowScene)?.windows ?? [] { if let v = find(in: window) { return v } }
        }
        #endif
        return nil
    }

    #if os(macOS)
    private static func find(in view: NSView) -> MKMapView? {
        if let map = view as? MKMapView { return map }
        for sub in view.subviews { if let map = find(in: sub) { return map } }
        return nil
    }
    #else
    private static func find(in view: UIView) -> MKMapView? {
        if let map = view as? MKMapView { return map }
        for sub in view.subviews { if let map = find(in: sub) { return map } }
        return nil
    }
    #endif

    @MainActor
    final class Driver: NSObject {
        let map: MKMapView
        let seconds: Double
        let pins: Int
        let base: CLLocationCoordinate2D
        let amplitude: Double
        var link: CADisplayLink?
        var started: CFTimeInterval = 0
        var last: CFTimeInterval = 0
        var intervals: [Double] = []
        var busy: Double = 0
        var nominal: Double = 1.0 / 60
        let signposter = OSSignposter(subsystem: "com.dwjames.iter", category: "pan")
        var state: OSSignpostIntervalState?

        init(map: MKMapView, seconds: Double, pins: Int) {
            self.map = map; self.seconds = seconds; self.pins = pins
            base = map.centerCoordinate
            amplitude = map.region.span.longitudeDelta * 0.4
        }

        func start() {
            #if os(macOS)
            let link = map.displayLink(target: self, selector: #selector(tick(_:)))
            nominal = 1.0 / Double(max(1, NSScreen.main?.maximumFramesPerSecond ?? 60))
            #else
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            nominal = 1.0 / Double(max(1, UIScreen.main.maximumFramesPerSecond))
            #endif
            self.link = link
            state = signposter.beginInterval("pan", id: signposter.makeSignpostID())
            link.add(to: .main, forMode: .common)
        }

        @objc func tick(_ link: CADisplayLink) {
            let t0 = CACurrentMediaTime()
            if started == 0 { started = link.timestamp; last = link.timestamp }
            let elapsed = link.timestamp - started
            if elapsed > 0 { intervals.append(link.timestamp - last) }
            last = link.timestamp
            if elapsed >= seconds { finish(link); return }
            let phase = sin(2 * .pi * 2 * elapsed / seconds)
            map.setCenter(CLLocationCoordinate2D(latitude: base.latitude, longitude: base.longitude + amplitude * phase), animated: false)
            busy += CACurrentMediaTime() - t0
        }

        func finish(_ link: CADisplayLink) {
            link.invalidate()
            if let state { signposter.endInterval("pan", state) }
            let sorted = intervals.sorted()
            func pct(_ p: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] * 1000 }
            let total = last - started
            let hitches = intervals.filter { $0 > nominal * 1.5 }.count
            let excess = intervals.reduce(0.0) { $0 + max(0, $1 - nominal) } * 1000
            func f(_ x: Double, _ d: Int = 1) -> String { String(format: "%.\(d)f", x) }
            print("iter-pan: pins=\(pins) seconds=\(f(total)) frames=\(intervals.count) fps=\(f(Double(intervals.count) / max(total, 0.001))) nominal-ms=\(f(nominal * 1000)) "
                  + "interval-ms median=\(f(pct(0.5))) p95=\(f(pct(0.95))) p99=\(f(pct(0.99))) max=\(f((sorted.last ?? 0) * 1000)) "
                  + "hitches=\(hitches) hitch-ms-per-s=\(f(excess / max(total, 0.001))) main-busy-ms-per-s=\(f(busy * 1000 / max(total, 0.001)))")
            fflush(stdout)
            PanBench.driver = nil
        }
    }
}
#endif
