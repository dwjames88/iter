import IterCosts
import IterFeatures
import IterUI
import SwiftUI

/// A value that is also an input, beside the figure it changes (DESIGN 4.6): its label, a system `TextField` in a `.fill.tertiary` rounded
/// rectangle with a hairline edge showing "$3.098" (or the prompt "Add"), the unit after it in secondary text. It always looks like a
/// field, empty or not, and always says what it edits; there is no pencil and no mode to find.
///
/// A tap focuses it with the text selected. It commits when it loses focus, on Return, on the keyboard's Done (iOS, `.decimalPad`) and when
/// it goes off screen; Esc puts the old text back and leaves focus where it is. What a value is worth is the model's to say: an entry the caller refuses comes back as
/// `errorMessage`, the field shows the old value again and a warning `StatusLabel` says why. The field is content, not glass: `.fill.tertiary`,
/// opaque `background/module` under Reduce Transparency, the kit's focus ring when focused.
struct InlineValueField: View {
    var value: PriceFieldValue
    /// The typed text, once, when it differs from the value on show.
    var onCommit: (String) -> Void
    /// "Use Averages" beside the field, when the value says it is set (`showsUseAverages`).
    var onUseAverages: (() -> Void)?
    /// The entry was refused: "Enter a price from $0.500 to $20.000".
    var errorMessage: String?
    /// "Use $3.098 (last used)": the suggestion is offered only where somebody answers it.
    var onUseSuggestion: (() -> Void)?
    /// The caller's focus, to focus the field from outside ("Add Price" on a drive row focuses the Costs bar's Your price). nil: the field keeps
    /// its own. Select-all on focus, the commit on losing it, the ring and the iOS Done follow whichever is in use.
    var focus: FocusState<Bool>.Binding?

