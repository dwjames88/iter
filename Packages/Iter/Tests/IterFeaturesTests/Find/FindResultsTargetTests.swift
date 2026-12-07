import Foundation
import Testing
import IterModel
import IterSky
import IterConditions
@testable import IterFeatures

/// Decision 1: one window and day for every Results row, so scores compare. The default is the next sunrise or sunset window that has
/// not ended at the model's clock, judged in the search area's zone, by the rule of the week grid's first column.
@MainActor
@Suite("FindScoreTarget: the shared window and day") struct FindResultsTargetTests {
    nonisolated static func at(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
    nonisolated static let mon1820 = at("2026-12-07T18:20:00-07:00")
    nonisolated static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)
    static let denver = TimeZone(identifier: "America/Denver")!
    static let dec = { (d: Int) in LocalDay(year: 2026, month: 12, day: d) }

    private func resolve(_ target: FindScoreTarget, _ now: Date, at center: Coordinate = moab, zone: TimeZone = denver) -> ResolvedScoreTarget {
        target.resolve(center: center, zone: zone, now: now)
    }

    private func resolve(_ now: Date, at center: Coordinate = moab, zone: TimeZone = denver) -> ResolvedScoreTarget {
        resolve(.nextLight, now, at: center, zone: zone)
    }

    // MARK: The default

    @Test func atTheFixedClockItIsSunriseTomorrowInTheAreasZone() {
        let r = resolve(Self.mon1820)
        #expect(r == ResolvedScoreTarget(window: .goldenMorning, day: Self.dec(8), dayOffset: 1, zoneIdentifier: "America/Denver", followsClock: true, zoneIsEstimate: false))
    }

    @Test func itFollowsTheClockThroughTheDay() {
        // Moab, 7 Dec: golden morning about 7:24 to 8:05, golden evening about 4:14 to 5:00.
        let cases: [(String, LightWindowKind, Int, String)] = [
            ("2026-12-07T02:00:00-07:00", .goldenMorning, 7, "before sunrise: this morning's"),
            ("2026-12-07T07:50:00-07:00", .goldenMorning, 7, "inside the morning window: it has not ended"),
            ("2026-12-07T09:00:00-07:00", .goldenEvening, 7, "the morning is over: this evening's"),
            ("2026-12-07T16:30:00-07:00", .goldenEvening, 7, "inside the evening window"),
            ("2026-12-07T17:40:00-07:00", .goldenMorning, 8, "the evening is over: tomorrow's sunrise"),
            ("2026-12-07T23:30:00-07:00", .goldenMorning, 8, "late night: tomorrow's sunrise"),
            ("2026-12-08T00:10:00-07:00", .goldenMorning, 8, "after midnight it is today's sunrise"),
        ]
        for (iso, kind, day, why) in cases {
            let r = resolve(Self.at(iso))
            #expect(r.window == kind && r.day == Self.dec(day), "\(iso): \(why)")
            #expect(r.dayOffset == day - LocalDay(Self.at(iso), in: Self.denver).day)
        }
    }

    @Test func aWindowEndsAtItsEndToTheSecond() throws {
        let end = try #require(FindScore.engine.sessionWindow(for: FindScore.probe(at: Self.moab, zone: Self.denver), kind: .goldenEvening, on: Self.dec(7))).end
        #expect(resolve(end.addingTimeInterval(-1)).window == .goldenEvening)
        #expect(resolve(end).window == .goldenMorning && resolve(end).day == Self.dec(8))
    }

    @Test func theDayIsJudgedInTheAreasZoneNotTheDevicesOrUTC() {
        // 18:20 Monday in Moab is 10:20 Tuesday in Tokyo: there, Tuesday evening is still to come.
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let shibuya = Coordinate(latitude: 35.6595, longitude: 139.7005)
        let r = resolve(Self.mon1820, at: shibuya, zone: tokyo)
        #expect(r.window == .goldenEvening && r.day == Self.dec(8) && r.dayOffset == 0 && r.zoneIdentifier == "Asia/Tokyo")
        #expect(resolve(Self.mon1820).day == Self.dec(8) && resolve(Self.mon1820).dayOffset == 1)
        // The same instant, UTC: 01:20 on the 8th there. Not the answer for Moab.
        #expect(resolve(Self.mon1820, at: Self.moab, zone: TimeZone(identifier: "UTC")!).dayOffset == 0)
    }

    // MARK: The week grid's first column

