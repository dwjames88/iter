import IterModel
import SwiftUI
import Testing

@testable import IterUI

/// VoiceOver reads the week grid as a table (DESIGN 9): the grid says how many rows and columns it has, each row is a group named for
/// its window, and each cell reads its column header, its row header and its value. The strings are tested here; the tree they sit in
/// is `accessibilityRepresentation` (a table of row groups of buttons), which neither the Mac nor the simulator lets a unit test read.
@MainActor
@Suite("Week grid accessibility")
struct WeekGridAccessibilityTests {
    private static let columns = ["Tue", "Wed", "Thu"].enumerated().map {
        WeekGrid.Column(id: $0.offset, weekday: $0.element, date: String(8 + $0.offset), longWeekday: ["Tuesday", "Wednesday", "Thursday"][$0.offset])
    }
    private static let rows: [WeekGrid.Row] = [
        .init(kind: .goldenMorning, cells: [.init(score: 58, confidence: .high), .init(score: 81, isLowConfidence: true, confidence: .low), .init(score: nil)]),
        .init(kind: .goldenEvening, cells: [.init(score: 36, confidence: .medium), .init(score: 78, confidence: .medium), .init(score: nil, isLoading: true)]),
    ]

    /// Each cell reads "Wednesday, golden hour, 78, medium confidence": the column header, the row header, then the value.
    @Test func everyCellReadsItsColumnRowAndValue() {
        let grid = WeekGrid(columns: Self.columns, rows: Self.rows, title: "Light this week", selection: .constant(nil))
        #expect(grid.cellLabel(Self.rows[1].cells[1], column: Self.columns[1], kind: .goldenEvening) == "Wednesday, golden hour, 78, medium confidence")
        #expect(grid.cellLabel(Self.rows[0].cells[0], column: Self.columns[0], kind: .goldenMorning) == "Tuesday, sunrise, 58, high confidence")
        #expect(grid.cellLabel(Self.rows[0].cells[2], column: Self.columns[2], kind: .goldenMorning) == "Thursday, sunrise, no forecast")
        #expect(grid.cellLabel(Self.rows[1].cells[2], column: Self.columns[2], kind: .goldenEvening) == "Thursday, golden hour, loading")
    }

    @Test func theGridIsATableOfRowsAndColumns() {
        let grid = WeekGrid(columns: Self.columns, rows: Self.rows, title: "Light this week", selection: .constant(nil))
        #expect(grid.tableLabel == "Light this week, table with 2 rows and 3 columns")
        #expect(grid.rowLabel(0, Self.rows[0]) == "Sunrise, row 1 of 2")
        #expect(grid.rowLabel(1, Self.rows[1]) == "Golden hour, row 2 of 2")
    }

}
