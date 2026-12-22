import Foundation
import Testing
import IterCosts

/// The one rule of what refills a vehicle: every kind, and no vehicle, written out independently of the code.
@Suite struct RefillKindTests {
    @Test func everyKindAndNoVehicle() {
        let expected: [Vehicle.Kind: RefillKind] = [.gas: .fuel, .diesel: .fuel, .hybrid: .fuel, .plugInHybrid: .fuel, .electric: .charge]
        // Every kind is listed here: a new kind fails until its refill is decided.
        #expect(Set(expected.keys) == Set(Vehicle.Kind.allCases))
        for kind in Vehicle.Kind.allCases { #expect(RefillKind.of(kind) == expected[kind], "\(kind)") }
        #expect(RefillKind.of(nil) == .fuel)
    }

    /// The raw values are the stop roles' own strings, as a stop's stored role holds them.
    @Test func casesAndRawValues() {
        #expect(RefillKind.allCases == [.fuel, .charge])
        #expect(RefillKind.allCases.map(\.rawValue) == ["fuel", "charge"])
    }
}
