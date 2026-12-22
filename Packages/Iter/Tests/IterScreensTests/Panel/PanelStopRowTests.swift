import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
import IterModel
@testable import IterScreens

/// A stop's row opens the stop's place (DESIGN 2.5).
@MainActor @Suite(.serialized) struct PanelStopRowTests {
    // MARK: A stop's row (DESIGN 2.5)

    @Test func aStopsRowOpensItsPlaceAsTheCard() async throws {
        let f = try PanelFixture()
        let trip = try #require(f.canyonCountry)
        #expect(await f.settleTrip())
        let stops = f.models.buildModel(for: trip.id).stops
        let second = try #require(stops.dropFirst().first(where: { $0.placeID != stops.first?.placeID }))
        f.models.openStop(trip: trip.id, stop: stops[0].id)
        #expect(f.find.card?.place.id == stops[0].placeID)
        f.models.openStop(trip: trip.id, stop: second.id)
        #expect(f.find.card?.place.id == second.placeID && f.find.card?.name == second.name, "the card is the tapped stop's place")
    }
}
