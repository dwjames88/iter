import SwiftUI
import IterFeatures
import IterScreens

/// A New Trip request read off `AppNavigator.sheet`, identified by what it asks for so the sheet is one presentation.
struct NewTripRequest: Identifiable, Equatable {
    var templateID: String?
    var firstPlace: UUID?
    var id: String { (templateID ?? "-") + (firstPlace?.uuidString ?? "-") }
}

/// Every sheet the new shell presents over the panel, as one `Identifiable` so a window has one `.sheet(item:)` (a view cannot present two): New Trip
/// (`AppNavigator.sheet`), and the road-trip sheets, the vehicle sheet and Trip Settings, and the place editor (`AppNavigator.panelSheet`).
enum Shell2SheetRequest: Identifiable, Equatable {
    case newTrip(NewTripRequest)
    case vehicle(editing: UUID?, chooseFor: UUID?)
    case tripSettings(UUID)
    case placeEditor(UUID)

    var id: String {
        switch self {
        case .newTrip(let request): "newTrip-\(request.id)"
        case .vehicle(let editing, let chooseFor): "vehicle-\(editing?.uuidString ?? "-")-\(chooseFor?.uuidString ?? "-")"
        case .tripSettings(let trip): "tripSettings-\(trip.uuidString)"
        case .placeEditor(let place): "placeEditor-\(place.uuidString)"
        }
    }

    /// What the navigator asks for now: the road-trip sheet when there is one, else New Trip. nil when nothing is asked for, and for Trip Settings whose
    /// trip has left the library (deleted from another window while the sheet was up): it closes without asking, with nothing written (A71).
    @MainActor static func make(sheet: AppSheet?, panelSheet: PanelSheet?, library: LibraryModel) -> Shell2SheetRequest? {
        switch panelSheet {
        case .vehicle(let editing, let chooseFor)?: return .vehicle(editing: editing, chooseFor: chooseFor)
        case .tripSettings(let trip)?: return library.trips.contains { $0.id == trip } ? .tripSettings(trip) : nil
        // The place editor, for a place that has left the library (deleted from another window while the sheet was up): it closes without asking.
        case .placeEditor(let place)?: return library.placeEdit(id: place) != nil ? .placeEditor(place) : nil
        case nil: break
        }
        if case .newTrip(let template, let place)? = sheet { return .newTrip(NewTripRequest(templateID: template, firstPlace: place)) }
        return nil
    }
}

/// The models a presented sheet holds, made when it is asked for and kept until it closes: a sheet's content closure runs on every redraw of its host,
/// and a model made there would be a new, empty draft each time (tc4e/API.md "How to present it").
@MainActor
public final class Shell2SheetModels {
    private let models: PanelModels
    public let vehicle: VehicleModels
    private var tripSettings: [UUID: TripSettingsModel] = [:]

    init(models: PanelModels) {
        self.models = models
        vehicle = VehicleModels(container: models.container, undoManager: models.undoManager)
    }

    /// The window's own manager, for the models made from now on and the ones already made.
    func adopt(undoManager manager: UndoManager?) {
        vehicle.undoManager = manager
        for model in tripSettings.values { model.undoManager = manager }
    }

    /// Trip Settings' model for `trip`: one per open sheet, made over the container's one store with the trip's cost model and the window's undo manager
    /// (Done's one step goes on it, the library's writes included). nil with no store or when the trip is gone.
    public func tripSettingsModel(for trip: UUID) -> TripSettingsModel? {
        if let model = tripSettings[trip] { return model }
        guard let store = models.container.costsStore, let costs = models.costsModel(for: trip),
              let model = models.container.makeTripSettingsModel(tripID: trip, store: store, costs: costs, undoManager: models.undoManager) else { return nil }
        tripSettings[trip] = model
        return model
    }

    /// The sheet closed: its drafts go.
    public func reset() {
        vehicle.reset()
        tripSettings = [:]
    }
}

extension View {
    /// Presents what the panel asks for through `AppNavigator`: New Trip, which Home's button and the place card's "New Trip…" ask for, the road-trip
    /// sheets, the vehicle sheet and Trip Settings, and the place editor (the place card's More ▸ Edit Place). The other requests (Change Dates, import) are
    /// phase 2's and are not presented.
    /// Apply it to the view that presents sheets in the shell: on the iPhone, inside the panel's own sheet (a view cannot present two), on the iPad and
    /// the Mac, on the split view.
    public func shell2Sheets(_ shell: Shell2) -> some View { modifier(Shell2Sheets(shell: shell)) }
}

struct Shell2Sheets: ViewModifier {
    let shell: Shell2

    /// The request is read here, in `body`, so a change of `AppNavigator.sheet` or `panelSheet` re-evaluates it (a binding's getter is called by the
    /// sheet modifier outside the body's tracking and would never be seen to change).
    func body(content: Content) -> some View {
        let navigator = shell.navigator
        let request = Shell2SheetRequest.make(sheet: navigator.sheet, panelSheet: navigator.panelSheet, library: shell.models.library)
        let binding = Binding<Shell2SheetRequest?>(get: { request }, set: { new in
            guard new == nil else { return }
            if case .newTrip? = navigator.sheet { navigator.sheet = nil }
            navigator.panelSheet = nil
            shell.sheetModels.reset()
        })
        return content
            .sheet(item: binding) { request in sheet(for: request) }
            // A Trip Settings whose trip left the library closes: the request above is already nil, and the navigator's own is cleared with it.
            .onChange(of: request == nil) { _, gone in if gone, navigator.panelSheet != nil { navigator.panelSheet = nil; shell.sheetModels.reset() } }
    }

    @ViewBuilder private func sheet(for request: Shell2SheetRequest) -> some View {
        switch request {
        case .newTrip(let request):
            let sheet = NewTripSheet(library: shell.models.library, templateID: request.templateID, firstPlace: request.firstPlace) { id in
                shell.navigator.sheet = nil
                shell.navigator.showTrip(id)
            }
            #if os(iOS)
            NavigationStack { sheet }.presentationDetents([.large])
            #else
            sheet
            #endif
        case .vehicle(let editing, let chooseFor):
            VehicleRequestSheet(request: VehicleRequest(editing: editing), models: shell.sheetModels.vehicle) { saved in
                // A vehicle added from the trip's chooser becomes the trip's (the Mac's chooser, whose Garage pages are this sheet).
                if editing == nil, let saved, let chooseFor { shell.models.costsModel(for: chooseFor)?.setVehicle(saved) }
                shell.closePanelSheet()
            }
            #if os(iOS)
            .presentationDetents([.large])
            #endif
        case .placeEditor(let place):
            let editor = PlaceEditorSheet(library: shell.models.library, placeID: place)
            #if os(iOS)
            editor.presentationDetents([.large])
            #else
            editor
            #endif
        case .tripSettings(let trip):
            if let model = shell.sheetModels.tripSettingsModel(for: trip) {
                TripSettingsForm(model: model, makePicker: { shell.models.makeVehiclePicker() }, makeForm: { shell.models.makeVehicleForm($0) },
                                 useCurrentLocation: { await shell.saveCurrentLocationAsPlace() }, searchStartPlace: nil, showsDriveIntoNewArea: false)
                    .onAppear { shell.models.showsCosts(for: trip) }
                    .onDisappear { shell.models.hidesCosts(for: trip) }
                    #if os(iOS)
                    .presentationDetents([.large])
                    #endif
            }
        }
    }
}
