import Foundation
import Testing
import IterModel
import IterSources
import IterSky
import IterAstro
import IterConditions
@testable import IterFeatures

// E15: the week grid. Three rows (sunrise, sunset, night) by seven days, read from the reports the feed already holds.
// Fixed clock: ConditionsFixtures.now = 06:00 on Mon 12 Oct 2026 at Mesa Arch (Denver time), before that day's sunrise.

@MainActor
private func loaded(place: Place = ConditionsFixtures.place, now: @escaping @Sendable () -> Date = { ConditionsFixtures.now },
                    days: Range<Int> = 0..<10, outlookDays: Int = 10, selectedDay: LocalDay? = nil,
                    report: (LocalDay) -> SkyReport = { ConditionsFixtures.report(day: $0) }) async -> (ConditionsModel, FakeConditionsFeed) {
    let feed = FakeConditionsFeed()
    let m = ConditionsModel(place: place, feed: feed, now: now, outlookDays: outlookDays, selectedDay: selectedDay)
    m.start()
    let today = LocalDay(now(), in: place.timeZone)
    for n in days {
        let d = today.adding(days: n)
        feed.set(.ready(report(d)), place: place.id, day: d)
    }
    _ = await waitUntil { m.weekTiers.count == days.count } // the model holds every report the feed was given
    return (m, feed)
}

private let day0 = ConditionsFixtures.today
private func day(_ n: Int) -> LocalDay { day0.adding(days: n) }
private let rowKinds: [LightWindowKind] = [.goldenMorning, .goldenEvening, .night]

@MainActor
@Suite("ConditionsModel: week rows (E15)")
struct ConditionsWeekTests {
    @Test func threeRowsOfSevenDaysInTheOrderTheCardDraws() async {
        let (m, _) = await loaded()
        defer { m.stop() }
        #expect(m.week.map(\.kind) == rowKinds)
        #expect(m.week.allSatisfy { $0.cells.count == 7 })
        let days = m.week[0].cells.map(\.day)
        #expect(days == (0..<7).map(day), "starts today: the sunrise window has not ended at 6:00 AM")
        #expect(m.week.allSatisfy { $0.cells.map(\.day) == days })
        #expect(m.week.allSatisfy { r in r.cells.allSatisfy { $0.kind == r.kind } })
    }

    @Test func eachCellCarriesTheEnginesScoreBandConfidenceAndWindowTime() throws {
        // Scores and confidence chosen per window and day, the way the engine would give them.
        let confidences: [Confidence] = [.high, .medium, .medium, .low, .low, .low, .low, .low, .low, .low]
        let scores: [LightWindowKind: [Int]] = [.goldenMorning: [58, 81, 82, 75, 27, 82, 83, 80, 80, 80],
                                                .goldenEvening: [36, 78, 75, 74, 43, 71, 81, 80, 80, 80],
                                                .night: [28, 34, 41, 33, 61, 36, 34, 80, 80, 80]]
        let m = ConditionsModel(place: ConditionsFixtures.place, feed: FakeConditionsFeed(), now: { ConditionsFixtures.now })
        var reports: [LocalDay: SkyReport] = [:]
        for n in 0..<10 {
            reports[day(n)] = ConditionsFixtures.report(ConditionsFixtures.report(day: day(n)), scores: scores.mapValues { $0[n] }, confidence: confidences[n])
        }
        let rows = ConditionsDerivation.week(place: m.place, now: ConditionsFixtures.now, selectedDay: day(0), focus: nil, outlookDays: m.outlookDays,
                                             windows: reports.mapValues(\.daylight.windows), tiers: reports.mapValues(\.tier), geometry: { m.geometry(for: $0) })
        for row in rows {
            for (i, cell) in row.cells.enumerated() {
                #expect(cell.score == scores[row.kind]![i] && cell.load == .ready, "\(row.kind) \(cell.day)")
                #expect(cell.band == LightBand(score: scores[row.kind]![i]))
                #expect(cell.confidence == confidences[i] && cell.isLowConfidence == (confidences[i] == .low))
                let window = try #require(reports[cell.day]?.daylight.window(row.kind))
                #expect(cell.span == window.span)
                #expect(cell.start?.instant == window.span.start && cell.end?.instant == window.span.end)
            }
        }
    }

