import SwiftUI

/// The place card's header row (DESIGN 2.4 module 1): the name beside the large chip, centred on the chip's height, wrapping to two lines;
/// a name that needs a third line puts the chip under it instead, and so does a text size from `accessibility1`. Two subviews: the name,
/// then the chip. A layout, because only the width it is given says how many lines the name needs.
struct PlaceHeaderLayout: Layout {
    var spacing: CGFloat = 12
    /// From this text size the chip always goes under the name.
    var stacksChip: Bool = false

    private struct Plan { var side: Bool; var name: CGSize; var chip: CGSize; var size: CGSize }

    private func plan(width: CGFloat, subviews: Subviews) -> Plan {
        guard subviews.count == 2 else { return Plan(side: false, name: .zero, chip: .zero, size: .zero) }
        let name = subviews[0], chip = subviews[1]
        let chipSize = chip.sizeThatFits(.unspecified)
        let oneLine = name.sizeThatFits(.unspecified).height
        let nameWidth = max(0, width - chipSize.width - spacing)
        let nameSide = name.sizeThatFits(ProposedViewSize(width: nameWidth, height: nil))
        // Lines = height over a one-line height (the name's line height does not change with its width).
        let lines = oneLine > 0 ? Int((nameSide.height / oneLine).rounded()) : 1
        if !stacksChip, lines <= 2 {
            return Plan(side: true, name: nameSide, chip: chipSize, size: CGSize(width: width, height: max(nameSide.height, chipSize.height)))
        }
        let nameFull = name.sizeThatFits(ProposedViewSize(width: width, height: nil))
        return Plan(side: false, name: nameFull, chip: chipSize, size: CGSize(width: width, height: nameFull.height + 8 + chipSize.height))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width } + spacing
        return plan(width: w, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = plan(width: bounds.width, subviews: subviews)
        guard subviews.count == 2 else { return }
        if p.side {
            let h = p.size.height
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY + (h - p.name.height) / 2), anchor: .topLeading,
                              proposal: ProposedViewSize(width: p.name.width, height: p.name.height))
            subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.minY + (h - p.chip.height) / 2), anchor: .topTrailing, proposal: ProposedViewSize(p.chip))
        } else {
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: p.name.height))
            subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + p.name.height + 8), anchor: .topLeading, proposal: ProposedViewSize(p.chip))
        }
    }
}
