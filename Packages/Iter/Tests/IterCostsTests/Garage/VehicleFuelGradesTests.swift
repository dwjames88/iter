import Foundation
import Testing
import IterCosts

/// Which grades each kind of vehicle can be costed at: the list the Fuel grade row offers and the trip's grade is checked against.
@Suite struct VehicleFuelGradesTests {
    @Test func eachKindsGrades() {
        let gas: [Vehicle.FuelGrade] = [.regular, .midgrade, .premium]
        #expect(Vehicle.Kind.gas.fuelGrades == gas)
        #expect(Vehicle.Kind.hybrid.fuelGrades == gas)
        #expect(Vehicle.Kind.plugInHybrid.fuelGrades == gas)
        #expect(Vehicle.Kind.diesel.fuelGrades == [.diesel] as [Vehicle.FuelGrade])
        #expect(Vehicle.Kind.electric.fuelGrades.isEmpty)
        #expect(Vehicle.Kind.allCases.count == 5)
    }
}
