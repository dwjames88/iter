import Foundation
import CoreData
import SwiftData
import Testing
@testable import IterStore

/// V6 against the frozen V5. That the frozen V5 is the V5 that shipped is `V5FixtureHashTests`, against the fixture store `Fixtures/stores/v5`.
@Suite struct FrozenV5Tests {
    func model(_ models: [any PersistentModel.Type]) throws -> NSManagedObjectModel {
        try #require(NSManagedObjectModel.makeManagedObjectModel(for: models))
    }

    func hashes(_ models: [any PersistentModel.Type]) throws -> [String: String] {
        Dictionary(uniqueKeysWithValues: try model(models).entities.map { ($0.name ?? "", $0.versionHash.base64EncodedString()) })
    }

    @Test func v6ChangesOnlyTheTripAndTheStopAndAddsTheGarage() throws {
        let v5 = try hashes(IterSchemaV5.models), v6 = try hashes(IterSchemaV6.models)
        #expect(Set(v6.keys) == Set(v5.keys).union(["VehicleRecord"]))
        for entity in v5.keys.sorted() {
            if entity == "TripRecord" || entity == "StopRecord" {
                #expect(v6[entity] != v5[entity], "\(entity)")
            } else {
                #expect(v6[entity] == v5[entity], "\(entity)")
            }
        }
    }

    /// Additive only (DESIGN 1.7): every V5 attribute is still there, the new ones are exactly DESIGN 1.7's, and each is optional or
    /// has a default, which is what keeps the stage lightweight.
    @Test func v6AddsExactlyTheDesignedAttributes() throws {
        let v5 = try model(IterSchemaV5.models), v6 = try model(IterSchemaV6.models)
        func attributes(_ model: NSManagedObjectModel, _ entity: String) -> [String: NSAttributeDescription] {
            model.entitiesByName[entity]?.attributesByName ?? [:]
        }
        let added: [String: Set<String>] = [
            "TripRecord": ["vehicleID", "fuelBasisRaw", "customMPG", "gasPriceMilli", "gasPriceSetAt", "gasPriceGradeRaw",
                           "electricityPriceMilli", "dayStartMinutes", "dayStartOverridesRaw", "drivingLimitMinutes", "latestArrivalMinutes",
                           "fuelGradeRaw", "transferTimingDefaultRaw", "nightlyBudgetCents", "avoidTolls", "avoidHighways",
                           "fuelReservePercent"],
            "StopRecord": ["roleRaw", "isSkipped", "stayNights", "stayTotalCents", "stayURL", "stayConfirmation", "stayNotes",
                           "stayMapItemID", "fuelPriceMilli", "fuelPriceSetAt", "fuelPriceGradeRaw"],
        ]
        for (entity, names) in added {
            let old = attributes(v5, entity), new = attributes(v6, entity)
            #expect(Set(old.keys).isSubset(of: Set(new.keys)), "\(entity)")
            #expect(Set(new.keys).subtracting(old.keys) == names, "\(entity)")
            for name in names {
                let attribute = try #require(new[name])
                #expect(attribute.isOptional || attribute.defaultValue != nil, "\(entity).\(name)")
            }
        }
        let vehicle = attributes(v6, "VehicleRecord")
        #expect(Set(vehicle.keys) == ["id", "name", "year", "make", "model", "trim", "kindRaw", "fuelGradeRaw", "cityMPG", "highwayMPG",
                                      "combinedMPG", "kWhPer100Miles", "rangeMiles", "tankGallons", "epaID", "isDefault", "createdAt",
                                      "updatedAt"])
    }
}
