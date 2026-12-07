import IterModel
import SwiftUI
import Testing

@testable import IterUI

/// The place card's modules (DESIGN 2.4, 4.6): ModuleCard, FactPairs, ActionTile, CloudBars, DayStrip and WeekGrid.
@MainActor
@Suite(.serialized) struct ModulesSnapshotTests {
    private typealias S = Sample

    private struct Card: View {
        @State private var selection: WeekGrid.Selection? = WeekGrid.Selection(column: 0, kind: .goldenMorning)
        @State private var day: Int? = 2

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                ActionTileRow([
                    ActionTile("Add to Trip", systemImage: "plus", emphasis: .prominent),
                    ActionTile("Saved", systemImage: "bookmark", isDone: true, doneSystemImage: "bookmark.fill"),
                    ActionTile("Directions", systemImage: "location.fill"),
                    ActionTile("More", systemImage: "ellipsis", isEnabled: false),
                ])
                FactPairs([.init("Dates", "Dec 8 – 11"), .init("Stops", "9"), .init("Driving", "9 h 55 min"), .init("Distance", "433 mi")])
                DayStrip([
                    .init(id: 0, title: "Tue 8", subtitle: "2 stops", bestScore: 68),
                    .init(id: 1, title: "Wed 9", subtitle: "3 stops", bestScore: 79),
                    .init(id: 2, title: "Thu 10", subtitle: "2 stops", bestScore: 82),
                    .init(id: 3, title: "Fri 11", subtitle: "2 stops", bestScore: nil, hasConflict: true),
                ], selection: $day)
                ModuleCard(title: "Light This Week") {
                    WeekGrid(columns: Self.columns, rows: Self.rows, selection: $selection)
                    Text("Dashed outline: low confidence.").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                }
                ModuleCard(title: "Sky at Sunrise · 7:00 AM tomorrow") {
                    CloudBars(high: 0.44, mid: 0, low: 0.49)
                    CloudBars(high: nil, mid: nil, low: nil)
                }
            }
            .frame(width: 370, alignment: .leading)
        }

        static let columns: [WeekGrid.Column] = [("Tue", "8", "Tuesday"), ("Wed", "9", "Wednesday"), ("Thu", "10", "Thursday"), ("Fri", "11", "Friday"),
                                                 ("Sat", "12", "Saturday"), ("Sun", "13", "Sunday"), ("Mon", "14", "Monday")]
            .enumerated().map { WeekGrid.Column(id: $0.offset, weekday: $0.element.0, date: $0.element.1, longWeekday: $0.element.2) }

        static func cells(_ s: [(Int, Character)]) -> [WeekGrid.Cell] {
            s.map { WeekGrid.Cell(score: $0.0, isLowConfidence: $0.1 == "L", confidence: $0.1 == "L" ? .low : ($0.1 == "M" ? .medium : .high)) }
        }
        static let rows: [WeekGrid.Row] = [
            .init(kind: .goldenMorning, cells: cells([(58, "H"), (81, "M"), (82, "M"), (75, "L"), (27, "L"), (82, "L"), (83, "L")])),
            .init(kind: .goldenEvening, cells: cells([(36, "H"), (78, "M"), (75, "M"), (74, "L"), (43, "L"), (71, "L"), (81, "L")])),
            .init(kind: .night, cells: cells([(28, "H"), (34, "M"), (41, "L"), (33, "L"), (61, "L"), (36, "L"), (34, "L")])),
        ]
    }

    private struct Narrow: View {
        @State private var selection: WeekGrid.Selection?
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text("Narrow panel: symbols only").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                WeekGrid(columns: Card.columns, rows: Card.rows + [.init(kind: .blueMorning, cells: (0..<7).map { $0 == 2 ? WeekGrid.Cell(score: nil) : WeekGrid.Cell(score: nil, isLoading: $0 > 4) })],
                         isNarrow: true, selection: $selection)
                Text("On glass").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                ModuleCard(title: "Sun and Moon") {
                    FactPairs([.init("Sunrise", "7:24\u{202F}AM"), .init("Sunset", "4:58\u{202F}PM"), .init("Moon", "0%, new")])
                }
                .environment(\.isOnGlass, true)
            }
            .padding(12)
            .frame(width: 280, alignment: .leading)
        }
    }

    @Test func placeCardModules() async throws {
        try await ComponentSnapshot.assertMatches(Card(), name: "modules-card", size: CGSize(width: 402, height: 780), axHeightScale: 3.4)
    }

    @Test func narrowAndGlass() async throws {
        try await ComponentSnapshot.assertMatches(Narrow(), name: "modules-narrow", size: CGSize(width: 312, height: 330), axHeightScale: 3.0)
    }

    @Test func actionTileMinimumHeightFollowsTheSpec() {
        #if os(macOS)
        #expect(ActionTile.minHeight == 44 && ActionTile.corner == 8)
        #else
        #expect(ActionTile.minHeight == 56 && ActionTile.corner == 12)
        #endif
    }
}
