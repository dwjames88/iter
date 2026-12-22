import SwiftUI
import Testing
@testable import IterScreens

/// Summary's references (`Design/snapshots/redesign/costs/`), Mac only through the suite's trait: Summary in the states DESIGN 2.12 names,
/// each built by the app's own model on the Montana sample (`CostsPreviewValues`). The inspector's 440 for every state; 402 and 375 only
/// where a row wraps or a column drops; dark where a colour could fail. Each image shows something its neighbours do not.
extension CostsReferenceTests {
    /// Frames 16 and 17, 2.12 acceptance 2: the Vehicle row's two lines and the Days totals' drop at the narrow widths.
    @Test func summaryMontana() async throws {
        let view = CostsPreviewValues.montana.summaryView()
        try await CostsSnapshot.assertMatches(view, name: "summary-montana", widths: CostsSnapshot.widths)
        try await CostsSnapshot.assertMatches(view, name: "summary-montana", variants: [.dark])
    }

    /// By Leg open with a leg that has no price: its "–" and "no price", the totals' Fuel "–"; Drive drops at the narrow width.
    @Test func summaryByLegOpen() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.partlyPriced.summaryView(byLegOpen: true), name: "summary-by-leg-open",
                                              widths: [PanelSize.inspector, 375])
    }

    /// 2.12 States: a drive loading, By Leg open: every total that depends on it "–".
    @Test func summaryDrivesLoading() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.drivesLoading.summaryView(byLegOpen: true), name: "summary-drives-loading")
    }

    /// Frame 20's trip: two source rows, Day 2's "Gas prices  2 sources".
    @Test func summaryMixed() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.mixed.summaryView(), name: "summary-mixed")
    }

    /// Choose Vehicle in the accent's text colour, drawn nowhere else in dark.
    @Test func summaryNoVehicle() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.noVehicle.summaryView(), name: "summary-no-vehicle", variants: [.light, .dark])
    }

    /// A plug-in hybrid on Custom 27.5 at his $3.199: the Custom field, "Costed on gas only.", Use Averages, the "Your price" source row.
    @Test func summaryCustomTyped() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.customTyped.summaryView(), name: "summary-custom-typed")
    }

    @Test func summaryRegionalOff() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.regionalOff.summaryView(), name: "summary-regional-off")
    }

    @Test func summaryElectric() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.electric.summaryView(), name: "summary-electric")
    }

    /// 2.12's worked example.
    @Test func summaryPastTrip() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.pastTrip.summaryView(), name: "summary-past-trip")
    }

    @Test func summaryUnpricedStay() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.unpricedStay.summaryView(), name: "summary-unpriced-stay",
                                              widths: [PanelSize.inspector, 375])
    }

    @Test func summaryEmpty() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.emptyTrip.summaryView(), name: "summary-empty")
    }
}
