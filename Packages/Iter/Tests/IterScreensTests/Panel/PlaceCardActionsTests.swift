import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// G-A item 4 (wave 1, 25 Dec): the place card's actions. More holds Share, Edit Place, Copy Coordinates and, for a place the person made, Delete Place last in the destructive
// role with a confirmation that says how many trips lose the place. Move Pin, Look Around and More from Apple Maps are cut until phase 3 builds them. The bar's Share circle
// shares the open card's link on a place and a stop, and the trip's bar draws one only where the host says what it does. The words are the lead's rulings of 25 Dec.

@MainActor @Suite("Place card: the More menu, Delete Place and Share (G-A item 4)", .serialized) struct PlaceCardActionsTests {
    private let us = TimelineLines.us
    typealias Words = PlaceActions.Words

    // MARK: The menu

    @Test func theMenuIsShareEditPlaceCopyCoordinatesAndForAPlaceThePersonMadeDeleteLast() {
        typealias A = PlaceActions
        #expect(A.moreItems(canEdit: true, isOwn: true) == [.share, .editPlace, .copyCoordinates, .deletePlace], "an own spot has all four, Delete Place last")
        #expect(A.moreItems(canEdit: true, isOwn: false) == [.share, .editPlace, .copyCoordinates], "a saved catalogue place is edited and never deleted")
        #expect(A.moreItems(canEdit: false, isOwn: false) == [.share, .copyCoordinates], "a place of a search is neither edited nor deleted")
        #expect(!A.moreItems(canEdit: true, isOwn: true).contains { "\($0)".lowercased().contains("pin") || "\($0)".lowercased().contains("look") || "\($0)".lowercased().contains("apple") }, "the cut ones are not there")
    }

    @Test func theWordsAreTheRulings() {
        #expect(Words.share == "Share" && Words.editPlace == "Edit Place" && Words.copyCoordinates == "Copy Coordinates" && Words.deletePlace == "Delete Place")
        #expect(Words.deleteTitle("Rock Spot") == "Delete “Rock Spot”?")
        #expect(Words.deleteMessage(trips: 0, locale: us) == nil, "no trip uses it: no message at all")
        #expect(Words.deleteMessage(trips: 1, locale: us) == "This also removes it from 1 trip.")
        #expect(Words.deleteMessage(trips: 3, locale: us) == "This also removes it from 3 trips.")
    }

    @Test func theCardsMoreMenuDoesNotOfferWhatPhaseThreeBuilds() throws {
        let text = try String(contentsOf: Self.source("PlaceCardView.swift"), encoding: .utf8)
        #expect(!text.contains("localized: \"More from Apple Maps\"") && !text.contains("localized: \"Move Pin\"") && !text.contains("localized: \"Look Around\""), "no cut item is drawn in the card's menu")
    }

    private static func source(_ name: String) -> URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { url = url.deletingLastPathComponent() }
        return url.appending(path: "Sources/IterScreens/Panel/\(name)")
    }

    // MARK: Edit Place

    @Test func editPlaceAsksTheNavigatorForTheEditorAndOnlyForAPlaceOfTheLibrary() throws {
        let f = try PanelFixture()
        let mesa = try #require(f.mesaArch).id
        let actions = PlaceActions(models: f.models, placeID: mesa)
        #expect(actions.canEdit, "a saved place can be edited")
        actions.editPlace()
        #expect(f.navigator.panelSheet == .placeEditor(place: mesa), "\(String(describing: f.navigator.panelSheet))")
        #expect(!PlaceActions(models: f.models, placeID: UUID()).canEdit, "a place that is not in the library has no editor")
    }

    // MARK: Delete Place

    private struct Snap: Equatable {
        var order: [Int: [UUID]]
        var arrive: [Int: Date?]
        var leaves: [UUID: Date?]
    }

    private func snap(_ f: PanelFixture, _ trip: UUID) -> Snap {
        let model = f.models.buildModel(for: trip)
        model.refreshIfChanged()
        let order = TripEditActions(models: f.models, tripID: trip).stopIDsByDay()
        return Snap(order: order, arrive: Dictionary(uniqueKeysWithValues: model.dayFacts.map { ($0.dayIndex, $0.arrive) }),
                    leaves: Dictionary(uniqueKeysWithValues: model.rows.compactMap(\.drive).map { ($0.toStopID, $0.leaveBy) }))
    }

    private func settled(_ f: PanelFixture, _ trip: UUID) async -> Bool {
        let model = f.models.buildModel(for: trip)
        model.open()
        return await PanelFixture.wait(.seconds(60)) { !model.rows.isEmpty && !model.isLoadingDrives && model.rows.allSatisfy { $0.drive.map { $0.state == .ready } ?? true } }
    }

    private func settledBoth(_ f: PanelFixture, _ a: UUID, _ b: UUID) async -> Bool {
        let first = await settled(f, a), second = await settled(f, b)
        return first && second
    }

    @Test func deletingAPlaceThePersonMadeTakesItOutOfEveryTripAndOneUndoBringsItBackWhereItWas() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let canyon = try #require(f.canyonCountry).id
        let other = try #require(f.models.library.trips.first { $0.id != canyon && $0.dayCount >= 1 }).id
        #expect(await settled(f, other))
        let undo = UndoManager()
        undo.groupsByEvent = false
        f.models.library.undoManager = undo
        // A place the person made, used by two trips: in the middle of a day of one, at the end of a day of the other.
        let spot = f.models.library.createPlace(name: "Rock Spot", coordinate: Coordinate(latitude: 38.62, longitude: -109.57), timeZoneIdentifier: "America/Denver")
        let canyonActions = TripEditActions(models: f.models, tripID: canyon)
        let day = try #require(canyonActions.stopIDsByDay().sorted { $0.key < $1.key }.first { $0.value.count >= 3 }).key
        let stopA = try #require(f.models.library.addStop(placeID: spot, toTrip: canyon, day: day))
        f.models.buildModel(for: canyon).refreshIfChanged()
        #expect(canyonActions.moveUp(stopA), "in the middle of its day")
        _ = try #require(f.models.library.addStop(placeID: spot, toTrip: other, day: 0))
        #expect(await settledBoth(f, canyon, other))
        undo.removeAllActions()

        let actions = PlaceActions(models: f.models, placeID: spot)
        #expect(actions.tripsUsing() == 2, "\(actions.tripsUsing())")
        let before = (canyon: snap(f, canyon), other: snap(f, other))
        #expect(before.canyon.order.values.contains { $0.contains(stopA) })

        #expect(actions.deleteOwnSpot())
        #expect(f.models.library.place(id: spot) == nil, "the place is gone")
        #expect(actions.tripsUsing() == 0)
        let gone = (canyon: snap(f, canyon), other: snap(f, other))
        #expect(gone.canyon.order.values.allSatisfy { !$0.contains(stopA) } && gone.canyon != before.canyon && gone.other != before.other, "no trip has the stop")
        #expect(undo.undoActionName == "Delete Place", "\(undo.undoActionName)")

        undo.undo()
        #expect(await settledBoth(f, canyon, other))
        #expect(f.models.library.place(id: spot) != nil, "the place is back")
        let back = (canyon: snap(f, canyon), other: snap(f, other))
        #expect(back.canyon.order == before.canyon.order && back.other.order == before.other.order, "every stop is back where it stood")
        #expect(back.canyon.arrive == before.canyon.arrive && back.other.arrive == before.other.arrive, "and every day arrives when it did")
        #expect(back.canyon.leaves == before.canyon.leaves && back.other.leaves == before.other.leaves, "and every drive leaves when it did")
        #expect(!undo.canUndo || undo.undoActionName != "Delete Place", "one Undo was all it took")

        undo.redo()
        #expect(await settledBoth(f, canyon, other))
        #expect(f.models.library.place(id: spot) == nil && snap(f, canyon) == gone.canyon && snap(f, other) == gone.other, "Redo deletes it again")
    }

    @Test func aPlaceThePersonDidNotMakeIsNeverDeleted() throws {
        let f = try PanelFixture()
        let mesa = try #require(f.mesaArch).id
        let actions = PlaceActions(models: f.models, placeID: mesa)
        #expect(!actions.isOwnSpot && !actions.deleteOwnSpot(), "a catalogue place has no Delete")
        #expect(f.models.library.place(id: mesa) != nil)
        let spot = f.models.library.createPlace(name: "Rock Spot", coordinate: Coordinate(latitude: 38.62, longitude: -109.57), timeZoneIdentifier: "America/Denver")
        #expect(PlaceActions(models: f.models, placeID: spot).isOwnSpot, "origin 'Added by you' is what decides")
        #expect(f.models.library.place(id: spot)?.origin == .user)
        #expect(f.models.library.place(id: mesa)?.origin != .user)
    }

    // MARK: The bar's Share

    private func probe(_ level: PanelRoute, models: PanelModels, closesTrip: Bool = false, tripShare: (@MainActor (UUID) -> Void)? = nil) async throws -> LayoutProbe {
        try await CostsSnapshot.frames(PanelRoot(models: models, level: level, presentation: .sheet, showsBars: true, closesTrip: closesTrip)
            .environment(\.panelTripShare, tripShare).environment(\.locale, us), width: 402, height: 700)
    }

    @Test func aPlacesAndAStopsBarSharesTheOpenCardAndTheTripsHasNoShareUntilTheHostSuppliesOne() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let trip = try #require(f.canyonCountry).id
        let model = f.models.buildModel(for: trip)
        let stop = try #require(model.stops.first)
        f.models.openPlace(try #require(f.mesaArch).id)
        #expect(f.models.find.card != nil)
        let place = try await probe(.place(try #require(f.mesaArch).id), models: f.models)
        #expect(place.frame("bar.share") != nil && place.frame("bar.share.disabled") == nil, "a share of the open card's link: \(place.names(withPrefix: "bar."))")
        f.models.openStop(trip: trip, stop: stop.id)
        let stopBar = try await probe(.stop(trip: trip, stop: stop.id), models: f.models)
        #expect(stopBar.frame("bar.share") != nil, "\(stopBar.names(withPrefix: "bar."))")
        // The trip's bar: nothing by default, the circle when the host says what it does, and never in the inspector, whose toolbar has Share.
        let none = try await probe(.trip(trip), models: f.models)
        #expect(none.frame("bar.tripShare") == nil && none.frame("bar.share") == nil, "no dead circle on the trip: \(none.names(withPrefix: "bar."))")
        let supplied = try await probe(.trip(trip), models: f.models, tripShare: { _ in })
        #expect(supplied.frame("bar.tripShare") != nil, "\(supplied.names(withPrefix: "bar."))")
        let inspector = try await probe(.trip(trip), models: f.models, closesTrip: true, tripShare: { _ in })
        #expect(inspector.frame("bar.tripShare") == nil, "the inspector's trip has its Share in the window's toolbar")
    }
}
