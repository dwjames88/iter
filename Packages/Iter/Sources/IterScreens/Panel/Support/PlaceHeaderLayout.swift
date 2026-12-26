import SwiftUI
import IterUI

/// The place card's header block (DESIGN 2.4 module 1): the name beside the large chip, centred on the chip's height and wrapping to two
/// lines, then the locality with the day word under the chip at the trailing edge. A name that needs a third line puts the chip under it
/// instead, and so does a text size from `accessibility1`; the day word then follows the chip, beside it, not at the far end of a row.
/// On the Mac the name beside the chip is one line (`nameLines`): a name that does not fit in one has the chip under it, and wraps only
/// where it is wider than the whole card.
/// Subviews, in order: the name, the chip, the locality, and the day word (absent when the day is today). A layout, because only the
/// width it is given says how many lines the name needs.
struct PlaceHeaderLayout: Layout {
    var spacing: CGFloat = 12
    /// The gap under the name and chip block.
    var rowGap: CGFloat = 4
    /// From this text size the chip always goes under the name.
    var stacksChip: Bool = false
    /// The most lines the name takes beside the chip; one that needs more has the chip under it.
    var nameLines: Int = Self.platformNameLines

    static var platformNameLines: Int {
        #if os(macOS)
        1
        #else
        2
        #endif
    }

    /// The header's chip: large, and on the Mac regular, which leaves the name a line of its own in the sidebar.
    static var chipSize: ScoreChip.Size {
        #if os(macOS)
        .regular
        #else
        .large
        #endif
    }

    /// The name's font: New York on the phone and the iPad (`IterFont.name`); on the Mac the trip's own title font, SF Title 1 bold (REVIEW-12 question 1, decided: names are not New York on
    /// the Mac).
    static var nameFont: Font {
        #if os(macOS)
        TripOverviewPage.titleFont
        #else
        IterFont.name
        #endif
    }

    private struct Plan {
        var side: Bool
        var name: CGSize, chip: CGSize, locality: CGSize, day: CGSize
        var top: CGFloat
        /// How far the locality and the day word sit below the row's top, so that they share a first baseline.
        var localityY: CGFloat = 0, dayY: CGFloat = 0
        var size: CGSize
    }

    private func plan(width: CGFloat, subviews: Subviews) -> Plan {
        guard subviews.count >= 3 else { return Plan(side: false, name: .zero, chip: .zero, locality: .zero, day: .zero, top: 0, size: .zero) }
        let name = subviews[0], chip = subviews[1], locality = subviews[2]
        let day = subviews.count > 3 ? subviews[3].sizeThatFits(.unspecified) : .zero
        let chipSize = chip.sizeThatFits(.unspecified)
        let oneLine = name.sizeThatFits(.unspecified).height
        let nameSide = name.sizeThatFits(ProposedViewSize(width: max(0, width - chipSize.width - spacing), height: nil))
        // Lines = height over a one-line height (the name's line height does not change with its width).
        let lines = oneLine > 0 ? Int((nameSide.height / oneLine).rounded()) : 1
        if !stacksChip, lines <= nameLines {
            let top = max(nameSide.height, chipSize.height)
            let loc = locality.sizeThatFits(ProposedViewSize(width: max(0, width - day.width - (day.width > 0 ? spacing : 0)), height: nil))
            // The day word is smaller than the locality: the two share a first baseline, not a top.
            let localityBase = locality.dimensions(in: ProposedViewSize(loc))[.firstTextBaseline]
            let dayBase = subviews.count > 3 ? subviews[3].dimensions(in: ProposedViewSize(day))[.firstTextBaseline] : 0
            let base = max(localityBase, dayBase)
            let localityY = base - localityBase, dayY = base - dayBase
            let row = max(localityY + loc.height, dayY + day.height)
            return Plan(side: true, name: nameSide, chip: chipSize, locality: loc, day: day, top: top, localityY: localityY, dayY: dayY,
                        size: CGSize(width: width, height: top + rowGap + row))
        }
        let nameFull = name.sizeThatFits(ProposedViewSize(width: width, height: nil))
        let loc = locality.sizeThatFits(ProposedViewSize(width: width, height: nil))
        let chipRow = max(chipSize.height, day.height)
        let top = nameFull.height + 8 + chipRow
        return Plan(side: false, name: nameFull, chip: chipSize, locality: loc, day: day, top: top, size: CGSize(width: width, height: top + rowGap + loc.height))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? subviews.prefix(2).reduce(0) { $0 + $1.sizeThatFits(.unspecified).width } + spacing
        return plan(width: w, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = plan(width: bounds.width, subviews: subviews)
        guard subviews.count >= 3 else { return }
        let hasDay = subviews.count > 3
        if p.side {
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY + (p.top - p.name.height) / 2), anchor: .topLeading, proposal: ProposedViewSize(width: p.name.width, height: p.name.height))
            subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.minY + (p.top - p.chip.height) / 2), anchor: .topTrailing, proposal: ProposedViewSize(p.chip))
            let y = bounds.minY + p.top + rowGap
            subviews[2].place(at: CGPoint(x: bounds.minX, y: y + p.localityY), anchor: .topLeading, proposal: ProposedViewSize(p.locality))
            if hasDay { subviews[3].place(at: CGPoint(x: bounds.maxX, y: y + p.dayY), anchor: .topTrailing, proposal: ProposedViewSize(p.day)) }
        } else {
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: p.name.height))
            let rowY = bounds.minY + p.name.height + 8, rowH = max(p.chip.height, p.day.height)
            subviews[1].place(at: CGPoint(x: bounds.minX, y: rowY + (rowH - p.chip.height) / 2), anchor: .topLeading, proposal: ProposedViewSize(p.chip))
            if hasDay { subviews[3].place(at: CGPoint(x: bounds.minX + p.chip.width + 8, y: rowY + rowH - p.day.height), anchor: .topLeading, proposal: ProposedViewSize(p.day)) }
            subviews[2].place(at: CGPoint(x: bounds.minX, y: bounds.minY + p.top + rowGap), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: p.locality.height))
        }
    }
}
