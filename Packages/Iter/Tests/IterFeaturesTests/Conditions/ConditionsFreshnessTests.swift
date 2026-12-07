import Foundation
import Testing
import Synchronization
import IterModel
import IterSources
import IterSky
import IterAstro
import IterConditions
@testable import IterFeatures

// E16: `ConditionsModel.freshness`, one value per figure the place card shows, each with the source's name, the model run or
// observation time at the place, its age on the model's own clock, and its origin with the engine's military flag.
// Fixed clock: ConditionsFixtures.now = 12:00 UTC = 06:00 MDT. The fixture forecast was fetched at the clock and issued an hour
// earlier (05:00 MDT); its station reported 47 minutes before the clock.

private final class Clock: @unchecked Sendable {
    private let t = Mutex(ConditionsFixtures.now)
    var now: Date { t.withLock { $0 } }
    func advance(_ s: TimeInterval) { t.withLock { $0 = $0.addingTimeInterval(s) } }
}

@MainActor
private func model(_ options: ConditionsFixtures.Options = ConditionsFixtures.Options(), clock: Clock = Clock(),
                   configure: (inout SkyReport) -> Void = { _ in }) async -> ConditionsModel {
    let feed = FakeConditionsFeed()
    let day = ConditionsFixtures.today
    var r = ConditionsFixtures.report(day: day, options: options)
    configure(&r)
    feed.set(.ready(r), day: day)
    let m = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { clock.now })
    m.start()
    _ = await waitUntil { m.status != .loading }
    return m
}

@MainActor
@Suite("ConditionsModel: freshness facts (E16)")
struct ConditionsFreshnessTests {
    @Test func everyFigureOnTheCardHasAFactWithNameRunAgeAndOrigin() async throws {
        let m = await model()
        defer { m.stop() }
        for subject in [FreshnessFact.Subject.forecast, .cloudLayers, .cloudCover, .precipitation, .visibility, .wind, .observation, .alerts, .aurora, .horizon] {
            let f = try #require(m.freshness.first { $0.subject == subject }, "\(subject)")
            #expect(!f.label.isEmpty && !f.sourceName.isEmpty && f.sourceName != f.sourceID.rawValue, "named, not an id: \(subject) \(f.sourceName)")
            #expect(f.origin != nil && !f.isMilitary, "\(subject)")
            #expect(!f.isStale, "\(subject)")
        }
        let cloud = try #require(m.freshness.first { $0.subject == .cloudLayers })
        #expect(cloud.sourceID == .noaaNOMADS && cloud.sourceName == SourceCatalogue.descriptor(.noaaNOMADS)?.name)
        #expect(cloud.model == "HRRR" && cloud.origin == SourceOrigin(tier: .government, producer: "NOAA/NCEP"))
        #expect(cloud.fetchedAt == ConditionsFixtures.now && cloud.age == 0 && cloud.ageBasis == .fetched)
        #expect(cloud.issuedAt == ConditionsFixtures.now.addingTimeInterval(-3600))
        // The run time is the clock reading at the place (05:00 MDT, today), not UTC (11:00).
        let issued = try #require(cloud.issued)
        #expect(issued.hour == 5 && issued.minute == 0 && issued.dayOffset == 0 && issued.zoneIdentifier == "America/Denver")
    }

    @Test func agesCountFromTheModelsClockAndNeverTheWallClock() async throws {
        let clock = Clock()
        let m = await model(clock: clock)
        defer { m.stop() }
        #expect(try #require(m.freshness(for: .wind)).age == 0)
        clock.advance(44 * 60)
        #expect(try #require(m.freshness(for: .wind)).age == 44 * 60, "no store change and no wall time passed: the age still moved with the clock")
        #expect(try #require(m.freshness(for: .observation)).age == (47 + 44) * 60, "an observation's age counts from when it was observed")
        // The forecast goes stale after its time to live (3 h), the observation after 90 minutes: the engine's limits.
        let wind = try #require(m.freshness(for: .wind)), station = try #require(m.freshness(for: .observation))
        #expect(!wind.isStale && station.isStale, "91 minutes old: over the observation's 90")
        clock.advance(-2 * 60)
        #expect(try #require(m.freshness(for: .observation)).isStale == false, "89 minutes old: still inside it")
        clock.advance(3 * 3600 - 42 * 60)
        #expect(try #require(m.freshness(for: .wind)).isStale == false, "exactly the time to live is still fresh")
        clock.advance(1)
        let later = try #require(m.freshness(for: .wind)), forecast = try #require(m.freshness(for: .forecast))
        #expect(later.isStale && forecast.isStale)
    }

