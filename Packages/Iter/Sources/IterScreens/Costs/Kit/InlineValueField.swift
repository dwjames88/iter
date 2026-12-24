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
    /// What the field still needs, before anything was refused ("Enter mpg from 1.0 to 200.0" when Custom has just been chosen with no
    /// figure): the same place as a refusal, in the prompt's look (secondary text, no symbol, not announced). A refusal replaces it.
    var guidance: String?
    /// The text being typed, mirrored to the caller: set on each keystroke, nil again on a commit, on Esc and on a new value from outside,
    /// so a button that leaves (Trip Settings' Done) can commit it itself in its own action. nil: not mirrored.
    var typed: Binding<String?>?
    /// Esc puts the old text back and keeps focus (the Costs bar's field, which has no Cancel above it). A field in a sheet passes false: Esc is
    /// never the field's, so it reaches the sheet's Cancel, with focus in the field or not (found by real input: a field that took every Esc left
    /// the sheet no way out by key).
    var escapeReverts = true

    @State private var draft = Draft()
    @State private var selection: TextSelection?
    /// The focus caption on show: follows focus inside `withAnimation`, so the row below moves with the kit's animation (none under
    /// Reduce Motion) rather than jumping.
    @State private var captionShown = false
    @FocusState private var ownFocus: Bool
    @Environment(\.rendersFieldsAsText) private var rendersAsText
    @Environment(\.iterShowsFocusRing) private var showsFocusRing
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.iterContrast) private var contrast

    init(_ value: PriceFieldValue, onCommit: @escaping (String) -> Void, onUseAverages: (() -> Void)? = nil, errorMessage: String? = nil,
         onUseSuggestion: (() -> Void)? = nil, focus: FocusState<Bool>.Binding? = nil, guidance: String? = nil,
         typed: Binding<String?>? = nil, escapeReverts: Bool = true) {
        self.value = value
        self.onCommit = onCommit
        self.onUseAverages = onUseAverages
        self.errorMessage = errorMessage
        self.onUseSuggestion = onUseSuggestion
        self.focus = focus
        self.guidance = guidance
        self.typed = typed
        self.escapeReverts = escapeReverts
    }

    /// What an entry would replace ("Replaces the regional average on 4 legs", `PriceFieldValue.focusCaption`), under the field while it has
    /// focus, from the moment it takes it, before anything is typed; never at rest (DESIGN R13-3). Nothing is reserved: the field's block
    /// grows downward by it on focus, wrapped to the entry row's own width so the field never widens or moves; only what
    /// lies under the field's row moves down. While focused it is also the field's spoken hint.
    static func focusCaption(_ value: PriceFieldValue, focused: Bool) -> String? { focused ? value.focusCaption : nil }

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

        /// What the text field reports: nothing is typed while it reads what is shown. A field that is only focused (a Mac sheet gives its
        /// first field the cursor as it opens) reports its own text back, which is not a keystroke: kept as typed it made an untouched
        /// sheet read as "typing", so Cancel asked and the swipe was held.
        mutating func set(_ text: String, shown: String) { typed = text == shown ? nil : text }
    }

    /// What Esc does in the field: revert what is typed (the Costs bar's field), or nothing, so the key goes up to the sheet's Cancel.
    enum EscapeAction: Equatable { case revert, passUp }
    static func escape(typed: Bool, reverts: Bool) -> EscapeAction { reverts && typed ? .revert : .passUp }

    /// What Return does on the Mac, where it is the sheet's Done: commit what is typed and leave the field (the key is the field's), or,
    /// with nothing typed, pass up so the sheet's default button takes it ("Return is Done when a text field is not mid-edit").
    enum ReturnAction: Equatable { case commit, passUp }
    static func `return`(typed: Bool) -> ReturnAction { typed ? .commit : .passUp }

    /// Eight characters, to measure and never to draw: the longest entry the field accepts, "$20.000" (DESIGN 4.6) is seven, and the text
    /// field insets its text a little on each side, so one more keeps the first character in view.
    private static let widest = "00000000"

    private var shown: String { value.text ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: IterSpace.xs) {
            // One entry, so one field and one focus; the button goes beside it where the row has the room, else under it.
            AtRowWidth(spacing: IterSpace.xs) {
                BesideOrUnder(spacing: IterSpace.sm) {
                    entry
                    useAverages
                }
                if let caption = Self.focusCaption(value, focused: captionShown || showsFocusRing) {
                    // Hidden from VoiceOver: while focused it is the field's hint, so it is said once.
                    note(caption).accessibilityHidden(true).iterProbe("field.focusCaption")
                }
            }
            // The refusal sits right under the field it is about, above any note.
            if let errorMessage {
                StatusLabel(role: .warning, title: errorMessage).iterProbe("field.error")
            } else if let guidance {
                note(guidance).iterProbe("field.guidance")
            }
            notes
        }
        .onChange(of: value.text) { draft.cancel() }
        .onChange(of: draft.typed) { _, now in typed?.wrappedValue = now }
        .onChange(of: isFocused) { _, focused in
            withAnimation(reduceMotion ? nil : .snappy) { captionShown = focused }
            guard focused else { return send() }
            let text = draft.text(shown: shown)
            selection = TextSelection(range: text.startIndex..<text.endIndex)
        }
        .onChange(of: errorMessage) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
        .onAppear { captionShown = isFocused }
        .onDisappear(perform: send)
    }

    private func send() {
        if let text = draft.take(shown: shown) { onCommit(text) }
    }

    // MARK: Parts

    private var entry: some View {
        HStack(spacing: IterSpace.sm) {
            #if os(macOS)
            // The label of a Mac row is the row's own: the system's regular weight, as every other row of the sheet and the bar's Summary.
            Text(value.label).font(IterFont.body).foregroundStyle(IterText.primary).accessibilityHidden(true).iterProbe("field.label")
            #else
            Text(value.label).font(IterFont.subheadline.weight(.semibold)).foregroundStyle(IterText.primary).accessibilityHidden(true)
                .iterProbe("field.label")
            #endif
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
    #if os(macOS)
    /// On the Mac the system's own field: its bezel, its text inset and its focus ring (nothing of ours is drawn around it). Only its width is
    /// ours: the widest of what it can hold, measured and never drawn, so it grows with the text size and never clips.
    private var box: some View {
        ZStack(alignment: .leading) {
            Text(verbatim: Self.widest)
            Text(value.prompt)
            Text(draft.text(shown: shown) + "0")
        }
        .fixedSize()
        .hidden()
        .accessibilityHidden(true)
        .padding(.horizontal, IterSpace.sm)
        .frame(minHeight: IterSize.hitTargetPlatform)
        .overlay(alignment: .leading) { field }
        .font(IterFont.body.monospacedDigit())
        .fixedSize(horizontal: true, vertical: false)
        .iterProbe("field.box")
    }
    #else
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
    #endif

    /// The edge, as every box of the cost screens draws it (`CostsKit.edge`): the warning colour when the entry was refused, else the
    /// control's edge, a hairline that keeps the field a field on paper and on a module; under Increase Contrast `text/secondary`'s. The
    /// focus ring is drawn 2 pt outside it and changes nothing here.
    private func outline(_ shape: RoundedRectangle) -> some View {
        let refused = errorMessage != nil
        return shape.strokeBorder(CostsKit.edge(refused: refused, increasedContrast: contrast == .increased),
                                  lineWidth: refused ? IterStroke.regular : IterStroke.hairline)
    }

    @ViewBuilder private var field: some View {
        if rendersAsText {
            // Snapshot renders draw a field as plain text (the harness flag), so the pixels do not depend on a text engine's timing. On the
            // Mac the live field is the system's bordered one, which an offscreen render cannot draw, so the render stands a plain bezel
            // behind the text: what a render shows of this field is a drawing of it, never the field (a real window is the proof).
            Text(draft.text(shown: shown).isEmpty ? value.prompt : draft.text(shown: shown))
                .foregroundStyle(draft.text(shown: shown).isEmpty ? IterText.secondary : IterText.primary)
                .lineLimit(1)
                #if os(macOS)
                .padding(.horizontal, IterSpace.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: IterRadius.control, style: .continuous).fill(IterTone.module)
                    .overlay(RoundedRectangle(cornerRadius: IterRadius.control, style: .continuous).strokeBorder(CostsKit.controlEdge, lineWidth: IterStroke.hairline)))
                #endif
        } else {
            TextField(value.label, text: Binding(get: { draft.text(shown: shown) }, set: { draft.set($0, shown: shown) }), selection: $selection,
                      prompt: Text(value.prompt))
                .labelsHidden()   // the label is the row's, outside the box: a grouped Form would draw it a second time inside the field
                #if os(macOS)
                .textFieldStyle(.roundedBorder)
                .focused(focusBinding)
                .onKeyPress(.return) {
                    // Mid-edit, Return takes the text and leaves the field; with nothing typed it is the sheet's Done.
                    guard Self.return(typed: draft.typed != nil) == .commit else { return .ignored }
                    focusBinding.wrappedValue = false
                    return .handled
                }
                #else
                .textFieldStyle(.plain)
                .focused(focusBinding)
                .focusEffectDisabled()
                .onSubmit { focusBinding.wrappedValue = false }
                #endif
                .onKeyPress(.escape) {
                    // In the bar Esc puts the old text back and changes nothing else (focus stays, so Esc is never what commits). In a sheet it is
                    // not the field's: it is the sheet's Cancel.
                    guard Self.escape(typed: draft.typed != nil, reverts: escapeReverts) == .revert else { return .ignored }
                    draft.cancel()
                    selection = TextSelection(range: shown.startIndex..<shown.endIndex)
                    return .handled
                }
                .autocorrectionDisabled()
                .accessibilityLabel(value.spokenLabel)
                .accessibilityValue(draft.typed ?? value.spokenValue)
                .accessibilityHint(Self.focusCaption(value, focused: isFocused) ?? "")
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

/// What every box of the cost screens shares: the kit's field, and any text box a screen draws itself
/// (the stay's). One constant and one function, so moving to the `control/edge` token is one line for every screen.
enum CostsKit {
    /// The edge of a control at rest: `route/inactive`'s values, at least 3:1 on paper and on a module in both appearances (3.64:1 and
    /// 3.26:1 light, 4.20:1 and 3.66:1 dark). It becomes `IterTone("control/edge")` when that token is on `rebuild`: this line alone.
    static let controlEdge = IterTone("route/inactive")

    /// A box's edge in each state: the warning colour when its entry was refused, `text/secondary`'s under Increase Contrast (it has a
    /// higher-contrast value of its own), else `controlEdge`. Never `separator/default`: that is a hairline between contents, never a
    /// control's only boundary. Stroke it with `IterStroke.regular` when refused, else `IterStroke.hairline`, as the field does.
    static func edge(refused: Bool, increasedContrast: Bool) -> IterTone {
        refused ? .warning : increasedContrast ? .secondary : controlEdge
    }
}

/// The first subview, and the second beside it where the row has the room, else under it: one instance of each, whatever the width, so
/// a field inside never exists twice. Beside, the two are aligned on `vertical` (their centres by default), and with `trailing` the second
/// sits at the row's trailing edge. Under, the second starts at the first's `under` guide where it fits from there (the Costs bar's field
/// under its source text, frame 15), else at the leading edge; it keeps its own size where it fits, and is proposed the room left only where
/// it does not (so the kit's own pieces draw exactly as before).
struct BesideOrUnder: Layout {
    var spacing: CGFloat
    var trailing = false
    var vertical: VerticalAlignment = .center
    var under: HorizontalAlignment = .leading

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
            let a = entry.dimensions(in: ProposedViewSize(first))[vertical], b = subviews[1].dimensions(in: ProposedViewSize(second))[vertical]
            let top = max(a, b), height = top + max(first.height - a, second.height - b)
            let rowWidth = trailing && width.isFinite ? width : first.width + spacing + second.width
            return ([CGRect(x: 0, y: top - a, width: first.width, height: first.height),
                     CGRect(x: rowWidth - second.width, y: top - b, width: second.width, height: second.height)],
                    CGSize(width: rowWidth, height: height))
        }
        let guide = entry.dimensions(in: ProposedViewSize(first))[under] - subviews[1].dimensions(in: ProposedViewSize(second))[under]
        let x = guide > 0 && guide + second.width <= width ? guide : 0
        let below = second.width <= width - x ? second : subviews[1].sizeThatFits(ProposedViewSize(width: width - x, height: nil))
        let y = first.height + spacing
        return ([CGRect(origin: .zero, size: first), CGRect(x: x, y: y, width: below.width, height: below.height)],
                CGSize(width: max(first.width, x + below.width), height: y + below.height))
    }
}

/// The entry row, and under it lines no wider than the row: a line wraps to the row's width and never widens the block, so whatever
/// holds the field (the Costs bar's beside-or-under line) sees the same width with the focus caption as without it.
/// With the row alone it is the row, exactly.
private struct AtRowWidth: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(proposal, subviews).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ proposal: ProposedViewSize, _ subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        guard let row = subviews.first else { return ([], .zero) }
        let size = row.sizeThatFits(proposal)
        var frames = [CGRect(origin: .zero, size: size)], bottom = size.height
        for line in subviews.dropFirst() {
            let height = line.sizeThatFits(ProposedViewSize(width: size.width, height: nil)).height
            frames.append(CGRect(x: 0, y: bottom + spacing, width: size.width, height: height))
            bottom += spacing + height
        }
        return (frames, CGSize(width: size.width, height: bottom))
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
