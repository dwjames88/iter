import Foundation
import Testing
import IterModel
import IterSources
import IterStore
@testable import IterFeatures

@MainActor
@Suite("Sample completer") struct SampleCompleterTests {
    let moab = GeoRegion(center: Coordinate(latitude: 38.5733, longitude: -109.5498), latitudeDelta: 1, longitudeDelta: 1)

    private func titles(_ list: [SearchCompletion]) -> [String] { list.map(\.title) }

    @Test func mesaCompletesToMesaArchWithOnlyMesaBold() throws {
        let completer = SampleCompleter()
        let list = completer.completions(for: "mesa", region: nil)
        let arch = try #require(list.first)
        #expect(arch.title == "Mesa Arch" && arch.subtitle == "Canyonlands National Park, UT" && arch.kind == .place)
        #expect(arch.titleHighlights == [0..<4])
        #expect(arch.titleSegments == [.init(text: "Mesa", isHighlighted: true), .init(text: " Arch", isHighlighted: false)])
        #expect(arch.subtitleHighlights.isEmpty)
    }

    @Test func archFindsTheArchesAndOffersTheQueryAfterThem() {
        let list = SampleCompleter().completions(for: "arch", region: moab)
        let names = titles(list)
        #expect(names.contains("Mobius Arch, Alabama Hills") && names.contains("Keyhole Arch, Pfeiffer Beach"))
        #expect(names.contains("Mesa Arch") && names.contains("Delicate Arch"))
        let query = list.last
        #expect(query?.kind == .query && query?.title == "arches" && query?.subtitle == "")
        #expect(query?.titleSegments.first == .init(text: "arch", isHighlighted: true))
        #expect(list.dropLast().allSatisfy { $0.kind == .place })
        // Wireframe 04: with Saved filtering Mesa Arch and Delicate Arch out, the rows read Mobius Arch, Keyhole Arch, arches.
        let mobius = list.first { $0.title.hasPrefix("Mobius") }
        #expect(mobius?.titleSegments.map(\.text) == ["Mobius ", "Arch", ", Alabama Hills"])
        #expect(mobius?.titleSegments.filter(\.isHighlighted).map(\.text) == ["Arch"])
        #expect(mobius?.subtitle == "Lone Pine, CA")
    }

    @Test func aMatchInTheSubtitleIsHighlightedThereAndRanksBelowATitleMatch() throws {
        let list = SampleCompleter().completions(for: "arches", region: nil)
        let delicate = try #require(list.first { $0.title == "Delicate Arch" })
        #expect(delicate.titleHighlights.isEmpty)
        #expect(delicate.subtitleSegments.first(where: \.isHighlighted)?.text == "Arches")
        #expect(list.first?.kind == .place)
    }

    @Test func aTitleThatStartsWithTheFragmentRanksFirstThenNearerToTheMap() {
        let spots = [place("Big Arch", "Far, CA", lat: 36.2, lon: -121.8), place("Arch Rock", "Far, CA", lat: 36.2, lon: -121.8),
                     place("Small Arch", "Near, UT", lat: 38.6, lon: -109.5)]
        let list = SampleCompleter(catalogue: spots).completions(for: "arch", region: moab)
        #expect(titles(list).prefix(3) == ["Arch Rock", "Small Arch", "Big Arch"])
    }

    @Test func everyWordMustMatchAndEachWordIsUsedOnce() {
        let completer = SampleCompleter()
        #expect(titles(completer.completions(for: "mesa canyon", region: nil)) == ["Mesa Arch"], "Canyonlands is in the subtitle")
        #expect(completer.completions(for: "mesa zzz", region: nil).isEmpty)
        #expect(completer.completions(for: "mesa mesa", region: nil).isEmpty, "one word cannot satisfy two")
        #expect(titles(completer.completions(for: "  MESA  ", region: nil)) == ["Mesa Arch"], "case and spaces do not matter")
    }

    @Test func accentsDoNotMatter() {
        let spots = [place("Café Point", "Somewhere", lat: 38, lon: -109)]
        #expect(SampleCompleter(catalogue: spots).completions(for: "cafe", region: nil).first?.titleHighlights == [0..<4])
    }

