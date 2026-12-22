#if canImport(AppKit)
import AppKit
import SwiftUI
import Testing
import IterFeatures
@testable import IterScreens

private final class WidthBox: @unchecked Sendable { var value: CGFloat = 0 }

/// The references were recorded with overlay scrollers. A Mac that prefers legacy ones (a mouse is connected, or "Show scroll bars" is
/// "Always") reserves a 17 pt gutter in every scroll view whose content overflows, so the content lays out narrower. On 2026-12-21 that moved
/// the trailing column of three Panel references 17 pt left in some runs (17,274 pixels each). Every render is told, for its own length, that
/// the machine prefers overlay scrollers; these tests make the process believe the machine prefers legacy ones (the system setting is never
/// touched) and show the layout, and a real reference, unchanged.
@MainActor @Suite("Snapshot harness: scroll bars", .serialized) struct ScrollerStyleTests {
    /// 60 rows in a 300 x 400 canvas, so the list scrolls; the first row reports where its trailing edge is, in the canvas.
    private func list(_ box: WidthBox) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(0..<60, id: \.self) { i in
                    HStack { Text(verbatim: "Row \(i)"); Spacer(); Text(verbatim: "\(i)") }
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("canvas")).maxX } action: { if i == 0 { box.value = $0 } }
                }
            }
        }
        .coordinateSpace(name: "canvas")
    }

    private func contentWidth(_ scrollers: ScrollerBehaviour) async throws -> CGFloat {
        let box = WidthBox()
        _ = try await Snapshot.image(list(box), appearance: .light, size: CGSize(width: 300, height: 400), scrollers: scrollers)
        return box.value
    }

    @Test func aMachinePreferringLegacyScrollersNarrowsAScrollingListByTheGutterUnlessTheRenderOverridesIt() async throws {
        let gutter = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
        #expect(gutter == 17, "macOS's legacy scroller is 17 pt wide, the shift of 34 pixels seen on 2026-12-21")
        let normal = try await contentWidth(.machine)
        let overridden = try await contentWidth(.simulating(.legacy))
        let legacy = try await contentWidth(.simulating(.legacy, forcesOverlay: false))
        #expect(normal == 300, "the references' layout: the list has the whole width")
        #expect(overridden == normal, "a machine preferring legacy scrollers lays out as one with overlay scrollers does")
        #expect(normal - legacy == gutter, "with nothing overriding it the legacy gutter takes \(gutter) pt of the list's width")
    }

    @Test func k1HomeSmallStillMatchesItsReferenceWhenTheMachinePrefersLegacyScrollers() async throws {
        let f = try PanelFixture()
        #expect(await f.settleHome())
        // The small detent: the list overflows its 104 pt, so it has a scroller (at medium the new Home order fits the column, and a list
        // that does not overflow has no gutter to show).
        f.navigator.apply(.home, detent: .small)
        let width = PanelSize.widths[0]
        let size = CGSize(width: width, height: PanelSize.height(.small, width: width))
        // Staged as `PanelSnapshot.assertMatches` stages a reference.
        let staged = PanelRoot(models: f.models, presentation: PanelSize.presentation, showsBars: true)
            .environment(\.locale, PanelVariant.light.locale)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
        let reference = try #require(PNG.image(at: PanelSnapshot.url(name: "k1-home-\(Int(width))-small", variant: .light)))
        // As every render is: the reference as recorded, to the pixel.
        let heldImage = try await Snapshot.image(staged, appearance: .light, size: size, scrollers: .simulating(.legacy))
        let held = ImageDiff().compare(heldImage, reference)
        #expect(held.differing == 0, "a machine preferring legacy scrollers renders the reference as recorded: \(held.summary)")
        // The control: with nothing overriding the machine, the failure of 2026-12-21, the trailing column 17 pt left (17,274 pixels then, on the offline reference when it was drawn at this height; the number this reference gives is printed below).
        let legacyImage = try await Snapshot.image(staged, appearance: .light, size: size, scrollers: .simulating(.legacy, forcesOverlay: false))
        let legacy = ImageDiff().compare(legacyImage, reference)
        print("scroller-control: \(legacy.summary)")
        #expect(!legacy.passed && legacy.differing > 10_000, "the control must show the shift: \(legacy.summary)")
    }
}
#endif
