import SwiftUI

/// Labelled values on aligned columns (DESIGN 4.6): a `caption` label over a `subheadline` semibold tabular value
/// [10 over 11 on the Mac]. Columns are equal. At least 37 [28] high. From `accessibility1` the pairs stack as rows, the
/// label leading and the value trailing. Used wherever a plain run of dot-joined facts would otherwise stand: the trip
/// header, the day title, the Costs bar, the Day pane, the Next Trip card, the Go tray, the Results foot, the Sky module in Go.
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

    @Environment(\.dynamicTypeSize) private var typeSize

    /// What the hidden grid measured of an action caption: its text, the width its title was given and the widest word of it in the button's own font.
    private struct CaptionFit: Equatable {
        var text = ""
        var title: CGFloat = 0
        var word: CGFloat = 0
    }
    @State private var fits: [Fact.ID: CaptionFit] = [:]

    public init(_ facts: [Fact], columns: Int? = nil, valueStyle: AnyShapeStyle = AnyShapeStyle(IterText.primary),
                onCaption: ((Fact.ID) -> Void)? = nil, onTap: ((Fact.ID) -> Void)? = nil) {
        self.facts = facts
        self.columns = columns
        self.valueStyle = valueStyle
        self.onCaption = onCaption
        self.onTap = onTap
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

    /// An action caption whose longest word its column cannot draw whole on one line at this width and text size (the grid's own button measured it:
    /// the title was given less width than its widest word).
    private var columnsCannotHoldAWord: Bool {
        facts.contains { fact in
            guard isButton(fact), let fit = fits[fact.id], fit.text == fact.caption else { return false }
            return fit.title > 0 && fit.word > 0 && fit.title < fit.word - 0.5
        }
    }

    /// The pairs are a grid of columns; from `accessibility1`, and wherever the grid's button cannot hold its longest word whole (measured, not guessed from the
    /// text size: the grid is used when it fits, the stacked rows when it does not), they are rows, the label leading and the value trailing.
    public var body: some View {
        Group {
            if typeSize >= .accessibility1 || columnsCannotHoldAWord { stacked } else { grid(measuring: false) }
        }
        .background(alignment: .topLeading) { measuringGrid }
        .accessibilityElement(children: .contain)
    }

    /// The grid again, hidden and 0 high, only where a caption is a button: it is laid out at the width and text size the visible form has, whichever form that is,
    /// so what it measures does not depend on which form is showing (no flip back and forth). It reports no frame, takes no focus and is not read.
    @ViewBuilder private var measuringGrid: some View {
        if typeSize < .accessibility1, facts.contains(where: isButton) {
            grid(measuring: true)
                .frame(height: 0, alignment: .top)
                .hidden()
                .environment(\.iterProbe, nil)
                .disabled(true)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func record(_ fact: Fact, title: CGFloat? = nil, word: CGFloat? = nil) {
        var fit = fits[fact.id] ?? CaptionFit()
        if fit.text != fact.caption { fit = CaptionFit(text: fact.caption ?? "") }
        if let title { fit.title = title }
        if let word { fit.word = word }
        if fits[fact.id] != fit { fits[fact.id] = fit }
    }

    private var rows: [[Fact]] {
        let n = max(columns ?? facts.count, 1)
        return stride(from: 0, to: facts.count, by: n).map { Array(facts[$0..<min($0 + n, facts.count)]) }
    }

    private func grid(measuring: Bool) -> some View {
        let n = max(columns ?? facts.count, 1)
        return Grid(alignment: .topLeading, horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(row) { cell($0, measuring: measuring) }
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

    private func captionLine(_ text: String) -> some View {
        Text(text).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func captionButton(_ fact: Fact, _ title: String, measuring: Bool = false) -> some View {
        // The title takes a second line, between its words, where its column is too narrow for one. Where the column cannot hold even its longest word the grid is
        // not used (`columnsCannotHoldAWord`): the hidden grid measures the title's width against its widest word, in the button's own font.
        let words = title.split(whereSeparator: \.isWhitespace).map(String.init)
        return Button { onCaption?(fact.id) } label: {
            Text(title).lineLimit(2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .iterProbe("pair.\(fact.id).caption.title")
                .background(alignment: .leading) {
                    if measuring {
                        ZStack(alignment: .leading) { ForEach(words, id: \.self) { Text($0).fixedSize() } }
                            .hidden()
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { record(fact, word: $0) }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if measuring { record(fact, title: $0) } }
        }
            .buttonStyle(.bordered).controlSize(.large)
            .iterProbe("pair.\(fact.id).caption")
            .padding(.top, IterSpace.xs)
    }

    // MARK: Cells

    @ViewBuilder private func cell(_ fact: Fact, measuring: Bool = false) -> some View {
        if isButton(fact), let title = fact.caption {
            VStack(alignment: .leading, spacing: 0) {
                element(fact, lines(fact))
                captionButton(fact, title, measuring: measuring)
            }
        } else {
            element(fact, lines(fact))
        }
    }

    /// A pair's lines, from the top of the cell, tappable or not: label, value and a caption line. With no caption this is the view it has
    /// always been. The probes report where the label and the value sit, so a test can compare a tappable pair with a plain neighbour.
    private func lines(_ fact: Fact) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(fact.label).font(IterFont.caption).foregroundStyle(IterText.secondary).lineLimit(1).iterProbe("pair.\(fact.id).label")
            Text(fact.value).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(valueStyle)
                .fixedSize(horizontal: false, vertical: true).iterProbe("pair.\(fact.id).value")
            if let caption = lineCaption(fact) { captionLine(caption) }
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
                            if let caption = lineCaption(fact) { captionLine(caption).multilineTextAlignment(.trailing) }
                        })
                        if isButton(fact), let title = fact.caption { captionButton(fact, title) }
                    }
                }
            }
        }
    }

    private func line(_ fact: Fact) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(fact.label).font(IterFont.caption).foregroundStyle(IterText.secondary)
            Spacer(minLength: 8)
            Text(fact.value).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(valueStyle)
                .multilineTextAlignment(.trailing)
        }
    }
}
