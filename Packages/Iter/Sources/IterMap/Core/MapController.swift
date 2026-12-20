import CoreLocation
import Foundation
import IterFeatures
import IterModel
import MapKit
import Observation
import QuartzCore

/// What the map has done, for the rig and the tests. P8 and P9 of DESIGN.md section 10 read from it.
public struct MapStatistics: Equatable, Sendable {
    /// Times the annotation set was brought up to date, and what they did in total.
    public var annotationApplies = 0
    public var annotationsAdded = 0
    public var annotationsRemoved = 0
    public var annotationsUpdated = 0
    /// Main-thread time of the last apply (`map.annotations.apply`), and the longest.
    public var lastApplyMilliseconds = 0.0
    public var longestApplyMilliseconds = 0.0
    /// Annotation views MapKit asked for, and how many it had to make. The difference is what reuse saved.
    public var viewRequests = 0
    public var viewsCreated = 0
    /// Pin images rendered, served from the cache, evicted, and held (P9: at most 600), and the mean time to render one.
    public var pinRenders = 0
    public var pinCacheHits = 0
    public var pinEvictions = 0
    public var pinsCached = 0
    public var averagePinRenderMilliseconds = 0.0
    public var overlayApplies = 0
    public var commandsRun = 0
    /// The clusterer (`PinClusterer`, `ClusterEngine`): the places it was given, the annotations it last handed to MapKit (at most
    /// 250), the levels it worked out (and how many on the main thread, the last one's time and the longest on the main thread),
    /// levels thrown away because the places changed while they were worked out, and hand-overs.
    public var places = 0
    public var handedAnnotations = 0
    public var clusterLevels = 0
    public var clusterLevelsOnMain = 0
    public var lastClusterLevelMilliseconds = 0.0
    public var longestMainClusterLevelMilliseconds = 0.0
    public var clusterLevelsDiscarded = 0
    public var handOvers = 0

    /// Views reused as a fraction of the views requested.
    public var reuseFraction: Double { viewRequests == 0 ? 0 : 1 - Double(viewsCreated) / Double(viewRequests) }
}

/// The one `MKMapView` of a window and everything that keeps it equal to a `MapSession`: the shared coordinator of DESIGN.md 3.1.
///
/// It is created once per session (`MapController.shared(for:)`) and owns the map view for the session's life, however often a
/// SwiftUI host is rebuilt around it. It observes the session itself, so an update does not depend on a representable's update
/// pass, and it applies **diffs**: annotations by stable id, overlays by id, the configuration by mode, the camera by command
/// serial. It writes back only what the map alone knows: the visible region, the heading, the pitch, the tracking mode, the view's
/// size, the user's taps and gestures.
///
/// The platform hosts (`IterMap/iOS`, `IterMap/Mac`) are thin: they put `mapView` in a view and call `sync()`.
@MainActor
public final class MapController: NSObject {
    public let mapView: MKMapView
    public private(set) weak var session: MapSession?

    let cache: PinBitmapCache
    private(set) var environment: PinEnvironment
    private(set) var environmentVersion = 0
    public internal(set) var statistics = MapStatistics()

    // Annotations by id: what MapKit holds, which is what the clusterer handed over (`clustering`), not every place.
    var annotations: [String: IterAnnotation] = [:]
    private(set) var specs: [String: AnnotationSpec] = [:]
    private var lastAnnotationInput: AnnotationInput?
    var isApplyingAnnotations = false
    /// Every place, and the clusters and the viewport window that decide what MapKit is given (DESIGN.md 3.3 point 6).
    let clustering = ClusterEngine()

    // Overlays and extension points.
    let overlays = OverlayRegistry()
    var overlayProviders: [any MapOverlayProviding] = []
    var annotationProviders: [any MapAnnotationProviding] = []
    private var lastOverlayInput: OverlayInput?

    // Configuration, insets and camera.
    private var appliedConfiguration: ConfigurationKey?
    private var appliedMark: MapEdgeInsets?
    var executedSerial = 0
    var moveTracker = ProgrammaticMoveTracker()
    var currentMoveWasProgrammatic = false
    /// Set by the debug handle's scripted pan, so its `setCenter` calls are not taken for the user's gestures.
    var isBenchmarking = false
    var lastCommandSerial: Int?

