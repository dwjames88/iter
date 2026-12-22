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

/// A change of the map view's size (a window resized, an iPad rotated, Split View, Stage Manager) on a real `MKMapView` in a window:
/// what the host reports to the session when nothing but the size changed, and that a real gesture still counts after it
/// (DESIGN.md 3.6 "A framing holds" and "Before the map is ready", R10-6; REVIEW-5 R5-M2).
@MainActor
@Suite(.serialized) struct CameraResizeHostTests {
    typealias Host = CameraFramingHostTests.Host
    let base = CameraFramingHostTests()

    /// The view changes size, as a window resize, a rotation or Split View does: the window's content, then the host's own notice.
    static func resize(_ h: Host, to new: CGSize) {
        #if canImport(UIKit)
        h.controller.mapView.frame = CGRect(origin: .zero, size: new)
        #else
        h.window.setContentSize(new)
        #endif
        h.controller.sizeChanged()
    }

    /// Waits for `done`, or for `iterations` turns of 25 ms, letting the session's own timer run as well as MapKit's callbacks. The
    /// session applies a framing again from a `Task` on the main actor after its settle, which a synchronous spin of the run loop inside
    /// a main-actor test can never run (the main queue is busy with the test itself); an `await` frees it. It counts turns and not
    /// seconds: other suites' map tests block the main thread for seconds while this one is suspended, and a clock would end the wait
    /// the moment the thread came back.
    func wait(_ h: Host, until done: () -> Bool = { false }, turns iterations: Int = 40) async {
        for _ in 0..<iterations {
            if done() { return }
            try? await Task.sleep(for: .milliseconds(25))
            h.spin(0.01)
        }
    }

    /// Waits for the framing to be applied again after a change of size, and for anything more it might send.
    func waitForTheFramingToBeAppliedAgain(_ h: Host, after commands: Int) async {
        await wait(h, until: { h.controller.sync(); return h.controller.statistics.commandsRun > commands }, turns: 120)
        await wait(h, turns: 16)
        h.run()
    }

    /// The coordinate `points` to the right of the middle of the view now: where a drag of that length would put the middle.
    func dragTarget(_ h: Host, by points: Double = 40) -> CLLocationCoordinate2D {
        let map = h.controller.mapView
        return map.convert(CGPoint(x: map.bounds.midX + points, y: map.bounds.midY), toCoordinateFrom: map)
    }

    /// The user drags the map 40 pt: a change no command made, and a change of size cannot have made.
    func userDrags(_ h: Host) {
        h.controller.mapView.setCenter(dragTarget(h), animated: false)
        h.settle()
    }

    /// The sizes a framed map is taken through: a Mac window dragged wider and narrower, a phone turned, an iPad turned.
    var cases: [(name: String, size: CGSize, systemSafeArea: MapEdgeInsets, insets: MapInsets, new: CGSize)] {
        [("Mac, wider", base.mac, .zero, base.macInsets(inspector: 440), CGSize(width: 1600, height: 900)),
         ("Mac, narrower", base.mac, .zero, base.macInsets(inspector: 440), CGSize(width: 1100, height: 700)),
         ("phone, turned", base.phone, CameraFramingHostTests.phoneSafeArea, base.phoneInsets(), CGSize(width: 874, height: 402))]
    }

