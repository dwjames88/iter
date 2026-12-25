import SwiftUI

/// The trip's days as a strip of cells (DESIGN 2.5, 4.6): "Thu 10" in `subheadline` semibold, "2 stops" in `caption`, and the
/// day's best score in a 20 [16] pt ramp dot at the bottom trailing corner. Cells are at least 56 [44] high, equal width, 8
/// apart; the strip scrolls sideways past four days. From `accessibility1` the dot is replaced by the score as text on a
/// third line ("best 82"). A warning symbol replaces the dot when the day has a conflict. Selected: the raised, lighter segment among cells on the
/// tertiary fill (the card fill, a hairline separator), as the system's segmented control marks its selected segment (no ink outline, no accent fill). Today carries a dot
/// under the date.
public struct DayStrip: View {
    public struct Day: Identifiable, Hashable, Sendable {
        public var id: Int
        /// "Thu 10".
        public var title: String
        /// "2 stops".
        public var subtitle: String
        public var bestScore: Int?
        public var hasConflict: Bool
        public var isToday: Bool

        public init(id: Int, title: String, subtitle: String, bestScore: Int?, hasConflict: Bool = false, isToday: Bool = false) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.bestScore = bestScore
            self.hasConflict = hasConflict
            self.isToday = isToday
        }
    }

    public let days: [Day]
    @Binding public var selection: Int?

    /// The id of the cell the strip is scrolled to lead with, and the strip's width.
    @State private var leading: Int?
    @State private var width: CGFloat = 0

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @Environment(\.locale) private var locale
    @Environment(\.self) private var env

    public init(_ days: [Day], selection: Binding<Int?>) {
        self.days = days
        self._selection = selection
    }

    private static var minHeight: CGFloat {
        #if os(macOS)
        44
        #else
        56
        #endif
    }
    private static var dot: CGFloat {
        #if os(macOS)
        16
        #else
        20
        #endif
    }
    private var corner: CGFloat {
        #if os(macOS)
        IterRadius.control
        #else
        IterRadius.card
        #endif
    }

    /// Cells are 8 apart, or 6 apart while they would otherwise be under 84 wide; and never under 81 wide, so a strip that cannot show
    /// `visibleCount` days at that width scrolls sideways.
    static func geometry(containerWidth: CGFloat, visibleCount: Int) -> (cell: CGFloat, gap: CGFloat) {
        let n = CGFloat(max(visibleCount, 1))
        let wide = (containerWidth - (n - 1) * 8) / n
        let gap: CGFloat = wide < 84 ? 6 : 8
        return (max(81, (containerWidth - (n - 1) * gap) / n), gap)
    }

    /// The strip's cells: four across while the text size is moderate, two across at the largest sizes.
    private var visibleCount: Int { min(days.count, typeSize >= .accessibility1 ? 2 : 4) }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.element.id) { i, day in
                    // A cell and the gap after it are one scroll target, so a day the strip leads with starts at the strip's edge.
                    HStack(spacing: 0) {
                        cell(day)
                            .containerRelativeFrame(.horizontal) { length, _ in Self.geometry(containerWidth: length, visibleCount: visibleCount).cell }
                            .iterProbe("day.cell.\(i)")
                        if i < days.count - 1 {
                            // The gap, sized from the strip's width like the cells.
                            Color.clear.frame(height: 0)
                                .containerRelativeFrame(.horizontal) { length, _ in Self.geometry(containerWidth: length, visibleCount: visibleCount).gap }
                        }
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $leading, anchor: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // The selected day is always in view, at every text size: scrolled to on open (once the strip has a width) and on a change of day.
        .onChange(of: width) { if let id = leadingToShow(selection) { leading = id } }
        .onChange(of: selection) { _, day in if let id = leadingToShow(day) { withAnimation(.smooth(duration: 0.2)) { leading = id } } }
        .accessibilityElement(children: .contain)
    }

    /// The cell the strip should lead with for `day` to show as the last of the whole cells in view (the cells are never narrower than 81, so
    /// a strip may show fewer than `visibleCount`); nil when it is in view already.
    private func leadingToShow(_ day: Int?) -> Int? {
        guard let day, width > 0, let index = days.firstIndex(where: { $0.id == day }) else { return nil }
        let g = Self.geometry(containerWidth: width, visibleCount: visibleCount)
        let whole = max(1, Int((width + g.gap) / (g.cell + g.gap) + 0.001))
        let first = leading.flatMap { id in days.firstIndex { $0.id == id } } ?? 0
        return index < first || index >= first + whole ? days[max(0, index - whole + 1)].id : nil
    }

    /// The selected cell is the raised, lighter segment: the card fill in light; in dark, where the card fill is darker than the cells around it and would read
    /// as sunken, the system's primary fill, which is lighter than their tertiary one.
    private var selectedFill: AnyShapeStyle { scheme == .dark ? AnyShapeStyle(.fill) : AnyShapeStyle(IterTone.card) }

    /// A cell: the date and the count on the left, 8 pt from the leading edge; the day's best score in a ramp dot at the bottom trailing
    /// corner, inset 6; the count and the dot never closer than 4 pt.
    private func cell(_ day: Day) -> some View {
        let selected = selection == day.id
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        return Button { selection = day.id } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(day.title).font(IterFont.subheadline.weight(.semibold)).foregroundStyle(IterText.primary).lineLimit(1)
                if day.isToday {
                    Circle().fill(IterText.primary).frame(width: 4, height: 4).accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                HStack(alignment: .center, spacing: 0) {
                    Text(day.subtitle).font(IterFont.caption).foregroundStyle(IterText.secondary).lineLimit(1).fixedSize().iterProbe("day.count.\(day.id)")
                    Spacer(minLength: 4)
                    marker(day).iterProbe("day.dot.\(day.id)")
                }
                .padding(.trailing, 6)
                .padding(.bottom, 6)
                if typeSize >= .accessibility1, let score = day.bestScore, !day.hasConflict {
                    Text(bestText(score)).font(IterFont.caption.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary)
                }
            }
            .padding(.leading, 8)
            .padding(.top, 8)
            .frame(maxWidth: .infinity, minHeight: Self.minHeight, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .background { shape.fill(selected ? selectedFill : AnyShapeStyle(.fill.tertiary)) }
            // The raised segment's edge: the kit's separator hairline, not a stroke of ink (the kit's one shadow is cut off by this strip's scroll view).
            .overlay { if selected { shape.strokeBorder(IterTone.separator, lineWidth: IterStroke.hairline) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel(day))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private func marker(_ day: Day) -> some View {
        if day.hasConflict {
            Image(systemName: "exclamationmark.triangle").font(IterFont.caption.weight(.semibold)).foregroundStyle(IterTone.warning)
        } else if let score = day.bestScore, typeSize < .accessibility1 {
            RampDot(score: score, diameter: Self.dot)
        }
    }

    private func bestText(_ score: Int) -> String {
        let n = score.formatted(.number.locale(locale))
        return String(localized: "best \(n)", bundle: .module, locale: locale, comment: "A day's best score as text, e.g. best 82")
    }

    private func accessibilityLabel(_ day: Day) -> String {
        var parts = [day.title, day.subtitle]
        if day.hasConflict { parts.append(String(localized: "conflict", bundle: .module, locale: locale, comment: "VoiceOver: a day with a schedule conflict")) }
        else if let s = day.bestScore { parts.append(bestText(s)) }
        if day.isToday { parts.append(String(localized: "today", bundle: .module, locale: locale, comment: "Day word")) }
        return parts.joined(separator: ", ")
    }
}
