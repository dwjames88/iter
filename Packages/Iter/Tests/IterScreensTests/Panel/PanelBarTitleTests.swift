import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
import IterModel
@testable import IterScreens

/// A pushed level names itself in the bar at the iPhone's small detent (DESIGN 2.4 chrome, 2.5).
@MainActor @Suite(.serialized) struct PanelBarTitleTests {
    // MARK: The bar at the small detent (DESIGN 2.4 chrome, 2.5)

    @Test func aPushedLevelNamesItselfInTheBarAtTheSmallDetentOnly() async throws {
        let f = try PanelFixture()
        let trip = try #require(f.canyonCountry), place = try #require(f.mesaArch)
        #expect(await f.settleTrip())
        let stop = try #require(f.models.buildModel(for: trip.id).stops.first)
        f.models.openPlace(place.id)
        for detent in [PanelDetent.medium, .large] {
            f.navigator.detent = detent
            #expect(f.models.barTitle(for: .trip(trip.id)) == nil && f.models.barTitle(for: .place(place.id)) == nil, "the large name is on screen at \(detent)")
        }
        f.navigator.detent = .small
        #expect(f.models.barTitle(for: .trip(trip.id)) == "Canyon Country", "a trip says which trip")
        #expect(f.models.barTitle(for: .place(place.id)) == "Mesa Arch", "a card says which place")
        f.models.openStop(trip: trip.id, stop: stop.id)
        #expect(f.models.barTitle(for: .stop(trip: trip.id, stop: stop.id)) == stop.name, "a stop's card says which stop")
        #expect(f.models.barTitle(for: .results) == nil && f.models.barTitle(for: .suggestions) == nil, "levels with no bar title have none")
    }
}