    @Test func aCellWithNoDataSaysSoAndIsNeverZero() async throws {
        // Days 0 and 1 have reports; the rest have not answered. Day 2 has one whose forecast is out of coverage.
        var o = ConditionsFixtures.Options()
        o.outOfCoverage = true
        let (m, _) = await loaded(days: 0..<3, report: { d in d == day(2) ? ConditionsFixtures.report(day: d, options: o) : ConditionsFixtures.report(day: d) })
        defer { m.stop() }
        let sunrise = try #require(m.week.first { $0.kind == .goldenMorning })
        #expect(sunrise.cells[0].load == .ready && sunrise.cells[0].score != nil)
        #expect(sunrise.cells[2].load == .unavailable(.noForecast([.outsideCoverage])))
        #expect(sunrise.cells[2].score == nil && sunrise.cells[2].band == nil && sunrise.cells[2].confidence == nil)
        for cell in sunrise.cells[3...] {
            #expect(cell.load == .loading && cell.score == nil, "not loaded is not zero: \(cell.day)")
            #expect(cell.start != nil, "the window time is astronomy: known before any forecast")
        }
        #expect(m.week.flatMap(\.cells).allSatisfy { ($0.load == .ready) == ($0.score != nil) })
        #expect(m.week.flatMap(\.cells).filter { $0.score == nil }.allSatisfy { !$0.isLowConfidence }, "no data is not low confidence")
    }

    @Test func aWindowThatHasEndedIsPassedNotScored() async throws {
        let (m, _) = await loaded(report: { d in
            var r = ConditionsFixtures.report(day: d)
            if d == day(0) { r.daylight.windows = r.daylight.windows.map { var w = $0; if w.kind == .goldenMorning { w.assessment = .unavailable(.inThePast) }; return w } }
            return r
        })
        defer { m.stop() }
        let cell = try #require(m.week.first { $0.kind == .goldenMorning }?.cells.first)
        #expect(cell.load == .unavailable(.inThePast) && cell.score == nil)
        #expect(cell.start != nil)
    }

    @Test func aCellKnowsWhenItsWindowHasEndedOnTheModelsClock() async throws {
        // The reports were made at 6:00 AM and score today's sunrise; the model's clock is now past that window but not today's sunset.
        let sunrise = try #require(ConditionsFixtures.report(day: day(0)).daylight.window(.goldenMorning)).span
        let (m, _) = await loaded(now: { sunrise.end.addingTimeInterval(60) })
        defer { m.stop() }
        let today = m.week.map { row in row.cells.first { $0.isToday } }
        let morning = try #require(today[0]), evening = try #require(today[1])
        #expect(morning.kind == .goldenMorning && morning.hasEnded, "the report says scored; the clock says it is over")
        #expect(morning.load == .ready, "the engine's assessment is left as the engine made it")
        #expect(!evening.hasEnded)
        let tomorrow = try #require(m.week[0].cells.first { $0.dayOffset == 1 })
        #expect(!tomorrow.hasEnded)
    }

    @Test func lowConfidenceCellsAreTheEnginesLowAndOnlyThose() async throws {
        let (m, _) = await loaded(report: { d in
            let c: Confidence = d == day(0) ? .high : (d == day(1) ? .medium : .low)
            return ConditionsFixtures.report(ConditionsFixtures.report(day: d), scores: [.goldenMorning: 70, .goldenEvening: 70, .night: 70], confidence: c)
        })
        defer { m.stop() }
        let sunrise = try #require(m.week.first { $0.kind == .goldenMorning })
        #expect(sunrise.cells.map(\.isLowConfidence) == [false, false, true, true, true, true, true])
        #expect(sunrise.cells.map(\.confidenceValue) == [1, 0.5, 0.2, 0.2, 0.2, 0.2, 0.2])
    }

