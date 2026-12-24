import Testing
import IterCosts
@testable import IterFeatures

/// "Drives estimated" has one home, the cost core's `CostsText.drivesEstimated`. The Day pane's note is that constant, alone or with
/// the fuel range's words after it, shown and spoken; the find-stops confirmation leads its notes with the same constant (its own
/// test is in IterTripAITests, which cannot see this module).
@Suite struct CostsDrivesEstimatedNote {
    @Test func theDayPanesNoteIsTheCoresConstant() {
        #expect(CostsText.drivesEstimated == "Drives estimated")
        #expect(CostsWords.drivesEstimatedNote(fuelRangeNotChecked: false) == CostsText.drivesEstimated)
        #expect(CostsWords.drivesEstimatedNoteSpoken(fuelRangeNotChecked: false) == CostsText.drivesEstimated)
        #expect(CostsWords.drivesEstimatedNote(fuelRangeNotChecked: true) == CostsText.drivesEstimated + " · fuel range not checked")
        #expect(CostsWords.drivesEstimatedNoteSpoken(fuelRangeNotChecked: true) == CostsText.drivesEstimated + ", fuel range not checked")
    }
}
