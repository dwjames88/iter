import SwiftUI

/// A module: the card most of the place card, the trip header and Go are made of (DESIGN 4.6).
///
/// Fill `background/module`; on glass (`isOnGlass`) `.fill.tertiary`, which turns opaque under Reduce Transparency; under
/// Increase Contrast it gains a hairline. Corner `radius/module` (16 iOS, 12 Mac), a fixed content shape inside a system
/// panel. Padding 16 [12] on all four sides. Heights are minimums: nothing here has a fixed height. The title is `footnote`
/// semibold in secondary, never upper-cased.
///
/// A module whose content has a minimum width (the week grid's seven 44 pt columns: 308) passes it as `minContentWidth`: when the
/// module is narrower than that content plus its padding, the **side padding drops from 16 toward 8 first** (top and bottom keep
/// their 16), so the content keeps its size and nothing scrolls.
public struct ModuleCard<Content: View, Accessory: View>: View {
    public let title: String?
    public var minContentWidth: CGFloat?
    /// The module's least height (a module is as tall as its content, and at least this).
    public var minHeight: CGFloat?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    public init(title: String? = nil, minContentWidth: CGFloat? = nil, minHeight: CGFloat? = nil, @ViewBuilder accessory: () -> Accessory,
                @ViewBuilder content: () -> Content) {
        self.title = title
        self.minContentWidth = minContentWidth
        self.minHeight = minHeight
        self.accessory = accessory()
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if title != nil || Accessory.self != EmptyView.self {
                HStack(alignment: .firstTextBaseline) {
                    if let title { Text(title).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary).accessibilityAddTraits(.isHeader).iterProbe("module.title") }
                    Spacer(minLength: 8)
                    accessory.iterProbe("module.accessory")
                }
            }
            content
        }
        .modifier(ModulePadding(minContentWidth: minContentWidth))
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .background { ModuleBackground(corner: IterRadius.module) }
        .accessibilityElement(children: .contain)
    }
}

/// A module's padding: `module/padding` on all four sides, with the sides giving way down to 8 when the content needs the width.
struct ModulePadding: ViewModifier {
    var minContentWidth: CGFloat?

    func body(content: Content) -> some View {
        ModulePaddingLayout(vertical: IterModuleMetrics.padding, maxSide: IterModuleMetrics.padding, minSide: 8, minContentWidth: minContentWidth) { content }
    }
}

struct ModulePaddingLayout: Layout {
    var vertical: CGFloat
    var maxSide: CGFloat
    var minSide: CGFloat
    var minContentWidth: CGFloat?

    func side(forWidth width: CGFloat) -> CGFloat {
        guard let minContentWidth else { return maxSide }
        return min(maxSide, max(minSide, (width - minContentWidth) / 2))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        guard let w = proposal.width, w.isFinite else {
            let c = child.sizeThatFits(.unspecified)
            // A module with a minimum content width can give up side padding, so its ideal width counts the least it needs.
            return CGSize(width: c.width + 2 * (minContentWidth == nil ? maxSide : minSide), height: c.height + 2 * vertical)
        }
        let side = side(forWidth: w)
        let c = child.sizeThatFits(ProposedViewSize(width: w - 2 * side, height: nil))
        return CGSize(width: w, height: c.height + 2 * vertical)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        let side = side(forWidth: bounds.width)
        child.place(at: CGPoint(x: bounds.minX + side, y: bounds.minY + vertical), anchor: .topLeading,
                    proposal: ProposedViewSize(width: bounds.width - 2 * side, height: bounds.height - 2 * vertical))
    }
}

/// The module fill: `background/module`; on glass `.fill.tertiary`, opaque under Reduce Transparency; a hairline under
/// Increase Contrast. Shared by `ModuleCard` and the timeline's stop module, which has its own corner.
struct ModuleBackground: View {
    var corner: CGFloat

    @Environment(\.isOnGlass) private var isOnGlass
    @Environment(\.usesOpaqueSystemFills) private var opaque
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.self) private var env

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            if opaque { shape.fill(Color.opaqueBox) } else if isOnGlass && !reduceTransparency { shape.fill(.fill.tertiary) } else { shape.fill(IterTone.module) }
            if env.iterContrast == .increased { shape.strokeBorder(IterTone.separator, lineWidth: IterStroke.hairline) }
        }
    }
}

public extension ModuleCard where Accessory == EmptyView {
    init(title: String? = nil, minContentWidth: CGFloat? = nil, minHeight: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, minContentWidth: minContentWidth, minHeight: minHeight, accessory: { EmptyView() }, content: content)
    }
}
