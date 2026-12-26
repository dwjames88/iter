import SwiftUI

/// A tile for one action on the place card (DESIGN 4.6): the symbol over the word.
///
/// - **56 [44] high** (a minimum: it grows with the text), corner 12 [8] continuous, 8 pt apart, equal widths.
/// - Inside, centred: the symbol in `body` semibold (17 pt [13]) in a 22 pt [16] high box, 4 pt, then the label in `caption`
///   semibold (12 pt [10]), one line, never scaled down. Insets: **4 horizontal, 7 vertical**.
/// - Fills: prominent is `accent/emphasis` with an `accent/onAccent` label (white in light); normal is `.fill.tertiary` on glass
///   (`background/module` when opaque) with a primary label.
/// - States: prominent, normal, pressed (0.8 opacity), disabled (label tertiary), done ("Saved" with a filled symbol), keyboard focus
///   (the kit's focus ring), and Increase Contrast (a 1 pt ink outline on a normal tile; the prominent fill takes its HC value).
///
/// It is a content-layer fill, not glass. It is `ActionTileStyle`, not `.bordered` with `.controlSize(.large)`: that style's insets
/// cannot be reduced and push a tile past 86 pt. `ActionTileRow` lays tiles out by the rule below.
public struct ActionTile: View {
    public enum Emphasis: Sendable, Hashable { case prominent, normal }

    public let title: String
    public let systemImage: String
    public var emphasis: Emphasis
    public var isEnabled: Bool
    /// The action has been done: the symbol is the filled one and the tile reads as plain, not prominent.
    public var doneSystemImage: String?
    public var isDone: Bool
    public let action: () -> Void

    public init(_ title: String, systemImage: String, emphasis: Emphasis = .normal, isEnabled: Bool = true,
                isDone: Bool = false, doneSystemImage: String? = nil, action: @escaping () -> Void = {}) {
        self.title = title
        self.systemImage = systemImage
        self.emphasis = emphasis
        self.isEnabled = isEnabled
        self.isDone = isDone
        self.doneSystemImage = doneSystemImage
        self.action = action
    }

    private var symbol: String { isDone ? (doneSystemImage ?? systemImage) : systemImage }

    public var body: some View {
        Button(action: action) { Label(title, systemImage: symbol) }
            .buttonStyle(ActionTileStyle(isProminent: emphasis == .prominent && !isDone))
            .iterProbe("tile.\(title)")
            .focusEffectDisabled()
            .disabled(!isEnabled)
            .accessibilityLabel(title)
            .modifier(IconTileTip(title: title))
    }
}

/// A tile that opens a menu ("More"): the same tile, drawn by the same style.
public struct ActionTileMenu<Content: View>: View {
    public let title: String
    public let systemImage: String
    @ViewBuilder var content: Content

    public init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    public var body: some View {
        Menu { content } label: { Label(title, systemImage: systemImage) }
            .menuStyle(.button)
            .buttonStyle(ActionTileStyle(isProminent: false))
            .menuIndicator(.hidden)
            .iterProbe("tile.\(title)")
            .focusEffectDisabled()
            .accessibilityLabel(title)
            .modifier(IconTileTip(title: title))
    }
}

/// A tile drawn as its symbol alone (`ActionTileLayout.icon`) says its name in a tooltip.
private struct IconTileTip: ViewModifier {
    let title: String
    @Environment(\.actionTileLayout) private var layout

    @ViewBuilder func body(content: Content) -> some View {
        if layout == .icon { content.help(title) } else { content }
    }
}

/// The look of an action tile as a `ButtonStyle`, so any `Button` or `Menu` can wear it. It behaves like a system button: pressed and
/// disabled states, the keyboard focus ring (apply `.focusEffectDisabled()` to the button so the system draws none of its own), a
/// hit area of at least 44 pt on iOS (28 on the Mac), the button trait and the label's text for VoiceOver, and Increase Contrast.
public struct ActionTileStyle: ButtonStyle {
    public var isProminent: Bool

    public init(isProminent: Bool = false) { self.isProminent = isProminent }

    public func makeBody(configuration: Configuration) -> some View {
        Tile(configuration: configuration, isProminent: isProminent)
    }

    /// 56 [44] high, in the stacked layout; 44 [28] in a column of full-width rows and in the compact row.
    static func minHeight(layout: ActionTileLayout) -> CGFloat {
        #if os(macOS)
        layout == .stacked ? 44 : 28
        #else
        layout == .stacked ? 56 : 44
        #endif
    }

    static var corner: CGFloat {
        #if os(macOS)
        8
        #else
        12
        #endif
    }

