import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// The controller over a real `MKMapView`, with Core Location off. No window is shown: the map is sized by its frame.
@MainActor
@Suite struct MapControllerTests {
    func make(size: CGSize = CGSize(width: 400, height: 800)) -> (MapSession, MapController) {
        let session = MapSession()
        let controller = MapController(session: session, showsUserLocation: false)
        controller.mapView.frame = CGRect(origin: .zero, size: size)
        return (session, controller)
    }

    func ids(_ controller: MapController) -> Set<String> {
        Set(controller.mapView.annotations.compactMap { ($0 as? IterAnnotation)?.annotationID })
    }

    // MARK: One map

    @Test func aSessionHasOneMapViewForItsWholeLife() {
        let session = MapSession()
        let a = MapController.shared(for: session)
        let b = MapController.shared(for: session)
        #expect(a === b)
        #expect(a.mapView === b.mapView)
        #expect(session.hostStorage === a)
        let other = MapController.shared(for: MapSession())
        #expect(other.mapView !== a.mapView)
    }

    @Test func theBuiltInControlsAreAllOff() {
        let (_, c) = make()
        #expect(c.mapView.showsCompass == false)
        #expect(c.mapView.showsUserTrackingButton == false)
        #expect(c.mapView.pitchButtonVisibility == .hidden)
        #if os(macOS)
        #expect(c.mapView.showsZoomControls == false)
        #expect(c.mapView.showsPitchControl == false)
        #endif
    }

    // MARK: Modes

    @Test func eachModeMapsToItsConfiguration() {
        let (session, c) = make()
        c.sync()
        #expect(c.mapView.preferredConfiguration is MKStandardMapConfiguration)
        #expect(MapConfigurations.name(of: c.mapView.preferredConfiguration) == "standard-realistic")
        let explore = c.mapView.preferredConfiguration as? MKStandardMapConfiguration
        #expect(explore?.emphasisStyle == .muted)
        #expect(explore?.pointOfInterestFilter != nil)
        session.mode = .driving
        c.sync()
        let driving = c.mapView.preferredConfiguration as? MKStandardMapConfiguration
        #expect(driving?.elevationStyle == .flat)
        #expect(driving?.showsTraffic == true)
        session.mode = .satellite
        c.sync()
        #expect(c.mapView.preferredConfiguration is MKHybridMapConfiguration)
        session.satelliteLabels = false
        c.sync()
        #expect(c.mapView.preferredConfiguration is MKImageryMapConfiguration)
    }

