import Foundation
import IterFeatures
import IterModel
import MapKit
import QuartzCore

/// Running `CameraCommand`s (DESIGN.md 3.6). The session decided; this only carries it out, once per serial, unanimated under
/// Reduce Motion (G33).
extension MapController {
    func run(_ command: CameraCommand, in session: MapSession) {
        guard command.serial > executedSerial else { return }
        // A map with no size yet cannot frame anything. The command stays pending and runs when the size arrives.
        guard !mapView.bounds.isEmpty else { return }
        executedSerial = command.serial
        statistics.commandsRun += 1
        let animated = !PlatformAccessibility.reduceMotion
        moveTracker.began(serial: command.serial, now: CACurrentMediaTime())
        switch command.action {
        case .setRegion(let region):
            mapView.setRegion(MapKitBridge.region(region), animated: animated)
        case .fit(let region):
            mapView.setVisibleMapRect(MapKitBridge.mapRect(region), edgePadding: framingInsets(session), animated: animated)
        case .setCenter(let coordinate):
            mapView.setCenter(MapKitBridge.coordinate(coordinate), animated: animated)
        case .follow(let mode):
            mapView.setUserTrackingMode(MapKitBridge.trackingMode(mode), animated: animated)
        case .zoom(let factor):
            changeCamera(animated: animated) { $0.centerCoordinateDistance = max(50, $0.centerCoordinateDistance * factor) }
        case .setHeading(let heading):
            changeCamera(animated: animated) { $0.heading = heading }
        case .setPitch(let pitch):
            changeCamera(animated: animated) { $0.pitch = pitch }
        }
    }

    /// The framing insets as the platform's edge padding, mirrored for right-to-left layouts (MapKit's padding is physical).
    private func framingInsets(_ session: MapSession) -> PlatformEdgeInsets {
        MapKitBridge.edgeInsets(session.insets.framing, rightToLeft: isRightToLeft)
    }

    private var isRightToLeft: Bool {
        #if canImport(UIKit)
        mapView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        #else
        mapView.userInterfaceLayoutDirection == .rightToLeft
        #endif
    }

    private func changeCamera(animated: Bool, _ change: (MKMapCamera) -> Void) {
        guard let camera = mapView.camera.copy() as? MKMapCamera else { return }
        change(camera)
        mapView.setCamera(camera, animated: animated)
    }

    /// The size arrived or changed: tell the session, and run any command that was waiting for a size.
    func sizeChanged() {
        cameraMoved()
        guard let session else { return }
        publishViewport(to: session)
        scheduleSync()
    }
}