    // MARK: Final or provisional

    @Test func aScoreFromAReportThatIsNotCompleteIsProvisionalAndOtherwiseActsAsAReadyOne() async throws {
        var near = ConditionsFixtures.Options()
        near.tier = .nearTerm
        let (m, _) = await loaded(selectedDay: day(1), report: { ConditionsFixtures.report(day: $0, options: near) })
        defer { m.stop() }
        let cells = m.week.flatMap(\.cells)
        #expect(cells.allSatisfy { $0.load == .provisional && $0.isProvisional && $0.tier == .nearTerm })
        #expect(cells.allSatisfy { $0.score != nil && $0.band != nil && $0.confidence != nil }, "drawn with its number, never blanked")
        // It can be next, it can be chosen, and the headline follows it, as a ready cell would.
        #expect(cells.filter(\.isNext).count == 1)
        let cell = try #require(m.week.first { $0.kind == .goldenEvening }?.cells.first { $0.dayOffset == 2 })
        m.select(cell)
        #expect(await waitUntil { m.headline?.kind == .goldenEvening && m.selectedDay == day(2) })
        #expect(m.headline?.value == cell.score && m.headline?.tier == .nearTerm)
        #expect(m.week.flatMap(\.cells).filter(\.isSelected).map(\.id) == [cell.id])
    }

    @Test func aProvisionalCellTurnsReadyInOneStepAndAReadyOneStaysReadyWhileItReloads() {
        let m = ConditionsModel(place: ConditionsFixtures.place, feed: FakeConditionsFeed(), now: { ConditionsFixtures.now })
        var near = ConditionsFixtures.Options()
        near.tier = .nearTerm
        let early = ConditionsFixtures.report(day: day(1), options: near), final = ConditionsFixtures.report(day: day(1))
        var states: [LocalDay: ConditionsLoadState] = [:]
        for n in 0..<10 { states[day(n)] = .ready(ConditionsFixtures.report(day: day(n))) }
        var loads: [WeekCell.Load] = [], scores: [Int?] = [], best: [Bool?] = []
        // As the store goes: the near-term report, a restarted load keeping it, the complete report, a refresh keeping that.
        for state in [ConditionsLoadState.ready(early), .loading(previous: early), .ready(final), .loading(previous: final)] {
            states[day(1)] = state
            m.apply(states)
            loads.append(m.week[0].cells[1].load)
            scores.append(m.week[0].cells[1].score)
            best.append(m.whenToGo?.isProvisional)
        }
        #expect(loads == [.provisional, .provisional, .ready, .ready])
        #expect(scores.allSatisfy { $0 != nil && $0 == scores[0] }, "only the claim changes, not the score")
        #expect(best == [true, true, false, false], "the best day is provisional while any day is")
    }

    @Test func aWindowWithNoScoreFromAReportThatIsNotCompleteIsLoadingUnlessItIsOver() {
        let m = ConditionsModel(place: ConditionsFixtures.place, feed: FakeConditionsFeed(), now: { ConditionsFixtures.now })
        func report(_ tier: ForecastTier, _ why: SkyUnavailable) -> SkyReport {
            var o = ConditionsFixtures.Options()
            o.tier = tier
            var r = ConditionsFixtures.report(day: day(1), options: o)
            r.daylight.windows = r.daylight.windows.map { var w = $0; if w.kind == .goldenMorning { w.assessment = .unavailable(why) }; return w }
            return r
        }
        var loads: [WeekCell.Load] = []
        for (tier, why) in [(ForecastTier.quick, SkyUnavailable.beyondHorizon), (.complete, .beyondHorizon), (.quick, .inThePast)] {
            m.apply([day(1): .ready(report(tier, why))])
            loads.append(m.week[0].cells[1].load)
        }
        #expect(loads == [.loading, .unavailable(.beyondHorizon), .unavailable(.inThePast)], "a better tier may still score it")
    }

    // MARK: Which seven days, and which cell is next

