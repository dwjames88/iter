import Foundation
import Testing
import IterModel
import IterSources
import IterSourcesLive
import IterStore
import IterSky
import IterConditions
@testable import IterFeatures

/// DESIGN.md 2.2 and E4: the Suggestions list is `suggestions` (Ask and Coordinates rows), `localMatches` and `tripMatches` (Saved) and
/// `completions` (Apple Maps / Sample Places), all fed from the keystroke. Item 3: a completer that fails or is throttled says so.
@MainActor
@Suite("FindModel: suggestions (E4)") struct FindSuggestionsTests {
    /// 2026-12-07T18:20:00-07:00, Moab.
    nonisolated static let clock = Date(timeIntervalSince1970: 1_796_692_800)

    private func rig(completer: (any SearchCompleting)? = nil, recents: RecentSearches? = nil, scores: (any FindScoreSource)? = nil,
                     seeded: Bool = true) throws -> Rig {
        let r = try Rig(scores: scores, now: { Self.clock }, completer: completer, recents: recents)
        if seeded { SampleLibrary.seed(into: r.library, now: Self.clock) }
        return r
    }

    private func completion(_ title: String, _ subtitle: String = "", kind: SearchCompletion.Kind = .place) -> SearchCompletion {
        SearchCompletion(id: "fake:\(title)", title: title, subtitle: subtitle, kind: kind)
    }

    // MARK: The keystroke

    @Test func everyKeystrokeReachesTheCompleterAtOnceWithTheMapRegionAndNoDebounce() throws {
        let completer = FakeCompleter()
        let r = try rig(completer: completer)
        let region = GeoRegion(center: FindFixtures.moab, latitudeDelta: 0.5, longitudeDelta: 0.5)
        r.model.mapRegion = region
        r.model.text = "m"
        r.model.text = "me"
        r.model.text = "mes"
        // No await between the keystrokes and this line: nothing was held back.
        #expect(completer.updates.map(\.fragment) == ["m", "me", "mes"])
        #expect(completer.updates.allSatisfy { $0.region == region })
        r.model.text = ""
        #expect(completer.updates.last?.fragment == "", "a cleared field tells the completer too, so it drops what was pending")
    }

    @Test func theAskAndCoordinateRowsAndTheSavedRowsReflectTheTextInTheSameCall() throws {
        let r = try rig(completer: FakeCompleter())
        r.model.text = "mesa"
        #expect(r.model.suggestions.askText == "mesa")
        #expect(r.model.localMatches.map(\.name) == ["Mesa Arch"])
        r.model.text = "mesa a"
        #expect(r.model.localMatches.map(\.name) == ["Mesa Arch"])
        r.model.text = "zzz"
        #expect(r.model.localMatches.isEmpty && r.model.suggestions.askText == "zzz" && r.model.suggestions.coordinate == nil)
        r.model.text = "   "
        #expect(r.model.suggestions == .none && r.model.localMatches.isEmpty && r.model.tripMatches.isEmpty)
    }

    @Test func aCoordinateOrAnMGRSReferenceMakesTheDropAPinRow() throws {
        let r = try rig()
        r.model.text = "38.3895, -109.8686"
        let c = try #require(r.model.suggestions.coordinate)
        #expect(abs(c.latitude - 38.3895) < 1e-9 && abs(c.longitude + 109.8686) < 1e-9)
        r.model.text = "Mesa Arch"
        #expect(r.model.suggestions.coordinate == nil)
        let reference = try MGRSProvider().mgrs(for: Coordinate(latitude: 38.3895, longitude: -109.8686), precision: 5).value
        r.model.text = reference
        let m = try #require(r.model.suggestions.coordinate)
        #expect(abs(m.latitude - 38.3895) < 0.0001 && abs(m.longitude + 109.8686) < 0.0001, "an MGRS reference parses through the grid provider")
    }

    // MARK: Saved rows

    @Test func archListsTheSavedArchesPinnedFirstWithTheTypedLettersMarked() throws {
        let r = try rig()
        r.model.text = "arch"
        #expect(r.model.localMatches.map(\.name) == ["Mesa Arch", "Delicate Arch"], "Mesa Arch is pinned; wireframe 04")
        #expect(r.model.localMatches.map(\.nameHighlights) == [[5..<9], [9..<13]])
        #expect(r.model.localMatches.allSatisfy { $0.origin == .saved && $0.subtitleHighlights.isEmpty })
        #expect(r.model.localMatches.map(\.subtitle) == ["Canyonlands National Park, UT", "Arches National Park, UT"])
    }

    @Test func aSavedPlaceMatchesThroughItsLocalityToo() throws {
        let r = try rig()
        r.model.text = "arches"
        let delicate = try #require(r.model.localMatches.first { $0.name == "Delicate Arch" })
        #expect(delicate.nameHighlights.isEmpty && delicate.subtitleHighlights == [0..<6])
    }

    @Test func tripsMatchToo() throws {
        let r = try rig()
        r.model.text = "canyon"
        #expect(r.model.tripMatches.map(\.name) == [SampleLibrary.tripName])
        #expect(r.model.tripMatches.first?.nameHighlights == [0..<6])
        #expect(r.model.tripMatches.first?.stopCount == 9 && r.model.tripMatches.first?.dayCount == 4)
        #expect(r.model.tripMatches.first?.startDay == LocalDay(year: 2026, month: 12, day: 8))
        r.model.text = "sierra"
        #expect(r.model.tripMatches.map(\.name) == [SampleLibrary.springTripName])
    }

    @Test func savedMatchesAreCappedAtSix() throws {
        let r = try rig(seeded: false)
        for i in 0..<9 {
            r.library.places.createUserSpot(name: "Overlook \(i)", locality: "", coordinate: Coordinate(latitude: 38 + Double(i) / 100, longitude: -109),
                                            timeZoneIdentifier: "America/Denver", category: .landscape)
        }
        r.model.text = "overlook"
        #expect(r.model.localMatches.count == FindModel.maxLocalMatches && FindModel.maxLocalMatches == 6)
    }

    @Test func aSavedRowCarriesItsScoreOnceTheStoreAnswers() async throws {
        let fake = FakeFindScores()
        let r = try rig(scores: fake)
        r.model.text = "mesa"
        let match = try #require(r.model.localMatches.first)
        // Asked and not yet answered: loading, no number, and the window's own start time (sunrise 7:24:09 AM), never the clock.
        #expect(match.score?.state == .loading && match.score?.value == nil)
        #expect(match.score.map { abs($0.start.timeIntervalSince(ISO8601DateFormatter().date(from: "2026-12-08T07:24:09-07:00")!)) < 2 } == true)
        #expect(match.score?.start != Self.clock)
        #expect(fake.requests.contains { $0.placeID == match.place.id && $0.priority == .onScreen })
        // Mesa Arch's next sunrise from Mon 18:20 Moab is Tue 8 Dec.
        #expect(fake.requests.first { $0.placeID == match.place.id }?.day == LocalDay(year: 2026, month: 12, day: 8))
        let day = LocalDay(year: 2026, month: 12, day: 8)
        let base = ConditionsFixtures.report(day: day, place: match.place)
        fake.set(.ready(ConditionsFixtures.report(base, scores: [.goldenMorning: 58, .goldenEvening: 36], confidence: .high)), place: match.place.id, day: day)
        #expect(await waitUntil(.seconds(120)) { r.model.localMatches.first?.score?.value == 58 })
        let score = try #require(r.model.localMatches.first?.score)
        #expect(score.kind == .goldenMorning && score.day == day && score.band == LightBand(score: 58))
    }

    // MARK: Completions

    @Test func theCompletersRowsArriveWhenItAnswersAndNothingBlocksUntilThen() async throws {
        let completer = FakeCompleter()
        let r = try rig(completer: completer)
        r.model.text = "arch"
        #expect(r.model.completions.isEmpty && r.model.completionNotice == nil, "has not answered yet: nothing spins, nothing is claimed")
        #expect(r.model.localMatches.count == 2 && r.model.suggestions.askText == "arch")
        completer.publish([completion("Mobius Arch, Alabama Hills", "Lone Pine, CA"), completion("arches", kind: .query)])
        #expect(await waitUntil(.seconds(120)) { r.model.completions.count == 2 })
        #expect(r.model.completions.map(\.title) == ["Mobius Arch, Alabama Hills", "arches"], "the completer's order")
    }

    @Test func aCompletionThatRepeatsASavedRowIsDropped() async throws {
        let completer = FakeCompleter()
        let r = try rig(completer: completer)
        r.model.text = "mesa"
        completer.publish([
            completion("Mesa Arch", "Canyonlands National Park, UT"),                   // the saved place itself
            completion("Mesa Arch", "Canyonlands National Park, UT, United States"),    // the same place, a longer subtitle
            completion("MESA ARCH", ""),                                                // no subtitle: cannot disagree
            completion("Mesa Arch", "Moab, UT"),                                        // a different place with the same name
            completion("Mesa Arch Trailhead", "Canyonlands National Park, UT"),        // not the saved place
            completion("mesa arch", kind: .query),                                      // a query is never a duplicate
        ])
        #expect(await waitUntil(.seconds(120)) { !r.model.completions.isEmpty })
        #expect(r.model.completions.map(\.subtitle) == ["Moab, UT", "Canyonlands National Park, UT", ""])
        #expect(r.model.completions.map(\.title) == ["Mesa Arch", "Mesa Arch Trailhead", "mesa arch"])
        #expect(r.model.completions.map(\.kind) == [.place, .place, .query])
    }

    @Test func aListThatLandsAfterTheFieldWasClearedIsIgnored() async throws {
        let completer = FakeCompleter()
        let r = try rig(completer: completer)
        r.model.text = "arch"
        completer.publish([completion("Mobius Arch")])
        #expect(await waitUntil(.seconds(120)) { r.model.completions.count == 1 })
        r.model.text = ""
        #expect(r.model.completions.isEmpty && r.model.localMatches.isEmpty)
        let received = r.model.completionListsReceived
        completer.publish([completion("Keyhole Arch")])
        // The signal that the model has dealt with the late list (and dropped it), not a sleep.
        #expect(await waitUntil(.seconds(120)) { r.model.completionListsReceived == received + 1 })
        #expect(r.model.completions.isEmpty, "that list was for text that is gone")
    }

    @Test func withNoCompleterThereAreNoCompletionsAndNoNotice() throws {
        let r = try rig()
        r.model.text = "arch"
        #expect(r.model.completions.isEmpty && r.model.completionNotice == nil)
        #expect(r.model.localMatches.count == 2)
    }

    // MARK: A completer that fails (item 3)

    @Test func aCompleterThatSaysNothingAboutAvailabilityIsAvailableAndPublishesNothing() async throws {
        let stream = SilentCompleter().availability
        let count = await withTimeout(.seconds(120)) { () -> Int in var n = 0; for await _ in stream { n += 1 }; return n }
        #expect(count == 0, "the default stream has finished with no element; a bounded wait proves it does not hang")
        #expect(SampleCompleter().availability.makeAsyncIterator() is AsyncStream<CompletionAvailability>.Iterator)
        let sample = await withTimeout(.seconds(120)) { () -> Int in var n = 0; for await _ in await SampleCompleter().availability { n += 1 }; return n }
        #expect(sample == 0, "the sample completer needs no change: it conforms through the default")
        #expect(CompletionAvailability.available.isAvailable && !CompletionAvailability.unavailable(.failed).isAvailable)
    }

    @Test func aFailingCompleterKeepsTheOtherRowsAndSaysSo() async throws {
        let completer = FakeCompleter()
        completer.failsWith = .failed
        let r = try rig(completer: completer)
        r.model.text = "arch"
        #expect(await waitUntil(.seconds(120)) { r.model.completionNotice != nil })
        #expect(r.model.completionNotice == .unavailable)
        #expect(r.model.completionNotice?.text == "Apple Maps suggestions are unavailable right now.")
        // Rows 1, 2 and 4 stay: Ask, Saved, Coordinates.
        #expect(r.model.suggestions.askText == "arch")
        #expect(r.model.localMatches.map(\.name) == ["Mesa Arch", "Delicate Arch"])
        #expect(r.model.completions.isEmpty)
        r.model.text = "38.3895, -109.8686"
        #expect(r.model.suggestions.coordinate != nil)
    }

    @Test func aThrottledCompleterReadsTheSameLineAndAnOfflineOneTheOfflineLine() async throws {
        let completer = FakeCompleter()
        let r = try rig(completer: completer)
        r.model.text = "arch"
        completer.report(.unavailable(.throttled))
        #expect(await waitUntil(.seconds(120)) { r.model.completionNotice == .unavailable })
        completer.report(.unavailable(.offline))
        #expect(await waitUntil(.seconds(120)) { r.model.completionNotice == .offline })
        #expect(r.model.completionNotice?.text == "Offline. Suggestions come from your library.")
        #expect(r.model.localMatches.count == 2, "with the network off the saved matches still appear (acceptance 3)")
    }

    @Test func unavailableClearsWhatWasShownAndAvailableAgainBringsTheNextListBack() async throws {
        let completer = FakeCompleter()
        let r = try rig(completer: completer)
        r.model.text = "arch"
        completer.publish([completion("Mobius Arch")])
        #expect(await waitUntil(.seconds(120)) { r.model.completions.count == 1 })
        completer.report(.unavailable(.failed))
        #expect(await waitUntil(.seconds(120)) { r.model.completionNotice != nil })
        #expect(r.model.completions.isEmpty, "a list for an older fragment is not shown beside \"unavailable\"")
        completer.report(.available)
        #expect(await waitUntil(.seconds(120)) { r.model.completionNotice == nil })
        completer.publish([completion("Keyhole Arch")])
        #expect(await waitUntil(.seconds(120)) { r.model.completions.map(\.title) == ["Keyhole Arch"] })
    }

    // MARK: Choosing a completion

    @Test func choosingAPlaceCompletionResolvesOnceOpensItsCardAndRecordsIt() async throws {
        let completer = FakeCompleter()
        let recents = RecentSearches(defaults: UserDefaults(suiteName: "iter.test.\(UUID().uuidString)")!, now: { Self.clock })
        let r = try rig(completer: completer, recents: recents)
        let mobius = try #require(CuratedSpots.all.first { $0.name.hasPrefix("Mobius") })
        completer.resolved = [mobius]
        let chosen = completion("Mobius Arch, Alabama Hills", "Lone Pine, CA")
        r.model.text = "arch"
        await r.model.open(chosen)
        #expect(completer.resolveCalls == [chosen], "one request, made only now")
        #expect(r.model.card?.name == mobius.name && r.model.selectedID == "place:\(mobius.id.uuidString)")
        #expect(r.model.matches.map(\.name) == [mobius.name], "the pin")
        #expect(recents.entries.first?.text == "Mobius Arch, Alabama Hills" && recents.entries.first?.kind == .place)
    }

    @Test func aCompletionTheCompleterCannotResolveChangesNothingButTheNotice() async throws {
        let completer = FakeCompleter()
        completer.resolveError = SourceError.offline
        let r = try rig(completer: completer)
        await r.model.open(completion("Somewhere"))
        #expect(r.model.card == nil && r.model.notice != nil)
    }

    @Test func choosingAQueryCompletionSearchesTheVisibleMapAndGoesToResults() async throws {
        let completer = FakeCompleter()
        let r = try rig(completer: completer)
        r.model.mapRegion = GeoRegion(center: FindFixtures.canyonlands, latitudeDelta: 0.6, longitudeDelta: 0.6)
        await r.model.open(completion("arches", kind: .query))
        #expect(r.model.text == "arches")
        #expect(await waitUntil(.seconds(120)) { r.model.phase == .finished })
        #expect(completer.resolveCalls.isEmpty, "a query needs no resolving: it runs as a search over the map")
        #expect(r.model.progress.total > 0)
    }
}