    private struct Tile: View {
        let configuration: ButtonStyleConfiguration
        let isProminent: Bool

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.actionTileLayout) private var layout
        @Environment(\.iterPressedOverride) private var pressedOverride
        @Environment(\.isOnGlass) private var isOnGlass
        @Environment(\.usesOpaqueSystemFills) private var opaque
        @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
        @Environment(\.self) private var env

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: ActionTileStyle.corner, style: .continuous)
            let pressed = configuration.isPressed || pressedOverride
            let prominent = isProminent && isEnabled
            configuration.label
                .labelStyle(TileLabelStyle(layout: layout))
                .foregroundStyle(labelStyle(prominent: prominent))
                // Insets: 4 horizontal, 7 vertical. The label never wraps, shrinks or truncates.
                .padding(.horizontal, 4)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, minHeight: ActionTileStyle.minHeight(layout: layout))
                .background { fill(shape, prominent: prominent) }
                .overlay { if env.iterContrast == .increased && !prominent { shape.strokeBorder(IterTone.ink, lineWidth: IterStroke.thin) } }
                .iterFocusRing(cornerRadius: ActionTileStyle.corner)
                .opacity(pressed ? 0.8 : 1)
                .contentShape(shape)
                #if os(iOS)
                .hoverEffect(.highlight)
                #endif
        }

        private func labelStyle(prominent: Bool) -> AnyShapeStyle {
            if !isEnabled { return AnyShapeStyle(IterText.tertiary) }
            return prominent ? AnyShapeStyle(IterTone.onAccent) : AnyShapeStyle(IterText.primary)
        }

        @ViewBuilder private func fill(_ shape: RoundedRectangle, prominent: Bool) -> some View {
            if prominent {
                shape.fill(IterTone.accentEmphasis)
            } else if opaque {
                shape.fill(Color.opaqueBox)
            } else if isOnGlass && !reduceTransparency {
                shape.fill(.fill.tertiary)
            } else {
                shape.fill(IterTone.module)
            }
        }
    }
}

public extension EnvironmentValues {
    /// Draws every `ActionTileStyle` as pressed: for previews and snapshot tests, which cannot press anything. Off in the app.
    @Entry var iterPressedOverride: Bool = false
}

/// `lead` and `icon` are the two parts of `ActionTileCompactRow`: the symbol beside the word, centred, and the symbol alone.
enum ActionTileLayout: Sendable { case stacked, inline, lead, icon }

extension EnvironmentValues {
    @Entry var actionTileLayout: ActionTileLayout = .stacked
}

/// The symbol over the word in the stacked tile; beside it, in `body`, in a column of full-width rows and in the compact row's first tile;
/// alone in the compact row's others.
struct TileLabelStyle: LabelStyle {
    var layout: ActionTileLayout
    /// The symbol's box is 22 [16] high at the default size and grows with the text, so the symbols of a row never differ in height.
    #if os(macOS)
    @ScaledMetric(relativeTo: .body) private var box: CGFloat = 16
    #else
    @ScaledMetric(relativeTo: .body) private var box: CGFloat = 22
    #endif

    func makeBody(configuration: Configuration) -> some View {
        switch layout {
        case .stacked:
            VStack(spacing: 4) {
                configuration.icon.font(IterFont.body.weight(.semibold)).frame(height: box)
                configuration.title.font(IterFont.caption.weight(.semibold)).lineLimit(1).fixedSize()
            }
        case .inline:
            HStack(spacing: 8) {
                configuration.icon.font(IterFont.body.weight(.semibold)).frame(minWidth: box, minHeight: box)
                configuration.title.font(IterFont.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .lead:
            HStack(spacing: 4) {
                configuration.icon.font(IterFont.body.weight(.semibold)).frame(height: box)
                configuration.title.font(IterFont.body.weight(.semibold)).lineLimit(1).fixedSize()
            }
        case .icon:
            configuration.icon.font(IterFont.body.weight(.semibold)).frame(height: box)
        }
    }
}

/// The tiles of a card in a grid of equal cells, 8 apart. It decides the number of columns itself, from the width it is offered:
/// every tile's narrowest width is its label's width plus the two 4 pt insets (`sizeThatFits` at width 0, since the label is
/// `fixedSize()`), and the grid is **four across when four of the widest tile fit the width** and two across when they do not.
/// `columns` forces a count (one, for the column of full-width rows). Rows are as tall as their tallest tile, so tiles in a row match.
struct ActionTileGrid: Layout {
    var spacing: CGFloat = 8
    var forcedColumns: Int?
    /// The least width of a tile, where its label asks for less.
    var minTileWidth: CGFloat = 0

    private func narrowest(_ subviews: Subviews) -> CGFloat {
        max(minTileWidth, subviews.map { $0.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width }.max() ?? 0)
    }

    /// How many columns: all the tiles in one row when they fit, else two (or one with a single tile).
    private func columns(_ subviews: Subviews, width: CGFloat?) -> Int {
        if let forcedColumns { return max(1, min(forcedColumns, subviews.count)) }
        let n = subviews.count
        guard n > 1 else { return 1 }
        guard let width, width.isFinite else { return n }
        let need = narrowest(subviews) * CGFloat(n) + spacing * CGFloat(n - 1)
        return need <= width + 0.01 ? n : 2
    }

    private func cellWidth(_ subviews: Subviews, columns: Int, width: CGFloat?) -> CGFloat {
        let c = CGFloat(columns)
        if let width, width.isFinite { return (width - spacing * (c - 1)) / c }
        return narrowest(subviews)
    }

    private func rowHeights(_ subviews: Subviews, columns: Int, cell: CGFloat) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)].map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }.max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let cols = columns(subviews, width: proposal.width)
        let cell = cellWidth(subviews, columns: cols, width: proposal.width)
        let heights = rowHeights(subviews, columns: cols, cell: cell)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? (cell * CGFloat(cols) + spacing * CGFloat(cols - 1))
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let cols = columns(subviews, width: bounds.width)
        let cell = cellWidth(subviews, columns: cols, width: bounds.width)
        let heights = rowHeights(subviews, columns: cols, cell: cell)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for col in 0..<cols {
                let i = row * cols + col
                guard i < subviews.count else { break }
                subviews[i].place(at: CGPoint(x: bounds.minX + CGFloat(col) * (cell + spacing), y: y), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: cell, height: height))
            }
            y += height + spacing
        }
    }
}

