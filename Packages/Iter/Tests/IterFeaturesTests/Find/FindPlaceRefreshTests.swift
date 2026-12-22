import Foundation
import Testing
import IterModel
import IterSources
import IterStore
import IterDiscovery
@testable import IterFeatures

/// Which source answers first is a race. A row made from the first, partial list used to keep its place for good: when the other source's
/// answer merged into the same result, the place still held one citation, one source and "one source" as its verification, so the card's
/// "Retrieved" line was missing on the second source and Save stored the short copy. Every test here drives the order itself, with the real
/// engine over the fixtures (no network, no sleeps): a source that answered alone, then the merged result.
@MainActor
@Suite("FindModel: a row's place follows the current result") struct FindPlaceRefreshTests {
    /// What the engine says when only one source answered, and when both did. The same place is in all three lists with the same id.
    struct Lists {
        var osmOnly: [DiscoveredPlace]
        var appleOnly: [DiscoveredPlace]
        var merged: DiscoveryResult
        var area: ResolvedArea
        var id: String

        /// The two orders the sources can answer in: the first list that holds the place, named for the source that made it.
        var orders: [(first: String, list: [DiscoveredPlace])] { [("OpenStreetMap first", osmOnly), ("Apple Maps first", appleOnly)] }
        func partialPlace(_ list: [DiscoveredPlace]) -> DiscoveredPlace { list.first { $0.id == id }! }
        var mergedPlace: DiscoveredPlace { merged.places.first { $0.id == id }! }
    }

    /// The place both sources list at the same spot (within one 0.001-degree cell), so its id is the same whichever list it comes from.
    static let both = "Grand View Point Overlook"

    static func engine(gazetteers: [FindFixtures.Gazetteer], placeSearch: [FindFixtures.PlaceSearch]) -> DiscoveryEngine {
        DiscoveryEngine(providers: DiscoveryProviders(geocoders: [FindFixtures.FixtureGeocoder()], gazetteers: gazetteers, placeSearch: placeSearch,
                                                      photoEvidence: [FindFixtures.PhotoSource()]),
                        model: nil, clock: SystemSourceClock(), configuration: FindFixtures.fastConfiguration)
    }

