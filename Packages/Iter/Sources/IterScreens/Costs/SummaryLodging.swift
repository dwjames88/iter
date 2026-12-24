import IterFeatures
import IterUI
import SwiftUI

/// Summary's Lodging (DESIGN 2.12; frame 17): one row per stay, "Lodge at Whitefish Lake · 1 night" with "$189.00" in a trailing column,
/// a stay that runs past the trip with "2 of 3 nights in this trip" under it in secondary text, an unpriced one "no price" with Add Price
/// under it (borderless, as under a drive);
/// then their total under a hairline, in the same column, which is the Costs bar's Lodging.
struct SummaryLodging: View {
    let rows: [LodgingRowValue]
    let total: String
    /// "Total, 189 dollars"; "Total, no data" for a dash.
    let totalSpoken: String
    let onAddPrice: (UUID) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ rows: [LodgingRowValue], total: String, totalSpoken: String, onAddPrice: @escaping (UUID) -> Void) {
        self.rows = rows
        self.total = total
        self.totalSpoken = totalSpoken
        self.onAddPrice = onAddPrice
    }

    var body: some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            ForEach(rows) { row($0) }
            Rectangle().fill(IterTone.separator).frame(height: IterStroke.hairline).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                Text(CostsWords.total).font(IterFont.body.weight(.semibold))
                Spacer(minLength: IterSpace.sm)
                Text(total).font(IterFont.body.weight(.semibold).monospacedDigit()).fixedSize().iterProbe("lodging.total")
            }
            .foregroundStyle(IterText.primary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(totalSpoken)
        }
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
                // The drive row's look for the same word (R12-3): borderless accent text, on its own line here,
                // so its target is simply the line made 44 [28] high.
                Button(action: action) {
                    Text(CostsWords.addPrice).font(IterFont.footnoteSemibold).foregroundStyle(IterColor.accentText)
                        .frame(minWidth: IterSize.hitTargetPlatform, minHeight: IterSize.hitTargetPlatform, alignment: .leading)
                        .iterFocusRing(cornerRadius: IterRadius.control)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .iterProbe("lodging.addPrice")
            }
        }
    }
}
