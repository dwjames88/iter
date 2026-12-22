import Foundation
import IterCosts

/// The fields of DESIGN 1.7 that V6 will store (with A20's two), read and written by the cost models. Until TC7 the conformer is
/// `InMemoryCostsStore`; TC7 adds `LibraryCostsStore` over `LibraryStore` and `Preferences`, and switches `AppContainer.makeCostsStore()`.
/// Nothing else changes.
@MainActor public protocol CostsStoring: AnyObject {
    /// Bumped once per write; models observe it as BuildModel observes `LibraryStore.revision`.
    var revision: Int { get }
    /// `.empty` for a trip never written.
    func tripCosts(_ tripID: UUID) -> TripCostFields
    func setTripCosts(_ fields: TripCostFields, for tripID: UUID, actionName: String)
    /// `.empty` for a stop never written.
    func stopCosts(_ stopID: UUID) -> StopCostFields
    func setStopCosts(_ fields: StopCostFields, for stopID: UUID, actionName: String)
    /// The Garage in `createdAt` order; exactly one is the default whenever there are any.
    var vehicles: [GarageVehicle] { get }
    /// Adds the vehicle, or replaces the one with its `id`. The first vehicle becomes the default whatever `makeDefault` says, and a
    /// vehicle made the default clears the others.
    func saveVehicle(_ vehicle: Vehicle, makeDefault: Bool, actionName: String)
    /// Deleting the default makes the earliest remaining vehicle the default. A trip that named it reads the default from then on.
    func deleteVehicle(id: UUID, actionName: String)
    var lastPrices: LastPrices { get }
    /// Not undoable: remembering a price is not an edit he made.
    func setLastPrice(milli: Int, for unit: EnergyUnit)
}

@MainActor extension CostsStoring {
    /// The vehicle these fields cost on, the one place every cost model reads it from: the named vehicle while it is in the Garage, else
    /// the Garage's default, else nil (DESIGN 2.14 States), given as the cost code takes it, with the effective grade (A20 H5, kind-checked).
    /// Trip Settings passes its draft's fields; everything else reads `costingVehicle(forTrip:)`.
    public func costingVehicle(for fields: TripCostFields) -> Vehicle? {
        let chosen = vehicles.first { $0.vehicle.id == fields.vehicleID } ?? vehicles.first { $0.isDefault }
        return chosen.map { fields.costingVehicle($0.vehicle) }
    }

    /// The vehicle a saved trip is costed on.
    public func costingVehicle(forTrip tripID: UUID) -> Vehicle? {
        costingVehicle(for: tripCosts(tripID))
    }
}