    static func lists() async throws -> Lists {
        let request = DiscoveryRequest(text: FindFixtures.query)
        let osm = try await engine(gazetteers: [.init()], placeSearch: []).run(request).finishedResult()
        let apple = try await engine(gazetteers: [], placeSearch: [.init()]).run(request).finishedResult()
        let merged = try await engine(gazetteers: [.init()], placeSearch: [.init()]).run(request).finishedResult()
        let osmPlace = try #require(osm.places.first { $0.name == both })
        let applePlace = try #require(apple.places.first { $0.name == both })
        let mergedPlace = try #require(merged.places.first { $0.name == both })
        #expect(osmPlace.id == mergedPlace.id && applePlace.id == mergedPlace.id, "the fixture place must keep its id across the three lists")
        #expect(osmPlace.citations.count == 1 && applePlace.citations.count == 1 && mergedPlace.citations.count == 2)
        // Apple Maps alone is one source; OpenStreetMap alone already counts as confirmed (a structured source with a stable id); both are confirmed.
        #expect(applePlace.verification == .singleSource && mergedPlace.verification == .confirmed)
        return Lists(osmOnly: osm.places, appleOnly: apple.places, merged: merged, area: try #require(merged.area), id: mergedPlace.id)
    }

    /// The model after a first list of one source made the row, with the run still going. The area is resolved first, as the engine does.
    private func rigWithPartial(_ list: [DiscoveredPlace], _ l: Lists) async throws -> (Rig, ControlledRunner) {
        let runner = ControlledRunner()
        let rig = try Rig(runner: runner)
        rig.model.text = FindFixtures.query
        rig.model.askIter()
        runner.send(.areaResolved(l.area), to: 0)
        runner.send(.partial(list), to: 0)
        #expect(await waitUntil { rig.model.rows.contains { $0.id == l.id } })
        return (rig, runner)
    }

    private func finish(_ rig: Rig, _ runner: ControlledRunner, _ result: DiscoveryResult) async {
        runner.send(.finished(result), to: 0)
        _ = await waitUntil { rig.model.phase == .finished }
    }

    /// A place with its identity set aside, to compare two runs' places by what they say.
    private func content(_ place: Place) -> Place {
        var p = place
        p.id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        return p
    }

    // MARK: 1. The place has both citations, both sources and the merged verification

    @Test func aRowMadeFromAPartialListHasBothCitationsOnceTheMergedResultArrives() async throws {
        let l = try await Self.lists()
        for (order, list) in l.orders {
            let (rig, runner) = try await rigWithPartial(list, l)
            let made = l.partialPlace(list)
            let first = try #require(rig.model.places[l.id])
            #expect(first.citations == made.citations && first.sources == made.sources && first.verification == made.verification,
                    "\(order): the row was made from the list that held one source")
            #expect(first.citations.count == 1 && first.sources.count == 1, "\(order)")
            await finish(rig, runner, l.merged)
            let d = try #require(rig.model.raw.first { $0.id == l.id })
            let place = rig.model.placeForRow(d)
            #expect(place.citations == l.mergedPlace.citations, "\(order)")
            #expect(place.citations.count == 2, "\(order)")
            #expect(place.sources == l.mergedPlace.sources, "\(order)")
            #expect(Set(place.sources).count == 2, "\(order)")
            #expect(place.verification == .confirmed, "\(order)")
            #expect(rig.model.places[l.id] == place, "\(order): the cache and the answer are the one place")
        }
    }

    @Test func theCardOpenedAfterTheMergeSaysTheSameAsItsPlace() async throws {
        let l = try await Self.lists()
        for (order, list) in l.orders {
            let (rig, runner) = try await rigWithPartial(list, l)
            await finish(rig, runner, l.merged)
            rig.model.select(l.id)
            let card = try #require(rig.model.card)
            // What the card lists (from the result) and what the place holds (what Save stores and the "Retrieved" line reads) agree.
            #expect(card.citations.count == 2, "\(order)")
            #expect(card.place.citations.map(\.title) == card.citations.map(\.title), "\(order)")
            #expect(card.place.sources == l.mergedPlace.sources, "\(order)")
            #expect(card.place.verification == card.verification, "\(order)")
        }
    }

    // MARK: 2. The identity does not change

    @Test func theRefreshKeepsThePlacesIdentitySoTheSelectionAndThePinStay() async throws {
        let l = try await Self.lists()
        let (rig, runner) = try await rigWithPartial(l.osmOnly, l)
        rig.model.select(l.id)
        let before = try #require(rig.model.places[l.id])
        let pinBefore = try #require(rig.model.mapContent.pins.first { $0.id == l.id })
        #expect(rig.model.card?.place.id == before.id)
        await finish(rig, runner, l.merged)
        let after = try #require(rig.model.places[l.id])
        #expect(after.id == before.id)
        #expect(after.externalID == before.externalID && after.externalID == l.id)
        #expect(after.createdAt == before.createdAt && after.discoveredAt == before.discoveredAt)
        #expect(rig.model.selectedID == l.id)
        #expect(rig.model.card?.place.id == before.id)
        let pinAfter = try #require(rig.model.mapContent.pins.first { $0.id == l.id })
        #expect(pinAfter.id == pinBefore.id && pinAfter.coordinate == pinBefore.coordinate)
    }

