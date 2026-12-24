import Foundation
import Testing
import IterConditions
import IterModel
@testable import IterFeatures

/// `ConditionsModel.timeline(for:)`, the light timeline of any day at the place: the selected day's is `timeline`, a day the feed holds
/// is read from its report, a day it does not is the sun's astronomy alone. On the conditions fixture (Mesa Arch, Mon, Oct 12, 2026). Each
/// test names its breakage.
@MainActor
@Suite struct CostsConditionsTimelineForTests {
    let today = ConditionsFixtures.today
    var tomorrow: LocalDay { today.adding(days: 1) }

    /// The fixture's model at its own clock, started, with today's state held and, when asked, tomorrow's.
    func make(tomorrowHeld: Bool, selected: LocalDay? = nil) -> ConditionsModel {
        let feed = FakeConditionsFeed()
        feed.set(.ready(ConditionsFixtures.report(day: today)), day: today)
        if tomorrowHeld { feed.set(.ready(ConditionsFixtures.report(day: tomorrow)), day: tomorrow) }
        let model = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { ConditionsFixtures.now }, selectedDay: selected)
        model.start()
        return model
    }

    /// For the selected day it is the model's own `timeline`, whole (the sun, the clouds of its report, every window with its score).
    /// Breaks if the accessor reads another source for the selected day, or leaves out what the report holds.
    @Test func forTheSelectedDayItIsTheTimeline() {
        let model = make(tomorrowHeld: true)
        #expect(!model.timeline.clouds.isEmpty && model.timeline.windows.allSatisfy { $0.score != nil }, "the fixture's timeline is the report's")
        #expect(model.timeline(for: today) == model.timeline)
    }

    /// For a day the feed holds, it is what that day's own timeline is when it is selected: tomorrow's clouds and scores, not today's.
    /// Breaks if the accessor ignores the held report (astronomy only), or answers with the selected day's.
    @Test func forAHeldDayItIsThatDaysOwnTimeline() {
        let model = make(tomorrowHeld: true), onTomorrow = make(tomorrowHeld: true, selected: tomorrow)
        let timeline = model.timeline(for: tomorrow)
        #expect(timeline == onTomorrow.timeline)
        #expect(timeline != model.timeline && !timeline.clouds.isEmpty && timeline.windows.allSatisfy { $0.score != nil })
        #expect(timeline.dayStart == tomorrow.start(in: ConditionsFixtures.zone))
    }

    /// For a day the feed does not hold, it is the sun's astronomy alone: the day's windows and sun events, no clouds, no score (never a 0).
    /// The accessor asks for nothing and changes nothing. Breaks if it invents weather for a day with no report, or moves the model's day.
    @Test func forADayNotHeldItIsAstronomyOnly() {
        let model = make(tomorrowHeld: false)
        let before = (model.selectedDay, model.timeline, model.hours.count)
        let timeline = model.timeline(for: tomorrow)
        #expect(timeline.clouds.isEmpty && timeline.windows.allSatisfy { $0.score == nil } && !timeline.windows.isEmpty)
        #expect(timeline.sunrise != nil && timeline.sunset != nil && timeline.dayStart == tomorrow.start(in: ConditionsFixtures.zone))
        #expect(timeline.sunrise != model.timeline.sunrise, "tomorrow's sunrise, not today's")
        let onTomorrow = ConditionsModel(place: ConditionsFixtures.place, feed: FakeConditionsFeed(), now: { ConditionsFixtures.now }, selectedDay: tomorrow)
        #expect(timeline == onTomorrow.timeline, "the astronomy a model selected on that day starts with")
        #expect(model.selectedDay == before.0 && model.timeline == before.1 && model.hours.count == before.2)
    }
}
