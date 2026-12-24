import IterCosts
import IterFeatures
import IterModel
import IterSources
import IterUI
import SwiftUI

/// Go ▸ Fuel (DESIGN 7.1, 6.6, R12-3, R12-5): "Fuel", the next leg's fuel exactly as its drive row shows it, "1.8 gal · $5.58 at $3.098",
/// and under it, as the one fuel figure on the screen, its source, "EIA Rocky Mountain average, week of Jun 7", on one line or in the
/// model's own lines where the column is narrower ("Libby," / "entered Jun 11"); never split here. A leg whose regional price is being
/// found reads "5.5 gal · –" over "Finding the regional price…", with nothing to add. An electric vehicle names no source. No vehicle:
/// Choose Vehicle. Nothing after the line says the drive is an estimate: the tray's "Drive · estimated" does.
///
/// **Price here** (R19-5) shows where the host gives both the field (`value.priceHere`, the Fuel stop's `StopRoadModel`'s) and
/// `onCommitPriceHere`: on Go, at a Fuel stop of a trip that is not electric. With no vehicle it is drawn under Choose Vehicle, per
/// gallon with no grade: the model hands both over, and the view draws each it is given. Whether it is offered is the model's one rule
/// (`StopRoadModel.offersPriceHere(for:)`); the view never decides it. On a Fuel stop's own card the host builds the value with
/// `priceHere: nil`, because module 2a's `ThisStopRoadSection` already carries the stop's Price here there, and one card has one field.
struct FuelModule: View {
    let value: FuelModuleValue
    let onChooseVehicle: () -> Void
    let onCommitPriceHere: ((String) -> PriceEntryResult)?
    let onClearPriceHere: (() -> Void)?
    let priceFocus: FocusState<Bool>.Binding?
    @State private var refusal: FieldRefusal?

    /// `onChooseVehicle`: the Garage chooser for the trip, as the Costs bar's. `onCommitPriceHere`: the Fuel stop's `StopRoadModel.setPriceHere`;
    /// `onClearPriceHere`: its `clearPriceHere`. `priceFocus`: the host's focus for the field, as `ThisStopRoadSection`'s.
    init(_ value: FuelModuleValue, onChooseVehicle: @escaping () -> Void, onCommitPriceHere: ((String) -> PriceEntryResult)? = nil,
         onClearPriceHere: (() -> Void)? = nil, priceFocus: FocusState<Bool>.Binding? = nil) {
        self.value = value
        self.onChooseVehicle = onChooseVehicle
        self.onCommitPriceHere = onCommitPriceHere
        self.onClearPriceHere = onClearPriceHere
        self.priceFocus = priceFocus
    }

    /// The field is drawn only when the value carries one (the model gives none for an electric vehicle) and there is somewhere to send
    /// what is typed. No check of the vehicle here: that is the model's.
    var priceField: PriceFieldValue? { onCommitPriceHere == nil ? nil : value.priceHere }

    /// What VoiceOver reads for the line and its source: the model's one sentence (R12-8's spoken price), never the drawn text.
    var spokenLine: String? { value.line.map { value.spoken ?? $0 } }

    var body: some View {
        IterUI.ModuleCard(title: value.title) {
            VStack(alignment: .leading, spacing: IterSpace.md) {
                if let line = value.line { readout(line) }
                if value.showsChooseVehicle {
                    Button(CostsWords.chooseVehicle, action: onChooseVehicle).buttonStyle(.bordered).controlSize(.large)
                        .iterProbe("go.fuel.chooseVehicle")
                }
                if let field = priceField, let onCommitPriceHere { priceHere(field, commit: onCommitPriceHere) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }

    private func readout(_ line: String) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.xxs) {
            Text(line).font(IterFont.subheadline).foregroundStyle(IterText.primary).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            if let source = value.source {
                ViewThatFits(in: .horizontal) {
                    sourceText(source).fixedSize()
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(value.sourceLines.enumerated()), id: \.offset) { sourceText($0.element) }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLine ?? line)
    }

    private func sourceText(_ text: String) -> some View {
        Text(text).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// Price here (2.4, 7.1): the field labelled with the grade, its caption, Clear once a price is typed; a refused entry's sentence under
    /// it while the value on show is the one it was refused against. The module's "Price here" heading is drawn over a row labelled with
    /// something else (the grade); with no vehicle the row's own label is "Price here", so the words are drawn once, as the stop's road
    /// section draws them (R19-5).
    private func priceHere(_ field: PriceFieldValue, commit: @escaping (String) -> PriceEntryResult) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            if field.label != CostsWords.priceHere {
                Text(CostsWords.priceHere).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary).accessibilityAddTraits(.isHeader)
                    .iterProbe("go.fuel.priceHereHeader")
            }
            HStack(alignment: .top, spacing: IterSpace.sm) {
                InlineValueField(field, onCommit: { refusal = FieldRefusal(commit($0), for: field) },
                                 errorMessage: FieldRefusal.message(refusal, showingWith: field), focus: priceFocus)
                    .environment(\.iterProbePrefix, "go.fuel.")
                if field.text != nil, let onClearPriceHere {
                    Spacer(minLength: 0)
                    Button(CostsWords.clearPrice) {
                        onClearPriceHere()
                        refusal = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .iterProbe("go.fuel.clear")
                }
            }
        }
    }
}

// MARK: - The states the previews and references draw

/// Go's Fuel on the Montana sample (SAMPLE-DATA 6) as its trip-cost model builds it, the Fuel stop's field from its `StopRoadModel`
/// (`CostsSettingsSample`). Every value is the models'.
@MainActor
enum FuelSamples {
    /// The drive from Logan Pass: "1.8 gal · $5.58 at $3.098", "EIA Rocky Mountain average, week of Jun 7".
    static func average() -> FuelModuleValue? { CostsSettingsSample.montanaLoop().costs.fuel(forDriveAt: 1, priceHere: nil) }

