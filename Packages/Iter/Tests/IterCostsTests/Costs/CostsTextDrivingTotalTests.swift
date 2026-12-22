import Foundation
import Testing
import IterCosts

/// DESIGN 6.1's Driving total and R13-1: a sum of driving time stays in hours and minutes at any size, "52 h 10 min", spoken "52 hours
/// 10 minutes", never days; below 48 h it reads as the house's short duration does, a number and its unit joined by a no-break space.
@Suite struct CostsTextDrivingTotalTests {
    let en = Locale(identifier: "en_US")

    @Test func aDrivingTotalIsHoursAndMinutesAtAnySize() {
        let shown = [0, 7, 45, 60, 61, 120, 314, 617, 2880, 3130, 60_000].map { CostsText.drivingTotal(minutes: $0, locale: en) }
        #expect(shown == ["0\u{00A0}min", "7\u{00A0}min", "45\u{00A0}min", "1\u{00A0}h", "1\u{00A0}h 1\u{00A0}min", "2\u{00A0}h",
                          "5\u{00A0}h 14\u{00A0}min", "10\u{00A0}h 17\u{00A0}min", "48\u{00A0}h", "52\u{00A0}h 10\u{00A0}min",
                          "1,000\u{00A0}h"] as [String])
        #expect(CostsText.drivingTotal(minutes: nil, locale: en) == CostsText.unknown)
        // Never a word for days, whatever the size.
        #expect(!shown.contains { $0.contains("day") || $0.contains(" d") })
    }

    @Test func itsSpokenTwinIsWords() {
        let spoken = [0, 1, 7, 60, 61, 3130].map { CostsText.drivingTotalSpoken(minutes: $0) }
        #expect(spoken == ["0 minutes", "1 minute", "7 minutes", "1 hour", "1 hour 1 minute", "52 hours 10 minutes"] as [String])
    }
}
