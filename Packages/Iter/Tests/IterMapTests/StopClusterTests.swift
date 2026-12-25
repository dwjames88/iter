import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// F1 and F2 of the map's follow-up: a cluster of trip stops names its stops and never counts them, and no drawn leg ends in empty
/// map: each end lies under a stop's or a cluster's picture, and a leg inside one cluster is not drawn.
@MainActor
@Suite struct StopClusterTests {
    static let tripID = UUID()

    func stop(_ n: Int, role: StopPin.Role = .stop, day: Int = 0, _ dx: Double, _ dy: Double = 0) -> StopPin {
        StopPin(tripID: Self.tripID, stopID: UUID(), coordinate: Camera.coordinate(dx, dy), name: "S\(n)", number: n, role: role, day: day)
    }

    func leg(_ id: String, _ a: StopPin, _ b: StopPin, day: Int = 0) -> LegValue {
        LegValue(id: id, day: day, path: [a.coordinate, b.coordinate], isEstimated: true, durationText: "20 min", fromStopID: a.stopID, toStopID: b.stopID)
    }

    /// A lodging and stops 1 and 2 close together, under one capsule, 3 on its own.
    struct Trip {
        var lodging: StopPin, one: StopPin, two: StopPin, three: StopPin
        var layer: TripLayer
    }

    func trip() -> Trip {
        let lodging = stop(0, role: .lodging, 0)
        // The three are one capsule and each is under it (DESIGN 3.3 point 7 as ruled on 24 December: an end moves to a cluster's coordinate only
        // from a stop that is under the capsule); stop 3 is on its own.
        let one = stop(1, 10, 4), two = stop(2, 22, -3), three = stop(3, 420)
        let legs = [leg("a", lodging, one), leg("b", one, two), leg("c", two, three)]
        let layer = TripLayer(tripID: Self.tripID, activeDay: 0, stops: [lodging, one, two, three], legs: legs, selectedLegID: "b")
        return Trip(lodging: lodging, one: one, two: two, three: three, layer: layer)
    }

    func engine(_ layer: TripLayer, selection: MapSelection? = nil) -> (ClusterEngine, [AnnotationSpec]) {
        let specs = Camera.specs(MapLayers(trip: layer), selection: selection)
        let e = ClusterEngine()
        e.setPlaces(specs, sizeFactor: 1)
        return (e, e.handOver(Camera.camera()))
    }

    static func key(_ content: PinContent) -> PinBitmapKey {
        PinBitmapKey(content: content, environment: PinEnvironment(scheme: .light, increasedContrast: false, sizeBucket: .standard, scale: 3))
    }

    // MARK: F1

    @Test func aClusterOfStopsNamesItsStopsAndNeverCountsThem() throws {
        let t = trip()
        let (_, handed) = engine(t.layer)
        let clusters = handed.filter(\.isCluster)
        let cluster = try #require(clusters.first)
        #expect(clusters.count == 1, "the lodging and stops 1 and 2 are one cluster, stop 3 is alone")
        guard case .stopCluster(let label, let otherDay) = cluster.content.kind else { Issue.record("a stop cluster is a `.stopCluster`, not a count"); return }
        #expect(label.text == "1\u{2013}2" && label.symbols == ["bed.double.fill"] && !otherDay)
        #expect(cluster.clusterMembers?.count == 3, "the three members are still its members")
        #expect(cluster.title == "Stops 1 to 2, with lodging. Double-tap to zoom.")
        #expect(cluster.priority == .required && cluster.isSelectable && cluster.selection == nil)
        // Stop 3 is a stop, drawn as itself.
        #expect(handed.contains { $0.id == "stop:\(t.three.stopID.uuidString)" })
    }

    @Test func anOtherDaysClusterIsTheSameCapsuleInItsDimStyle() throws {
        var t = trip()
        t.layer.activeDay = 1
        let (_, handed) = engine(t.layer)
        let cluster = try #require(handed.first { $0.isCluster })
        guard case .stopCluster(_, let otherDay) = cluster.content.kind else { Issue.record("expected a stop cluster"); return }
        #expect(otherDay)
    }

    @Test func aStopClustersPictureIsACapsule32HighWithoutACount() throws {
        let content = PinContent(kind: .stopCluster(StopClusterLabel(numbers: [3, 4, 5], hasLodging: false, hasStart: false), otherDay: false))
        let rendered = PinBitmapCache(limit: 50).pin(for: Self.key(content))
        #expect(abs(rendered.image.size.height - (Double(PinMetrics.stopClusterHeight) + 8)) < 1.5, "32 high and 4 of halo each side")
        #expect(rendered.image.size.width >= 32 && rendered.image.size.width <= ClusterFootprints.all(factor: 1)["stop"]!.width)
    }

