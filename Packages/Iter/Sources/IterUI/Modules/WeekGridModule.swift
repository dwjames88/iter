import SwiftUI

/// The place card's "Light This Week" module (DESIGN 2.4 module 4): a module around a `WeekGrid`, with the legend ("Dashed outline: low
/// confidence") in the title row at the trailing edge, and under the grid only where the title row has no room for it. The module's side
/// padding gives way from 16 toward 8 when it is narrower than seven 44 pt columns need, so a column is never under 44 and nothing
/// scrolls. About 268 pt tall on a phone.
public struct WeekGridModule: View {
    public let title: String
    public let legend: String
    public let columns: [WeekGrid.Column]
    public let rows: [WeekGrid.Row]
    public var isNarrow: Bool
    @Binding public var selection: WeekGrid.Selection?

    public init(title: String, legend: String, columns: [WeekGrid.Column], rows: [WeekGrid.Row], isNarrow: Bool = false,
                selection: Binding<WeekGrid.Selection?>) {
        self.title = title
        self.legend = legend
        self.columns = columns
        self.rows = rows
        self.isNarrow = isNarrow
        self._selection = selection
    }

    /// DESIGN 2.4 module 4: about 268 pt on a phone (the content decides), at least 160 on the Mac.
    static var minHeight: CGFloat? {
        #if os(macOS)
        160
        #else
        nil
        #endif
    }

    public var body: some View {
        ModuleCard(minContentWidth: WeekGrid.minimumStackedWidth, minHeight: Self.minHeight) {
            TitleLegendLayout {
                Text(title).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary)
                    .accessibilityAddTraits(.isHeader)
                    .iterProbe("module.title")
                    .layoutValue(key: TitleLegendRoleKey.self, value: .title)
                WeekGrid(columns: columns, rows: rows, isNarrow: isNarrow, title: title, selection: $selection)
                    .layoutValue(key: TitleLegendRoleKey.self, value: .body)
                Text(legend).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                    .iterProbe("module.legend")
                    .layoutValue(key: TitleLegendRoleKey.self, value: .legend)
            }
        }
    }
}

enum TitleLegendRole: Sendable { case title, body, legend }

struct TitleLegendRoleKey: LayoutValueKey { static let defaultValue: TitleLegendRole = .body }

/// A title, a body and a legend: the legend sits in the title row at the trailing edge when title, 8 pt and legend fit the width, and
/// under the body, leading, when they do not. A layout, because only the width it is given can say which: a `ViewThatFits` around the
/// whole module would also ask the grid inside it for its own ideal width.
struct TitleLegendLayout: Layout {
    var spacing: CGFloat = 8

    private struct Parts { var title: LayoutSubview?; var body: LayoutSubview?; var legend: LayoutSubview? }

    private func parts(_ subviews: Subviews) -> Parts {
        var p = Parts()
        for s in subviews {
            switch s[TitleLegendRoleKey.self] {
            case .title: p.title = s
            case .body: p.body = s
            case .legend: p.legend = s
            }
        }
        return p
    }

    private struct Measured { var inline: Bool; var titleWidth: CGFloat; var header: CGFloat; var body: CGFloat; var legend: CGFloat; var height: CGFloat }

    /// Nothing is cut off: a title or a legend too long for its line wraps (at the largest text sizes), and the module grows.
    private func measure(_ p: Parts, width: CGFloat) -> Measured {
        let t = p.title?.sizeThatFits(.unspecified) ?? .zero, l = p.legend?.sizeThatFits(.unspecified) ?? .zero
        let inline = p.title != nil && p.legend != nil && t.width + spacing + l.width <= width
        let titleWidth = inline ? width - spacing - l.width : width
        let titleH = p.title?.sizeThatFits(ProposedViewSize(width: titleWidth, height: nil)).height ?? 0
        let header = max(titleH, inline ? l.height : 0)
        let body = p.body?.sizeThatFits(ProposedViewSize(width: width, height: nil)).height ?? 0
        let legendH = inline ? l.height : (p.legend?.sizeThatFits(ProposedViewSize(width: width, height: nil)).height ?? 0)
        var h = header
        if p.title != nil { h += spacing }
        h += body
        if !inline, p.legend != nil { h += spacing + legendH }
        return Measured(inline: inline, titleWidth: titleWidth, header: header, body: body, legend: legendH, height: h)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let p = parts(subviews)
        guard let w = proposal.width, w.isFinite else {
            let b = p.body?.sizeThatFits(.unspecified) ?? .zero
            return CGSize(width: b.width, height: measure(p, width: b.width).height)
        }
        return CGSize(width: w, height: measure(p, width: w).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = parts(subviews)
        let m = measure(p, width: bounds.width)
        var y = bounds.minY
        if let title = p.title {
            title.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: m.titleWidth, height: nil))
            if m.inline, let legend = p.legend {
                legend.place(at: CGPoint(x: bounds.maxX, y: y), anchor: .topTrailing, proposal: .unspecified)
            }
            y += m.header + spacing
        }
        p.body?.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: m.body))
        y += m.body
        if !m.inline, let legend = p.legend {
            legend.place(at: CGPoint(x: bounds.minX, y: y + spacing), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}
