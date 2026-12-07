import Foundation
import Testing
import IterModel
import IterSources
import IterConditions
import IterSky
import IterDiscovery
@testable import IterFeatures

/// DESIGN.md 2.3, the Sort menu, and the rule that matters: rows never shuffle one by one as scores or routes trickle in. The engine's
/// order stays until everything the sort needs has resolved, failed or the bounded wait has passed; then the order is set in one step.
@MainActor
@Suite("FindModel: Best Light, Nearest, Shortest Drive") struct FindSortTests {
    /// 2026-12-07T18:20:00-07:00: every window of the 7th is over, so the shared window is Sunrise, Tuesday 8 Dec.
    nonisolated static let clock = Date(timeIntervalSince1970: 1_796_692_800)
    static let tomorrow = LocalDay(year: 2026, month: 12, day: 8)

    /// The bounded wait of the sort passes only when the test opens `gate` (after waiting for the timer to be running): no test sleeps.
    private func rig(_ fake: FakeFindScores, routing: any RoutingProvider = FindFixtures.Routing(), gate: Gate = Gate(),
                     runner: (any DiscoveryRunning)? = nil, location: Coordinate? = FindFixtures.moab) throws -> Rig {
        let r = try Rig(runner: runner, location: location, routing: routing, scores: fake, now: { Self.clock })
        r.model.sortSettleDelay = { _ in await gate.wait() }
        return r
    }

    /// Lets the bounded wait pass: waits (bounded) for the timer to be running, then opens the gate.
    private func letTheWaitPass(_ gate: Gate) async -> Bool {
        guard await waitUntil(.seconds(120), { gate.waiting >= 1 }) else { return false }
        gate.open()
        return true
    }

    /// A complete report for `place` on `day` scoring every window `value`; nil value: a report in which nothing could be scored.
    private func report(_ place: Place, day: LocalDay, _ value: Int?) -> SkyReport {
        let base = ConditionsFixtures.report(day: day, place: place)
        return ConditionsFixtures.report(base, scores: value.map { [.goldenMorning: $0, .goldenEvening: $0, .night: $0, .blueMorning: $0, .blueEvening: $0] } ?? [:])
    }

    /// Answers the row's slot, as the store would.
    private func answer(_ r: Rig, _ fake: FakeFindScores, row id: String, _ value: Int?) throws {
        let target = try #require(r.model.scoreTargets[id])
        fake.set(.ready(report(target.place, day: target.day, value)), place: target.place.id, day: target.day)
    }

    // MARK: One step, never one by one

    @Test func scoresArrivingOutOfOrderMoveNothingUntilTheLastOneThenTheRowsSortInOneStep() async throws {
        let fake = FakeFindScores()
        let r = try rig(fake)
        await r.search()
        let engineOrder = r.model.rows.map(\.id)
        #expect(engineOrder.count == 6 && r.model.sortPhase == .ordering)
        #expect(r.model.rows.allSatisfy { $0.score?.state == .loading }, "every row has a loading chip")
        let scores = [40, 90, 10, 75, 60, 25]   // by the engine's order
        var seen: [[String]] = [engineOrder]
        for index in [4, 0, 5, 2, 1] {
            try answer(r, fake, row: engineOrder[index], scores[index])
            #expect(await waitUntil(.seconds(120)) { r.model.rows.first { $0.id == engineOrder[index] }?.score?.value == scores[index] })
            seen.append(r.model.rows.map(\.id))
            #expect(r.model.rows.map(\.id) == engineOrder && r.model.sortPhase == .ordering, "row \(index) answered: nothing moved")
        }
        try answer(r, fake, row: engineOrder[3], scores[3])
        #expect(await waitUntil(.seconds(120)) { r.model.sortPhase == .sorted })
        seen.append(r.model.rows.map(\.id))
        let expected = engineOrder.indices.sorted { scores[$0] > scores[$1] }.map { engineOrder[$0] }
        #expect(r.model.rows.map(\.id) == expected, "highest score first")
        #expect(Set(seen).count == 2, "the order on screen took two values in all: the engine's, then the sorted one")
        #expect(!r.model.isOrderStale)
    }