    @Test func theWeekStartsOnTheDayOfTheNextSunriseOrSunsetOnTheModelsClock() async throws {
        let report = ConditionsFixtures.report(day: day(0))
        let sunset = try #require(report.daylight.window(.goldenEvening)).span
        // Before sunrise: today. During today's sunset window: still today. After it: tomorrow.
        for (clock, startOffset) in [(ConditionsFixtures.now, 0), (sunset.start.addingTimeInterval(60), 0), (sunset.end.addingTimeInterval(60), 1)] {
            let (m, _) = await loaded(now: { clock })
            #expect(m.week[0].cells.first?.dayOffset == startOffset, "\(clock)")
            #expect(m.week[0].cells.map(\.dayOffset) == (startOffset..<(startOffset + 7)).map { $0 }, "\(clock)")
            #expect(m.week.allSatisfy { $0.cells.count == 7 })
            m.stop()
        }
    }

    @Test func nextIsThePlacesOwnWindowOnTheFirstDayItHasNotEnded() async throws {
        let sunrise = try #require(ConditionsFixtures.report(day: day(0)).daylight.window(.goldenMorning)).span
        let sunset = try #require(ConditionsFixtures.report(day: day(0)).daylight.window(.goldenEvening)).span
        let (before, _) = await loaded()
        let b = before.week.flatMap(\.cells).filter(\.isNext)
        #expect(b.count == 1 && b.first?.kind == .goldenMorning && b.first?.dayOffset == 0, "Mesa Arch is a sunrise place")
        before.stop()
        let (after, _) = await loaded(now: { sunrise.end.addingTimeInterval(60) })
        let a = after.week.flatMap(\.cells).filter(\.isNext)
        #expect(a.count == 1 && a.first?.kind == .goldenMorning && a.first?.dayOffset == 1, "today's sunrise is over: tomorrow's")
        after.stop()
        // A sunset place: its own window, not the earliest one.
        var sunsetPlace = ConditionsFixtures.place
        sunsetPlace.bestLight = [.sunset]
        let (s, _) = await loaded(place: sunsetPlace, report: { ConditionsFixtures.report(day: $0, place: sunsetPlace) })
        let n = s.week.flatMap(\.cells).filter(\.isNext)
        #expect(n.count == 1 && n.first?.kind == .goldenEvening && n.first?.dayOffset == 0)
        s.stop()
        // The place's window has ended today: its next one is tomorrow's.
        let (late, _) = await loaded(place: sunsetPlace, now: { sunset.end.addingTimeInterval(60) }, report: { ConditionsFixtures.report(day: $0, place: sunsetPlace) })
        #expect(late.week.flatMap(\.cells).filter(\.isNext).map(\.dayOffset) == [1])
        late.stop()
    }

    @Test func aNightPlaceStartsTheWeekOnTonightEvenAfterTheLastSunset() async throws {
        let sunset = try #require(ConditionsFixtures.report(day: day(0)).daylight.window(.goldenEvening)).span
        var nightPlace = ConditionsFixtures.place
        nightPlace.bestLight = [.night]
        let (m, _) = await loaded(place: nightPlace, now: { sunset.end.addingTimeInterval(60) }, report: { ConditionsFixtures.report(day: $0, place: nightPlace) })
        defer { m.stop() }
        #expect(m.week[0].cells.first?.dayOffset == 0, "tonight's night window has not ended")
        let next = m.week.flatMap(\.cells).filter(\.isNext)
        #expect(next.map(\.kind) == [.night] && next.map(\.dayOffset) == [0])
    }

    @Test func aBlueHourPlaceHasNoBlueRowSoNextIsTheFirstWindowOfTheGrid() async throws {
        var blue = ConditionsFixtures.place
        blue.bestLight = [.blueHour]
        let (m, _) = await loaded(place: blue, report: { ConditionsFixtures.report(day: $0, place: blue) })
        defer { m.stop() }
        #expect(m.week.map(\.kind) == rowKinds)
        let next = m.week.flatMap(\.cells).filter(\.isNext)
        #expect(next.count == 1 && next.first?.kind == .goldenMorning && next.first?.dayOffset == 0)
    }

