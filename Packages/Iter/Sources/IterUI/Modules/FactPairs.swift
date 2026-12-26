import SwiftUI

/// Labelled values on aligned columns (DESIGN 4.6): a `caption` label over a `subheadline` semibold tabular value
/// [10 over 11 on the Mac]. Columns are equal. At least 37 [28] high. From `accessibility1` the pairs stack as rows, the
/// label leading and the value trailing. Used wherever a plain run of dot-joined facts would otherwise stand: the trip
/// header, the day title, the Costs bar, the Day pane, the Next Trip card, the Go tray, the Results foot, the Sky module in Go.
///
/// Every word is drawn whole (FactText): the columns are as many as the pairs' own text can fill, and where it cannot (a time that does not fit a quarter of the width) the
/// row takes fewer columns, and the pairs stack as rows when two do not hold them. The type is never made smaller.
///
/// A fact may carry a caption (DESIGN 2.5: "15.7 gal" under Fuel, "1 skipped" under Stops): one `footnote` line in secondary text under
/// the value, read last. A caption can be a button (`captionIsAction`, "Choose Vehicle"): it is drawn `.bordered` in place of the line,
/// calls `onCaption` with the fact's `id`, and is its own element for VoiceOver. With `onTap` the pairs are tappable (the Costs bar's push
/// Summary; the trip header's Days does, its Dates does not): each is one plain button over the whole readout, 44 [28] high at least, with
/// the kit's focus ring. A fact with no caption, and no `onTap`, is drawn and read as it always was.
public struct FactPairs: View {
    public struct Fact: Identifiable, Hashable, Sendable {
        public var id: String { label }
        public var label: String
        public var value: String
        /// A line under the value, in secondary text.
        public var caption: String?
        /// The caption is a button: `FactPairs.onCaption` is called with this fact's `id`. Without a closure it stays a line.
        public var captionIsAction: Bool
        /// What VoiceOver reads for the pair, whole, where the words differ from the figures ("Fuel, 48 dollars 64 cents, 15.7
        /// gallons", DESIGN 9). With `captionIsAction` it leaves the caption out: the button says it.
        /// nil reads label, value and a caption that is a line.
        public var spoken: String?
        /// Read only when `FactPairs.onTap` is set: false keeps this pair a plain readout among tappable ones (the trip header: Days opens
        /// Summary, Dates, Driving and Distance do not).
        public var isTappable: Bool

        public init(_ label: String, _ value: String, caption: String? = nil, captionIsAction: Bool = false, spoken: String? = nil,
                    isTappable: Bool = true) {
            self.label = label
            self.value = value
            self.caption = caption
            self.captionIsAction = captionIsAction
            self.spoken = spoken
            self.isTappable = isTappable
        }
    }

    public let facts: [Fact]
    /// How many columns a row has; more facts wrap onto further rows. nil puts every fact in one row.
    public var columns: Int?
    /// The value's colour: primary by default.
    public var valueStyle: AnyShapeStyle
    /// A caption that is a button was tapped; the fact's `id`.
    public var onCaption: ((Fact.ID) -> Void)?
    /// A pair was tapped; the fact's `id`. With one, each pair that `isTappable` is a plain button over its whole readout, and 44 [28] high
    /// at least.
    public var onTap: ((Fact.ID) -> Void)?
    /// The pairs are drawn inside a Button's label (Summary's day card). There a `Grid` kept the height of a row's first lines when a value then wrapped (a time
    /// over its zone) and the next row's labels ran into the second line (measured: the Day pane in Summary's card). Say so, and the grid is asked for its height at
    /// the width it is given (`fixedSize` on the vertical axis), which keeps the row gap. Anywhere else the pairs are the `Grid` they always were.
    public var inAButton: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    public init(_ facts: [Fact], columns: Int? = nil, valueStyle: AnyShapeStyle = AnyShapeStyle(IterText.primary),
                onCaption: ((Fact.ID) -> Void)? = nil, onTap: ((Fact.ID) -> Void)? = nil, inAButton: Bool = false) {
        self.facts = facts
        self.columns = columns
        self.valueStyle = valueStyle
        self.onCaption = onCaption
        self.onTap = onTap
        self.inAButton = inAButton
    }

    private var minHeight: CGFloat {
        #if os(macOS)
        28
        #else
        37
        #endif
    }

    /// A pair somebody can tap.
    private func isTappable(_ fact: Fact) -> Bool { onTap != nil && fact.isTappable }

    /// A pair somebody can tap is a target. Its plain neighbours keep `minHeight`; the row is as tall as its tallest cell.
    private func cellHeight(_ fact: Fact) -> CGFloat { isTappable(fact) ? max(minHeight, IterSize.hitTargetPlatform) : minHeight }

