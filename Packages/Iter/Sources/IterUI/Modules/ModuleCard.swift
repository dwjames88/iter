import SwiftUI

/// A module: the card most of the place card, the trip header and Go are made of (DESIGN 4.6).
///
/// Fill `background/module`; on glass (`isOnGlass`) `.fill.tertiary`, which turns opaque under Reduce Transparency; under
/// Increase Contrast it gains a hairline. Corner `radius/module` (16 iOS, 12 Mac), a fixed content shape inside a system
/// panel. Padding 16 [12] on all four sides. Heights are minimums: nothing here has a fixed height. The title is `footnote`
/// semibold in secondary, never upper-cased.
public struct ModuleCard<Content: View, Accessory: View>: View {
    public let title: String?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    public init(title: String? = nil, @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
        self.title = title
        self.accessory = accessory()
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if title != nil || Accessory.self != EmptyView.self {
                HStack(alignment: .firstTextBaseline) {
                    if let title { Text(title).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary).accessibilityAddTraits(.isHeader) }
                    Spacer(minLength: 8)
                    accessory
                }
            }
            content
        }
        .padding(IterModuleMetrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { ModuleBackground(corner: IterRadius.module) }
        .accessibilityElement(children: .contain)
    }
}

/// The module fill: `background/module`; on glass `.fill.tertiary`, opaque under Reduce Transparency; a hairline under
/// Increase Contrast. Shared by `ModuleCard` and the timeline's stop module, which has its own corner.
struct ModuleBackground: View {
    var corner: CGFloat

    @Environment(\.isOnGlass) private var isOnGlass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.self) private var env

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            if isOnGlass && !reduceTransparency { shape.fill(.fill.tertiary) } else { shape.fill(IterTone.module) }
            if env.iterContrast == .increased { shape.strokeBorder(IterTone.separator, lineWidth: IterStroke.hairline) }
        }
    }
}

public extension ModuleCard where Accessory == EmptyView {
    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, accessory: { EmptyView() }, content: content)
    }
}
