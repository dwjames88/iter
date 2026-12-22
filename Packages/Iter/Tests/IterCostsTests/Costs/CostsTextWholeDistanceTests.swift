import Foundation
import Testing
import IterCosts

/// A whole distance as shown, for the fuel range check's figures ("range about 290 mi", "at least 312 mi"): the unit as the tenths form
/// writes it, the figure grouped by the locale only between groups of three digits.
@Suite struct CostsTextWholeDistanceTests {
    @Test func aWholeDistanceIsShownInEitherUnit() {
        let en = Locale(identifier: "en_US")
        let miles = [0, 1, 290, 999, 1000, 1050].map { CostsText.distance(whole: $0, unit: .miles, locale: en) }
        #expect(miles == ["0 mi", "1 mi", "290 mi", "999 mi", "1,000 mi", "1,050 mi"] as [String])
        let kilometers = [0, 1, 290, 1050].map { CostsText.distance(whole: $0, unit: .kilometers, locale: en) }
        #expect(kilometers == ["0 km", "1 km", "290 km", "1,050 km"] as [String])
        // The same unit words as a distance inside a trip, which keeps its tenth.
        #expect(CostsText.distance(miles: 2900, kilometers: 4667, unit: .miles, locale: en) == "290.0 mi")
        // The locale's own grouping: German groups with a dot.
        #expect(CostsText.distance(whole: 1050, unit: .kilometers, locale: Locale(identifier: "de_DE")) == "1.050 km")
    }
}
