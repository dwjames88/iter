import Foundation
import Testing
import IterModel
import IterStore
@testable import IterFeatures

/// `-IterNow` (E20): the fixed clock reaches the sample services and the seeded sample trip, so a render's numbers are those of
/// docs/redesign/wireframes/SAMPLE-DATA.md: Canyon Country, Tue 8 to Fri 11 December 2026.
@MainActor
@Suite("Fixed launch clock") struct AppContainerClockTests {
    static let render = "com.dwjames.iter.render"
    static let sample = ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "YES",
                         "-IterLocation", "38.5733,-109.5498"]
    static let wireframeClock = Date(timeIntervalSince1970: 1_796_692_800)   // 2026-12-07T18:20:00-07:00

    private func launch(_ extra: [String]) throws -> AppContainer {
        try AppContainer.live(options: LaunchOptions(arguments: Self.sample + extra), bundleID: Self.render, environment: [:])
    }

    private func canyonCountry(in c: AppContainer) throws -> TripRecord {
        try #require(c.library.trips.all().first { $0.name == SampleLibrary.tripName })
    }

    @Test func theSampleTripRunsDec8To11OnTheWireframeClock() throws {
        let c = try launch(["-IterNow", "2026-12-07T18:20:00-07:00"])
        #expect(c.now() == Self.wireframeClock)
        let trip = try canyonCountry(in: c)
        #expect(trip.startDay == LocalDay(year: 2026, month: 12, day: 8))
        #expect(trip.dayCount == 4)
        #expect(trip.startDay.adding(days: trip.dayCount - 1) == LocalDay(year: 2026, month: 12, day: 11))
        #expect(c.library.trips.all().count == 3 && trip.isPinned)
    }

    @Test func aSecondLaunchGivesTheSameTripAndTheSameClock() throws {
        let a = try launch(["-IterNow", "2026-12-07T18:20:00-07:00"])
        let b = try launch(["-IterNow", "2026-12-08T01:20:00Z"])
        #expect(a.now() == b.now())
        let (ta, tb) = (try canyonCountry(in: a), try canyonCountry(in: b))
        #expect(ta.startDay == tb.startDay && ta.dayCount == tb.dayCount)
        #expect(a.library.trips.all().map(\.name).sorted() == b.library.trips.all().map(\.name).sorted())
        #expect(a.now() == a.now(), "the clock does not move between reads")
    }

    @Test func theTripFollowsTheClockNotTheCalendar() throws {
        let c = try launch(["-IterNow", "2027-03-10T12:00:00Z"])
        #expect(try canyonCountry(in: c).startDay == LocalDay(year: 2027, month: 3, day: 11))
    }

    @Test func withoutTheSwitchTheClockIsTheSystemsAndMoves() throws {
        let before = Date()
        let c = try launch([])
        #expect(c.now() >= before)
        #expect(abs(c.now().timeIntervalSinceNow) < 5)
    }

    @Test func aClockPassedByTheCallerWinsOverTheSwitch() throws {
        let given = Date(timeIntervalSince1970: 1_700_000_000)
        let c = try AppContainer.live(options: LaunchOptions(arguments: Self.sample + ["-IterNow", "2026-12-07T18:20:00-07:00"]),
                                      bundleID: Self.render, environment: [:], now: { given })
        #expect(c.now() == given)
    }

    @Test func theSwitchIsIgnoredWithoutAnInMemoryStore() {
        let options = LaunchOptions(arguments: ["-IterSampleDataEnabled", "YES", "-IterNow", "2026-12-07T18:20:00-07:00"])
        #expect(AppContainer.launchClock(options)() != Self.wireframeClock)
        #expect(AppContainer.launchClock(LaunchOptions(arguments: Self.sample + ["-IterNow", "2026-12-07T18:20:00-07:00"]))() == Self.wireframeClock)
    }

    @Test func theLogLineNamesTheClockAndTheTripDates() {
        let line = AppContainer.fixedClockLine(clock: Self.wireframeClock, tripName: "Canyon Country", start: LocalDay(year: 2026, month: 12, day: 8),
                                               dayCount: 4, recents: true)
        #expect(line == "iter-now: clock=2026-12-08T01:20:00Z trip=\"Canyon Country\" days=2026-12-08..2026-12-11 count=4 recents=2")
    }

    @Test func theSampleModeScoresAreTheSameOnEveryLaunchAtTheFixedClock() async throws {
        let place = try #require(CuratedSpots.spot(id: "mesa-arch"))
        var scores: [Int?] = []
        for _ in 0..<2 {
            let c = try launch(["-IterNow", "2026-12-07T18:20:00-07:00"])
            let day = LocalDay(year: 2026, month: 12, day: 8)
            let report = await c.conditionsService.report(for: place, day: day, waitFor: .complete)
            scores.append(report.daylight.windows.first { $0.kind == .goldenMorning }?.score)
        }
        #expect(scores[0] != nil && scores[0] == scores[1])
    }

    @Test func theSampleCompleterIsOnlyForSampleMode() throws {
        #expect(try launch([]).makeSearchCompleter() is SampleCompleter)
        let live = try AppContainer.live(options: LaunchOptions(inMemoryStore: true), bundleID: Self.render, environment: [:])
        #expect(live.makeSearchCompleter() == nil)
        let a = try launch([]), b = try launch([])
        #expect(a.makeSearchCompleter() !== b.makeSearchCompleter())
    }
}
