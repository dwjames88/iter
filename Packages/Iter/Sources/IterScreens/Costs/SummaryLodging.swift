import IterFeatures
import IterUI
import SwiftUI

/// Summary's Lodging (DESIGN 2.12; frame 17): one row per stay, "Lodge at Whitefish Lake · 1 night" with "$189.00" in a trailing column,
/// a stay that runs past the trip with "2 of 3 nights in this trip" under it in secondary text, an unpriced one "no price" with Add Price
/// under it (borderless, as under a drive);
/// then their total under a hairline, in the same column, which is the Costs bar's Lodging.
/// The Mac's trip overview asks for one row per stay (`oneRow`): "Lodge at Whitefish Lake" with "1 night" in secondary text beside it, and the amount or Add Price trailing; the total only when known.
struct SummaryLodging: View {
    let rows: [LodgingRowValue]
    let total: String
    /// "Total, 189 dollars"; "Total, no data" for a dash.
    let totalSpoken: String
    let onAddPrice: (UUID) -> Void
    let oneRow: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ rows: [LodgingRowValue], total: String, totalSpoken: String, oneRow: Bool = false, onAddPrice: @escaping (UUID) -> Void) {
        self.rows = rows
        self.total = total
        self.totalSpoken = totalSpoken
        self.onAddPrice = onAddPrice
        self.oneRow = oneRow
    }

    var body: some View {
        VStack(alignment: .leading, spacing: oneRow ? 0 : IterSpace.sm) {
            ForEach(rows) { if oneRow { singleRow($0) } else { row($0) } }
            if showsTotal {
                if oneRow {
                    Divider().padding(.vertical, IterSpace.xs)   // the day rows' own: a hairline half a point high is lost here on a display of one pixel to the point
                } else {
                    Rectangle().fill(SeparatorFill()).frame(height: IterStroke.hairline).accessibilityHidden(true)
                }
                HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                    Text(CostsWords.total).font(IterFont.body.weight(.semibold))
                    Spacer(minLength: IterSpace.sm)
                    Text(total).font(IterFont.body.weight(.semibold).monospacedDigit()).fixedSize().iterProbe("lodging.total")
                }
                .foregroundStyle(IterText.primary)
                .frame(minHeight: oneRow ? IterSize.hitTargetPlatform : nil)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(totalSpoken)
            }
        }
    }

    /// The overview leaves out a total that is not known; everywhere else it is the model's dash.
    var showsTotal: Bool { !oneRow || total != StatRow.unknown }

    /// The stay's name and its nights, apart: the model's line is the two joined by " · ", the nights last (a name may hold a dot of its own).
    static func nameAndNights(_ row: LodgingRowValue) -> (name: String, nights: String?) {
        guard let dot = row.line.range(of: " · ", options: .backwards) else { return (row.line, nil) }
        return (String(row.line[..<dot.lowerBound]), String(row.line[dot.upperBound...]))
    }

    /// The overview's stay: one row a target high, its amount or its Add Price on the trailing edge the Total stands on; a stay that runs past the trip keeps its note under it.
    private func singleRow(_ row: LodgingRowValue) -> some View {
        let text = Self.nameAndNights(row)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                    Text(text.name).font(IterFont.body).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true).iterProbe("lodging.name")
                    if let nights = text.nights { Text(nights).font(IterFont.subheadline).foregroundStyle(IterText.secondary).fixedSize().iterProbe("lodging.nights") }
                    Spacer(minLength: 0)
                    if !row.showsAddPrice { amountText(row) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.spoken)
                if let action = addPrice(for: row) { addPriceButton(action, alignment: .trailing) }
            }
            .frame(minHeight: IterSize.hitTargetPlatform)
            if let note = row.note {
                Text(note).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
            }
        }
        .iterProbe("lodging.row")
    }

    /// Borderless accent text in a target 44 [28] high: the drive row's look for the same word (R12-3), and in the overview's row the look of Choose Vehicle in the box above it, `body` in its
    /// regular weight, the two being actions of one rank.
    private func addPriceButton(_ action: @escaping () -> Void, alignment: Alignment) -> some View {
        Button(action: action) {
            Text(CostsWords.addPrice).font(oneRow ? IterFont.body : IterFont.footnoteSemibold).foregroundStyle(IterColor.accentText)
                .frame(minWidth: IterSize.hitTargetPlatform, minHeight: IterSize.hitTargetPlatform, alignment: alignment)
                .iterFocusRing(cornerRadius: IterRadius.control)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .iterProbe("lodging.addPrice")
    }

    /// An unpriced stay's Add Price, for that stay; nil for a priced one.
    func addPrice(for row: LodgingRowValue) -> (() -> Void)? {
        row.showsAddPrice ? { onAddPrice(row.stopID) } : nil
    }

    private func lineText(_ row: LodgingRowValue) -> some View {
        Text(row.line).font(IterFont.body).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true).iterProbe("lodging.line")
    }

    private func amountText(_ row: LodgingRowValue) -> some View {
        Text(row.amount).font(IterFont.body.monospacedDigit()).foregroundStyle(IterText.primary).fixedSize().iterProbe("lodging.amount")
    }

    /// The stay's line leading and its amount trailing, in the column the Total stands in, so the stays add up to it by eye (frame 17);
    /// its note under the line; one element read as the model's sentence. An unpriced stay draws the model's whole sentence instead, "… ·
    /// 1 night · no price", and no amount (R4: a dash would say no data); Add Price under it.
    private func row(_ row: LodgingRowValue) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            VStack(alignment: .leading, spacing: 0) {
                if row.showsAddPrice {
                    Text(row.title).font(IterFont.body).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true)
                        .iterProbe("lodging.sentence")
                } else if typeSize.isAccessibilitySize {
                    // R6 (RULINGS-REVIEW-9): from accessibility1 the amount goes under its line, still in the Total's column.
                    VStack(alignment: .leading, spacing: IterSpace.xs) {
                        lineText(row)
                        amountText(row).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                        lineText(row)
                        Spacer(minLength: IterSpace.sm)
                        amountText(row)
                    }
                }
                if let note = row.note {
                    Text(note).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.spoken)
            if let action = addPrice(for: row) {
                addPriceButton(action, alignment: .leading)   // on its own line here, so its target is simply the line made that high
            }
        }
    }
}
