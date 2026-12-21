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
            mapView.setVisibleMapRect(MapKitBridge.mapRect(region), edgePadding: framingInsets(session, margin: command.pictureMargin), animated: animated)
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

    /// The framing insets, and `margin` beyond them for the pictures at the edges, as the platform's edge padding, mirrored for
    /// right-to-left layouts (MapKit's padding is physical). The margin yields where it would leave the box under a third of the view.
    private func framingInsets(_ session: MapSession, margin: MapEdgeInsets) -> PlatformEdgeInsets {
        let framing = session.insets.framing
        var padded = MapEdgeInsets(top: framing.top + margin.top, leading: framing.leading + margin.leading,
                                   bottom: framing.bottom + margin.bottom, trailing: framing.trailing + margin.trailing)
        let size = mapView.bounds.size
        if Double(size.width) - padded.leading - padded.trailing < Double(size.width) / 3 { padded.leading = framing.leading; padded.trailing = framing.trailing }
        if Double(size.height) - padded.top - padded.bottom < Double(size.height) / 3 { padded.top = framing.top; padded.bottom = framing.bottom }
        return MapKitBridge.edgeInsets(padded, rightToLeft: isRightToLeft)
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