    // MARK: Selecting

    @Test func theSelectedCellIsTheSelectedDaysHeadlineWindowUntilACellIsChosen() async throws {
        let (m, _) = await loaded(selectedDay: day(1))
        defer { m.stop() }
        let selected = m.week.flatMap(\.cells).filter(\.isSelected)
        #expect(selected.count == 1 && selected.first?.dayOffset == 1 && selected.first?.kind == m.headline?.kind)
        #expect(m.selectedWindow == nil)
    }

    @Test func selectingACellSelectsItsDayAndScrubsToItsWindowAndTheHeadlineFollows() async throws {
        let (m, feed) = await loaded()
        defer { m.stop() }
        let before = feed.requests.count
        let cell = try #require(m.week.first { $0.kind == .goldenEvening }?.cells.first { $0.dayOffset == 2 })
        m.select(cell)
        #expect(m.selectedDay == day(2) && m.selectedWindow == .goldenEvening)
        #expect(await waitUntil { m.headline?.kind == .goldenEvening && m.windows.first?.span != nil })
        let w = try #require(m.windows.first { $0.kind == .goldenEvening })
        #expect(m.scrubTime == w.span.midpoint, "the compass sits in that window")
        #expect(m.headline?.value == cell.score, "module 3 shows the cell's own score")
        let now = m.week.flatMap(\.cells).filter(\.isSelected)
        #expect(now.count == 1 && now.first?.id == cell.id)
        // Choosing a cell of the same day changes the window and not the day.
        let sameDay = try #require(m.week.first { $0.kind == .night }?.cells.first { $0.dayOffset == 2 })
        m.select(sameDay)
        #expect(m.selectedDay == day(2) && m.headline?.kind == .night && m.headline?.value == sameDay.score)
        #expect(m.week.flatMap(\.cells).filter(\.isSelected).map(\.id) == [sameDay.id])
        // Only the selected day was asked for, once, by select(day:).
        #expect(feed.requests.dropFirst(before).allSatisfy { $0.day == day(2) && $0.priority == .onScreen })
    }

