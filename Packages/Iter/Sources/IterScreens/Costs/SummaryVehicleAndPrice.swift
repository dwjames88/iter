import IterFeatures
import IterUI
import SwiftUI

/// Summary's first section (DESIGN 2.12 "Vehicle and Price"; frames 16 and 17): the inputs, each beside what it changes. The Vehicle row
/// (it calls the host's vehicle choice, or reads Choose Vehicle); the Economy choice, with the Custom field once Custom is chosen or asked for; Your
/// price, edited in place, with Use Averages and the last-used suggestion; then one two-line row per price source in use, or the line
/// saying the regional averages are off. An electric vehicle has no Economy row and no source rows: Your price, per kWh, only.
struct SummaryVehicleAndPrice: View {
    let values: SummaryCostValues
    let onChooseVehicle: () -> Void
    let onSetBasis: (FuelBasis, String?) -> PriceEntryResult
    let onCommitPrice: (String) -> PriceEntryResult
    let onUseAverages: () -> Void
    var onUseLastPrice: (() -> PriceEntryResult)?
    /// The overview's box (the Mac's trip page): its first and last rows stand on the box's own padding, equal above and below, and the space beside a divider is inside the box only. false
    /// (Summary, a pushed level) keeps the last row's own space above the box's padding, and none under the vehicle.
    var evenEdges = false

