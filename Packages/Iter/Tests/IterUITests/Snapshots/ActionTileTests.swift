import SwiftUI
import Testing

@testable import IterUI

/// The action tiles of the place card (DESIGN 4.6): `ActionTileStyle`, the four-across rule and its fallbacks, and the states a system
/// button has: pressed, disabled, keyboard focus, Increase Contrast, on glass.
@MainActor
@Suite(.serialized) struct ActionTileTests {
    private static let caption = TypographyToken("tile/label", .caption, .semibold, .standard, monoDigits: false, mac: .init(.caption, .semibold), "")

    @ViewBuilder static func fourTiles(enabled: Bool = true) -> some View {
        ActionTileRow {
            ActionTile("Add to Trip", systemImage: "plus", emphasis: .prominent, isEnabled: enabled)
            ActionTile("Saved", systemImage: "bookmark", isEnabled: enabled, isDone: true, doneSystemImage: "bookmark.fill")
            ActionTile("Directions", systemImage: "location.fill", isEnabled: enabled)
            ActionTile("More", systemImage: "ellipsis", isEnabled: enabled)
        }
    }

    private struct Gallery: View {
        var width: CGFloat

        private func caption(_ s: String) -> some View { Text(s).font(IterFont.footnote).foregroundStyle(IterText.secondary) }

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                caption("Four across: prominent, done, normal, menu")
                ActionTileRow {
                    ActionTile("Add to Trip", systemImage: "plus", emphasis: .prominent)
                    ActionTile("Saved", systemImage: "bookmark", isDone: true, doneSystemImage: "bookmark.fill")
                    ActionTile("Directions", systemImage: "location.fill")
                    ActionTileMenu("More", systemImage: "ellipsis") { Button("Share") {} }
                }
                caption("Pressed (0.8)")
                ActionTileTests.fourTiles().environment(\.iterPressedOverride, true)
                caption("Disabled")
                ActionTileTests.fourTiles(enabled: false)
                caption("Keyboard focus")
                ActionTileTests.fourTiles().environment(\.iterShowsFocusRing, true).padding(.horizontal, 4)
                caption("On glass")
                ActionTileTests.fourTiles().environment(\.isOnGlass, true)
                caption("The stop card's first tile reads Remove")
                ActionTileRow {
                    ActionTile("Remove", systemImage: "minus", emphasis: .normal)
                    ActionTile("Saved", systemImage: "bookmark", isDone: true, doneSystemImage: "bookmark.fill")
                    ActionTile("Directions", systemImage: "location.fill")
                    ActionTile("More", systemImage: "ellipsis")
                }
            }
            .frame(width: width, alignment: .leading)
        }
    }

    private static var variants: [SnapshotVariant] {
        #if os(iOS)
        SnapshotVariant.standard + [.xLarge, .xxLarge]
        #else
        SnapshotVariant.standard
        #endif
    }

    /// iPhone 17 Pro: 402 pt wide, tiles in 370.
    @Test func gallery402() async throws {
        try await ComponentSnapshot.assertMatches(Gallery(width: 370), name: "action-tiles", size: CGSize(width: 402, height: 640), axHeightScale: 3.4,
                                                  variants: Self.variants)
    }

    /// The narrowest phone: 375 pt wide, tiles in 343.
    @Test func gallery375() async throws {
        try await ComponentSnapshot.assertMatches(Gallery(width: 343), name: "action-tiles-375", size: CGSize(width: 375, height: 640), axHeightScale: 3.6,
                                                  variants: Self.variants)
    }

    // MARK: Measured

    /// Default text size, on a 402 and a 375 pt phone (and the narrowest, a sheet floating inset on a 375): four across, 56 high, 8 apart,
    /// equal; the widest label fits a tile's inner width.
    @Test(arguments: [(370.0, 86.5), (343.0, 79.75), (327.0, 75.75)]) func fourAcrossMeasured(_ width: CGFloat, _ tile: CGFloat) async throws {
        let probe = try await Measure.frames(Self.fourTiles(), width: width, height: 200)
        let t = ["Add to Trip", "Saved", "Directions", "More"].map { probe.rect("tile.\($0)") }
        #expect(t.allSatisfy { abs($0.minY - t[0].minY) < 0.1 }, "one row: \(t)")
        for (i, r) in t.enumerated() {
            #expect(abs(r.width - tile) < 0.05, "tile \(i) is \(r.width), designer \(tile)")
            if i > 0 { #expect(abs(r.minX - t[i - 1].maxX - 8) < 0.05, "tiles 8 apart") }
        }
        #if os(iOS)
        #expect(abs(t[0].height - 56) < 0.1, "tile height \(t[0].height)")
        #else
        #expect(t[0].height >= 44 - 0.1, "Mac tile height \(t[0].height)")
        #endif
        // "Add to Trip" fits the tile's inner width (tile less the two 4 pt insets): 65 pt in 67.75 on the narrowest.
        let widest = ["Add to Trip", "Saved", "Directions", "More"].map { ceil(FontMeasure.width($0, token: Self.caption, dynamicTypeSize: .large)) }.max() ?? 0
        #expect(widest <= tile - 8, "widest label \(widest) in an inner width of \(tile - 8)")
        print("TILES", width, "tile", t[0].width, "height", t[0].height, "inner", t[0].width - 8, "widest label", widest,
              "Add to Trip", FontMeasure.width("Add to Trip", token: Self.caption, dynamicTypeSize: .large), "Directions", FontMeasure.width("Directions", token: Self.caption, dynamicTypeSize: .large))
    }

    #if os(iOS)
    /// The rule of DESIGN 4.6, at every text size, on a 402 and a 375 pt phone: four across exactly when the widest label fits a tile's
    /// width less 8; otherwise two rows of two, tiles still 56 high; from `accessibility3` one column of full-width rows 44 pt or taller.
    /// The widths are measured with the platform's fonts and printed beside the designer's (74 at xLarge, 83 at xxLarge).
    @Test func fallbacksFollowTheRule() async throws {
        let sizes: [DynamicTypeSize] = [.large, .xLarge, .xxLarge, .xxxLarge, .accessibility1, .accessibility2, .accessibility3]
        var table: [String] = []
        for size in sizes {
            let widest = ["Add to Trip", "Saved", "Directions", "More"].map { ceil(FontMeasure.width($0, token: Self.caption, dynamicTypeSize: size)) }.max() ?? 0
            for width in [370.0, 343.0] {
                let probe = try await Measure.frames(Self.fourTiles(), width: width, height: 900, typeSize: size)
                let t = ["Add to Trip", "Saved", "Directions", "More"].map { probe.rect("tile.\($0)") }
                let fourAcross = abs(t[3].minY - t[0].minY) < 0.1
                let twoByTwo = !fourAcross && abs(t[1].minY - t[0].minY) < 0.1 && t[2].minY > t[0].maxY - 0.1 && abs(t[0].width - t[2].width) < 0.1
                let column = t.allSatisfy { abs($0.width - width) < 0.5 }
                let rule = widest <= (width - 24) / 4 - 8
                if size >= .accessibility3 {
                    #expect(column && t.allSatisfy { $0.height >= 44 - 0.1 }, "a column of full-width rows at \(size): \(t)")
                } else {
                    #expect(fourAcross == rule, "\(size) on \(width): widest label \(widest), inner width \((width - 24) / 4 - 8): four across \(fourAcross)")
                    if !rule { #expect(twoByTwo && t.allSatisfy { $0.height >= 56 - 0.1 }, "two by two at \(size): \(t)") }
                }
                table.append("\(size) \(Int(width)): label \(widest) -> \(column ? "column" : (fourAcross ? "four across" : "two by two"))")
            }
        }
        print("TILEFALLBACKS", table.joined(separator: " | "))
    }
    #endif

    @Test func tileMetricsFollowTheSpec() {
        #if os(iOS)
        #expect(ActionTileStyle.minHeight(layout: .stacked) == 56 && ActionTileStyle.corner == 12 && ActionTileStyle.minHeight(layout: .inline) == 44)
        #else
        #expect(ActionTileStyle.minHeight(layout: .stacked) == 44 && ActionTileStyle.corner == 8)
        #endif
    }
}
