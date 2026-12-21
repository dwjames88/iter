import SwiftUI

/// A trip in a list: Home's trips, the Mac sidebar (DESIGN 4.3: "TripRow").  Named `TripRowView` because IterFeatures has a
/// `TripRow` model value.
///
/// **Phone**: at least 60 high; a 36 pt circle with the route symbol; the name in `headline`, one line, tail-shortened; dates and
/// stops in `subheadline`, one line; trailing, on the name's line, "today", "tomorrow" or the start date with its year when that is not
/// the current year ("Jan 22, 2027", `RowText.tripStart`). **Sidebar** (Mac): 44 high for the next trip, which has two lines, and 28 for
/// the rest, which have one. A `Button` with the plain style; text is `IterText` (vibrant on glass, the text tokens on an opaque ground).
/// From `accessibility1` the lines may wrap and the trailing word moves under them, so nothing is cut.
public struct TripRowView: View {
    public enum Style: Sendable, Hashable {
        case phone
        /// The Mac sidebar's next trip: two lines, 44 high.
        case sidebarNext
        /// The Mac sidebar's other trips: one line, 28 high.
        case sidebar

        public static var platform: Style {
            #if os(macOS)
            .sidebar
            #else
            .phone
            #endif
        }
    }

    public let name: String
    /// "Dec 8 – 11 · 9 stops" (phone), "Dec 8 – 11 · starts tomorrow" (sidebar, next trip). Not shown on a one-line row.
    public var detail: String?
    /// "today", "tomorrow" or the start date (`RowText.tripStart`).
    public var trailing: String?
    public var style: Style
    public var isSelected: Bool
    public let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var circleSize: CGFloat = 36

    public init(name: String, detail: String? = nil, trailing: String? = nil, style: Style = .platform, isSelected: Bool = false,
                action: @escaping () -> Void = {}) {
        self.name = name
        self.detail = detail
        self.trailing = trailing
        self.style = style
        self.isSelected = isSelected
        self.action = action
    }

    public static func minHeight(style: Style) -> CGFloat {
        switch style {
        case .phone: 60
        case .sidebarNext: 44
        case .sidebar: 28
        }
    }

    private var wraps: Bool { typeSize >= .accessibility1 }

    public var body: some View {
        Button(action: action) {
            content
                .padding(.vertical, style == .phone ? 8 : 2)
                .frame(maxWidth: .infinity, minHeight: Self.minHeight(style: style), alignment: .leading)
                .iterProbe("row")
                .background { if isSelected && style == .phone { RoundedRectangle(cornerRadius: IterRadius.card, style: .continuous).fill(IterTone.selection).padding(.horizontal, -12) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, detail, trailing].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var content: some View {
        switch style {
        case .phone:
            HStack(alignment: .center, spacing: 0) {
                routeSymbol.padding(.trailing, 12)
                VStack(alignment: .leading, spacing: 2) {
                    // The name and the trailing word share the name's line; the name is shortened, the word never.
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(name).font(IterFont.headline).foregroundStyle(IterText.primary)
                            .lineLimit(wraps ? 3 : 1).truncationMode(.tail).fixedSize(horizontal: false, vertical: wraps).iterProbe("name")
                        Spacer(minLength: 0)
                        if let trailing, !wraps { Text(trailing).font(IterFont.subheadline).foregroundStyle(IterText.secondary).lineLimit(1).fixedSize().iterProbe("trailing") }
                    }
                    if let detail {
                        Text(detail).font(IterFont.subheadline).foregroundStyle(IterText.secondary)
                            .lineLimit(wraps ? 3 : 1).truncationMode(.tail).fixedSize(horizontal: false, vertical: wraps)
                    }
                    // At the largest sizes the date moves under the text instead of beside it, so it is never dropped.
                    if wraps, let trailing { Text(trailing).font(IterFont.subheadline).foregroundStyle(IterText.secondary) }
                }
            }
        case .sidebarNext:
            HStack(alignment: .center, spacing: 0) {
                routeSymbol.padding(.trailing, 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(IterFont.headline).foregroundStyle(IterText.primary).lineLimit(1).truncationMode(.tail)
                    if let detail { Text(detail).font(IterFont.subheadline).foregroundStyle(IterText.secondary).lineLimit(1).truncationMode(.tail) }
                }
                Spacer(minLength: 4)
            }
        case .sidebar:
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                routeSymbol.padding(.trailing, 8)
                Text(name).font(IterFont.headline).foregroundStyle(IterText.primary).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                if let trailing { Text(trailing).font(IterFont.subheadline).foregroundStyle(IterText.secondary).lineLimit(1).fixedSize() }
            }
        }
    }

    @ViewBuilder private var routeSymbol: some View {
        let image = Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
        switch style {
        case .phone:
            image.font(IterFont.subheadline).foregroundStyle(IterText.primary).frame(width: circleSize, height: circleSize)
                .background(.fill.tertiary, in: .circle).accessibilityHidden(true)
        case .sidebarNext, .sidebar:
            // A sidebar's bare symbol takes 16 and the gap 8 after it, the slot every sidebar row's text starts after (DESIGN 4.3).
            image.font(IterFont.subheadline).foregroundStyle(IterText.secondary).frame(width: 16).accessibilityHidden(true)
        }
    }
}
