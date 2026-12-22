import Foundation
import IterCosts
import IterFeatures
import IterModel
import IterStore

/// The Montana sample (SAMPLE-DATA 6) as Trip Settings, a stop's road section and the Stay module stand on it, for their previews and
/// Mac references: the trip in an in-memory library with its own ids (and Great Falls, its start place, as a library place, so the Start
/// place row reads as frame 19 does), its cost fields in an `InMemoryCostsStore`, and the trip's cost model fed the sample's basis. Each
/// state changes only the seed or the regional source, so every figure on show is one the app's models gave. The models stamp a price at
/// the sample's entry time (Fri, Jun 11) and the cost model reads the sample's clock (Sat, Jun 12, 7:30 AM MDT); nothing reads the device
/// clock or the network, and nothing is opened. No model gets an undo manager (`undoManager: nil`) except the trip's cost model
/// and the Garage where a test of undo asks for one.
@MainActor
struct CostsSettingsSample {
    /// The five stops, in trip order.
    enum StopName: Int { case logan, lodge, libby, sandpoint, spokane }

    nonisolated static let english = Locale(identifier: "en_US")
    nonisolated static let zone = TimeZone(identifier: "America/Denver") ?? .gmt

    let montana: MontanaCosts
    let library: LibraryStore
    let store: InMemoryCostsStore
    let costs: TripCostsModel
    let locale: Locale

    init(locale: Locale = CostsSettingsSample.english, regional: RegionalPrices? = nil, undoManager: UndoManager? = nil,
         seed edit: (MontanaCosts, inout CostsSeed) -> Void = { _, _ in }) {
        let montana = CostsPreviewData.montana()
        let now = montana.now, typedAt = montana.typedAt
        var seed = montana.seed
        edit(montana, &seed)
        let library: LibraryStore
        do {
            library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer(), clock: { now })
        } catch {
            preconditionFailure("The in-memory preview store did not open: \(error)")
        }
        // Great Falls as `CostsPreviewData` makes it, under the trip's start place id.
        var places: [Place] = []
        if let id = montana.trip.startPlaceID, let coordinate = montana.legStarts.first ?? nil {
            places = [Place(id: id, name: montana.startName, coordinate: coordinate, timeZoneIdentifier: Self.zone.identifier,
                            category: .landscape, origin: .user)]
        }
        library.importMerging(ITERFileV2.library(trips: [montana.trip], places: places, folders: [], tombstones: [], exportedAt: now))
        let store = InMemoryCostsStore(now: { typedAt }, seed: seed)
        let costs = TripCostsModel(tripID: montana.trip.id, store: store, regional: regional ?? .seeded([montana.seededAverage]),
                                   now: { now }, timeZone: Self.zone, locale: locale, unit: DistanceUnit(locale: locale), undoManager: undoManager)
        costs.update(montana.basis)
        self.montana = montana
        self.library = library
        self.store = store
        self.costs = costs
        self.locale = locale
    }

    var tripID: UUID { montana.trip.id }

    func stopID(_ stop: StopName) -> UUID { montana.stopIDs[stop.rawValue] }

    /// What the models stamp a typed price with: "entered Jun 11".
    private var stamp: @Sendable () -> Date {
        let typedAt = montana.typedAt
        return { typedAt }
    }

    func settings() -> TripSettingsModel {
        guard let model = TripSettingsModel(tripID: tripID, library: library, store: store, costs: costs, now: stamp, timeZone: Self.zone,
                                            locale: locale, undoManager: nil) else { preconditionFailure("The sample has no Montana trip") }
        return model
    }

    func road(_ stop: StopName) -> StopRoadModel {
        guard let model = StopRoadModel(tripID: tripID, stopID: stopID(stop), library: library, store: store, costs: costs, now: stamp,
                                        timeZone: Self.zone, locale: locale, undoManager: nil) else {
            preconditionFailure("The sample has no stop \(stop)")
        }
        return model
    }

    /// The window's Garage over the same store: the standalone chooser's rows, its rows read from the store.
    func garage(undoManager: UndoManager? = nil) -> GarageModel {
        GarageModel(store: store, now: stamp, locale: locale, undoManager: undoManager)
    }

    func stay(_ stop: StopName = .lodge) -> StayModel {
        guard let model = StayModel(tripID: tripID, stopID: stopID(stop), library: library, store: store, costs: costs, now: stamp,
                                    timeZone: Self.zone, locale: locale, undoManager: nil) else {
            preconditionFailure("The sample has no stop \(stop)")
        }
        return model
    }
}

// MARK: - The states the previews and references draw

extension CostsSettingsSample {
    /// Case A: the Camry LE/SE, Combined, Regular, the seeded EIA week, nothing typed (frame 19).
    static func montanaLoop(locale: Locale = CostsSettingsSample.english) -> Self { Self(locale: locale) }

    /// An empty Garage: Choose Vehicle, no Economy and no Fuel grade. Libby is `libby` (Fuel as seeded; Charge shows Choose Vehicle too).
    static func noVehicle(libby role: StopRole = .fuel) -> Self {
        Self { montana, seed in
            seed.vehicles = []
            seed.stops[montana.stopIDs[StopName.libby.rawValue]]?.role = role
        }
    }

