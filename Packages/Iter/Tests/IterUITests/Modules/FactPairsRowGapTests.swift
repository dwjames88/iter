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

    /// Summary's day card: the same pairs as a Button's label, which says so (`inAButton`). The rows keep their gap and their columns, and the pairs read the same.
    /// (With the `Grid` left to measure itself inside the Button this is red: the second row starts under the first row's first line.)
    @Test func insideAButtonTheRowsKeepTheGapToo() async throws {
        func card(_ zone: String) -> some View {
            Button {} label: {
                FactPairs([.init("Leave", "8:47 PM" + zone), .init("Arrive", "8:54 PM" + zone), .init("Driving", "7 min"), .init("Distance", "5.1 mi"),
                           .init("Stops", "2"), .init("Fuel", "–"), .init("Lodging", "–"), .init("Day total", "–")], columns: 4, inAButton: true)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
        }
        let ids = ["Leave", "Arrive", "Driving", "Distance", "Stops", "Fuel", "Lodging", "Day total"]
        var wrapped = 0
        for width in [CGFloat(250), 300, 375, 402] {
            let one = try await Measure.frames(card(""), width: width)
            let two = try await Measure.frames(card(" MST"), width: width)
            let value = two.rect("pair.Leave.value")
            guard value.height > one.rect("pair.Leave.value").height * 1.4 else { continue }
            wrapped += 1
            // The pairs take as many columns as their words fill (FactText), so how many there are is read from the frames: the first row is the labels level with the first.
            let labels = ids.map { two.rect("pair.\($0).label") }
            let columns = labels.prefix { abs($0.minY - labels[0].minY) < 0.5 }.count
            #expect(columns >= 2 && columns <= 4, "\(width) pt: \(columns) columns")
            let firstRowBottom = ids.prefix(columns).map { two.rect("pair.\($0).value").maxY }.max() ?? 0
            let gapBelow = labels[columns].minY - firstRowBottom
            #expect(gapBelow >= Self.rowGap - 0.5, "\(width) pt: in a button the second row starts \(gapBelow) pt under the first row's tallest value (the kit's gap is \(Self.rowGap))")
            // The columns are the same in every row: a cell starts where the cell above it, `columns` before it, does.
            for k in columns..<ids.count {
                #expect(abs(labels[k].minX - labels[k - columns].minX) < 0.5, "\(width) pt: \(ids[k]) does not line up under \(ids[k - columns]) (\(columns) columns)")
            }
        }
        #expect(wrapped > 0, "no width of 250 to 402 pt wrapped the zone: the test measured nothing")
    }

    @Test func withNoSecondLineTheGapIsWhatItWas() async throws {
        let p = try await Measure.frames(pane("8:47 PM", "8:54 PM"), width: 402)
        let firstRowBottom = p.rect("pair.Leave.label").minY + (p.rect("pair.Leave.value").maxY - p.rect("pair.Leave.label").minY)
        #expect(p.rect("pair.Stops.label").minY - firstRowBottom >= Self.rowGap - 0.5, "one-line values: the gap holds as well")
    }
}
