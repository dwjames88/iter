import SwiftUI
import Testing

@testable import IterUI

/// The Mac's larger content type (values 15 semibold, labels 11; the owner's review, 24 Dec) must not break a word or cut a label at the widths the inspector
/// has: where a row no longer fits it stacks, it does not shrink, and no word is ever drawn broken. The measure is what the layout built: each label as wide as its
/// whole text, and each value at least as wide as its widest word.
@MainActor
@Suite("Fact pairs: the larger Mac type keeps its words whole")
struct FactPairsMacTypeTests {
    /// The trip header's four pairs and the Day pane's eight, as the trip screen draws them.
    private static let header: [FactPairs.Fact] = [.init("Dates", "Dec 8 – 11"), .init("Days", "4 · 3 nights"), .init("Driving", "9 h 55 min"), .init("Distance", "432.7 mi")]
    private static let day: [FactPairs.Fact] = [.init("Leave", "8:47 PM MST"), .init("Arrive about", "8:54 PM MST"), .init("Driving", "7 min"), .init("Distance", "5.1 mi"),
                                                .init("Stops", "2"), .init("Fuel", "$231.18"), .init("Lodging", "$1,148.00"), .init("Day total", "$1,379.18")]

    /// A word's width as the pairs draw a value (`IterFont.value`, semibold, tabular digits), and a label's whole width (`IterFont.label`).
    private func width(of text: String, font: Font) async throws -> CGFloat {
        let p = try await Measure.frames(Text(text).font(font).fixedSize().iterProbe("w"), width: 1_000, height: 100)
        return p.rect("w").width
    }

    private func check(_ facts: [FactPairs.Fact], columns: Int, width w: CGFloat, name: String) async throws {
        let p = try await Measure.frames(FactPairs(facts, columns: columns).padding(.horizontal, 16), width: w)
        for fact in facts {
            let label = p.rect("pair.\(fact.id).label"), value = p.rect("pair.\(fact.id).value")
            let wholeLabel = try await width(of: fact.label, font: IterFont.label)
            #expect(label.width >= wholeLabel - 0.5, "\(name) at \(w) pt: the label \"\(fact.label)\" is cut: \(label.width) of \(wholeLabel)")
            for word in fact.value.split(whereSeparator: \.isWhitespace).map(String.init) {
                let whole = try await width(of: word, font: IterFont.value.monospacedDigit())
                #expect(value.width >= whole - 0.5, "\(name) at \(w) pt: the word \"\(word)\" of \"\(fact.value)\" is broken: the value is \(value.width) wide, the word needs \(whole)")
            }
        }
    }

    // The inspector is 380 to 560 pt wide (Window2Layout.inspector). Below that, four columns of 15 pt values do not hold "$1,148.00" (77 pt): measured at 300 and 340 pt,
    // where the Day pane's money breaks inside a word. Nothing draws the pairs that narrow on the Mac (Summary's card is 375 and up).
    @Test(arguments: [CGFloat(380), 440, 520, 560]) func theHeaderPairsKeepTheirWordsWhole(width: CGFloat) async throws {
        try await check(Self.header, columns: 4, width: width, name: "header")
    }

    @Test(arguments: [CGFloat(380), 440, 520, 560]) func theDayPanesPairsKeepTheirWordsWhole(width: CGFloat) async throws {
        try await check(Self.day, columns: 4, width: width, name: "day pane")
    }

    /// At a narrow transient width (96 pt, as a split-view column briefly takes at launch) the pairs stack; at the column's 380 pt they always draw four columns.
    @Test func thePairsStackAtNarrowWidthAndKeepFourColumnsAt380() async throws {
        let narrow = try await Measure.frames(FactPairs(Self.day, columns: 4), width: 96)
        let narrowCols = Set(Self.day.map { narrow.rect("pair.\($0.id).label").minX.rounded() }).count
        #expect(narrowCols == 1, "at 96 pt the pairs stack into one column; got \(narrowCols)")
        let col380 = try await Measure.frames(FactPairs(Self.day, columns: 4).padding(.horizontal, 12), width: 380)
        let firstRowY = col380.rect("pair.Leave.label").minY
        let firstRow = Self.day.prefix(4).map { col380.rect("pair.\($0.id).label") }
        #expect(firstRow.allSatisfy { abs($0.minY - firstRowY) < 0.5 } && Set(firstRow.map { $0.minX.rounded() }).count == 4,
                "at 380 pt the first four pairs sit on one row of four columns: \(firstRow)")
    }
}
