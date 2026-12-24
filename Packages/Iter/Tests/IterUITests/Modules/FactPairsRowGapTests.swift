import SwiftUI
import Testing

@testable import IterUI

/// A row of pairs is as tall as its tallest cell, and the gap to the next row is the same whether or not a value takes a second line (the lead's ruling of 11:15Z,
/// 24 Dec, after the Summary day card's "8:47 PM" over "MST" ran into the "Stops" and "Fuel" labels under it). The measure is what the layout built: where the first row's
/// value ends and where the second row's label starts.
@MainActor
@Suite("Fact pairs: the gap between rows")
struct FactPairsRowGapTests {
    /// The Day pane's two rows of four: a time and its zone, then the counts.
    private func pane(_ leave: String, _ arrive: String) -> some View {
        FactPairs([.init("Leave", leave), .init("Arrive", arrive), .init("Driving", "7 min"), .init("Distance", "5.1 mi"),
                   .init("Stops", "2"), .init("Fuel", "–"), .init("Lodging", "–"), .init("Day total", "–")], columns: 4)
            .padding(.horizontal, 16)
    }

    /// The row gap the kit draws: 8 pt between one row's content and the next row's top (`FactPairs` spacing).
    private static let rowGap: CGFloat = 8

    @Test func aTwoLineValueDoesNotRunIntoTheRowBelow() async throws {
        var wrapped = 0
        for width in [CGFloat(250), 300, 375, 402] {
            let one = try await Measure.frames(pane("8:47 PM", "8:54 PM"), width: width)
            let two = try await Measure.frames(pane("8:47 PM MST", "8:54 PM MST"), width: width)
            let oneLine = one.rect("pair.Leave.value").height
            let value = two.rect("pair.Leave.value")
            guard value.height > oneLine * 1.4 else { continue }   // at this width the zone fits on the time's line: nothing to measure
            wrapped += 1
            let gapBelow = two.rect("pair.Stops.label").minY - value.maxY
            #expect(gapBelow >= Self.rowGap - 0.5, "\(width) pt: the second row starts \(gapBelow) pt under the first row's two-line value (the kit's gap is \(Self.rowGap)): value \(value), label \(two.rect("pair.Stops.label"))")
            // Every cell of the second row sits level, and the first row's other cells keep their tops.
            #expect(abs(two.rect("pair.Stops.label").minY - two.rect("pair.Fuel.label").minY) < 0.5 && abs(two.rect("pair.Leave.label").minY - two.rect("pair.Driving.label").minY) < 0.5)
        }
        #expect(wrapped > 0, "no width of 250, 300, 375 or 402 pt wrapped the zone: the test measured nothing")
    }

    @Test func withNoSecondLineTheGapIsWhatItWas() async throws {
        let p = try await Measure.frames(pane("8:47 PM", "8:54 PM"), width: 402)
        let firstRowBottom = p.rect("pair.Leave.label").minY + (p.rect("pair.Leave.value").maxY - p.rect("pair.Leave.label").minY)
        #expect(p.rect("pair.Stops.label").minY - firstRowBottom >= Self.rowGap - 0.5, "one-line values: the gap holds as well")
    }
}