    /// The EIA source switched off (R9-1), and $3.098 typed on an earlier trip: "Off until their source is enabled" and "Use $3.098 (last
    /// used)".
    static func off() -> Self {
        Self(regional: .off) { _, seed in seed.lastPrices = LastPrices(gasMilli: 3_098) }
    }

    /// Every row away from its default: Premium on a Regular Camry (the trip's grade) with his $3.199 typed for Regular on Jun 11
    /// (Use Averages beside it, and "Your $3.199 was for Regular"), Custom 27.5 mpg, Day 2 starting at 7:00 AM, a latest arrival of
    /// 9:00 PM, No limit, Evening Before, and a $200.00 nightly budget.
    static func premium() -> Self {
        Self { montana, seed in
            seed.trips[montana.trip.id] = TripCostFields(fuelBasis: .custom, customMPG: 27.5, fuelGrade: .premium,
                                                         gasPrice: TypedPrice(milli: 3_199, setAt: montana.typedAt, grade: .regular),
                                                         dayStartOverrides: [1: 7 * 60], drivingLimitMinutes: DrivingLimit.noLimit.stored,
                                                         latestArrivalMinutes: 21 * 60, transferTimingDefault: .eveningBefore,
                                                         nightlyBudgetCents: 20_000)
        }
    }

    /// An electric vehicle alone in the Garage, with $0.150 a kWh typed on an earlier trip: Your price per kWh, no Economy, no Fuel grade,
    /// no regional rows. Libby is `libby`: as seeded a Fuel stop, which does not refill this vehicle (the model's line under Kind); a
    /// Charge stop, which does, with no price field.
    static func electric(libby role: StopRole = .fuel) -> Self {
        Self { montana, seed in
            let leaf = Vehicle(name: "2024 Nissan Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 30)
            seed.vehicles = [GarageVehicle(vehicle: leaf, isDefault: true, createdAt: montana.typedAt, updatedAt: montana.typedAt)]
            seed.lastPrices = LastPrices(electricityMilli: 150)
            seed.stops[montana.stopIDs[StopName.libby.rawValue]]?.role = role
        }
    }

    /// A plug-in hybrid alone in the Garage: "Costed on gas only.", and its one price, Your price per gallon.
    static func plugInHybrid() -> Self {
        Self { montana, seed in
            let prius = Vehicle(name: "2024 Toyota Prius Prime", kind: .plugInHybrid, fuelGrade: .regular, cityMPG: 52, highwayMPG: 48,
                                combinedMPG: 52, kWhPer100Miles: 26)
            seed.vehicles = [GarageVehicle(vehicle: prius, isDefault: true, createdAt: montana.typedAt, updatedAt: montana.typedAt)]
        }
    }

    /// The Camry and the Leaf: the vehicle chooser with two rows. The trip's cost model writes to `undoManager` when one is given.
    static func twoVehicles(undoManager: UndoManager? = nil) -> Self {
        Self(undoManager: undoManager) { montana, seed in
            let leaf = Vehicle(name: "2024 Nissan Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 30)
            seed.vehicles.append(GarageVehicle(vehicle: leaf, isDefault: false, createdAt: montana.now, updatedAt: montana.now))
        }
    }

    /// Libby's own price, $3.199 for Regular, entered Jun 11.
    static func libbyTyped() -> Self {
        Self { montana, seed in
            seed.stops[montana.stopIDs[StopName.libby.rawValue]]?.fuelPrice = TypedPrice(milli: 3_199, setAt: montana.typedAt, grade: .regular)
        }
    }

    /// Libby marked Charge on the Camry's trip: no Price here, and the model's line, "Does not count as a refill for this trip's vehicle".
    static func libbyCharge() -> Self {
        Self { montana, seed in seed.stops[montana.stopIDs[StopName.libby.rawValue]]?.role = .charge }
    }

    /// Libby skipped.
    static func libbySkipped() -> Self {
        Self { montana, seed in seed.stops[montana.stopIDs[StopName.libby.rawValue]]?.isSkipped = true }
    }

    /// The Lodge at Whitefish Lake booked for `nights` at `totalCents` (nil: unpriced), under a nightly budget, with its link, notes and
    /// Place ID when `booked`.
    static func stay(nights: Int = 1, totalCents: Int?, budgetCents: Int? = nil, booked: Bool = false) -> Self {
        Self { montana, seed in
            let lodge = montana.stopIDs[StopName.lodge.rawValue]
            seed.stops[lodge]?.stayNights = nights
            seed.stops[lodge]?.stayTotalCents = totalCents
            if booked {
                seed.stops[lodge]?.stayURL = "https://example.com/reservations/WF-2231"
                seed.stops[lodge]?.stayNotes = "Check-in from 4:00 PM. Ask for a lake-side room."
                seed.stops[lodge]?.stayMapItemID = "I6FD7AA2F4C0B1B3E"
            }
            if let budgetCents { seed.trips[montana.trip.id] = TripCostFields(nightlyBudgetCents: budgetCents) }
        }
    }
}

extension TripSettingsPage.Refusals {
    /// The model's own sentences for a figure out of each field's range: a price of $35, 250 mpg, and a budget with three decimals.
    @MainActor static func refusing(in model: TripSettingsModel) -> Self {
        Self(yourPrice: model.setYourPrice("35").message, custom: model.setCustomMPG("250").message,
             budget: model.setNightlyBudget("200.001").message)
    }
}
