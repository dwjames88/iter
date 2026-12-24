import Foundation
import IterFeatures
import IterModel
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The kit writes "10:00 PM" with a narrow no-break space; a test reads it as a plain space.
private func plainText(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}

/// Go's strip fed by `ConditionsModel.hours(from:)` runs past midnight when the next day is held, and each of its columns is
/// the column module 7 draws for that hour on the day it belongs to (today's selected, or Tuesday's). Module 7 itself is not changed: it
/// still draws the selected day's `hours`. Each test names its breakage.
extension CostsViewTests {
    /// The conditions fixture at 10 PM on Monday, Oct 12, 2026 (Mesa Arch, Denver), with and without Tuesday's state held. Breaks if the
    /// strip stops at midnight with Tuesday held, pads without it, or draws an hour other than module 7's.
    @Test func theStripCrossesMidnightWhenTheNextDayIsHeld() async throws {
        let locale = Locale(identifier: "en_US"), zone = ConditionsFixtures.zone
        let tenPM = ConditionsFixtures.today.start(in: zone).addingTimeInterval(22 * 3600), tuesday = ConditionsFixtures.today.adding(days: 1)
        for tuesdayHeld in [false, true] {
            let feed = FakeConditionsFeed()
            feed.set(.ready(ConditionsFixtures.report(day: ConditionsFixtures.today)), day: ConditionsFixtures.today)
            if tuesdayHeld { feed.set(.ready(ConditionsFixtures.report(day: tuesday)), day: tuesday) }
            let today = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { tenPM })
            today.start()
            let columns = try #require(LightHereHours.columns(from: today.hours(from: tenPM), at: tenPM, zone: zone, locale: locale))
            #expect(columns.map { plainText($0.time) } == (tuesdayHeld ? ["10:00 PM", "11:00 PM", "12:00 AM", "1:00 AM"] : ["10:00 PM", "11:00 PM"]))

            let selectedTuesday = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { tenPM }, selectedDay: tuesday)
            selectedTuesday.start()
            let module7 = (today.hours + selectedTuesday.hours).filter { row in columns.contains { $0.id == row.time } }
                .map { HourByHourColumn($0, zone: zone, locale: locale) }
            #expect(columns == module7, "each column is module 7's for its own day")
        }
    }
}