    @Test func theFootprintHoldsTheWidestLabelTheCapsuleMakes() {
        // The widest label the rules make is three two-digit numbers ("10, 11, 12" is a range, "10, 12, 14" is not): it must fit the
        // family's footprint, or a cluster would be drawn over its neighbour.
        let label = StopClusterLabel(numbers: [10, 12, 14], hasLodging: false, hasStart: false)
        let content = PinContent(kind: .stopCluster(label, otherDay: false))
        let rendered = PinBitmapCache(limit: 10).pin(for: Self.key(content))
        let footprint = ClusterFootprints.all(factor: 1)["stop"]!
        #expect(Double(rendered.image.size.width) <= footprint.width, "\(rendered.image.size.width) against \(footprint.width)")
    }

    // MARK: F2

    @Test func aLegInsideOneClusterIsNotDrawnAndNeitherAreItsLabelAndMark() {
        let t = trip()
        let (e, handed) = engine(t.layer)
        let ids = Set(handed.map(\.id))
        // a and b join stops of the one cluster; c leaves it for stop 3.
        #expect(!ids.contains("leg-label:b") && !ids.contains("leg-direction:b"), "b is inside the cluster")
        #expect(!ids.contains("leg-direction:a"), "a is inside the cluster")
        #expect(ids.contains("leg-direction:c"), "c reaches the stop outside it")
        #expect(e.stopClusters[t.one.stopID]?.id == e.stopClusters[t.two.stopID]?.id)
        #expect(e.stopClusters[t.three.stopID] == nil, "a stop on its own is in no cluster")
    }

    @Test func aLegFromAClusterEndsAtTheClustersPictureNotAtItsOwnStop() {
        let t = trip()
        let (e, _) = engine(t.layer)
        let c = t.layer.legs[2]   // from stop 2, in the cluster, to stop 3, on its own
        let path = RouteOverlayProvider.path(of: c, in: t.layer, clusters: e.stopClusters)
        let anchor = e.stopClusters[t.two.stopID]!.coordinate
        #expect(path == [anchor, t.three.coordinate], "the start of the leg is the cluster's anchor, in place of its own stop's point")
        // A routed path keeps every point but the end that is at the stop.
        var routed = c
        routed.path = [t.two.coordinate, Camera.coordinate(150, 40), Camera.coordinate(300, 10), t.three.coordinate]
        #expect(RouteOverlayProvider.path(of: routed, in: t.layer, clusters: e.stopClusters) == [anchor] + routed.path.dropFirst())
        #expect(RouteOverlayProvider.path(of: t.layer.legs[1], in: t.layer, clusters: e.stopClusters).isEmpty)
        #expect(RouteOverlayProvider.path(of: c, in: t.layer, clusters: [:]) == c.path)
    }

    @Test func theEndsOfALegAreFoundByIdOrByTheNearestStop() {
        let t = trip()
        let named = t.layer.legs[0]
        #expect(t.layer.endStops(of: named)?.from.stopID == t.lodging.stopID && t.layer.endStops(of: named)?.to.stopID == t.one.stopID)
        var unnamed = named
        unnamed.fromStopID = nil; unnamed.toStopID = nil
        unnamed.path = [Camera.coordinate(0.0005, 0), Camera.coordinate(10.0005, 4)]   // a routed path ends near its stop, not on it
        #expect(t.layer.endStops(of: unnamed)?.from.stopID == t.lodging.stopID)
        unnamed.path = [Coordinate(latitude: 10, longitude: 10), t.one.coordinate]
        #expect(t.layer.endStops(of: unnamed) == nil, "an end that is nowhere near a stop has none")
    }

    // MARK: F2 on a map: no end in empty map

    /// How far from a picture the end of a drawn leg may lie (DESIGN 3.3 point 7, as ruled on 24 December): a leg keeps its real end, and a stop
    /// is in a cluster only where its own pin would touch the cluster's capsule, so the end is at most a pin's radius (18) and the 2 pt the
    /// pictures may lie on each other by from a picture. Under it, when the stop is under the capsule; the exact rules are in
    /// `LegEndsMontanaTests`.
    static let pinReach = 20.0

