import SwiftUI

/// A tile for one action on the place card: the symbol over the word (DESIGN 4.6). At least 56 [44] high, corner 12 [8],
/// the word in `caption` semibold. A `Button` with `.borderedProminent` (one per row) or `.bordered`, `.controlSize(.large)`
/// and a stacked label style. Disabled, and done ("Saved" with a filled symbol).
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

    /// `ActionTileRow` sets this: a column of full-width rows puts the word beside the symbol.
    @Environment(\.actionTileLayout) private var layout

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

    static var minHeight: CGFloat {
        #if os(macOS)
        44
        #else
        56
        #endif
    }

    static var corner: CGFloat {
        #if os(macOS)
        8
        #else
        12
        #endif
    }

    private var symbol: String { isDone ? (doneSystemImage ?? systemImage) : systemImage }

    public var body: some View {
        let prominent = emphasis == .prominent && !isDone
        let label = Label(title, systemImage: symbol).labelStyle(TileLabelStyle(layout: layout))
            .foregroundStyle(!isEnabled ? AnyShapeStyle(IterText.secondary) : (prominent ? AnyShapeStyle(IterTone.onAccent) : AnyShapeStyle(IterText.primary)))
        Group {
            if prominent {
                Button(action: action) { label }.buttonStyle(.borderedProminent).tint(IterTone.accentEmphasis)
            } else {
                Button(action: action) { label }.buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
        .buttonBorderShape(.roundedRectangle(radius: Self.corner))
        .disabled(!isEnabled)
        .frame(maxWidth: .infinity, minHeight: Self.minHeight)
        .accessibilityLabel(title)
    }
}

/// The symbol over the word, or beside it in a column of full-width rows.
struct TileLabelStyle: LabelStyle {
    var layout: ActionTileLayout
    /// The symbols differ in height (a plus, a bookmark); one frame keeps every word on one line across a row of tiles.
    @ScaledMetric(relativeTo: .caption) private var iconHeight: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        Group {
            switch layout {
            case .stacked:
                VStack(spacing: 4) {
                    configuration.icon.imageScale(.medium).frame(height: iconHeight)
                    configuration.title.font(IterFont.caption.weight(.semibold)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                }
            case .inline:
                HStack(spacing: 8) {
                    configuration.icon.imageScale(.medium).frame(height: iconHeight)
                    configuration.title.font(IterFont.caption.weight(.semibold))
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: ActionTile.minHeight - 12)
    }
}

enum ActionTileLayout: Sendable { case stacked, inline }

extension EnvironmentValues {
    @Entry var actionTileLayout: ActionTileLayout = .stacked
}

/// A row of equal-width children, 8 apart. Its ideal width is every child at the widest child's ideal width (at least
/// `minChildWidth`), so `ViewThatFits` can ask whether that many equal tiles fit; given more room it fills it.
struct EqualWidthRow: Layout {
    var spacing: CGFloat = 8
    var minChildWidth: CGFloat = 72

    private func childWidth(_ subviews: Subviews) -> CGFloat {
        max(subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0, minChildWidth)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let n = CGFloat(subviews.count)
        let needed = childWidth(subviews) * n + spacing * (n - 1)
        let width = proposal.width.map { max($0, needed) == $0 && $0.isFinite ? $0 : needed } ?? needed
        let each = (width - spacing * (n - 1)) / n
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: each, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let n = CGFloat(subviews.count)
        let each = (bounds.width - spacing * (n - 1)) / n
        for (i, v) in subviews.enumerated() {
            v.place(at: CGPoint(x: bounds.minX + CGFloat(i) * (each + spacing), y: bounds.minY), anchor: .topLeading,
                    proposal: ProposedViewSize(width: each, height: bounds.height))
        }
    }
}

/// The tiles of a card, laid out by the rule of the place card (DESIGN 2.4, module 2): four across while each tile is 72
/// wide or more and its word fits; else two rows of two; from `accessibility3` one column of full-width rows with the word
/// beside the symbol. Tiles are equal widths, 8 apart.
public struct ActionTileRow: View {
    public let tiles: [ActionTile]

    @Environment(\.dynamicTypeSize) private var typeSize

    public init(_ tiles: [ActionTile]) { self.tiles = tiles }

    public var body: some View {
        if typeSize >= .accessibility3 {
            VStack(spacing: 8) { ForEach(Array(tiles.enumerated()), id: \.offset) { $1 } }
                .environment(\.actionTileLayout, .inline)
        } else {
            ViewThatFits(in: .horizontal) {
                EqualWidthRow { ForEach(Array(tiles.enumerated()), id: \.offset) { $1 } }
                VStack(spacing: 8) {
                    ForEach(Array(stride(from: 0, to: tiles.count, by: 2)), id: \.self) { i in
                        EqualWidthRow { ForEach(Array(tiles[i..<min(i + 2, tiles.count)].enumerated()), id: \.offset) { $1 } }
                    }
                }
            }
        }
    }
}
