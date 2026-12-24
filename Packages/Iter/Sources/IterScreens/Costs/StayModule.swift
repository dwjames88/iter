import IterFeatures
import IterUI
import SwiftUI

/// A lodging stop's Stay module, 2b (DESIGN 2.4), after This stop: Nights with the dates they cover (and "2 of 3 nights in this trip"
/// when the stay runs past the trip), Total price typed in place with what it comes to beside it ("$189.00 per night", or "$500.00 for 3
/// nights", never a rounded per-night figure), the budget warning, Confirmation, Booking link, Notes, More from Apple Maps and Remove
/// Booking (disabled while nothing is booked). An unpriced stay is the Total price field, empty, with its prompt. Every edit is written at
/// once (2.8). No address or phone (the system place card shows them) and no Find a Place to Stay before phase 3.
public struct StayModule: View {
    let model: StayModel
    let onMoreFromAppleMaps: () -> Void
    let totalFocus: FocusState<Bool>.Binding?
    @State private var refused: String?

    /// `onMoreFromAppleMaps`: the host's system place card for the stay's Place ID (2.8). `totalFocus`: the host's focus for Total price,
    /// so Summary's Add Price can open the card with the cursor in the field; nil, the field keeps its own.
    public init(model: StayModel, onMoreFromAppleMaps: @escaping () -> Void, totalFocus: FocusState<Bool>.Binding? = nil) {
        self.init(model: model, onMoreFromAppleMaps: onMoreFromAppleMaps, totalFocus: totalFocus, refused: nil)
    }

    /// `refused` is for previews and references: the sentence the model gave for a total it refused.
    init(model: StayModel, onMoreFromAppleMaps: @escaping () -> Void, totalFocus: FocusState<Bool>.Binding? = nil, refused: String?) {
        self.model = model
        self.onMoreFromAppleMaps = onMoreFromAppleMaps
        self.totalFocus = totalFocus
        _refused = State(initialValue: refused)
    }

    /// DESIGN 2.4: Nights, a stepper, 1 to 30.
    private static let nights = 1...30

