#if DEBUG || ITER_RIG
import Foundation
import IterFeatures
import IterMap
import IterModel
import MapKit
import SwiftUI
#if os(macOS)
import AppKit
typealias PlatformView = NSView
#else
import UIKit
typealias PlatformView = UIView
#endif

/// `-IterMapProbe YES` (render copy, Debug and `ITER_RIG` builds): the app's one window shows only the new map layer, `IterMapView`
/// over a `MapSession`, with the control cluster, sample pins, a sample route and a searched area, so the map can be seen and
/// measured before the shells that will hold it exist. Nothing else of the app is built into the window: no sidebar, no sheet.
///
/// It honours the rig's own switches by driving `MapDebugHandle.current`, and prints the same `iter-pan:` line
/// `scripts/bench-pins.sh` parses:
///
/// | Switch | Effect |
/// |---|---|
/// | `-IterMapProbe YES` | the probe window instead of the shell |
/// | `-IterSeedPins N` | N synthetic result pins on the map through the handle (`-IterMapProbeMix results\|saved\|mixed`), in place of the sample pins |
/// | `-IterMapCamera lat,lon,span` | the camera (default: Moab, 0.35 degrees) |
/// | `-IterPanBench [seconds]` | the scripted pan through the handle, after the map has had a moment to draw; prints `iter-pan:` |
/// | `-IterMapProbeSurfaces top,sidebar,card,inspector` | Mac: fake surfaces of those sizes (points) over the map, whose reported frames set the insets, to see where the mark goes |
/// | `-IterMapProbeHeading degrees` | rotates the map, so the compass shows |
/// | `-IterMapProbeMode explore\|driving\|satellite` | the map mode |
/// | `-IterMapProbeLight YES` | selects the first sample result and draws its light-direction lines and labels |
/// | `-IterMapProbeSelect N` | selects sample result N (1 to 16; 16 has a score of 100), or seeded result N when pins are seeded |
/// | `-IterMapProbeZoom span` | after seeding, puts the camera on that span (degrees) around `-IterMapProbeZoomCentre lat,lon` or the camera's centre |
/// | `-IterMapProbeDump YES` | 2 s after ready, logs the visible views, clusters, overlaps over 2 pt (P7) and the places-in-view count sum |
/// | `-IterClock 12\|24` | the clock the selected plate shows its time in ("7:24 AM" or "07:24") |
/// | `-IterMapProbeRoute NO` | no route and no area (to measure what they cost); `lines`, `stops` or `area` draws only that part |
/// | `-IterMapProbeControls NO` | no control cluster (to measure what the glass costs) |
/// | `-IterMapProbeSample YES\|NO` | the sample pins (default: yes unless pins are seeded or the pan is measured) |
/// | `-IterMapProbeMark YES` | logs where the Apple Maps mark and the Legal link are: the map view's subviews in its bottom 260 pt (class names for the log only), the margins it was given, and the sheet stand-in's top, to measure the gap above the sheet (3.7, G36) |
/// | `-IterMapProbeBare mapkit\|iter\|swiftui` | not our map: a bare `MKMapView` in an `NSViewRepresentable`/`UIViewRepresentable` with nothing of ours on it (`mapkit`: MapKit's defaults; `iter`: the explore mode's configuration, `MapConfigurations`), or SwiftUI's `Map` (`swiftui`, what the current app draws). Panned by `PanBench`, the driver the current app is panned by. The reference for what a hosted `MKMapView` can do on this display |
///
/// Sample pins and the seeded ones never mix: seeding replaces the sample pins. The route and the area stay at every pin count, so
/// the pan figures compare the same map with only the pins changing.
@MainActor
enum MapProbe {
    static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static func value(_ key: String) -> String? {
        guard let i = arguments.firstIndex(of: key), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }

    static var isRequested: Bool {
        guard let v = value("-IterMapProbe")?.lowercased() else { return false }
        return ["yes", "true", "1"].contains(v)
    }