    // Observation and scheduling.
    private var syncScheduled = false
    private var observationArmed = false
    private var installedExtensions = Set<String>()
    var observers: [Any] = []
    /// Called when the user drags an own spot to a new place (Mac). The shell moves the place.
    public var onPinMoved: ((MapSelection, Coordinate) -> Void)?

    private struct ConfigurationKey: Equatable {
        var mode: MapMode
        var satelliteLabels: Bool
    }

    private struct AnnotationInput: Equatable {
        var layers: MapLayers
        var selection: MapSelection?
        var region: GeoRegion?
        var providerRevision: Int
    }

    private struct OverlayInput: Equatable {
        var layers: MapLayers
        var selection: MapSelection?
        var mode: MapMode
        var environment: PinEnvironment
        var region: GeoRegion?
        var providerRevision: Int
    }

    private var providerRevision = 0

    // MARK: Creation

    /// The session's map: made on the first call and returned on every later one, so a window has one `MKMapView` for its whole
    /// life (DESIGN.md 3.7 acceptance 1).
    public static func shared(for session: MapSession) -> MapController {
        if let existing = session.hostStorage as? MapController { return existing }
        let controller = MapController(session: session)
        session.hostStorage = controller
        MapDebugRegistry.current = controller
        return controller
    }

    /// `showsUserLocation` is off in tests, which must not touch Core Location.
    init(session: MapSession, showsUserLocation: Bool = true, cacheLimit: Int = PinBitmapCache.defaultLimit) {
        self.session = session
        mapView = MKMapView(frame: .zero)
        cache = PinBitmapCache(limit: cacheLimit)
        environment = .default
        super.init()
        configureMapView(showsUserLocation: showsUserLocation)
        environment = PinEnvironment.current(of: mapView)
        startObserving()
        sync()
    }

    private func configureMapView(showsUserLocation: Bool) {
        mapView.delegate = self
        mapView.showsUserLocation = showsUserLocation
        mapView.isRotateEnabled = true
        mapView.isPitchEnabled = true
        // Every built-in control is off: the glass cluster draws them (DESIGN.md 3.5), so nothing is drawn twice.
        mapView.showsCompass = false
        mapView.showsUserTrackingButton = false
        mapView.pitchButtonVisibility = .hidden
        #if os(macOS)
        mapView.showsZoomControls = false
        mapView.showsPitchControl = false
        mapView.showsScale = true
        #endif
        for id in PinContent.allReuseIdentifiers {
            mapView.register(IterAnnotationView.self, forAnnotationViewWithReuseIdentifier: id)
        }
    }

    // MARK: Extension points

    /// Installs an extension, once per `identifier`. Hosts call it for every extension they are given, on every update.
    public func install(_ extension: any MapExtension) {
        guard installedExtensions.insert(`extension`.identifier).inserted else { return }
        `extension`.install(in: self)
    }

    /// Adds a source of overlays and renderers. Providers are asked in the order they were added.
    func register(overlayProvider: any MapOverlayProviding) {
        overlayProviders.append(overlayProvider)
        providerRevision += 1
        scheduleSync()
    }

    /// Adds a source of extra annotations.
    func register(annotationProvider: any MapAnnotationProviding) {
        annotationProviders.append(annotationProvider)
        providerRevision += 1
        scheduleSync()
    }

    // MARK: Sync

    /// Brings the map up to date with the session. Safe to call at any time and as often as you like: every step compares its
    /// input with what it last applied and does nothing when it is the same. The hosts call it from their update pass; the
    /// controller also calls it itself whenever something the session holds changes.
    public func sync() {
        guard let session else { return }
        // One observation at a time: calling `sync()` from every update pass of a host must not pile up registrations.
        if observationArmed {
            apply(session)
            return
        }
        observationArmed = true
        withObservationTracking {
            apply(session)
        } onChange: { [weak self] in
            // `onChange` runs before the new value is stored, on the mutating thread: hop, and apply once for any number of changes.
            Task { @MainActor in
                self?.observationArmed = false
                self?.scheduleSync()
            }
        }
    }

