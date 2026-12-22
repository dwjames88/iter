import Foundation
import IterFeatures
import IterUI
import SwiftUI
import Testing
@testable import IterScreens

/// The references for Light here (`Design/snapshots/redesign/costs/`), Mac only through the suite's trait. Every figure is module 3's
/// derivation of fixed conditions: the sample's Mesa Arch at its clock (`PanelFixture`, as the place card's own references) and the
/// conditions fixture in a fake feed (`LightHereConditions`). No map and no network. 440 for each state; 280, the docked Mac card, where
/// the narrow panel changes the light bar's labels; dark for the chip and the bar. Go's form is drawn with its strip
/// (`lightHereGoHours`).
extension CostsReferenceTests {
    private func lightHereSample() async throws -> (conditions: ConditionsModel, now: Date) {
        let f = try PanelFixture()
        #expect(await f.settlePlaceCard(fromResults: false))
        return (f.models.conditionsModel(for: try #require(f.find.card?.place)), f.models.now)
    }

    private func lightHereValues(_ conditions: ConditionsModel, at now: Date, isNarrow: Bool = false, isSample: Bool) -> NextLightValues {
        NextLightValues(conditions: conditions, now: now, locale: Locale(identifier: "en_US"), isNarrow: isNarrow, isSample: isSample)
    }

    /// The sample's Mesa Arch on Mon, Dec 7, 6:20 PM: sunrise tomorrow at 7:24 AM, 58, 13 h 04 min (2.4 acceptance 8).
    @Test func lightHereCompact() async throws {
        let sample = try await lightHereSample()
        let view = LightHereView(lightHereValues(sample.conditions, at: sample.now, isSample: true), place: "Mesa Arch", form: .compact)
        try await CostsSnapshot.assertMatches(view, name: "light-here-compact", variants: [.light, .dark])
        let narrow = LightHereView(lightHereValues(sample.conditions, at: sample.now, isNarrow: true, isSample: true), place: "Mesa Arch", form: .compact)
        try await CostsSnapshot.assertMatches(narrow, name: "light-here-compact", widths: [280])
    }

    /// 10:00 PM, nothing chosen, Tuesday held: today's sunrise window is over, so the module is about Tuesday's: "Sunrise in 9 h 26 min",
    /// "tomorrow, Tue, Oct 13", the chip and the score line Tuesday's own, Tuesday's bar with no now tick, and no "golden until" or terrain
    /// line (their detail is another day's).
    @Test func lightHereTomorrowHeld() async throws {
        let clock = MovingClock(NextWindowConditions.at(22)), model = NextWindowConditions.model(clock: clock, tomorrow: .held)
        let view = LightHereView(lightHereValues(model, at: clock.now, isSample: false), place: "Mesa Arch", form: .compact)
        try await CostsSnapshot.assertMatches(view, name: "light-here-compact-tomorrow")
    }

    /// The sunrise window chosen and over at 8:30 AM: the window's name alone and how long ago it began, "Sunrise 1 h 5 min ago", its start,
    /// today, its own score and "golden until 8:01 AM"; the now tick after the outline.
    @Test func lightHereChosenAndOver() async throws {
        let clock = MovingClock(NextWindowConditions.at(6)), model = NextWindowConditions.model(clock: clock, tomorrow: .held)
        try NextWindowConditions.choose(.goldenMorning, on: model)
        clock.now = NextWindowConditions.at(8.5)
        let view = LightHereView(lightHereValues(model, at: clock.now, isSample: false), place: "Mesa Arch", form: .compact)
        try await CostsSnapshot.assertMatches(view, name: "light-here-compact-chosen-over")
    }

    /// Halfway through the fixture's sunrise window: "Sunrise ends in", the now tick inside the outline.
    @Test func lightHereInWindow() async throws {
        let now = try await LightHereConditions.insideSunrise()
        let conditions = await LightHereConditions.model(.inWindow, at: now)
        try await CostsSnapshot.assertMatches(LightHereView(lightHereValues(conditions, at: now, isSample: false), place: "Mesa Arch", form: .compact),
                                              name: "light-here-in-window")
    }

    /// Out of coverage: the window and the bar stay, "No forecast", the chip's en dash.
    @Test func lightHereNoForecast() async throws {
        let conditions = await LightHereConditions.model(.noForecast)
        let view = LightHereView(lightHereValues(conditions, at: LightHereConditions.morning, isSample: false), place: "Mesa Arch", form: .compact)
        try await CostsSnapshot.assertMatches(view, name: "light-here-no-forecast")
    }

    @Test func lightHereLoading() async throws {
        let conditions = await LightHereConditions.model(.loading)
        let view = LightHereView(lightHereValues(conditions, at: LightHereConditions.morning, isSample: false), place: "Mesa Arch", form: .compact)
        try await CostsSnapshot.assertMatches(view, name: "light-here-loading")
    }

    @Test func lightHereQuick() async throws {
        let conditions = await LightHereConditions.model(.quick)
        let view = LightHereView(lightHereValues(conditions, at: LightHereConditions.morning, isSample: false), place: "Mesa Arch", form: .compact)
        try await CostsSnapshot.assertMatches(view, name: "light-here-quick")
    }

    @Test func lightHereStale() async throws {
        let conditions = await LightHereConditions.model(.stale)
        let view = LightHereView(lightHereValues(conditions, at: LightHereConditions.morning, isSample: false), place: "Mesa Arch", form: .compact)
        try await CostsSnapshot.assertMatches(view, name: "light-here-stale")
    }
}
