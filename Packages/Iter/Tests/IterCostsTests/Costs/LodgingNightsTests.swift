import Testing
import IterCosts

/// The Lodging caption's two figures, "2 nights · 2 unpriced": the nights with a stay, and how many of them have no price. They are
/// counted stay by stay, so a priced stay on a day cannot hide an unpriced one on the same day.
@Suite struct LodgingNightsTests {
    @Test func twoStaysOnOneDayAreCountedEachOnItsOwn() {
        let stays = [LodgingCost(dayIndex: 0, nights: 1, cents: 18_900), LodgingCost(dayIndex: 0, nights: 2, cents: nil)]
        let totals = compute([CostLeg(dayIndex: 0, distanceMeters: 1000)], lodging: stays).totals
        #expect([totals.nights, totals.unpricedNights, totals.lodgingCents] == [3, 2, 18_900] as [Int])
        #expect(CostsText.lodgingCaption(nights: totals.nights, unpriced: totals.unpricedNights) == "3 nights · 2 unpriced")
    }

    @Test func aStayWhosePriceIsOutOfRangeIsUnpriced() {
        let stays = [LodgingCost(dayIndex: 0, nights: 2, cents: 2_000_000_000_000), LodgingCost(dayIndex: 1, nights: 1, cents: 0)]
        let totals = compute([CostLeg(dayIndex: 1, distanceMeters: 1000)], lodging: stays).totals
        // A stay that is free is priced: it is $0.00, not unknown.
        #expect([totals.nights, totals.unpricedNights, totals.lodgingCents] == [3, 2, 0] as [Int])
    }

    @Test func oneStayPerDayIsAsBefore() {
        let stays = [LodgingCost(dayIndex: 0, nights: 1, cents: 18_900), LodgingCost(dayIndex: 1, nights: 2, cents: nil)]
        let legs = (0..<3).map { CostLeg(dayIndex: $0, distanceMeters: 100_000) }
        let totals = compute(legs, lodging: stays).totals
        #expect([totals.nights, totals.unpricedNights, totals.lodgingCents] == [3, 2, 18_900] as [Int])
        #expect(compute([], lodging: []).totals.unpricedNights == 0)
    }
}
