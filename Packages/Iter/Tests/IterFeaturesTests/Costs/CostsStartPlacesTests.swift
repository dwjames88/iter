import Foundation
import Testing
import IterModel
@testable import IterFeatures

/// The trip builder's start place list and Trip Settings' Start place row come from one function, in one order.
@MainActor
@Suite struct CostsStartPlacesTests {
    @Test func theTripBuilderAndTripSettingsListTheSameStartPlaces() throws {
        // The Canyon Country sample, with a lodging added on day 1 and an own place saved, so the order has something to keep.
        let h = try BuildHarness()
        let model = h.model()
        let hotel = Place(name: "Page Inn", coordinate: Coordinate(latitude: 36.91, longitude: -111.46),
                          timeZoneIdentifier: "America/Phoenix", category: .landscape, origin: .user)
        _ = model.addStop(hotel, day: 0, kind: .lodging)
        _ = h.ownPlace()
        model.setStartPlace(nil)
        let store = InMemoryCostsStore(now: { testNow })
        let en = Locale(identifier: "en_US")
        let costs = TripCostsModel(tripID: h.trip.id, store: store, regional: .off, now: { testNow }, timeZone: .gmt, locale: en, unit: .miles)
        let made = TripSettingsModel(tripID: h.trip.id, library: h.library, store: store, costs: costs, now: { testNow }, timeZone: .gmt,
                                     locale: en)
        let settings = try #require(made)
        let builder = model.startPlaceCandidates().map { TripSettingsValues.Folder(id: $0.id, name: $0.name) }
        let sheet = settings.values.startPlaces
        #expect(builder.first?.name == "Page Inn" && builder.contains { $0.name == "Home Base" })
        #expect(sheet.first == TripSettingsValues.Folder(id: nil, name: "None: the first stop"))
        #expect(Array(sheet.dropFirst()) == builder)
    }
}
