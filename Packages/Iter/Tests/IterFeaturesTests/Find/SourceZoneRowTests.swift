import Foundation
import Testing
import IterModel
import IterSources
import IterStore
import IterConditions
import IterDiscovery
@testable import IterFeatures

/// Zone source (a), at the row: a zone a source stated for a found place (MapKit's map item `timeZone`, carried through the pipeline) is the
/// row's zone before the place is opened, is never flagged as an estimate, and where sources disagree or state something the system does
/// not accept the row falls to the next basis.
/// Apple Maps place search that answers only when the test lets it, so a test can look at the state before and after a second source. Its
/// descriptor times out after an hour (`PatientSources`): the engine's own source timeout, 20 s in the fixtures' descriptors, would
/// otherwise end the wait whenever the machine kept the main actor busy for longer.
struct GatedPlaceSearch: PlaceSearchProvider {
    var descriptor = PatientSources.placeSearchDescriptor
    var places: [PlaceCandidate]
    var gate: Latch
    func search(_ text: String, near region: GeoRegion) async throws -> [PlaceCandidate] {
        await gate.wait()
        return places
    }
}

@MainActor
@Suite("Found places: a zone the source stated") struct SourceZoneRowTests {
    nonisolated static func at(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
    /// 8 July 2026, 12:00 Mountain daylight time.
    nonisolated static let july = at("2026-07-08T12:00:00-06:00")
    /// Eastern Montana: Mountain time (UTC-6 in July), but the longitude (-104.5) says UTC-7. Far from every catalogue place.
    static let prairie = Coordinate(latitude: 47.0, longitude: -104.5)
    static let region = GeoRegion(center: prairie, latitudeDelta: 0.4, longitudeDelta: 0.4)

    /// The engine's own source timeout is real time: another test holding the main actor for 10 s would end a gated source's wait. These tests
    /// let a source answer by a signal, so nothing may time out under them: an override of 3600 s AND sources whose descriptors say so
    /// (`PatientSources`), because the engine takes the shorter of the two and the fixtures' descriptors say 20 s.
    static var neverTimesOut: DiscoveryConfiguration { PatientSources.configuration }

    private func candidate(_ source: SourceID, id: String, at c: Coordinate = prairie, zone: String?, name: String = "Prairie Overlook") -> PlaceCandidate {
        PlaceCandidate(name: name, coordinate: c, featureKinds: [.viewpoint], source: source, externalID: id,
                       citations: [FindFixtures.citation(source, name)], timeZoneIdentifier: zone)
    }

    private func rig(osm: [PlaceCandidate], mapkit: [PlaceCandidate] = [], region: GeoRegion = region, clock: Date = july,
                     scores: FakeFindScores = FakeFindScores(), mapkitGate: Latch? = nil) throws -> Rig {
        // The discovery engine with the two candidate sources of the test: a gazetteer (OSM) and Apple Maps place search.
        let placeSearch: any PlaceSearchProvider = mapkitGate.map { GatedPlaceSearch(places: mapkit, gate: $0) as any PlaceSearchProvider } ?? PatientSources.placeSearch(mapkit)
        let engine = PatientSources.engine(gazetteer: PatientSources.gazetteer(osm), placeSearch: placeSearch)
        let r = try Rig(runner: engine, scores: scores, now: { clock })
        r.model.mapRegion = region
        return r
    }

    private func search(_ r: Rig) async throws -> FindRow {
        r.model.text = "viewpoints"
        r.model.searchHere()
        #expect(await waitUntil(.seconds(120)) { r.model.phase == .finished && !r.model.rows.isEmpty })
        return try #require(r.model.rows.first)
    }

    /// The row's score window as a clock reading at the place ("8:41 PM").
    private func clockText(_ score: FindScore) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = score.timeZone
        f.dateFormat = "h:mm a"
        return f.string(from: score.start)
    }

    // MARK: A source that supplies a zone, and one that does not

