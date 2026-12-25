import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// G-A item 1 (wave 1, 25 Dec): Add Stop. The row at the end of a day opens the saved places and a Search… row (DESIGN 2.5): a pushed page on the compact layout, a popover
// over the row on the regular ones, one shared view. A saved place joins the day as one undo step; a searched place joins through the card's Add to Trip. Every move is a
// `TripEditActions` value or a navigator call, so each is run here without drawing; the page's own rows are read from frames.

@MainActor @Suite("Add Stop: the page, the row and the moves (G-A item 1)", .serialized) struct AddStopTests {
    private let us = TimelineLines.us

    private func canyon() async throws -> (f: PanelFixture, id: UUID, model: BuildModel, actions: TripEditActions) {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        f.navigator.apply(.trip, detent: .large, tripID: id)
        return (f, id, f.models.buildModel(for: id), TripEditActions(models: f.models, tripID: id))
    }

    private func settled(_ model: BuildModel) async -> Bool {
        await PanelFixture.wait(.seconds(60)) { !model.rows.isEmpty && !model.isLoadingDrives && model.rows.allSatisfy { $0.drive.map { $0.state == .ready } ?? true } }
    }

    // MARK: The level

    @Test func theNavigatorOpensTheAddStopLevelOverTheTrip() throws {
        let f = try PanelFixture()
        let id = try #require(f.canyonCountry).id
        f.navigator.apply(.trip, detent: .large, tripID: id)
        f.navigator.openAddStop(trip: id, day: 1)
        let level = PanelRoute.addStop(trip: id, day: 1)
        #expect(f.navigator.path == [.trip(id), level], "\(f.navigator.path)")
        #expect(f.navigator.split.inspector == [level] && f.navigator.split.sidebar.isEmpty, "a level of the trip's own stack")
        #expect(PanelScreen(root: .home, top: f.navigator.top) == .addStop(trip: id, day: 1))
        #expect(PanelScreen.addStop(trip: id, day: 1).barLeading(canGoBack: true, closesTrip: true) == .back, "Back, never Close")
        f.navigator.openAddStop(trip: id, day: 2)
        #expect(f.navigator.path == [.trip(id), .addStop(trip: id, day: 2)], "asked again it is the one level, for the new day")
        f.navigator.back(from: .addStop(trip: id, day: 2))
        #expect(f.navigator.path == [.trip(id)])
    }

    /// Editing is the library's, not the costs store's: a live library gets it.
    @Test func theLevelOpensWithNoCostsStoreToo() {
        let nav = AppNavigator()
        #expect(!nav.hasCostsStore)
        let trip = UUID()
        nav.openAddStop(trip: trip, day: 0)
        #expect(nav.path == [.trip(trip), .addStop(trip: trip, day: 0)], "\(nav.path)")
    }

    @Test func thePageHasItsBarTitle() throws {
        let f = try PanelFixture()
        #expect(f.models.levelTitle(for: .addStop(trip: UUID(), day: 0)) == "Add Stop")
    }

    // MARK: The row's presentation

    @Test func theSizeClassChoosesThePresentation() {
        #expect(AddStopPresentation.forSizeClass(.compact) == .page)
        #expect(AddStopPresentation.forSizeClass(.regular) == .popover)
        #expect(AddStopPresentation.forSizeClass(nil) == .popover, "the Mac reports none")
    }

    @Test func theRowPushesThePageOnTheCompactLayoutAndLeavesThePopoverToItsRow() async throws {
        let (f, id, _, actions) = try await canyon()
        #expect(actions.beginAddStop(day: 1, sizeClass: .regular) == .popover)
        #expect(f.navigator.path == [.trip(id)], "a popover pushes nothing")
        #expect(actions.beginAddStop(day: 1, sizeClass: .compact) == .page)
        #expect(f.navigator.path == [.trip(id), .addStop(trip: id, day: 1)])
    }

    // MARK: The move

    @Test func aSavedPlaceJoinsTheDayAsTheLastStopWithADriveToIt() async throws {
        let (f, id, model, actions) = try await canyon()
        let day = try #require(model.dayFacts.first { $0.arrive != nil }).dayIndex
        let place = try #require(model.addStopList(forDay: day).candidates.first { !$0.isOnDay }, "a saved place the day does not have").place
        let before = (stops: model.stops.count, drives: model.rows.filter { $0.drive != nil }.count)
        let added = try #require(actions.addStop(place, day: day), "the stop's id")
        model.refreshIfChanged()
        #expect(model.stops.count == before.stops + 1)
        let stop = try #require(model.stops.first { $0.id == added })
        #expect(stop.name == place.name)
        let dayRows = model.rows.filter { $0.day == day }
        let last = try #require(dayRows.compactMap { row -> BuildStop? in if case .stop(let s) = row.kind { s } else { nil } }.last)
        #expect(last.id == added, "appended at the day's end")
        #expect(await settled(model))
        #expect(model.rows.filter { $0.drive != nil }.count == before.drives + 1, "a drive to it")
        _ = (f, id)
    }

    @Test func addingIsOneUndoStepNamedAddStop() async throws {
        let (f, _, model, actions) = try await canyon()
        let undo = UndoManager()
        f.models.library.undoManager = undo
        let day = try #require(model.dayFacts.first { $0.arrive != nil }).dayIndex
        let place = try #require(model.addStopList(forDay: day).candidates.first { !$0.isOnDay }).place
        let count = model.stops.count
        let added = try #require(actions.addStop(place, day: day))
        model.refreshIfChanged()
        #expect(undo.canUndo && undo.undoActionName == "Add Stop", "\(undo.undoActionName)")
        undo.undo()
        model.refreshIfChanged()
        #expect(model.stops.count == count && !model.stops.contains { $0.id == added }, "undo takes it out")
        undo.redo()
        model.refreshIfChanged()
        #expect(model.stops.contains { $0.id == added }, "redo puts it back")
    }

    /// Adding from the pushed page goes back to the trip; from the popover nothing is popped.
    @Test func addingFromThePageGoesBackToTheTrip() async throws {
        let (f, id, model, actions) = try await canyon()
        let day = try #require(model.dayFacts.first { $0.arrive != nil }).dayIndex
        let place = try #require(model.addStopList(forDay: day).candidates.first { !$0.isOnDay }).place
        f.navigator.openAddStop(trip: id, day: day)
        #expect(actions.add(place, day: day, from: .page) != nil)
        #expect(f.navigator.path == [.trip(id)], "the page is gone, the trip is in view")
        f.navigator.openAddStop(trip: id, day: day)
        let other = try #require(model.addStopList(forDay: day).candidates.first { !$0.isOnDay }).place
        #expect(actions.add(other, day: day, from: .popover) != nil)
        #expect(f.navigator.path == [.trip(id), .addStop(trip: id, day: day)], "a popover is the row's, not the path's")
    }

    // MARK: The page

    @Test func thePageListsTheSavedPlacesNearestFirstAndASearchRow() async throws {
        let (f, id, model, _) = try await canyon()
        let day = try #require(model.dayFacts.first { $0.arrive != nil }).dayIndex
        let candidates = model.addStopList(forDay: day).candidates
        #expect(candidates.count >= 2)
        let page = AddStopPage(models: f.models, tripID: id, day: day, presentation: .page).environment(\.locale, us)
        let p = try await CostsSnapshot.frames(page, width: 402, height: 1_200)
        #expect(p.frame("addStop.search") != nil, "the Search… row: \(p.frames.keys.sorted().prefix(8))")
        for c in candidates { #expect(p.frame("addStop.row.\(c.id)") != nil, "a row for \(c.place.name)") }
        let search = try #require(p.frame("addStop.search")), first = try #require(p.frame("addStop.row.\(candidates[0].id)"))
        #expect(search.minY < first.minY, "Search… is the first row")
        #expect(p.frame("addStop.noMatches") == nil && p.frame("addStop.empty") == nil)
    }

    @Test func aQueryThatMatchesNothingIsTheSystemsSearchViewWithSearchStillThere() async throws {
        let (f, id, model, _) = try await canyon()
        let day = try #require(model.dayFacts.first { $0.arrive != nil }).dayIndex
        let page = AddStopPage(models: f.models, tripID: id, day: day, presentation: .page, query: "zzqxj").environment(\.locale, us)
        let p = try await CostsSnapshot.frames(page, width: 402, height: 1_200)
        #expect(p.frame("addStop.noMatches") != nil, "\(p.frames.keys.sorted().prefix(8))")
        #expect(p.frame("addStop.search") != nil, "Search… stays reachable so the typed words can be searched on the map")
        #expect(p.names(withPrefix: "addStop.row.").isEmpty)
    }

    @Test func theEmptyStatesAreTheirOwnKinds() {
        #expect(AddStopPage.emptyKind(candidates: 0, query: "") == .noSavedPlaces)
        #expect(AddStopPage.emptyKind(candidates: 0, query: "zz") == .noMatches)
        #expect(AddStopPage.emptyKind(candidates: 3, query: "") == nil)
    }

    /// Search… sends the words typed to the map search and leaves the page; the searched place joins through the card's Add to Trip.
    @Test func searchLeavesThePageAndStartsTheMapSearch() async throws {
        let (f, id, _, actions) = try await canyon()
        f.navigator.openAddStop(trip: id, day: 1)
        actions.searchMap(query: "Kootenai", day: 1, from: .page)
        #expect(!f.navigator.path.contains(.addStop(trip: id, day: 1)), "the page is gone: \(f.navigator.path)")
        #expect(f.navigator.isSearching || f.navigator.path.contains(.results), "the search is up: \(f.navigator.path)")
        #expect(f.find.text == "Kootenai")
    }
}
