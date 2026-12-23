import SwiftUI
import IterFeatures
import IterScreens
import IterShell

/// Settings ▸ Garage (DESIGN 2.14): the vehicles, over the container's one costs store and with THIS window's undo manager, so a Garage edit is undone
/// in the Settings window that made it. Add Vehicle opens the EPA picker and a row opens its form, each as a window sheet presented by item (one
/// double-click may call the row's open up to three times for one id: the same item is one sheet). The pane exists only while the container has a store.
struct GarageSettingsPane: View {
    @State private var models: VehicleModels
    @State private var request: VehicleRequest?
    @Environment(\.undoManager) private var undoManager

    /// `opening`: a request already open (a test's; the app opens none).
    init(container: AppContainer, opening: VehicleRequest? = nil) {
        _models = State(initialValue: VehicleModels(container: container))
        _request = State(initialValue: opening)
    }

    var body: some View {
        Group {
            if let garage = models.garageModel() {
                GarageView(model: garage, onAdd: { request = .add }, onEdit: { request = .edit($0) })
            }
        }
        .sheet(item: $request, onDismiss: { models.reset() }) { request in
            VehicleRequestSheet(request: request, models: models) { _ in self.request = nil }
        }
        .onAppear { models.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in models.undoManager = manager }
    }
}