    @Test func buildingTheWeekMakesNoRequestAndMovesNoDay() async throws {
        let feed = FakeConditionsFeed()
        let m = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { ConditionsFixtures.now })
        m.start()
        #expect(feed.requests.count == 1)
        _ = m.week
        #expect(feed.requests.count == 1 && m.selectedDay == day(0))
        for n in 0..<10 { feed.set(.ready(ConditionsFixtures.report(day: day(n))), day: day(n)) }
        #expect(await waitUntil { m.week.first?.cells.first?.load == .ready })
        let requested = feed.requests.count
        for _ in 0..<5 { _ = m.week }
        #expect(feed.requests.count == requested && m.selectedDay == day(0), "reading the week asks for nothing and selects nothing")
        #expect(feed.requests.dropFirst().allSatisfy { $0.priority == .background }, "the outlook the model already requests fills it")
        m.stop()
    }

    @Test func nothingIsLoadedYetMeansEveryCellSaysLoadingWithItsWindowTime() {
        let m = ConditionsModel(place: ConditionsFixtures.place, feed: FakeConditionsFeed(), now: { ConditionsFixtures.now })
        #expect(m.week.count == 3 && m.week.allSatisfy { $0.cells.count == 7 })
        #expect(m.week.flatMap(\.cells).allSatisfy { $0.load == .loading && $0.score == nil && $0.start != nil && !$0.isLowConfidence })
    }

    // MARK: The place's clock

    @Test func timesAreInThePlacesZoneAndTheDayIsRelativeToTheFixedClockThere() async throws {
        // 2026-12-08T01:20Z is Mon 7 Dec 17:20 in Los Angeles and Tue 8 Dec 14:20 in Auckland.
        let fixed = ISO8601DateFormatter().date(from: "2026-12-08T01:20:00Z")!
        let la = Place(name: "Tunnel View", coordinate: Coordinate(latitude: 37.7157, longitude: -119.6773), timeZoneIdentifier: "America/Los_Angeles", category: .landscape, bestLight: [.sunset], origin: .user)
        let nz = Place(name: "Auckland", coordinate: Coordinate(latitude: -36.8485, longitude: 174.7633), timeZoneIdentifier: "Pacific/Auckland", category: .landscape, bestLight: [.sunrise], origin: .user)
        for (place, todayISO, zone) in [(la, "2026-12-07", "America/Los_Angeles"), (nz, "2026-12-08", "Pacific/Auckland")] {
            let m = ConditionsModel(place: place, feed: FakeConditionsFeed(), now: { fixed })
            let cell = try #require(m.week.flatMap(\.cells).first { $0.isNext })
            let today = try #require(LocalDay(iso: todayISO))
            #expect(m.outlookDays.first == today, "today is the place's today: \(place.name)")
            let start = try #require(cell.start)
            #expect(start.zoneIdentifier == zone)
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: zone)!
            let parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: cell.span!.start)
            #expect(start.hour == parts.hour && start.minute == parts.minute, "the local clock reading, cut to the minute: \(place.name)")
            #expect(start.day == LocalDay(year: parts.year!, month: parts.month!, day: parts.day!))
            #expect(start.dayOffset == today.days(until: start.day) && cell.dayOffset == today.days(until: cell.day))
        }
    }

    @Test func aMomentIsCutToTheMinuteInThePlacesZoneWithItsDayOffset() {
        let zone = TimeZone(identifier: "America/Denver")!
        // Tue 8 Dec 2026 07:24:09 MST, seen from Mon 7 Dec 18:20 MST.
        let instant = ISO8601DateFormatter().date(from: "2026-12-08T14:24:09Z")!
        let now = ISO8601DateFormatter().date(from: "2026-12-08T01:20:00Z")!
        let m = PlaceMoment(instant, now: now, zone: zone)
        #expect(m.hour == 7 && m.minute == 24 && m.dayOffset == 1 && m.day == LocalDay(year: 2026, month: 12, day: 8) && m.zoneIdentifier == "America/Denver")
        #expect(PlaceMoment(now, now: now, zone: zone).dayOffset == 0)
        #expect(PlaceMoment(now.addingTimeInterval(-86_400), now: now, zone: zone).dayOffset == -1)
        // The same instant in UTC would be the 8th already; at the place it is still the 7th.
        #expect(PlaceMoment(now, now: now, zone: zone).day == LocalDay(year: 2026, month: 12, day: 7))
    }

    // MARK: Polar edge

    @Test func whereTheSunMakesNoWindowTheCellSaysSoInsteadOfAScore() async throws {
        // Tromsø in December: the sun does not rise, so there is no golden morning or evening at all.
        let tromso = Place(name: "Tromsø", coordinate: Coordinate(latitude: 69.6492, longitude: 18.9553), timeZoneIdentifier: "Europe/Oslo", category: .landscape, bestLight: [.sunrise], origin: .user)
        let december = ISO8601DateFormatter().date(from: "2026-12-14T10:00:00Z")!
        let (m, _) = await loaded(place: tromso, now: { december }, report: { d in
            var r = ConditionsFixtures.report(day: d, place: tromso)
            r.daylight.windows = r.daylight.windows.filter { $0.kind != .goldenMorning && $0.kind != .goldenEvening }
            return r
        })
        defer { m.stop() }
        let golden = m.week.filter { $0.kind != .night }.flatMap(\.cells)
        #expect(golden.allSatisfy { $0.load == .noWindow && $0.score == nil && $0.start == nil && !$0.isNext })
        #expect(m.week.count == 3 && m.week.allSatisfy { $0.cells.count == 7 })
    }

    @Test func aModelWithFewerOutlookDaysShowsFewerCellsNotInventedOnes() async throws {
        let (m, _) = await loaded(days: 0..<3, outlookDays: 3)
        defer { m.stop() }
        #expect(m.week.allSatisfy { $0.cells.count == 3 })
    }
}