    @Test func tiesGoToTheShorterDriveThenTheNameAndARowWithNoScoreIsLast() async throws {
        let fake = FakeFindScores()
        let r = try rig(fake)
        await r.search()
        let rows = r.model.rows
        // Four rows share a score, one has none, one is higher.
        let byDistance = rows.sorted { ($0.distanceKm ?? .infinity) < ($1.distanceKm ?? .infinity) }.map(\.id)
        try answer(r, fake, row: byDistance[5], 90)
        for id in byDistance[1...4] { try answer(r, fake, row: id, 50) }
        try answer(r, fake, row: byDistance[0], nil)
        #expect(await waitUntil(.seconds(120)) { r.model.sortPhase == .sorted })
        let order = r.model.rows.map(\.id)
        #expect(order.first == byDistance[5], "the 90 first")
        #expect(order[1...4].elementsEqual(byDistance[1...4]), "the four 50s, nearest first (no route has come in: the straight line decides)")
        #expect(order.last == byDistance[0], "no score: last, never a zero")
        #expect(r.model.rows.last?.score?.value == nil && r.model.rows.last?.score?.state == .noForecast)
    }

    @Test func whenEveryRowHasARouteATieIsBrokenByTheRoutersTimeNotTheStraightLine() async throws {
        let fake = FakeFindScores()
        // The router says the nearest by straight line is the slowest drive.
        let moab = FindFixtures.moab
        let routing = StrictRouting(answer: { from, to in
            let straight = from.distance(to: to)
            return Route(path: [from, to], seconds: 100_000 - straight, meters: straight * 1.2)
        })
        let r = try rig(fake, routing: routing)
        await r.search()
        #expect(await waitUntil(.seconds(120)) { r.model.rows.allSatisfy { $0.drive?.seconds != nil } })
        for row in r.model.rows { try answer(r, fake, row: row.id, 70) }
        #expect(await waitUntil(.seconds(120)) { r.model.sortPhase == .sorted })
        let straight = r.model.rows.map { moab.distance(to: $0.coordinate) }
        #expect(straight == straight.sorted(by: >), "equal scores, shortest routed drive first: the farthest by straight line is first here")
    }

    // MARK: The bounded wait

    @Test func aRowThatNeverAnswersDoesNotHoldTheOrderBeyondTheWait() async throws {
        let fake = FakeFindScores(), gate = Gate()
        let r = try rig(fake, gate: gate)
        await r.search()
        let engineOrder = r.model.rows.map(\.id)
        try answer(r, fake, row: engineOrder[3], 80)
        try answer(r, fake, row: engineOrder[1], 30)
        #expect(await waitUntil(.seconds(120)) { r.model.rows.first { $0.id == engineOrder[3] }?.score?.value == 80 && r.model.rows.first { $0.id == engineOrder[1] }?.score?.value == 30 })
        #expect(r.model.sortPhase == .ordering && r.model.rows.map(\.id) == engineOrder, "four rows have not answered and the wait has not passed")
        #expect(await letTheWaitPass(gate), "the bounded wait is running")
        #expect(await waitUntil(.seconds(120)) { r.model.sortPhase == .sorted }, "the wait passed")
        let order = r.model.rows.map(\.id)
        #expect(Array(order.prefix(2)) == [engineOrder[3], engineOrder[1]], "scored rows first, highest first")
        #expect(r.model.rows.suffix(4).allSatisfy { $0.score?.value == nil && $0.score?.state == .loading }, "the rest keep their loading chips, in the order of the straight line")
    }

    @Test func aScoreThatComesAfterTheOrderIsSetMovesNothingAndSortNowMovesItOnce() async throws {
        let fake = FakeFindScores(), gate = Gate()
        let r = try rig(fake, gate: gate)
        await r.search()
        let engineOrder = r.model.rows.map(\.id)
        try answer(r, fake, row: engineOrder[0], 50)
        #expect(await waitUntil(.seconds(120)) { r.model.rows.first { $0.id == engineOrder[0] }?.score?.value == 50 })
        #expect(await letTheWaitPass(gate))
        #expect(await waitUntil(.seconds(120)) { r.model.sortPhase == .sorted })
        let settled = r.model.rows.map(\.id)
        #expect(settled.first == engineOrder[0], "the one scored row is first")
        // The last row to be asked for now answers, higher than everything.
        let late = try #require(settled.last)
        try answer(r, fake, row: late, 99)
        #expect(await waitUntil(.seconds(120)) { r.model.rows.first { $0.id == late }?.score?.value == 99 })
        #expect(r.model.rows.map(\.id) == settled, "a late score moves no row")
        #expect(r.model.isOrderStale, "the Sort Now link would show")
        r.model.sortNow()
        #expect(r.model.rows.first?.id == late && !r.model.isOrderStale)
    }

