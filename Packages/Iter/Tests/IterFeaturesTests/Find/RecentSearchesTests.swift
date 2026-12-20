import Foundation
import Testing
import IterModel
import IterStore
import IterDiscovery
@testable import IterFeatures

/// DESIGN.md E5 and MAPS-PARITY 3 item 21: ten recent searches and opened places in `UserDefaults`, most recent first; swipe to delete
/// and Clear survive a relaunch; sample mode with the fixed clock starts with the wireframes' two.
@MainActor
@Suite("RecentSearches (E5)") struct RecentSearchesTests {
    nonisolated static let clock = Date(timeIntervalSince1970: 1_796_692_800)   // 2026-12-07T18:20:00-07:00

    private func suite() -> UserDefaults {
        let name = "iter.test.recents.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private func recents(_ d: UserDefaults, seed: [(text: String, resultCount: Int?)] = []) -> RecentSearches {
        RecentSearches(defaults: d, seed: seed, now: { Self.clock })
    }

    @Test func keepsTenNewestFirst() {
        let r = recents(suite())
        for i in 1...12 { r.record(query: "search \(i)", resultCount: i) }
        #expect(RecentSearches.capacity == 10)
        #expect(r.entries.count == 10)
        #expect(r.entries.first?.text == "search 12" && r.entries.last?.text == "search 3", "1 and 2 fell off the end")
    }

    @Test func recordingTheSameTextAgainMovesItToTheTopWithoutRepeating() {
        let r = recents(suite())
        r.record(query: "Dead Horse Point", resultCount: 1)
        r.record(query: "arches", resultCount: 4)
        r.record(place: "dead horse point")
        #expect(r.entries.map(\.text) == ["dead horse point", "arches"], "case does not make a second entry; the newest record wins")
        #expect(r.entries.first?.kind == .place && r.entries.first?.resultCount == nil)
    }

    @Test func blankTextRecordsNothing() {
        let r = recents(suite())
        r.record(query: "   ", resultCount: 3)
        r.record(place: "")
        #expect(r.entries.isEmpty)
    }

    @Test func theListSurvivesARelaunchInTheSameOrder() {
        let d = suite()
        let first = recents(d)
        first.record(query: "viewpoints near Canyonlands", resultCount: 2)
        first.record(place: "Dead Horse Point")
        let relaunched = recents(d)
        #expect(relaunched.entries == first.entries)
        #expect(relaunched.entries.map(\.text) == ["Dead Horse Point", "viewpoints near Canyonlands"])
    }

    @Test func aRecentSwipedAwayDoesNotComeBackAfterARelaunch() throws {
        let d = suite()
        let first = recents(d)
        first.record(query: "a", resultCount: 1)
        first.record(query: "b", resultCount: 2)
        first.remove(try #require(first.entries.first))
        #expect(first.entries.map(\.text) == ["a"])
        #expect(recents(d).entries.map(\.text) == ["a"], "acceptance 5 of DESIGN.md 2.1")
        recents(d).remove(id: "no such entry")
        #expect(recents(d).entries.map(\.text) == ["a"], "removing what is not there changes nothing")
    }

    @Test func clearEmptiesTheListForGood() {
        let d = suite()
        let first = recents(d)
        first.record(query: "a", resultCount: 1)
        first.clear()
        #expect(first.entries.isEmpty && recents(d).entries.isEmpty)
    }

    @Test func theSampleSeedIsSampleRecentsInOrderDatedFromTheClock() {
        let r = recents(suite(), seed: RecentSearches.sampleSeed)
        #expect(r.entries.map(\.text) == SampleRecents.queries)
        #expect(r.entries.map(\.text) == ["viewpoints near Canyonlands", "Dead Horse Point"])
        #expect(r.entries.map(\.resultCount) == [2, nil], "only the count the sample sheet fixes is claimed")
        #expect(r.entries[0].date == Self.clock && r.entries[1].date == Self.clock.addingTimeInterval(-60))
        #expect(r.entries.allSatisfy { $0.daysAgo(now: Self.clock, timeZone: TimeZone(identifier: "America/Denver")!) == 0 }, "\"today\"")
    }

    @Test func aSeedGoesInOnceSoADeletedSeedStaysDeleted() throws {
        let d = suite()
        let first = recents(d, seed: RecentSearches.sampleSeed)
        first.remove(try #require(first.entries.first))
        let relaunched = recents(d, seed: RecentSearches.sampleSeed)
        #expect(relaunched.entries.map(\.text) == ["Dead Horse Point"])
        relaunched.clear()
        #expect(recents(d, seed: RecentSearches.sampleSeed).entries.isEmpty, "cleared stays cleared, seed or no seed")
    }

    @Test func daysAgoCountsCalendarDaysInTheGivenZoneByTheGivenClock() {
        let denver = TimeZone(identifier: "America/Denver")!
        let r = recents(suite())
        r.record(query: "x", resultCount: nil)   // 18:20 on 7 Dec in Denver
        let entry = r.entries[0]
        #expect(entry.daysAgo(now: Self.clock.addingTimeInterval(5 * 3600), timeZone: denver) == 0, "23:20 the same evening")
        #expect(entry.daysAgo(now: Self.clock.addingTimeInterval(6 * 3600), timeZone: denver) == 1, "00:20 the next day")
        #expect(entry.daysAgo(now: Self.clock.addingTimeInterval(6 * 3600), timeZone: TimeZone(identifier: "Asia/Tokyo")!) == 0, "the zone decides the day")
    }

    // MARK: The container

    private func launch(_ extra: [String]) throws -> AppContainer {
        try AppContainer.live(options: LaunchOptions(arguments: WireframeSampleTests.args.filter { $0 != "-IterNow" && !$0.hasPrefix("2026-12-07") } + extra),
                              bundleID: "com.dwjames.iter.render", environment: [:])
    }

    @Test func sampleModeWithTheFixedClockStartsWithTheTwoRecents() throws {
        let c = try launch(["-IterNow", "2026-12-07T18:20:00-07:00"])
        let r = c.makeRecentSearches()
        #expect(r.entries.map(\.text) == SampleRecents.queries)
        #expect(c.makeFindModel().recents?.entries.map(\.text) == SampleRecents.queries)
    }

    @Test func withoutTheFixedClockSampleModeStartsEmptyAndNeverSharesAListBetweenContainers() throws {
        let c = try launch([])
        #expect(c.makeRecentSearches().entries.isEmpty)
        let a = c.makeRecentSearches(), b = c.makeRecentSearches()
        a.record(query: "only in a", resultCount: 1)
        #expect(b.entries.isEmpty, "a throwaway suite each: nothing reaches the owner's defaults")
    }

    // MARK: Find writes them

    private func rig(_ recents: RecentSearches) throws -> Rig { try Rig(recents: recents) }

    @Test func aFinishedSearchIsRecordedWithTheNumberOfPlacesItFound() async throws {
        let list = recents(suite())
        let r = try rig(list)
        await r.search()
        #expect(list.entries.first?.text == FindFixtures.query && list.entries.first?.kind == .query)
        #expect(list.entries.first?.resultCount == r.model.rows.count && r.model.rows.count == 6)
    }

    @Test func aTypedLookupIsRecordedWithItsMatchCount() async throws {
        let list = recents(suite())
        let r = try rig(list)
        r.model.text = "Mesa Arch"
        r.model.submit()
        #expect(await waitUntil(.seconds(120)) { r.model.phase == .finished })
        #expect(list.entries.first?.text == "Mesa Arch" && list.entries.first?.resultCount == r.model.matches.count)
    }

    @Test func aCancelledOrClearedSearchIsNotRecordedEvenIfItsSourcesAnswerLate() async throws {
        let list = recents(suite())
        let runner = ControlledRunner()
        let r = try Rig(runner: runner, recents: list)
        r.model.text = "waterfalls in Yosemite"
        r.model.askIter()
        r.model.cancel()                       // run 0: cancelled
        r.model.text = "arches in Moab"
        r.model.askIter()
        r.model.clear()                        // run 1: cleared
        r.model.text = FindFixtures.query
        r.model.askIter()                      // run 2: the one that finishes
        #expect(runner.requests.count == 3 && list.entries.isEmpty)
        let result = try await FindFixtures.engine().run(DiscoveryRequest(text: FindFixtures.query)).finishedResult()
        // The two stopped searches answer late; the model ignores them. Then the third finishes, which is the signal that all three were dealt with.
        runner.send(.finished(result), to: 0)
        runner.send(.finished(result), to: 1)
        runner.send(.finished(result), to: 2)
        #expect(await waitUntil(.seconds(120)) { r.model.phase == .finished })
        #expect(list.entries.map(\.text) == [FindFixtures.query], "only the search that finished is in Recents")
        #expect(list.entries.first?.resultCount == r.model.rows.count)
    }

    @Test func searchHereAndTheQuickChoicesAreNotRecordedAsThingsTheUserTyped() async throws {
        let list = recents(suite())
        let r = try rig(list)
        r.model.mapRegion = GeoRegion(center: FindFixtures.canyonlands, latitudeDelta: 0.6, longitudeDelta: 0.6)
        r.model.searchHere()
        #expect(await waitUntil(.seconds(120)) { r.model.phase == .finished })
        #expect(list.entries.isEmpty)
    }
}
