import Foundation
import Testing
import IterModel
import IterSources
import IterStore
import IterConditions
import IterDiscovery
@testable import IterFeatures

/// Decision 3: a found place's time zone, in the order the source's own word, a catalogue place within 150 km, the longitude guess; the
/// row says which, so a time that rests on a guess is shown as one; and the zone abbreviation compares clock offsets at that instant.
@MainActor
@Suite("PlaceZone: where a found place's zone comes from") struct PlaceZoneTests {
    nonisolated static func at(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
    nonisolated static let mon1820 = at("2026-12-07T18:20:00-07:00")
    static let mesaArch = CuratedSpots.spot(id: "mesa-arch")!

    // MARK: Resolving

    @Test func aCataloguePlaceItselfHasTheCataloguesZone() {
        let zone = PlaceZone.resolve(at: Self.mesaArch.coordinate, name: "Mesa Arch")
        #expect(zone == PlaceZone(identifier: "America/Denver", basis: .catalogue) && !zone.isEstimate)
        // Within the pipeline's same-place radius, with the name folded as the pipeline folds it.
        let near = Coordinate(latitude: Self.mesaArch.coordinate.latitude + 0.005, longitude: Self.mesaArch.coordinate.longitude)
        #expect(PlaceZone.resolve(at: near, name: "MESA ARCH (Canyonlands)").basis == .catalogue)
    }

    @Test func aPlaceNearACataloguePlaceBorrowsItsZoneButSaysSo() {
        let corona = Coordinate(latitude: 38.5755, longitude: -109.6306)
        let zone = PlaceZone.resolve(at: corona, name: "Corona Arch")
        #expect(zone.identifier == "America/Denver" && zone.basis == .nearCatalogue && !zone.isEstimate)
        // The same spot with the catalogue place's name but out of its radius is only nearby.
        let far = Coordinate(latitude: Self.mesaArch.coordinate.latitude + 0.05, longitude: Self.mesaArch.coordinate.longitude)
        #expect(PlaceZone.resolve(at: far, name: "Mesa Arch").basis == .nearCatalogue)
        #expect(PlaceZone.resolve(at: Self.mesaArch.coordinate, name: "Corona Arch").basis == .nearCatalogue, "the same spot under another name is not that catalogue place")
    }

    @Test func farFromEverythingItIsTheLongitudeGuessAndIsMarked() {
        let dakota = Coordinate(latitude: 46.0, longitude: -100.0)   // really UTC-6; the guess says UTC-7
        let zone = PlaceZone.resolve(at: dakota)
        #expect(zone.identifier == "Etc/GMT+7" && zone.basis == .estimate && zone.isEstimate)
        #expect(PlaceZone.resolve(at: Coordinate(latitude: 0, longitude: -150)).identifier == "Etc/GMT+10")
        #expect(PlaceZone.resolve(at: Coordinate(latitude: 0, longitude: 0)).identifier == "Etc/GMT")
        #expect(PlaceZone.isFixedOffset("Etc/GMT+7") && PlaceZone.isFixedOffset("GMT-0700") && !PlaceZone.isFixedOffset("America/Phoenix"))
    }

    @Test func theRadiusIs150KilometresOfTheCatalogue() throws {
        // Bonneville Salt Flats is 365 km from the next catalogue place, so only it can decide a point a little more or less than 150 km away.
        let salt = try #require(CuratedSpots.all.first { $0.name == "Bonneville Salt Flats" })
        let metresPerDegree = 6_371_000.0 * .pi / 180
        func north(_ km: Double) -> Coordinate { Coordinate(latitude: salt.coordinate.latitude + km * 1000 / metresPerDegree, longitude: salt.coordinate.longitude) }
        let inside = north(149), outside = north(151)
        #expect(abs(inside.distance(to: salt.coordinate) - 149_000) < 50 && abs(outside.distance(to: salt.coordinate) - 151_000) < 50)
        #expect(PlaceZone.resolve(at: inside) == PlaceZone(identifier: salt.timeZoneIdentifier, basis: .nearCatalogue))
        #expect(PlaceZone.resolve(at: outside).basis == .estimate && PlaceZone.resolve(at: outside).identifier == "Etc/GMT+8")
        #expect(TimeZoneEstimate.curatedRadiusMeters == 150_000)
    }

    // MARK: The abbreviation compares offsets, not names

    @Test func phoenixAndMountainTimeAgreeInDecemberAndDifferInJuly() {
        let phoenix = PlaceZone(identifier: "America/Phoenix", basis: .catalogue)
        let denver = TimeZone(identifier: "America/Denver")!
        let december = Self.at("2026-12-08T07:26:00-07:00"), july = Self.at("2026-07-08T07:26:00-07:00")
        #expect(phoenix.timeZone.identifier != denver.identifier, "different names...")
        #expect(phoenix.abbreviation(at: december, comparedTo: denver) == nil, "...the same clock in December: no abbreviation")
        #expect(phoenix.abbreviation(at: july, comparedTo: denver) == "MST", "Phoenix does not move its clocks; Denver does")
        #expect(PlaceZone.abbreviation(of: denver, at: july, comparedTo: phoenix.timeZone) == "MDT")
        #expect(PlaceZone.abbreviation(of: denver, at: december, comparedTo: phoenix.timeZone) == nil)
    }

    @Test func otherZonesAndTheSameZone() {
        let denver = TimeZone(identifier: "America/Denver")!
        let la = TimeZone(identifier: "America/Los_Angeles")!
        #expect(PlaceZone.abbreviation(of: la, at: Self.mon1820, comparedTo: denver) == "PST")
        #expect(PlaceZone.abbreviation(of: la, at: Self.at("2026-07-08T12:00:00-07:00"), comparedTo: denver) == "PDT")
        #expect(PlaceZone.abbreviation(of: denver, at: Self.mon1820, comparedTo: denver) == nil)
        // A fixed-offset guess equal to the device's clock shows nothing either.
        #expect(PlaceZone.abbreviation(of: TimeZone(identifier: "Etc/GMT+7")!, at: Self.mon1820, comparedTo: denver) == nil)
    }

    @Test func aScoreSaysWhetherToShowTheZoneByItsOwnInstant() {
        let denver = TimeZone(identifier: "America/Denver")!
        func score(_ zone: String, _ start: Date) -> FindScore {
            FindScore(kind: .goldenMorning, start: start, value: 58, confidence: .high, isLoading: false, zoneIdentifier: zone)
        }
        #expect(score("America/Phoenix", Self.at("2026-12-08T07:26:00-07:00")).zoneAbbreviation(comparedTo: denver) == nil)
        #expect(score("America/Phoenix", Self.at("2026-07-08T07:26:00-07:00")).zoneAbbreviation(comparedTo: denver) == "MST")
        #expect(score("America/Los_Angeles", Self.at("2026-12-08T15:59:00-08:00")).zoneAbbreviation(comparedTo: denver) == "PST")
    }

    // MARK: On the rows

    @Test func theSampleRowsStandOnTheCatalogueAndAreNotMarkedAsGuesses() async throws {
        let fake = FakeFindScores()
        let r = try Rig(scores: fake, now: { Self.mon1820 })
        await r.search()
        #expect(r.model.rows.count == 6)
        let mesa = try #require(r.model.rows.first { $0.name == "Mesa Arch" })
        #expect(mesa.zone == PlaceZone(identifier: "America/Denver", basis: .catalogue))
        #expect(r.model.rows.allSatisfy { $0.zone?.identifier == "America/Denver" && $0.zone?.isEstimate == false })
        #expect(r.model.rows.filter { $0.zone?.basis == .nearCatalogue }.count == 5, "the other five lend the zone of a catalogue place nearby")
        #expect(r.model.rows.allSatisfy { $0.score?.zoneIsEstimate == false })
    }

    @Test func aSavedResultTakesTheZoneStoredWithYourPlace() async throws {
        let r = try Rig(now: { Self.mon1820 })
        let saved = Place(name: "Mesa Arch", locality: "Mine", coordinate: Coordinate(latitude: 38.3890, longitude: -109.8682), timeZoneIdentifier: "America/Phoenix",
                          category: .landscape, origin: .scout)
        r.library.places.setSaved(saved, true)
        await r.search()
        #expect(r.model.rows.first { $0.name == "Mesa Arch" }?.zone == PlaceZone(identifier: "America/Phoenix", basis: .library))
        // A saved place whose zone is itself a fixed-offset guess is still a guess.
        let r2 = try Rig(now: { Self.mon1820 })
        r2.library.places.setSaved(Place(name: "Mesa Arch", coordinate: Coordinate(latitude: 38.3890, longitude: -109.8682), timeZoneIdentifier: "Etc/GMT+7",
                                         category: .landscape, origin: .scout), true)
        await r2.search()
        #expect(r2.model.rows.first { $0.name == "Mesa Arch" }?.zone?.isEstimate == true)
    }

    /// A gazetteer with one place far from every catalogue place: only the longitude is left to go on.
    private func farRig(_ fake: FakeFindScores, geocoder: FindFixtures.FixtureGeocoder = .init()) throws -> Rig {
        let places = [PlaceCandidate(name: "Prairie Overlook", coordinate: Coordinate(latitude: 46.00, longitude: -100.00), featureKinds: [.viewpoint], source: FindFixtures.osm,
                                     externalID: "far1", citations: [FindFixtures.citation(FindFixtures.osm, "Prairie Overlook (OpenStreetMap)")])]
        let engine = FindFixtures.engine(gazetteer: FindFixtures.Gazetteer(places: places))
        let r = try Rig(runner: engine, geocoder: geocoder, scores: fake, now: { Self.mon1820 })
        r.model.mapRegion = GeoRegion(center: Coordinate(latitude: 46.0, longitude: -100.0), latitudeDelta: 0.4, longitudeDelta: 0.4)
        return r
    }

    @Test func aPlaceFarFromTheCatalogueIsMarkedAsAGuessOnTheRowAndOnItsScore() async throws {
        let fake = FakeFindScores()
        let r = try farRig(fake)
        r.model.text = "viewpoints"
        r.model.searchHere()
        #expect(await waitUntil(.seconds(20)) { r.model.phase == .finished && !r.model.rows.isEmpty })
        let row = try #require(r.model.rows.first)
        #expect(row.name == "Prairie Overlook")
        #expect(row.zone == PlaceZone(identifier: "Etc/GMT+7", basis: .estimate) && row.zone?.isEstimate == true)
        #expect(row.score?.zoneIsEstimate == true, "the chip's time rests on the guess")
        #expect(row.score?.zoneIdentifier == "Etc/GMT+7")
        let resolved = try #require(r.model.resolvedScoreTarget)
        #expect(resolved.zoneIsEstimate, "the day itself was judged in a guessed zone")
    }

    @Test func aRealZoneFromALookupOnSelectionReplacesTheGuessAndAsksForTheScoreAgain() async throws {
        let fake = FakeFindScores()
        // The geocoder's reverse lookup states the real zone: Central.
        let r = try farRig(fake, geocoder: FindFixtures.FixtureGeocoder(reverseZone: "America/Chicago"))
        r.model.text = "viewpoints"
        r.model.searchHere()
        #expect(await waitUntil(.seconds(20)) { r.model.phase == .finished && !r.model.rows.isEmpty })
        let id = try #require(r.model.rows.first?.id)
        let askedBefore = fake.requests.count
        let guessedStart = try #require(r.model.rows.first?.score?.start)
        r.model.select(id)
        #expect(await waitUntil(.seconds(10)) { r.model.rows.first?.zone?.basis == .lookup })
        let row = try #require(r.model.rows.first)
        #expect(row.zone == PlaceZone(identifier: "America/Chicago", basis: .lookup) && !(row.zone?.isEstimate ?? true))
        #expect(await waitUntil(.seconds(10)) { r.model.rows.first?.score?.zoneIdentifier == "America/Chicago" })
        #expect(fake.requests.count > askedBefore, "the slot asked for in the old zone is asked for again in the real one")
        #expect(r.model.rows.first?.score?.zoneIsEstimate == false)
        _ = guessedStart
    }

    @Test func aLookupThatFailsLeavesTheGuessInPlace() async throws {
        let r = try farRig(FakeFindScores(), geocoder: FindFixtures.FixtureGeocoder(failsReverse: true))
        r.model.text = "viewpoints"
        r.model.searchHere()
        #expect(await waitUntil(.seconds(20)) { r.model.phase == .finished && !r.model.rows.isEmpty })
        r.model.select(try #require(r.model.rows.first?.id))
        try await Task.sleep(for: .milliseconds(150))
        #expect(r.model.rows.first?.zone?.basis == .estimate)
    }
}
