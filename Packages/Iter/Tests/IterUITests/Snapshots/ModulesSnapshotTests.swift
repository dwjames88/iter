import IterModel
import SwiftUI
import Testing

@testable import IterUI

/// The place card's modules (DESIGN 2.4, 4.6): ModuleCard, FactPairs, ActionTile, CloudBars, DayStrip and WeekGrid.
@MainActor
@Suite(.serialized) struct ModulesSnapshotTests {
    private typealias S = Sample

    private struct Card: View {
        /// The width of the modules: the phone's less 16 pt of margin each side.
        var width: CGFloat = 370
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
                    WeekGrid(columns: Self.columns, rows: Self.rows, title: "Light this week", selection: $selection)
                    Text("Dashed outline: low confidence.").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                }
                ModuleCard(title: "Sky at Sunrise · 7:00 AM tomorrow") {
                    CloudBars(high: 0.44, mid: 0, low: 0.49)
                    CloudBars(high: nil, mid: nil, low: nil)
                    CloudBars(high: 1, mid: 0.07, low: 0.5)
                }
            }
            .frame(width: width, alignment: .leading)
        }

        static let columns: [WeekGrid.Column] = [("Tue", "8", "Tuesday"), ("Wed", "9", "Wednesday"), ("Thu", "10", "Thursday"), ("Fri", "11", "Friday"),
                                                 ("Sat", "12", "Saturday"), ("Sun", "13", "Sunday"), ("Mon", "14", "Monday")]
            .enumerated().map { WeekGrid.Column(id: $0.offset, weekday: $0.element.0, date: $0.element.1, longWeekday: $0.element.2) }

        static func cells(_ s: [(Int, Character)]) -> [WeekGrid.Cell] {
            s.map { WeekGrid.Cell(score: $0.0, isLowConfidence: $0.1 == "L", confidence: $0.1 == "L" ? .low : ($0.1 == "M" ? .medium : .high)) }
        }
        static let rows: [WeekGrid.Row] = [
            .init(kind: .goldenMorning, cells: cells([(58, "H"), (81, "M"), (82, "M"), (75, "L"), (27, "L"), (82, "L"), (100, "L")])),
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

    /// iPhone 17 Pro: 402 pt wide, modules 370 pt.
    @Test func placeCardModules() async throws {
        try await ComponentSnapshot.assertMatches(Card(width: 370), name: "modules-card", size: CGSize(width: 402, height: 900), axHeightScale: 3.0)
    }

    /// The narrowest phone iOS 26 runs on: 375 pt wide, modules 343 pt. The week grid still has seven 44 pt columns, no sideways scroll.
    @Test func narrowPhoneModules() async throws {
        try await ComponentSnapshot.assertMatches(Card(width: 343), name: "modules-card-375", size: CGSize(width: 375, height: 900), axHeightScale: 3.0)
    }

    /// The keyboard focus ring on one cell (drawn as if focused), beside the grid it sits in, with the selection outline on another.
    private struct FocusedGrid: View {
        @State private var selection: WeekGrid.Selection? = WeekGrid.Selection(column: 1, kind: .goldenMorning)
        @State private var single: WeekGrid.Selection?
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                WeekGrid(columns: Array(Card.columns.prefix(4)), rows: [Card.rows[0], Card.rows[1]].map { WeekGrid.Row(kind: $0.kind, cells: Array($0.cells.prefix(4))) },
                         selection: $selection)
                Text("Keyboard focus on the cell").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                WeekGrid(columns: [Card.columns[2]], rows: [WeekGrid.Row(kind: .goldenMorning, cells: [Card.rows[0].cells[2]])], isNarrow: true, selection: $single)
                    .environment(\.iterShowsFocusRing, true)
            }
            .padding(16)
            .frame(width: 340, alignment: .leading)
        }
    }

    @Test func gridFocusRing() async throws {
        try await ComponentSnapshot.assertMatches(FocusedGrid(), name: "modules-grid-focus", size: CGSize(width: 372, height: 330), axHeightScale: 2.6)
    }

    /// The hit areas of the cells, outlined: 44 pt high on iOS and at least 44 wide (28 on the Mac), the tile centred in each. The phone
    /// layout at the narrowest module width, and the columns layout where it fits.
    private struct HitAreas: View {
        @State private var selection: WeekGrid.Selection?
        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                WeekGrid(columns: Card.columns, rows: Card.rows, selection: $selection).frame(width: 311)
                WeekGrid(columns: Card.columns, rows: Card.rows, selection: $selection).frame(width: 440)
            }
            .environment(\.iterShowsHitAreas, true)
            .padding(16)
            .frame(width: 472, alignment: .leading)
        }
    }

    @Test func gridHitAreas() async throws {
        try await ComponentSnapshot.assertMatches(HitAreas(), name: "modules-grid-hit", size: CGSize(width: 504, height: 560), axHeightScale: 2.0)
    }

    @Test func narrowAndGlass() async throws {
        try await ComponentSnapshot.assertMatches(Narrow(), name: "modules-narrow", size: CGSize(width: 312, height: 330), axHeightScale: 3.0)
    }

    /// A cell's hit area is at least 44 pt on iOS, 28 on the Mac, and the grid fits the narrowest phone without scrolling: seven cells of
    /// 44 pt need 308 pt, and a 375 pt phone's module has 311.
    @Test func theGridHasFullSizeTargets() throws {
        #if os(macOS)
        #expect(WeekGrid.minimumHitSize == 28)
        #else
        #expect(WeekGrid.minimumHitSize == 44)
        let narrowest: CGFloat = 375 - 2 * 16 - 2 * IterModuleMetrics.padding
        #expect(narrowest >= 7 * WeekGrid.minimumHitSize)
        #endif
        // Rendered at the narrowest module width, the grid is as tall as its rows of full-size cells need: a scrolling or squeezed layout
        // would be shorter, and one that scrolled sideways would not report the whole width.
        struct Host: View {
            @State var selection: WeekGrid.Selection?
            var body: some View { WeekGrid(columns: Card.columns, rows: Card.rows, selection: $selection).frame(width: 311) }
        }
        let renderer = ImageRenderer(content: Host().environment(\.locale, Locale(identifier: "en_US")))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == 311)
        // The module around it, as the place card builds it: title, grid, footnote, 16 pt padding.
        for width: CGFloat in [343, 370] {
            struct Module: View {
                var width: CGFloat
                @State var selection: WeekGrid.Selection?
                var body: some View {
                    ModuleCard(title: "Light This Week") {
                        WeekGrid(columns: Card.columns, rows: Card.rows, selection: $selection)
                        Text("Dashed outline: low confidence.").font(IterFont.footnote)
                    }
                    .frame(width: width)
                }
            }
            let r = ImageRenderer(content: Module(width: width).environment(\.locale, Locale(identifier: "en_US")))
            r.scale = 1
            let module = try #require(r.cgImage).height
            #if os(iOS)
            // Title, the grid (header and three rows of a 20 pt label line and a 44 pt cell), the footnote, 16 pt padding each side.
            #expect(module >= 314 - 4 && module <= 314 + 4, "the week grid module at \(width) pt is \(module) pt tall")
            #endif
        }
        #if os(macOS)
        #expect(image.height >= 3 * 28 + 24, "three rows of 28 pt cells under the weekday header: \(image.height)")
        #else
        #expect(image.height >= 3 * (44 + 20) + 24, "three rows of 44 pt cells, each under its label, below the weekday header: \(image.height)")
        #endif
    }

    @Test func actionTileMinimumHeightFollowsTheSpec() {
        #if os(macOS)
        #expect(ActionTile.minHeight == 44 && ActionTile.corner == 8)
        #else
        #expect(ActionTile.minHeight == 56 && ActionTile.corner == 12)
        #endif
    }
}
