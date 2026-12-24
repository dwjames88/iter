import SwiftUI
import IterFeatures
import IterScreens

/// What a vehicle sheet is asked for: the EPA picker (Add Vehicle) or the form of a Garage vehicle (Edit Vehicle). `Identifiable`, so a host presents it by
/// item (`.sheet(item:)`): one double-click on a Mac row can call the row's open up to three times for one id (tc4d/API.md), and the same item is one sheet.
public enum VehicleRequest: Hashable, Identifiable, Sendable {
    case add
    case edit(UUID)

    public var id: String {
        switch self {
        case .add: "add"
        case .edit(let id): "edit-\(id.uuidString)"
        }
    }

    /// The request a `PanelSheet.vehicle(editing:)` makes.
    public init(editing id: UUID?) { self = id.map(VehicleRequest.edit) ?? .add }
}

/// The models behind a vehicle sheet and the Garage list, made once per window and per sheet: a sheet's content closure is re-run whenever its host
/// redraws, so a model made there would be a new, empty draft each time. Held here, a form or picker made for a request is the same object until the
/// sheet closes (`reset`), and the Garage model is the window's one. The window's undo manager is given to every model, and to the ones already made.
/// nil models with no costs store: nothing is reachable without one.
@MainActor
public final class VehicleModels {
    private let container: AppContainer
    private var garage: GarageModel?
    private var picker: VehiclePickerModel?
    private var forms: [UUID: VehicleFormModel] = [:]

    /// The window's own manager (never another window's): an edit made in the sheet is undone in the window that made it.
    public weak var undoManager: UndoManager? {
        didSet {
            garage?.undoManager = undoManager
            picker?.undoManager = undoManager
            for form in forms.values { form.undoManager = undoManager }
        }
    }

    public init(container: AppContainer, undoManager: UndoManager? = nil) {
        self.container = container
        self.undoManager = undoManager
    }

    /// The window's Garage model, the one list every row of the Garage reads.
    public func garageModel() -> GarageModel? {
        if let garage { return garage }
        garage = container.makeGarageModel(store: container.costsStore, undoManager: undoManager)
        return garage
    }

    /// The EPA picker for Add Vehicle: one per open sheet.
    public func pickerModel() -> VehiclePickerModel? {
        if let picker { return picker }
        picker = container.makeVehiclePickerModel(store: container.costsStore, undoManager: undoManager)
        return picker
    }

    /// The form of the Garage vehicle `id`: one per open sheet. nil when the vehicle is gone.
    public func formModel(_ id: UUID) -> VehicleFormModel? {
        if let form = forms[id] { return form }
        guard let form = container.makeVehicleFormModel(store: container.costsStore, editing: id, undoManager: undoManager) else { return nil }
        forms[id] = form
        return form
    }

    /// The sheet closed: its picker and forms (drafts) go. The Garage model stays.
    public func reset() {
        picker = nil
        forms = [:]
    }
}

/// The vehicle sheet for a request: `VehicleSheet(picker:)` or `VehicleSheet(form:)`, over the models `VehicleModels` holds. Brings its own navigation stack.
/// `onClose(id)` is the sheet's answer: the saved vehicle's id after Add or Save, nil after Cancel, Discard Changes or Delete Vehicle.
public struct VehicleRequestSheet: View {
    let request: VehicleRequest
    let models: VehicleModels
    let onClose: (UUID?) -> Void

    public init(request: VehicleRequest, models: VehicleModels, onClose: @escaping (UUID?) -> Void) {
        self.request = request
        self.models = models
        self.onClose = onClose
    }

    public var body: some View {
        switch request {
        case .add:
            if let picker = models.pickerModel() { VehicleSheet(picker: picker, onClose: onClose) }
        case .edit(let id):
            if let form = models.formModel(id) { VehicleSheet(form: form, onClose: onClose) }
        }
    }
}
