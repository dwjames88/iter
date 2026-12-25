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

/// The map is made after the first frame (25 December, the operator's word on the iPhone app was "slow": `MapController.init`, which makes the
/// `MKMapView`, took 0.65 to 0.99 s of the main thread before the first frame). A window puts a `MapHostView` in the map's place: a quiet ground
/// that is the first frame's map; the controller makes the `MKMapView` right after that frame, puts it in the host, and applies what was asked of it
/// meanwhile: the session holds it (`MapSession` keeps what the map cannot run yet), and the controller applies what the session holds, once.
@MainActor
@Suite(.serialized) struct MapDeferredLaunchTests {
    /// What the first frame's commit is, in a test: the controller asks for a block to run after it, the test keeps the block and runs it when it says so.
    @MainActor final class HeldFrame {
        var blocks: [@MainActor () -> Void] = []
        var asked = 0
        func commit() {
            let now = blocks
            blocks = []
            for block in now { block() }
        }
    }

    /// Installs a held frame for the test's length, and puts the real one back.
    func withHeldFrame(_ body: (HeldFrame) throws -> Void) rethrows {
        let held = HeldFrame()
        let before = MapController.afterFirstFrame
        MapController.afterFirstFrame = { block in held.asked += 1; held.blocks.append(block) }
        defer { MapController.afterFirstFrame = before }
        try body(held)
    }

    func deferred(_ session: MapSession = MapSession()) -> MapController {
        MapController(session: session, showsUserLocation: false, loadsMapView: false)
    }

    func host(_ size: CGSize = CGSize(width: 402, height: 874)) -> MapHostView {
        let host = MapHostView(frame: .zero)
        host.frame = CGRect(origin: .zero, size: size)
        return host
    }

    func stopIDs(_ controller: MapController) -> [String] {
        controller.mapView.annotations.compactMap { ($0 as? IterAnnotation)?.annotationID }.sorted()
    }

    // MARK: A controller without a map

    @Test func aControllerCanBeMadeWithoutAMapView() {
        let c = deferred()
        #expect(!c.hasMapView)
        #expect(c.statistics.annotationApplies == 0 && c.statistics.commandsRun == 0)
        #expect(MapDebugRegistry.current !== c, "only a controller a session shares is the rig's")
    }

    @Test func aSessionsSharedControllerIsMadeWithoutAMapViewToo() {
        let session = MapSession()
        let c = MapController.shared(for: session)
        #expect(!c.hasMapView, "the shell asks for the controller while the window is being built, long before its first frame")
        #expect(MapController.shared(for: session) === c)
        _ = c.mapView
        #expect(c.hasMapView, "asking for the map view itself makes it: tests and the rig's handle ask that way")
    }

    @Test func nothingThatAsksForTheMapMakesIt() async {
        let session = MapSession()
        let c = deferred(session)
        let (trip, pins) = Fixtures.trip(stops: [(nil, 1, 0), (nil, 2, 0), (nil, 3, 0)])
        session.setInsets(MapInsets(mark: MapEdgeInsets(top: 0, leading: 0, bottom: 120, trailing: 0), framing: MapEdgeInsets(top: 0, leading: 0, bottom: 320, trailing: 0)))
        session.layers = MapLayers(trip: trip)
        session.select(pins[1].selection, from: .panel)
        session.firstLaunch(storedRegion: GeoRegion(center: Fixtures.moab, latitudeDelta: 2, longitudeDelta: 2), userLocation: nil)
        c.sync()
        c.scheduleSync()
        c.install(NothingExtension())
        for _ in 0..<5 { await Task.yield() }
        #expect(!c.hasMapView, "sync, a scheduled sync, an extension, layers, a selection, insets and a camera command: none of them makes the map")
        #expect(c.statistics.annotationApplies == 0 && c.statistics.commandsRun == 0 && c.statistics.overlayApplies == 0)
        #expect(session.releasedCommands.isEmpty, "the session holds the camera command: it has no map size")
    }

    final class NothingExtension: MapExtension {
        let identifier = "nothing"
        func install(in controller: MapController) {}
    }

    // MARK: What was asked for meanwhile is applied once, in order

