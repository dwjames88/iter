import Foundation
import Testing
import IterModel
import IterSky
import IterConditions
import IterStore
@testable import IterFeatures

/// DESIGN.md E6: a score says its day, window, end, band, age and source; `scoreTarget` picks the window and day, and nil means the
/// place's own window on its next day, judged in the PLACE's zone by the MODEL's clock.
@MainActor
@Suite("FindScore and FindScoreTarget (E6)") struct FindScoreTargetTests {
    nonisolated static func at(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
    static let mon1820 = at("2026-12-07T18:20:00-07:00")
    static let mesa = CuratedSpots.spot(id: "mesa-arch")!        // sunrise
    static let delicate = CuratedSpots.spot(id: "delicate-arch")! // sunset
    static let tunnel = CuratedSpots.spot(id: "tunnel-view")!     // Pacific time
    static let dec = { (d: Int) in LocalDay(year: 2026, month: 12, day: d) }

    // MARK: "Next"

    @Test func atTheFixedClockEveryWindowOfTodayHasEndedSoNextIsTomorrowInThePlacesOwnZone() {
        #expect(FindScore.nextDay(for: Self.mesa, kind: nil, now: Self.mon1820) == Self.dec(8))
        #expect(FindScore.nextDay(for: Self.delicate, kind: nil, now: Self.mon1820) == Self.dec(8))
        #expect(FindScore.nextDay(for: Self.tunnel, kind: nil, now: Self.mon1820) == Self.dec(8), "17:20 Mon in Yosemite: sunset's golden hour ended at 4:5x PM")
        #expect(Self.mesa.timeZone.identifier == "America/Denver" && Self.tunnel.timeZone.identifier == "America/Los_Angeles")
    }

    @Test func beforeTheWindowHasEndedNextIsToday() {
        #expect(FindScore.nextDay(for: Self.mesa, kind: nil, now: Self.at("2026-12-07T06:00:00-07:00")) == Self.dec(7))
        #expect(FindScore.nextDay(for: Self.delicate, kind: nil, now: Self.at("2026-12-07T15:00:00-07:00")) == Self.dec(7))
        // Mesa Arch's golden morning of the 7th is 7:24 to 8:05 AM; "has not ended" is the test, so inside the window is still today.
        #expect(FindScore.nextDay(for: Self.mesa, kind: nil, now: Self.at("2026-12-07T07:50:00-07:00")) == Self.dec(7))
    }

    @Test func theWindowEndsAtItsEndToTheSecond() throws {
        let end = try #require(FindScore.engine.sessionWindow(for: Self.mesa, kind: .goldenMorning, on: Self.dec(7))).end
        #expect(FindScore.nextDay(for: Self.mesa, kind: nil, now: end.addingTimeInterval(-1)) == Self.dec(7))
        #expect(FindScore.nextDay(for: Self.mesa, kind: nil, now: end) == Self.dec(8), "at the end it has ended")
    }

    @Test func aWindowKindOverridesThePlacesOwn() {
        // Mesa Arch is a sunrise place; asked for the evening it is still today at 16:00 and tomorrow at 18:20.
        #expect(FindScore.nextDay(for: Self.mesa, kind: .goldenEvening, now: Self.at("2026-12-07T16:00:00-07:00")) == Self.dec(7))
        #expect(FindScore.nextDay(for: Self.mesa, kind: .goldenEvening, now: Self.mon1820) == Self.dec(8))
        #expect(FindScore.nextDay(for: Self.mesa, kind: .blueEvening, now: Self.at("2026-12-07T17:00:00-07:00")) == Self.dec(7), "blue hour runs to 5:28 PM")
        #expect(FindScore.nextDay(for: Self.mesa, kind: .night, now: Self.mon1820) == Self.dec(7), "night has not ended")
    }

    @Test func nextIsJudgedInThePlacesZoneNotTheDevicesOrTheOthers() {
        let tokyo = Place(name: "Shibuya", coordinate: Coordinate(latitude: 35.6595, longitude: 139.7005), timeZoneIdentifier: "Asia/Tokyo",
                          category: .urban, bestLight: [.sunrise], origin: .user)
        // Mon 18:20 in Moab is Tue 10:20 in Tokyo: that morning's golden hour (about 6:47 to 7:25 AM) is over, so next is Wed 9 Dec there.
        #expect(FindScore.nextDay(for: tokyo, kind: nil, now: Self.mon1820) == Self.dec(9))
        #expect(FindScore.nextDay(for: Self.mesa, kind: nil, now: Self.mon1820) == Self.dec(8))
    }

    // MARK: Days relative to the clock

    @Test func aScoresDayIsRelativeToTheClockInThePlacesOwnZone() {
        func score(_ day: LocalDay, zone: String) -> FindScore {
            FindScore(kind: .goldenMorning, start: Self.mon1820, day: day, value: 58, confidence: .high, isLoading: false, zoneIdentifier: zone)
        }
        let denver = "America/Denver", tokyo = "Asia/Tokyo"
        #expect(score(Self.dec(8), zone: denver).daysFromToday(now: Self.mon1820) == 1, "tomorrow")
        #expect(score(Self.dec(7), zone: denver).daysFromToday(now: Self.mon1820) == 0, "today")
        #expect(score(Self.dec(8), zone: tokyo).daysFromToday(now: Self.mon1820) == 0, "it is already the 8th in Tokyo")
        #expect(score(Self.dec(8), zone: denver).daysFromToday(now: Self.at("2026-12-08T00:30:00-07:00")) == 0, "after local midnight: today")
        #expect(score(Self.dec(8), zone: denver).daysFromToday(now: Self.at("2026-12-09T10:00:00-07:00")) == -1)
        #expect(LocalDay(year: 2026, month: 12, day: 31).days(to: LocalDay(year: 2027, month: 1, day: 22)) == 22)
    }

    // MARK: The fields

    private func report(_ place: Place, day: LocalDay, tier: ForecastTier = .complete, fetchedHoursBefore: Double = 0) -> SkyReport {
        var o = ConditionsFixtures.Options()
        o.tier = tier
        o.fetchedAt = ConditionsFixtures.now.addingTimeInterval(-fetchedHoursBefore * 3600)
        return ConditionsFixtures.report(day: day, options: o, place: place)
    }

    @Test func aScoredWindowCarriesItsDayEndBandAgeAndSource() throws {
        let day = Self.dec(8)
        let r = report(Self.mesa, day: day)
        let score = try #require(FindScore.make(state: .ready(r), place: Self.mesa, now: Self.mon1820, day: day, kind: nil))
        let window = try #require(r.daylight.window(score.kind))
        let sky = try #require(window.assessment.skyScore)
        #expect(score.kind == .goldenMorning && score.day == day && score.hasWindow)
        #expect(score.start == window.span.start && score.end == window.span.end && score.end > score.start)
        #expect(score.value == sky.value && score.band == sky.band && score.band == LightBand(score: sky.value))
        #expect(score.confidence == sky.confidence && score.source == sky.source && score.source != nil)
        #expect(score.asOf == sky.forecastFetchedAt && score.isStale == sky.isStale)
        #expect(score.state == .scored && !score.isLoading)
    }

    @Test func aStaleForecastIsMarkedAndSaysWhenItWasFetched() throws {
        // The fixture's own day and clock (12 Oct 2026, 06:00 in Utah): a forecast fetched 4 h before is past the engine's 3 h limit.
        let day = ConditionsFixtures.today, now = ConditionsFixtures.now
        let old = try #require(FindScore.make(state: .ready(report(Self.mesa, day: day, fetchedHoursBefore: 4)), place: Self.mesa, now: now, day: day, kind: nil))
        #expect(old.isStale, "older than the engine's 3 h limit")
        #expect(old.asOf == now.addingTimeInterval(-4 * 3600) && old.value != nil, "\"as of\" is when it was fetched")
        let fresh = try #require(FindScore.make(state: .ready(report(Self.mesa, day: day)), place: Self.mesa, now: now, day: day, kind: nil))
        #expect(!fresh.isStale && fresh.asOf == now)
    }

    @Test func aQuickForecastIsFlaggedAsStillImproving() throws {
        let day = Self.dec(8)
        let quick = try #require(FindScore.make(state: .ready(report(Self.mesa, day: day, tier: .quick)), place: Self.mesa, now: Self.mon1820, day: day, kind: nil))
        let complete = try #require(FindScore.make(state: .ready(report(Self.mesa, day: day)), place: Self.mesa, now: Self.mon1820, day: day, kind: nil))
        #expect(quick.isQuick && !complete.isQuick)
    }

    @Test func aWindowKindAsksForThatWindowAndNoOtherStandsInForIt() throws {
        let day = Self.dec(8)
        let r = report(Self.mesa, day: day)
        let evening = try #require(FindScore.make(state: .ready(r), place: Self.mesa, now: Self.mon1820, day: day, kind: .goldenEvening))
        #expect(evening.kind == .goldenEvening && evening.start == r.daylight.window(.goldenEvening)?.span.start)
        var noEvening = r
        noEvening.daylight.windows = r.daylight.windows.map { var w = $0; if w.kind == .goldenEvening { w.assessment = .unavailable(.beyondHorizon) }; return w }
        let none = try #require(FindScore.make(state: .ready(noEvening), place: Self.mesa, now: Self.mon1820, day: day, kind: .goldenEvening))
        #expect(none.value == nil && none.kind == .goldenEvening && none.state == .noForecast, "no number, and not the morning's")
    }

    @Test func aChipStillLoadingShowsTheWindowsOwnStartNotTheClock() throws {
        let loading = try #require(FindScore.make(state: .loading(previous: nil), place: Self.mesa, now: Self.mon1820, day: Self.dec(8), kind: nil))
        #expect(loading.state == .loading && loading.value == nil && loading.band == nil && loading.asOf == nil && loading.source == nil)
        let sunrise = try #require(FindScore.engine.sessionWindow(for: Self.mesa, kind: .goldenMorning, on: Self.dec(8)))
        #expect(loading.start == sunrise.start && loading.end == sunrise.end && loading.start != Self.mon1820, "the time never stands in for the clock")
        #expect(loading.day == Self.dec(8))
    }

    @Test func aPlaceNothingCanScoreHasNoNumberNotAZero() throws {
        var r = report(Self.mesa, day: Self.dec(8))
        r.daylight.windows = r.daylight.windows.map { var w = $0; w.assessment = .unavailable(.beyondHorizon); return w }
        let score = try #require(FindScore.make(state: .ready(r), place: Self.mesa, now: Self.mon1820, day: Self.dec(8), kind: nil))
        #expect(score.value == nil && score.band == nil && score.state == .noForecast)
    }

    // MARK: The model

    private func clockedRig(_ clock: TestClock, scores: FakeFindScores) throws -> Rig {
        var config = Rig.fastFind
        config.scoreLeadCount = 8
        return try Rig(configuration: config, scores: scores, now: clock.reader)
    }

    @Test func theDefaultTargetIsNextAndAskedForPerPlaceAtItsOwnNextDay() async throws {
        // The Results default is the shared next-light window (decision 1); the first version's per-place rule is `.next`.
        #expect(FindScoreTarget() == .nextLight && FindScoreTarget.next == FindScoreTarget(window: .placesOwn, day: .next))
        #expect(FindScoreTarget(day: nil, kind: nil) == .next && FindScoreTarget(day: Self.dec(9), kind: .goldenEvening) == FindScoreTarget(window: .kind(.goldenEvening), day: .date(Self.dec(9))))
        let clock = TestClock(Self.at("2026-12-07T18:20:00-07:00"))
        let fake = FakeFindScores()
        let r = try clockedRig(clock, scores: fake)
        #expect(r.model.scoreTarget == .nextLight)
        r.model.scoreTarget = .next   // this test is about each place's own next day
        await r.search()
        #expect(!fake.requests.isEmpty)
        // Requests were made as partial lists arrived, for places a later list merged away; the ones that matter are the rows' own.
        let slots = r.model.rows.compactMap { row in r.model.scoreTargets[row.id] }
        #expect(slots.count == r.model.rows.count && slots.count == 6)
        for slot in slots {
            let request = try #require(fake.requests.last { $0.placeID == slot.place.id })
            #expect(request.day == FindScore.nextDay(for: slot.place, kind: nil, now: clock.now), "the place's own next day")
            #expect(request.day == LocalDay(year: 2026, month: 12, day: 8) || request.day == LocalDay(year: 2026, month: 12, day: 7))
            #expect(slot.kind == nil, "no window is forced")
        }
    }

    @Test func settingADayAndAWindowForgetsTheOldScoresAndAsksAgainForThatDay() async throws {
        let fake = FakeFindScores()
        let r = try clockedRig(TestClock(Self.mon1820), scores: fake)
        await r.search()
        let before = fake.requests.count
        let asked = Set(fake.requests.map(\.placeID))
        r.model.scoreTarget = FindScoreTarget(day: Self.dec(9), kind: .goldenEvening)
        #expect(Set(fake.cancelled) == asked, "what was held is cancelled")
        let fresh = Array(fake.requests.dropFirst(before))
        #expect(!fresh.isEmpty && fresh.allSatisfy { $0.day == Self.dec(9) && $0.priority == .onScreen })
        for row in r.model.rows.prefix(fresh.count) {
            let score = try #require(row.score)
            #expect(score.kind == .goldenEvening && score.day == Self.dec(9) && score.value == nil && score.state == .loading,
                    "no chip carries the old day's number")
        }
    }

    @Test func settingTheSameTargetAgainChangesNothing() async throws {
        let fake = FakeFindScores()
        let r = try clockedRig(TestClock(Self.mon1820), scores: fake)
        await r.search()
        // What the search itself did is not what is being tested: while results were still arriving it asked for a place a later list merged
        // away and let that slot go (a cancel). So compare against the counts at this moment, not against zero.
        let requests = fake.requests.count, cancelled = fake.cancelled.count
        let scores = r.model.rows.map(\.score), order = r.model.rows.map(\.id), phase = r.model.sortPhase
        r.model.scoreTarget = .nextLight
        #expect(fake.requests.count == requests, "no request")
        #expect(fake.cancelled.count == cancelled, "nothing cancelled")
        #expect(r.model.rows.map(\.score) == scores && r.model.rows.map(\.id) == order && r.model.sortPhase == phase, "no chip and no row moved")
    }

    @Test func eachPlacesOwnNextDayMovesOnWhenTheClockPassesTheEndOfItsWindow() async throws {
        let clock = TestClock(Self.at("2026-10-12T06:00:00-06:00"))   // morning in Utah
        let fake = FakeFindScores()
        let r = try clockedRig(clock, scores: fake)
        r.model.scoreTarget = .next
        await r.search()
        // Discovered places have no "best light" of their own, so they default to sunset: the golden evening of the 12th ends at sunset.
        let targets = r.model.rows.compactMap { r.model.scoreTargets[$0.id] }
        #expect(!targets.isEmpty && targets.allSatisfy { $0.place.defaultIntent == .sunset })
        let today = LocalDay(year: 2026, month: 10, day: 12), tomorrow = LocalDay(year: 2026, month: 10, day: 13)
        #expect(targets.allSatisfy { $0.day == today })
        let calls = fake.requests.count
        clock.set(Self.at("2026-10-12T15:00:00-06:00"))   // still before sunset
        r.model.refreshScoreDays()
        #expect(fake.requests.count == calls, "the window has not ended: nothing moved, nothing asked")
        clock.set(Self.at("2026-10-12T19:30:00-06:00"))   // after sunset
        r.model.refreshScoreDays()
        let fresh = fake.requests.dropFirst(calls)
        #expect(!fresh.isEmpty && fresh.allSatisfy { $0.day == tomorrow }, "tomorrow's slots are asked for")
        #expect(r.model.rows.compactMap { r.model.scoreTargets[$0.id] }.allSatisfy { $0.day == tomorrow })
        let after = fake.requests.count
        r.model.refreshScoreDays()
        #expect(fake.requests.count == after)
    }

    @Test func aQuickChoiceKeepsTheDayItNamesAsTheOldScreensDo() async throws {
        let clock = TestClock(Self.at("2026-10-12T20:00:00-06:00"))   // after sunset
        let fake = FakeFindScores()
        let r = try clockedRig(clock, scores: fake)
        r.model.mapRegion = GeoRegion(center: FindFixtures.canyonlands, latitudeDelta: 0.6, longitudeDelta: 0.6)
        r.model.runQuickChoice(.today)
        #expect(await waitUntil { r.model.phase == .finished && !fake.requests.isEmpty })
        #expect(fake.requests.allSatisfy { $0.day == LocalDay(year: 2026, month: 10, day: 12) }, "Today scores today, even with no light left (the old note says so)")
        #expect(r.model.scoreDayOffset == 0)
    }
}
