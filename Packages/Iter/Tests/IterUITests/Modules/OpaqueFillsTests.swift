import CoreGraphics
import SwiftUI
import Testing
@testable import IterUI

// The Mac inspector's content is the trip, not navigation: it sits on an opaque standard ground and its boxes are opaque system fills, so nothing takes its
// colour from the map behind (the owner's review, finding 3; Apple: glass is for controls and navigation, content takes standard materials). A box on glass is a
// translucent `.fill.tertiary` and shows what is behind it; with `usesOpaqueSystemFills` it does not.

@MainActor @Suite("Opaque system fills", .serialized) struct OpaqueFillsTests {
    private struct Box: View {
        var behind: Color
        var opaque: Bool
        var body: some View {
            ZStack {
                behind
                ModuleCard(title: "Trip") { Text("A box").frame(maxWidth: .infinity, minHeight: 60) }.iterProbe("box").padding(16)
            }
            .environment(\.isOnGlass, true)
            .environment(\.usesOpaqueSystemFills, opaque)
        }
    }

    private func boxPixel(behind: Color, opaque: Bool) async throws -> (r: Int, g: Int, b: Int, note: String) {
        let (probe, image) = try await Measure.render(Box(behind: behind, opaque: opaque), width: 300, height: 160, appearance: .light)
        let box = probe.rect("box")
        let p = try #require(Pixels(image))
        // A point inside the box, 8 pt in from its top-right corner (clear of the title at the leading edge), and one outside it, for the note.
        let inside = p.rgba(Int((box.maxX - 20) * Snapshot.defaultScale), Int((box.minY + 8) * Snapshot.defaultScale))
        let outside = p.rgba(4, 4)
        return (inside.r, inside.g, inside.b, "box \(box); outside it (\(outside.r), \(outside.g), \(outside.b)); inside (\(inside.r), \(inside.g), \(inside.b))")
    }

    private func same(_ a: (r: Int, g: Int, b: Int, note: String), _ b: (r: Int, g: Int, b: Int, note: String)) -> Bool { abs(a.r - b.r) <= 2 && abs(a.g - b.g) <= 2 && abs(a.b - b.b) <= 2 }

    @Test func aBoxOnGlassTakesItsColourFromBehindIt() async throws {
        let onGreen = try await boxPixel(behind: .green, opaque: false), onMagenta = try await boxPixel(behind: .pink, opaque: false)
        #expect(!same(onGreen, onMagenta), "the translucent fill is the same over two colours: \(onGreen.note) | \(onMagenta.note)")
    }

    @Test func anOpaqueBoxDoesNot() async throws {
        let onGreen = try await boxPixel(behind: .green, opaque: true), onMagenta = try await boxPixel(behind: .pink, opaque: true)
        #expect(same(onGreen, onMagenta), "the box shows what is behind it: over green \(onGreen.note) | over pink \(onMagenta.note)")
    }
}