    @Test func whatWasAskedForBeforeTheMapExistedIsAppliedOnceAndInOrder() async {
        let session = MapSession()
        let c = deferred(session)
        let (trip, pins) = Fixtures.trip(stops: [(nil, 1, 0), (nil, 2, 0), (nil, 3, 0)])
        let mark = MapEdgeInsets(top: 0, leading: 0, bottom: 120, trailing: 0)
        session.setInsets(MapInsets(mark: mark, framing: MapEdgeInsets(top: 0, leading: 0, bottom: 320, trailing: 0)))
        session.layers = MapLayers(trip: trip)
        session.select(pins[1].selection, from: .panel)
        // Two camera commands of different reasons, in this order: a region, then a zoom. Run in the other order the zoom would have no camera to zoom.
        session.firstLaunch(storedRegion: GeoRegion(center: Fixtures.moab, latitudeDelta: 2, longitudeDelta: 2), userLocation: nil)
        session.zoomIn()
        c.sync()
        let host = host()
        withHeldFrame { held in
            c.attach(host)
            #expect(!c.hasMapView && host.subviews.isEmpty, "the first frame is the host's ground and nothing else")
            #expect(held.asked == 1)
            held.commit()
        }
        #expect(c.hasMapView)
        #expect(host.subviews.count == 1 && host.subviews.first === c.mapView)
        #expect(c.mapView.frame == host.bounds, "the map fills its host")
        // Applied: the annotations (each once), the selection, the mark insets, both camera commands in their order.
        // (Three stops a kilometre apart are a pin and a capsule at this zoom: the places are what is counted, and what MapKit holds has no duplicate.)
        let ids = stopIDs(c)
        #expect(c.clustering.places.count == 3 && !ids.isEmpty && ids.count == Set(ids).count, "the stops are drawn, each once: \(ids)")
        #expect(c.mapView.selectedAnnotations.compactMap { ($0 as? IterAnnotation)?.annotationID } == ["stop:\(pins[1].stopID.uuidString)"])
        #if canImport(UIKit)
        #expect(c.mapView.directionalLayoutMargins.bottom == 120)
        #else
        #expect(c.mapView.additionalSafeAreaInsets.bottom == 120)
        #endif
        // The session released what it held, oldest first (what a later whole-camera command would undo is dropped, so the region went): every one ran, once, and the last
        // serial is the last one run. Run out of order the later serials would have gone first and the earlier ones been skipped (`executedSerial`).
        let released = session.releasedCommands
        #expect(released.count >= 2 && released.map(\.serial) == released.map(\.serial).sorted(), "held commands: \(released.map(\.serial))")
        #expect(c.statistics.commandsRun == released.count && c.executedSerial == released.last?.serial, "each of the \(released.count) ran once: \(c.statistics.commandsRun), last serial \(c.executedSerial)")
        let applies = c.statistics.annotationApplies, commands = c.statistics.commandsRun, overlays = c.statistics.overlayApplies
        for _ in 0..<3 { c.sync(); c.scheduleSync(); await Task.yield() }
        #expect(c.statistics.annotationApplies == applies && c.statistics.commandsRun == commands && c.statistics.overlayApplies == overlays,
                "nothing is applied a second time")
    }

    @Test func aRequestMadeWhileTheFirstFrameIsWaitedForIsHeldNotLost() async {
        let session = MapSession()
        let c = deferred(session)
        let host = host()
        session.setInsets(MapInsets(mark: .zero, framing: .zero))
        withHeldFrame { held in
            c.attach(host)
            // After the host is attached and before the frame is committed: the shell is still building, models arrive.
            let (trip, _) = Fixtures.trip(stops: [(nil, 1, 0), (nil, 2, 0)])
            session.layers = MapLayers(trip: trip)
            session.zoomOut()
            c.sync()
            #expect(!c.hasMapView)
            held.commit()
        }
        #expect(c.hasMapView && c.clustering.places.count == 2)
        #expect(c.statistics.annotationApplies >= 1)
        #expect(!stopIDs(c).isEmpty, "what arrived while the frame was waited for is drawn")
    }

    // MARK: The host and the frame

    @Test func theMapIsMadeOnceHoweverManyTimesItIsAskedFor() {
        let c = deferred()
        withHeldFrame { held in
            c.attach(host()); c.attach(host()); c.attach(host())
            #expect(held.asked == 1, "one wait for the frame, however many hosts SwiftUI made meanwhile")
            held.commit()
        }
        #expect(c.hasMapView)
        let map = c.mapView
        withHeldFrame { held in
            c.attach(host())
            held.commit()
        }
        #expect(c.mapView === map, "a window has one map for its whole life")
    }

    @Test func aHostMadeAfterTheMapExistsGetsTheSameMapAtOnce() {
        let c = deferred()
        let first = host()
        withHeldFrame { held in c.attach(first); held.commit() }
        let map = c.mapView
        #expect(first.subviews.first === map)
        let second = host(CGSize(width: 500, height: 600))
        withHeldFrame { held in
            c.attach(second)
            #expect(held.asked == 0, "the map exists: no frame to wait for")
        }
        #expect(second.subviews.first === map && first.subviews.isEmpty, "SwiftUI rebuilt its view; the one map moved to the new one")
        #expect(map.frame == second.bounds)
    }

    @Test func theHostsGroundIsQuietInBothAppearances() {
        // The ground is what the first frame shows where the map will be: neither white nor black, and the cream MapKit itself shows before its
        // tiles in the light (measured in the rig's recording of a launch: 249, 245, 237), a dark grey in the dark.
        let light = MapGround.components(dark: false), dark = MapGround.components(dark: true)
        #expect(light.red == 249.0 / 255 && light.green == 245.0 / 255 && light.blue == 237.0 / 255)
        for c in [light, dark] {
            #expect(c.red > 0.05 && c.green > 0.05 && c.blue > 0.05, "never black")
            #expect(!(c.red > 0.99 && c.green > 0.99 && c.blue > 0.99), "never white")
        }
        #expect(dark.red < 0.3 && dark.green < 0.3 && dark.blue < 0.3, "dark enough not to flash in a dark room")
        let host = MapHostView(frame: .zero)
        #expect(host.groundIsDrawn, "the host draws its own ground")
    }

    // MARK: The real frame

    /// The scheduler the app uses: a block asked for after the first frame runs in a later run-loop turn than the one that asked, and once. No clock:
    /// the test waits for the block itself and the time limit bounds it.
    @Test(.timeLimit(.minutes(1))) func theRealFrameSchedulerRunsItsBlockOnceAfterTheTurnThatAskedForIt() async {
        final class Box { var ran = 0 }
        let box = Box()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            MapController.afterFirstFrame { box.ran += 1; continuation.resume() }
            #expect(box.ran == 0, "not in the turn that asked")
        }
        #expect(box.ran == 1)
        for _ in 0..<10 { await Task.yield() }
        #expect(box.ran == 1, "and only once")
    }
}
