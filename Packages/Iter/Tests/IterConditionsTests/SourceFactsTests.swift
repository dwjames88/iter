import Foundation
import Testing
import IterModel
import IterSources
import IterSky
@testable import IterConditions

// E16: every figure of a report says where it came from as values (source, name, model run, fetch time, origin), not as a
// sentence. The military flag is the engine's (`Provenance.origin`, `StationReport.isMilitary`), carried through unchanged.

@Suite("Source facts (E16)")
struct SourceFactsTests {
    private func name(_ id: SourceID) -> String {
        switch id {
        case noaaDescriptor.id: "NOAA HRRR"
        case metDescriptor.id: "MET Norway"
        default: id.rawValue
        }
    }

    private func report(sources: [any SourceDescribing], place: Place = makePlace()) async -> SkyReport {
        let clock = ManualSourceClock(now: t0)
        let env = makeEnv(sources, clock: clock)
        return await env.service.report(for: place, day: localDay(of: place), waitFor: .complete)
    }

    private func military(name stationName: String, flag: Bool, origin: SourceOrigin?) -> DataState<[Sourced<StationReport>]> {
        let observed = t0.addingTimeInterval(-18 * 60)
        let station = StationReport(stationID: "KHIF", stationName: stationName, coordinate: Coordinate(latitude: 41.12, longitude: -111.97),
                                    distanceKm: 24, isMilitary: flag, observedAt: observed, rawMETAR: "KHIF 121253Z 25004KT 10SM CLR 06/M04 A3018",
                                    observation: WeatherObservation(time: observed, stationName: stationName))
        let prov = Provenance(source: .aviationWeather, issuedAt: observed, fetchedAt: t0.addingTimeInterval(-60), distanceKm: 24,
                              licence: LicenceTag(key: LicenceKey.noaaAWC, mayStore: true), origin: origin)
        return .fresh(Sourced(value: [Sourced(value: station, provenance: prov)], provenance: prov))
    }

    // MARK: Figures from the forecast

