import AppKit
import SwiftUI
import Testing
import IterFeatures
import IterMap
import IterModel
import IterShell
@testable import Iter

/// The launch with a query on the Mac (`-IterPanel results -IterFindQuery`): the search is framed once the map has its size and the
/// window its insets, and both results end up inside the framing area.
@MainActor
@Suite(.serialized) struct Shell2ResultsFramingTests {
    @Test func aLaunchWithAQueryFramesBothResultsInsideTheFramingArea() async throws {
        let h = try Window2Harness(Shell2Tests.full, ["-IterPanel", "results"] + Shell2Tests.query)
        let session = h.shell.session
        #expect(await h.wait(15) { session.layers.results.count >= 2 }, "the search has its results")
        let results = session.layers.results.map(\.coordinate)
        #expect(await h.wait(15) { session.command?.reason == .searchSubmitted }, "the search is framed: the last command is \(String(describing: session.command?.reason))")

        func positions() -> [CGPoint]? {
            guard let region = session.visibleRegion, !session.viewport.isEmpty else { return nil }
            let projection = MapProjection(region: region, viewport: session.viewport)
            return results.map(projection.point(for:))
        }
        let area = { MapProjection(region: session.visibleRegion ?? GeoRegion(center: Coordinate(latitude: 0, longitude: 0), latitudeDelta: 1, longitudeDelta: 1), viewport: session.viewport).framingRect(session.framingInsets) }
        let inside = { (positions() ?? []).count == results.count && (positions() ?? []).allSatisfy { area().contains($0) } }
        let ok = await h.wait(15) { inside() }
        let report = (positions() ?? []).map { "(\(Int($0.x)), \(Int($0.y)))" }.joined(separator: " ")
        print("RESULTS-FRAMING mac area=\(area()) positions=\(report) command=\(String(describing: session.command?.reason))")
        #expect(ok, "both results are inside the framing area \(area()): \(report)")
    }
}
