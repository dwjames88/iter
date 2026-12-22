import Foundation
import Observation
import OSLog
import IterCosts

/// The Garage (DESIGN 2.14): his vehicles, the default, and the EPA credit. The rows are read from the store each time they are asked for,
/// and observed through its `revision`, so nothing here can fall behind it. Every change goes through the store under its undo name:
/// Undo brings a deleted vehicle back, and a trip that named it reads it again, because no trip field is ever rewritten (2.14 States).
@MainActor @Observable
public final class GarageModel {
    @ObservationIgnored let store: any CostsStoring
    /// The window's: its Set Default and Delete are undone there (`CostsWords`' undo names). A host may set it when its window's arrives.
    @ObservationIgnored public weak var undoManager: UndoManager?
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let locale: Locale
    /// nil when the bundle's manifest cannot be read: the foot then shows the credit alone, and the error is logged.
    @ObservationIgnored let epaFileDate: Date?

    public init(store: any CostsStoring, now: @escaping @Sendable () -> Date, locale: Locale = .current, undoManager: UndoManager? = nil) {
        self.store = store
        self.undoManager = undoManager
        self.now = now
        self.locale = locale
        do {
            epaFileDate = try EPAManifest.fileDate()
        } catch {
            garageLog.error("EPA manifest could not be read: \(String(describing: error), privacy: .public)")
            epaFileDate = nil
        }
    }

    /// One row per vehicle, in the order they were added.
    public var rows: [GarageRowValue] {
        _ = store.revision
        return store.vehicles.map { Self.row($0, locale: locale) }
    }

    /// The Garage's rows for a chooser (Trip Settings' vehicle row; the chooser Summary's Vehicle row and the Costs bar's Choose Vehicle open):
    /// the same vehicles in the same order, with no default mark and no "Default vehicle" in what is spoken.
    public var chooserRows: [GarageRowValue] {
        _ = store.revision
        return Self.chooserRows(store.vehicles, locale: locale)
    }

    /// No vehicles: the view shows `CostsWords.noVehicles` and `.noVehiclesDetail` with the `car` symbol and Add Vehicle (2.14 States).
    public var isEmpty: Bool {
        _ = store.revision
        return store.vehicles.isEmpty
    }

    /// The foot (2.14): the EPA credit, then the file's date.
    public var foot: [String] { Self.foot(fileDate: epaFileDate, now: now(), locale: locale) }

    /// Makes the vehicle the default, which clears the others (undo: "Set Default Vehicle"). Nothing happens for the default or an unknown id.
    public func setDefault(_ id: UUID) {
        guard let chosen = store.vehicles.first(where: { $0.vehicle.id == id }), !chosen.isDefault else { return }
        store.saveVehicle(chosen.vehicle, makeDefault: true, actionName: CostsWords.setDefaultVehicle, undoManager: undoManager)
    }

    /// Deletes the vehicle (undo: "Delete Vehicle"). Deleting the default makes the earliest remaining one the default; a trip that named
    /// it reads the default, or Choose Vehicle with none, until Undo brings it back.
    public func delete(_ id: UUID) {
        store.deleteVehicle(id: id, actionName: CostsWords.deleteVehicle, undoManager: undoManager)
    }

    /// A vehicle as the Garage lists it, and as Trip Settings' vehicle chooser does (the one builder of this text): its name over "32 mpg
    /// combined · 28 city · 39 highway · Regular", or for an electric vehicle "25.5 kWh/100 mi · 272 mi range" (2.14), and the whole row as
    /// VoiceOver reads it (9). A figure it does not have is left out. A plug-in hybrid reads as gas, which is what it is costed on.
    public nonisolated static func row(_ vehicle: GarageVehicle, locale: Locale) -> GarageRowValue {
        let car = vehicle.vehicle
        let shown: [String?], spoken: [String?]
        if car.kind == .electric {
            shown = electricFigures(kWhPer100Miles: car.kWhPer100Miles, rangeMiles: car.rangeMiles, locale: locale, spoken: false)
            spoken = electricFigures(kWhPer100Miles: car.kWhPer100Miles, rangeMiles: car.rangeMiles, locale: locale, spoken: true)
        } else {
            let city = car.cityMPG.map { CostsWords.Garage.cityFigure(CostsText.mpg($0, locale: locale)) }
            let highway = car.highwayMPG.map { CostsWords.economyOnBasis(CostsText.mpg($0, locale: locale), .highway) }
            let grade = CostsText.gradeName(car.fuelGrade)
            shown = [car.combinedMPG.map { CostsWords.economyOnBasis(CostsText.economy($0, unit: .gallons, locale: locale), .combined) },
                     city, highway, grade]
            spoken = [car.combinedMPG.map { CostsWords.economyOnBasis(CostsWords.Garage.spokenMPG(CostsText.mpg($0, locale: locale)), .combined) },
                      city, highway, grade]
        }
        var sentence: [String?] = [car.name]
        sentence += spoken
        sentence.append(vehicle.isDefault ? CostsWords.Garage.defaultVehicle : nil)
        return GarageRowValue(id: car.id, title: car.name, detail: CostsWords.joinedLine(shown), isDefault: vehicle.isDefault,
                              spoken: CostsWords.joinedSpoken(sentence))
    }

    /// `chooserRows` for a caller that holds the store's vehicles but no Garage model: `row(_:locale:)` with the default flag off.
    public nonisolated static func chooserRows(_ vehicles: [GarageVehicle], locale: Locale) -> [GarageRowValue] {
        vehicles.map { vehicle in
            var plain = vehicle
            plain.isDefault = false
            return row(plain, locale: locale)
        }
    }

    /// The foot's lines (2.14, frame 18): the EPA credit, then "EPA file of" the file's date in 6.1's Date form ("Fri, Nov 20", with the
    /// year when it is not this one), read in UTC because it is a calendar date. Without a date (the manifest could not be read) the
    /// credit stands alone.
    nonisolated static func foot(fileDate: Date?, now: Date, locale: Locale) -> [String] {
        [CostsWords.epaCredit]
            + (fileDate.map { [CostsWords.Garage.epaFileOf(CostsText.date($0, now: now, timeZone: .gmt, locale: locale))] } ?? [])
    }

    /// An electric vehicle's figures, never its MPGe (2.14), each left out when unknown: shown "25.5 kWh/100 mi", "272 mi range"; spoken
    /// "25.5 kilowatt hours per 100 miles", "272 miles range". The Garage row's and the picker's trim row's.
    nonisolated static func electricFigures(kWhPer100Miles: Double?, rangeMiles: Int?, locale: Locale, spoken: Bool) -> [String?] {
        let range = rangeMiles.map { $0.formatted(.number.locale(locale)) }
        guard spoken else {
            return [kWhPer100Miles.map { CostsText.economy($0, unit: .kilowattHours, locale: locale) }, range.map(CostsWords.Garage.rangeFigure)]
        }
        return [kWhPer100Miles.map { CostsWords.Garage.spokenKWh($0.formatted(.number.precision(.fractionLength(1)).locale(locale))) },
                range.map(CostsWords.Garage.spokenRange)]
    }
}

/// Where the Garage, the picker and the form log what they could not read (DESIGN 2.14 States: the error is logged, never silent).
let garageLog = Logger(subsystem: "com.dwjames.iter", category: "Garage")

extension AppContainer {
    /// The Garage over the container's one cost store, undone in the window that shows it; nil without a store (no store, no cost screen).
    public func makeGarageModel(store: (any CostsStoring)?, undoManager: UndoManager?) -> GarageModel? {
        store.map { GarageModel(store: $0, now: now, undoManager: undoManager) }
    }
}