    @Test func theRefreshLeavesWhatTheRowAlreadyKnewOfThePlaceAlone() async throws {
        let l = try await Self.lists()
        let (rig, runner) = try await rigWithPartial(l.osmOnly, l)
        var before = try #require(rig.model.places[l.id])
        // What the model learned since the first list, and what the user did: a looked-up time zone and a note.
        before.timeZoneIdentifier = "America/Phoenix"
        before.notes = "Park at the second pull-out."
        rig.model.places[l.id] = before
        await finish(rig, runner, l.merged)
        let after = try #require(rig.model.places[l.id])
        #expect(after.timeZoneIdentifier == "America/Phoenix")
        #expect(after.notes == "Park at the second pull-out.")
        #expect(after.locality == before.locality)
    }

    @Test func aRefinementInTheMergedResultReachesThePlaceToo() async throws {
        let l = try await Self.lists()
        let (rig, runner) = try await rigWithPartial(l.osmOnly, l)
        let before = try #require(rig.model.places[l.id])
        // The later answer states what the first one did not: an elevation and an explanation (the explanation is the place's blurb).
        var result = l.merged
        let i = try #require(result.places.firstIndex { $0.id == l.id })
        result.places[i].elevationMeters = 1_804
        result.places[i].why = PlaceExplanation(text: "Two sources list this overlook.", isModelWritten: false)
        await finish(rig, runner, result)
        let after = try #require(rig.model.places[l.id])
        #expect(after.elevationMeters == 1_804)
        #expect(after.blurb == "Two sources list this overlook.")
        #expect(after.id == before.id)
    }

    @Test func theMoreExactCoordinateOfTheMergedResultReachesThePlaceWithinTheSameCell() async throws {
        let l = try await Self.lists()
        // Apple Maps answered first, with its own, less exact point; the merge takes OpenStreetMap's.
        let first = try #require(l.appleOnly.first { $0.id == l.id })
        #expect(first.coordinate.value != l.mergedPlace.coordinate.value && first.coordinate.value.cacheKey == l.mergedPlace.coordinate.value.cacheKey)
        let (rig, runner) = try await rigWithPartial(l.appleOnly, l)
        #expect(rig.model.places[l.id]?.coordinate == first.coordinate.value)
        await finish(rig, runner, l.merged)
        #expect(rig.model.places[l.id]?.coordinate == l.mergedPlace.coordinate.value)
        #expect(rig.model.mapContent.pins.first { $0.id == l.id }?.coordinate == l.mergedPlace.coordinate.value)
    }

    // MARK: 3. Saving stores both citations

    @Test func savingAfterTheMergeStoresBothCitations() async throws {
        let l = try await Self.lists()
        for (order, list) in l.orders {
            let (rig, runner) = try await rigWithPartial(list, l)
            await finish(rig, runner, l.merged)
            rig.model.select(l.id)
            await rig.model.setSaved(true)
            let saved = try #require(rig.library.places.savedValues().first { $0.name == Self.both })
            #expect(saved.citations == l.mergedPlace.citations, "\(order)")
            #expect(saved.citations.count == 2, "\(order)")
            #expect(saved.sources == l.mergedPlace.sources, "\(order)")
            #expect(saved.verification == .confirmed, "\(order)")
        }
    }

    @Test func aCardOpenedFromThePartialListFollowsTheMergeSoSaveStoresBothCitations() async throws {
        let l = try await Self.lists()
        for (order, list) in l.orders {
            let (rig, runner) = try await rigWithPartial(list, l)
            rig.model.select(l.id)
            let opened = try #require(rig.model.card)
            #expect(opened.citations.count == 1 && opened.place.citations.count == 1, "\(order)")
            #expect(opened.verification == l.partialPlace(list).verification, "\(order)")
            await finish(rig, runner, l.merged)
            // The open card changed with its row: its list, its labels and the place it acts on.
            let card = try #require(rig.model.card)
            #expect(card.id == opened.id && card.place.id == opened.place.id && rig.model.selectedID == l.id, "\(order)")
            #expect(card.citations.count == 2, "\(order)")
            #expect(card.sourceNames.count == 2, "\(order)")
            #expect(card.verification == .confirmed, "\(order)")
            #expect(card.verificationLabel == "Confirmed by 2 sources", "\(order)")
            #expect(card.place.citations == l.mergedPlace.citations, "\(order)")
            #expect(card.place.sources == l.mergedPlace.sources && card.place.verification == .confirmed, "\(order)")
            await rig.model.setSaved(true)
            let saved = try #require(rig.library.places.savedValues().first { $0.name == Self.both })
            #expect(saved.citations == l.mergedPlace.citations, "\(order)")
            #expect(saved.sources == l.mergedPlace.sources && saved.verification == .confirmed, "\(order)")
            #expect(saved.id == opened.place.id, "\(order)")
        }
    }