    /// The diagnosis of R5-M2 and the fact the rule rests on: when only the size changes, MapKit reports a settle of its own (no command
    /// made it), keeps the coordinate at the middle of the view and the zoom, and the host does not report the settle as the user's.
    @Test func whatTheHostReportsWhenOnlyTheSizeChanges() {
        for c in cases {
            let h = Host(size: c.size, insets: c.insets, systemSafeArea: c.systemSafeArea)
            defer { h.close() }
            h.session.layers.trip = base.appTrip()
            h.session.tripOpened()
            h.run()
            h.session.framingSettleInterval = .seconds(60)   // the session does not apply the framing again: only MapKit's own camera is seen
            let map = h.controller.mapView
            func fix(_ name: String, _ at: (CGRect) -> CGPoint) -> (String, CLLocationCoordinate2D) { (name, map.convert(at(map.bounds), toCoordinateFrom: map)) }
            func marks() -> [(String, CLLocationCoordinate2D)] {
                [fix("top-left") { CGPoint(x: $0.minX, y: $0.minY) }, fix("middle") { CGPoint(x: $0.midX, y: $0.midY) },
                 fix("bottom-right") { CGPoint(x: $0.maxX, y: $0.maxY) }]
            }
            let before = h.controller.statistics, marksBefore = marks()
            let pre = h.controller.settledCamera(), recorded = h.controller.lastSettledCamera
            let scale = h.metersPerPoint, area = h.controller.visibleArea()
            Self.resize(h, to: c.new)
            h.spin(0.6)
            let after = h.controller.statistics
            print("camera-resize: \(c.name): settles \(before.cameraSettles) -> \(after.cameraSettles), last byUser \(after.lastSettleWasByUser), serial \(String(describing: h.session.lastCameraChange?.commandSerial)); commands \(before.commandsRun) -> \(after.commandsRun); metres per point \(scale) -> \(h.metersPerPoint); visible area \(area) -> \(h.controller.visibleArea()); view \(c.size) -> \(map.bounds.size)")
            #expect(after.cameraSettles > before.cameraSettles, "\(c.name): MapKit reports a settle when only the size changed")
            #expect(!after.lastSettleWasByUser, "\(c.name): and it is not the user's")
            let post = h.controller.settledCamera(), recordedAfter = h.controller.lastSettledCamera
            #expect(pre.flatMap { a in post.map { a.isUnchanged(in: $0) } } == true, "\(c.name): and the zoom")
            print("camera-resize:   settled camera before \(String(describing: pre)); recorded \(String(describing: recorded)); after \(String(describing: post)); recorded after \(String(describing: recordedAfter)); unchanged: \(String(describing: pre.flatMap { a in post.map { a.isUnchanged(in: $0) } }))")
            let middleBefore = marksBefore[1].1, middleAfter = marks()[1].1
            #expect(abs(middleAfter.latitude - middleBefore.latitude) < 1e-6 && abs(middleAfter.longitude - middleBefore.longitude) < 1e-6,
                    "\(c.name): MapKit keeps the coordinate at the middle of the view")
            for ((name, a), (_, b)) in zip(marksBefore, marks()) {
                print("camera-resize:   \(name) of the view: \(a.latitude), \(a.longitude) -> \(b.latitude), \(b.longitude)")
            }
        }
    }

    // MARK: R5-M2

    /// A framed map whose view changes size: the shells' own settle (the session waits 150 ms for the area to hold still) is longer
    /// than MapKit takes to report the size's own settle, which is what ended the framing.
    func framedTrip(_ c: (name: String, size: CGSize, systemSafeArea: MapEdgeInsets, insets: MapInsets, new: CGSize)) -> Host {
        let h = Host(size: c.size, insets: c.insets, systemSafeArea: c.systemSafeArea)
        h.session.layers.trip = base.appTrip()
        h.session.tripOpened()
        h.run()
        h.session.framingSettleInterval = .milliseconds(150)
        base.expectFramed(h, h.pictures(h.isStop), "\(c.name): the trip, before the resize", fit: h.fitInForce)
        return h
    }

    @Test func aResizeIsNotTheUsersMoveAndTheTripIsFramedAgainInTheNewSize() async {
        for c in cases {
            let h = framedTrip(c)
            defer { h.close() }
            let commands = h.controller.statistics.commandsRun
            Self.resize(h, to: c.new)
            await waitForTheFramingToBeAppliedAgain(h, after: commands)
            let s = h.controller.statistics
            print("camera-resize: \(c.name): settles \(s.cameraSettles), last byUser \(s.lastSettleWasByUser), commands \(commands) -> \(s.commandsRun)")
            #expect(!s.lastSettleWasByUser, "\(c.name): nothing but the size changed, and the map reported the user's move")
            #expect(s.commandsRun == commands + 1, "\(c.name): the framing is applied again, once, to the new size")
            // `fit:` lets the slack stand where the next zoom bucket would not fit: a turned phone's framing area is 75 pt high, and the
            // whole trip is one capsule that the next bucket up would not fit (seen on iOS 26.5: 35 pt of slack).
            base.expectFramed(h, h.pictures(h.isStop), "\(c.name): the trip, after the resize", fit: h.fitInForce)
        }
    }

    @Test func goKeepsFollowingThroughAResizeAndFramesYouAndTheNextStopAgain() async {
        for c in cases {
            let h = Host(size: c.size, insets: c.insets, systemSafeArea: c.systemSafeArea)
            defer { h.close() }
            let you = Coordinate(latitude: 38.5733, longitude: -109.5498), next = Coordinate(latitude: 38.4708, longitude: -109.7405)
            h.session.layers.trip = base.appTrip()
            h.session.layers.go = GoLayer(you: you, nextStop: next)
            h.session.goStarted()
            _ = h.session.goPositionChanged(you: you, nextStop: next, now: Date(timeIntervalSinceReferenceDate: 1000))
            h.run()
            h.session.framingSettleInterval = .milliseconds(150)
            #expect(h.session.isFollowingGo, "\(c.name): setup: Go follows")
            let commands = h.controller.statistics.commandsRun
            Self.resize(h, to: c.new)
            await waitForTheFramingToBeAppliedAgain(h, after: commands)
            #expect(h.session.isFollowingGo, "\(c.name): a resize is not a gesture: Go keeps following")
            #expect(h.controller.statistics.commandsRun == commands + 1, "\(c.name): and you and the next stop are framed again in the new size")
            let view = CGRect(origin: .zero, size: h.controller.mapView.bounds.size)
            let p = h.controller.mapView.convert(MapKitBridge.coordinate(next), toPointTo: h.controller.mapView)
            let q = h.controller.mapView.convert(MapKitBridge.coordinate(you), toPointTo: h.controller.mapView)
            #expect(h.room.insetBy(dx: -0.75, dy: -0.75).contains(p) && h.room.insetBy(dx: -0.75, dy: -0.75).contains(q) && view.contains(p),
                    "\(c.name): the next stop \(p) and you \(q) are inside the framing area \(h.room)")
        }
    }

    /// The other half of the rule: after a resize has settled, a real gesture is the user's again, ends the framing and stops Go.
    @Test func aGestureAfterAResizeStillEndsTheFramingAndGoFollowing() async {
        for c in cases {
            let h = framedTrip(c)
            defer { h.close() }
            h.session.goStarted()
            let commandsBefore = h.controller.statistics.commandsRun
            Self.resize(h, to: c.new)
            await waitForTheFramingToBeAppliedAgain(h, after: commandsBefore)
            #expect(h.session.isFollowingGo, "\(c.name): setup: still following after the resize")
            userDrags(h)
            #expect(h.controller.statistics.lastSettleWasByUser, "\(c.name): the drag is the user's")
            #expect(!h.session.isFollowingGo)
            let commands = h.controller.statistics.commandsRun
            Self.resize(h, to: c.size)
            await wait(h, turns: 40)
            h.run()
            #expect(h.controller.statistics.commandsRun == commands, "\(c.name): the camera is where the user put it: a later resize does not frame again")
        }
    }

    /// A gesture that lands while the size is changing (the same run-loop turn, before MapKit has settled) is still the user's.
    @Test func aGestureDuringAResizeIsStillTheUsers() async {
        for c in cases {
            let h = framedTrip(c)
            defer { h.close() }
            h.session.goStarted()
            let map = h.controller.mapView, target = dragTarget(h)
            Self.resize(h, to: c.new)
            map.setCenter(target, animated: false)
            await wait(h, turns: 40)
            h.run()
            let s = h.controller.statistics
            print("camera-resize: \(c.name): gesture during the resize: settles \(s.cameraSettles), last byUser \(s.lastSettleWasByUser), following \(h.session.isFollowingGo)")
            #expect(s.lastSettleWasByUser, "\(c.name): the user moved the map while its size changed")
            #expect(!h.session.isFollowingGo, "\(c.name): and Go stops following")
        }
    }
}

extension CameraFramingHostTests.Host {
    /// The fit the session last sent, for `expectFramed`'s next-bucket test.
    var fitInForce: CameraFit? {
        if case .fit(let fit)? = session.command?.action { return fit }
        return nil
    }
}
