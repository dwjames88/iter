import Foundation
import Testing
@testable import IterFeatures
@testable import IterScreens

/// The place card is told which stop it shows (item 7): a stop's card carries its trip's and its own id, so what the stop adds to the card (its road,
/// its stay) can be made from them; a place opened from Find or Home carries none.
@MainActor
@Suite("Panel place card stop") struct PanelRoutesCardTests {
    @Test func aStopsCardIsHandedItsTripAndItsStop() throws {
        let f = try PanelFixture()
        let trip = try #require(f.canyonCountry).id
        let stop = try #require(f.models.buildModel(for: trip).stops.first).id
        let card = PanelRoot.placeCard(for: .stop(trip: trip, stop: stop), models: f.models, detent: .large)
        #expect(card.stop == PlaceCardStop(trip: trip, stop: stop))
        #expect(card.isStop, "isStop is: a stop was passed")
    }

    @Test func aPlaceOpenedFromFindIsHandedNone() throws {
        let f = try PanelFixture()
        let place = try #require(f.mesaArch).id
        let card = PanelRoot.placeCard(for: .place(place), models: f.models, detent: .large)
        #expect(card.stop == nil && !card.isStop)
    }

    @Test func eachStopOfTheTripGetsItsOwnIds() throws {
        let f = try PanelFixture()
        let trip = try #require(f.canyonCountry).id
        let stops = f.models.buildModel(for: trip).stops
        #expect(stops.count > 2)
        let cards = stops.map { PanelRoot.placeCard(for: .stop(trip: trip, stop: $0.id), models: f.models, detent: .medium).stop }
        #expect(cards == stops.map { PlaceCardStop(trip: trip, stop: $0.id) })
    }
}
