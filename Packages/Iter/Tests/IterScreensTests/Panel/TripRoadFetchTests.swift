import Foundation
import SwiftUI
import Testing
import IterModel
@testable import IterFeatures
@testable import IterScreens

// G-A item 0 (wave 1, 25 Dec): the road fetch belongs to the trip being open, whatever level or detent shows. Until now the fetch was started by the trip page's own
// `onAppear` and ended by its `onDisappear`, and that page draws nothing at the small detent and is covered by a pushed level, so a trip launched at its vehicle level
// (`-IterPanel vehicle`) or with the sheet small never fetched a road: every drive stayed dashed and straight (the lead's pictures 10-vehicle-light-1280x820 and
// 1b-trip-day2-small). The navigator now says when a trip opens, as it says when one closes, and the window's models open (and close) the trip's build model on it.
// No view is drawn in any test here: nothing but the navigator's path asks for the fetch.

@MainActor @Suite("Trip: the road fetch follows the open trip", .serialized) struct TripRoadFetchTests {
    private func canyon() throws -> (f: PanelFixture, id: UUID) {
        let f = try PanelFixture()
        return (f, try #require(f.canyonCountry).id)
    }

    private func roadsArrive(_ model: BuildModel) async -> Bool {
        await PanelFixture.wait(.seconds(60)) { !model.rows.isEmpty && !model.isLoadingDrives && model.rows.allSatisfy { $0.drive.map { $0.state == .ready } ?? true } }
    }

    /// The trip panel at the small detent draws nothing, so nothing of the page's own could fetch.
    @Test func aTripOpenedWithTheSheetSmallFetchesItsRoads() async throws {
        let (f, id) = try canyon()
        f.navigator.apply(.trip, detent: .small, tripID: id)
        let model = f.models.buildModel(for: id)
        #expect(model.isOpen, "the trip is open on the path, so its build model is open: no view was drawn")
        #expect(await roadsArrive(model), "every drive has its road")
    }

    /// Each pushed level covers the trip's page, which then disappears: the fetch goes on under the vehicle chooser and under Summary.
    @Test func aTripOpenedAtItsVehicleLevelFetchesItsRoads() async throws {
        let (f, id) = try canyon()
        try #require(f.navigator.hasCostsStore, "the sample container has the costs store the vehicle level needs")
        f.navigator.apply(.vehicle, tripID: id)
        #expect(f.navigator.path.last == .tripVehicle(id))
        let model = f.models.buildModel(for: id)
        #expect(model.isOpen, "the vehicle level is a level of the open trip")
        #expect(await roadsArrive(model))
    }

    @Test func aStopsCardAndSummaryKeepTheFetchGoingToo() async throws {
        let (f, id) = try canyon()
        f.navigator.apply(.trip, detent: .large, tripID: id)
        let model = f.models.buildModel(for: id)
        #expect(model.isOpen)
        let stop = try #require(model.stops.first, "the trip has stops").id
        f.navigator.showStop(trip: id, stop: stop)
        #expect(model.isOpen, "a stop's card over the trip")
        f.navigator.openSummary(trip: id)
        #expect(model.isOpen, "Summary over the trip")
    }

    /// The model is the trip's for as long as the trip is on the path, and no longer.
    @Test func closingTheTripClosesTheFetchAndAnotherTripOpensItsOwn() async throws {
        let (f, id) = try canyon()
        f.navigator.apply(.trip, detent: .small, tripID: id)
        let model = f.models.buildModel(for: id)
        #expect(model.isOpen)
        f.navigator.closeTrip()
        #expect(!model.isOpen, "the trip left the path")
        f.navigator.showTrip(id)
        #expect(f.models.buildModel(for: id).isOpen, "opened again from the library: the fetch starts again")
    }

    /// Back from the trip (the phone's way out of it) closes it as well.
    @Test func backOutOfTheTripClosesTheFetch() async throws {
        let (f, id) = try canyon()
        f.navigator.apply(.trip, detent: .medium, tripID: id)
        let model = f.models.buildModel(for: id)
        #expect(model.isOpen)
        f.navigator.back()
        #expect(f.navigator.path.isEmpty && !model.isOpen)
    }
}