    @Test func anEmptyFragmentCompletesToNothing() {
        let completer = SampleCompleter()
        #expect(completer.completions(for: "", region: nil).isEmpty)
        #expect(completer.completions(for: "   ", region: nil).isEmpty)
        #expect(completer.completions(for: "!!", region: nil).isEmpty)
    }

    @Test func theListIsCappedAndIdsAreStable() {
        let completer = SampleCompleter()
        let list = completer.completions(for: "a", region: nil)
        #expect(list.filter { $0.kind == .place }.count <= SampleCompleter.maxPlaces)
        #expect(list.filter { $0.kind == .query }.count <= SampleCompleter.maxQueries)
        #expect(Set(list.map(\.id)).count == list.count)
        #expect(list == completer.completions(for: "a", region: nil))
        #expect(completer.completions(for: "mesa", region: nil).first?.id == "sample:place:mesa-arch")
    }

    @Test func updatePublishesTheListWithoutWaitingForAnything() async {
        let completer = SampleCompleter()
        var results = completer.results.makeAsyncIterator()
        completer.update(fragment: "mesa", region: nil)
        let first = await results.next()
        #expect(first.map(titles) == ["Mesa Arch"])
        completer.update(fragment: "", region: nil)
        let second = await results.next()
        #expect(second?.isEmpty == true, "an emptied field publishes an empty list")
    }

    @Test func aListNobodyReadYetIsReplacedByTheNewerOne() async {
        let completer = SampleCompleter()
        completer.update(fragment: "mesa", region: nil)
        completer.update(fragment: "", region: nil)
        var results = completer.results.makeAsyncIterator()
        #expect(await results.next()?.isEmpty == true, "the stream keeps the newest list only")
    }

    @Test func theConsumerGetsTheLatestListWhenItReadsLate() async {
        let completer = SampleCompleter()
        completer.update(fragment: "m", region: nil)
        completer.update(fragment: "mesa", region: nil)
        var first: [SearchCompletion] = []
        for await list in completer.results { first = list; break }
        #expect(titles(first) == ["Mesa Arch"])
    }

    @Test func resolvingAPlaceGivesTheCataloguePlace() async throws {
        let completer = SampleCompleter()
        let chosen = try #require(completer.completions(for: "mesa", region: nil).first)
        let places = try await completer.resolve(chosen)
        #expect(places.count == 1 && places[0].curatedID == "mesa-arch" && places[0].id == CuratedSpots.spot(id: "mesa-arch")?.id)
    }

    @Test func resolvingAQueryGivesThatKindOfPlaceNearestFirst() async throws {
        let completer = SampleCompleter()
        completer.update(fragment: "arch", region: moab)
        let query = try #require(completer.completions(for: "arch", region: moab).last)
        let places = try await completer.resolve(query)
        let slugs = places.compactMap(\.curatedID)
        #expect(slugs.contains("mesa-arch") && slugs.contains("delicate-arch") && slugs.contains("alabama-hills"))
        let distances = places.map { $0.coordinate.distance(to: moab.center) }
        #expect(distances == distances.sorted())
    }

    @Test func resolvingSomethingItNeverOfferedFailsAsNoSource() async {
        let stranger = SearchCompletion(id: "apple:1", title: "Somewhere")
        await #expect(throws: SourceError.self) { _ = try await SampleCompleter().resolve(stranger) }
    }

    @Test func itIsAMainActorSearchCompleter() {
        let completer: any SearchCompleting = SampleCompleter()
        completer.update(fragment: "mesa", region: nil)
    }

    @Test func theSampleRecentsAreTheWireframesTwo() {
        #expect(SampleRecents.queries == ["viewpoints near Canyonlands", "Dead Horse Point"])
    }

    private func place(_ name: String, _ locality: String, lat: Double, lon: Double) -> Place {
        Place(curatedID: name.lowercased().replacingOccurrences(of: " ", with: "-"), name: name, locality: locality,
              coordinate: Coordinate(latitude: lat, longitude: lon), timeZoneIdentifier: "America/Denver", category: .landscape, origin: .curated)
    }
}
