#if os(macOS)
import SwiftUI
import Testing
import IterModel
@testable import IterUI
@testable import IterScreens

/// The header rule of the Mac's place card: the name on one line with the regular chip beside it; a name too long for that has the chip on the line
/// under it, and wraps only where it is wider than the whole card.
@MainActor @Suite("Place card: the header rule on the Mac", .serialized) struct PlaceHeaderRuleTests {
    /// The card's content width in the sidebar (260 less its two margins).
    private let sidebar: CGFloat = 260 - 2 * PanelMetrics.margin

    private func header(_ name: String, width: CGFloat) async throws -> (name: CGRect, chip: CGRect) {
        let view = PlaceHeaderLayout {
            Text(name).font(PlaceHeaderLayout.nameFont).fixedSize(horizontal: false, vertical: true).iterProbe("name")
            ScoreChip(kind: .goldenMorning, time: PanelFixture.clock, zone: .gmt, score: 58, size: PlaceHeaderLayout.chipSize).iterProbe("chip")
            Text("Canyonlands National Park, UT").font(IterFont.subheadline)
            Text("tomorrow").font(IterFont.caption).fixedSize()
        }
        let p = try await CostsSnapshot.frames(view.environment(\.locale, Locale(identifier: "en_US")), width: width)   // the 12-hour chip, the wider one
        return (try #require(p.frame("name")), try #require(p.frame("chip")))
    }

    private func line() async throws -> CGFloat { try await header("Wg", width: 600).name.height }

    @Test func aNameThatFitsHasTheRegularChipBesideIt() async throws {
        let (name, chip) = try await header("Mesa Arch", width: sidebar), line = try await line()
        #expect(PlaceHeaderLayout.chipSize == .regular)
        #expect(abs(name.height - line) < 0.5, "one line: \(name), a line being \(line)")
        #expect(abs(name.midY - chip.midY) < 1 && name.maxX < chip.minX && abs(chip.maxX - sidebar) < 0.5, "beside it, trailing: \(name), \(chip)")
    }

    @Test func aNameTooLongForThatHasTheChipOnTheLineBelow() async throws {
        let (name, chip) = try await header("Dead Horse Point", width: sidebar), line = try await line()
        #expect(abs(name.height - line) < 0.5, "still one line: \(name), a line being \(line)")
        #expect(chip.minY >= name.maxY && chip.minX < 0.5, "the chip is under it, leading: \(name), \(chip)")
        // In the trip's column there is room for both.
        let wide = try await header("Dead Horse Point", width: 380 - 2 * PanelMetrics.margin)
        #expect(abs(wide.name.midY - wide.chip.midY) < 1 && abs(wide.name.height - line) < 0.5, "beside it at 380: \(wide)")
    }

    /// The sidebar's least width: both names are still one line, the chip beside or under them by the same rule.
    @Test func atTheSidebarsLeastWidthANameIsStillOneLine() async throws {
        let narrow: CGFloat = 240 - 2 * PanelMetrics.margin, line = try await line()
        for text in ["Mesa Arch", "Dead Horse Point"] {
            for width in [sidebar, narrow] {
                let (name, chip) = try await header(text, width: width)
                #expect(abs(name.height - line) < 0.5 && name.maxX <= width, "\(text) at \(width): \(name)")
                let fits = name.width + 12 + chip.width <= width
                #expect(fits == (abs(name.midY - chip.midY) < 1) && fits == (chip.minY < name.maxY), "beside it where both fit: \(name) \(chip)")
                #expect(fits == (text == "Mesa Arch" && width == sidebar), "\(text) at \(width): \(name) \(chip)")
            }
        }
    }

    @Test func aNameWrapsOnlyWhereItIsWiderThanTheCard() async throws {
        let long = "Grand View Point Overlook Trailhead", line = try await line()
        let (name, chip) = try await header(long, width: sidebar)
        #expect(name.height > 1.5 * line && name.height < 2.5 * line && chip.minY >= name.maxY, "two lines, then the chip: \(name), \(chip)")
        let whole = try await header(long, width: 500)
        #expect(abs(whole.name.height - line) < 0.5, "one line where the card holds it: \(whole)")
    }
}
#endif