    /// At Libby, a Fuel stop, leaving for Sandpoint: with its own $3.199 typed ("3.3 gal · $10.56 at $3.199", "Libby, entered Jun 11",
    /// the field "Entered Jun 11 · used on 2 legs"), or before (the average, the empty field and its caption).
    static func atLibby(typed: Bool) -> FuelModuleValue? {
        let sample = typed ? CostsSettingsSample.libbyTyped() : .montanaLoop()
        return sample.costs.fuel(forDriveAt: 3, priceHere: sample.road(.libby).values?.priceHere)
    }

    /// The week's average not answered yet: "5.5 gal · –", "Finding the regional price…".
    static func finding() -> FuelModuleValue? {
        CostsSettingsSample(regional: .live(NobodyAnswers())).costs.fuel(forDriveAt: 0, priceHere: nil)
    }

    /// An empty Garage: Choose Vehicle, the drive from Logan Pass; `atLibby`, the drive from Libby, a Fuel stop, with Libby's own field as
    /// its road section gives it with no vehicle ("Price here", per gallon, no grade), which the model hands on beside Choose Vehicle.
    static func noVehicle(atLibby: Bool = false) -> FuelModuleValue? {
        let sample = CostsSettingsSample.noVehicle()
        return sample.costs.fuel(forDriveAt: atLibby ? 3 : 1, priceHere: atLibby ? sample.road(.libby).values?.priceHere : nil)
    }

    /// Libby's Price here as its `StopRoadModel` gives it on the Montana sample, with the Camry: a gas field, nothing typed.
    static func libbyField() -> PriceFieldValue? { CostsSettingsSample.montanaLoop().road(.libby).values?.priceHere }

    /// "Test EV", 25.0 kWh/100 mi at $0.160 a kWh: the line, no source (nothing gas-shaped, R12-5).
    static func electric(priceHere: PriceFieldValue? = nil) -> (value: FuelModuleValue?, driveLine: String?) {
        let sample = CostsSettingsSample { montana, seed in
            let car = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25)
            seed.vehicles = [GarageVehicle(vehicle: car, isDefault: true, createdAt: montana.typedAt, updatedAt: montana.typedAt)]
            seed.trips[montana.trip.id] = TripCostFields(electricityPriceMilli: 160)
        }
        return (sample.costs.fuel(forDriveAt: 1, priceHere: priceHere), sample.costs.driveFuel[1].fuelLine)
    }
}

/// A regional source nobody asks: the sample's model is never opened, so its legs wait for the week's figure.
private struct NobodyAnswers: FuelPriceProviding {
    var descriptor: SourceDescriptor { SourceCatalogue.eiaRetailFuel }
    func prices(for grade: FuelPriceGrade) async -> [FuelPrice] { [] }
}

#Preview("A regional average") {
    if let value = FuelSamples.average() { FuelModule(value, onChooseVehicle: {}).padding().frame(width: 440) }
}

#Preview("At Libby, its own price") {
    if let value = FuelSamples.atLibby(typed: true) {
        FuelModule(value, onChooseVehicle: {}, onCommitPriceHere: { _ in .saved }, onClearPriceHere: {}).padding().frame(width: 440)
    }
}

#Preview("At Libby, nothing typed") {
    if let value = FuelSamples.atLibby(typed: false) {
        FuelModule(value, onChooseVehicle: {}, onCommitPriceHere: { _ in .saved }, onClearPriceHere: {}).padding().frame(width: 440)
    }
}

#Preview("Finding the regional price") {
    if let value = FuelSamples.finding() { FuelModule(value, onChooseVehicle: {}).padding().frame(width: 440) }
}

#Preview("No vehicle") {
    if let value = FuelSamples.noVehicle() { FuelModule(value, onChooseVehicle: {}).padding().frame(width: 440) }
}

#Preview("No vehicle, at Libby") {
    if let value = FuelSamples.noVehicle(atLibby: true) {
        FuelModule(value, onChooseVehicle: {}, onCommitPriceHere: { _ in .saved }, onClearPriceHere: {}).padding().frame(width: 440)
    }
}

#Preview("Electric") {
    if let value = FuelSamples.electric().value { FuelModule(value, onChooseVehicle: {}).padding().frame(width: 440) }
}
