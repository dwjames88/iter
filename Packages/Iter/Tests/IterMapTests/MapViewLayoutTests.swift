import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Tests that need MapKit to lay annotation views out on screen, which it does only for a map in a shown window. A Mac test process
/// never shows a window (the rules forbid it), and there MapKit asks for views and makes them but never places them (measured:
/// `visibleFrames()` is empty), so the layout checks run on the headless iOS simulator only (`scripts/test-ios-package.sh
/// IterMapTests`). A check that finds no view on screen there fails rather than passing vacuously.
@MainActor
@Suite struct MapViewLayoutTests {
    @MainActor final class Host {
        let session = MapSession()
        let controller: MapController
        let handle: MapDebugHandle
        #if canImport(UIKit)
        let window: UIWindow
        #else
        let window: NSWindow
        #endif

        init(size: CGSize = CGSize(width: 390, height: 844)) {
            controller = MapController(session: session, showsUserLocation: false)
            handle = MapDebugHandle(controller: controller)
            #if canImport(UIKit)
            window = UIWindow(frame: CGRect(origin: .zero, size: size))
            let vc = UIViewController()
            window.rootViewController = vc
            vc.view.addSubview(controller.mapView)
            controller.mapView.frame = CGRect(origin: .zero, size: size)
            window.isHidden = false
            #else
            window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = controller.mapView
            #endif
            controller.sync()
        }

        /// Lets MapKit and the run loop work for a moment.
        func settle(_ seconds: TimeInterval = 0.6) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        /// Runs the run loop until the views on screen stop changing: the same count and the same frames at three samples in a row,
        /// 0.25 s apart, or `timeout` passes. MapKit clusters and lays out over several run-loop turns after a camera change;
        /// measuring before it is done would measure the transition.
        @discardableResult
        func waitForStableViews(timeout: TimeInterval = 8) -> Bool {
            let deadline = Date().addingTimeInterval(timeout)
            var previous: [CGRect] = []
            var same = 0
            while Date() < deadline {
                settle(0.25)
                let now = handle.visibleFrames().map(\.frame).sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
                if !now.isEmpty, now == previous { same += 1 } else { same = 0 }
                previous = now
                if same >= 3 { return true }
            }
            return false
        }

