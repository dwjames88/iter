import IterCosts
import IterFeatures
import IterUI
import SwiftUI

/// Trip Settings' Route and Fuel range check rows (DESIGN 2.13, 6.7; R12-1): the Route section, which the page shows only where its host's
/// routing uses it, and the Fuel range check in Vehicle and fuel, after Economy. Every word is the model's or `CostsWords`'.
extension TripSettingsPage {
    /// Avoid tolls and Avoid highways, under the section's foot.
    func routeSection(_ v: TripSettingsValues) -> some View {
        Section {
            switchRow(CostsWords.avoidTollsRow, isOn: v.avoidTolls) { model.setAvoidTolls($0) }.iterProbe("settings.avoidTolls")
            switchRow(CostsWords.avoidHighwaysRow, isOn: v.avoidHighways) { model.setAvoidHighways($0) }.iterProbe("settings.avoidHighways")
        } header: {
            Text(CostsWords.routeSection)
        } footer: {
            Text(CostsWords.routeFoot).iterProbe("settings.routeFoot")
        }
    }

    /// The switch; while it is on, the reserve's stepper or, when the vehicle lacks the figure, a row that opens its form; then the foot.
    @ViewBuilder func fuelRangeRows(_ range: FuelRangeRowValue) -> some View {
        switchRow(CostsWords.fuelRangeCheckRow, isOn: range.isOn) { model.setFuelRangeCheck($0) }.iterProbe("settings.fuelRange")
        if let needs = range.needs {
            if let onEditVehicle {
                drillIn(needs, value: "", hint: CostsWords.Garage.opensVehicle) { onEditVehicle(range.vehicleID) }.iterProbe("settings.fuelRangeNeeds")
            } else {
                Text(needs).frame(minHeight: IterSize.hitTargetPlatform).iterProbe("settings.fuelRangeNeeds")
            }
        } else if let text = range.reserveText, let reserve = range.reserve {
            // A press goes to the nearest step in its direction, from the stored figure as it is (17% → 20% or 15%); past an end it is disabled.
            Stepper(label: { LabeledContent(CostsWords.reserveRow) { Text(text).monospacedDigit() } },
                    onIncrement: FuelRangeRowValue.step(from: reserve, up: true) == nil ? nil : { model.stepFuelReserve(up: true) },
                    onDecrement: FuelRangeRowValue.step(from: reserve, up: false) == nil ? nil : { model.stepFuelReserve(up: false) })
            .frame(minHeight: IterSize.hitTargetPlatform)
            .accessibilityLabel(CostsWords.reserveRow)
            .accessibilityValue(text)
            .iterProbe("settings.reserve")
        }
        if let foot = range.foot {
            Text(foot).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
                .iterProbe("settings.fuelRangeFoot")
        }
    }

    /// A row named on its leading edge with a switch on its trailing one, at least the platform's minimum target high.
    private func switchRow(_ title: String, isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { set($0) })).toggleStyle(.switch).frame(minHeight: IterSize.hitTargetPlatform)
    }
}

extension TripSettingsForm {
    /// The pages a close takes off the stack: those above the page that pushed the Garage's (the chooser at depth 1, the sheet's own page
    /// at 0 for the range row's vehicle form); none when the system Back has already gone below it.
    static func pops(pathCount: Int, returnDepth: Int) -> Int { max(0, pathCount - returnDepth) }
}
