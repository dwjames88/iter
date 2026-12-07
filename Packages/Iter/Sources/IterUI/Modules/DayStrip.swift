import SwiftUI

/// The trip's days as a strip of cells (DESIGN 2.5, 4.6): "Thu 10" in `subheadline` semibold, "2 stops" in `caption`, and the
/// day's best score in a 20 [16] pt ramp dot at the bottom trailing corner. Cells are at least 56 [44] high, equal width, 8
/// apart; the strip scrolls sideways past four days. From `accessibility1` the dot is replaced by the score as text on a
/// third line ("best 82"). A warning symbol replaces the dot when the day has a conflict. Selected: card fill and a 1.5 pt
/// ink outline. Today carries a dot under the date.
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

    @Environment(\.dynamicTypeSize) private var typeSize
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

    /// The strip's cells: four across while the text size is moderate, two across at the largest sizes.
    private var visibleCount: Int { typeSize >= .accessibility1 ? 2 : 4 }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(days) { day in
                    cell(day)
                        .containerRelativeFrame(.horizontal, count: min(max(days.count, 1), visibleCount), spacing: 8)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .accessibilityElement(children: .contain)
    }

    private func cell(_ day: Day) -> some View {
        let selected = selection == day.id
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        return Button { selection = day.id } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(day.title).font(IterFont.subheadline.weight(.semibold)).foregroundStyle(IterText.primary).lineLimit(1)
                if day.isToday {
                    Circle().fill(IterText.primary).frame(width: 4, height: 4).accessibilityHidden(true)
                }
                Text(day.subtitle).font(IterFont.caption).foregroundStyle(IterText.secondary).lineLimit(1)
                if typeSize >= .accessibility1, let score = day.bestScore, !day.hasConflict {
                    Text(bestText(score)).font(IterFont.caption.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: Self.minHeight, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) { marker(day).padding(6) }
            .background { shape.fill(selected ? AnyShapeStyle(IterTone.card) : AnyShapeStyle(.fill.tertiary)) }
            .overlay { if selected { shape.strokeBorder(IterTone.ink, lineWidth: IterStroke.regular) } }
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
