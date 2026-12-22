import IterCosts
import IterFeatures
import SwiftUI

/// Summary's states (DESIGN 2.12) beyond the ones the trip's views share (`regionalOff`, `drivesLoading` and the rest are
/// `CostsPreviewValues.swift`'s), each made by the app's own model from the Montana sample with
/// one input changed (`montanaSample`). The lodge is the trip's second stop, Libby its third (SAMPLE-DATA 6).
extension CostsPreviewValues {
    /// The worked example (2.12, R8-2): the lodge booked for 3 nights from day 1 at $567.00, the third night past the trip.
    static let pastTrip = montanaSample { base, seed in
        seed.stops[base.stopIDs[1]]?.stayNights = 3
        seed.stops[base.stopIDs[1]]?.stayTotalCents = 56_700
    }

    /// The lodge with no price: "Lodge at Whitefish Lake · 1 night · no price" with Add Price.
    static let unpricedStay = montanaSample { base, seed in seed.stops[base.stopIDs[1]]?.stayTotalCents = nil }

    /// A plug-in hybrid costed on his own economy, 27.5 mpg, at his own price, $3.199: the Custom field, "Costed on gas
    /// only.", Use Averages and the "Your price" source row in one state.
    static let customTyped = montanaSample { base, seed in
        let car = Vehicle(name: "Test PHEV", kind: .plugInHybrid, highwayMPG: 48, combinedMPG: 52)
        seed.vehicles = [GarageVehicle(vehicle: car, isDefault: true, createdAt: base.typedAt, updatedAt: base.typedAt)]
        seed.trips[base.trip.id] = TripCostFields(fuelBasis: .custom, customMPG: 27.5,
                                                  gasPrice: TypedPrice(milli: 3_199, setAt: base.typedAt, grade: .regular))
    }
}

extension CostsPreviewValues.Sample {
    /// Summary as the trip shows it, its actions doing nothing; By Leg open where a reference shows it.
    @MainActor func summaryView(byLegOpen: Bool = false) -> TripSummaryView {
        guard let summary else { preconditionFailure("The sample has no Summary") }
        return TripSummaryView(summary, schedule: schedule, deviceZone: CostsPreviewValues.deviceZone, today: today, onChooseVehicle: {},
                               onSetBasis: { _, _ in .saved }, onCommitPrice: { _ in .saved }, onUseAverages: {},
                               onUseLastPrice: { .saved }, onSelectDay: { _ in }, onAddLodgingPrice: { _ in }, byLegOpen: byLegOpen)
    }
}

#Preview("Montana (frames 16, 17)") {
    ScrollView { CostsPreviewValues.montana.summaryView().padding() }.frame(width: 402, height: 900)
}

#Preview("By Leg open, a leg with no price") {
    ScrollView { CostsPreviewValues.partlyPriced.summaryView(byLegOpen: true).padding() }.frame(width: 402, height: 900)
}

#Preview("Two sources") {
    ScrollView { CostsPreviewValues.mixed.summaryView().padding() }.frame(width: 402, height: 900)
}

#Preview("No vehicle") {
    ScrollView { CostsPreviewValues.noVehicle.summaryView().padding() }.frame(width: 402, height: 900)
}

#Preview("Regional averages off, last used") {
    ScrollView { CostsPreviewValues.regionalOff.summaryView().padding() }.frame(width: 402, height: 900)
}

#Preview("A drive loading") {
    ScrollView { CostsPreviewValues.drivesLoading.summaryView(byLegOpen: true).padding() }.frame(width: 402, height: 900)
}

#Preview("Electric") {
    ScrollView { CostsPreviewValues.electric.summaryView().padding() }.frame(width: 402, height: 900)
}

#Preview("Plug-in hybrid, Custom 27.5 mpg, his price") {
    ScrollView { CostsPreviewValues.customTyped.summaryView().padding() }.frame(width: 402, height: 900)
}

#Preview("A stay past the trip") {
    ScrollView { CostsPreviewValues.pastTrip.summaryView().padding() }.frame(width: 402, height: 900)
}

#Preview("An unpriced stay") {
    ScrollView { CostsPreviewValues.unpricedStay.summaryView().padding() }.frame(width: 402, height: 900)
}

#Preview("Empty trip") {
    CostsPreviewValues.emptyTrip.summaryView().padding().frame(width: 402)
}