    @MainActor struct Config {
        var seedCount = PinLoad.count(in: MapProbe.arguments) ?? 0
        var camera: (center: Coordinate, span: Double) = MapProbe.camera()
        var panSeconds = PanBench.seconds(in: MapProbe.arguments)
        var surfaces = MapProbe.surfaces()
        var heading = MapProbe.value("-IterMapProbeHeading").flatMap(Double.init)
        var mode = MapProbe.value("-IterMapProbeMode").flatMap { MapMode(rawValue: $0.lowercased()) } ?? .explore
        var light = MapProbe.value("-IterMapProbeLight")?.lowercased() == "yes"
        var select = MapProbe.value("-IterMapProbeSelect").flatMap(Int.init)
        var clock24 = MapProbe.value("-IterClock") == "24"
        var route = MapProbe.value("-IterMapProbeRoute")?.lowercased() != "no"
        /// Which parts of the sample trip: `-IterMapProbeRoute lines|stops|area` draws only that part (lines include the leg marks).
        var routeParts: Set<String> = {
            switch MapProbe.value("-IterMapProbeRoute")?.lowercased() {
            case "lines": ["lines"]
            case "stops": ["stops"]
            case "area": ["area"]
            case "no": []
            default: ["lines", "stops", "area"]
            }
        }()
        var controls = MapProbe.value("-IterMapProbeControls")?.lowercased() != "no"
        var bare = MapProbe.value("-IterMapProbeBare")?.lowercased()
        var mix: MapDebugHandle.Mix = {
            switch MapProbe.value("-IterMapProbeMix")?.lowercased() {
            case "saved": .saved
            case "mixed": .mixed
            default: .results
            }
        }()
        var sample: Bool {
            switch MapProbe.value("-IterMapProbeSample")?.lowercased() {
            case "yes": true
            case "no": false
            default: seedCount == 0 && panSeconds == nil
            }
        }
    }

    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)

    /// Where the mark and the Legal link are: every view of the map's own, near its bottom edge, in the map view's coordinates, with
    /// the margins it was given. The class names are for reading the log, nothing here calls or reads anything private.
    @MainActor static func logMark(_ map: MKMapView) {
        #if os(macOS)
        let given = "additionalSafeAreaInsets=\(map.additionalSafeAreaInsets) safeAreaInsets=\(map.safeAreaInsets)"
        #else
        let given = "directionalLayoutMargins=\(map.directionalLayoutMargins) layoutMargins=\(map.layoutMargins) safeAreaInsets=\(map.safeAreaInsets)"
        #endif
        log("mark map bounds=\(map.bounds.size) \(given)")
        func walk(_ view: MKMapView, _ v: PlatformView, _ depth: Int) {
            for sub in v.subviews {
                #if os(macOS)
                let frame = map.convert(sub.bounds, from: sub)
                let hidden = sub.isHidden
                let label = sub.accessibilityLabel() ?? ""
                #else
                let frame = map.convert(sub.bounds, from: sub)
                let hidden = sub.isHidden || sub.alpha < 0.01
                let label = sub.accessibilityLabel ?? ""
                #endif
                if frame.maxY > map.bounds.height - 260, frame.width < 320, frame.height < 90, frame.width > 1 {
                    log("mark view \(String(describing: type(of: sub))) frame=\(frame) bottom-gap-to-view=\(map.bounds.height - frame.maxY)\(hidden ? " hidden" : "") label=\"\(label)\" depth=\(depth)")
                }
                if depth < 4 { walk(view, sub, depth + 1) }
            }
        }
        walk(map, map, 0)
    }

    /// The explore mode's `MKMapConfiguration`, as `IterMap` makes it (`MapConfigurations` is internal to the package: rebuilt here
    /// from the same public MapKit calls, so the bare map can be given exactly what ours has).
    static func exploreConfiguration() -> MKMapConfiguration {
        let c = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
        c.pointOfInterestFilter = MKPointOfInterestFilter(including: [.nationalPark, .park, .beach, .campground, .hiking, .nationalMonument, .landmark, .castle, .fortress])
        return c
    }

    static func camera() -> (Coordinate, Double) {
        if let parts = value("-IterMapCamera")?.split(separator: ",").compactMap({ Double($0) }), parts.count == 3 {
            return (Coordinate(latitude: parts[0], longitude: parts[1]), parts[2])
        }
        return (Coordinate(latitude: 38.63, longitude: -109.58), 0.35)
    }

    /// `top,sidebar,card,inspector` in points, or nil.
    static func surfaces() -> (top: Double, sidebar: Double, card: Double, inspector: Double)? {
        guard let parts = value("-IterMapProbeSurfaces")?.split(separator: ",").compactMap({ Double($0) }), parts.count == 4 else { return nil }
        return (parts[0], parts[1], parts[2], parts[3])
    }

    static func log(_ text: String) {
        print("iter-probe: \(text)")
        fflush(stdout)
    }
}

