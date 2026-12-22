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
            #expect(f.models.barTitle(for: .trip(trip.id), detent: detent) == nil && f.models.barTitle(for: .place(place.id), detent: detent) == nil,
                    "the large name is on screen at \(detent)")
        }
        #expect(f.models.barTitle(for: .trip(trip.id), detent: .small) == "Canyon Country", "a trip says which trip")
        #expect(f.models.barTitle(for: .place(place.id), detent: .small) == "Mesa Arch", "a card says which place")
        f.models.openStop(trip: trip.id, stop: stop.id)
        #expect(f.models.barTitle(for: .stop(trip: trip.id, stop: stop.id), detent: .small) == stop.name, "a stop's card says which stop")
        #expect(f.models.barTitle(for: .results, detent: .small) == nil && f.models.barTitle(for: .suggestions, detent: .small) == nil, "levels with no bar title have none")
    }

    /// The Mac has no detent, but the navigator's becomes `.small` with Go and nothing resets it there: a Mac bar is not retitled after a Go
    /// session (RV2-N5). The panel passes a detent only when it is the iPhone sheet.
    @Test func aBarWithNoDetentHasNoTitleWhateverTheNavigatorsDetentIs() throws {
        let f = try PanelFixture()
        let place = try #require(f.mesaArch)
        f.models.openPlace(place.id)
        f.navigator.detent = .small
        #expect(f.models.barTitle(for: .place(place.id), detent: nil) == nil)
    }

    /// RV2-S8: a stop whose place has left the library has no card: the selection is cleared, never the previous card kept.
    @Test func aStopWhoseCardHasLeftTheLibraryShowsNoPlace() async throws {
        let f = try PanelFixture()
        let trip = try #require(f.canyonCountry), place = try #require(f.mesaArch)
        #expect(await f.settleTrip())
        let stops = f.models.buildModel(for: trip.id).stops
        let first = try #require(stops.first)
        f.models.openPlace(place.id)
        #expect(f.find.card?.place.id == place.id)
        f.models.openStop(trip: trip.id, stop: UUID())   // a stop that is not in the trip
        #expect(f.find.card == nil, "an unknown stop leaves no card, not the one that was open")
        f.models.openStop(trip: trip.id, stop: first.id)
        #expect(f.find.card?.place.id == first.placeID, "and a stop of the trip shows its own place")
        // Now the place itself leaves the library while a different card is open.
        let other = try #require(f.models.library.homePlaces.first { $0.id != first.placeID })
        f.models.openPlace(other.id)
        f.models.library.deletePlace(first.placeID)
        f.models.openStop(trip: trip.id, stop: first.id)
        #expect(f.find.card == nil, "a stop whose place has left the library shows no place, not the card that was open (\(String(describing: f.find.card?.name)))")
    }
}
