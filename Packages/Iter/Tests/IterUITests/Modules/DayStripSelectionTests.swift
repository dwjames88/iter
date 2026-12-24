import CoreGraphics
import SwiftUI
import Testing
@testable import IterUI

// The operator, 24 Dec, looking at the Mac's trip with Sat 12 selected: "what is this border???". The selected day was the card fill with a
// 1.5 pt ink outline. That is not how Apple marks a selection. The selected day is now the way the system's segmented control shows it: the
// raised, lighter segment (the card fill) among cells on the tertiary fill, with no stroke and no accent fill. The kit's one shadow for a raised
// card (`builderCardShadow`, y 6) would be cut off by the strip's scroll view and needs room the strip does not have, so none is drawn.

@MainActor @Suite("Day strip: the selected day", .serialized) struct DayStripSelectionTests {
    private static let days: [DayStrip.Day] = [
        .init(id: 0, title: "Tue 8", subtitle: "2 stops", bestScore: 68),
        .init(id: 1, title: "Wed 9", subtitle: "3 stops", bestScore: 79, isToday: true),
        .init(id: 2, title: "Thu 10", subtitle: "2 stops", bestScore: 82),
        .init(id: 3, title: "Fri 11", subtitle: "2 stops", bestScore: nil, hasConflict: true),
    ]

    private struct Host: View {
        @State var selection: Int? = 1
        var body: some View { DayStrip(DayStripSelectionTests.days, selection: $selection).padding(.horizontal, 16) }
    }

    private func pixel(_ p: Pixels, _ x: CGFloat, _ y: CGFloat, scale: CGFloat = Snapshot.defaultScale) -> (r: Int, g: Int, b: Int) {
        let c = p.rgba(min(max(Int(x * scale), 0), p.width - 1), min(max(Int(y * scale), 0), p.height - 1))
        return (c.r, c.g, c.b)
    }

    private func close(_ a: (r: Int, g: Int, b: Int), _ b: (r: Int, g: Int, b: Int), _ tolerance: Int) -> Bool {
        abs(a.r - b.r) <= tolerance && abs(a.g - b.g) <= tolerance && abs(a.b - b.b) <= tolerance
    }

    private func hex(_ c: (r: Int, g: Int, b: Int)) -> String { String(format: "#%02X%02X%02X", c.r, c.g, c.b) }

    @Test(arguments: [SnapshotAppearance.light, .dark]) func theSelectedDayHasNoOutline(_ appearance: SnapshotAppearance) async throws {
        let (probe, image) = try await Measure.render(Host(), width: 402, height: 120, appearance: appearance)
        let selected = probe.rect("day.cell.1"), other = probe.rect("day.cell.2")
        let p = try #require(Pixels(image))
        let card = RGB(hex: appearance == .dark ? TokenValues.color("background/control").dark : TokenValues.color("background/control").light)!
        let cardRGB = (r: card.red, g: card.green, b: card.blue)
        // Half a point inside the left and right edges and the top edge, level with the middle (an ink stroke of 1.5 pt is there), and in from the corners.
        let inside = pixel(p, selected.midX, selected.midY)
        #expect(close(inside, cardRGB, 6), "the selected cell's fill is \(hex(inside)); the card fill is \(hex(cardRGB))")
        for (name, x, y) in [("left", selected.minX + 0.75, selected.midY), ("right", selected.maxX - 0.75, selected.midY),
                             ("top", selected.midX, selected.minY + 0.75), ("bottom", selected.midX, selected.maxY - 0.75)] {
            let edge = pixel(p, x, y)
            #expect(close(edge, inside, 6), "an outline: the selected cell's \(name) edge is \(hex(edge)) where its fill is \(hex(inside))")
        }
        // The other days stay on the tertiary fill: not the card fill, and no stroke either.
        let otherFill = pixel(p, other.midX, other.midY), otherEdge = pixel(p, other.minX + 0.75, other.midY)
        #expect(!close(otherFill, cardRGB, 6), "a day that is not selected is on the card fill \(hex(otherFill))")
        #expect(close(otherEdge, otherFill, 6), "an outline on a day that is not selected: edge \(hex(otherEdge)), fill \(hex(otherFill))")
    }

    /// Light mode: the selected segment is the lighter one, as in the system's segmented control.
    @Test func inLightTheSelectedDayIsTheLighterSegment() async throws {
        let (probe, image) = try await Measure.render(Host(), width: 402, height: 120, appearance: .light)
        let p = try #require(Pixels(image))
        let selected = pixel(p, probe.rect("day.cell.1").midX, probe.rect("day.cell.1").midY)
        let other = pixel(p, probe.rect("day.cell.2").midX, probe.rect("day.cell.2").midY)
        #expect(selected.r + selected.g + selected.b > other.r + other.g + other.b, "selected \(hex(selected)), other \(hex(other))")
    }

    /// The cell's text and its geometry are as they were (DESIGN 2.5): the text 8 pt from the leading edge, the cells at least 44 [56] high.
    @Test func theCellsKeepTheirGeometry() async throws {
        let probe = try await Measure.frames(Host(), width: 402, height: 120)
        let cell = probe.rect("day.cell.1"), count = probe.rect("day.count.1")
        #expect(abs(count.minX - cell.minX - 8) < 0.5, "the text is 8 pt from the leading edge")
        #if os(macOS)
        #expect(cell.height >= 44)
        #else
        #expect(cell.height >= 56)
        #endif
    }
}
