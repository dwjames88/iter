import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// Found by real taps (25 Dec, flow 7d): typing coordinates into search shows "Drop a pin at …", and pressing it made the place (an "Add Place" Undo toast came) but opened no card.
// The old shells showed whatever card `FindModel` selected; the new shell's panel shows a level only when the navigator is told, and every other row of the list says
// `navigator.showPlace` after it has chosen the place. This row's action now does the same.

@MainActor @Suite("Search: the Drop a pin row", .serialized) struct DropAPinRowTests {
    private let here = Coordinate(latitude: 38.5733, longitude: -109.5498)

    @Test func typedCoordinatesOfferTheRowAndPressingItOpensTheNewSpotsCard() async throws {
        let f = try PanelFixture()
        f.models.find.text = "38.5733, -109.5498"
        let offered = try #require(f.models.find.suggestions.coordinate, "the text parses as a coordinate: the row is offered")
        let dropped = await SuggestionsView.dropPin(at: offered, models: f.models)
        let id = try #require(dropped, "the spot is made")
        let place = try #require(f.models.library.place(id: id))
        #expect(place.origin == .user, "an own spot")
        #expect(abs(place.coordinate.latitude - here.latitude) < 0.0001 && abs(place.coordinate.longitude - here.longitude) < 0.0001)
        #expect(f.navigator.top == .place(id), "the panel is on the new spot's card: \(f.navigator.path)")
        #expect(f.models.find.card?.place.id == id, "the card is the spot's")
        let actions = PlaceActions(models: f.models, placeID: id)
        #expect(actions.isOwnSpot && actions.canEdit, "so Edit Place and Delete Place are on its More menu")
        #expect(PlaceActions.moreItems(canEdit: actions.canEdit, isOwn: actions.isOwnSpot).contains(.deletePlace))
    }

    /// Back from the card returns to the search that dropped it, and Delete Place on the card leaves it: the dropped spot is deletable by the person who dropped it.
    @Test func theNewSpotsCardLeavesAndTheSpotCanBeDeleted() async throws {
        let f = try PanelFixture()
        f.models.find.text = "38.5733, -109.5498"
        let offered = try #require(f.models.find.suggestions.coordinate)
        let dropped = await SuggestionsView.dropPin(at: offered, models: f.models)
        let id = try #require(dropped)
        // The window's undo manager is on for the Delete only (a drop registers through the event loop's own group, which a test has none of).
        let undo = UndoManager()
        undo.groupsByEvent = false
        f.models.library.undoManager = undo
        let card = try #require(f.models.find.card)
        PlaceCardView.deletePlace(card, stop: nil, models: f.models)
        #expect(f.models.library.place(id: id) == nil, "deleted")
        #expect(f.navigator.top != .place(id), "the card is gone: \(f.navigator.path)")
        #expect(undo.undoActionName == "Delete Place")
    }

    /// Text that is not a coordinate offers no row, so there is nothing to press.
    @Test func textThatIsNotACoordinateOffersNoRow() throws {
        let f = try PanelFixture()
        f.models.find.text = "Mesa"
        #expect(f.models.find.suggestions.coordinate == nil)
    }
}
