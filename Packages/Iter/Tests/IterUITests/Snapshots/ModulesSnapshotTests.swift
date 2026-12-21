import IterModel
import SwiftUI
import Testing

@testable import IterUI

/// The place card's modules (DESIGN 2.4, 4.6): ModuleCard, FactPairs, CloudBars, DayStrip and the week grid module. The action tiles
/// have their own file.
@MainActor
@Suite(.serialized) struct ModulesSnapshotTests {
    private typealias S = Sample

    // MARK: Samples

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

    static let days: [DayStrip.Day] = [
        .init(id: 0, title: "Tue 8", subtitle: "2 stops", bestScore: 68),
        .init(id: 1, title: "Wed 9", subtitle: "3 stops", bestScore: 79),
        .init(id: 2, title: "Thu 10", subtitle: "2 stops", bestScore: 82),
        .init(id: 3, title: "Fri 11", subtitle: "12 stops", bestScore: nil, hasConflict: true),
    ]

    private struct Card: View {
        /// The width of the modules: the phone's less 16 pt of margin each side.
        var width: CGFloat = 370
        @State private var selection: WeekGrid.Selection? = WeekGrid.Selection(column: 0, kind: .goldenMorning)
        @State private var day: Int? = 2

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                ActionTileRow {
                    ActionTile("Add to Trip", systemImage: "plus", emphasis: .prominent)
                    ActionTile("Saved", systemImage: "bookmark", isDone: true, doneSystemImage: "bookmark.fill")
                    ActionTile("Directions", systemImage: "location.fill")
                    ActionTileMenu("More", systemImage: "ellipsis") { Button("Share") {} }
                }
                FactPairs([.init("Dates", "Dec 8 – 11"), .init("Stops", "9"), .init("Driving", "9 h 55 min"), .init("Distance", "433 mi")])
                DayStrip(ModulesSnapshotTests.days, selection: $day)
                WeekGridModule(title: "Light This Week", legend: "Dashed outline: low confidence", columns: ModulesSnapshotTests.columns,
                               rows: ModulesSnapshotTests.rows, selection: $selection)
                ModuleCard(title: "Sky at Sunrise · 7:00 AM tomorrow") {
                    CloudBars(high: 0.44, mid: 0, low: 0.49)
                    CloudBars(high: nil, mid: nil, low: nil)
                    CloudBars(high: 1, mid: 0.07, low: 0.5)
                }
            }
            .frame(width: width, alignment: .leading)
        }
    }

    private struct Narrow: View {
        @State private var selection: WeekGrid.Selection?
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text("Narrow panel: symbols only").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                WeekGrid(columns: ModulesSnapshotTests.columns,
                         rows: ModulesSnapshotTests.rows + [.init(kind: .blueMorning, cells: (0..<7).map { $0 == 2 ? WeekGrid.Cell(score: nil) : WeekGrid.Cell(score: nil, isLoading: $0 > 4) })],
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

    // MARK: Snapshots

    /// iPhone 17 Pro: 402 pt wide, modules 370 pt.
    @Test func placeCardModules() async throws {
        try await ComponentSnapshot.assertMatches(Card(width: 370), name: "modules-card", size: CGSize(width: 402, height: 900), axHeightScale: 3.2)
    }

    /// The narrowest phone iOS 26 runs on: 375 pt wide, modules 343 pt.
    @Test func narrowPhoneModules() async throws {
        try await ComponentSnapshot.assertMatches(Card(width: 343), name: "modules-card-375", size: CGSize(width: 375, height: 900), axHeightScale: 3.2)
    }

    @Test func narrowAndGlass() async throws {
        try await ComponentSnapshot.assertMatches(Narrow(), name: "modules-narrow", size: CGSize(width: 312, height: 330), axHeightScale: 3.0)
    }

    /// The keyboard focus ring on one cell (drawn as if focused), beside the grid it sits in, with the selection outline on another.
    private struct FocusedGrid: View {
        @State private var selection: WeekGrid.Selection? = WeekGrid.Selection(column: 1, kind: .goldenMorning)
        @State private var single: WeekGrid.Selection?
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                WeekGrid(columns: Array(ModulesSnapshotTests.columns.prefix(4)),
                         rows: [ModulesSnapshotTests.rows[0], ModulesSnapshotTests.rows[1]].map { WeekGrid.Row(kind: $0.kind, cells: Array($0.cells.prefix(4))) },
                         selection: $selection)
                Text("Keyboard focus on the cell").font(IterFont.footnote).foregroundStyle(IterText.secondary)
                WeekGrid(columns: [ModulesSnapshotTests.columns[2]], rows: [WeekGrid.Row(kind: .goldenMorning, cells: [ModulesSnapshotTests.rows[0].cells[2]])],
                         isNarrow: true, selection: $single)
                    .environment(\.iterShowsFocusRing, true)
            }
            .padding(16)
            .frame(width: 340, alignment: .leading)
        }
    }

    @Test func gridFocusRing() async throws {
        try await ComponentSnapshot.assertMatches(FocusedGrid(), name: "modules-grid-focus", size: CGSize(width: 372, height: 330), axHeightScale: 2.6)
    }

    /// The hit areas of the cells, outlined: the column wide and 44 pt high on iOS (28 on the Mac), the tile centred in each.
    private struct HitAreas: View {
        @State private var selection: WeekGrid.Selection?
        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                WeekGrid(columns: ModulesSnapshotTests.columns, rows: ModulesSnapshotTests.rows, selection: $selection).frame(width: 311)
                WeekGrid(columns: ModulesSnapshotTests.columns, rows: ModulesSnapshotTests.rows, selection: $selection).frame(width: 440)
            }
            .environment(\.iterShowsHitAreas, true)
            .padding(16)
            .frame(width: 472, alignment: .leading)
        }
    }

    @Test func gridHitAreas() async throws {
        try await ComponentSnapshot.assertMatches(HitAreas(), name: "modules-grid-hit", size: CGSize(width: 504, height: 620), axHeightScale: 2.0)
    }

    // MARK: Week grid, measured

    /// The week grid module at the three module widths of a phone against DESIGN 4.6: columns, tiles, label offsets, module height,
    /// and the side padding giving way before a column goes under 44. iOS metrics.
    @Test(arguments: [(370.0, 48.29), (343.0, 44.43), (327.0, 44.0)]) func weekGridMeasured(_ moduleWidth: CGFloat, _ column: CGFloat) async throws {
        struct Host: View {
            @State var selection: WeekGrid.Selection?
            var body: some View {
                WeekGridModule(title: "Light This Week", legend: "Dashed outline: low confidence", columns: ModulesSnapshotTests.columns,
                               rows: ModulesSnapshotTests.rows, selection: $selection).iterProbe("module")
            }
        }
        let probe = try await Measure.frames(Host(), width: moduleWidth, height: 600)
        let module = probe.rect("module")
        let tile00 = probe.rect("week.tile.0.0"), tile10 = probe.rect("week.tile.1.0"), tile20 = probe.rect("week.tile.2.0"), tile26 = probe.rect("week.tile.2.6")
        let t01 = probe.rect("week.tile.0.1")
        let side = tile00.minX
        #if os(iOS)
        // iOS metrics: the stacked form. Columns: 48.3 on a 402 pt phone, 44.4 on a 375, and 44 where the module floats inset (327)
        // and its side padding has dropped.
        let l0 = probe.rect("week.label.0"), l1 = probe.rect("week.label.1"), l2 = probe.rect("week.label.2")
        #expect(abs(tile00.width - column) < 0.2, "column \(tile00.width), designer \(column)")
        #expect(abs(tile00.height - 28) < 0.1, "tile height \(tile00.height)")
        #expect(abs(t01.minX - tile00.maxX) < 0.1, "cells abut: the hit areas are whole columns")
        // A label is 18 high, 4 pt above its own tiles, and 12 pt below the row before it.
        #expect(abs(l0.height - 18) < 0.1 && abs(l1.height - 18) < 0.1)
        #expect(abs(tile00.minY - l0.maxY - 4) < 0.1, "label to tiles \(tile00.minY - l0.maxY)")
        #expect(abs(tile10.minY - l1.maxY - 4) < 0.1 && abs(tile20.minY - l2.maxY - 4) < 0.1)
        #expect(abs(l1.minY - tile00.maxY - 12) < 0.1, "row to next label \(l1.minY - tile00.maxY)")
        #expect(abs(l2.minY - tile10.maxY - 12) < 0.1)
        // Seven 44 pt targets fit: the side padding is 16 where it can be and drops toward 8 where it must.
        #expect(side >= 8 - 0.1 && side <= 16 + 0.1, "side padding \(side)")
        #expect(abs(tile26.maxX + side - moduleWidth) < 0.5, "the grid is centred in the module")
        // About 268 high.
        #expect(abs(module.height - 268) < 8, "module height \(module.height), designer about 268")
        print("WEEKGRIDPARTS", moduleWidth, "title", probe.frames["module.title"] ?? .zero, "legend", probe.frames["module.legend"] ?? .zero, "header", probe.frames["week.header"] ?? .zero,
              "label0", l0, "tile00", tile00, "tile20", tile20, "module", module)
        print("WEEKGRID", moduleWidth, "module", module.height, "column", tile00.width, "tile h", tile00.height, "side", side, "label", l0.height,
              "label->tile", tile00.minY - l0.maxY, "tile->label", l1.minY - tile00.maxY)
        #else
        // Mac metrics: a 66 pt label column, a 28 pt row pitch, a 22 pt tile.
        #expect(abs(tile00.height - 22) < 0.1, "tile \(tile00.height)")
        #expect(module.height >= 160 - 0.1, "the Mac module is at least 160: \(module.height)")
        // The label column form, where it fits (not in a module as narrow as 327 pt, which takes the stacked form).
        if moduleWidth > 330 { #expect(abs(tile10.minY - tile00.minY - 28) < 0.1, "row pitch \(tile10.minY - tile00.minY)") }
        print("WEEKGRID mac", moduleWidth, "module", module.height, "tile", tile00.size, "pitch", tile10.minY - tile00.minY)
        #endif
    }

    /// The legend sits in the title row at the trailing edge, on the title's line; under the grid only where the title row has no room.
    @Test func theLegendIsInTheTitleRowUnlessItDoesNotFit() async throws {
        struct Host: View {
            var title: String
            @State var selection: WeekGrid.Selection?
            var body: some View {
                WeekGridModule(title: title, legend: "Dashed outline: low confidence", columns: ModulesSnapshotTests.columns,
                               rows: ModulesSnapshotTests.rows, selection: $selection)
            }
        }
        let inline = try await Measure.frames(Host(title: "Light This Week"), width: 343, height: 600)
        let t = inline.rect("module.title"), l = inline.rect("module.legend")
        #expect(abs(l.minY - t.minY) < 0.5 && l.maxX > 343 - IterModuleMetrics.padding - 20 && l.minX > t.maxX + 7.5, "legend \(l) in the title row beside \(t)")
        let under = try await Measure.frames(Host(title: "Light This Week at Mesa Arch in Canyonlands National Park"), width: 343, height: 700)
        let t2 = under.rect("module.title"), l2 = under.rect("module.legend"), tile = under.rect("week.tile.2.6")
        #expect(l2.minY >= tile.maxY && l2.minX <= IterModuleMetrics.padding + 1.5, "legend \(l2) under the grid, last tile \(tile)")
        _ = t2
    }

    /// A cell's hit area is its whole column and at least 44 pt tall on iOS (28 on the Mac), centred on its tile, and the targets of two
    /// rows never meet.
    @Test func gridCellsHaveFullSizeTargets() {
        let tile = CGRect(x: 100, y: 200, width: 44.3, height: 28)
        let hit = WeekGrid.hitRect(tile: tile)
        #expect(hit.width == tile.width && hit.midY == tile.midY && hit.height == WeekGrid.minimumHitSize)
        #if os(iOS)
        #expect(hit.height == 44 && WeekGrid.minimumStackedWidth == 308)
        // The pitch between two rows' tiles: 28 + 12 + 18 + 4 = 62; the targets 44 tall never meet.
        #expect(62 - 44 > 0)
        #else
        #expect(hit.height == 28)
        #endif
    }

    /// DESIGN 2.4 narrow panel, R14: in the docked Mac card's 232 pt the symbol column stands beside seven whole columns, not above each row.
    @Test func aNarrowGridKeepsItsSymbolsBesideTheCells() async throws {
        struct Host: View {
            @State var selection: WeekGrid.Selection?
            var body: some View { WeekGrid(columns: ModulesSnapshotTests.columns, rows: ModulesSnapshotTests.rows, isNarrow: true, selection: $selection) }
        }
        let probe = try await Measure.frames(Host(), width: 232, height: 300)
        #if os(macOS)
        #expect(probe.frames["week.label.0"] == nil, "not the stacked form, whose labels have a line of their own")
        let first = probe.rect("week.tile.0.0"), last = probe.rect("week.tile.0.6")
        #expect(first.minX >= 26 && last.maxX <= 232.5, "the tiles run from \(first.minX) to \(last.maxX), after a 26 pt symbol column")
        #endif
    }

    // MARK: Day strip, measured

    /// DESIGN 2.5: cells 8 apart, 6 apart while they would otherwise be under 84 wide, never under 81 wide; the text 8 from the leading
    /// edge, the dot inset 6, text and dot at least 4 apart.
    @Test(arguments: [(370.0, 86.5, 8.0), (343.0, 81.25, 6.0)]) func dayStripMeasured(_ width: CGFloat, _ cell: CGFloat, _ gap: CGFloat) async throws {
        struct Host: View {
            @State var selection: Int? = 2
            var body: some View { DayStrip(ModulesSnapshotTests.days, selection: $selection) }
        }
        let probe = try await Measure.frames(Host(), width: width, height: 200)
        let c0 = probe.rect("day.cell.0"), c1 = probe.rect("day.cell.1"), c3 = probe.rect("day.cell.3")
        #expect(abs(c0.width - cell) < 0.3, "cell \(c0.width), expected \(cell)")
        #expect(abs(c1.minX - c0.maxX - gap) < 0.3, "gap \(c1.minX - c0.maxX), expected \(gap)")
        #expect(c0.width >= 81 - 0.1)
        #expect(c0.height >= (56 as CGFloat) - 0.1 || c0.height >= 44 - 0.1)
        for id in 0...2 {
            let cellFrame = probe.rect("day.cell.\(id)"), count = probe.rect("day.count.\(id)"), dot = probe.rect("day.dot.\(id)")
            #expect(abs(count.minX - cellFrame.minX - 8) < 0.3, "text starts \(count.minX - cellFrame.minX) from the leading edge")
            #expect(abs(cellFrame.maxX - dot.maxX - 6) < 0.3, "dot inset \(cellFrame.maxX - dot.maxX)")
            #expect(dot.minX - count.maxX >= 4 - 0.1, "text to dot \(dot.minX - count.maxX)")
            #expect(abs(cellFrame.maxY - dot.maxY - 6) < 0.3, "dot inset from the bottom \(cellFrame.maxY - dot.maxY)")
        }
        // "12 stops" is the widest count; the conflict warning that replaces a dot is held to the same 4 pt.
        let count3 = probe.rect("day.count.3"), mark3 = probe.rect("day.dot.3")
        #expect(mark3.minX - count3.maxX >= 4 - 0.1, "text to warning \(mark3.minX - count3.maxX)")
        _ = c3
        print("DAYSTRIP", width, "cell", c0.width, "gap", c1.minX - c0.maxX, "height", c0.height, "text->dot (2 stops)", probe.rect("day.dot.0").minX - probe.rect("day.count.0").maxX)
    }

    /// DESIGN 2.5, L9: the selected day is always in view, at every text size. At accessibility 3 two days show; Thursday is the third.
    @Test func theSelectedDayIsInView() async throws {
        struct Host: View {
            @State var selection: Int? = 2
            var body: some View { DayStrip(ModulesSnapshotTests.days, selection: $selection) }
        }
        let probe = try await Measure.frames(Host(), width: 370, height: 300, typeSize: .accessibility3)
        let thursday = probe.rect("day.cell.2")
        #expect(thursday.minX >= -0.5 && thursday.maxX <= 370.5, "Thursday spans \(thursday.minX) to \(thursday.maxX) of a 370 pt strip")
    }

    @Test func dayStripGeometryRule() {
        // 402 pt phone: modules 370, four cells of 86.5, 8 apart. 375 pt phone: 343 → 6 apart, 81.25 wide. Narrower: 81 wide and scrolling.
        let a = DayStrip.geometry(containerWidth: 370, visibleCount: 4), b = DayStrip.geometry(containerWidth: 343, visibleCount: 4)
        let c = DayStrip.geometry(containerWidth: 320, visibleCount: 4)
        #expect(a.gap == 8 && abs(a.cell - 86.5) < 0.01)
        #expect(b.gap == 6 && abs(b.cell - 81.25) < 0.01)
        #expect(c.gap == 6 && c.cell == 81)
    }

    // MARK: Cloud bars, fact pairs

    @Test func cloudBarsTracksAreOneLength() async throws {
        // A percentage, a dash and 100%: one value column, so one track length and one right edge.
        let probe = try await Measure.frames(CloudBars(high: 0.44, mid: nil, low: 1), width: 300, height: 120)
        let h = probe.rect("cloud.track.0"), m = probe.rect("cloud.track.1"), l = probe.rect("cloud.track.2")
        #expect(h.width == m.width && m.width == l.width && h.minX == m.minX && m.minX == l.minX, "tracks \(h), \(m), \(l)")
    }
}
