import MapKit
import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterMap
import IterModel
import IterScreens
import IterShell
@testable import Iter

/// The launch with a query (`-IterPanel results -IterFindQuery`): the search is framed, once the map has its size and the sheet its
/// insets, and the pictures of both results end up inside the framing area. The session's own tests pass the same order of events; this is
/// the whole shell in that order, with the map's real host reporting where it put the camera.
@MainActor
@Suite(.serialized) struct Shell2ResultsFramingTests {
    static let query = "viewpoints near Canyonlands"

    /// The map of the phone shell without its sheet (the harness's sheet never reports a frame, so it would never declare insets), with the
    /// insets given by the test at the moment the sheet gives them on a device: after the results are in, inside the framing's settle. That
    /// is the order the lead's shot of `-IterPanel results -IterFindQuery` had; the framing was lost to the held first camera.
    @Test func aLaunchWithAQueryFramesBothResultsInsideTheFramingArea() async throws {
        let h = try MapHarness(CGSize(width: 402, height: 874), switches: ["-IterPanel", "results", "-IterFindQuery", Self.query]) { Shell2Map(shell: $0) }
        let session = h.shell.session
        #expect(await h.wait(15) { session.layers.results.count >= 2 && !session.viewport.isEmpty }, "the search has its results, the map its size")
        let results = session.layers.results.map(\.coordinate)
        #expect(session.command == nil, "no insets yet: the first camera and the results framing are both held")
        session.setInsets(MapInsets(mark: .zero, framing: MapEdgeInsets(top: 78, leading: 16, bottom: 109, trailing: 72)))
        #expect(await h.wait(15) { session.command?.reason == .searchSubmitted }, "the search is framed: the last command is \(String(describing: session.command?.reason))")
        let detent = "small"

        func positions() -> [CGPoint]? {
            guard let region = session.visibleRegion, !session.viewport.isEmpty else { return nil }
            let projection = MapProjection(region: region, viewport: session.viewport)
            return results.map(projection.point(for:))
        }
        let area = { MapProjection(region: session.visibleRegion ?? GeoRegion(center: Coordinate(latitude: 0, longitude: 0), latitudeDelta: 1, longitudeDelta: 1), viewport: session.viewport).framingRect(session.framingInsets) }
        let inside = { (positions() ?? []).count == results.count && (positions() ?? []).allSatisfy { area().contains($0) } }
        let ok = await h.wait(15) { inside() }
        let report = (positions() ?? []).map { "(\(Int($0.x)), \(Int($0.y)))" }.joined(separator: " ")
        print("RESULTS-FRAMING \(detent) area=\(area()) positions=\(report) command=\(String(describing: session.command?.reason))")
        #expect(ok, "both results are inside the framing area \(area()): \(report)")
    }
}
