import Foundation
import IterCosts
@testable import IterFeatures

/// A write made for no window: it registers nothing. Tests that are not about undo write through these, so they read as they did before
/// the seam took the window's manager; a test about undo passes its manager by name.
@MainActor extension CostsStoring {
    func setTripCosts(_ fields: TripCostFields, for tripID: UUID, actionName: String) {
        setTripCosts(fields, for: tripID, actionName: actionName, undoManager: nil)
    }

    func setStopCosts(_ fields: StopCostFields, for stopID: UUID, actionName: String) {
        setStopCosts(fields, for: stopID, actionName: actionName, undoManager: nil)
    }

    func saveVehicle(_ vehicle: Vehicle, makeDefault: Bool, actionName: String) {
        saveVehicle(vehicle, makeDefault: makeDefault, actionName: actionName, undoManager: nil)
    }

    func deleteVehicle(id: UUID, actionName: String) {
        deleteVehicle(id: id, actionName: actionName, undoManager: nil)
    }
}

/// One user action as one undo group on `manager`, as the run loop makes it in the app (`groupsByEvent` is off in these tests).
@MainActor
func costsStep(_ manager: UndoManager, _ body: () -> Void) {
    manager.beginUndoGrouping()
    body()
    manager.endUndoGrouping()
}
