import CoreLocation
import Foundation
import IterFeatures
import IterModel
import MapKit
import QuartzCore

extension MapController: MKMapViewDelegate {
    // MARK: Views and clusters

    public func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        // Apple's own features, the user location and anything else: MapKit draws them. MapKit makes no clusters (`PinClusterer`).
        guard let pin = annotation as? IterAnnotation else { return nil }
        statistics.viewRequests += 1
        let view = mapView.dequeueReusableAnnotationView(withIdentifier: pin.spec.content.reuseIdentifier, for: annotation)
        guard let pinView = view as? IterAnnotationView else { return view }
        pinView.source = self
        pinView.configure()
        return pinView
    }

    // MARK: Tiles

    public func mapViewDidFinishLoadingMap(_ mapView: MKMapView) {
        LaunchMarks.mark("map-loaded")
    }

    public func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        LaunchMarks.mark("map-rendered", "fully=\(fullyRendered ? 1 : 0)")
    }

    // MARK: Selection

    public func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
        guard let session else { return }
        if let cluster = view.annotation as? IterAnnotation, let memberIDs = cluster.spec.clusterMembers {
            // A cluster is not selectable: tapping it zooms to its members (3.3 point 4, rule 9).
            mapView.deselectAnnotation(cluster, animated: false)
            let members = memberIDs.compactMap { clustering.place(id: $0) }.compactMap { place in
                place.selection.map { MapPinRef(selection: $0, coordinate: place.coordinate) }
            }
            session.clusterTapped(members: members)
            scheduleSync()
            return
        }
        guard let pin = view.annotation as? IterAnnotation, annotations[pin.annotationID] === pin, let selection = pin.spec.selection else { return }
        // MapKit echoing a selection the session already has (the panel chose it) is not a tap.
        if flattener(for: session).selectedAnnotationID() == pin.annotationID { return }
        session.select(selection, from: .map)
        scheduleSync()
    }

    public func mapView(_ mapView: MKMapView, didDeselect view: MKAnnotationView) {
        guard let session, !isApplyingAnnotations,
              let pin = view.annotation as? IterAnnotation, annotations[pin.annotationID] === pin else { return }
        if flattener(for: session).selectedAnnotationID() == pin.annotationID {
            session.clearSelection()
            scheduleSync()
        }
    }

    private func dependsOnSettledCamera(_ session: MapSession) -> Bool {
        session.layers.lightDirection != nil || overlayProviders.contains { $0.dependsOnSettledCamera }
            || annotationProviders.contains { $0.dependsOnSettledCamera }
    }

    private func flattener(for session: MapSession) -> AnnotationFlattener {
        AnnotationFlattener(layers: session.layers, selection: session.selection, visibleRegion: nil)
    }

    // MARK: Camera

    public func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
        let command = moveTracker.willChange(now: CACurrentMediaTime())
        currentMoveWasProgrammatic = command || isBenchmarking
    }

    /// Every frame of a gesture or an animation: the clusterer hands over again if the camera went far enough or crossed a bucket.
    public func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
        cameraMoved()
    }

    public func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        cameraMoved()
        guard let session else { return }
        let programmatic = currentMoveWasProgrammatic
        currentMoveWasProgrammatic = false
        let serial = moveTracker.didChange(wasProgrammatic: programmatic)
        // A settle after which the camera is where it was at the last one was made by no gesture: the view's size, which MapKit reports
        // as a region change and which keeps the middle and the zoom (`SettledCamera`).
        let camera = settledCamera()
        let unmoved = !programmatic && lastSettledCamera.flatMap { before in camera.map { before.isUnchanged(in: $0) } } == true
        lastSettledCamera = camera
        // While a tracking mode is following the user, the system moves the map: that is not a gesture.
        let byUser = !programmatic && !unmoved && mapView.userTrackingMode == .none
        statistics.cameraSettles += 1
        statistics.lastSettleWasByUser = byUser
        if CameraTrace.isOn { CameraTrace.log("settled \(CameraTrace.text(mapView.region)) map \(mapView.bounds.size) byUser \(byUser) unmoved \(unmoved) serial \(serial.map(String.init) ?? "-") coordinates \(traceBoxes())") }
        session.cameraSettled(CameraChange(region: MapKitBridge.geoRegion(wholeViewRegion()), heading: mapView.camera.heading,
                                           byUser: byUser, commandSerial: serial))
        session.pitchChanged(mapView.camera.pitch)
        publishViewport(to: session)
        // Anything that depends on the settled camera (light labels and lines) is asked again now, never during the gesture.
        if dependsOnSettledCamera(session) { scheduleSync() }
    }

    public func mapView(_ mapView: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) {
        session?.trackingChanged(MapKitBridge.trackingMode(mode))
    }

    // MARK: Dragging (own spots on Mac)

    public func mapView(_ mapView: MKMapView, annotationView view: MKAnnotationView, didChange newState: MKAnnotationView.DragState,
                        fromOldState oldState: MKAnnotationView.DragState) {
        guard newState == .ending, let pin = view.annotation as? IterAnnotation, let selection = pin.spec.selection else { return }
        onPinMoved?(selection, MapKitBridge.coordinate(pin.coordinate))
        view.setDragState(.none, animated: true)
    }

    // MARK: Overlays

    public func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
        for provider in overlayProviders {
            if let renderer = provider.renderer(for: overlay) { return renderer }
        }
        // An overlay nobody claims draws nothing.
        return MKOverlayRenderer(overlay: overlay)
    }
}
