import IterFeatures
import IterUI
import SwiftUI

/// The trip's Costs bar (DESIGN 2.5; frames 15 and 20): a hairline; Fuel, Lodging and Total as three pairs with their captions, each of
/// which opens Summary; then the Gas price line naming its one source (or "Gas prices", their count, which opens Summary), with Your price
/// beside it, trailing, or under its source text where the row is too narrow: a field always on show that edits in place, with Use
/// Averages once a price is typed; then the Summary row. With no vehicle Fuel's caption is the Choose Vehicle button and there is no price
/// line (frame 10). Every figure and word is the model's.
struct CostsBar: View {
    /// DESIGN 2.5: "FactPairs on three equal columns, at least 52 [40] high".
    #if os(macOS)
    static let pairsMinHeight: CGFloat = 40
    #else
    static let pairsMinHeight: CGFloat = 52
    #endif

    let values: CostsBarValues
    /// The host's focus for Your price: a drive row's Add Price sets it (after scrolling the bar into view).
    var priceFocus: FocusState<Bool>.Binding?
    let onOpenSummary: () -> Void
    let onChooseVehicle: () -> Void
    /// The model's `setYourPrice`: what it refuses comes back as the sentence under the field.
    let onCommitPrice: (String) -> PriceEntryResult
    let onUseAverages: () -> Void
    /// The model's `useLastPrice`: "Use $3.098 (last used)" shows when the value offers it and this is given.
    var onUseLastPrice: (() -> PriceEntryResult)?
    /// References only: Your price drawn as it is while it has focus (a render cannot focus anything).
    let drawsPriceFocused: Bool

    /// The last entry the model refused, shown while the value on show is the one it was refused against.
    @State private var refusal: FieldRefusal?

    /// `refusal` is for the reference that shows a refused price; it starts as none everywhere else.
    init(_ values: CostsBarValues, priceFocus: FocusState<Bool>.Binding? = nil, onOpenSummary: @escaping () -> Void,
         onChooseVehicle: @escaping () -> Void, onCommitPrice: @escaping (String) -> PriceEntryResult, onUseAverages: @escaping () -> Void,
         onUseLastPrice: (() -> PriceEntryResult)? = nil, refusal: FieldRefusal? = nil, drawsPriceFocused: Bool = false) {
        self.values = values
        self.priceFocus = priceFocus
        self.onOpenSummary = onOpenSummary
        self.onChooseVehicle = onChooseVehicle
        self.onCommitPrice = onCommitPrice
        self.onUseAverages = onUseAverages
        self.onUseLastPrice = onUseLastPrice
        self.drawsPriceFocused = drawsPriceFocused
        _refusal = State(initialValue: refusal)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            Rectangle().fill(IterTone.separator).frame(height: IterStroke.hairline).accessibilityHidden(true)
            pairGrid.frame(minHeight: Self.pairsMinHeight, alignment: .topLeading)
            if values.gasLine != nil || values.yourPrice != nil { priceLine }
            summaryRow
        }
    }

    /// Fuel, Lodging, Total. A pair opens Summary; Choose Vehicle, Fuel's caption with no vehicle, is its own button and calls the host's vehicle choice.
    var pairGrid: FactPairs {
        FactPairs([values.fuel, values.lodging, values.total].map(CostsFormat.fact), columns: 3,
                  onCaption: { _ in onChooseVehicle() }, onTap: { _ in onOpenSummary() })
    }

    /// Your price with the sentence of the last refusal, while the value is still the one refused against; nil with no vehicle.
    var priceField: InlineValueField? {
        values.yourPrice.map { price in
            InlineValueField(price, onCommit: { refusal = FieldRefusal(onCommitPrice($0), for: price) }, onUseAverages: onUseAverages,
                             errorMessage: FieldRefusal.message(refusal, showingWith: price),
                             onUseSuggestion: onUseLastPrice.map { use in { refusal = FieldRefusal(use(), for: price) } }, focus: priceFocus)
        }
    }

    /// The gas price line, and under it Your price on a line of its own, its label starting where "Gas price" starts: the two labels share
    /// one column, so the field he types in is found where the price is read (it sat at the row's trailing edge, away from the label it
    /// belongs to, and was hard to find). One field, whatever the width. An electric vehicle has no gas line: Your price, per kWh, alone.
    private var priceLine: some View {
        VStack(alignment: .leading, spacing: IterSpace.xs) {
            if let gasLine = values.gasLine { GasPriceLine(gasLine, onOpenSummary: onOpenSummary).iterProbe("costs.gasLine") }
            if let field = priceField {
                field.transformEnvironment(\.iterShowsFocusRing) { $0 = $0 || drawsPriceFocused }.iterProbe("costs.yourPrice")
            }
        }
    }

    /// The way to Summary, named, in every state of the bar: the pairs and the header's Days are its shortcuts.
    private var summaryRow: some View {
        Button(action: onOpenSummary) {
            HStack(spacing: IterSpace.sm) {
                Text(CostsWords.summary).font(IterFont.body).foregroundStyle(IterText.primary)
                Spacer(minLength: IterSpace.sm)
                Image(systemName: "chevron.right").font(IterFont.footnoteSemibold).foregroundStyle(IterText.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: IterSize.hitTargetPlatform)
            .iterFocusRing(cornerRadius: IterRadius.control)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityLabel(CostsWords.summary)
        .accessibilityHint(CostsWords.opensSummary)
        .iterProbe("costs.summary")
    }
}

/// An entry the model refused, and the value it was refused against: its sentence shows in the field's row until the value on show
/// changes (an entry taken, or a value set from elsewhere) or the next entry is taken. The Costs bar's Your price and Summary's fields.
struct FieldRefusal: Equatable {
    let message: String
    let value: PriceFieldValue

    /// nil when the model took the entry.
    init?(_ result: PriceEntryResult, for value: PriceFieldValue) {
        guard let message = result.message else { return nil }
        self.message = message
        self.value = value
    }

    /// The sentence, while `value` is still the one refused against.
    static func message(_ refusal: FieldRefusal?, showingWith value: PriceFieldValue) -> String? {
        refusal?.value == value ? refusal?.message : nil
    }
}

extension HorizontalAlignment {
    /// Where a gas line's source text starts: the Costs bar sets Your price under it (frame 15).
    static let costsSource = HorizontalAlignment(CostsSourceAlignment.self)
}

private enum CostsSourceAlignment: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.leading] }
}

