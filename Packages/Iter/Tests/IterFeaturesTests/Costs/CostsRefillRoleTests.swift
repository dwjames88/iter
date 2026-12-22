import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// A stop's typed price prices legs only at a stop whose role refills the trip's vehicle (A41, A43; `RefillKind.of`): a Fuel stop on a
/// trip that is not electric, exactly as before, and never a Charge stop. Montana's figures do not move.
@MainActor
@Suite struct CostsRefillRoleTests {
    let montana = CostsPreviewData.montana()
    var tripID: UUID { montana.trip.id }
    var libby: UUID { montana.stopIDs[2] }

    func model(_ seed: CostsSeed) -> TripCostsModel {
        CostsModelFixture.model(montana, store: CostsModelFixture.store(montana, seed: seed))
    }

    /// Libby at $3.199 typed for Regular, the frame 20 price; its role is the test's.
    func libbyPriced(role: StopRole) -> CostsSeed {
        var seed = montana.seed
        seed.stops[libby] = StopCostFields(role: role, fuelPrice: TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular))
        return seed
    }

    func namesAFuelStop(_ prices: [LegPrice]) -> Bool {
        prices.contains { if case .fuelStop = $0.source { true } else { false } }
    }

    @Test func montanaIsUnchanged() {
        let model = model(montana.seed)
        #expect(model.bar?.fuel.value == "$48.64" && model.bar?.total.value == "$237.64")
    }

    /// As before: a Fuel stop's price prices the legs after it on a gas trip (legs 4 and 5 at $3.199: $49.21).
    @Test func aFuelStopsPriceStillPricesAGasTrip() {
        let model = model(libbyPriced(role: .fuel))
        #expect(model.bar?.fuel.value == "$49.21" && namesAFuelStop(model.prices))
    }

    /// A Charge stop never has a price read, even one forced into the store: the gas trip stays on its average.
    @Test func aChargeStopsPriceOnAGasTripPricesNothing() {
        let model = model(libbyPriced(role: .charge))
        #expect(model.bar?.fuel.value == "$48.64" && !namesAFuelStop(model.prices))
    }

    /// A Fuel stop's pump price never prices an electric trip, which stays on its one price per kWh (DESIGN 6.6). This pins the filter and
    /// the resolver together: either alone keeps it green, since the resolver takes no stop price for an electric vehicle (REVIEW-ROLES N2).
    @Test func aFuelStopsPriceOnAnElectricTripPricesNothing() {
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        var seed = libbyPriced(role: .fuel)
        seed.trips[tripID] = TripCostFields(electricityPriceMilli: 160)
        seed.vehicles = CostsModelFixture.garage(ev, at: montana.typedAt)
        let model = model(seed)
        #expect(model.bar?.fuel.value == "$20.05" && !namesAFuelStop(model.prices))
    }
}
