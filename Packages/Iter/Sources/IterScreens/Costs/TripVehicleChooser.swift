import IterFeatures
import IterUI
import SwiftUI

/// The trip's vehicle chooser on its own: what Summary's Vehicle row and the Costs bar's Choose Vehicle push on
/// the trip's stack. The Garage's rows, the trip's vehicle marked; a tap writes it at once (`TripCostsModel.setVehicle`, one undo step
/// "Change Vehicle" that also clears the trip's grade) and comes back. Add Vehicle pushes the EPA picker on the same stack, and a vehicle
/// added there is the trip's when the picker closes; each row's Edit pushes its form, whose Delete Vehicle deletes the vehicle at once (one
/// undo step; no trip field is rewritten, so its Undo also brings back the trip's choice of it); with an empty Garage, the Garage's empty
/// state with Add Vehicle alone. It holds nothing of Trip Settings, whose sheet draws the same rows (`VehicleChooser`) over its draft.
public struct TripVehicleChooser: View {
    let costs: TripCostsModel
    let garage: GarageModel
    let makePicker: @MainActor () -> VehiclePickerModel?
    let makeForm: @MainActor (UUID) -> VehicleFormModel?
    /// The Garage's page pushed over the chooser; nil pops it, and every page it pushed, back to the chooser.
    @State private var route: VehicleRoute?

    /// `costs`: the trip's cost model. `garage`: the window's Garage model, whose rows the chooser draws. `makePicker`, `makeForm`: the
    /// Garage's models for Add Vehicle and Edit Vehicle, made for each push, with the window's undo manager.
    public init(costs: TripCostsModel, garage: GarageModel, makePicker: @escaping @MainActor () -> VehiclePickerModel?,
                makeForm: @escaping @MainActor (UUID) -> VehicleFormModel?) {
        self.costs = costs
        self.garage = garage
        self.makePicker = makePicker
        self.makeForm = makeForm
    }

    public var body: some View {
        VehicleChooser(rows: garage.chooserRows, chosen: costs.inputs?.vehicle?.id, onChoose: { Self.choose($0, on: costs) },
                       onAddVehicle: { route = .add }, onEditVehicle: { route = .edit($0) })
            .navigationDestination(item: $route) { route in
                VehicleRoutePage(route: route, picker: makePicker, form: makeForm, onClose: { closed($0, adding: route == .add) })
            }
    }

    /// The Garage's page closed (Add, Save, Cancel, Delete Vehicle): back to the chooser, and a vehicle just added is the trip's
    /// (`VehicleChooser.vehicleToChoose`).
    private func closed(_ saved: UUID?, adding: Bool) {
        if let id = VehicleChooser.vehicleToChoose(adding: adding, saved: saved) { Self.choose(id, on: costs) }
        route = nil
    }

    /// The trip's vehicle, written at once: one undo step on the window's manager the cost model holds.
    static func choose(_ id: UUID, on costs: TripCostsModel) { costs.setVehicle(id) }
}