    /// The sample trip's route and the app's, at cameras from the whole trip to a few stops, on a phone and in a Mac window: every end of
    /// every route line that is in view lies under the picture of a stop or of a cluster of stops. Before this, a stop absorbed into a
    /// cluster left its leg ending in empty map up to 46 pt from the picture. The app's legs are straight, so every point of them is a
    /// stop's or a cluster's and every point, not only the ends, must lie under a picture (a road's own corners do not).
    @Test func noDrawnLegEndsInEmptyMap() throws {
        var sawClusterOfStops = false, sawAHiddenLeg = false
        for (trip, straight) in [(Fixtures.sampleTrip(), false), (Fixtures.appTrip(), true)] {
            for size in [CGSize(width: 466, height: 678), CGSize(width: 1280, height: 820)] {
                let session = MapSession()
                let c = MapController(session: session, showsUserLocation: false)
                c.mapView.frame = CGRect(origin: .zero, size: size)
                defer { c.tearDown() }
                for e in IterMapStandard.extensions() { c.install(e) }
                session.layers.trip = trip
                let allLegs = trip.legs.count
                for span in [3.0, 1.5, 0.8, 0.5, 0.35, 0.25, 0.1] {
                    let centre = Coordinate(latitude: 38.48, longitude: -109.6)
                    c.mapView.setRegion(MapKitBridge.region(GeoRegion(center: centre, latitudeDelta: span, longitudeDelta: span)), animated: false)
                    c.sync()
                    c.cameraMoved()
                    let frames = c.stopFrames()
                    let clusters = c.drawnFrames().filter { $0.id.hasSuffix(":stop") || $0.id.hasSuffix(":stopOtherDay") }
                    sawClusterOfStops = sawClusterOfStops || !clusters.isEmpty
                    // Each leg is a casing and a line, or a line: count the legs by lines of the active day's width.
                    sawAHiddenLeg = sawAHiddenLeg || c.routeLineCount < 2 * allLegs - 2
                    let view = c.mapView.bounds
                    for end in (straight ? c.routeVertices() : c.routeEnds()) where view.insetBy(dx: 1, dy: 1).contains(end.point) {
                        #expect(frames.contains { $0.insetBy(dx: -Self.pinReach, dy: -Self.pinReach).contains(end.point) },
                                "\(Int(size.width)) pt wide, span \(span): a route line has a point at \(end.point) more than a pin's radius from every stop or cluster picture; frames \(frames)")
                    }
                }
            }
        }
        #expect(sawClusterOfStops, "the cameras never clustered the stops: the test proves nothing")
        #expect(sawAHiddenLeg, "no camera hid a leg inside a cluster")
    }

    /// The evidence of 21 December (`build/camera/after/mac-trip.png`, 1280 x 820, the inspector open): the app's trip at the camera the
    /// trip fit gives it, on the Mac and on the phone. Stops 4, 5 and 6 (Dead Horse Point, the lodging in Moab, Mesa Arch) are the capsule
    /// "4–6". The leg from Mesa Arch to Delicate Arch was drawn from the capsule to Mesa Arch's own coordinate, 28 pt left and 22 below
    /// the capsule's middle, and on to Delicate Arch: a corner in empty map, seen as a short dotted stub that stops beside the capsule.
    @Test func noDrawnLegHasAPointInEmptyMapAtTheCamerasTheTripFitMakes() {
        let hosting = CameraFramingHostTests()
        for (name, size, insets, safe) in [("phone", hosting.phone, hosting.phoneInsets(), CameraFramingHostTests.phoneSafeArea),
                                           ("Mac", hosting.mac, hosting.macInsets(inspector: 440), MapEdgeInsets.zero)] {
            let h = CameraFramingHostTests.Host(size: size, insets: insets, systemSafeArea: safe)
            defer { h.close() }
            h.session.layers.trip = Fixtures.appTrip()
            h.session.tripOpened()
            h.run()
            let frames = h.controller.stopFrames()
            let clusters = h.controller.drawnFrames().filter { $0.id.hasPrefix("cluster:") }
            print("overlay dump \(name): stop frames \(frames.map { "\($0.midX.rounded()),\($0.midY.rounded())" }) clusters \(clusters.map(\.id)); route points \(h.controller.routeVertices().map { "\($0.line):\(Int($0.point.x)),\(Int($0.point.y))" })")
            #expect(!clusters.isEmpty, "\(name): the trip fit's camera clusters stops, or this proves nothing")
            let view = h.controller.mapView.bounds
            for v in h.controller.routeVertices() where view.insetBy(dx: 1, dy: 1).contains(v.point) {
                #expect(frames.contains { $0.insetBy(dx: -Self.pinReach, dy: -Self.pinReach).contains(v.point) },
                        "\(name): a route line has a point at \(v.point) more than a pin's radius from every stop or cluster picture; frames \(frames)")
            }
        }
    }
}