    @Test func everyForecastFigureNamesItsSourceRunFetchAndOrigin() async throws {
        let r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)])
        let facts = r.sourceFacts(sourceName: name)
        for subject in [SourceFact.Subject.forecast, .cloudLayers, .cloudCover, .precipitation, .visibility, .humidity, .wind] {
            let f = try #require(facts.first { $0.subject == subject }, "\(subject)")
            #expect(f.source == SourceRef(id: noaaDescriptor.id, name: "NOAA HRRR"), "\(subject)")
            #expect(f.issuedAt == floorHour(t0), "the model run: \(subject)")
            #expect(f.fetchedAt == t0, "\(subject)")
            #expect(f.ageBasis == .fetched && f.staleAfter == r.forecastTTL && !f.isStaleInEngine, "\(subject)")
            #expect(f.origin == noaaDescriptor.origin, "carried from the datum unchanged: \(subject)")
            #expect(!f.isMilitary, "\(subject)")
        }
        #expect(try #require(facts.first { $0.subject == .cloudLayers }).label == "Cloud layers")
        #expect(try #require(facts.first { $0.subject == .cloudLayers }).distanceKm == 2.1)
    }

    @Test func theSourceNameIsWhateverTheCallerResolvesAndTheIDIsUntouched() async throws {
        let r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)])
        let facts = r.sourceFacts(sourceName: { "name of \($0.rawValue)" })
        let f = try #require(facts.first { $0.subject == .wind })
        #expect(f.source.id == noaaDescriptor.id && f.source.name == "name of test.noaa")
    }

    @Test func aFigureNamesTheLesserSourcesThatFilledOtherFieldsOrLaterHours() async throws {
        var r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)])
        let head = try #require(r.fieldProvenance.first { $0.field == .cloudLow }).provenance
        var mid = head
        mid.source = metDescriptor.id
        r.fieldProvenance = [
            FieldProvenance(field: .cloudLow, provenance: head, contributors: [noaaDescriptor.id, .noaaHRRRSmoke]),
            FieldProvenance(field: .cloudMid, provenance: mid, contributors: [metDescriptor.id]),
            FieldProvenance(field: .cloudHigh, provenance: head, contributors: [noaaDescriptor.id]),
        ]
        let layers = try #require(r.sourceFacts(sourceName: name).first { $0.subject == .cloudLayers })
        #expect(layers.source.id == noaaDescriptor.id)
        #expect(layers.alsoFrom.map(\.id) == [metDescriptor.id], "another field of the same figure came from MET")
        #expect(layers.alsoFrom.map(\.name) == ["MET Norway"])
        #expect(layers.laterHoursFrom.map(\.id) == [.noaaHRRRSmoke], "later hours came from a lesser source")
    }

    @Test func aFigureNobodySuppliedHasNoFactAndNothingIsInventedForIt() async {
        // MET has no visibility and nothing else does: no visibility fact, not a zero-age fact with a made-up source.
        let r = await report(sources: [FakeForecast(metDescriptor, clock: ManualSourceClock(now: t0), recipe: metRecipe)])
        let facts = r.sourceFacts(sourceName: name)
        #expect(!facts.contains { $0.subject == .visibility })
        #expect(facts.contains { $0.subject == .cloudLayers })
        #expect(!facts.contains { $0.subject == .observation }, "no station, no observation fact")
    }

    @Test func noForecastMeansNoForecastFacts() async {
        let r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)], place: swissPlace())
        #expect(r.forecast.value == nil)
        let facts = r.sourceFacts(sourceName: name)
        #expect(!facts.contains { [.forecast, .cloudLayers, .cloudCover, .wind, .visibility, .precipitation].contains($0.subject) })
    }

    @Test func theForecastFactIsTheCompositesAndFlagsAStaleEngineState() async throws {
        var r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)])
        let fresh = try #require(r.sourceFacts(sourceName: name).first { $0.subject == .forecast })
        #expect(fresh.fetchedAt == r.forecast.provenance?.fetchedAt && !fresh.isStaleInEngine)
        let sourced = try #require(r.forecast.value)
        r.forecast = .stale(Sourced(value: sourced, provenance: try #require(r.forecast.provenance)), age: .seconds(5 * 3600))
        let stale = try #require(r.sourceFacts(sourceName: name).first { $0.subject == .forecast })
        #expect(stale.isStaleInEngine)
        #expect(try #require(r.sourceFacts(sourceName: name).first { $0.subject == .wind }).isStaleInEngine)
    }

    @Test func theSecondForecastIsNamedAsTheComparison() async throws {
        let clock = ManualSourceClock(now: t0)
        let r = await report(sources: [FakeForecast(noaaDescriptor, clock: clock, recipe: clearRecipe), FakeForecast(metDescriptor, clock: clock, recipe: metRecipe)])
        let c = try #require(r.sourceFacts(sourceName: name).first { $0.subject == .comparison })
        #expect(c.source == SourceRef(id: metDescriptor.id, name: "MET Norway") && c.fetchedAt == t0)
    }

    // MARK: The nearby observation and the military flag

    @Test func theNearestObservationIsDatedByTheObservationNotTheFetch() async throws {
        var r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)])
        r.stationReports = military(name: "Canyonlands Field", flag: false,
                                    origin: SourceOrigin(tier: .government, producer: "Civil airport weather station", distributor: "NOAA Aviation Weather Center"))
        let f = try #require(r.sourceFacts(sourceName: name).first { $0.subject == .observation })
        #expect(f.issuedAt == t0.addingTimeInterval(-18 * 60), "observed 18 min before the clock")
        #expect(f.fetchedAt == t0.addingTimeInterval(-60))
        #expect(f.ageBasis == .observed && f.staleAfter == LiveSkyIndex.observationLifetime)
        #expect(f.detail == "Canyonlands Field (KHIF)" && f.distanceKm == 24)
        #expect(!f.isMilitary)
        #expect(f.origin?.label == "Government (Civil airport weather station) via NOAA Aviation Weather Center")
    }

    @Test func aMilitaryStationIsFlaggedByTheEnginesOriginAndKeepsItsLabel() async throws {
        var r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)])
        let origin = SourceOrigin(tier: .military, producer: "Military airfield weather station", distributor: "NOAA Aviation Weather Center")
        r.stationReports = military(name: "Hill AFB", flag: true, origin: origin)
        let f = try #require(r.sourceFacts(sourceName: name).first { $0.subject == .observation })
        #expect(f.isMilitary)
        #expect(f.origin == origin, "the origin object, unchanged")
        #expect(f.origin?.label == "Military-origin (Military airfield weather station) via NOAA Aviation Weather Center")
    }

    @Test func aMilitarySoundingNameNeverMakesAFactMilitary() async throws {
        var r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)])
        // The name says Air Force, the engine says civil: the engine wins. Nothing is read from the name.
        r.stationReports = military(name: "Air Force Academy Airfield (US Military)", flag: false,
                                    origin: SourceOrigin(tier: .government, producer: "Civil airport weather station"))
        #expect(try #require(r.sourceFacts(sourceName: name).first { $0.subject == .observation }).isMilitary == false)
        // And a source whose display name says military but whose datum has no origin is not flagged either.
        let f = try #require(r.sourceFacts(sourceName: { _ in "US Air Force 557th Weather Wing" }).first { $0.subject == .cloudLayers })
        #expect(f.source.name.contains("Air Force") && !f.isMilitary && f.origin == noaaDescriptor.origin)
        r.stationReports = military(name: "Hill AFB", flag: false, origin: nil)
        let none = try #require(r.sourceFacts(sourceName: name).first { $0.subject == .observation })
        #expect(!none.isMilitary && none.origin == nil, "no origin on the datum: none is invented")
    }

    @Test func theStationsOwnMilitaryFlagSurvivesWhenTheDatumHasNoOrigin() async throws {
        // Data recorded before origins existed: the adapter's station flag is all there is, and it is carried.
        var r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)])
        r.stationReports = military(name: "Hill AFB", flag: true, origin: nil)
        let f = try #require(r.sourceFacts(sourceName: name).first { $0.subject == .observation })
        #expect(f.isMilitary && f.origin == nil)
    }

    @Test func aWeatherObservationWithoutAStationReportIsUsedForTheObservationFact() async throws {
        var r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)])
        let time = t0.addingTimeInterval(-20 * 60)
        let origin = SourceOrigin(tier: .military, producer: "US Navy", distributor: "NOAA")
        let prov = Provenance(source: "test.obs", issuedAt: time, fetchedAt: t0, distanceKm: 8,
                              licence: LicenceTag(key: LicenceKey.noaaNWS, mayStore: true), origin: origin)
        r.stationReports = .none([])
        r.observations = .fresh(Sourced(value: [Sourced(value: WeatherObservation(time: time, stationName: "NAS Fallon"), provenance: prov)], provenance: prov))
        let f = try #require(r.sourceFacts(sourceName: name).first { $0.subject == .observation })
        #expect(f.issuedAt == time && f.detail == "NAS Fallon" && f.distanceKm == 8 && f.isMilitary && f.origin == origin)
    }

    // MARK: The rest of the sources

    @Test func alertsAuroraSmokeAndTerrainEachNameTheirSource() async throws {
        let clock = ManualSourceClock(now: t0)
        let r = await report(sources: [FakeForecast(metDescriptor, clock: clock, recipe: metRecipe), FakeLive(clock: clock), FakeTerrain(clock: clock)])
        let facts = r.sourceFacts(sourceName: name)
        #expect(facts.first { $0.subject == .alerts }?.source.id == "test.live")
        #expect(facts.first { $0.subject == .aurora }?.source.id == "test.live")
        #expect(facts.first { $0.subject == .horizon }?.source.id == "test.terrain")
        #expect(facts.allSatisfy { $0.fetchedAt <= t0 })
    }

    @Test func theTextLinesTheOldScreensUseAreUnchanged() async {
        let r = await report(sources: [FakeForecast(noaaDescriptor, clock: ManualSourceClock(now: t0), recipe: clearRecipe)])
        #expect(r.provenanceLines.first { $0.label == "Cloud layers" }?.line == "Cloud layers: NOAA HRRR, run 12Z, 2.1 km grid point")
        #expect(!r.provenanceLines.contains { $0.label == "Aerosol" })
    }
}