    func scheduleSync() {
        guard !syncScheduled else { return }
        syncScheduled = true
        Task { @MainActor [weak self] in
            self?.syncScheduled = false
            self?.sync()
        }
    }

    private func apply(_ session: MapSession) {
        applyConfiguration(mode: session.mode, satelliteLabels: session.satelliteLabels)
        applyMarkInsets(session.insets.mark)
        publishViewport(to: session)

        let layers = session.layers
        let selection = session.selection
        let needsRegion = layers.lightDirection != nil || annotationProviders.contains { $0.dependsOnSettledCamera }
        let region = needsRegion ? session.visibleRegion : nil
        applyAnnotations(layers: layers, selection: selection, region: region)
        applyOverlays(layers: layers, selection: selection, mode: session.mode,
                      region: overlayProviders.contains { $0.dependsOnSettledCamera } ? session.visibleRegion : nil)
        if let command = session.command { run(command, in: session) }
    }

    // MARK: Configuration and insets

    private func applyConfiguration(mode: MapMode, satelliteLabels: Bool) {
        let key = ConfigurationKey(mode: mode, satelliteLabels: satelliteLabels)
        guard key != appliedConfiguration else { return }
        appliedConfiguration = key
        mapView.preferredConfiguration = MapConfigurations.configuration(for: mode, satelliteLabels: satelliteLabels)
    }

