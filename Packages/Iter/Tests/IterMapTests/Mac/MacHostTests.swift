#if os(macOS)
import AppKit
import Foundation
import IterFeatures
import MapKit
import SwiftUI
import Testing
@testable import IterMap

/// The Mac host (DESIGN.md 3.1 and 3.7): one map per window however often SwiftUI rebuilds the representable, and the mark's inset
/// reaching the map. (A Mac test process never shows a window, so what MapKit lays out on screen is seen in the render probe, not
/// here: see `Rig/Shared/MapProbe.swift`.)
@MainActor
@Suite struct MacHostTests {
    func session() -> (MapSession, MapController) {
        let session = MapSession()
        // `shared(for:)` makes a controller that shows the user's location, which a test must not start: hand it one that does not.
        let controller = MapController(session: session, showsUserLocation: false)
        session.hostStorage = controller
        return (session, controller)
    }

    func host(_ session: MapSession, size: CGSize = CGSize(width: 900, height: 600)) -> (NSHostingView<IterMapView>, NSWindow) {
        let view = NSHostingView(rootView: IterMapView(session: session))
        view.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        return (view, window)
    }

    func contains(_ map: MKMapView, in root: NSView) -> Bool {
        if root === map { return true }
        return root.subviews.contains { contains(map, in: $0) }
    }

    @Test func theRepresentablePutsTheSessionsOneMapOnScreen() {
        let (session, controller) = session()
        let (view, _) = host(session)
        #expect(contains(controller.mapView, in: view))
    }

    @Test func aRebuiltRepresentableIsTheSameMapNotANewOne() {
        let (session, controller) = session()
        let (first, w1) = host(session)
        #expect(contains(controller.mapView, in: first))
        w1.contentView = nil
        let (second, _) = host(session)
        #expect(contains(controller.mapView, in: second))
        #expect(MapController.shared(for: session) === controller, "one controller, so one MKMapView, for the session's life")
        #expect(MapController.shared(for: session).mapView === controller.mapView)
    }

    @Test func extensionsAreInstalledOnceHoweverOftenTheListIsBuilt() {
        let (session, controller) = session()
        let view = NSHostingView(rootView: IterMapView(session: session, extensions: IterMapStandard.extensions()))
        view.frame = CGRect(x: 0, y: 0, width: 600, height: 400)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        for _ in 0..<3 {
            view.rootView = IterMapView(session: session, extensions: IterMapStandard.extensions())
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        #expect(controller.overlayProviders.count == 4)
    }

    @Test func theMarkInsetReachesTheMapAsAdditionalSafeAreaInsets() {
        let (session, controller) = session()
        let (_, _) = host(session)
        session.setInsets(MapInsetsPolicy.mac(.init(toolbarHeight: 52, sidebarWidth: 300, cardWidth: 360, inspectorWidth: 380), systemSafeArea: MapEdgeInsets(top: 32)))
        controller.sync()
        let a = controller.mapView.additionalSafeAreaInsets
        #expect(a.top == 20 && a.left == 672 && a.right == 380 && a.bottom == 0)
        session.setInsets(.zero)
        controller.sync()
        #expect(controller.mapView.additionalSafeAreaInsets.left == 0)
    }

    @Test func theMapsOwnControlsAreOffSoNothingIsDrawnTwice() {
        let (_, controller) = session()
        let map = controller.mapView
        #expect(!map.showsCompass && !map.showsZoomControls && !map.showsPitchControl)
        #expect(map.showsScale, "the scale is the system's (3.5)")
    }
}
#endif