    public var body: some View {
        if let v = model.values {
            IterUI.ModuleCard(title: CostsWords.stay) {
                VStack(alignment: .leading, spacing: IterSpace.md) {
                    Stepper(value: Binding(get: { v.nights }, set: { model.setNights($0) }), in: Self.nights) {
                        VStack(alignment: .leading, spacing: IterSpace.xs) {
                            Text(CostsWords.nightsRow).font(IterFont.subheadline.weight(.semibold))
                            Text(v.datesLine).font(IterFont.subheadline).monospacedDigit()
                            if let note = v.inTripNote {
                                Text(note).font(IterFont.footnote).foregroundStyle(IterText.secondary).iterProbe("stay.inTrip")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .iterProbe("stay.nights")
                    InlineValueField(v.total, onCommit: { refused = model.setTotal($0).message }, errorMessage: refused, focus: totalFocus)
                        .onChange(of: v.total.text) { refused = nil }
                        .environment(\.iterProbePrefix, "stay.total.")
                        .iterProbe("stay.total")
                    if let warning = v.budgetWarning { StatusLabel(role: .warning, title: warning).iterProbe("stay.warning") }
                    StayTextField(title: CostsWords.confirmationRow, text: v.confirmation, kind: .line) { model.setConfirmation($0) }
                        .environment(\.iterProbePrefix, "stay.confirmation.")
                        .iterProbe("stay.confirmation")
                    StayTextField(title: CostsWords.bookingLinkRow, text: v.bookingURL, kind: .link, opens: v.bookingLink) { model.setBookingURL($0) }
                        .environment(\.iterProbePrefix, "stay.link.")
                        .iterProbe("stay.link")
                    StayTextField(title: CostsWords.notesRow, text: v.notes, kind: .notes) { model.setNotes($0) }
                        .environment(\.iterProbePrefix, "stay.notes.")
                        .iterProbe("stay.notes")
                    if v.hasMapItem {
                        Button(CostsWords.moreFromAppleMaps, action: onMoreFromAppleMaps).buttonStyle(.bordered).controlSize(.large)
                            .iterProbe("stay.appleMaps")
                    }
                    Button(CostsWords.removeBooking, role: .destructive) {
                        model.removeBooking()
                        refused = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(!v.hasBooking)
                    .iterProbe("stay.remove")
                }
            }
        }
    }
}

/// A text the stay keeps: its name over a field in the kit's box (a `.fill.tertiary` box with the kit's control edge, content and not glass,
/// G1, G5, with the kit's focus ring), and for a link the model has checked (http or https) an Open beside it. What is typed is saved a
/// second after typing stops, on Return, when the field loses focus and when it goes off screen, so an edit is one undo step, not one per
/// keystroke, and nothing typed is lost. Its parts report "box" and "open" under the caller's probe prefix.
private struct StayTextField: View {
    enum Kind { case line, link, notes }

    let title: String
    let text: String
    let kind: Kind
    let opens: URL?
    let save: (String) -> Void
    @State private var draft = ""
    @State private var pending: Task<Void, Never>?
    @FocusState private var focused: Bool
    @Environment(\.rendersFieldsAsText) private var rendersAsText
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.iterContrast) private var contrast

    init(title: String, text: String, kind: Kind, opens: URL? = nil, save: @escaping (String) -> Void) {
        self.title = title
        self.text = text
        self.kind = kind
        self.opens = opens
        self.save = save
    }

    /// DESIGN 2.4 sets no length on a note: it grows to this many lines, then scrolls inside its box.
    private static let noteLines = 1...6
    /// The pause after the last keystroke before what is typed is saved.
    private static let pause = Duration.seconds(1)

    var body: some View {
        VStack(alignment: .leading, spacing: IterSpace.xs) {
            Text(title).font(IterFont.subheadline.weight(.semibold)).accessibilityHidden(true)
            HStack(spacing: IterSpace.sm) {
                Group {
                    if rendersAsText {
                        // Snapshot renders draw a field as plain text (the harness flag), so the pixels do not depend on a text engine's timing.
                        Text(text).lineLimit(Self.noteLines.upperBound)
                    } else {
                        field.focused($focused)
                    }
                }
                .font(IterFont.subheadline)
                .padding(.horizontal, IterSpace.sm)
                .padding(.vertical, kind == .notes ? IterSpace.sm : 0)
                .frame(maxWidth: .infinity, minHeight: IterSize.hitTargetPlatform, alignment: .leading)
                .background {
                    // The whole box is the target, as the kit's field's is: a tap on its padding focuses the field.
                    box.fill(reduceTransparency ? AnyShapeStyle(IterTone.module) : AnyShapeStyle(.fill.tertiary)).onTapGesture { focused = true }
                }
                // A control's edge, never the separator: the kit field's own, so the two boxes cannot differ.
                .overlay {
                    box.strokeBorder(CostsKit.edge(refused: false, increasedContrast: contrast == .increased), lineWidth: IterStroke.hairline)
                        .allowsHitTesting(false)
                }
                .iterFocusRing(cornerRadius: IterRadius.control)
                .environment(\.iterShowsFocusRing, focused)
                .iterProbe("box")
                if let opens {
                    // The minimum frame and the shape are the label's, so the link's own hit area is the whole target.
                    Link(destination: opens) {
                        Text(CostsWords.openLink)
                            .frame(minHeight: IterSize.hitTargetPlatform)
                            .contentShape(.rect)
                            .iterProbe("open")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(CostsWords.openLinkSpoken)
                }
            }
        }
        .onAppear { draft = text }
        // With no save pending there is no unsaved typing to keep, so a new text from outside (an Undo, even with the field focused) shows.
        .onChange(of: text) { if pending == nil { draft = text } }
        .onChange(of: focused) { _, now in if !now { commit() } }
        .onDisappear { commit() }
    }

    private var box: RoundedRectangle { RoundedRectangle(cornerRadius: IterRadius.control, style: .continuous) }

    @ViewBuilder private var field: some View {
        let binding = Binding(get: { draft }, set: { edited($0) })
        switch kind {
        case .line:
            TextField(title, text: binding).textFieldStyle(.plain).autocorrectionDisabled().onSubmit { commit() }
        case .link:
            TextField(title, text: binding)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
                .onSubmit { commit() }
        case .notes:
            TextField(title, text: binding, axis: .vertical).textFieldStyle(.plain).lineLimit(Self.noteLines)
        }
    }

    private func edited(_ new: String) {
        guard new != draft else { return }
        draft = new
        pending?.cancel()
        pending = Task { @MainActor in
            do { try await Task.sleep(for: Self.pause) } catch { return }
            // A sleep already over when the field went away is not cancelled by `onDisappear`; the save must not run for a view that is gone.
            guard !Task.isCancelled else { return }
            commit()
        }
    }

    private func commit() {
        pending?.cancel()
        pending = nil
        if draft != text { save(draft) }
    }
}

#Preview("Whitefish, booked") {
    StayModule(model: CostsSettingsSample.stay(totalCents: 18_900, booked: true).stay(), onMoreFromAppleMaps: {}).padding()
}

#Preview("Over budget, one night") {
    StayModule(model: CostsSettingsSample.stay(totalCents: 21_200, budgetCents: 20_000).stay(), onMoreFromAppleMaps: {}).padding()
}

#Preview("Over budget, three nights") {
    StayModule(model: CostsSettingsSample.stay(nights: 3, totalCents: 63_600, budgetCents: 20_000).stay(), onMoreFromAppleMaps: {}).padding()
}

#Preview("Three nights, past the trip") {
    StayModule(model: CostsSettingsSample.stay(nights: 3, totalCents: 56_700).stay(), onMoreFromAppleMaps: {}).padding()
}

#Preview("Uneven, $500.00 for 3 nights") {
    StayModule(model: CostsSettingsSample.stay(nights: 3, totalCents: 50_000).stay(), onMoreFromAppleMaps: {}).padding()
}

#Preview("Unpriced") {
    StayModule(model: CostsSettingsSample.stay(totalCents: nil).stay(), onMoreFromAppleMaps: {}).padding()
}

#Preview("A total refused") {
    let model = CostsSettingsSample.stay(totalCents: 18_900).stay()
    StayModule(model: model, onMoreFromAppleMaps: {}, refused: model.setTotal("189.505").message).padding()
}
