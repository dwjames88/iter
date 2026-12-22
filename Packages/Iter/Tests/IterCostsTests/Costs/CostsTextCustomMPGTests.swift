import Foundation
import Testing
import IterCosts

/// The trip's Custom economy keeps one decimal however round (DESIGN 6.1, R11-4; lead 03:34Z S6): "30.0 mpg custom", never "30 mpg
/// custom", which would read as an EPA rating. `mpg` and `economy`, the EPA figures', do not change.
@Suite struct CostsTextCustomMPGTests {
    let en = Locale(identifier: "en_US")

    @Test func aRoundCustomFigureKeepsItsDecimal() {
        #expect(CostsText.customMPG(30, locale: en) == "30.0")
        #expect(CostsText.customMPG(27.5, locale: en) == "27.5")
        #expect(CostsText.customMPG(1, locale: en) == "1.0")
        #expect(CostsText.customMPG(200, locale: en) == "200.0")
        #expect(CostsText.customMPG(nil, locale: en) == "–")
        #expect(CostsText.customMPG(0, locale: en) == "–")
    }

    @Test func epaFiguresStayWhole() {
        #expect(CostsText.mpg(30, locale: en) == "30")
        #expect(CostsText.economy(30, unit: .gallons, locale: en) == "30 mpg")
    }
}
