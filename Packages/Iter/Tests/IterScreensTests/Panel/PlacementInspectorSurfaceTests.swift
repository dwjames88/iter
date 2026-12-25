import Foundation
import SwiftUI
import Testing
import IterUI
@testable import IterFeatures
@testable import IterScreens

#if os(macOS)
// The lead's finding of 24 Dec, 21:35Z: `k5-trip-inspector-440-*` drew a blue Start Trip that the Mac window hides, because the offscreen render did not set what the Mac's host
// sets (`panelOffersStartTrip`, the opaque fills, the window's own ground). The host (`TripInspector`) and the references now read ONE place, `PanelRoot.macInspector`; these tests
// hold the references' render to what the host shows, and the host to that one place.

@MainActor @Suite("Placement: the Mac inspector's references draw what its host draws", .serialized) struct PlacementInspectorSurfaceTests {
    private func canyon() async throws -> PanelFixture {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        f.navigator.apply(.trip, detent: .large, tripID: id)
        return f
    }

    /// Canyon Country's first day is tomorrow, so Start Trip is offered wherever the surface offers it: not here.
    @Test func theReferencesRenderHasNoStartTripAndTripSettingsTakesItsPlace() async throws {
        let f = try await canyon()
        let p = try await CostsSnapshot.frames(PanelSnapshot.inspectorRoot(f).environment(\.locale, TimelineLines.us), width: PanelSize.inspector, height: 1_400)
        #expect(p.frame("header.startTrip") == nil, "the Mac window hides Start Trip; the reference draws it: \(p.frames.keys.sorted().prefix(12))")
        #expect(p.frame("header.tripSettings") != nil, "Trip Settings is on the name line where Start Trip is not")
    }

    /// The window's own ground paints behind the page: nothing of what is behind the inspector shows through it.
    @Test func theReferencesRenderPaintsItsOwnGround() async throws {
        let f = try await canyon()
        let size = CGSize(width: PanelSize.inspector, height: 1_400)
        let image = try await Snapshot.image(PanelSnapshot.inspectorRoot(f).environment(\.locale, TimelineLines.us), appearance: .light, size: size, background: Color(red: 1, green: 0, blue: 1))
        let pixels = try #require(Pixels(image))
        let corner = pixels.rgba(Int(size.width * Snapshot.defaultScale) - 4, Int(size.height * Snapshot.defaultScale) - 4)
        #expect(!(corner.r >= 250 && corner.g <= 8 && corner.b >= 250), "what is behind the inspector shows through its page: \(corner)")
    }

    /// The host reads the shared place and sets nothing of its own: a second copy of those environment values is how the two drifted.
    @Test func theHostSetsNothingItself() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { url = url.deletingLastPathComponent() }   // the file, Panel, IterScreensTests, Tests, Iter, Packages: the repository
        let host = try String(contentsOf: url.appending(path: "Mac/Sources/Shell2/TripInspector.swift"), encoding: .utf8)
        #expect(host.contains("PanelRoot.macInspector("), "TripInspector does not draw the shared page")
        for key in ["isOnGlass", "usesOpaqueSystemFills", "panelOffersStartTrip"] {
            #expect(!host.contains(".environment(\\.\(key)"), "TripInspector sets \(key) itself: it belongs in `PanelRoot.macInspector`")
        }
    }
}
#endif