    @State private var draft = Draft()
    @State private var selection: TextSelection?
    @FocusState private var ownFocus: Bool
    @Environment(\.rendersFieldsAsText) private var rendersAsText
    @Environment(\.iterShowsFocusRing) private var showsFocusRing
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.iterContrast) private var contrast

    init(_ value: PriceFieldValue, onCommit: @escaping (String) -> Void, onUseAverages: (() -> Void)? = nil, errorMessage: String? = nil,
         onUseSuggestion: (() -> Void)? = nil, focus: FocusState<Bool>.Binding? = nil) {
        self.value = value
        self.onCommit = onCommit
        self.onUseAverages = onUseAverages
        self.errorMessage = errorMessage
        self.onUseSuggestion = onUseSuggestion
        self.focus = focus
    }

    private var focusBinding: FocusState<Bool>.Binding { focus ?? $ownFocus }
    private var isFocused: Bool { focusBinding.wrappedValue }

    /// What is typed, against the value on show: the field's editing rules in a value a test can run. The text on show is the caller's
    /// (`value.text`), never copied, so a new value from outside (Use Averages, a price typed on a stop's card) is on screen at once.
    struct Draft: Equatable {
        /// nil until the first keystroke: the field shows the value on show.
        var typed: String?

        /// The text the field shows.
        func text(shown: String) -> String { typed ?? shown }

        /// On losing focus, Return, Done and going off screen: the typed text to send, once, when it differs from the value on show. The
        /// field then shows the value on show again, the new one when the caller took the text, the old one when it refused it.
        mutating func take(shown: String) -> String? {
            defer { typed = nil }
            guard let typed, typed != shown else { return nil }
            return typed
        }

        /// Esc, and a value from outside: what was typed is dropped.
        mutating func cancel() { typed = nil }
    }

    /// Eight characters, to measure and never to draw: the longest entry the field accepts, "$20.000" (DESIGN 4.6) is seven, and the text
    /// field insets its text a little on each side, so one more keeps the first character in view.
    private static let widest = "00000000"

    private var shown: String { value.text ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: IterSpace.xs) {
            // One entry, so one field and one focus; the button goes beside it where the row has the room, else under it.
            BesideOrUnder(spacing: IterSpace.sm) {
                entry
                useAverages
            }
            // The refusal sits right under the field it is about, above any note.
            if let errorMessage { StatusLabel(role: .warning, title: errorMessage).iterProbe("field.error") }
            notes
        }
        .onChange(of: value.text) { draft.cancel() }
        .onChange(of: isFocused) { _, focused in
            guard focused else { return send() }
            let text = draft.text(shown: shown)
            selection = TextSelection(range: text.startIndex..<text.endIndex)
        }
        .onChange(of: errorMessage) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
        .onDisappear(perform: send)
    }

    private func send() {
        if let text = draft.take(shown: shown) { onCommit(text) }
    }

    // MARK: Parts

    private var entry: some View {
        HStack(spacing: IterSpace.sm) {
            Text(value.label).font(IterFont.subheadline.weight(.semibold)).foregroundStyle(IterText.primary).accessibilityHidden(true)
            box
            Text(value.unit).font(IterFont.subheadline).foregroundStyle(IterText.secondary).accessibilityHidden(true)
        }
    }

    @ViewBuilder private var useAverages: some View {
        if value.showsUseAverages, let onUseAverages {
            Button(CostsWords.useAverages, action: onUseAverages).buttonStyle(.bordered).controlSize(.large).iterProbe("field.useAverages")
        }
    }

    @ViewBuilder private var notes: some View {
        if let caption = value.caption { note(caption) }
        if let gradeNote = value.gradeNote { note(gradeNote) }
        if let suggestion = value.suggestion, let onUseSuggestion {
            Button(action: onUseSuggestion) {
                Text(suggestion).font(IterFont.footnote).foregroundStyle(IterColor.accentText)
                    .frame(minHeight: IterSize.hitTargetPlatform, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .iterProbe("field.suggestion")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: The box

    /// As wide as the longest of what it can hold (the widest entry, the prompt, what is typed and a character more for the field's own
    /// inset), in the field's own font, so it grows with the text size and never clips, wraps or jumps. `fixedSize` on the measuring stack and
    /// on the box (a flexible frame takes less than it holds when its row is narrow) keeps it from shrinking: the label and the unit wrap
    /// instead. A tap on the box's padding focuses the field through the fill under it; the field itself, over the fill, gets its own clicks
    /// (the caret, a drag, a double click).
    private var box: some View {
        let shape = RoundedRectangle(cornerRadius: IterRadius.control, style: .continuous)
        return ZStack(alignment: .leading) {
            Text(verbatim: Self.widest)
            Text(value.prompt)
            Text(draft.text(shown: shown) + "0")
        }
        .fixedSize()
        .hidden()
        .accessibilityHidden(true)
        .overlay(alignment: .leading) { field }
        .font(IterFont.subheadline.monospacedDigit())
        .padding(.horizontal, IterSpace.sm)
        .frame(minWidth: IterSize.hitTargetPlatform, minHeight: IterSize.hitTargetPlatform)
        .fixedSize(horizontal: true, vertical: false)
        .background {
            shape.fill(reduceTransparency ? AnyShapeStyle(IterTone.module) : AnyShapeStyle(.fill.tertiary))
                .onTapGesture { focusBinding.wrappedValue = true }
        }
        .overlay { outline(shape).allowsHitTesting(false) }
        .iterFocusRing(cornerRadius: IterRadius.control)
        .environment(\.iterShowsFocusRing, isFocused || showsFocusRing)
        .iterProbe("field.box")
    }

    /// The edge: the warning colour when the entry was refused, else the hairline that keeps the field a field on paper and on a module; under
    /// Increase Contrast the hairline's colour is `text/secondary`'s, which has a higher-contrast value of its own (the separator has none).
    private func outline(_ shape: RoundedRectangle) -> some View {
        let refused = errorMessage != nil
        return shape.strokeBorder(refused ? IterTone.warning : contrast == .increased ? IterTone.secondary : IterTone.separator,
                                  lineWidth: refused ? IterStroke.regular : IterStroke.hairline)
    }

    @ViewBuilder private var field: some View {
        if rendersAsText {
            // Snapshot renders draw a field as plain text (the harness flag), so the pixels do not depend on a text engine's timing.
            Text(draft.text(shown: shown).isEmpty ? value.prompt : draft.text(shown: shown))
                .foregroundStyle(draft.text(shown: shown).isEmpty ? IterText.secondary : IterText.primary)
                .lineLimit(1)
        } else {
            TextField(value.label, text: Binding(get: { draft.text(shown: shown) }, set: { draft.typed = $0 }), selection: $selection,
                      prompt: Text(value.prompt))
                .textFieldStyle(.plain)
                .focused(focusBinding)
                .focusEffectDisabled()
                .onSubmit { focusBinding.wrappedValue = false }
                .onKeyPress(.escape) {
                    // Esc puts the old text back and changes nothing else: focus stays, so Esc can never be what commits.
                    draft.cancel()
                    selection = TextSelection(range: shown.startIndex..<shown.endIndex)
                    return .handled
                }
                .autocorrectionDisabled()
                .accessibilityLabel(value.spokenLabel)
                .accessibilityValue(draft.typed ?? value.spokenValue)
                #if os(iOS)
                .keyboardType(.decimalPad)
                .submitLabel(.done)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        if isFocused {
                            Spacer()
                            Button(CostsWords.done) { focusBinding.wrappedValue = false }
                        }
                    }
                }
                #endif
        }
    }
}

/// The first subview, and the second beside it where the row has the room, else under it.
private struct BesideOrUnder: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(width: bounds.width, subviews).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        guard let entry = subviews.first else { return ([], .zero) }
        let ideal = entry.sizeThatFits(.unspecified)
        let first = ideal.width <= width ? ideal : entry.sizeThatFits(ProposedViewSize(width: width, height: nil))
        guard subviews.count > 1, case let second = subviews[1].sizeThatFits(.unspecified), second != .zero else {
            return ([CGRect(origin: .zero, size: first)], first)
        }
        if first.width + spacing + second.width <= width {
            let height = max(first.height, second.height)
            return ([CGRect(x: 0, y: (height - first.height) / 2, width: first.width, height: first.height),
                     CGRect(x: first.width + spacing, y: (height - second.height) / 2, width: second.width, height: second.height)],
                    CGSize(width: first.width + spacing + second.width, height: height))
        }
        let y = first.height + spacing
        return ([CGRect(origin: .zero, size: first), CGRect(x: 0, y: y, width: second.width, height: second.height)],
                CGSize(width: max(first.width, second.width), height: y + second.height))
    }
}