/// The sample map: a trip near Moab with an out-and-back day, a second day with an estimated leg, results, saved places, and an
/// area. Fixed values, so every capture is the same map.
enum MapProbeSample {
    static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))! }

    /// A road-like path: the straight line with a bend or two, `points` vertices.
    static func road(_ a: Coordinate, _ b: Coordinate, points: Int = 40, bend: Double = 0.012) -> [Coordinate] {
        (0...points).map { i in
            let t = Double(i) / Double(points)
            let wobble = sin(t * .pi * 3) * bend * sin(t * .pi)
            return Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * t + wobble * 0.4,
                              longitude: a.longitude + (b.longitude - a.longitude) * t + wobble)
        }
    }

    static func layers(trip: Bool, pins: Bool, light: Bool, clock24: Bool = false,
                       parts: Set<String> = ["lines", "stops", "area"]) -> MapLayers {
        var layers = MapLayers()
        if trip {
            let lodging = Coordinate(latitude: 38.5733, longitude: -109.5498)
            let windows = Coordinate(latitude: 38.6877, longitude: -109.5360)
            let delicate = Coordinate(latitude: 38.7436, longitude: -109.5195)
            let deadHorse = Coordinate(latitude: 38.4837, longitude: -109.7410)
            let island = Coordinate(latitude: 38.4640, longitude: -109.8210)
            let needles = Coordinate(latitude: 38.2200, longitude: -109.7600)
            let tripID = id(9000)
            let a = road(lodging, windows), b = road(windows, delicate, bend: 0.006)
            let day0Back = Array(b.reversed()) + Array(a.reversed())
            let stops = [
                StopPin(tripID: tripID, stopID: id(9001), coordinate: lodging, name: "Moab Lodging", number: 0, role: .lodging, day: 0),
                StopPin(tripID: tripID, stopID: id(9002), coordinate: windows, name: "The Windows", number: 1, day: 0),
                StopPin(tripID: tripID, stopID: id(9003), coordinate: delicate, name: "Delicate Arch", number: 2, day: 0),
                StopPin(tripID: tripID, stopID: id(9004), coordinate: deadHorse, name: "Dead Horse Point", number: 1, day: 1),
                StopPin(tripID: tripID, stopID: id(9005), coordinate: island, name: "Island in the Sky", number: 2, day: 1),
                StopPin(tripID: tripID, stopID: id(9006), coordinate: needles, name: "Needles Overlook", number: 3, day: 1),
            ]
            let legs = [
                LegValue(id: "d0-l0", day: 0, path: a, durationText: "24 min"),
                LegValue(id: "d0-l1", day: 0, path: b, durationText: "18 min"),
                LegValue(id: "d0-l2", day: 0, path: day0Back, durationText: "41 min", flag: .tight, flagText: "Tight"),
                LegValue(id: "d1-l0", day: 1, path: road(lodging, deadHorse, bend: 0.02), durationText: "32 min"),
                LegValue(id: "d1-l1", day: 1, path: road(deadHorse, island, points: 20, bend: 0.01), durationText: "26 min"),
                LegValue(id: "d1-l2", day: 1, path: [island, needles], isEstimated: true, durationText: "1 h 20 min"),
            ]
            layers.trip = TripLayer(tripID: tripID, activeDay: 0, stops: parts.contains("stops") ? stops : [],
                                    legs: parts.contains("lines") ? legs : [], selectedLegID: parts.contains("lines") ? "d0-l1" : nil)
            if !parts.contains("lines") && !parts.contains("stops") { layers.trip = nil }
            // A ring around the searched area, east of the trip.
            let c = Coordinate(latitude: 38.64, longitude: -109.36)
            if parts.contains("area") { layers.areaOutline = [[
                Coordinate(latitude: c.latitude + 0.07, longitude: c.longitude - 0.09), Coordinate(latitude: c.latitude + 0.09, longitude: c.longitude + 0.05),
                Coordinate(latitude: c.latitude + 0.02, longitude: c.longitude + 0.12), Coordinate(latitude: c.latitude - 0.08, longitude: c.longitude + 0.08),
                Coordinate(latitude: c.latitude - 0.09, longitude: c.longitude - 0.04), Coordinate(latitude: c.latitude - 0.02, longitude: c.longitude - 0.10),
            ]] }
        }
        if pins {
            let windows: [LightWindowKind] = [.goldenMorning, .goldenEvening, .blueMorning, .blueEvening]
            let spots: [(Double, Double, Int?)] = [
                (38.60, -109.40, 82), (38.66, -109.31, 64), (38.52, -109.33, 41), (38.71, -109.44, 93), (38.57, -109.28, nil),
                (38.62, -109.46, 55), (38.55, -109.42, 71), (38.69, -109.27, 28), (38.74, -109.35, 88), (38.50, -109.38, 47),
                // Three that crowd one place, and two that crowd another, to see the clusters form.
                (38.640, -109.250, 60), (38.6405, -109.2495, 70), (38.6398, -109.2503, 52), (38.540, -109.470, 66), (38.5402, -109.4697, 59),
                // A score of 100 fills the plate's score column.
                (38.505, -109.450, 100),
            ]
            layers.results = spots.enumerated().map { i, s in
                ResultPin(placeID: id(i + 1), coordinate: Coordinate(latitude: s.0, longitude: s.1), name: "Sample spot \(i + 1)",
                          accessibilityTitle: "Sample spot \(i + 1), score \(s.2.map(String.init) ?? "none")", rank: i + 1, score: s.2,
                          window: windows[i % windows.count], timeText: clock24 ? "07:24" : "7:24 AM", isLowConfidence: i % 5 == 3, isSaved: i % 6 == 2)
            }
            layers.saved = [
                SavedPin(placeID: id(500), coordinate: Coordinate(latitude: 38.58, longitude: -109.62), name: "Saved arch", symbolName: "mountain.2"),
                SavedPin(placeID: id(501), coordinate: Coordinate(latitude: 38.45, longitude: -109.55), name: "Saved canyon", symbolName: "camera"),
                SavedPin(placeID: id(502), coordinate: Coordinate(latitude: 38.68, longitude: -109.62), name: "My own spot", symbolName: "mappin", isOwnSpot: true),
            ]
        }
        if light, let first = layers.results.first {
            layers.lightDirection = LightDirectionLayer(origin: first.coordinate, lines: [
                LightLine(kind: .sunrise, bearing: 119, labelText: "7:24 AM · 119° ESE", window: .goldenMorning),
                LightLine(kind: .sunset, bearing: 241, labelText: "5:08 PM · 241° WSW", window: .goldenEvening),
                LightLine(kind: .sunNow, bearing: 190, labelText: "12:10 PM · 190° S", window: nil),
                LightLine(kind: .moonrise, bearing: 98, labelText: "Moonrise 9:02 PM · 98° E", window: nil),
                LightLine(kind: .milkyWayCore, bearing: 160, labelText: "Core 2:10 AM · 160° SSE", window: nil),
            ])
        }
        return layers
    }
}