/// The tiles of a card, laid out by the rule of DESIGN 4.6: **four across when the widest label fits whole in a tile's width less 8**
/// (the two 4 pt insets); otherwise two rows of two, tiles still 56 high; from `accessibility3` one column of full-width rows 44 pt or
/// taller with the symbol beside the word. At the default size "Add to Trip" is 65 pt and a tile is 86.5 pt wide on a 402 pt phone and
/// 79.75 on a 375, so four fit on both; at `xLarge` (label 74) four fit on 402 only, and from `xxLarge` (83) it is two by two everywhere.
public struct ActionTileRow<Content: View>: View {
    var minTileWidth: CGFloat
    @ViewBuilder var content: Content

    @Environment(\.dynamicTypeSize) private var typeSize

    /// `minTileWidth`: the least width of a tile, for a caller that would rather draw another row than narrower tiles (`ViewThatFits`).
    public init(minTileWidth: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.minTileWidth = minTileWidth
        self.content = content()
    }

    private var isColumn: Bool { typeSize >= .accessibility3 }

    public var body: some View {
        ActionTileGrid(forcedColumns: isColumn ? 1 : nil, minTileWidth: minTileWidth) { content }
            .environment(\.actionTileLayout, isColumn ? .inline : .stacked)
    }
}

/// The same tiles in one row where four labelled ones do not fit (the Mac's sidebar): the first keeps its word, beside its symbol, and
/// takes the width that is left; the others are their symbols alone, square, each with its name in a tooltip and for VoiceOver.
public struct ActionTileCompactRow<Lead: View, Icons: View>: View {
    @ViewBuilder var lead: Lead
    @ViewBuilder var icons: Icons

    public init(@ViewBuilder lead: () -> Lead, @ViewBuilder icons: () -> Icons) {
        self.lead = lead()
        self.icons = icons()
    }

    public var body: some View {
        ActionTileCompactLayout {
            lead.environment(\.actionTileLayout, .lead)
            icons.environment(\.actionTileLayout, .icon)
        }
    }
}

/// The row is as tall as its tallest tile; every tile after the first is a square of that height, and the first takes the rest.
struct ActionTileCompactLayout: Layout {
    var spacing: CGFloat = 8

    private func height(_ subviews: Subviews) -> CGFloat { subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0 }
    /// What the squares and the gaps before them take.
    private func iconsWidth(_ subviews: Subviews, height: CGFloat) -> CGFloat { CGFloat(max(subviews.count - 1, 0)) * (height + spacing) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let lead = subviews.first else { return .zero }
        let height = height(subviews)
        let ideal = lead.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width + iconsWidth(subviews, height: height)
        return CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? ideal, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let lead = subviews.first else { return }
        let side = bounds.height, first = max(0, bounds.width - iconsWidth(subviews, height: side))
        lead.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: first, height: side))
        for (i, icon) in subviews.dropFirst().enumerated() {
            icon.place(at: CGPoint(x: bounds.minX + first + spacing + CGFloat(i) * (side + spacing), y: bounds.minY), anchor: .topLeading,
                       proposal: ProposedViewSize(width: side, height: side))
        }
    }
}
