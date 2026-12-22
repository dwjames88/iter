import IterCosts
import IterFeatures
import IterUI
import SwiftUI

/// A column of a `StatTable`. The first column names the row; every other column is figures.
struct StatColumn: Hashable, Sendable {
    /// Unique within a table: a stacked row uses it as the pair's label, and a pair's id is its label.
    var title: String
    /// nil: always shown. Otherwise the columns that have one drop as the width runs out, the lowest first (DESIGN 4.6: Driving, then Lodging).
    var dropOrder: Int?
}

/// A row of a `StatTable`: one string per column, as formatted. Nothing in the table adds, rounds or formats.
struct StatRow {
    var cells: [String]
    /// A line under a cell, per column ("5.5 gal at $3.098" under Fuel). Shorter than `cells` is fine.
    var caption: [String?] = []
    /// What VoiceOver reads for the whole row, where the words differ from the figures (units spelled out). nil reads the row as drawn,
    /// a dash as "no data".
    var spoken: String?
    /// A row that can be tapped is 44 [28] high at least.
    var onTap: (() -> Void)?

    /// The glyph a figure that is not known is drawn as; VoiceOver says "no data".
    static let unknown = CostsText.unknown

    func cell(_ column: Int) -> String { cells.indices.contains(column) ? cells[column] : "" }
    func captionText(_ column: Int) -> String? { caption.indices.contains(column) ? caption[column] : nil }
}

/// Figures in columns (DESIGN 4.6): Summary's By Leg and its totals rows. The header is `caption` in secondary text; figures are
/// `subheadline` with tabular digits, trailing; the first column leads, semibold; a hairline stands above a semibold totals row. No
/// fills, no stripes, no glass: it is content, drawn on whatever it sits in. In a narrow width the columns with a `dropOrder` go, the
/// lowest first, and the first column wraps before a figure does. From `accessibility1` each row stacks as `FactPairs`.
///
/// VoiceOver reads a table: its size, then one element per row, the row's name and each figure under its column's title; the totals
/// row is read as "Total". A row with `onTap` is a button there.
struct StatTable: View {
    var columns: [StatColumn]
    var rows: [StatRow]
    var totals: StatRow?

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale

    var body: some View {
        Group {
            if typeSize >= .accessibility1 { stacked } else { fitted }
        }
        .accessibilityRepresentation { table }
    }

    // MARK: Columns that drop

