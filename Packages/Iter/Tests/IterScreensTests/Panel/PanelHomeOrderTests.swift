import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
import IterModel
@testable import IterScreens

/// Home for the road-trip premise (DESIGN 2.1 acceptance 7, RP4): the trip first, Trips above Saved Places, and New Trip.
@MainActor @Suite(.serialized) struct PanelHomeOrderTests {
    // MARK: Home (DESIGN 2.1 acceptance 7, RP4)

    @Test func homeReadsTheTripThenTripsThenSavedPlacesThenRecents() {
        #expect(HomeSection.order(hasNextTrip: true, hasPlaces: true, hasRecents: true) == [.nextTrip, .trips, .savedPlaces, .recents])
        #expect(HomeSection.order(hasNextTrip: false, hasPlaces: true, hasRecents: false) == [.trips, .savedPlaces],
                "Trips stays while the library has anything: its New Trip is how a trip starts")
    }

    @Test func theSheetDrawsTheOrderOfTheSample() throws {
        let f = try PanelFixture()
        let order = HomeView(models: f.models).sheetOrder
        #expect(order.first == .nextTrip, "the trip comes first")
        let trips = try #require(order.firstIndex(of: .trips)), places = try #require(order.firstIndex(of: .savedPlaces))
        #expect(trips < places, "Trips above Saved Places: \(order)")
    }

    @Test func theNewTripButtonAsksForTheNewTripSheetAndNothingElse() throws {
        let f = try PanelFixture()
        #expect(f.navigator.sheet == nil)
        HomeView.newTrip(f.navigator)
        #expect(f.navigator.sheet == .newTrip(templateID: nil, firstPlace: nil))
        #expect(f.navigator.path.isEmpty, "it moves nothing in the panel")
    }
}
