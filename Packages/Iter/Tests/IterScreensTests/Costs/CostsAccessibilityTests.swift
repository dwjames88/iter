import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// VoiceOver on the Costs views (DESIGN 9): every element named, each pair or row one sentence, the table a table. The sentences are
/// tested from the views' own label functions. Later views add theirs from their own files (`extension CostsAccessibilityTests`).
@MainActor
@Suite struct CostsAccessibilityTests {
    private let byLeg = StatTable(columns: StatTableSamples.byLegColumns, rows: StatTableSamples.byLeg, totals: StatTableSamples.byLegTotals)
    private let days = StatTable(columns: StatTableSamples.daysColumns, rows: [], totals: StatTableSamples.daysTotals)

    // MARK: StatTable sentences

    /// "table with 6 rows and 4 columns": five legs and the totals row.
    @Test func aStatTableIsATableWithItsSize() {
        let english = Locale(identifier: "en_US")
        #expect(byLeg.tableLabel(locale: english) == "table with 6 rows and 4 columns")
        #expect(days.tableLabel(locale: english) == "table with 1 row and 6 columns", "the one-row totals table")
    }

    /// With no sentence of its own a row reads its name, then each figure under its column's title, its caption after it: as drawn, and a
    /// dash as the app's word for no value. (The Costs views pass the foundation's sentence, with units in words: next test.)
    @Test func aRowReadsItsFiguresUnderTheirColumnTitles() {
        #expect(byLeg.rowLabel(StatTableSamples.byLeg[0]) == "1 · Great Falls → Logan Pass, Distance 175.0 mi, Drive 3 h 45 min, Fuel $17.04, 5.5 gal at $3.098")
        #expect(StatRow.unknown == "–")
        #expect(byLeg.rowLabel(StatTableSamples.byLeg[2]) == "3 · Whitefish → Libby, Distance 89.6 mi, Drive 1 h 37 min, Fuel no data, no price",
                "the unpriced leg: a dash is spoken as no data, never as a dash")
        let bare = StatRow(cells: ["Leg", "1 mi", "2 min", "$3.00"])
        #expect(byLeg.rowLabel(bare) == "Leg, Distance 1 mi, Drive 2 min, Fuel $3.00", "no caption, no trailing comma")
    }

    /// DESIGN 9: "its totals row read as 'Total'". Its first cell names the row on screen and is left out of the sentence.
    @Test func theTotalsRowIsReadAsTotal() {
        #expect(byLeg.rowLabel(StatTableSamples.byLegTotals, isTotals: true) == "Total, Distance 501.2 mi, Drive 10 h 17 min, Fuel no data, 15.7 gal")
        #expect(days.rowLabel(StatTableSamples.daysTotals, isTotals: true)
                == "Total, Distance 501.2 mi, Driving 10 h 17 min, Fuel $48.64, Lodging $189.00, Total $237.64")
        let untitled = StatTable(columns: [StatColumn(title: "Leg"), StatColumn(title: "")], rows: [], totals: nil)
        #expect(untitled.rowLabel(StatRow(cells: ["A", "1 mi"])) == "A, 1 mi", "a column with no title reads its figure alone")
    }

    /// A row's own sentence is what is read, whatever the cells say: units in words are the caller's (`LegRowValue.spoken`).
    @Test func aRowsOwnSentenceReplacesTheDefault() {
        let sentence = "Leg 1, Great Falls to Logan Pass, Distance 175.0 miles"   // the caller's, as the foundation builds it
        let row = StatRow(cells: ["1 · Great Falls → Logan Pass", "175.0 mi", "3 h 45 min", "$17.04"], spoken: sentence)
        #expect(byLeg.rowLabel(row) == sentence)
        #expect(byLeg.rowLabel(row, isTotals: true) == sentence, "the totals row's sentence is the caller's too, 'Total' included")
    }

    /// What the table announces, in order: each row, the totals row last, a button where the row can be tapped.
    @Test func aTableAnnouncesItsRowsInOrderAndTheTappableOnesAsButtons() {
        let noop: () -> Void = {}
        let rows = StatTableSamples.byLeg.enumerated().map { index, row in StatRow(cells: row.cells, caption: row.caption, onTap: index == 1 ? noop : nil) }
        let table = StatTable(columns: StatTableSamples.byLegColumns, rows: rows, totals: StatTableSamples.byLegTotals)
        let announced = table.announced
        let labels: [String] = announced.map { $0.label }
        let expected: [String] = rows.map { table.rowLabel($0) } + [table.rowLabel(StatTableSamples.byLegTotals, isTotals: true)]
        #expect(labels == expected)
        let buttons: [Bool] = announced.map { $0.tap != nil }
        let expectedButtons: [Bool] = [false, true, false, false, false, false]
        #expect(buttons == expectedButtons)
        #expect(table.announced.count == 6 && days.announced.count == 1)
    }

    // MARK: The field and the pairs

    /// The samples say what the foundation says: the field is labelled with what is priced and its value is the amount in words, from
    /// `CostsWords.priceFieldSpoken`, never a sentence written by hand. (What the field and the pairs do with them in the accessibility tree
    /// cannot be read in an offscreen unit test: see the note below.)
    @Test func theFieldSamplesSpeakTheFoundationsWords() {
        #expect(InlineValueFieldSamples.typed.spokenLabel == "Gas price" && InlineValueFieldSamples.typed.spokenValue == "3 dollars 19.9 cents per gallon")
        #expect(InlineValueFieldSamples.empty.spokenLabel == "Gas price" && InlineValueFieldSamples.empty.spokenValue == "none entered, per gallon")
        #expect(InlineValueFieldSamples.widest.spokenValue == "20 dollars per gallon")
        #expect(InlineValueFieldSamples.electricity.spokenLabel == "Electricity price" && InlineValueFieldSamples.electricity.spokenValue == "16 cents per kilowatt hour")
    }

    // The accessibility tree of a hosted SwiftUI view is not readable from a unit test, on the Mac or in the simulator (the kit's
    // `WeekGridAccessibilityTests` say so, and a run here confirmed it: a plain `Button` in an `NSHostingView` in an unshown window
    // returned no children for ten seconds). So these are proved by what is said (`FactPairsCaptionTests`: the sentence of every form of pair;
    // the tests above: the table's rows, their order, the totals row and which are buttons; the samples' words) and, for the tree itself,
    // by hand with VoiceOver: one element per pair with the button trait when tappable, the caption button its own element and spoken once,
    // the field's label and its value apart, the table's size and rows.
}
