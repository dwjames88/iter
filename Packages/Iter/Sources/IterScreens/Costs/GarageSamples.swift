import Foundation
import IterCosts
import IterFeatures

/// The Garage's and the vehicle pages' samples, for the previews, the tests and the references: real records of the bundled EPA file
/// (2026-11-20; `CostsViewTests.garageSamplesAreTheCataloguesRows` checks them against it), the Montana sample's clock and Camry, English
/// (US). Nothing reads the network or his data; the picker reads the bundled catalogue.
@MainActor
enum GarageSamples {
    static let locale = Locale(identifier: "en_US")
    static let now: @Sendable () -> Date = { CostsPreviewData.montanaNow }

    /// EPA 45724, the Montana sample's vehicle: 28 city, 39 highway, 32 combined, Regular.
    static let camry = EPAEntry(year: 2023, make: "Toyota", model: "Camry LE/SE", trim: "2.5 L, 4 cyl, Automatic (S8), FWD, 3-mode (Spt/Normal/Eco)",
                                epaID: 45724, kind: .gas, fuelGrade: .regular, city: 28, highway: 39, combined: 32)
    /// EPA 45013: 25.5 kWh per 100 mi (the dataset's 25.4929 to a tenth) and 272 mi; its 138, 126 and 132 are MPGe and never shown.
    static let tesla = EPAEntry(year: 2022, make: "Tesla", model: "Model 3 RWD", trim: "Electric, Automatic (A1), RWD", epaID: 45013,
                                kind: .electric, fuelGrade: .electricity, city: 138, highway: 126, combined: 132, kWhPer100Miles: 25.5, rangeMiles: 272)
    /// EPA 47229: 53, 51 and 52 mpg on gas; 26 kWh per 100 mi and 45 mi on its battery.
    static let priusPrime = EPAEntry(year: 2023, make: "Toyota", model: "Prius Prime SE", trim: "2.0 L, 4 cyl, Automatic (variable gear ratios), FWD",
                                     epaID: 47229, kind: .plugInHybrid, fuelGrade: .regular, city: 53, highway: 51, combined: 52,
                                     kWhPer100Miles: 26, rangeMiles: 45)

    /// The Montana sample's Garage: its Camry, the default.
    static func camryGarage() -> [GarageVehicle] { CostsPreviewData.montana().seed.vehicles }

    /// The Camry, the default, then the Tesla, added a minute later.
    static func twoVehicles() -> [GarageVehicle] {
        let added = CostsPreviewData.montana().typedAt.addingTimeInterval(60)
        return camryGarage() + [GarageVehicle(vehicle: tesla.vehicle(), isDefault: false, createdAt: added, updatedAt: added)]
    }

    /// The Camry with its Combined changed to 30 mpg, as he saved it.
    static var overriddenCamry: Vehicle {
        var car = camry.vehicle()
        car.combinedMPG = 30
        return car
    }

    static func store(_ vehicles: [GarageVehicle] = []) -> InMemoryCostsStore {
        InMemoryCostsStore(now: now, seed: CostsSeed(vehicles: vehicles))
    }

    static func garage(_ vehicles: [GarageVehicle] = twoVehicles()) -> GarageModel {
        GarageModel(store: store(vehicles), now: now, locale: locale)
    }

    static func picker(_ catalog: EPACatalog = EPACatalog()) -> VehiclePickerModel {
        VehiclePickerModel(store: store(), catalog: catalog, locale: locale)
    }

    /// A catalogue folder that does not exist: every read fails, as an unreadable bundle would.
    static func unreadableCatalog() -> EPACatalog {
        EPACatalog(directory: FileManager.default.temporaryDirectory.appending(path: "iter-no-vehicle-data-\(UUID().uuidString)"))
    }

    /// The picker opened and walked to `level` along the Camry's path: 2023, Toyota, Camry LE/SE.
    static func walk(_ picker: VehiclePickerModel, to level: VehiclePickerModel.Level) async {
        await picker.open()
        if level >= .make { await picker.choose(year: camry.year) }
        if level >= .model { await picker.choose(make: camry.make) }
        if level >= .trim { await picker.choose(model: camry.model) }
    }

    /// A new vehicle's form from a catalogue row, as Next opens it.
    static func form(_ entry: EPAEntry, store: InMemoryCostsStore = GarageSamples.store()) -> VehicleFormModel {
        VehicleFormModel(store: store, catalog: nil, from: entry, locale: locale)
    }

    /// The form of a vehicle in the Garage (Edit Vehicle). Its EPA row is found in the bundled catalogue by `open()`.
    static func editing(_ vehicle: Vehicle) -> VehicleFormModel {
        let stored = GarageVehicle(vehicle: vehicle, isDefault: true, createdAt: CostsPreviewData.montanaNow, updatedAt: CostsPreviewData.montanaNow)
        return VehicleFormModel(store: store([stored]), catalog: EPACatalog(), editing: vehicle, locale: locale)
    }

    /// The Camry's form with two figures it refuses: Combined 320 (over 200 mpg) and a tank of 13.25 (a decimal too many).
    static func refused() -> VehicleFormModel {
        let model = form(camry)
        model.combined = "320"
        model.tankGallons = "13.25"
        return model
    }
}