    private var hasButton: Bool { facts.contains(where: isButton) }

    /// The pairs are drawn in as many columns as their words fill, never more than asked for: a label, a value (less a trailing zone) and a
    /// caption's widest run must each fit a column whole; an action caption that the asked-for grid cannot hold stacks the pairs. Decided
    /// synchronously in layout (`ViewThatFits` + `FitGate`) with no `@State` / `onGeometryChange` pass, so a transient narrow width (such as
    /// a split-view column resize at launch) can never leave the pairs stuck stacked.
    public var body: some View {
        let n = max(columns ?? facts.count, 1)
        Group {
            if typeSize >= .accessibility1 {
                stacked
            } else if n <= 1 {
                grid(1)
            } else {
                ViewThatFits(in: .horizontal) {
                    ForEach(Array(stride(from: n, through: 2, by: -1)), id: \.self) { c in
                        FitGate(columns: c, buttonColumns: n, hasButton: hasButton) {
                            grid(c)
                            textRuler
                            if hasButton { buttonRuler }
                        }
                    }
                    stacked
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Hidden texts at the cells' own fonts, measured synchronously by `FitGate`: per pair its label, its value less a trailing zone, and
    /// each run of its caption line. Reports no probe, takes no focus and is not read.
    @ViewBuilder private var textRuler: some View {
        ZStack {
            ForEach(facts) { fact in
                Text(fact.label).font(IterFont.label).fixedSize()
                Text(FactText.zoneSplit(FactText.display(fact.value)).head).font(IterFont.value.monospacedDigit()).fixedSize()
                if let caption = lineCaption(fact) {
                    ForEach(Array(FactText.runs(FactText.display(caption)).enumerated()), id: \.offset) {
                        Text($0.element).font(IterFont.footnote).fixedSize()
                    }
                }
            }
        }
        .hidden()
        .environment(\.iterProbe, nil)
        .disabled(true)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Hidden bordered buttons whose label stacks every word of each action caption (its widest word plus the button chrome).
    @ViewBuilder private var buttonRuler: some View {
        ZStack {
            ForEach(facts) { fact in
                if isButton(fact) {
                    let words = (fact.caption ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
                    Button {} label: {
                        ZStack { ForEach(Array(words.enumerated()), id: \.offset) { Text($0.element) } }
                            .fixedSize()
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                    .fixedSize()
                }
            }
        }
        .hidden()
        .environment(\.iterProbe, nil)
        .disabled(true)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Gates a `columns`-column grid inside `ViewThatFits(in: .horizontal)` by reporting the exact minimum width at which every text run fits
    /// a column (and every action caption button fits the asked-for `buttonColumns` grid). When laid out at a concrete width, delegates directly
    /// to the grid and places the hidden rulers at zero size.
    private struct FitGate: Layout {
        let columns: Int
        let buttonColumns: Int
        let hasButton: Bool

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let content = subviews.first else { return .zero }
            if proposal.width == nil {
                let textW = subviews.count > 1 ? subviews[1].sizeThatFits(.unspecified).width : 0
                let btnW = (hasButton && subviews.count > 2) ? subviews[2].sizeThatFits(.unspecified).width : 0
                let textMin = textW > 0.5 ? CGFloat(columns) * (textW - 0.5) + CGFloat(columns - 1) * 8 : 0
                let btnMin = (hasButton && btnW > 0.5) ? CGFloat(buttonColumns) * (btnW - 0.5) + CGFloat(buttonColumns - 1) * 8 : 0
                let minW = max(textMin, btnMin)
                let h = content.sizeThatFits(ProposedViewSize(width: minW > 0 ? minW : nil, height: proposal.height)).height
                return CGSize(width: minW, height: h)
            }
            return content.sizeThatFits(proposal)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            guard let content = subviews.first else { return }
            content.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            for i in 1..<subviews.count {
                subviews[i].place(at: bounds.origin, proposal: .zero)
            }
        }
    }

    private func rows(_ n: Int) -> [[Fact]] {
        stride(from: 0, to: facts.count, by: n).map { Array(facts[$0..<min($0 + n, facts.count)]) }
    }

    private func grid(_ n: Int) -> some View {
        classicGrid(n).fixedSize(horizontal: false, vertical: true)
    }

    private func classicGrid(_ n: Int) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Array(rows(n).enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(row) { cell($0) }
                    // A short last row keeps its columns the width of the others.
                    ForEach(0..<(n - row.count), id: \.self) { _ in Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                }
            }
        }
    }

    // MARK: Captions

    /// The caption is a button: it says so, there is a caption to show and somebody to tell.
    func isButton(_ fact: Fact) -> Bool { fact.captionIsAction && fact.caption != nil && onCaption != nil }

    /// The caption drawn as a line.
    private func lineCaption(_ fact: Fact) -> String? { isButton(fact) ? nil : fact.caption }

    /// What VoiceOver reads for the pair as one element: the caller's sentence, else "label, value" and a caption that is a line last.
    /// A caption that is a button is not in it: the button reads its own title.
    func spoken(_ fact: Fact) -> String {
        fact.spoken ?? [fact.label, fact.value, lineCaption(fact)].compactMap { $0 }.joined(separator: ", ")
    }

    private func captionLine(_ text: String, for factID: Fact.ID) -> some View {
        Text(FactText.display(text)).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
            .iterProbe("pairCaption.\(factID)")
    }

    private func captionButton(_ fact: Fact, _ title: String) -> some View {
        // The title takes a second line, between its two words, where its column is too narrow for one: never cut, never broken inside a word.
        Button { onCaption?(fact.id) } label: {
            Text(title).lineLimit(2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .iterProbe("pair.\(fact.id).caption.title")
        }
            .buttonStyle(.bordered).controlSize(.large)
            .iterProbe("pair.\(fact.id).caption")
            .padding(.top, IterSpace.xs)
    }

    // MARK: Cells

    @ViewBuilder private func cell(_ fact: Fact) -> some View {
        if isButton(fact), let title = fact.caption {
            VStack(alignment: .leading, spacing: 0) {
                element(fact, lines(fact))
                captionButton(fact, title)
            }
        } else {
            element(fact, lines(fact))
        }
    }

    /// A pair's lines, from the top of the cell, tappable or not: label, value and a caption line. With no caption this is the view it has
    /// always been. The probes report where the label and the value sit, so a test can compare a tappable pair with a plain neighbour.
    private func lines(_ fact: Fact) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(fact.label).font(IterFont.label).foregroundStyle(IterText.secondary).lineLimit(1).iterProbe("pair.\(fact.id).label")
            Text(FactText.display(fact.value)).font(IterFont.value.monospacedDigit()).foregroundStyle(valueStyle)
                .fixedSize(horizontal: false, vertical: true).iterProbe("pair.\(fact.id).value")
            if let caption = lineCaption(fact) { captionLine(caption, for: fact.id) }
        }
        .frame(maxWidth: .infinity, minHeight: cellHeight(fact), alignment: .topLeading)
    }

    /// A pair as one element, read as its sentence. If it can be tapped it is a plain button over the whole of `content`, the gap between
    /// label and value included, drawn as the kit's `TimelineTap` is: `.plain`, the ring of a custom control (`IterFocusRing`, inside the
    /// label, concentric with `IterRadius.control`) in place of the system's, which a plain button does not draw, `contentShape(.rect)`,
    /// the label replaced and the button trait added. The ring shows only while focused, so a pair at rest looks as a plain one does.
    ///
    /// The target's height is the label's `minHeight`, with its content at the top (`.topLeading`): the extra height on iOS is the cell's
    /// room, below the text, and the row is as tall as its tallest cell, so a plain neighbour's text sits where the button's does.
    @ViewBuilder private func element(_ fact: Fact, _ content: some View) -> some View {
        if let onTap, isTappable(fact) {
            // No padding for the ring to stand in, as `TimelineTap` has: the columns are 8 pt apart and the ring's 2 pt clearance and 3 pt width
            // are 5 pt, so a ring that stood further out would cross the next pair's text.
            Button { onTap(fact.id) } label: {
                content.frame(minHeight: IterSize.hitTargetPlatform, alignment: .topLeading)
                    .iterFocusRing(cornerRadius: IterRadius.control)
                    .contentShape(.rect)
                    .iterProbe("pair.\(fact.id)")
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(fact))
            .accessibilityAddTraits(.isButton)
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(fact))
        }
    }

    // MARK: Stacked

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(facts) { fact in
                if fact.caption == nil {
                    element(fact, line(fact))
                } else {
                    VStack(alignment: .trailing, spacing: 0) {
                        element(fact, VStack(alignment: .trailing, spacing: 0) {
                            line(fact)
                            if let caption = lineCaption(fact) { captionLine(caption, for: fact.id).multilineTextAlignment(.trailing) }
                        })
                        if isButton(fact), let title = fact.caption { captionButton(fact, title) }
                    }
                }
            }
        }
    }

    private func line(_ fact: Fact) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(fact.label).font(IterFont.label).foregroundStyle(IterText.secondary).iterProbe("pair.\(fact.id).label")
            Spacer(minLength: 8)
            Text(FactText.display(fact.value)).font(IterFont.value.monospacedDigit()).foregroundStyle(valueStyle)
                .multilineTextAlignment(.trailing).iterProbe("pair.\(fact.id).value")
        }
    }
}
