import Testing
import IterCosts

/// A distance in words is the cost core's one form, English in every region: the figure the screen shows, grouped by commas, the
/// tenth always said inside a trip, one mile singular only in the whole form. Every expected string here is written out by hand.
@Suite struct CostsTextDistanceSpokenTests {
    @Test func aDistanceIsSpokenAsTheScreenShowsIt() {
        #expect(CostsText.distanceSpoken(tenths: 10_503, unit: .miles) == "1,050.3 miles")
        #expect(CostsText.distanceSpoken(tenths: 4, unit: .miles) == "0.4 miles")
        #expect(CostsText.distanceSpoken(tenths: 1_750, unit: .miles) == "175.0 miles")
        #expect(CostsText.distanceSpoken(tenths: 2_816, unit: .kilometers) == "281.6 kilometers")
        #expect(CostsText.distanceSpoken(tenths: 12_345_678, unit: .kilometers) == "1,234,567.8 kilometers")
        #expect(CostsText.distanceSpoken(whole: 1_050, unit: .miles) == "1,050 miles")
        #expect(CostsText.distanceSpoken(whole: 1, unit: .miles) == "1 mile")
        #expect(CostsText.distanceSpoken(whole: 0, unit: .miles) == "0 miles")
        #expect(CostsText.distanceSpoken(whole: 999, unit: .miles) == "999 miles")
        #expect(CostsText.distanceSpoken(whole: 1_000, unit: .kilometers) == "1,000 kilometers")
        #expect(CostsText.distanceSpoken(whole: 1, unit: .kilometers) == "1 kilometer")
        #expect(CostsText.distanceSpoken(whole: 1_000_000, unit: .miles) == "1,000,000 miles")
        // A figure shown as "–" is said "no data", in every module that speaks one.
        #expect(CostsText.unknownSpoken == "no data")
    }
}
