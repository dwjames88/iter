import IterFeatures
import IterUI
import SwiftUI

/// A stop's road section: module 2a's costs part, This stop (DESIGN 2.4), in 2.4's order. At a Fuel stop of a trip that is not electric
/// (never at a Charge stop; the model says which) **Price here** comes first, the field where the price on the pump goes: under the
/// header "Price here", labelled with the grade the trip is costed at ("Regular [$3.199] per gallon"), with Clear once a price is typed;
/// with no vehicle yet, the field labels itself "Price here" (no header over it) and Choose Vehicle follows it. Then the three distances,
/// Kind (Fuel, then Charge, among the model's roles); under Kind, at a Charge stop of a trip with no vehicle, Choose Vehicle alone (a
/// Charge stop never takes a price), or the model's line when the stop's role does not refill the trip's vehicle (`refillNote`, one line
/// in secondary text, read as plain text after Kind); and Skip this stop. Every edit is written at once (2.8). The window picker, set-up,
/// walk-in, dwell and note are the place card's, under this.
public struct ThisStopRoadSection: View {
    let model: StopRoadModel
    let onChooseVehicle: () -> Void
    let priceFocus: FocusState<Bool>.Binding?
    @State private var refused: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// `onChooseVehicle`: the host's Garage chooser for this trip. `priceFocus`: the host's focus for Price here, so it can open the card
    /// with the cursor in the field; nil, the field keeps its own.
    public init(model: StopRoadModel, onChooseVehicle: @escaping () -> Void, priceFocus: FocusState<Bool>.Binding? = nil) {
        self.init(model: model, onChooseVehicle: onChooseVehicle, priceFocus: priceFocus, refused: nil)
    }

    /// `refused` is for previews and references: the sentence the model gave for a price it refused.
    init(model: StopRoadModel, onChooseVehicle: @escaping () -> Void, priceFocus: FocusState<Bool>.Binding? = nil, refused: String?) {
        self.model = model
        self.onChooseVehicle = onChooseVehicle
        self.priceFocus = priceFocus
        _refused = State(initialValue: refused)
    }

    public var body: some View {
        if let v = model.values {
            VStack(alignment: .leading, spacing: IterSpace.md) {
                if v.priceHere != nil || Self.chooseVehiclePlace(v) == .priceHere { priceHere(v).iterProbe("road.priceHere") }
                if let distances = v.threeDistances {
                    Text(distances).font(IterFont.footnote).foregroundStyle(IterText.secondary).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .iterProbe("road.distances")
                }
                kindRow(v)
                    .frame(minHeight: IterSize.hitTargetPlatform)
                    .iterProbe("road.kind")
                if Self.chooseVehiclePlace(v) == .underKind { chooseVehicle }
                if let note = v.refillNote {
                    // The model's words (`StopRoadValues.refillNote`), with no Price here above: a Fuel stop on an electric trip, or a
                    // Charge stop on a trip whose vehicle takes fuel. Plain text, so VoiceOver reads it as it is, after Kind.
                    Text(note).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .iterProbe("road.refillNote")
                }
                Toggle(isOn: Binding(get: { v.isSkipped }, set: { model.setSkipped($0) })) {
                    Text(CostsWords.skipThisStop).font(IterFont.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .frame(minHeight: IterSize.hitTargetPlatform)
                .iterProbe("road.skip")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
        }
    }

    /// A typed Price here is taken only while the model still offers the field: at a Fuel stop of a trip that is not electric. A role
    /// changed under a half-typed figure (to Charge, which never takes a price, or any other kind) drops it with the field.
    static func takesPriceHere(_ values: StopRoadValues?) -> Bool { values?.priceHere != nil }

    /// Where Choose Vehicle goes when the model shows it (a Fuel or Charge stop of a trip with no vehicle): where the model offers a price
    /// (a Fuel stop), in Price here's block, after the field; where it offers none (a Charge stop, which never takes a price), alone under
    /// Kind. Whether a price is offered is the model's one rule (`priceHere`); the view keeps no copy of it.
    enum ChooseVehiclePlace: Equatable { case priceHere, underKind }

    static func chooseVehiclePlace(_ v: StopRoadValues) -> ChooseVehiclePlace? {
        guard v.showsChooseVehicle else { return nil }
        return v.priceHere != nil ? .priceHere : .underKind
    }

    /// Kind: its name beside its menu, and from accessibility1 the name over the menu, so the menu cannot squeeze the word (DESIGN 9: a row
    /// that puts a label and a control on one line stacks them, label first, at the accessibility sizes).
    @ViewBuilder
    private func kindRow(_ v: StopRoadValues) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: IterSpace.xs) {
                kindLabel
                kindMenu(v)
            }
        } else {
            HStack(spacing: IterSpace.md) {
                kindLabel
                Spacer(minLength: IterSpace.md)
                kindMenu(v)
            }
        }
    }

