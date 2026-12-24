import Testing
import IterCosts
@testable import IterFeatures

/// A distance in words has one form, the cost core's `CostsText.distanceSpoken`: the Day pane, the Summary and the range warning say
/// it through `CostsWords.spokenDistance`, and the find-stops words call the same function (their own test is in IterTripAITests,
/// which cannot see this module).
@Suite struct CostsSpokenDistance {
    @Test func theCostWordsSayTheCoresDistance() {
        for tenths in [4, 1_750, 10_503] {
            for unit in [DistanceUnit.miles, .kilometers] {
                #expect(CostsWords.spokenDistance(tenths: tenths, unit: unit) == CostsText.distanceSpoken(tenths: tenths, unit: unit))
            }
        }
        for whole in [0, 1, 1_050] {
            for unit in [DistanceUnit.miles, .kilometers] {
                #expect(CostsWords.spokenDistance(whole: whole, unit: unit) == CostsText.distanceSpoken(whole: whole, unit: unit))
            }
        }
        #expect(CostsWords.spokenDistance(tenths: 10_503, unit: .miles) == "1,050.3 miles")
        #expect(CostsWords.spokenDistance(whole: 1_050, unit: .miles) == "1,050 miles")
    }
}