    @Test func theRunDayIsStatedRelativeToTheClockAtThePlace() async throws {
        let clock = Clock()
        let m = await model(clock: clock)
        defer { m.stop() }
        clock.advance(24 * 3600)
        let issued = try #require(m.freshness(for: .cloudLayers)?.issued)
        #expect(issued.hour == 5 && issued.dayOffset == -1, "the run was yesterday morning there")
        // 03:00 MDT on Tue 13 Oct is 09:00 UTC: still Tuesday at the place and in UTC, but the fixture's 05:00 MDT run is yesterday.
        clock.advance(-21 * 3600)
        #expect(try #require(m.freshness(for: .cloudLayers)?.issued).dayOffset == 0)
    }

    @Test func aFigureNoSourceSuppliedHasNoFactAndAnEmptyModelHasNone() async throws {
        let feed = FakeConditionsFeed()
        let empty = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { ConditionsFixtures.now })
        #expect(empty.freshness.isEmpty && empty.freshnessGroups.isEmpty)
        var quick = ConditionsFixtures.Options()
        quick.tier = .quick
        let q = await model(quick)
        defer { q.stop() }
        #expect(q.freshness(for: .observation) == nil && q.freshness(for: .horizon) == nil && q.freshness(for: .aurora) == nil, "none arrived: none shown")
        #expect(q.freshness(for: .cloudLayers)?.sourceID == .metNorway, "the quick forecast says it is MET Norway")
        var none = ConditionsFixtures.Options()
        none.outOfCoverage = true
        let o = await model(none)
        defer { o.stop() }
        #expect(!o.freshness.contains { [.forecast, .cloudLayers, .wind, .visibility].contains($0.subject) })
    }

    @Test func clearingTheDayClearsItsFacts() async throws {
        let m = await model()
        defer { m.stop() }
        #expect(!m.freshness.isEmpty)
        m.select(day: ConditionsFixtures.today.adding(days: 3))
        #expect(m.freshness.isEmpty, "a day with nothing yet shows no source lines, not the other day's")
    }

    @Test func staleDataFromTheEngineIsStaleWhateverTheClock() async throws {
        var o = ConditionsFixtures.Options()
        o.staleAge = .seconds(5 * 3600)
        let m = await model(o)
        defer { m.stop() }
        let forecast = try #require(m.freshness(for: .forecast)), cloud = try #require(m.freshness(for: .cloudLayers))
        #expect(forecast.isStale && cloud.isStale)
        #expect(cloud.age == 0, "the age is still the clock's; the engine's flag is what says stale")
    }

    // MARK: Military sources

    @Test func aMilitaryStationCarriesTheShieldAndItsLabelUnchanged() async throws {
        var o = ConditionsFixtures.Options()
        o.militaryStation = true
        let m = await model(o)
        defer { m.stop() }
        let f = try #require(m.freshness(for: .observation))
        #expect(f.isMilitary && f.origin?.tier == .military && f.tier == .military)
        #expect(f.origin?.label == "Military-origin (US Army) via NOAA Aviation Weather Center")
        #expect(f.detail?.contains("KDPG") == true && f.distanceKm == 292)
        #expect(m.observation?.isMilitary == f.isMilitary && m.observation?.originLabel == f.origin?.label, "the card's Now module and its source line agree")
        #expect(m.freshness.filter(\.isMilitary).map(\.subject) == [.observation], "only the figure that came from the airfield")
    }

    @Test func aCivilStationIsNotMilitaryAndANameNeverMakesItSo() async throws {
        let civil = await model()
        defer { civil.stop() }
        #expect(civil.freshness(for: .observation)?.isMilitary == false && civil.observation?.isMilitary == false)
        // A civil station whose name sounds military, and whose datum says government: the datum wins.
        let named = await model(configure: { r in
            if case .fresh(var reports) = r.stationReports {
                reports.value[0].value.stationName = "Hill Air Force Base Military Airfield"
                r.stationReports = .fresh(reports)
            }
        })
        defer { named.stop() }
        #expect(named.freshness(for: .observation)?.detail?.contains("Air Force") == true)
        #expect(named.freshness(for: .observation)?.isMilitary == false)
        #expect(named.freshness.allSatisfy { !$0.isMilitary })
    }

    @Test func aSourceNamedLikeAMilitaryOneIsNotMilitaryEither() async throws {
        let feed = FakeConditionsFeed()
        feed.set(.ready(ConditionsFixtures.report(day: ConditionsFixtures.today)), day: ConditionsFixtures.today)
        let m = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { ConditionsFixtures.now },
                                sourceName: { _ in "557th Weather Wing (US Air Force)" })
        m.start()
        _ = await waitUntil { m.status != .loading }
        defer { m.stop() }
        #expect(m.freshness(for: .cloudLayers)?.sourceName == "557th Weather Wing (US Air Force)")
        #expect(m.freshness.allSatisfy { !$0.isMilitary }, "the flag is the datum's origin, never the name")
    }

    @Test func sourcesAreGroupedInTierOrderMilitaryFirst() async throws {
        var o = ConditionsFixtures.Options()
        o.militaryStation = true
        let m = await model(o)
        defer { m.stop() }
        let groups = m.freshnessGroups
        #expect(groups.map(\.tier) == groups.map(\.tier).sorted { ($0?.rawValue ?? 99) < ($1?.rawValue ?? 99) })
        #expect(groups.first?.tier == .military && groups.first?.facts.map(\.subject) == [.observation])
        #expect(groups.contains { $0.tier == .government })
        #expect(groups.flatMap(\.facts).count == m.freshness.count, "every fact in exactly one group")
        // A fact whose datum carries no origin is grouped last, as unknown.
        let old = await model(configure: { r in r.fieldProvenance = r.fieldProvenance.map { var p = $0; p.provenance.origin = nil; return p } })
        defer { old.stop() }
        #expect(old.freshnessGroups.last?.tier == nil && old.freshnessGroups.last?.facts.contains { $0.subject == .cloudLayers } == true)
    }

    // MARK: Why 58

    @Test func eachContributorToTheScoreNamesTheSourceOfItsFigure() async throws {
        let m = await model()
        defer { m.stop() }
        let sunrise = try #require(m.windows.first { $0.kind == .goldenMorning })
        for c in sunrise.contributors {
            switch c.factor {
            case .lowCloud, .midHighCloud: #expect(m.freshness(forFactor: c.factor)?.subject == .cloudLayers)
            case .totalCloud, .clearSky: #expect(m.freshness(forFactor: c.factor)?.subject == .cloudCover)
            case .precipitation: #expect(m.freshness(forFactor: c.factor)?.subject == .precipitation)
            case .visibility: #expect(m.freshness(forFactor: c.factor)?.subject == .visibility)
            case .terrain: #expect(m.freshness(forFactor: c.factor)?.subject == .horizon)
            case .wind: #expect(m.freshness(forFactor: c.factor)?.subject == .wind)
            default: break
            }
        }
        #expect(m.freshness(forFactor: .moonlight) == nil, "the moon is computed on the device: no source line to invent")
        #expect(m.freshness(forFactor: .lightPollution) == nil)
        #expect(m.freshness(forFactor: .terrain)?.sourceID == .terrariumTiles)
    }

    @Test func theDisplayNameAddsTheModelOnlyWhenTheNameLacksIt() {
        func fact(_ name: String, _ model: String?) -> FreshnessFact {
            FreshnessFact(subject: .forecast, label: "Forecast", sourceID: "x", sourceName: name, model: model, origin: nil, isMilitary: false,
                          issuedAt: nil, issued: nil, fetchedAt: ConditionsFixtures.now, age: 0, ageBasis: .fetched, isStale: false)
        }
        #expect(fact("NOAA HRRR and GFS", "HRRR").displayName == "NOAA HRRR and GFS")
        #expect(fact("MET Norway", "MET Nordic").displayName == "MET Norway (MET Nordic)")
        #expect(fact("Sample data", "Sample").displayName == "Sample data")
        #expect(fact("Open-Meteo", nil).displayName == "Open-Meteo")
    }
}