    // MARK: Rows that arrive after the order was set

    @Test func rowsThatArriveLaterAreInsertedBySortWithoutMovingTheRowsAbove() async throws {
        let runner = ControlledRunner()
        let fake = FakeFindScores(), gate = Gate()
        let values = ["Aztec Butte Overlook": 50, "Grand View Point Overlook": 80, "Buck Canyon Overlook": 20, "Mesa Arch": 99, "Whale Rock": 10, "Green River Overlook": 65]
        fake.script = { place, day in
            let value = values[place.name]
            return .ready(ConditionsFixtures.report(ConditionsFixtures.report(day: day, place: place), scores: value.map { [.goldenMorning: $0, .goldenEvening: $0] } ?? [:]))
        }
        let r = try rig(fake, gate: gate, runner: runner)
        r.model.text = FindFixtures.query
        r.model.askIter()
        let result = try await FindFixtures.engine().run(DiscoveryRequest(text: FindFixtures.query)).finishedResult()
        #expect(result.places.count == 6)
        let first = Array(result.places.prefix(3)), all = result.places
        runner.send(.partial(first), to: 0)
        #expect(await waitUntil(.seconds(120)) { r.model.rows.count == 3 && r.model.rows.allSatisfy { $0.score?.value != nil } })
        // Every score is in, but the search is still running: only the bounded wait orders the rows, and it has not passed.
        let arrival = r.model.rows.map(\.id)
        #expect(r.model.sortPhase == .ordering && Set(r.model.rows.map(\.name)) == Set(first.map(\.name)))
        #expect(await letTheWaitPass(gate), "the bounded wait is running")
        #expect(await waitUntil(.seconds(120)) { r.model.sortPhase == .sorted }, "the bounded wait passed with the search still running")
        let above = r.model.rows.map(\.id)
        #expect(above.count == 3 && Set(above) == Set(arrival))
        #expect(above.map { id in r.model.rows.first { $0.id == id }?.score?.value } == first.compactMap { values[$0.name] }.sorted(by: >), "Best Light among the three that were there")
        runner.send(.partial(all), to: 0)
        #expect(await waitUntil(.seconds(120)) { r.model.rows.count == 6 && r.model.rows.allSatisfy { $0.score?.value != nil } })
        let after = r.model.rows.map(\.id)
        #expect(Array(after.prefix(3)) == above, "the three rows already there did not move: the new ones went below them (no score yet when they arrived)")
        #expect(r.model.sortPhase == .sorted && r.model.isOrderStale, "the new rows score higher than some of the three: the Sort Now link says so")
        // A late score for a settled row: when the search ends nothing is ordered again, so it moves nothing either.
        let buck = try #require(r.model.rows.first { $0.name == "Buck Canyon Overlook" })
        let target = try #require(r.model.scoreTargets[buck.id])
        fake.set(.ready(report(target.place, day: target.day, 95)), place: target.place.id, day: target.day)
        #expect(await waitUntil(.seconds(120)) { r.model.rows.first { $0.id == buck.id }?.score?.value == 95 })
        runner.send(.finished(result), to: 0)
        #expect(await waitUntil(.seconds(120)) { r.model.phase == .finished })
        #expect(r.model.rows.map(\.id) == after, "finishing the search orders nothing again: no row moved")
        #expect(r.model.sortPhase == .sorted && r.model.isOrderStale)
        // One tap sets the order by the scores as they are now.
        r.model.sortNow()
        var latest = values
        latest["Buck Canyon Overlook"] = 95
        #expect(r.model.rows.map(\.name) == latest.sorted { $0.value > $1.value }.map(\.key), "by the scores as they are now")
        #expect(!r.model.isOrderStale)
    }

    // MARK: Changing the sort, the window, the day

    @Test func nearestSortsByTheStraightLineAtOnceAndNeedsNoScores() async throws {
        let fake = FakeFindScores()
        let r = try rig(fake)
        await r.search()
        let engineOrder = r.model.rows.map(\.id)
        r.model.sort = .nearest
        #expect(r.model.sortPhase == .sorted, "nothing to wait for")
        let km = r.model.rows.map { $0.distanceKm ?? .infinity }
        #expect(km == km.sorted(), "nearest first")
        #expect(Set(r.model.rows.map(\.id)) == Set(engineOrder))
        #expect(r.model.rows.allSatisfy { $0.distanceBasis == .fromYou })
    }