/// A level's Gas price line (DESIGN 2.5, 6.6): its label (`caption`) and its one source (`footnote`, secondary), or "Gas prices" and their
/// count, which on the Costs bar opens Summary (frame 20's chevron); a grade note under it. The Day pane's never opens anything.
struct GasPriceLine: View {
    let value: GasLineValue
    var onOpenSummary: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ value: GasLineValue, onOpenSummary: (() -> Void)? = nil) {
        self.value = value
        self.onOpenSummary = onOpenSummary
    }

    /// Only a line that counts sources opens Summary, and only where someone opens it.
    var opensSummary: Bool { value.opensSummary && onOpenSummary != nil }

    /// "Gas price, EIA Rocky Mountain average, week of Jun 7"; "Gas prices, 2 sources".
    var spoken: String { CostsWords.pairSpoken(label: value.label, value: value.value, caption: value.gradeNote) }

    var body: some View {
        if opensSummary, let onOpenSummary {
            Button(action: onOpenSummary) {
                lines(chevron: true)
                    .frame(minHeight: IterSize.hitTargetPlatform, alignment: .leading)
                    .iterFocusRing(cornerRadius: IterRadius.control)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(CostsWords.opensSummary)
        } else {
            lines(chevron: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }

    /// Beside each other at the standard sizes; from accessibility1 the label on its own line over the source (DESIGN 9, RUL R6).
    private func lines(chevron: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if typeSize.isAccessibilitySize {
                label
                HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                    source
                    if chevron { sign }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                    label
                    source
                    if chevron { sign }
                }
            }
            if let note = value.gradeNote {
                Text(note).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var label: some View {
        Text(value.label).font(IterFont.caption).foregroundStyle(IterText.secondary).fixedSize().iterProbe("costs.gasLabel")
    }

    private var source: some View {
        Text(value.value).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
            .alignmentGuide(.costsSource) { $0[.leading] }
            .iterProbe("costs.gasSource")
    }

    private var sign: some View {
        Image(systemName: "chevron.right").font(IterFont.footnoteSemibold).foregroundStyle(IterText.tertiary)
            .accessibilityHidden(true)
    }
}

#Preview("Montana: one source, Your price empty") {
    CostsPreviewValues.montana.costsBar().padding().frame(width: 402)
}

#Preview("Your price focused: what it replaces") {
    CostsPreviewValues.montana.costsBar(drawsPriceFocused: true).padding().frame(width: 402)
}

#Preview("A price refused") {
    CostsPreviewValues.montana.costsBar(refused: true).padding().frame(width: 402)
}

#Preview("Mixed: Gas prices, 2 sources") {
    CostsPreviewValues.mixed.costsBar().padding().frame(width: 402)
}

#Preview("Sample trip: no vehicle, nothing priced") {
    CostsPreviewValues.sample.costsBar().padding().frame(width: 402)
}

#Preview("No vehicle: Total is Lodging") {
    CostsPreviewValues.noVehicle.costsBar().padding().frame(width: 402)
}

#Preview("A leg with no price") {
    CostsPreviewValues.partlyPriced.costsBar().padding().frame(width: 402)
}

#Preview("A drive loading") {
    CostsPreviewValues.drivesLoading.costsBar().padding().frame(width: 402)
}

#Preview("Finding the regional price") {
    CostsPreviewValues.finding.costsBar().padding().frame(width: 402)
}

#Preview("Regional averages off: the last price offered") {
    CostsPreviewValues.regionalOff.costsBar().padding().frame(width: 402)
}

#Preview("Your price typed, Use Averages") {
    CostsPreviewValues.typed.costsBar().padding().frame(width: 402)
}

#Preview("Electric: per kWh only") {
    CostsPreviewValues.electric.costsBar().padding().frame(width: 402)
}
