import Foundation
import IterModel
import OSLog
import SwiftData

/// The trip-cost fields of V6 (DESIGN 1.7): a trip's and a stop's columns, and the Garage. `LibraryCostsStore` (IterFeatures) is
/// its one caller, and its undo: an undo there puts back the fields its own write changed, on the caller's window's manager, as
/// `InMemoryCostsStore`'s does, so these writes register nothing. A write that changes nothing is not a write. A trip's or a stop's
/// write stamps the trip's `updatedAt`, as every trip edit does, so a merge import carries it.
@MainActor
public struct CostsRepository {
    unowned let store: LibraryStore

    /// nil when there is no such trip.
    public func trip(_ tripID: UUID) -> StoredTripCosts? { store.tripRecord(id: tripID)?.costs }

    /// false, with nothing written, when there is no such trip or nothing would change.
    @discardableResult
    public func setTrip(_ costs: StoredTripCosts, for tripID: UUID) -> Bool {
        guard let trip = store.tripRecord(id: tripID), trip.costs != costs else { return false }
        trip.costs = costs
        trip.updatedAt = store.clock()
        store.didChange()
        return true
    }

    /// nil when there is no such stop, or it belongs to no trip.
    public func stop(_ stopID: UUID) -> StoredStopCosts? {
        stopRecord(stopID).flatMap { $0.trip == nil ? nil : $0.costs }
    }

    /// false, with nothing written, when there is no such stop of a trip or nothing would change. A charging stop is written without a
    /// typed price, so a price given to one alone changes nothing.
    @discardableResult
    public func setStop(_ costs: StoredStopCosts, for stopID: UUID) -> Bool {
        let costs = costs.droppingPriceAtCharge()
        guard let stop = stopRecord(stopID), let trip = stop.trip, stop.costs != costs else { return false }
        stop.costs = costs
        trip.updatedAt = store.clock()
        store.didChange()
        return true
    }

    /// The Garage in `createdAt` order (then id).
    public func vehicles() -> [StoredVehicle] {
        (records() ?? []).map { $0.value() }.sorted(by: Self.garageOrder)
    }

    /// Makes the Garage exactly `vehicles`: inserts, updates by id, deletes the rest. false, with nothing written, when it is already so,
    /// or when the Garage cannot be read (a write then could add a second record for a vehicle it already holds).
    @discardableResult
    public func setVehicles(_ vehicles: [StoredVehicle]) -> Bool {
        guard let current = records() else { return false }
        guard vehicles.sorted(by: Self.garageOrder) != current.map({ $0.value() }).sorted(by: Self.garageOrder) else { return false }
        var existing = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for vehicle in vehicles {
            let record = existing.removeValue(forKey: vehicle.id) ?? {
                let new = VehicleRecord(id: vehicle.id)
                store.context.insert(new)
                return new
            }()
            record.apply(vehicle)
        }
        for leftover in existing.values { store.context.delete(leftover) }
        store.didChange()
        return true
    }

    private static func garageOrder(_ a: StoredVehicle, _ b: StoredVehicle) -> Bool {
        (a.createdAt, a.id.uuidString) < (b.createdAt, b.id.uuidString)
    }

    /// nil when the fetch fails. The first failure is logged, at error level: the Garage then reads as empty and refuses writes.
    private func records() -> [VehicleRecord]? {
        do {
            return try store.context.fetch(FetchDescriptor<VehicleRecord>())
        } catch {
            if !Self.readFailureLogged {
                Self.readFailureLogged = true
                Self.log.error("the Garage could not be read: \(String(describing: error))")
            }
            return nil
        }
    }

    private static let log = Logger(subsystem: "com.dwjames.iter", category: "LibraryStore")
    private static var readFailureLogged = false

    /// nil when there is no such stop, or the fetch fails; the first failure is logged, at error level.
    private func stopRecord(_ id: UUID) -> StopRecord? {
        var descriptor = FetchDescriptor<StopRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        do {
            return try store.context.fetch(descriptor).first
        } catch {
            if !Self.stopReadFailureLogged {
                Self.stopReadFailureLogged = true
                Self.log.error("a stop could not be read: \(String(describing: error))")
            }
            return nil
        }
    }

    private static var stopReadFailureLogged = false
}
