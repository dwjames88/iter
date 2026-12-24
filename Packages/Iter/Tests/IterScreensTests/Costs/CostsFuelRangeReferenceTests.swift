import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The fuel range check's references (`Design/snapshots/redesign/costs/`), Mac only through the suite's trait, three of them: the Day pane
/// carrying the warning, and Trip Settings with the check on (with the Route section shown) and needing the tank. 375 where a row or the
/// warning can wrap. Each test names the figures and words its image must show.
extension CostsReferenceTests {
    /// Montana day 2: "Over 4 h of driving", "No fuel stop for 501.2 mi · range about 429 mi", "Arrives after 12:00 PM", in that order. The
    /// schedule's two flags are injected, in reverse order (`CostsPreviewValues.fuelRangeSample`); the range warning is the model's.
    @Test func fuelRangeDayPane() async throws {
        try await CostsSnapshot.assertMatches(CostsPreviewValues.fuelRange.pane(1), name: "fuel-range-day-pane", widths: [PanelSize.inspector, 375])
    }

    /// The Route section (Avoid tolls, Avoid highways, its foot) and, in Vehicle and fuel, the check on: Reserve 15% and the foot.
    @Test func fuelRangeTripSettingsOn() async throws {
        let page = fuelRangePage(CostsSettingsSample.fuelRangeOn().settings(), showsRoute: true)
        try await CostsSnapshot.assertMatches(page, name: "trip-settings-fuel-range", widths: [PanelSize.inspector, 375])
    }

    /// The check on, the Camry with no tank: "Needs the vehicle's tank size" with its chevron in place of the Reserve.
    @Test func fuelRangeTripSettingsNeedsTank() async throws {
        try await CostsSnapshot.assertMatches(fuelRangePage(CostsSettingsSample.fuelRangeNeedsTank().settings()),
                                              name: "trip-settings-fuel-range-needs")
    }
}