    @Test func shortestDriveWaitsForEveryRouteThenSortsAndARouteThatFailedIsLast() async throws {
        let fake = FakeFindScores()
        fake.script = { place, day in .ready(ConditionsFixtures.report(ConditionsFixtures.report(day: day, place: place), scores: [.goldenMorning: 50])) }
        let failing = Mutex2()
        let routing = StrictRouting(answer: { from, to in
            // Seconds run against the straight line, so the order is not the nearest's; one destination fails.
            if failing.isFailing(to) { return nil }
            return Route(path: [from, to], seconds: 1_000_000 - from.distance(to: to), meters: from.distance(to: to))
        })
        let r = try rig(fake, routing: routing)
        await r.search()
        let engineOrder = r.model.rows.map(\.id)
        failing.fail(r.model.rows[2].coordinate)
        r.model.sort = .shortestDrive
        // The rows stay until every route has come in or failed.
        #expect(await waitUntil(.seconds(120)) { r.model.sortPhase == .sorted })
        let rows = r.model.rows
        #expect(rows.last?.id == engineOrder[2] || rows.last?.drive?.seconds == nil, "the row whose route failed is last")
        let routed = rows.compactMap { $0.drive?.seconds }
        #expect(routed == routed.sorted() && routed.count == 5, "shortest routed time first; the five that were routed")
        #expect(routing.routeDestinations.count >= 6, "every row was asked for, not only the first few")
    }

    @Test func changingTheWindowKeepsTheRowsWhereTheyAreUntilTheNewScoresHaveAllCome() async throws {
        let fake = FakeFindScores()
        let r = try rig(fake)
        await r.search()
        let ids = r.model.rows.map(\.id)
        for (i, id) in ids.enumerated() { try answer(r, fake, row: id, [10, 20, 30, 40, 50, 60][i]) }
        #expect(await waitUntil(.seconds(120)) { r.model.sortPhase == .sorted })
        let sunriseOrder = r.model.rows.map(\.id)
        #expect(sunriseOrder == ids.reversed())
        let before = fake.requests.count
        // Another day is another slot (a report holds every window of one day, so a window of the same day would need no request).
        r.model.scoreTarget = FindScoreTarget(window: .kind(.goldenEvening), day: .date(LocalDay(year: 2026, month: 12, day: 10)))
        #expect(r.model.sortPhase == .ordering && r.model.rows.map(\.id) == sunriseOrder, "the order stays; the old window's numbers are gone")
        #expect(r.model.rows.allSatisfy { $0.score?.kind == .goldenEvening && $0.score?.value == nil })
        #expect(fake.requests.count - before == 6)
        // The new window's scores arrive in the opposite sense.
        for (i, id) in ids.enumerated() { try answer(r, fake, row: id, [60, 50, 40, 30, 20, 10][i]) }
        #expect(await waitUntil(.seconds(120)) { r.model.sortPhase == .sorted })
        #expect(r.model.rows.map(\.id) == ids, "one step to the new window's order")
    }

    @Test func changingTheSortRunsANewCycleAndAnUnsortedModelKeepsTheEnginesOrder() async throws {
        let fake = FakeFindScores()
        let r = try rig(fake)
        r.model.sort = nil
        await r.search()
        let engineOrder = r.model.rows.map(\.id)
        #expect(r.model.sort == nil && r.model.sortPhase == .ordering && !r.model.isOrderStale)
        #expect(r.model.scoreTarget == .nextLight, "only the order is the engine's; the target is still the default")
        r.model.sort = .bestLight
        #expect(r.model.rows.map(\.id) == engineOrder)
        r.model.sort = nil
        #expect(r.model.rows.map(\.id) == engineOrder && r.model.sortPhase == .ordering)
    }

    @Test func theSortsAreTheThreeOfTheMenuAndBestLightIsTheDefault() throws {
        #expect(FindSort.allCases == [.bestLight, .nearest, .shortestDrive])
        let r = try rig(FakeFindScores())
        #expect(r.model.sort == .bestLight)
    }
}

/// The failing destination of a router double, set from the test after the router closure was made.
final class Mutex2: @unchecked Sendable {
    private let lock = NSLock()
    private var bad: Coordinate?
    func fail(_ c: Coordinate) { lock.lock(); bad = c; lock.unlock() }
    func isFailing(_ c: Coordinate) -> Bool { lock.lock(); defer { lock.unlock() }; return bad.map { $0.latitude == c.latitude && $0.longitude == c.longitude } ?? false }
}
