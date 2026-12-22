import SwiftUI
import Testing
@testable import IterScreens

/// A Summary day pane is a button that takes him to that day on the trip (DESIGN 2.12: "tapping one selects its day on the trip and
/// pops back to it"), so it shows that it opens, with the chevron the Costs bar's Summary row draws, and its hint says where it goes with
/// the day's own number. The trip's own pane opens nothing and draws none.
extension CostsViewTests {
    @Test func summarysDayPaneShowsThatItOpens() async throws {
        let montana = CostsPreviewValues.montana
        let summary = try await CostsSnapshot.frames(montana.pane(1, onSelectDay: {}), width: 375)
        let chevron = try #require(summary.frame("dayPane.chevron"), "Summary's pane draws its chevron")
        let card = try #require(summary.frame("dayPane.button"))
        #expect(chevron.maxX > card.maxX - 40 && chevron.minY < card.minY + 60, "trailing, on the title's line: \(chevron) in \(card)")
        let trip = try await CostsSnapshot.frames(montana.pane(1), width: 375)
        #expect(trip.frame("dayPane.chevron") == nil, "the trip's pane opens nothing and shows nothing")
        let locale = CostsPreviewValues.locale
        #expect(montana.pane(1, onSelectDay: {}).values(locale: locale).hint == "Shows Day 2 in the trip", "where it goes, with the day")
        #expect(CostsPreviewValues.sample.pane(2, onSelectDay: {}).values(locale: locale).hint == "Shows Day 3 in the trip")
    }
}