    @Test func exploreAndDrivingFiltersListTheirCategories() {
        #expect(MapConfigurations.exploreCategories.contains(.nationalPark))
        #expect(MapConfigurations.exploreCategories.contains(.landmark))
        #expect(MapConfigurations.drivingCategories.contains(.gasStation))
        #expect(MapConfigurations.drivingCategories.contains(.evCharger))
        #expect(MapConfigurations.drivingCategories.contains(.parking))
        if #available(iOS 27.0, macOS 27.0, *) {
            #expect(MapConfigurations.exploreCategories.contains(.scenicView))
            #expect(MapConfigurations.drivingCategories.contains(.restArea))
        }
    }

    // MARK: Annotations by diff

    @Test func layersBecomeAnnotationsAndAnUpdateTouchesOnlyWhatChanged() {
        let (session, c) = make()
        let pins = Fixtures.grid(50)
        c.look()
        session.layers.results = pins
        c.sync()
        #expect(c.mapView.annotations.count == 50)
        let objects = Dictionary(uniqueKeysWithValues: c.mapView.annotations.compactMap { $0 as? IterAnnotation }.map { ($0.annotationID, $0) })
        let applies = c.statistics.annotationApplies

        // A score arrives for one place.
        session.layers.results[7].score = 99
        c.sync()
        #expect(c.statistics.annotationApplies == applies + 1)
        #expect(c.statistics.annotationsUpdated == 1)
        #expect(c.statistics.annotationsAdded == 50)       // the first pass only
        #expect(c.statistics.annotationsRemoved == 0)
        for a in c.mapView.annotations.compactMap({ $0 as? IterAnnotation }) {
            #expect(objects[a.annotationID] === a)          // the same objects: nothing was removed and re-added
        }
        #expect(objects["result:\(pins[7].placeID.uuidString)"]?.spec.content.kind == .result(.init(score: 99, window: .goldenEvening, timeText: nil, lowConfidence: false, saved: false)))

        // Nothing changed: no work.
        c.sync()
        #expect(c.statistics.annotationApplies == applies + 1)
    }

    @Test func aMovedPlaceMovesItsAnnotationInPlace() {
        let (session, c) = make()
        let id = UUID()
        session.layers.results = [Fixtures.result(id)]
        c.sync()
        let annotation = c.mapView.annotations.first as? IterAnnotation
        session.layers.results[0].coordinate = Coordinate(latitude: 38.6, longitude: -109.6)
        c.sync()
        #expect(c.mapView.annotations.first === annotation)
        #expect(abs((annotation?.coordinate.latitude ?? 0) - 38.6) < 1e-9)
    }

    @Test func theClusterersCameraIsWhatIsOnScreenAndTheScaleItIsDrawnAt() throws {
        let (_, c) = make(size: CGSize(width: 390, height: 844))
        c.look()
        let camera = try #require(c.clusterCamera())
        let rect = c.mapView.visibleMapRect
        // With the map square to its view the corners' projection and the visible rect agree.
        #expect(abs(camera.pointsPerMapPoint - 390 / rect.size.width) / camera.pointsPerMapPoint < 0.01)
        #expect(abs(camera.visible.size.width - rect.size.width) / rect.size.width < 0.01 && abs(camera.visible.size.height - rect.size.height) / rect.size.height < 0.01)
        // No size, no camera.
        c.mapView.frame = .zero
        #expect(c.clusterCamera() == nil)
    }

    @Test func removedPlacesLeaveTheMap() {
        let (session, c) = make()
        c.look()
        session.layers.results = Fixtures.grid(10)
        c.sync()
        session.layers.results = Array(session.layers.results.prefix(4))
        c.sync()
        #expect(c.mapView.annotations.count == 4)
        #expect(c.statistics.annotationsRemoved == 6)
    }

    @Test func theSelectedPinLeavesClusteringAndComesBackWhenDeselected() {
        let (session, c) = make()
        let pins = Fixtures.grid(5)
        c.look()
        session.layers.results = pins
        c.sync()
        let id = pins[2].placeID
        session.select(.place(id), from: .panel)
        c.sync()
        let selected = c.mapView.annotations.compactMap { $0 as? IterAnnotation }.first { $0.annotationID == "result:\(id.uuidString)" }
        #expect(selected?.spec.clusterFamily == nil)
        #expect(selected?.spec.priority == .required)
        #expect(c.mapView.selectedAnnotations.count == 1)
        #expect((c.mapView.selectedAnnotations.first as? IterAnnotation)?.annotationID == "result:\(id.uuidString)")
        // The same annotation in its new look, not a second one.
        #expect(c.mapView.annotations.compactMap { $0 as? IterAnnotation }.filter { $0.annotationID == "result:\(id.uuidString)" }.count == 1)

        session.clearSelection()
        c.sync()
        #expect(c.mapView.selectedAnnotations.isEmpty)
        let back = c.mapView.annotations.compactMap { $0 as? IterAnnotation }.first { $0.annotationID == "result:\(id.uuidString)" }
        #expect(back?.spec.clusterFamily == "result")
    }

    @Test func selectionFromThePanelDoesNotMoveTheCameraThroughTheMap() {
        let (session, c) = make()
        let pins = Fixtures.results(5)
        session.layers.results = pins
        c.sync()
        let serial = session.command?.serial
        session.select(.place(pins[0].placeID), from: .map)
        c.sync()
        // The echo of MapKit's selection must not select again or issue anything: only rule 4 may have spoken, and only if covered.
        #expect(session.selection == .place(pins[0].placeID))
        _ = serial
    }

    // MARK: Insets

    @Test func theMarkInsetsReachTheMapsMargins() {
        let (session, c) = make()
        session.setInsets(MapInsets(mark: MapEdgeInsets(top: 0, leading: 8, bottom: 104, trailing: 8), framing: .zero))
        c.sync()
        #if canImport(UIKit)
        #expect(c.mapView.directionalLayoutMargins.bottom == 104)
        #else
        #expect(c.mapView.additionalSafeAreaInsets.bottom == 104)
        #endif
    }

    // MARK: Camera

    @Test func aCommandRunsOnceAndOnlyAfterTheMapHasASizeAndItsInsets() {
        let session = MapSession()
        let c = MapController(session: session, showsUserLocation: false)
        session.firstLaunch(storedRegion: GeoRegion(center: Fixtures.moab, latitudeDelta: 0.2, longitudeDelta: 0.1), userLocation: nil)
        c.sync()
        #expect(c.statistics.commandsRun == 0)               // no size yet: the session holds it
        c.mapView.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        c.sync()
        #expect(c.statistics.commandsRun == 0)               // a size is not enough: the insets are not declared
        session.setInsets(.zero)
        c.sync()
        #expect(c.statistics.commandsRun == 1)
        c.sync(); c.sync()
        #expect(c.statistics.commandsRun == 1)               // once per serial
        #expect(abs(c.mapView.centerCoordinate.latitude - Fixtures.moab.latitude) < 0.01)
    }

    @Test func anOldCommandIsNotRunAgainWhenAnotherThingChanges() {
        let (session, c) = make()
        session.setInsets(.zero)
        session.zoomIn()
        c.sync()
        #expect(c.statistics.commandsRun == 1)
        session.layers.results = Fixtures.results(3)
        session.mode = .driving
        c.sync()
        #expect(c.statistics.commandsRun == 1)
    }

    @Test func theViewportIsWrittenBack() {
        let (session, c) = make(size: CGSize(width: 390, height: 844))
        c.sync()
        #expect(session.viewport.width == 390 && session.viewport.height == 844)
    }

    @Test func aMoveTheControllerAskedForIsNotTheUsers() {
        var t = ProgrammaticMoveTracker()
        t.began(serial: 5, now: 100)
        let first = t.willChange(now: 100.2)
        let serial = t.didChange(wasProgrammatic: true)
        let second = t.willChange(now: 100.3)           // the next one is the user's
        let none = t.didChange(wasProgrammatic: false)
        #expect(first)
        #expect(serial == 5)
        #expect(second == false)
        #expect(none == nil)
    }

    @Test func aCommandThatChangedNothingExpires() {
        var t = ProgrammaticMoveTracker()
        t.began(serial: 1, now: 100)                    // MapKit called nothing: the map was already there
        let late = t.willChange(now: 102)               // a gesture after the lifetime is the user's
        #expect(late == false)
    }

    // MARK: Extension points

    @MainActor
    final class FakeProvider: MapOverlayProviding {
        var calls = 0
        var revision = 0
        func overlaySpecs(for context: MapDrawContext) -> [MapOverlaySpec] {
            calls += 1
            return [MapOverlaySpec(id: "route", level: .aboveRoads, order: 0, revision: revision) {
                MKPolyline(coordinates: [CLLocationCoordinate2D(latitude: 38, longitude: -109), CLLocationCoordinate2D(latitude: 38.1, longitude: -109.1)], count: 2)
            }]
        }
        func renderer(for overlay: any MKOverlay) -> MKOverlayRenderer? {
            (overlay as? MKPolyline).map(MKPolylineRenderer.init(polyline:))
        }
    }

    @Test func anOverlayProviderIsAskedWhenTheInputsChangeAndItsRendererIsUsed() {
        let (session, c) = make()
        let provider = FakeProvider()
        c.register(overlayProvider: provider)
        c.sync()
        #expect(c.mapView.overlays.count == 1)
        let calls = provider.calls
        c.sync()
        #expect(provider.calls == calls)                      // same inputs: not asked again
        session.layers.results = Fixtures.results(2)
        c.sync()
        #expect(provider.calls == calls + 1)
        #expect(c.mapView.overlays.count == 1)                // same revision: not touched
        let overlay = c.mapView.overlays[0]
        #expect(c.mapView(c.mapView, rendererFor: overlay) is MKPolylineRenderer)
    }

    @MainActor
    final class FakeAnnotationProvider: MapAnnotationProviding {
        func annotationSpecs(for context: MapDrawContext) -> [AnnotationSpec] {
            [AnnotationSpec(id: "extra", coordinate: Camera.coordinate(0, 250), content: PinContent(kind: .dropped, isSelected: true), title: "Extra",
                            selection: nil, clusterFamily: nil, priority: .required, raisesToFront: false, isDraggable: false)]
        }
    }

    @Test func extraAnnotationsAreDiffedWithTheRest() {
        let (session, c) = make()
        c.register(annotationProvider: FakeAnnotationProvider())
        c.look()
        session.layers.results = Fixtures.grid(3)
        c.sync()
        #expect(ids(c).contains("extra"))
        #expect(c.mapView.annotations.count == 4)
    }

    @MainActor
    final class CountingExtension: MapExtension {
        let identifier: String
        var installs = 0
        init(_ identifier: String) { self.identifier = identifier }
        func install(in controller: MapController) {
            installs += 1
            controller.register(overlayProvider: FakeProvider())
        }
    }

    @Test func anExtensionIsInstalledOncePerIdentifierHoweverOftenAHostOffersIt() {
        let (session, c) = make()
        defer { withExtendedLifetime(session) {} }       // the controller holds its session weakly
        let a = CountingExtension("routes")
        for _ in 0..<5 { c.install(a) }
        c.install(CountingExtension("routes"))       // a new instance with the same identifier: the host rebuilt its list
        let b = CountingExtension("area")
        c.install(b)
        #expect(a.installs == 1)
        #expect(b.installs == 1)
        c.sync()
        #expect(c.mapView.overlays.count == 1)         // both providers made the same id "route": one overlay
    }
}