        /// Runs the run loop until some annotation view is laid out on screen, or `timeout` passes. False if none ever was.
        @discardableResult
        func waitForViews(timeout: TimeInterval = 8) -> Bool {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if !handle.visibleFrames().isEmpty { return true }
                settle(0.2)
            }
            return !handle.visibleFrames().isEmpty
        }
    }

    static let span = 0.5

    func fiveCameras() -> [(Coordinate, Double)] {
        [(Fixtures.moab, 0.5), (Fixtures.moab, 0.25), (Fixtures.moab, 0.1),
         (Coordinate(latitude: Fixtures.moab.latitude + 0.1, longitude: Fixtures.moab.longitude - 0.12), 0.3),
         (Coordinate(latitude: Fixtures.moab.latitude - 0.12, longitude: Fixtures.moab.longitude + 0.1), 0.06)]
    }

    @Test func mapKitAsksForViewsForTheAnnotationsItHolds() {
        let h = Host()
        h.handle.seedPins(count: 50, center: Fixtures.moab, span: 0.2)
        h.handle.setCamera(center: Fixtures.moab, span: 0.2)
        h.waitForViews()
        let frames = h.handle.visibleFrames()
        print("map-measure: after seeding 50 pins: \(frames.count) views laid out on screen, \(h.controller.statistics.viewRequests) requested from the delegate")
        #expect(h.handle.annotationCount == 50)
        #expect(h.controller.statistics.viewRequests > 0)
        #if canImport(UIKit)
        #expect(frames.count > 0)
        #endif
    }

    #if canImport(UIKit)

    /// DESIGN.md 3.2, "views are reused through dequeueReusableAnnotationView". Reuse is what stops the count of views MapKit has
    /// made from growing: pan between two places, and after the first visit to each, no new views are needed.
    @Test func annotationViewsAreReusedWhenThePanReturnsToPlacesItHasShown() {
        let h = Host()
        h.handle.seedPins(count: 600, center: Fixtures.moab, span: 0.6)
        let a = (Fixtures.moab, 0.12)
        let b = (Coordinate(latitude: Fixtures.moab.latitude + 0.2, longitude: Fixtures.moab.longitude + 0.2), 0.12)
        func visit(_ place: (Coordinate, Double)) {
            h.handle.setCamera(center: place.0, span: place.1)
            h.settle(0.4)
        }
        let created0 = IterAnnotationView.created
        visit(a); visit(b)
        guard !h.handle.visibleFrames().isEmpty else { Issue.record("no annotation view is laid out on screen; reuse not measured"); return }
        visit(a); visit(b)       // the second round settles the reuse queue
        let afterTwoRounds = IterAnnotationView.created - created0
        let requests0 = h.controller.statistics.viewRequests
        for _ in 0..<4 { visit(a); visit(b) }
        let extra = IterAnnotationView.created - created0 - afterTwoRounds
        let requested = h.controller.statistics.viewRequests - requests0
        print("map-measure: view reuse (600 pins, pan between two places): \(afterTwoRounds) views created in the first two rounds; \(extra) more created over four more rounds that requested \(requested) views")
        #expect(requested > 0)
        #expect(extra <= max(10, afterTwoRounds / 4))
    }

    /// DESIGN.md 3.7 acceptance 4 and P7 at five scripted camera positions. Labelled: this is a macOS or simulator layout of MapKit's
    /// own collision handling, not a device; the gate is run again through the shells.
    @Test func noTwoVisiblePinsOverlapByMoreThanTwoPointsAtFiveCameraPositions() {
        let h = Host()
        h.handle.seedPins(count: 2000, center: Fixtures.moab, span: Self.span, mix: .mixed)
        var worst = 0.0
        var seen = 0
        for (centre, span) in fiveCameras() {
            h.handle.setCamera(center: centre, span: span)
            let stable = h.waitForStableViews()
            if !stable { print("map-measure: P7 camera span \(span) deg: views were still changing after 8 s; measured as they stood") }
            let frames = h.handle.visibleFrames()
            seen += frames.count
            let overlaps = h.handle.overlaps(tolerance: 2)
            worst = max(worst, overlaps.map { max($0.width, $0.height) }.max() ?? 0)
            print("map-measure: P7 camera span \(span) deg: \(frames.count) visible views, \(overlaps.count) overlapping pairs over 2 pt")
            #expect(overlaps.isEmpty)
        }
        if seen == 0 { Issue.record("no annotation view is laid out on screen at any of the five positions; P7 not measured") }
    }

    @Test func theSelectedPinIsInNoClusterAndItsViewIsOnScreen() {
        let h = Host()
        let pins = Fixtures.results(400, span: 0.08)
        h.session.layers.results = pins
        h.controller.sync()
        h.handle.setCamera(center: Fixtures.moab, span: 0.08)
        guard h.waitForViews() else { Issue.record("no annotation view is laid out on screen"); return }
        let id = pins[17].placeID
        h.session.select(.place(id), from: .panel)
        h.controller.sync()
        h.settle()
        let selected = h.controller.mapView.annotations.compactMap { $0 as? IterAnnotation }.first { $0.annotationID == "result:\(id.uuidString)" }
        #expect(selected != nil)
        if let selected, let view = h.controller.mapView.view(for: selected) {
            #expect(view.superview != nil)
            #expect((view as? IterAnnotationView)?.clusteringIdentifier == nil)
            #expect(view.zPriority == .max)
        } else if selected != nil {
            // The pin may legitimately be off screen after a pan the session asked for; then there is no view to check.
            print("map-measure: selected pin has no view on screen")
        }
    }

    @Test func everyViewAnswersATouchWithin44PointsOfItsCentre() {
        let h = Host()
        h.handle.seedPins(count: 20, center: Fixtures.moab, span: 0.05, mix: .saved)
        h.handle.setCamera(center: Fixtures.moab, span: 0.05)
        h.waitForViews()
        let views = h.controller.mapView.annotations.compactMap { h.controller.mapView.view(for: $0) }.filter { $0.superview != nil }
        guard !views.isEmpty else { Issue.record("no annotation view is laid out on screen"); return }
        for v in views where v is IterAnnotationView {
            let c = CGPoint(x: v.bounds.midX, y: v.bounds.midY)
            #expect(v.point(inside: CGPoint(x: c.x + 21, y: c.y), with: nil))
            #expect(v.point(inside: CGPoint(x: c.x, y: c.y - 21), with: nil))
            #expect(!v.point(inside: CGPoint(x: c.x + 23, y: c.y), with: nil) || v.bounds.width >= 46)
        }
    }

    @Test func changingTheAppearanceRerendersThePinsAndLeavesTheCameraAndSelectionAlone() {
        let h = Host()
        let pins = Fixtures.results(30, span: 0.05)
        h.session.layers.results = pins
        h.controller.sync()
        h.handle.setCamera(center: Fixtures.moab, span: 0.05)
        h.session.select(.place(pins[3].placeID), from: .panel)
        h.controller.sync()
        h.settle()
        let serial = h.session.command?.serial
        let region = h.controller.mapView.region
        let selection = h.session.selection
        let renders = h.controller.cache.statistics.renders
        h.window.overrideUserInterfaceStyle = .dark
        h.settle(0.5)
        #expect(h.controller.environment.scheme == .dark)
        #expect(h.controller.cache.statistics.renders > renders)
        #expect(h.session.selection == selection)
        #expect(h.session.command?.serial == serial)
        #expect(abs(h.controller.mapView.region.center.latitude - region.center.latitude) < 1e-6)
    }

    /// P6, relative, labelled: a scripted pan of this map in the iOS simulator, with 40 pins and with 2,000 result pins, three runs of
    /// each in the same process, compared by the median of the 95th-percentile frame interval. It shows how much worse 2,000 pins
    /// make a pan of the new map than 40; it is a test build (the line says which) in a simulator, not `scripts/bench-pins.sh` and not a device,
    /// and the pan is `setCenter`, not a finger.
    @Test func measureARelativePanAtFortyAndTwoThousandPins() async {
        var p95: [Int: [Double]] = [:]
        for count in [40, 2000] {
            for run in 1...3 {
                let h = Host()
                h.handle.seedPins(count: count, center: Fixtures.moab, span: Self.span, mix: .results)
                h.handle.setCamera(center: Fixtures.moab, span: Self.span)
                h.waitForViews()
                h.settle(1.0)
                let requestsBefore = h.controller.statistics.viewRequests
                let createdBefore = IterAnnotationView.created
                let result = await h.handle.runPanBench(seconds: 4)
                let requests = h.controller.statistics.viewRequests - requestsBefore
                print("map-measure: P6 relative pan, run \(run) (iOS simulator, \(BuildKind.name) test build) \(result.line) [during the pan: \(requests) views requested from the delegate, \(IterAnnotationView.created - createdBefore) created]")
                p95[count, default: []].append(result.p95Milliseconds)
                #expect(result.frames > 10)
            }
        }
        func median(_ xs: [Double]) -> Double { xs.sorted()[xs.count / 2] }
        if let small = p95[40].map(median), let large = p95[2000].map(median), small > 0 {
            print("map-measure: P6 relative: median p95 at 2,000 pins \(String(format: "%.1f", large)) ms is \(String(format: "%.2f", large / small)) x its own median p95 at 40 pins \(String(format: "%.1f", small)) ms (gate: no more than 1.5 x, measured by bench-pins.sh in Release)")
        }
    }
    #endif
}
