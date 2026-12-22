import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The Costs bar's, the Day pane's and a drive's lines' references (`Design/snapshots/redesign/costs/`), Mac only through the suite's
/// trait: the Costs bar and the Day pane in every state DESIGN 2.5 names, and a drive row's fuel lines, each built by the app's own model
/// on the samples (`CostsPreviewValues`). The inspector's 440 for every state; 402 and 375 only where something wraps, stacks or moves at
/// that width on the Mac; dark where a colour or a control could fail; 24-hour where a time is drawn. Each image shows something its
/// neighbours do not.
extension CostsReferenceTests {
    // MARK: The Costs bar

    @Test func costsBarMontana() async throws {
        let bar = CostsPreviewValues.montana.costsBar()
        try await CostsSnapshot.assertMatches(bar, name: "costs-bar-montana")
        try await CostsSnapshot.assertMatches(bar, name: "costs-bar-montana", variants: [.dark])
    }

    /// While Your price has focus, "Replaces the regional average on 5 legs" under it; the rest of the bar unmoved.
    @Test func costsBarPriceFocused() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.montana.costsBar(drawsPriceFocused: true), name: "costs-bar-price-focused",
                                              variants: [.light, .dark])
    }

    @Test func costsBarRefused() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.montana.costsBar(refused: true), name: "costs-bar-refused")
    }

    @Test func costsBarMixed() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.mixed.costsBar(), name: "costs-bar-mixed")
    }

    @Test func costsBarSample() async throws {
        let bar = CostsPreviewValues.sample.costsBar()
        try await CostsSnapshot.assertMatches(bar, name: "costs-bar-sample", widths: [PanelSize.inspector, 375])
        try await CostsSnapshot.assertMatches(bar, name: "costs-bar-sample", variants: [.dark])
    }

    @Test func costsBarNoVehicle() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.noVehicle.costsBar(), name: "costs-bar-no-vehicle")
    }

    @Test func costsBarPartlyPriced() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.partlyPriced.costsBar(), name: "costs-bar-partly-priced",
                                              widths: [PanelSize.inspector, 375])
    }

    @Test func costsBarDrivesLoading() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.drivesLoading.costsBar(), name: "costs-bar-drives-loading")
    }

    /// The short "Finding the regional price…" line in place of a source, with no Use $… (last used) offered while it is found.
    @Test func costsBarFinding() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.finding.costsBar(), name: "costs-bar-finding")
    }

    @Test func costsBarSuggested() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.regionalOff.costsBar(), name: "costs-bar-suggested")
    }

    @Test func costsBarTyped() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.typed.costsBar(), name: "costs-bar-typed")
    }

    @Test func costsBarElectric() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.electric.costsBar(), name: "costs-bar-electric")
    }

    // MARK: The Day pane

    @Test func dayPaneMontanaDay2() async throws {
        let pane = CostsPreviewValues.montana.pane(1)
        try await CostsSnapshot.assertMatches(pane, name: "day-pane-montana-day2")
        try await CostsSnapshot.assertMatches(pane, name: "day-pane-montana-day2", variants: [.dark, .clock24])
    }

    @Test func dayPaneMontanaDay1() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.montana.pane(0), name: "day-pane-montana-day1")
    }

    @Test func dayPaneMixedDay2() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.mixed.pane(1), name: "day-pane-mixed-day2")
    }

    @Test func dayPaneMixedDay1() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.mixed.pane(0), name: "day-pane-mixed-day1")
    }

    @Test func dayPaneThursdaySample() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.sample.pane(2), name: "day-pane-thursday-sample", variants: [.light, .dark])
    }

    /// "8.4 gal · 2 of 3 legs priced" in a quarter column: it wraps at a space at 375.
    @Test func dayPanePartlyPriced() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.partlyPriced.pane(1), name: "day-pane-partly-priced",
                                              widths: [PanelSize.inspector, 375])
    }

    @Test func dayPaneDrivesLoading() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.drivesLoading.pane(1), name: "day-pane-drives-loading")
    }

    /// Every flag at once, on the gallery's made-up day (`everyFlag()`), never a sample's.
    @Test func dayPaneFlags() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.everyFlag().pane(1), name: "day-pane-flags", variants: [.light, .dark])
    }

    /// Narrower than any phone, because the Mac's 11 pt "12:18 PM PDT" fits a 375 pt column: the zone under the time, as a phone shows it.
    /// The narrowest width at which "Arrive about" is still whole (`CostsViewTests.zoneUnderTimeImageWidth`, measured).
    @Test func dayPaneZoneUnderTime() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.montana.pane(1), name: "day-pane-zone-under-time",
                                              widths: [CostsViewTests.zoneUnderTimeImageWidth])
    }

    /// Summary's pane: a module that is one button; at rest, and as if it had keyboard focus (a render cannot focus anything).
    @Test func dayPaneInSummary() async throws {
        let pane = CostsPreviewValues.montana.pane(1, onSelectDay: {})
        try await CostsSnapshot.assertMatches(pane, name: "day-pane-in-summary")
        try await CostsSnapshot.assertMatches(pane.environment(\.iterShowsFocusRing, true), name: "day-pane-in-summary-focused")
    }

    // MARK: A drive row's fuel lines

    @Test func driveFuelLinesPriced() async throws {
        try await CostsSnapshot.assertMatches(DriveFuelLines(CostsPreviewValues.montana.driveFuel[3], onAddPrice: {}), name: "drive-fuel-lines-priced")
    }

    @Test func driveFuelLinesUnpriced() async throws {
        let lines = DriveFuelLines(CostsPreviewValues.partlyPriced.driveFuel[4], onAddPrice: {})
        try await CostsSnapshot.assertMatches(lines, name: "drive-fuel-lines-unpriced", variants: [.light, .dark])
    }

    @Test func driveFuelLinesFinding() async throws {
        try await CostsSnapshot.assertMatches(DriveFuelLines(CostsPreviewValues.finding.driveFuel[0], onAddPrice: {}), name: "drive-fuel-lines-finding")
    }

    /// Frame 20, day 2: each drive names its own source. Then the same two in a 180 pt column, narrower than the EIA line: the model's two
    /// lines stacked.
    @Test func driveFuelLinesTwoSources() async throws {
        let rows = VStack(alignment: .leading, spacing: IterSpace.sm) {
            DriveFuelLines(CostsPreviewValues.mixed.driveFuel[2], onAddPrice: {})
            DriveFuelLines(CostsPreviewValues.mixed.driveFuel[3], onAddPrice: {})
        }
        try await CostsSnapshot.assertMatches(rows, name: "drive-fuel-lines-two-sources")
        try await CostsSnapshot.assertMatches(rows.frame(width: 180, alignment: .leading), name: "drive-fuel-lines-two-sources-narrow")
    }
}