    /// The week grid (`ConditionsDerivation.week`) is the rule; the target must be its first column's day. Calling it for a real place of
    /// each intent, at many places and clocks, and also restating the rule outright, so the two cannot drift apart unnoticed.
    /// Heavy on the CPU, so it runs off the main actor: a test that holds the main actor for seconds starves every other test's bounded wait.
    @Test nonisolated func theDayIsTheWeekGridsFirstColumnEverywhereAndAtEveryHour() throws {
        let places: [(Coordinate, String)] = [(Self.moab, "America/Denver"), (Coordinate(latitude: 37.7, longitude: -119.6), "America/Los_Angeles"),
                                              (Coordinate(latitude: 35.6595, longitude: 139.7005), "Asia/Tokyo"), (Coordinate(latitude: -33.86, longitude: 151.2), "Australia/Sydney"),
                                              (Coordinate(latitude: 64.1, longitude: -21.9), "Atlantic/Reykjavik"), (Coordinate(latitude: 69.65, longitude: 18.95), "Europe/Oslo")]
        var checked = 0
        for (center, zoneID) in places {
            let zone = TimeZone(identifier: zoneID)!
            for dayOffset in [0, 40, 150, 172] {
                for hour in stride(from: 1, to: 24, by: 4) {
                    var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
                    let base = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: hour, minute: 20))!
                    let now = base.addingTimeInterval(TimeInterval(dayOffset) * 86_400)
                    let next = FindScore.nextLight(at: center, zone: zone, now: now)
                    // The week grid for a real sunset place there (an intent that starts the grid at sunrise or sunset).
                    let place = Place(name: "P", coordinate: center, timeZoneIdentifier: zoneID, category: .landscape, bestLight: [.sunrise], origin: .user)
                    let today = LocalDay(now, in: zone)
                    let outlook = (0...ConditionsDerivation.weekStartReach).map { today.adding(days: $0) }
                    let grid = ConditionsDerivation.week(place: place, now: now, selectedDay: today, focus: nil, outlookDays: outlook, windows: [:],
                                                         geometry: { day in FindScore.engine.windows(for: place, on: day).map { (kind: $0.kind, span: $0.span) } })
                    #expect(grid.first?.cells.first?.day == next.day, "\(zoneID) +\(dayOffset)d \(hour):20")
                    // Restated: the first day, from today, with a sunrise or sunset window that has not ended.
                    let restated = outlook.first { day in
                        FindScore.engine.windows(for: place, on: day).contains { ($0.kind == .goldenMorning || $0.kind == .goldenEvening) && $0.span.end > now }
                    } ?? outlook.first!
                    #expect(restated == next.day, "\(zoneID) +\(dayOffset)d \(hour):20, restated")
                    // The window is the first-starting unended one of that day.
                    let unended = FindScore.engine.windows(for: place, on: next.day).filter { ($0.kind == .goldenMorning || $0.kind == .goldenEvening) && $0.span.end > now }
                    if let first = unended.min(by: { $0.span.start < $1.span.start }) { #expect(first.kind == next.kind) }
                    checked += 1
                }
            }
        }
        #expect(checked == places.count * 4 * 6)
    }

    // MARK: The other choices stay selectable

    @Test func placesOwnWindowLeavesTheWindowAndTheNextDayToEachRow() {
        let r = resolve(FindScoreTarget(window: .placesOwn, day: .next), Self.mon1820)
        #expect(r.window == nil && r.day == nil && r.dayOffset == nil && r.zoneIdentifier == nil && !r.followsClock)
        #expect(resolve(.next, Self.mon1820) == r)
    }

    @Test func sunsetAndNightAreOneWindowForEveryRowOnTheirNextDay() {
        let sunset = resolve(FindScoreTarget(window: .kind(.goldenEvening), day: .next), Self.mon1820)
        #expect(sunset.window == .goldenEvening && sunset.day == Self.dec(8) && sunset.dayOffset == 1 && !sunset.followsClock)
        let night = resolve(FindScoreTarget(window: .kind(.night), day: .next), Self.mon1820)
        #expect(night.window == .night && night.day == Self.dec(7) && night.dayOffset == 0, "tonight's night has not ended")
        let sunriseAt9 = resolve(FindScoreTarget(window: .kind(.goldenMorning), day: .next), Self.at("2026-12-07T09:00:00-07:00"))
        #expect(sunriseAt9.day == Self.dec(8), "this morning's sunrise is over")
    }

    @Test func anExplicitDayIsThatDayWhateverTheWindow() {
        let tomorrow = resolve(FindScoreTarget(window: .nextLight, day: .tomorrow), Self.mon1820)
        #expect(tomorrow.day == Self.dec(8) && tomorrow.window == .goldenMorning && tomorrow.dayOffset == 1)
        let today = resolve(FindScoreTarget(window: .nextLight, day: .today), Self.mon1820)
        #expect(today.day == Self.dec(7) && today.dayOffset == 0 && today.window == .goldenEvening, "both windows of today are over: the last of the day")
        let early = resolve(FindScoreTarget(window: .nextLight, day: .today), Self.at("2026-12-07T06:00:00-07:00"))
        #expect(early.window == .goldenMorning)
        let picked = resolve(FindScoreTarget(window: .kind(.goldenEvening), day: .date(Self.dec(12))), Self.mon1820)
        #expect(picked.window == .goldenEvening && picked.day == Self.dec(12) && picked.dayOffset == 5)
        let own = resolve(FindScoreTarget(window: .placesOwn, day: .date(Self.dec(9))), Self.mon1820)
        #expect(own.window == nil && own.day == Self.dec(9) && own.dayOffset == 2)
        let past = resolve(FindScoreTarget(window: .nextLight, day: .date(Self.dec(5))), Self.mon1820)
        #expect(past.dayOffset == -2, "a past day is just a negative offset")
    }

    // MARK: In the model

    private func rig(_ fake: FakeFindScores, clock: Date = mon1820) throws -> Rig {
        try Rig(scores: fake, now: { clock })
    }

    @Test func everyRowIsAskedForTheSameWindowAndDayAndTheModelSaysWhich() async throws {
        let fake = FakeFindScores()
        let r = try rig(fake)
        await r.search()
        #expect(r.model.scoreTarget == .nextLight)
        let resolved = try #require(r.model.resolvedScoreTarget)
        #expect(resolved.window == .goldenMorning && resolved.day == Self.dec(8) && resolved.dayOffset == 1 && resolved.followsClock)
        let slots = r.model.rows.compactMap { r.model.scoreTargets[$0.id] }
        #expect(slots.count == 6 && slots.allSatisfy { $0.kind == .goldenMorning && $0.day == Self.dec(8) })
        #expect(r.model.rows.allSatisfy { $0.score?.kind == .goldenMorning && $0.score?.day == Self.dec(8) })
    }

    @Test func chooseSunsetThenADateAndEveryChipAsksAgain() async throws {
        let fake = FakeFindScores()
        let r = try rig(fake)
        await r.search()
        let before = fake.requests.count
        r.model.scoreTarget = FindScoreTarget(window: .kind(.goldenEvening), day: .next)
        // Same day, so the held reports already hold the evening; nothing needs asking (the fake holds none: it asks again).
        let evening = r.model.rows.compactMap { $0.score }
        #expect(evening.count == 6 && evening.allSatisfy { $0.kind == .goldenEvening && $0.day == Self.dec(8) })
        r.model.scoreTarget = FindScoreTarget(window: .nextLight, day: .date(Self.dec(11)))
        let resolved = try #require(r.model.resolvedScoreTarget)
        #expect(resolved.day == Self.dec(11) && resolved.dayOffset == 4 && resolved.window == .goldenMorning)
        #expect(fake.requests.dropFirst(before).contains { $0.day == Self.dec(11) })
        #expect(r.model.rows.allSatisfy { $0.score?.day == Self.dec(11) && $0.score?.value == nil })
    }

    @Test func placesOwnWindowStillGivesEachRowItsOwnDay() async throws {
        let fake = FakeFindScores()
        let r = try rig(fake)
        r.model.scoreTarget = FindScoreTarget(window: .placesOwn, day: .next)
        await r.search()
        let slots = r.model.rows.compactMap { r.model.scoreTargets[$0.id] }
        #expect(slots.count == 6 && slots.allSatisfy { $0.kind == nil }, "no window is forced")
        #expect(r.model.resolvedScoreTarget?.window == nil && r.model.resolvedScoreTarget?.day == nil)
        // Found places default to sunset: their own next day at 6:20 PM is tomorrow's.
        #expect(slots.allSatisfy { $0.day == Self.dec(8) })
    }

    @Test func theResolvedTargetFollowsTheModelsClockOnEveryRead() async throws {
        let clock = TestClock(Self.at("2026-12-07T06:00:00-07:00"))
        let r = try Rig(scores: FakeFindScores(), now: clock.reader)
        await r.search()
        #expect(r.model.resolvedScoreTarget?.window == .goldenMorning && r.model.resolvedScoreTarget?.dayOffset == 0)
        clock.set(Self.at("2026-12-07T12:00:00-07:00"))
        #expect(r.model.resolvedScoreTarget?.window == .goldenEvening && r.model.resolvedScoreTarget?.dayOffset == 0)
        clock.set(Self.mon1820)
        #expect(r.model.resolvedScoreTarget?.window == .goldenMorning && r.model.resolvedScoreTarget?.dayOffset == 1)
    }

    @Test func aSavedRowOfSuggestionsKeepsItsOwnWindowWhateverTheResultsChipsSay() async throws {
        let fake = FakeFindScores()
        let r = try rig(fake)
        SampleLibrary.seed(into: r.library, now: Self.mon1820)
        r.model.scoreTarget = FindScoreTarget(window: .kind(.night), day: .tomorrow)
        r.model.text = "delicate"
        let match = try #require(r.model.localMatches.first)
        #expect(match.score?.kind == .goldenEvening, "Delicate Arch is a sunset place: wireframe 04 shows its own window")
        #expect(match.score?.day == Self.dec(8))
    }
}