    @Test func aSavedPlaceStaysTheLibrarysRecordWhenTheMergeArrivesAfterTheSave() async throws {
        let l = try await Self.lists()
        let (rig, runner) = try await rigWithPartial(l.osmOnly, l)
        rig.model.select(l.id)
        await rig.model.setSaved(true)
        let record = try #require(rig.library.places.savedValues().first { $0.name == Self.both })
        await finish(rig, runner, l.merged)
        // The library's record is never rewritten by a search; the card still acts on that one record.
        #expect(rig.library.places.savedValues().filter { $0.name == Self.both }.count == 1)
        #expect(rig.model.card?.place.id == record.id)
        #expect(rig.model.card?.isSaved == true)
    }

    // MARK: 4. The order of arrival does not matter

    @Test func theSameFinalPlaceWhicheverSourceAnsweredFirstOrNeitherDidAlone() async throws {
        let l = try await Self.lists()
        var finals: [Place] = []
        for partial in [l.osmOnly, l.appleOnly] {
            let (rig, runner) = try await rigWithPartial(partial, l)
            await finish(rig, runner, l.merged)
            let d = try #require(rig.model.raw.first { $0.id == l.id })
            finals.append(content(rig.model.placeForRow(d)))
        }
        // No partial list at all: the merged result is the first the row sees.
        let runner = ControlledRunner()
        let rig = try Rig(runner: runner)
        rig.model.text = FindFixtures.query
        rig.model.askIter()
        runner.send(.areaResolved(l.area), to: 0)
        await finish(rig, runner, l.merged)
        let d = try #require(rig.model.raw.first { $0.id == l.id })
        finals.append(content(rig.model.placeForRow(d)))
        #expect(finals[0] == finals[1], "OpenStreetMap first or Apple Maps first")
        #expect(finals[0] == finals[2], "a partial list first or none")
        #expect(finals[0].citations.count == 2 && finals[0].sources.count == 2 && finals[0].verification == .confirmed)
    }

    @Test func theCitationsAreOneListInTheOrderTheResultGivesWhicheverArrivedFirst() async throws {
        let l = try await Self.lists()
        for partial in [l.osmOnly, l.appleOnly] {
            let (rig, runner) = try await rigWithPartial(partial, l)
            await finish(rig, runner, l.merged)
            #expect(rig.model.places[l.id]?.citations.map(\.title) == l.mergedPlace.citations.map(\.title))
        }
    }

    @Test func aLaterPartialListRefreshesAgainAndAShorterOneNeverLeavesAStalePlace() async throws {
        let l = try await Self.lists()
        let (rig, runner) = try await rigWithPartial(l.osmOnly, l)
        runner.send(.partial(l.merged.places), to: 0)
        #expect(await waitUntil { rig.model.places[l.id]?.citations.count == 2 })
        // The row is still the same place, and a later list that names one source again says one source again: the place follows the
        // latest list, whichever way it moved.
        let id = try #require(rig.model.places[l.id]).id
        runner.send(.partial(l.osmOnly), to: 0)
        #expect(await waitUntil { rig.model.places[l.id]?.citations.count == 1 })
        #expect(rig.model.places[l.id]?.id == id)
    }
}