    @State private var choice = EconomyChoice()
    @FocusState private var customFocused: Bool
    /// What the model last refused in each field, shown while that field's value is the one it was refused against (`FieldRefusal`).
    @State private var priceRefusal: FieldRefusal?
    /// Custom just chosen with no figure: the model's sentence as a prompt, before he has typed anything.
    @State private var customPrompt: FieldRefusal?
    /// A Custom figure he committed and the model refused: the same kind of sentence, as the warning.
    @State private var customRefusal: FieldRefusal?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(values: SummaryCostValues, onChooseVehicle: @escaping () -> Void, onSetBasis: @escaping (FuelBasis, String?) -> PriceEntryResult,
         onCommitPrice: @escaping (String) -> PriceEntryResult, onUseAverages: @escaping () -> Void,
         onUseLastPrice: (() -> PriceEntryResult)?, evenEdges: Bool = false) {
        self.values = values
        self.onChooseVehicle = onChooseVehicle
        self.onSetBasis = onSetBasis
        self.onCommitPrice = onCommitPrice
        self.onUseAverages = onUseAverages
        self.onUseLastPrice = onUseLastPrice
        self.evenEdges = evenEdges
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            vehicleRow.padding(.bottom, evenEdges ? IterSpace.sm : 0)
            if !values.economy.isEmpty {
                divider
                economy
            }
            divider
            priceField(priceRefusal).padding(.top, IterSpace.sm).padding(.bottom, evenEdges && !showsSources ? 0 : IterSpace.sm)
            if showsSources {
                divider
                sources
            }
        }
        .onChange(of: selected) { choice.settle() }
    }

    private var showsSources: Bool { !values.sources.isEmpty || values.regionalOff != nil }

    // MARK: What a test reads

    /// The Vehicle row's one action: the host's choice of this trip's vehicle, with a vehicle or as Choose Vehicle (2.12). The host opens
    /// the trip's vehicle chooser; the view names no destination.
    var vehicleRowAction: () -> Void { onChooseVehicle }

    /// The basis the model costs on; nil only with no choices (no vehicle, or an electric one).
    var selected: FuelBasis? { values.economy.first(where: \.isSelected)?.basis }

    /// The Custom field shows while Custom is the basis or while he is giving it its first figure.
    func showsCustomField(_ choice: EconomyChoice) -> Bool { values.customEconomy != nil && (choice.asked || selected == .custom) }

    /// A segment chosen: nil when the model takes it; its refusal when it keeps the old basis (Custom with no figure), which the
    /// Custom field then shows as a prompt while it takes the figure.
    func choose(_ basis: FuelBasis) -> FieldRefusal? {
        let result = onSetBasis(basis, nil)
        return values.customEconomy.flatMap { FieldRefusal(result, for: $0) }
    }

    /// A Custom figure typed: the model's refusal ("Enter mpg from 1.0 to 200.0"), nil when it is taken. An emptied field goes to the
    /// model as it is (it clears the figure there, R13-10).
    func commitCustom(_ text: String) -> FieldRefusal? {
        let result = onSetBasis(.custom, text)
        return values.customEconomy.flatMap { FieldRefusal(result, for: $0) }
    }

    /// A price typed: the model's refusal, nil when it is taken.
    func commitPrice(_ text: String) -> FieldRefusal? { FieldRefusal(onCommitPrice(text), for: values.yourPrice) }

    /// Your price with the sentence of `refusal` while its value is still the one refused against; the last price offered where the host
    /// answers it (`model.useLastPrice`), its refusal shown the same way. The field keeps its own focus: nothing outside Summary focuses it.
    func priceField(_ refusal: FieldRefusal?) -> InlineValueField {
        InlineValueField(values.yourPrice, onCommit: { priceRefusal = commitPrice($0) }, onUseAverages: onUseAverages,
                         errorMessage: FieldRefusal.message(refusal, showingWith: values.yourPrice),
                         onUseSuggestion: onUseLastPrice.map { use in { priceRefusal = FieldRefusal(use(), for: values.yourPrice) } })
    }

    /// The Custom field: under it, a prompt (secondary text, not announced) while Custom has just been chosen with no figure, and the
    /// warning only once a figure he committed is refused. Each shows while the field's value is the one
    /// it was given against.
    /// nil where there is no Custom figure to give: an electric vehicle, or none (the model's nil).
    func customField(prompt: FieldRefusal?, refusal: FieldRefusal?) -> InlineValueField? {
        values.customEconomy.map { custom in
            InlineValueField(custom, onCommit: { text in
                customPrompt = nil
                customRefusal = commitCustom(text)
                if customRefusal == nil { choice.settle() }
            }, errorMessage: FieldRefusal.message(refusal, showingWith: custom), focus: $customFocused,
                             guidance: FieldRefusal.message(prompt, showingWith: custom))
        }
    }

    // MARK: Rows

    /// "Vehicle  2023 Toyota Camry LE/SE · 32 mpg combined  ›": one button, the host's vehicle choice. Where the row cannot hold the whole value on one
    /// line beside its label, the name over the basis, both trailing (R12-9, frame 16), from the model's lines: no view splits its sentence.
    /// With no vehicle it reads Choose Vehicle in the accent's text colour (no lines), the same row and the same action.
    private var vehicleRow: some View {
        let style = values.showsChooseVehicle ? AnyShapeStyle(IterColor.accentText) : AnyShapeStyle(IterText.primary)
        return Button(action: vehicleRowAction) {
            vehicleRowContent(style)
                .frame(minHeight: IterSize.hitTargetPlatform)
                .iterFocusRing(cornerRadius: IterRadius.control)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CostsWords.vehicleRow)
        .accessibilityValue(values.vehicleRowSpoken)
        .accessibilityHint(CostsWords.opensVehicles)
        .accessibilityAddTraits(.isButton)
        .iterProbe("summary.vehicle")
    }

    /// R6 (RULINGS-REVIEW-9): a row that puts a label and a value on one line stacks them, label first, from accessibility1 (the value
    /// leading under the label, the chevron trailing); beside each other, the value trailing, otherwise.
    @ViewBuilder private func vehicleRowContent(_ style: AnyShapeStyle) -> some View {
        if typeSize.isAccessibilitySize {
            HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                VStack(alignment: .leading, spacing: IterSpace.xs) {
                    vehicleLabel
                    vehicleValue(style, alignment: .leading)
                }
                Spacer(minLength: IterSpace.sm)
                vehicleChevron
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                vehicleLabel
                Spacer(minLength: IterSpace.sm)
                vehicleValue(style, alignment: .trailing)
                vehicleChevron
            }
        }
    }

    private var vehicleLabel: some View {
        Text(CostsWords.vehicleRow).font(IterFont.body).foregroundStyle(IterText.secondary).fixedSize().iterProbe("summary.vehicleLabel")
    }

    private var vehicleChevron: some View {
        Image(systemName: "chevron.right").font(IterFont.footnoteSemibold).foregroundStyle(IterText.tertiary).accessibilityHidden(true)
    }

    private func vehicleValue(_ style: AnyShapeStyle, alignment: HorizontalAlignment) -> some View {
        Group {
            if values.vehicleRowLines.isEmpty {
                // Choose Vehicle: one phrase, no lines to stack.
                Text(values.vehicleRow).fixedSize(horizontal: false, vertical: true)
            } else {
                ViewThatFits(in: .horizontal) {
                    Text(values.vehicleRow).fixedSize()
                    VStack(alignment: alignment, spacing: 0) {
                        ForEach(values.vehicleRowLines, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true).iterProbe("summary.vehicleLine.\($0)") }
                    }
                }
            }
        }
        .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
        .font(IterFont.body)
        .foregroundStyle(style)
        .iterProbe("summary.vehicleValue")
    }

    /// Combined 32 | Highway 39 | Custom, then, while Custom is in play, its field, and a plug-in hybrid's note.
    private var economy: some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            // R1 (RULINGS-REVIEW-9): the three segments at full width wherever they fit, a 375 pt phone at the standard size included; else
            // the labelled menu Trip Settings' `ChoiceRow` falls back to. The system's own control, in a row at least 44 [28] high.
            ViewThatFits(in: .horizontal) {
                economyPicker.pickerStyle(.segmented).controlSize(.large).labelsHidden().iterProbe("summary.economy.segments")
                LabeledContent { economyPicker.pickerStyle(.menu).labelsHidden().iterProbe("summary.economy.menu") } label: {
                    Text(CostsWords.economyRow).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: IterSize.hitTargetPlatform, alignment: .leading)
            .iterProbe("summary.economyRow")
            if showsCustomField(choice), let field = customField(prompt: customPrompt, refusal: customRefusal) { field }
            if let note = values.phevNote {
                Text(note).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, IterSpace.sm)
        .onChange(of: customFocused) { _, focused in if !focused { choice.settle() } }
    }

    /// The Economy choice, unstyled: the segments and the menu are this one picker in two styles.
    private var economyPicker: some View {
        Picker(CostsWords.economyRow, selection: Binding(get: { choice.shown(model: selected) }, set: { basis in
            guard let basis else { return }
            customRefusal = nil
            customPrompt = choose(basis)
            choice.chose(basis, refused: customPrompt != nil)
            // The Custom field is inserted by this same update; focus it on the next turn, once it exists.
            if choice.asked { Task { customFocused = true } }
        })) {
            ForEach(values.economy) { Text($0.segmentTitle).tag(Optional($0.basis)) }
        }
    }

    /// Each source on its two lines on every platform (R8-4): its name and price, then its date and the legs it prices in secondary text;
    /// a skipped grade's note under them. Read as the model's sentence, in words.
    private var sources: some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            ForEach(values.sources, id: \.self) { source in
                VStack(alignment: .leading, spacing: 0) {
                    line(source.title, IterText.primary)
                    line(source.detail, IterText.secondary)
                    if let note = source.gradeNote { line(note, IterText.secondary) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(source.spoken)
            }
            if let off = values.regionalOff { line(off, IterText.secondary) }
        }
        .padding(.top, IterSpace.sm)
        .padding(.bottom, evenEdges ? 0 : IterSpace.sm)
        .iterProbe("summary.sources")
    }

    private func line(_ text: String, _ style: IterText) -> some View {
        Text(text).font(IterFont.footnote).foregroundStyle(style).fixedSize(horizontal: false, vertical: true)
    }

    private var divider: some View {
        Rectangle().fill(SeparatorFill()).frame(height: IterStroke.hairline).accessibilityHidden(true)
    }
}

/// What the Economy control shows: the model's basis, or Custom while he gives Custom its first figure, which the model
/// refuses to choose without one. That moment ends when a figure is taken, when the Custom field loses focus with nothing taken, and
/// whenever the model's basis changes (here, in Trip Settings, by undo): then the control shows the model's basis again.
struct EconomyChoice: Equatable {
    private(set) var asked = false

    func shown(model: FuelBasis?) -> FuelBasis? { asked ? .custom : model }

    mutating func chose(_ basis: FuelBasis, refused: Bool) { asked = basis == .custom && refused }

    mutating func settle() { asked = false }
}