// MARK: - Samples

/// The field's states for the previews, the tests and the references (DESIGN 2.5: the Costs bar's Your price). Spoken words come from
/// `CostsWords.priceFieldSpoken`, as the model's do.
enum InlineValueFieldSamples {
    private static func price(_ unit: EnergyUnit, milli: Int?, text: String?, per: String, caption: String? = nil, showsUseAverages: Bool = false,
                              suggestion: String? = nil, gradeNote: String? = nil) -> PriceFieldValue {
        let spoken = CostsWords.priceFieldSpoken(milli: milli, unit: unit)
        return PriceFieldValue(label: CostsWords.yourPrice, text: text, prompt: CostsWords.addPrompt, unit: per, caption: caption,
                               showsUseAverages: showsUseAverages, suggestion: suggestion, gradeNote: gradeNote,
                               spokenLabel: spoken.label, spokenValue: spoken.value)
    }

    static let empty = price(.gallons, milli: nil, text: nil, per: "per gallon")
    static let typed = price(.gallons, milli: 3_199, text: "$3.199", per: "per gallon", caption: "entered Jun 11", showsUseAverages: true)
    static let suggested = price(.gallons, milli: nil, text: nil, per: "per gallon", suggestion: "Use $3.098 (last used)")
    static let otherGrade = price(.gallons, milli: 3_098, text: "$3.098", per: "per gallon", caption: "entered Jun 11", showsUseAverages: true,
                                  gradeNote: "Your $3.098 was for Regular")
    /// The highest price the field accepts, in the narrowest place it stands.
    static let widest = price(.gallons, milli: 20_000, text: "$20.000", per: "per gallon", showsUseAverages: true)
    /// A plug-in hybrid's second field (DESIGN 2.13): "$0.160 per kWh".
    static let electricity = price(.kilowattHours, milli: 160, text: "$0.160", per: "per kWh")
    static let refused = "Enter a price from $0.500 to $20.000"
}

#Preview("Empty, typed, suggested, other grade") {
    VStack(alignment: .leading, spacing: IterSpace.xl) {
        InlineValueField(InlineValueFieldSamples.empty, onCommit: { _ in })
        InlineValueField(InlineValueFieldSamples.typed, onCommit: { _ in }, onUseAverages: {})
        InlineValueField(InlineValueFieldSamples.suggested, onCommit: { _ in }, onUseSuggestion: {})
        InlineValueField(InlineValueFieldSamples.otherGrade, onCommit: { _ in }, onUseAverages: {})
        InlineValueField(InlineValueFieldSamples.widest, onCommit: { _ in }, onUseAverages: {})
        InlineValueField(InlineValueFieldSamples.electricity, onCommit: { _ in })
    }
    .padding()
    .frame(width: 440, alignment: .leading)
}

#Preview("Invalid, focused, narrow, in a card") {
    VStack(alignment: .leading, spacing: IterSpace.xl) {
        InlineValueField(InlineValueFieldSamples.typed, onCommit: { _ in }, onUseAverages: {}, errorMessage: InlineValueFieldSamples.refused)
        InlineValueField(InlineValueFieldSamples.empty, onCommit: { _ in }).environment(\.iterShowsFocusRing, true)
        InlineValueField(InlineValueFieldSamples.typed, onCommit: { _ in }, onUseAverages: {}).frame(width: 280, alignment: .leading)
        IterUI.ModuleCard(title: "Your price") { InlineValueField(InlineValueFieldSamples.empty, onCommit: { _ in }) }
    }
    .padding()
    .frame(width: 440, alignment: .leading)
}

/// Reduce Transparency is the system's setting and cannot be forced from the environment; Increase Contrast can.
#Preview("Increase Contrast, dark") {
    InlineValueField(InlineValueFieldSamples.typed, onCommit: { _ in }, onUseAverages: {})
        .environment(\.iterContrastOverride, .increased)
        .environment(\.colorScheme, .dark)
        .padding()
        .frame(width: 440, alignment: .leading)
}