    /// The Apple Maps mark and the Legal link are placed by MapKit from the map's own margins (DESIGN.md 3.7): layout margins on iOS,
    /// additional safe-area insets on Mac.
    private func applyMarkInsets(_ insets: MapEdgeInsets) {
        guard insets != appliedMark else { return }
        appliedMark = insets
        #if canImport(UIKit)
        mapView.directionalLayoutMargins = NSDirectionalEdgeInsets(top: insets.top, leading: insets.leading, bottom: insets.bottom,
                                                                    trailing: insets.trailing)
        #else
        mapView.additionalSafeAreaInsets = NSEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing)
        #endif
    }

    func publishViewport(to session: MapSession) {
        let size = mapView.bounds.size
        session.viewportChanged(MapViewport(width: Double(size.width), height: Double(size.height)))
    }

    // MARK: Annotations

    /// The specs for the current inputs: the layers' own, then any a provider adds.
    private func currentSpecs(layers: MapLayers, selection: MapSelection?, region: GeoRegion?) -> [AnnotationSpec] {
        var all = AnnotationFlattener(layers: layers, selection: selection, visibleRegion: region).specs()
        if !annotationProviders.isEmpty, let session {
            let context = MapDrawContext(layers: layers, selection: selection, mode: session.mode, environment: environment,
                                         visibleRegion: session.visibleRegion)
            for provider in annotationProviders { all.append(contentsOf: provider.annotationSpecs(for: context)) }
        }
        return all
    }

    private func applyAnnotations(layers: MapLayers, selection: MapSelection?, region: GeoRegion?) {
        let input = AnnotationInput(layers: layers, selection: selection, region: region, providerRevision: providerRevision)
        guard input != lastAnnotationInput else { return }
        lastAnnotationInput = input
        clustering.setPlaces(currentSpecs(layers: layers, selection: selection, region: region),
                             sizeFactor: Double(environment.sizeBucket.factor)) { [self] spec in
            // What a pin that never clusters covers: its bitmap around its anchor (rendered now; it is about to be shown anyway).
            let pin = renderedPin(for: spec.content)
            let size = pin.image.size
            return PinClusterer.Box(minX: -Double(pin.anchor.x), maxX: Double(size.width - pin.anchor.x),
                                    minY: -Double(pin.anchor.y), maxY: Double(size.height - pin.anchor.y))
        }
        handOver()
        syncMapKitSelection(AnnotationFlattener(layers: layers, selection: selection, visibleRegion: region))
    }

    /// What the clusterer hands MapKit for the camera now, applied as a diff of what MapKit holds.
    func handOver() {
        let next = clustering.handOver(clusterCamera())
        let changes = AnnotationDiff.changes(from: specs, to: next)
        if !changes.isEmpty {
            let started = CACurrentMediaTime()
            MapSignposts.measure("map.annotations.apply") { applyChanges(changes) }
            let ms = (CACurrentMediaTime() - started) * 1000
            statistics.annotationApplies += 1
            statistics.lastApplyMilliseconds = ms
            statistics.longestApplyMilliseconds = max(statistics.longestApplyMilliseconds, ms)
            statistics.annotationsAdded += changes.added.count
            statistics.annotationsRemoved += changes.removed.count
            statistics.annotationsUpdated += changes.updated.count
        }
        specs = Dictionary(next.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    /// The camera moved (every frame of a gesture or an animation, and when it settles): hand over again only if it went far
    /// enough or crossed a zoom bucket. Cheap otherwise: a bucket and a rectangle test.
    func cameraMoved() {
        guard clustering.needsHandOver(clusterCamera()) else { return }
        handOver()
    }

    /// The camera as the clusterer needs it: the map rect on screen and the scale the pictures are drawn at, both read through the
    /// map's own projection of the view's corners. `visibleMapRect` is not that: on the iPhone it is wider than what is drawn
    /// (measured: 186,413 map points for a view drawn 18 % smaller than `bounds.width / rect.width` says), and a heading or a pitch
    /// changes it again. The scale is the smallest of the four edges' (points per map point), so a tilted or rotated map has its
    /// pictures kept apart where they are closest. Nil before the map has a size.
    func clusterCamera() -> ClusterEngine.Camera? {
        let size = mapView.bounds.size
        guard size.width > 0, size.height > 0 else { return nil }
        let coordinates = [CGPoint(x: 0, y: 0), CGPoint(x: size.width, y: 0), CGPoint(x: size.width, y: size.height), CGPoint(x: 0, y: size.height)]
            .map { mapView.convert($0, toCoordinateFrom: mapView) }
        guard coordinates.allSatisfy({ CLLocationCoordinate2DIsValid($0) }) else {
            // A corner above the horizon of a tilted map has no coordinate: the visible rect is the best there is.
            let rect = mapView.visibleMapRect
            guard !rect.isNull, rect.size.width > 0, rect.size.width.isFinite else { return nil }
            return ClusterEngine.Camera(visible: rect, pointsPerMapPoint: Double(size.width) / rect.size.width)
        }
        let corners = coordinates.map { MKMapPoint($0) }
        // Corners across the antimeridian come back a world apart: put them on the first one's side.
        let world = MKMapSize.world.width
        let xs = corners.map { c in c.x < corners[0].x - world / 2 ? c.x + world : (c.x > corners[0].x + world / 2 ? c.x - world : c.x) }
        let ys = corners.map(\.y)
        let edges = [(hypot(xs[1] - xs[0], ys[1] - ys[0]), size.width), (hypot(xs[2] - xs[1], ys[2] - ys[1]), size.height),
                     (hypot(xs[3] - xs[2], ys[3] - ys[2]), size.width), (hypot(xs[0] - xs[3], ys[0] - ys[3]), size.height)]
        let scale = edges.map { Double($0.1) / $0.0 }.min() ?? 0
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max(), maxX > minX, scale > 0, scale.isFinite else { return nil }
        return ClusterEngine.Camera(visible: MKMapRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY), pointsPerMapPoint: scale)
    }

    private func applyChanges(_ changes: AnnotationChanges) {
        isApplyingAnnotations = true
        defer { isApplyingAnnotations = false }

        var toRemove: [IterAnnotation] = []
        var toAdd: [IterAnnotation] = []
        for id in changes.removed {
            if let a = annotations.removeValue(forKey: id) { toRemove.append(a) }
        }
        for spec in changes.added {
            let a = IterAnnotation(spec: spec)
            annotations[spec.id] = a
            toAdd.append(a)
        }
        for spec in changes.updated {
            // A score arriving, a cluster gaining or losing members: the same annotation, a new picture.
            guard let existing = annotations[spec.id] else { continue }
            if existing.apply(spec), let view = mapView.view(for: existing) as? IterAnnotationView {
                view.configure()
            }
        }
        // One pass: the clusters out and their members in (or the reverse) in the same run-loop turn, so no frame shows both or
        // neither.
        if !toRemove.isEmpty { mapView.removeAnnotations(toRemove) }
        if !toAdd.isEmpty { mapView.addAnnotations(toAdd) }
    }

    /// Keeps MapKit's own selection equal to the session's, so tapping a pin that was selected from the panel and then deselected
    /// again still reports a selection.
    private func syncMapKitSelection(_ flattener: AnnotationFlattener) {
        let wanted = flattener.selectedAnnotationID().flatMap { annotations[$0] }
        let current = mapView.selectedAnnotations.compactMap { $0 as? IterAnnotation }
        if let wanted {
            if current.count == 1, current[0] === wanted { return }
            for other in current where other !== wanted { mapView.deselectAnnotation(other, animated: false) }
            mapView.selectAnnotation(wanted, animated: false)
        } else {
            for other in current { mapView.deselectAnnotation(other, animated: false) }
        }
    }

    // MARK: Overlays

    private func applyOverlays(layers: MapLayers, selection: MapSelection?, mode: MapMode, region: GeoRegion?) {
        guard !overlayProviders.isEmpty else { return }
        let input = OverlayInput(layers: layers, selection: selection, mode: mode, environment: environment, region: region,
                                 providerRevision: providerRevision)
        guard input != lastOverlayInput else { return }
        lastOverlayInput = input
        let context = MapDrawContext(layers: layers, selection: selection, mode: mode, environment: environment, visibleRegion: region)
        let all = overlayProviders.flatMap { $0.overlaySpecs(for: context) }
        MapSignposts.measure("map.overlays.apply") { overlays.apply(all, to: mapView) }
        statistics.overlayApplies += 1
    }

    // MARK: Pin images

    /// The pins on screen read their images again: the appearance, Increase Contrast or the text size changed. The camera and the
    /// selection are not touched.
    func environmentChanged() {
        let new = PinEnvironment.current(of: mapView)
        guard new != environment else { return }
        let resized = new.sizeBucket != environment.sizeBucket
        environment = new
        environmentVersion += 1
        for annotation in mapView.annotations(in: mapView.visibleMapRect) {
            (mapView.view(for: annotation as! any MKAnnotation) as? IterAnnotationView)?.configure()
        }
        if resized {
            // Larger pins need more room: the clusters are worked out again for the new size.
            lastAnnotationInput = nil
        }
        scheduleSync()
        statistics.pinsCached = cache.count
    }

    /// Refreshes the numbers in `statistics` that live elsewhere.
    public func refreshStatistics() -> MapStatistics {
        let c = cache.statistics
        statistics.pinRenders = c.renders
        statistics.pinCacheHits = c.hits
        statistics.pinEvictions = c.evictions
        statistics.pinsCached = c.count
        statistics.averagePinRenderMilliseconds = c.averageRenderMilliseconds
        statistics.viewsCreated = IterAnnotationView.created
        let k = clustering.statistics
        statistics.places = k.places
        statistics.handedAnnotations = k.handed
        statistics.clusterLevels = k.levelsComputed
        statistics.clusterLevelsOnMain = k.levelsComputedOnMain
        statistics.lastClusterLevelMilliseconds = k.lastLevelMilliseconds
        statistics.longestMainClusterLevelMilliseconds = k.longestMainLevelMilliseconds
        statistics.clusterLevelsDiscarded = k.levelsDiscarded
        statistics.handOvers = k.handOvers
        return statistics
    }
}

extension MapController: PinImageSource {
    func renderedPin(for content: PinContent) -> RenderedPin {
        cache.pin(for: PinBitmapKey(content: content, environment: environment))
    }
}

/// The map of the most recently created controller, weakly, for the rig's debug handle.
@MainActor
enum MapDebugRegistry {
    weak static var current: MapController?
}