    private var kindLabel: some View {
        Text(CostsWords.kindRow).font(IterFont.subheadline).accessibilityHidden(true).iterProbe("road.kindLabel")
    }

    private func kindMenu(_ v: StopRoadValues) -> some View {
        Picker(CostsWords.kindRow, selection: Binding(get: { v.role }, set: { model.setRole($0) })) {
            ForEach(v.roles, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize().iterProbe("road.kindMenu")
    }

    private var chooseVehicle: some View {
        Button(CostsWords.chooseVehicle, action: onChooseVehicle).buttonStyle(.bordered).controlSize(.large)
            .iterProbe("road.chooseVehicle")
    }

    /// Price here (2.4): the header and the field, with Clear beside it once a price is typed. With no vehicle the field's own label is
    /// "Price here" (it has no grade to name), so no header repeats it, and Choose Vehicle follows the field.
    private func priceHere(_ v: StopRoadValues) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            if !v.showsChooseVehicle {
                Text(CostsWords.priceHere).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary).accessibilityAddTraits(.isHeader)
                    .iterProbe("road.priceHere.header")
            }
            if let field = v.priceHere {
                HStack(alignment: .top, spacing: IterSpace.sm) {
                    InlineValueField(field, onCommit: { text in
                        // A field that went away with its role (Fuel to Charge, or to any other kind) commits nothing as it goes.
                        guard Self.takesPriceHere(model.values) else { return }
                        refused = model.setPriceHere(text).message
                    }, errorMessage: refused, focus: priceFocus)
                        .onChange(of: field.text) { refused = nil }
                        .onChange(of: field.unit) { refused = nil }
                        .environment(\.iterProbePrefix, "road.")
                    if field.text != nil {
                        Spacer(minLength: 0)
                        Button(CostsWords.clearPrice) {
                            model.clearPriceHere()
                            refused = nil
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .iterProbe("road.clear")
                    }
                }
            }
            if Self.chooseVehiclePlace(v) == .priceHere { chooseVehicle }
        }
    }
}

#Preview("Libby, a Fuel stop") {
    IterUI.ModuleCard(title: CostsWords.thisStop) { ThisStopRoadSection(model: CostsSettingsSample.montanaLoop().road(.libby), onChooseVehicle: {}) }
        .padding()
}

#Preview("Libby, a price typed") {
    IterUI.ModuleCard(title: CostsWords.thisStop) { ThisStopRoadSection(model: CostsSettingsSample.libbyTyped().road(.libby), onChooseVehicle: {}) }
        .padding()
}

#Preview("Libby, a price refused") {
    let model = CostsSettingsSample.montanaLoop().road(.libby)
    IterUI.ModuleCard(title: CostsWords.thisStop) {
        ThisStopRoadSection(model: model, onChooseVehicle: {}, refused: model.setPriceHere("35").message)
    }
    .padding()
}

#Preview("Libby, no vehicle: Price here and Choose Vehicle") {
    IterUI.ModuleCard(title: CostsWords.thisStop) { ThisStopRoadSection(model: CostsSettingsSample.noVehicle().road(.libby), onChooseVehicle: {}) }
        .padding()
}

#Preview("Libby, a Charge stop, no vehicle") {
    IterUI.ModuleCard(title: CostsWords.thisStop) {
        ThisStopRoadSection(model: CostsSettingsSample.noVehicle(libby: .charge).road(.libby), onChooseVehicle: {})
    }
    .padding()
}

#Preview("Libby, skipped") {
    IterUI.ModuleCard(title: CostsWords.thisStop) { ThisStopRoadSection(model: CostsSettingsSample.libbySkipped().road(.libby), onChooseVehicle: {}) }
        .padding()
}

#Preview("Libby, a Charge stop on the electric trip") {
    IterUI.ModuleCard(title: CostsWords.thisStop) {
        ThisStopRoadSection(model: CostsSettingsSample.electric(libby: .charge).road(.libby), onChooseVehicle: {})
    }
    .padding()
}

#Preview("Libby, a Fuel stop on the electric trip: not a refill") {
    IterUI.ModuleCard(title: CostsWords.thisStop) { ThisStopRoadSection(model: CostsSettingsSample.electric().road(.libby), onChooseVehicle: {}) }
        .padding()
}

#Preview("Sandpoint, not a Fuel stop") {
    IterUI.ModuleCard(title: CostsWords.thisStop) {
        ThisStopRoadSection(model: CostsSettingsSample.montanaLoop().road(.sandpoint), onChooseVehicle: {})
    }
    .padding()
}