    @Test func aZoneTheSourceStatesIsTheRowsZoneAndIsNotAnEstimate() async throws {
        let r = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: "America/Denver")])
        let row = try await search(r)
        #expect(row.zone == PlaceZone(identifier: "America/Denver", basis: .source), "no catalogue place is near, and none was needed")
        #expect(row.zone?.isEstimate == false && row.score?.zoneIsEstimate == false)
        #expect(row.score?.zoneIdentifier == "America/Denver")
    }

    @Test func aSourceThatStatesNoZoneLeavesTheLongitudeGuessAndTheRowSaysSo() async throws {
        let r = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: nil)])
        let row = try await search(r)
        #expect(row.zone == PlaceZone(identifier: "Etc/GMT+7", basis: .estimate) && row.zone?.isEstimate == true)
        #expect(row.score?.zoneIsEstimate == true && row.score?.zoneIdentifier == "Etc/GMT+7")
    }

    @Test func inJulyTheGuessReadsAnHourEarlierThanTheSourcesZoneForTheSameInstant() async throws {
        let withZone = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: "America/Denver")])
        let guessed = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: nil)])
        let stated = try await search(withZone), unstated = try await search(guessed)
        let a = try #require(stated.score), b = try #require(unstated.score)
        #expect(a.day == b.day && a.kind == b.kind, "the same window of the same day")
        #expect(abs(a.start.timeIntervalSince(b.start)) < 1, "one instant, the sun's")
        // The truth is Mountain daylight time, UTC-6.
        let denver = TimeZone(identifier: "America/Denver")!
        #expect(denver.secondsFromGMT(for: a.start) == -6 * 3600 && a.timeZone.secondsFromGMT(for: a.start) == -6 * 3600)
        #expect(b.timeZone.secondsFromGMT(for: b.start) == -7 * 3600, "the guess is UTC-7")
        let truth = clockText(a), guess = clockText(b)
        #expect(truth != guess, "\(truth) with the source's zone, \(guess) with the guess")
        #expect(abs((7 * 3600 - 6 * 3600) - (a.timeZone.secondsFromGMT(for: a.start) - b.timeZone.secondsFromGMT(for: b.start))) == 0, "the guess's clock is one hour behind")
        #expect(!a.zoneIsEstimate && b.zoneIsEstimate, "only the guess is marked")
    }

    @Test func theStatedZoneAlsoDecidesTheAreasDayInTheResolvedTarget() async throws {
        let r = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: "America/Denver")])
        _ = try await search(r)
        let target = try #require(r.model.resolvedScoreTarget)
        #expect(target.zoneIdentifier == "America/Denver" && !target.zoneIsEstimate, "judged in the zone a source stated for the nearest result")
    }

    @Test func aStatedZoneWinsOverACataloguePlaceNearby() async throws {
        // Next to Horseshoe Bend (the catalogue says Phoenix) a source states Denver: the source's word about this very place comes first.
        let bend = try #require(CuratedSpots.all.first { $0.name == "Horseshoe Bend" })
        let c = Coordinate(latitude: bend.coordinate.latitude + 0.03, longitude: bend.coordinate.longitude)
        let r = try rig(osm: [candidate(FindFixtures.osm, id: "p1", at: c, zone: "America/Denver", name: "Page Overlook")],
                        region: GeoRegion(center: c, latitudeDelta: 0.4, longitudeDelta: 0.4))
        #expect(try await search(r).zone == PlaceZone(identifier: "America/Denver", basis: .source))
    }

    // MARK: Disagreement and invalid identifiers

    @Test func twoSourcesThatStateDifferentZonesFallToTheNextBasisAndTheRowIsFlagged() async throws {
        let r = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: "America/Denver")],
                        mapkit: [candidate(.appleSearch, id: "mk1", at: Coordinate(latitude: 47.0001, longitude: -104.5), zone: "America/Chicago")])
        let row = try await search(r)
        #expect(r.model.rows.count == 1, "the two are one place")
        #expect(row.zone == PlaceZone(identifier: "Etc/GMT+7", basis: .estimate) && row.zone?.isEstimate == true, "no source's zone was picked: the guess, marked")
    }

    @Test func twoSourcesThatStateTheSameZoneKeepItAndOneThatStatesNoneDoesNotMatter() async throws {
        let agree = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: "America/Denver")],
                            mapkit: [candidate(.appleSearch, id: "mk1", at: Coordinate(latitude: 47.0001, longitude: -104.5), zone: "America/Denver")])
        #expect(try await search(agree).zone == PlaceZone(identifier: "America/Denver", basis: .source))
        let oneSilent = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: nil)],
                                mapkit: [candidate(.appleSearch, id: "mk1", at: Coordinate(latitude: 47.0001, longitude: -104.5), zone: "America/Denver")])
        let row = try await search(oneSilent)
        #expect(oneSilent.model.rows.count == 1 && row.zone == PlaceZone(identifier: "America/Denver", basis: .source), "a stated zone beats none")
    }

    @Test func aDisagreementNearTheCatalogueFallsToTheCataloguesBasis() async throws {
        // Near Moab: the sources disagree, so the catalogue neighbours (all Mountain time) answer.
        let c = Coordinate(latitude: 38.62, longitude: -109.60)
        let r = try rig(osm: [candidate(FindFixtures.osm, id: "p1", at: c, zone: "America/Denver", name: "Corona Arch")],
                        mapkit: [candidate(.appleSearch, id: "mk1", at: Coordinate(latitude: 38.6201, longitude: -109.60), zone: "America/Phoenix", name: "Corona Arch")],
                        region: GeoRegion(center: c, latitudeDelta: 0.4, longitudeDelta: 0.4))
        let row = try await search(r)
        #expect(r.model.rows.count == 1 && row.zone == PlaceZone(identifier: "America/Denver", basis: .nearCatalogue))
    }

    @Test func anIdentifierTheSystemDoesNotAcceptIsTheSameAsNoZone() async throws {
        for bad in ["Not/AZone", "", "Mountain Time"] {
            let r = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: bad)])
            let row = try await search(r)
            #expect(row.zone == PlaceZone(identifier: "Etc/GMT+7", basis: .estimate), "\"\(bad)\" is not a zone")
        }
    }

    // MARK: A later list changes what a source states

    /// The order is forced by the test: Apple Maps' answer is held by a latch until `gate.open()`, and the run is awaited through the model's own
    /// task. No wait here is judged by a clock (`untilApplied` ends only with its condition or the test's time limit).
    @Test(.timeLimit(.minutes(5))) func aSourceThatAnswersLaterAndStatesAZoneReplacesTheGuessOnTheRowAndAsksForTheScoreAgain() async throws {
        let fake = FakeFindScores()
        let gate = Latch()
        let r = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: nil)], mapkit: [candidate(.appleSearch, id: "mk1", at: Coordinate(latitude: 47.0001, longitude: -104.5), zone: "America/Denver")],
                        scores: fake, mapkitGate: gate)
        r.model.text = "viewpoints"
        r.model.searchHere()
        // The first list holds the OSM candidate alone: no zone stated, so the longitude guess, flagged.
        #expect(await untilApplied { !r.model.rows.isEmpty })
        #expect(r.model.phase == .discovering && r.model.rows.first?.zone == PlaceZone(identifier: "Etc/GMT+7", basis: .estimate))
        // Apple Maps answers (the test lets it): the merged place has a stated zone, and the row, which keeps its id, takes it.
        gate.open()
        await awaitRun(of: r.model)
        #expect(r.model.phase == .finished)
        let row = try #require(r.model.rows.first)
        #expect(r.model.rows.count == 1 && row.zone == PlaceZone(identifier: "America/Denver", basis: .source), "rows \(r.model.rows.count), zone \(String(describing: row.zone)), sources \(row.sourceNames)")
        // The score comes back to the row through an observation hop (`watchScores`) the model keeps no handle to: nothing to await but the state.
        #expect(await untilApplied { r.model.rows.first?.score?.zoneIdentifier == "America/Denver" && r.model.rows.first?.score?.zoneIsEstimate == false },
                "a score asked for in the guessed zone was asked for again in the stated one")
    }

    @Test(.timeLimit(.minutes(5))) func aSourceThatAnswersLaterAndDisagreesTakesTheZoneBackOffTheRow() async throws {
        let gate = Latch()
        let r = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: "America/Denver")],
                        mapkit: [candidate(.appleSearch, id: "mk1", at: Coordinate(latitude: 47.0001, longitude: -104.5), zone: "America/Chicago")], mapkitGate: gate)
        r.model.text = "viewpoints"
        r.model.searchHere()
        #expect(await untilApplied { !r.model.rows.isEmpty })
        #expect(r.model.phase == .discovering && r.model.rows.first?.zone == PlaceZone(identifier: "America/Denver", basis: .source), "OSM alone stated Denver")
        gate.open()
        await awaitRun(of: r.model)
        #expect(r.model.phase == .finished)
        #expect(r.model.rows.count == 1 && r.model.rows.first?.zone == PlaceZone(identifier: "Etc/GMT+7", basis: .estimate), "now two sources differ: nobody's zone (zone \(String(describing: r.model.rows.first?.zone)), sources \(String(describing: r.model.rows.first?.sourceNames)))")
    }

    // MARK: Order of bases

    @Test func aSavedPlaceStillComesBeforeASourcesZone() async throws {
        let c = Self.prairie
        let r = try rig(osm: [candidate(FindFixtures.osm, id: "p1", zone: "America/Chicago")])
        r.library.places.setSaved(Place(name: "Prairie Overlook", locality: "Mine", coordinate: c, timeZoneIdentifier: "America/Denver", category: .landscape, origin: .scout), true)
        #expect(try await search(r).zone == PlaceZone(identifier: "America/Denver", basis: .library), "your saved place is the record")
    }

    @Test func theLookupOnSelectionStillReplacesAnyBasisWithTheGeocodersWord() async throws {
        let engine = FindFixtures.engine(gazetteer: FindFixtures.Gazetteer(places: [candidate(FindFixtures.osm, id: "p1", zone: nil)]))
        let r = try Rig(runner: engine, geocoder: FindFixtures.FixtureGeocoder(reverseZone: "America/Denver"), scores: FakeFindScores(), now: { Self.july })
        r.model.mapRegion = Self.region
        let row = try await search(r)
        #expect(row.zone?.basis == .estimate)
        r.model.select(row.id)
        #expect(await waitUntil(.seconds(120)) { r.model.rows.first?.zone?.basis == .lookup })
        #expect(r.model.rows.first?.zone == PlaceZone(identifier: "America/Denver", basis: .lookup))
    }
}