    /// The columns that can drop, in the order they do.
    var droppable: [Int] {
        columns.indices.compactMap { i in columns[i].dropOrder.map { (i, $0) } }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// The columns on show when the first `count` droppable ones are gone.
    func shown(dropping count: Int) -> [Int] {
        let dropped = Set(droppable.prefix(count))
        return columns.indices.filter { !dropped.contains($0) }
    }

    /// The first form whose columns all fit; the last, with the first column wrapping, when none does.
    private var fitted: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(0...droppable.count, id: \.self) { grid(shown(dropping: $0)) }
        }
    }

    // MARK: Drawn

    /// Cells in a row share their first baseline, so a tappable row's name and figures stay on one line whatever each cell's height.
    private func grid(_ shown: [Int]) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: IterSpace.sm, verticalSpacing: IterSpace.sm) {
            GridRow {
                ForEach(shown, id: \.self) { i in
                    place(Text(columns[i].title).font(IterFont.caption).foregroundStyle(IterText.secondary).iterProbe("stat.h.\(i)"), i)
                }
            }
            ForEach(rows.indices, id: \.self) { r in gridRow(rows[r], shown, key: "\(r)") }
            if let totals {
                Rectangle().fill(IterTone.separator).frame(height: IterStroke.hairline).iterProbe("stat.rule")
                gridRow(totals, shown, key: "t", isTotals: true)
            }
        }
    }

    private func gridRow(_ row: StatRow, _ shown: [Int], key: String, isTotals: Bool = false) -> some View {
        GridRow {
            ForEach(shown, id: \.self) { i in
                place(tapping(cell(row, i, isTotals: isTotals, probe: "stat.\(key).\(i)"), row).iterProbe("stat.\(key).\(i)"), i)
            }
        }
    }

    /// The cell's first text reports its own frame (`<probe>.text`), so a test can see the lines of a row, not only its cells.
    private func cell(_ row: StatRow, _ i: Int, isTotals: Bool, probe: String) -> some View {
        let name = i == 0
        let weight: Font.Weight = name || isTotals ? .semibold : .regular
        return VStack(alignment: name ? .leading : .trailing, spacing: 0) {
            Text(row.cell(i)).font(name ? IterFont.subheadline.weight(weight) : IterFont.subheadline.weight(weight).monospacedDigit())
                .foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true).iterProbe("\(probe).text")
            if let caption = row.captionText(i) {
                Text(caption).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The first column takes what the figures leave; a figure column is as wide as its widest cell and never wraps.
    @ViewBuilder private func place(_ view: some View, _ column: Int) -> some View {
        if column == 0 {
            view.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            view.fixedSize(horizontal: true, vertical: false).gridColumnAlignment(.trailing)
        }
    }

    /// A row with an action can be tapped in any of its cells, each tall enough to hit.
    @ViewBuilder private func tapping(_ view: some View, _ row: StatRow) -> some View {
        if let onTap = row.onTap {
            view.frame(minHeight: IterSize.hitTargetPlatform).contentShape(.rect).onTapGesture(perform: onTap)
        } else {
            view
        }
    }

    // MARK: Stacked

    private var stacked: some View {
        VStack(alignment: .leading, spacing: IterSpace.md) {
            ForEach(rows.indices, id: \.self) { stackedRow(rows[$0]) }
            if let totals {
                Rectangle().fill(IterTone.separator).frame(height: IterStroke.hairline)
                stackedRow(totals)
            }
        }
    }

    /// The row's name over its figures as `FactPairs`, each column's title the label and its caption the pair's.
    private func stackedRow(_ row: StatRow) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.xs) {
            Text(row.cell(0)).font(IterFont.subheadline.weight(.semibold)).foregroundStyle(IterText.primary)
            FactPairs(columns.indices.dropFirst().map { FactPairs.Fact(columns[$0].title, row.cell($0), caption: row.captionText($0)) })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(StackedTap(onTap: row.onTap))
    }

    // MARK: VoiceOver: a table

    /// "table with 6 rows and 4 columns": the size, counting the totals row; "1 row" for one.
    func tableLabel(locale: Locale) -> String {
        let n = rows.count + (totals == nil ? 0 : 1), m = columns.count
        let r = InflectedCount.string("row", count: n, locale: locale) {
            AttributedString(localized: "^[\(n) row](inflect: true)", locale: locale, comment: "VoiceOver: the rows of a table of figures")
        }
        let c = InflectedCount.string("column", count: m, locale: locale) {
            AttributedString(localized: "^[\(m) column](inflect: true)", locale: locale, comment: "VoiceOver: the columns of a table of figures")
        }
        return String(localized: "table with \(r) and \(c)", locale: locale, comment: "VoiceOver: a table of figures; its size")
    }

    /// The row's own sentence, else its name, then each figure under its column's title, its caption after it, a dash as "no data":
    /// "1 · Great Falls → Logan Pass, Distance 175.0 mi, Drive 3 h 45 min, Fuel $17.04, 5.5 gal at $3.098". The totals row's name is
    /// "Total", whatever its first cell says.
    func rowLabel(_ row: StatRow, isTotals: Bool = false) -> String {
        if let spoken = row.spoken { return spoken }
        let figures = columns.indices.dropFirst().map { i in
            let figure = row.cell(i) == StatRow.unknown ? CostsWords.spokenUnknown : row.cell(i)
            let head = [columns[i].title, figure].filter { !$0.isEmpty }.joined(separator: " ")
            return [head, row.captionText(i)].compactMap { $0 }.joined(separator: ", ")
        }
        return ([isTotals ? CostsWords.total : row.cell(0)] + figures).joined(separator: ", ")
    }

    /// What VoiceOver walks, in order: each row (the totals row last) with its sentence and the action it is a button for.
    var announced: [(label: String, tap: (() -> Void)?)] {
        var out = rows.map { (label: rowLabel($0), tap: $0.onTap) }
        if let totals { out.append((label: rowLabel(totals, isTotals: true), tap: totals.onTap)) }
        return out
    }

    /// What VoiceOver walks in place of the drawn cells: the table, its rows as one element each.
    private var table: some View {
        VStack {
            ForEach(announced.indices, id: \.self) { i in
                if let tap = announced[i].tap { Button(announced[i].label, action: tap) } else { Text(verbatim: announced[i].label) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tableLabel(locale: locale))
    }
}

/// A stacked row's tap: the whole row, at least as tall as a target.
private struct StackedTap: ViewModifier {
    var onTap: (() -> Void)?

    func body(content: Content) -> some View {
        if let onTap {
            content.frame(minHeight: IterSize.hitTargetPlatform, alignment: .topLeading).contentShape(.rect).onTapGesture(perform: onTap)
        } else {
            content
        }
    }
}

// MARK: - Samples

/// Montana's figures (SAMPLE-DATA section 6, DESIGN 2.12 acceptance 2 and 3) for the previews, the tests and the references. Rows hold closures, so
/// they are built on each read, not kept in a `static let` (Swift 6: a static must be `Sendable`). No sample row has a `spoken`: the Costs views
/// pass the foundation's sentence, and the tests that need one say whose it is.
enum StatTableSamples {
    /// Leg, Distance, Drive, Fuel: Drive drops first.
    static let byLegColumns = [StatColumn(title: "Leg"), StatColumn(title: CostsWords.distance), StatColumn(title: CostsWords.drive, dropOrder: 0),
                               StatColumn(title: CostsWords.fuel)]
    /// Five legs; the third has no price (DESIGN 2.12: "–" with "no price"), so the totals row's fuel is "–" too.
    static var byLeg: [StatRow] { [
        StatRow(cells: ["1 · Great Falls → Logan Pass", "175.0 mi", "3 h 45 min", "$17.04"], caption: [nil, nil, nil, "5.5 gal at $3.098"]),
        StatRow(cells: ["2 · Logan Pass → Whitefish", "58.4 mi", "1 h 29 min", "$5.58"], caption: [nil, nil, nil, "1.8 gal at $3.098"]),
        StatRow(cells: ["3 · Whitefish → Libby", "89.6 mi", "1 h 37 min", StatRow.unknown], caption: [nil, nil, nil, CostsWords.noPrice]),
        StatRow(cells: ["4 · Libby → Sandpoint", "105.3 mi", "2 h 1 min", "$10.22"], caption: [nil, nil, nil, "3.3 gal at $3.098"]),
        StatRow(cells: ["5 · Sandpoint → Spokane", "72.9 mi", "1 h 25 min", "$7.13"], caption: [nil, nil, nil, "2.3 gal at $3.098"]),
    ] }
    static var byLegTotals: StatRow {
        StatRow(cells: [CostsWords.total, "501.2 mi", "10 h 17 min", StatRow.unknown], caption: [nil, nil, nil, "15.7 gal"])
    }

    /// A name column with no title, then Distance, Driving, Fuel, Lodging, Total: Driving drops first, then Lodging.
    static let daysColumns = [StatColumn(title: ""), StatColumn(title: CostsWords.distance), StatColumn(title: CostsWords.driving, dropOrder: 0),
                              StatColumn(title: CostsWords.fuel), StatColumn(title: CostsWords.lodging, dropOrder: 1), StatColumn(title: CostsWords.total)]
    static var daysTotals: StatRow { StatRow(cells: ["Trip", "501.2 mi", "10 h 17 min", "$48.64", "$189.00", "$237.64"]) }
}

#Preview("By leg") {
    StatTable(columns: StatTableSamples.byLegColumns, rows: StatTableSamples.byLeg, totals: StatTableSamples.byLegTotals)
        .padding()
        .frame(width: 440)
}

#Preview("Totals row") {
    StatTable(columns: StatTableSamples.daysColumns, rows: [], totals: StatTableSamples.daysTotals)
        .padding()
        .frame(width: 440)
}

#Preview("Narrow: Driving drops, then Lodging") {
    VStack(alignment: .leading, spacing: IterSpace.xl) {
        StatTable(columns: StatTableSamples.daysColumns, rows: [], totals: StatTableSamples.daysTotals).frame(width: 343)
        StatTable(columns: StatTableSamples.daysColumns, rows: [], totals: StatTableSamples.daysTotals).frame(width: 280)
    }
    .padding()
}

#Preview("Tappable rows, text size") {
    StatTable(columns: StatTableSamples.byLegColumns,
              rows: StatTableSamples.byLeg.map { StatRow(cells: $0.cells, caption: $0.caption, onTap: {}) },
              totals: StatTableSamples.byLegTotals)
        .padding()
        .frame(width: 440)
        .environment(\.dynamicTypeSize, .accessibility1)
}
