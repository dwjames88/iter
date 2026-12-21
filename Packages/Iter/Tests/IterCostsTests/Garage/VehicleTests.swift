import Foundation
import Testing
import IterCosts

@Suite struct VehicleTests {
    @Test func aManualVehicleIsFirstClass() throws {
        let rv = Vehicle(name: "Sprinter", year: 2019, make: "Mercedes", model: "Sprinter", kind: .diesel, fuelGrade: .diesel,
                         combinedMPG: 17.5, tankGallons: 24.5)
        #expect(rv.epaID == nil && rv.trim == nil && rv.cityMPG == nil)
        #expect(rv.tankGallons == 24.5)
        #expect(rv != Vehicle(name: "Sprinter", kind: .diesel))
    }

    @Test func kindsAreTheFiveTheDatasetHas() {
        #expect(Vehicle.Kind.allCases.map(\.rawValue) == ["gas", "diesel", "hybrid", "plugInHybrid", "electric"])
        #expect(Vehicle.FuelGrade.allCases.map(\.rawValue) == ["regular", "midgrade", "premium", "diesel", "electricity"])
        // The strings are what a stored record will hold, and they come back as the same case.
        #expect(Vehicle.Kind(rawValue: "plugInHybrid") == .plugInHybrid && Vehicle.FuelGrade(rawValue: "midgrade") == .midgrade)
        #expect(Vehicle.Kind(rawValue: "phev") == nil)
    }
}
