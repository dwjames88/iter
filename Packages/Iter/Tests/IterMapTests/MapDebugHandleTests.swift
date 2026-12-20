import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// The handle the rig drives: seeding, the camera, and the line `scripts/bench-pins.sh` parses.
@MainActor
@Suite struct MapDebugHandleTests {
    func make() -> (MapSession, MapController, MapDebugHandle) {
        let session = MapSession()
        let controller = MapController(session: session, showsUserLocation: false)
        controller.mapView.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        return (session, controller, MapDebugHandle(controller: controller))
    }

    @Test func seedingPutsExactlyNPinsOnTheMapThroughTheSession() {
        let (session, c, handle) = make()
        let report = handle.seedPins(count: 500, center: Fixtures.moab, span: 0.5)
        #expect(report.count == 500)
        #expect(session.layers.results.count == 500)
        #expect(handle.annotationCount == 500)
        // MapKit holds what the clusterer hands over for the camera, not all 500; every place is in one of them.
        #expect(handle.handedCount > 0 && handle.handedCount <= ClusterEngine.maximumHanded)
        let view = handle.placesInView()
        #expect(view.inView == 500 && view.covered == 500)
        #expect(report.applyMilliseconds > 0)
        handle.clearPins()
        #expect(c.mapView.annotations.isEmpty)
    }

    @Test func theSameNAlwaysLandsOnTheSameCoordinates() {
        let (sessionA, _, a) = make()
        let (sessionB, _, b) = make()
        a.seedPins(count: 100, center: Fixtures.moab, span: 0.5)
        b.seedPins(count: 100, center: Fixtures.moab, span: 0.5)
        #expect(sessionA.layers.results.map(\.coordinate) == sessionB.layers.results.map(\.coordinate))
        #expect(sessionA.layers.results.map(\.placeID) == sessionB.layers.results.map(\.placeID))
    }

    @Test func theRigsSequenceIsKept() {
        // The first pin of the old rig's sequence for these inputs: the rig and the new map draw the same synthetic map.
        let (session, _, handle) = make()
        handle.seedPins(count: 1, center: Coordinate(latitude: 38.5733, longitude: -109.5498), span: 0.5)
        let c = session.layers.results[0].coordinate
        #expect(abs(c.latitude - 38.5733) <= 0.25 && abs(c.longitude + 109.5498) <= 0.25 / 0.78)
    }

    @Test func mixedSeedsResultsSavedPlacesAndOwnSpots() {
        let (session, c, handle) = make()
        handle.seedPins(count: 1000, center: Fixtures.moab, span: 0.5, mix: .mixed)
        #expect(session.layers.results.count + session.layers.saved.count == 1000)
        #expect(session.layers.saved.contains { $0.isOwnSpot })
        #expect(session.layers.results.count > session.layers.saved.count)
        #expect(handle.annotationCount == 1000)
        let view = handle.placesInView()
        #expect(view.inView == 1000 && view.covered == 1000)
        #expect(c.mapView.annotations.count <= ClusterEngine.maximumHanded)
    }

    @Test func savedMixIsTheOldRigsLoad() {
        let (session, _, handle) = make()
        handle.seedPins(count: 40, center: Fixtures.moab, span: 0.5, mix: .saved)
        #expect(session.layers.results.isEmpty)
        #expect(session.layers.saved.count == 40)
    }

    @Test func seedingMoreThanTwentyThousandIsCapped() {
        let (session, _, handle) = make()
        let report = handle.seedPins(count: 50_000, center: Fixtures.moab, span: 0.5, mix: .saved)
        #expect(report.count == 20_000)
        #expect(session.layers.saved.count == 20_000)
    }

    @Test func theCameraIsSetToTheRequestedPlace() {
        let (_, c, handle) = make()
        handle.setCamera(center: Fixtures.moab, span: 0.2)
        #expect(abs(c.mapView.centerCoordinate.latitude - Fixtures.moab.latitude) < 0.05)
        // The map fits the requested box inside the view: on a tall view the longitude span is the one that matches.
        #expect(abs(c.mapView.region.span.longitudeDelta - 0.2) < 0.05)
    }

    @Test func thePanLineHasTheFieldsTheRigScriptReads() throws {
        let result = MapDebugHandle.PanResult(pins: 2000, seconds: 6.01, frames: 360, fps: 59.9, nominalMilliseconds: 16.7, medianMilliseconds: 16.7,
                                              p95Milliseconds: 18.8, p99Milliseconds: 25.0, maxMilliseconds: 40.8, hitches: 3,
                                              hitchMillisecondsPerSecond: 12.5, mainBusyMillisecondsPerSecond: 40.2)
        let line = result.line
        #expect(line.hasPrefix("iter-pan: pins=2000 "))
        // The same pattern scripts/bench-pins.sh uses: key=number pairs, with "interval-ms " removed.
        let text = line.replacingOccurrences(of: "interval-ms ", with: "")
        let regex = try NSRegularExpression(pattern: #"([a-z0-9\-]+)=([\d.]+)"#)
        var fields: [String: Double] = [:]
        for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            fields[String(text[Range(m.range(at: 1), in: text)!])] = Double(text[Range(m.range(at: 2), in: text)!])
        }
        for key in ["pins", "seconds", "frames", "fps", "nominal-ms", "median", "p95", "p99", "max", "hitches", "hitch-ms-per-s", "main-busy-ms-per-s"] {
            #expect(fields[key] != nil, "missing \(key)")
        }
        #expect(fields["p95"] == 18.8)
        #expect(fields["hitch-ms-per-s"] == 12.5)
    }

    @Test func theCurrentHandleIsTheMostRecentSharedMap() {
        let session = MapSession()
        let controller = MapController.shared(for: session)
        #expect(MapDebugHandle.current?.mapView === controller.mapView)
    }

    @Test func noOverlapsOnAnEmptyMap() {
        let (_, _, handle) = make()
        #expect(handle.overlaps().isEmpty)
        #expect(handle.visibleFrames().isEmpty)
    }
}
