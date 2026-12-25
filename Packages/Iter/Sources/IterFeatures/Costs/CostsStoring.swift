import Foundation
import IterCosts

/// The cost fields of DESIGN 1.7, read and written by the cost models. Two conformers: `InMemoryCostsStore` (the tests, the previews, the
/// sample container over an in-memory library) and `LibraryCostsStore` (over `LibraryStore` and `Preferences`), which every other
/// container has (`AppContainer.makeCostsStore()`).
///
/// One store per container, shared by its windows; undo belongs to the window. So the store holds no undo manager: each undoable write
/// takes the caller's window's, registers its inverse there under `actionName`, and the redo goes on the same manager; nil writes and
/// registers nothing. Every conformer keeps this contract, and runs the shared undo suite against itself:
/// - An undo puts back only the fields its write changed, to their values before it, on the record as it stands; each day's own start is a
///   field of its own, and fields one action changes together go back together.
/// - When two windows changed one field, the last undo wins, and a redo puts back its own write's values, so the last redo wins too. An
///   undo, redo or write that would change nothing writes and registers nothing.
/// - A vehicle follows the same rule field by field; undoing a delete brings it back as it was, default included; an undo of an edit or
///   add to a vehicle deleted since, or of an add changed since, does nothing.
/// - An undo whose trip or stop no longer exists does nothing.
/// - A stop whose role is Charge holds no typed price, whoever writes it and whichever undo or redo lands on it.
@MainActor public protocol CostsStoring: AnyObject {
    /// Bumped once per write; models observe it as BuildModel observes `LibraryStore.revision`.
    var revision: Int { get }
    /// `.empty` for a trip never written.
    func tripCosts(_ tripID: UUID) -> TripCostFields
    func setTripCosts(_ fields: TripCostFields, for tripID: UUID, actionName: String, undoManager: UndoManager?)
    /// `.empty` for a stop never written.
    func stopCosts(_ stopID: UUID) -> StopCostFields
    func setStopCosts(_ fields: StopCostFields, for stopID: UUID, actionName: String, undoManager: UndoManager?)
    /// The Garage in `createdAt` order; exactly one is the default whenever there are any.
    var vehicles: [GarageVehicle] { get }
    /// Adds the vehicle, or replaces the one with its `id`. The first vehicle becomes the default whatever `makeDefault` says, and a
    /// vehicle made the default clears the others.
    func saveVehicle(_ vehicle: Vehicle, makeDefault: Bool, actionName: String, undoManager: UndoManager?)
    /// Deleting the default makes the earliest remaining vehicle the default. A trip that named it reads the default from then on.
    func deleteVehicle(id: UUID, actionName: String, undoManager: UndoManager?)
    var lastPrices: LastPrices { get }
    /// Not undoable: remembering a price is not an edit he made.
    func setLastPrice(milli: Int, for unit: EnergyUnit)
}

@MainActor extension CostsStoring {
    /// The vehicle these fields cost on, the one place every cost model reads it from: the named vehicle while it is in the Garage, else
    /// the Garage's default, else nil (DESIGN 2.14 States), given as the cost code takes it, with the effective grade (the trip's when valid for the vehicle's kind).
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