/// The probe's view: the map, its controls, and (when asked) fake surfaces. The same view for both platforms; the platform entry
/// (`MapProbeWindow`, `MapProbeRoot`) says what to do when the map is ready.
struct MapProbeView: View {
    let config: MapProbe.Config
    /// Called once the camera is set, the layers are applied and the first frame has gone: content is ready.
    let ready: @MainActor (_ detail: String) -> Void

    @State private var session = MapSession()
    @State private var started = false

    var body: some View {
        if let bare = config.bare {
            bareMap(bare)
                .ignoresSafeArea()
                #if os(macOS)
                .frame(minWidth: 761, minHeight: 600)
                #endif
                .task { await runBare() }
        } else {
            mapWithControls
        }
    }

    /// A map with none of ours on it, and the camera the probe would give ours (see `-IterMapProbeBare`).
    @ViewBuilder private func bareMap(_ kind: String) -> some View {
        let region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: config.camera.center.latitude, longitude: config.camera.center.longitude),
                                        span: MKCoordinateSpan(latitudeDelta: config.camera.span, longitudeDelta: config.camera.span))
        if kind == "swiftui" {
            Map(initialPosition: .region(region))
        } else {
            BareMapView(region: region, configuration: kind == "iter" ? MapProbe.exploreConfiguration() : nil)
        }
    }

    private func runBare() async {
        guard !started else { return }
        started = true
        try? await Task.sleep(for: .milliseconds(300))
        ready("bare=\(config.bare ?? "")")
        // The driver the current app is panned by, after the wait it gives MapKit to draw its first tiles.
        await PanBench.runIfRequested(arguments: MapProbe.arguments, pinCount: 0)
    }

    private var mapWithControls: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                IterMapView(session: session, extensions: IterMapStandard.extensions())
                    .ignoresSafeArea()
                #if os(macOS)
                surfaces(top: proxy.safeAreaInsets.top).ignoresSafeArea()
                #else
                phoneSheet(safe: proxy.safeAreaInsets)
                #endif
            }
            .mapSurfaceSpace()
            #if os(macOS)
            .overlay { if config.controls { MapControlCluster(session: session) } }
            .publishesMacMapInsets(to: session)
            #else
            .overlay { if config.controls { MapControlCluster(session: session) } }
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 761, minHeight: 600)
        #endif
        .task { await run() }
    }

    #if os(macOS)
    /// Fake surfaces over the map, drawn flat (no glass, so the glass count stays the cluster's) and reporting their real frames.
    @ViewBuilder private func surfaces(top safeTop: Double) -> some View {
        if let s = config.surfaces {
            let fill = Color.gray.opacity(0.45)
            VStack(spacing: 0) {
                Rectangle().fill(fill).frame(height: s.top).overlay(label("toolbar \(Int(s.top))")).mapSurface(.toolbar)
                Spacer(minLength: 0)
            }
            if s.sidebar > 0 {
                HStack(spacing: 0) {
                    Rectangle().fill(fill).frame(width: s.sidebar).overlay(label("sidebar \(Int(s.sidebar))")).mapSurface(.sidebar)
                    Spacer(minLength: 0)
                }
                .padding(.top, s.top)
            }
            if s.card > 0 {
                HStack(spacing: 0) {
                    Rectangle().fill(fill).frame(width: s.card, height: 220).overlay(label("card \(Int(s.card))")).mapSurface(.card)
                    Spacer(minLength: 0)
                }
                .padding(.leading, s.sidebar + MapInsetsPolicy.cardGap)
                .padding(.top, s.top + MapInsetsPolicy.cardGap)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            if s.inspector > 0 {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Rectangle().fill(fill).frame(width: s.inspector).overlay(label("inspector \(Int(s.inspector))")).mapSurface(.inspector)
                }
                .padding(.top, s.top)
            }
        } else {
            // No fake surfaces: the toolbar is the title bar, reported by its height.
            Color.clear.frame(width: 1, height: 1)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.caption.monospaced()).foregroundStyle(.white)
    }
    #else
    /// iPhone: a flat stand-in for the sheet at its lowest resting detent, which sets the mark's bottom inset (104).
    @ViewBuilder private func phoneSheet(safe: EdgeInsets) -> some View {
        let lowest = 84.0, inset = 10.0
        VStack {
            Spacer()
            RoundedRectangle(cornerRadius: 28).fill(Color.gray.opacity(0.45)).frame(height: lowest).padding(.horizontal, inset)
                .overlay(Text("sheet \(Int(lowest))").font(.caption.monospaced()).foregroundStyle(.white))
        }
        .padding(.bottom, inset)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            session.setInsets(MapInsetsPolicy.phone(.init(lowestRestingDetent: lowest, sheetInset: inset, currentTop: lowest + inset),
                                                    systemSafeArea: MapEdgeInsets(top: safe.top, leading: safe.leading, bottom: safe.bottom,
                                                                                  trailing: safe.trailing)))
        }
    }
    #endif

    private func run() async {
        guard !started else { return }
        started = true
        session.mode = config.mode
        // The map is created by the host when the view first appears; wait until it has a size, because MapKit ignores a region it
        // has no room to show.
        var handle: MapDebugHandle?
        for _ in 0..<500 {
            if let h = MapDebugHandle.current, h.session === session, !h.mapView.bounds.isEmpty { handle = h; break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        guard let handle else { MapProbe.log("no map appeared"); return }
        handle.setCamera(center: config.camera.center, span: config.camera.span)

        var detail = "probe=1"
        session.layers = MapProbeSample.layers(trip: !config.routeParts.isEmpty, pins: config.sample, light: config.light, clock24: config.clock24,
                                               parts: config.routeParts)
        if config.light, let first = session.layers.results.first { session.select(.place(first.placeID), from: .map) }
        if let n = config.select, session.layers.results.indices.contains(n - 1) { session.select(.place(session.layers.results[n - 1].placeID), from: .map) }
        if config.seedCount > 0 {
            let report = handle.seedPins(count: config.seedCount, center: config.camera.center, span: config.camera.span, mix: config.mix)
            MapProbe.log("seeded \(report.count) pins apply-ms=\(String(format: "%.1f", report.applyMilliseconds)) total-ms=\(String(format: "%.1f", report.totalMilliseconds))")
            // With seeded pins, -IterMapProbeSelect N selects seeded result N.
            if let n = config.select, session.layers.results.indices.contains(n - 1) {
                session.select(.place(session.layers.results[n - 1].placeID), from: .map)
            }
        }
        if let zoom = MapProbe.value("-IterMapProbeZoom").flatMap(Double.init), zoom > 0 {
            // The camera after the pins are seeded, so a zoomed-in look shows the same field of pins.
            let centre = MapProbe.value("-IterMapProbeZoomCentre")?.split(separator: ",").compactMap { Double($0) }
            let c = centre?.count == 2 ? Coordinate(latitude: centre![0], longitude: centre![1]) : config.camera.center
            handle.setCamera(center: c, span: zoom)
        }
        if let heading = config.heading { session.rotate(to: heading) }
        if MapProbe.value("-IterMapProbeMark")?.lowercased() == "yes" {
            try? await Task.sleep(for: .seconds(2))   // the mark lays itself out after the first tiles
            MapProbe.logMark(handle.mapView)
        }
        detail += " pins=\(handle.annotationCount) route=\(config.route) controls=\(config.controls) mode=\(config.mode.rawValue)"
        let m = session.insets.mark
        #if os(macOS)
        let applied = "additional=\(handle.mapView.additionalSafeAreaInsets)"
        #else
        let applied = "directionalLayoutMargins=\(handle.mapView.directionalLayoutMargins)"
        #endif
        MapProbe.log("insets mark top=\(m.top) leading=\(m.leading) bottom=\(m.bottom) trailing=\(m.trailing) mapView-safe=\(handle.mapView.safeAreaInsets) \(applied) bounds=\(handle.mapView.bounds.size)")
        // Let the first commit, the first tiles and the annotation views go by before calling the content ready.
        try? await Task.sleep(for: .milliseconds(300))
        ready(detail)
        if MapProbe.value("-IterMapProbeDump")?.lowercased() == "yes" {
            try? await Task.sleep(for: .seconds(2))
            let frames = handle.visibleFrames()
            MapProbe.log("visible annotation views=\(frames.count) legs=\(frames.filter { $0.id.hasPrefix("leg") }.map { "\($0.id)@\(Int($0.frame.midX)),\(Int($0.frame.midY))" })")
            for case let annotation as MKAnnotation in handle.mapView.selectedAnnotations {
                if let view = handle.mapView.view(for: annotation) {
                    let p = handle.mapView.convert(annotation.coordinate, toPointTo: handle.mapView)
                    MapProbe.log("selected pin frame=\(view.frame) coordinate-at=\(p) centerOffset=\(view.centerOffset)")
                }
            }
            let all = handle.mapView.annotations.compactMap { $0 as? NSObject }.map { String(describing: type(of: $0)) }
            MapProbe.log("annotations in map=\(all.count) kinds=\(Dictionary(grouping: all, by: { $0 }).mapValues(\.count))")
            let overlaps = handle.overlaps()
            let sum = handle.placesInView()
            let clusters = frames.filter { $0.id.hasPrefix("cluster:") }
            MapProbe.log("visible views=\(frames.count) clusters=\(clusters.count) singles=\(frames.count - clusters.count) overlaps-over-2pt=\(overlaps.count)"
                         + " worst=\(overlaps.map { max($0.width, $0.height) }.max().map { String(format: "%.1f", $0) } ?? "0")"
                         + " places-in-view=\(sum.inView) covered=\(sum.covered) drawn-annotations=\(sum.drawn) their-count=\(sum.drawnCount) selected=\(handle.mapView.selectedAnnotations.count)")
            let placed = handle.misplacedViews()
            MapProbe.log("camera \(handle.clusterCameraDescription()); views not where their coordinate puts them: \(placed.misplaced) of \(placed.checked) \(placed.example)")
            for o in overlaps.prefix(5) { MapProbe.log("overlap \(o.first) \(o.second) \(String(format: "%.1f x %.1f", o.width, o.height))") }
            // Annotations MapKit holds in the visible rect without a view on screen: hidden by MapKit (a collision with a higher
            // priority) or not laid out.
            var unseen: [String] = []
            for annotation in handle.mapView.annotations(in: handle.mapView.visibleMapRect) {
                guard let a = annotation as? MKAnnotation, !(a is MKUserLocation) else { continue }
                let view = handle.mapView.view(for: a)
                if view == nil || view?.superview == nil || view?.isHidden == true {
                    let p = handle.mapView.convert(a.coordinate, toPointTo: handle.mapView)
                    unseen.append("\((a.title ?? nil) ?? "?")@\(Int(p.x)),\(Int(p.y))\(view == nil ? " no-view" : (view?.isHidden == true ? " hidden" : " detached")) prio=\(view?.displayPriority.rawValue ?? -1)")
                }
            }
            MapProbe.log("in view without a shown view: \(unseen.count) \(unseen.prefix(12).joined(separator: "; "))")
            // For each hidden view: its frame, and every other annotation view (shown or not) whose frame touches it.
            let allViews: [(String, CGRect, Bool, Float)] = handle.mapView.annotations.compactMap { a in
                guard let v = handle.mapView.view(for: a), v.superview != nil else { return nil }
                return (((a.title ?? nil) ?? String(describing: type(of: a))), v.frame, v.isHidden, v.displayPriority.rawValue)
            }
            for (name, frame, hidden, prio) in allViews where hidden {
                let touching = allViews.filter { $0.0 != name && $0.1.intersects(frame.insetBy(dx: -1, dy: -1)) }
                    .map { "\($0.0) \(Int($0.1.minX)),\(Int($0.1.minY)) \(Int($0.1.width))x\(Int($0.1.height))\($0.2 ? " hidden" : "") p\(Int($0.3))" }
                MapProbe.log("hidden \(name) p\(Int(prio)) frame=\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height)) touches: \(touching.joined(separator: " | "))")
            }
        }

        if let seconds = config.panSeconds {
            try? await Task.sleep(for: .seconds(4))   // the same wait `PanBench` gives MapKit to draw its first tiles
            let result = await handle.runPanBench(seconds: seconds)
            print(result.line)
            fflush(stdout)
            // The frame intervals by whole milliseconds ("8:412" = 412 frames of 8 ms), to see what the p95 is made of.
            let buckets = Dictionary(grouping: result.intervalsMilliseconds, by: { Int($0.rounded()) }).mapValues(\.count)
            MapProbe.log("intervals " + buckets.keys.sorted().map { "\($0):\(buckets[$0]!)" }.joined(separator: " "))
            let s = handle.statistics
            MapProbe.log("stats annotation-applies=\(s.annotationApplies) last-apply-ms=\(String(format: "%.1f", s.lastApplyMilliseconds)) views-created=\(s.viewsCreated) view-requests=\(s.viewRequests) overlay-applies=\(s.overlayApplies) pin-renders=\(s.pinRenders) pin-cache-hits=\(s.pinCacheHits) pin-evictions=\(s.pinEvictions) pins-cached=\(s.pinsCached) avg-pin-render-ms=\(String(format: "%.2f", s.averagePinRenderMilliseconds)) longest-apply-ms=\(String(format: "%.1f", s.longestApplyMilliseconds)) places=\(s.places) handed=\(s.handedAnnotations) hand-overs=\(s.handOvers) cluster-levels=\(s.clusterLevels) levels-on-main=\(s.clusterLevelsOnMain) last-level-ms=\(String(format: "%.2f", s.lastClusterLevelMilliseconds)) longest-main-level-ms=\(String(format: "%.2f", s.longestMainClusterLevelMilliseconds)) levels-discarded=\(s.clusterLevelsDiscarded)")
        }
    }
}

#if os(macOS)
/// An `MKMapView` in an `NSViewRepresentable` and nothing else: the reference for what a hosted map costs on its own.
struct BareMapView: NSViewRepresentable {
    let region: MKCoordinateRegion
    let configuration: MKMapConfiguration?

    func makeNSView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        if let configuration { map.preferredConfiguration = configuration }
        map.region = region
        return map
    }

    func updateNSView(_ map: MKMapView, context: Context) {}
}
#else
struct BareMapView: UIViewRepresentable {
    let region: MKCoordinateRegion
    let configuration: MKMapConfiguration?

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        if let configuration { map.preferredConfiguration = configuration }
        map.region = region
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {}
}
#endif
#endif
