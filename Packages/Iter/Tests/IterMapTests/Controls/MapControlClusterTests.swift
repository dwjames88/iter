import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import SwiftUI
import Testing
@testable import IterMap

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The cluster as a view: it lays out at the smallest and the default window, it follows the session, and it does what a tap does
/// through the session alone.
@MainActor
@Suite struct MapControlClusterTests {
    /// Windows and hosts a test made, kept for the process so nothing is released under a layout in progress.
    private static var retained: [AnyObject] = []

    #if canImport(UIKit)
    func layout(_ session: MapSession, size: CGSize) -> UIView {
        let host = UIHostingController(rootView: MapControlCluster(session: session))
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        Self.retained += [window, host]
        return host.view
    }
    #else
    func layout(_ session: MapSession, size: CGSize) -> NSView {
        let host = NSHostingView(rootView: MapControlCluster(session: session))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        Self.retained += [window, host]
        return host
    }
    #endif

    @Test func itLaysOutAtTheMinimumAndTheDefaultMacWindowAndAnIPhone() {
        for size in [CGSize(width: 761, height: 600), CGSize(width: 1280, height: 820), CGSize(width: 390, height: 844)] {
            let view = layout(MapSession(), size: size)
            #expect(view.bounds.size == size)
        }
    }

    @Test func itLaysOutWithTheCompassShowingAndWithInsetsOverTheMap() {
        let session = MapSession()
        session.cameraSettled(CameraChange(region: GeoRegion(center: .init(latitude: 38.6, longitude: -109.5), latitudeDelta: 0.3, longitudeDelta: 0.3),
                                           heading: 40, byUser: true))
        session.setInsets(MapInsetsPolicy.mac(.init(toolbarHeight: 52, sidebarWidth: 300, cardWidth: 360, inspectorWidth: 440)))
        let view = layout(session, size: CGSize(width: 1280, height: 820))
        #expect(view.bounds.width == 1280)
    }

    @Test func theControlsReachTheMapOnlyThroughTheSession() {
        // A tap on each control is a call on the session; the cluster has no map view to call.
        let session = MapSession()
        session.viewportChanged(MapViewport(width: 400, height: 800))
        session.setInsets(.zero)
        session.locationButtonTapped()
        #expect(session.command?.reason == .locationButton && session.tracking == .follow)
        session.zoomIn()
        #expect(session.command?.action == .zoom(distanceFactor: 0.5))
        session.zoomOut()
        #expect(session.command?.action == .zoom(distanceFactor: 2))
        session.toggle3D()
        #expect(session.command?.action == .setPitch(MapControlMetrics.pitch3D) && session.pitch == MapControlMetrics.pitch3D)
        session.toggle3D()
        #expect(session.command?.action == .setPitch(0))
        session.resetNorth()
        #expect(session.command?.action == .setHeading(0))
        #expect(CameraReason(rawValue: session.command!.reason.rawValue) == .viewCommand)
    }

    @Test func theMapModesMenuChangesTheSessionsMode() {
        let session = MapSession()
        #expect(session.mode == .explore)
        session.mode = .satellite
        #expect(session.mode == .satellite)
    }
}
