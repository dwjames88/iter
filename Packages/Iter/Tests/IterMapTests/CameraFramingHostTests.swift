import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// F3 and F6 on a real `MKMapView`: a fit sent before the first layout lands correctly after it, and a fit frames the pictures, not
/// only their coordinates, inside the framing area.
@MainActor
@Suite(.serialized) struct CameraFramingHostTests {
    let size = CGSize(width: 402, height: 874)
    /// A phone with the sheet at its small detent: the status bar over the top, the home indicator under, the control column on the
    /// right (3.7).
    var insets: MapInsets {
        MapInsetsPolicy.phone(.init(lowestRestingDetent: 84, sheetInset: 10, currentTop: 300), systemSafeArea: MapEdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0))
    }

    /// The framing area in the view's points.
    var framingRect: CGRect {
        let f = insets.framing
        return CGRect(x: f.leading, y: f.top, width: size.width - f.leading - f.trailing, height: size.height - f.top - f.bottom)
    }

    func controller() -> (MapSession, MapController) {
        let session = MapSession()
        let c = MapController(session: session, showsUserLocation: false)
        for e in IterMapStandard.extensions() { c.install(e) }
        return (session, c)
    }

    /// The map settled where it is: what the delegate tells the session when the camera stops.
    func settle(_ c: MapController) {
        c.cameraMoved()
        c.mapView(c.mapView, regionDidChangeAnimated: false)
    }

    @Test func aTripFitSentBeforeTheFirstLayoutFramesEveryStopsPictureAfterIt() {
        PlatformAccessibility.reduceMotionOverride = true
        defer { PlatformAccessibility.reduceMotionOverride = nil }
        let (session, c) = controller()
        defer { c.tearDown() }
        session.layers.trip = Fixtures.sampleTrip()
        session.tripOpened()                           // before the map has a size or its insets
        c.sync()
        #expect(c.statistics.commandsRun == 0)
        c.mapView.frame = CGRect(origin: .zero, size: size)
        c.sizeChanged()
        c.sync()
        #expect(c.statistics.commandsRun == 0, "a size is not enough")
        session.setInsets(insets)
        c.sync()
        #expect(c.statistics.commandsRun == 1)
        settle(c)
        c.sync()

        let room = framingRect.insetBy(dx: MapPicture.spare, dy: MapPicture.spare)
        // The pictures: every drawn stop and cluster of stops is inside the framing area with 8 pt to spare.
        let frames = c.stopFrames()
        #expect(!frames.isEmpty)
        for frame in frames { #expect(room.contains(frame), "a stop's picture \(frame) is not inside the framing area \(room)") }
        // And every stop of the trip is on the map with room for the picture of the widest cluster it can be in.
        for stop in session.layers.trip!.stops {
            let p = c.mapView.convert(MapKitBridge.coordinate(stop.coordinate), toPointTo: c.mapView)
            #expect(room.insetBy(dx: MapPicture.stop.leading, dy: MapPicture.stop.top).insetBy(dx: -1, dy: -1).contains(p),
                    "stop \(stop.number) at \(p) is nearer the edge of \(room) than its picture needs")
        }
    }

    @Test func aSecondCommandSentMeanwhileReplacesTheFirstAndRunsOnce() {
        PlatformAccessibility.reduceMotionOverride = true
        defer { PlatformAccessibility.reduceMotionOverride = nil }
        let (session, c) = controller()
        defer { c.tearDown() }
        session.zoomIn()
        session.zoomOut()
        session.setInsets(insets)
        c.mapView.frame = CGRect(origin: .zero, size: size)
        c.sizeChanged()
        c.sync()
        #expect(c.statistics.commandsRun == 1, "the zoom in was replaced by the zoom out, not run as well")
    }

    @Test func resultsAtTheEdgeAreFramedBecauseTheirPicturesAreCutNotOnlyTheirCoordinates() {
        PlatformAccessibility.reduceMotionOverride = true
        defer { PlatformAccessibility.reduceMotionOverride = nil }
        let (session, c) = controller()
        defer { c.tearDown() }
        c.mapView.frame = CGRect(origin: .zero, size: size)
        session.setInsets(insets)
        c.sizeChanged()
        c.mapView.setRegion(MKCoordinateRegion(center: MapKitBridge.coordinate(Fixtures.moab), span: MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.15)), animated: false)
        settle(c)
        // Two results near each other, 30 pt inside the left edge of the framing area (a chip reaches 36 to the left): both coordinates
        // are on screen and in the framing area, and their cluster is cut by the edge.
        let left = framingRect.minX + 30
        let coordinates = [CGPoint(x: left, y: 300), CGPoint(x: left + 20, y: 310)].map {
            MapKitBridge.coordinate(c.mapView.convert($0, toCoordinateFrom: c.mapView))
        }
        session.layers.results = coordinates.enumerated().map { i, coordinate in Fixtures.result(UUID(), rank: i + 1, at: coordinate) }
        c.sync()
        let cut = c.drawnFrames()
        #expect(cut.contains { $0.frame.minX < framingRect.minX }, "setup: a picture crosses the framing area's edge: \(cut)")
        let commands = c.statistics.commandsRun
        session.searchSubmitted()
        c.sync()
        #expect(c.statistics.commandsRun == commands + 1, "a coordinate on screen is not a pin on screen: the camera moves")
        settle(c)
        c.sync()
        let room = framingRect.insetBy(dx: MapPicture.spare, dy: MapPicture.spare)
        let after = c.drawnFrames()
        #expect(!after.isEmpty)
        for frame in after { #expect(room.contains(frame.frame), "\(frame.id) at \(frame.frame) is not inside \(room)") }
        // Asked again, with the pictures inside, it does not move.
        session.searchSubmitted()
        c.sync()
        #expect(c.statistics.commandsRun == commands + 1)
    }
}
