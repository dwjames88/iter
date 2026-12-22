import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The references for Go's Tonight and Fuel (`Design/snapshots/redesign/costs/`), Mac only through the suite's trait, each built by the
/// app's own models on the Montana sample (SAMPLE-DATA 6) and Canyon Country. 440 for each; 375 where the booking wraps under its arrival;
/// dark where a control could fail (the Price here field and Clear). Each shows a state its neighbours do not.
extension CostsReferenceTests {
    // MARK: Tonight

    /// An estimated arrival, "Arrive about 3:14 PM" (Montana's lodge); `goTonightNone` has an exact one, "Arrive 2:54 PM".
    @Test func goTonight() async throws {
        let value = try #require(TonightSamples.whitefish())
        try await CostsSnapshot.assertMatches(TonightModule(value, deviceZone: TonightSamples.deviceZone, today: TonightSamples.today, onOpenStay: {}),
                                              name: "go-tonight")
    }

    /// The booking past the trip's end, the longest line: beside its arrival at 440, under it at 375.
    @Test func goTonightThreeNights() async throws {
        let value = try #require(TonightSamples.threeNights())
        try await CostsSnapshot.assertMatches(TonightModule(value, deviceZone: TonightSamples.deviceZone, today: TonightSamples.today, onOpenStay: {}),
                                              name: "go-tonight-three-nights", widths: [PanelSize.inspector, 375])
    }

    @Test func goTonightNone() async throws {
        let none = TonightSamples.noPlaceToStay()
        let value = try #require(none.value)
        try await CostsSnapshot.assertMatches(TonightModule(value, deviceZone: TonightSamples.deviceZone, today: none.today), name: "go-tonight-none")
    }

    // MARK: Fuel

    @Test func goFuel() async throws {
        let value = try #require(FuelSamples.average())
        try await CostsSnapshot.assertMatches(FuelModule(value, onChooseVehicle: {}), name: "go-fuel")
    }

    /// At Libby with its own price typed: Price here with its caption and Clear.
    @Test func goFuelPriceHere() async throws {
        let value = try #require(FuelSamples.atLibby(typed: true))
        let module = FuelModule(value, onChooseVehicle: {}, onCommitPriceHere: { _ in .saved }, onClearPriceHere: {})
        try await CostsSnapshot.assertMatches(module, name: "go-fuel-price-here", variants: [.light, .dark])
    }

    /// The week's average not answered yet: "5.5 gal · –" over "Finding the regional price…", nothing to add (R12-3).
    @Test func goFuelFinding() async throws {
        let value = try #require(FuelSamples.finding())
        try await CostsSnapshot.assertMatches(FuelModule(value, onChooseVehicle: {}), name: "go-fuel-finding")
    }

    /// An electric vehicle: its kWh line and no source, nothing gas-shaped (R12-5).
    @Test func goFuelElectric() async throws {
        let value = try #require(FuelSamples.electric().value)
        try await CostsSnapshot.assertMatches(FuelModule(value, onChooseVehicle: {}), name: "go-fuel-electric")
    }

    /// No vehicle at a Fuel stop (R19-5): Choose Vehicle, and under it Price here, per gallon with no grade.
    @Test func goFuelNoVehicle() async throws {
        let value = try #require(FuelSamples.noVehicle(atLibby: true))
        let module = FuelModule(value, onChooseVehicle: {}, onCommitPriceHere: { _ in .saved }, onClearPriceHere: {})
        try await CostsSnapshot.assertMatches(module, name: "go-fuel-no-vehicle")
    }
}
