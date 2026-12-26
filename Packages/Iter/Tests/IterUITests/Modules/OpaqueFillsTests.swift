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

    /// An opaque box still has an edge: it differs from the ground it sits on, in light and in dark (a box the colour of its ground is no box).
    @Test(arguments: [SnapshotAppearance.light, .dark]) func theBoxIsNotTheColourOfItsGround(_ appearance: SnapshotAppearance) async throws {
        struct Ground: View {
            var body: some View {
                ModuleCard(title: "Trip") { Text("A box").frame(maxWidth: .infinity, minHeight: 60) }.iterProbe("box").padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(IterColor.windowGround)
                    .environment(\.isOnGlass, true)
                    .environment(\.usesOpaqueSystemFills, true)
            }
        }
        let (probe, image) = try await Measure.render(Ground(), width: 300, height: 160, appearance: appearance)
        let box = probe.rect("box")
        let p = try #require(Pixels(image))
        let inside = p.rgba(Int((box.maxX - 20) * Snapshot.defaultScale), Int((box.minY + 8) * Snapshot.defaultScale))
        let ground = p.rgba(4, 4)
        #expect(abs(inside.r - ground.r) + abs(inside.g - ground.g) + abs(inside.b - ground.b) >= 9, "\(appearance): the box (\(inside.r), \(inside.g), \(inside.b)) is the colour of its ground (\(ground.r), \(ground.g), \(ground.b))")
    }

    #if os(macOS)
    /// The hairline between contents follows its ground: the system's separator in the trip's column and on glass (the sidebar), First Light's `separator/default` on paper.
    @Test(arguments: [ColorScheme.light, .dark]) func theHairlineIsTheSystemsOnASystemGround(_ scheme: ColorScheme) throws {
        func drawn(opaque: Bool = false, glass: Bool = false) -> Color.Resolved {
            var env = EnvironmentValues()
            env.colorScheme = scheme
            env.usesOpaqueSystemFills = opaque
            env.isOnGlass = glass
            return SeparatorFill().resolve(in: env).resolve(in: env)
        }
        let token = drawn(), column = drawn(opaque: true, glass: true), sidebar = drawn(glass: true)
        #expect(token.red - token.blue > 0.02, "First Light's hairline is warm: \(token)")
        for system in [column, sidebar] { #expect(abs(system.red - system.blue) < 0.005 && system.opacity < 0.5, "the system's separator is neutral and translucent: \(system)") }
    }

    private struct SecondarySwatch: View {
        var ground: Int
        var card: Bool
        var opaque: Bool
        var body: some View {
            Rectangle().fill(IterText.secondary).frame(width: 40, height: 40).background(Color(red: Double(ground) / 255, green: Double(ground) / 255, blue: Double(ground) / 255))
                .environment(\.isOnGlass, true).environment(\.usesOpaqueSystemFills, opaque).environment(\.usesSecondaryLabelColor, card)
        }
    }

    /// `IterText.secondary` as it is drawn on a neutral ground, and its contrast there.
    private func secondary(on ground: Int, card: Bool, opaque: Bool, _ appearance: SnapshotAppearance) async throws -> (r: Int, g: Int, b: Int, ratio: Double) {
        func luminance(_ v: Int) -> Double { let x = Double(v) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let (_, image) = try await Measure.render(SecondarySwatch(ground: ground, card: card, opaque: opaque), width: 40, height: 40, appearance: appearance)
        let p = try #require(Pixels(image)).rgba(40, 40)
        let a = luminance(p.g), b = luminance(ground)
        return (p.r, p.g, p.b, (max(a, b) + 0.05) / (min(a, b) + 0.05))
    }

    /// The place card's secondary text in the Mac's sidebar, in dark, on the colour of the box it is on in the real window (#323232), where the vibrant `.secondary` was 3.2:1: 4.5:1 or more here,
    /// 7.4:1 in the window, whose material lifts it. On the trip's
    /// opaque ground, and anywhere else, `IterText.secondary` is what it was: the test compares what is drawn.
    @Test func aCardsSecondaryTextInTheSidebarKeepsItsContrastInDark() async throws {
        let card = try await secondary(on: 50, card: true, opaque: false, .dark), plain = try await secondary(on: 50, card: false, opaque: false, .dark)
        #expect(card.ratio >= 4.5 && card.g > plain.g && abs(card.r - card.b) <= 2, "\(card)")
        let inColumn = try await secondary(on: 50, card: true, opaque: true, .dark)
        #expect(inColumn == plain && plain != card, "\(inColumn) \(plain)")
    }

    /// In light, on the grounds of the real window: the card's box (#E5E5E5) and the sidebar (#F2F2F2), the trip column's box (#F3F3F3) and its ground (white). The secondary label is under 4.5:1 on
    /// each of them; the card's text and the column's are over it. (Offscreen there is no material: in the window the card's text is 5.2:1 on its box.)
    @Test(arguments: [(229, false), (242, false), (243, true), (255, true)]) func secondaryTextOnTheSystemsGroundsIsReadableInLight(_ ground: Int, _ opaque: Bool) async throws {
        let drawn = try await secondary(on: ground, card: !opaque, opaque: opaque, .light), plain = try await secondary(on: ground, card: false, opaque: false, .light)
        #expect(drawn.ratio >= 4.5 && plain.ratio < 4.5 && abs(drawn.r - drawn.b) <= 2, "\(drawn), \(plain) without the switches")
        guard opaque else { return }
        let stopCard = try await secondary(on: ground, card: true, opaque: true, .light)
        #expect(stopCard == drawn, "a stop's card in the column: \(stopCard), \(drawn)")
    }
    #endif
}
