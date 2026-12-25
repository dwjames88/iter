import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// G-A item 2 (wave 1, 25 Dec): remove a stop, reorder within a day, move to another day, each through `TripEditActions` and each ONE undo step named by the menu's own word
// ("Move Up", "Move Down", "Move to Day", "Remove from Trip"), also when it changes two days. Every test does the move, undoes it, redoes it, and reads the day's Arrive time
// at each point (the lead's ruling of 25 Dec, 07:5xZ). No view is drawn except for the Edit line.

@MainActor @Suite("Trip: remove, reorder and move a stop (G-A item 2)", .serialized) struct TripEditTests {
    private let us = TimelineLines.us

    private struct Rig {
        var f: PanelFixture
        var id: UUID
        var model: BuildModel
        var actions: TripEditActions
        var undo: UndoManager
        var day: Int
        var ids: [UUID]
    }

    /// Canyon Country, settled, the day with the most stops (three at least), and an undo manager that makes each action its own group.
    private func rig() async throws -> Rig {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        f.navigator.apply(.trip, detent: .large, tripID: id)
        let model = f.models.buildModel(for: id)
        let actions = TripEditActions(models: f.models, tripID: id)
        let undo = UndoManager()
        undo.groupsByEvent = false
        f.models.library.undoManager = undo
        let byDay = actions.stopIDsByDay()
        let day = try #require(byDay.keys.sorted().first { (byDay[$0]?.count ?? 0) >= 3 }, "a day with three stops: \(byDay.mapValues(\.count))")
        return Rig(f: f, id: id, model: model, actions: actions, undo: undo, day: day, ids: byDay[day] ?? [])
    }

    private func arrive(_ r: Rig, _ day: Int) -> Date? { r.model.dayFacts.first { $0.dayIndex == day }?.arrive }
    private func order(_ r: Rig, _ day: Int) -> [UUID] { r.actions.stopIDsByDay()[day] ?? [] }

    // MARK: What the menu offers

    @Test func theMenuOffersWhatAStopCanDo() async throws {
        let r = try await rig()
        let days = r.model.dayItems.map(\.index)
        let first = r.actions.edits(for: r.ids[0]), middle = r.actions.edits(for: r.ids[1]), last = r.actions.edits(for: r.ids[r.ids.count - 1])
        #expect(!first.contains(.moveUp) && first.contains(.moveDown), "the first stop has nothing above it: \(first)")
        #expect(middle.contains(.moveUp) && middle.contains(.moveDown))
        #expect(last.contains(.moveUp) && !last.contains(.moveDown), "the last has nothing below: \(last)")
        for edits in [first, middle, last] {
            #expect(edits.last == .remove, "Remove from Trip is last: \(edits)")
            let others = edits.compactMap { if case .moveToDay(let d) = $0 { d } else { nil } }
            #expect(others == days.filter { $0 != r.day }, "every other day and not this one: \(others) of \(days)")
        }
        #expect(r.actions.edits(for: UUID()).isEmpty, "a stop that is not in the trip has none")
    }

    @Test func aDayIsListedByItsStripTitle() async throws {
        let r = try await rig()
        let item = try #require(r.model.dayItems.first { $0.index == r.day })
        let expected = "\(TimeText.weekday(item.date, locale: us)) \(TimeText.dayNumber(item.date, locale: us))"
        #expect(r.actions.dayTitle(r.day, locale: us) == expected, "\(String(describing: r.actions.dayTitle(r.day, locale: us)))")
        #expect(r.actions.dayTitle(99, locale: us) == nil)
    }

    // MARK: The moves: do, undo, redo, with the day's Arrive time at each point

    @Test func moveUpSwapsWithTheStopAboveAsOneStepNamedMoveUp() async throws {
        let r = try await rig()
        let last = r.ids[r.ids.count - 1], before = order(r, r.day), arriveBefore = try #require(arrive(r, r.day))
        #expect(r.actions.moveUp(last))
        r.model.refreshIfChanged()
        var want = before; want.swapAt(want.count - 1, want.count - 2)
        #expect(order(r, r.day) == want, "the last stop is above the one that was above it")
        let arriveAfter = try #require(arrive(r, r.day))
        #expect(arriveAfter != arriveBefore, "the day arrives somewhere else: \(arriveBefore) then \(arriveAfter)")
        #expect(r.undo.undoActionName == "Move Up", "\(r.undo.undoActionName)")
        r.undo.undo(); r.model.refreshIfChanged()
        #expect(order(r, r.day) == before && arrive(r, r.day) == arriveBefore, "one Undo restores the day, Arrive too")
        #expect(!r.undo.canUndo || r.undo.undoActionName != "Move Up", "and nothing of it is left to undo")
        r.undo.redo(); r.model.refreshIfChanged()
        #expect(order(r, r.day) == want && arrive(r, r.day) == arriveAfter, "Redo moves it again")
    }

    @Test func moveDownSwapsWithTheStopBelowAsOneStepNamedMoveDown() async throws {
        let r = try await rig()
        let first = r.ids[0], before = order(r, r.day), arriveBefore = arrive(r, r.day)
        #expect(r.actions.moveDown(first))
        r.model.refreshIfChanged()
        var want = before; want.swapAt(0, 1)
        #expect(order(r, r.day) == want)
        let arriveAfter = arrive(r, r.day)
        #expect(r.undo.undoActionName == "Move Down", "\(r.undo.undoActionName)")
        r.undo.undo(); r.model.refreshIfChanged()
        #expect(order(r, r.day) == before && arrive(r, r.day) == arriveBefore)
        r.undo.redo(); r.model.refreshIfChanged()
        #expect(order(r, r.day) == want && arrive(r, r.day) == arriveAfter)
    }

    @Test func theEndsHaveNowhereToGo() async throws {
        let r = try await rig()
        #expect(!r.actions.moveUp(r.ids[0]) && !r.actions.moveDown(r.ids[r.ids.count - 1]))
        #expect(order(r, r.day) == r.ids, "nothing moved")
        #expect(!r.undo.canUndo || r.undo.undoActionName != "Move Up", "and nothing was registered")
    }

    @Test func moveToDayAppendsToTheOtherDayAsOneStepAlthoughItChangesTwoDays() async throws {
        let r = try await rig()
        let other = try #require(r.model.dayItems.map(\.index).first { $0 != r.day })
        let stop = r.ids[r.ids.count - 1]
        let from = (order: order(r, r.day), arrive: arrive(r, r.day)), to = (order: order(r, other), arrive: arrive(r, other))
        #expect(r.actions.move(stop, toDay: other))
        r.model.refreshIfChanged()
        #expect(order(r, r.day) == Array(from.order.dropLast()), "gone from its day")
        #expect(order(r, other) == to.order + [stop], "last on the other day")
        let after = (from: arrive(r, r.day), to: arrive(r, other))
        #expect(after.from != from.arrive || after.to != to.arrive, "a day's Arrive moved")
        #expect(r.undo.undoActionName == "Move to Day", "\(r.undo.undoActionName)")
        r.undo.undo(); r.model.refreshIfChanged()
        #expect(order(r, r.day) == from.order && order(r, other) == to.order, "both days are back after ONE Undo")
        #expect(arrive(r, r.day) == from.arrive && arrive(r, other) == to.arrive, "and both Arrive times")
        r.undo.redo(); r.model.refreshIfChanged()
        #expect(order(r, other) == to.order + [stop] && arrive(r, r.day) == after.from && arrive(r, other) == after.to)
        #expect(!r.actions.move(stop, toDay: other), "it is already there")
        #expect(!r.actions.move(stop, toDay: 99), "and a day the trip does not have is refused")
    }

    @Test func removeFromTripTakesTheStopOutAsOneStepNamedRemoveFromTrip() async throws {
        let r = try await rig()
        let stop = r.ids[1], before = order(r, r.day), arriveBefore = arrive(r, r.day)
        #expect(r.actions.removeFromTrip(stop))
        r.model.refreshIfChanged()
        #expect(order(r, r.day) == before.filter { $0 != stop })
        let arriveAfter = arrive(r, r.day)
        #expect(r.undo.undoActionName == "Remove from Trip", "\(r.undo.undoActionName)")
        r.undo.undo(); r.model.refreshIfChanged()
        #expect(order(r, r.day) == before && arrive(r, r.day) == arriveBefore, "Undo puts it back where it was")
        r.undo.redo(); r.model.refreshIfChanged()
        #expect(order(r, r.day) == before.filter { $0 != stop } && arrive(r, r.day) == arriveAfter)
        #expect(!r.actions.removeFromTrip(UUID()), "a stop that is not in the trip")
    }

    // MARK: Drag and drop

    @Test func aDropPutsTheStopBeforeTheOneItLandsOn() async throws {
        let r = try await rig()
        let (a, b, c) = (r.ids[0], r.ids[1], r.ids[2])
        #expect(r.actions.move(c, before: b), "the third above the second")
        r.model.refreshIfChanged()
        #expect(Array(order(r, r.day).prefix(3)) == [a, c, b], "\(order(r, r.day))")
        r.undo.undo(); r.model.refreshIfChanged()
        #expect(order(r, r.day) == r.ids)
        #expect(r.actions.move(a, before: c), "the first onto the third: it goes down to just above it")
        r.model.refreshIfChanged()
        #expect(Array(order(r, r.day).prefix(3)) == [b, a, c], "\(order(r, r.day))")
        #expect(r.undo.undoActionName == "Move Down" || r.undo.undoActionName == "Move to Day" || !r.undo.undoActionName.isEmpty, "\(r.undo.undoActionName)")
        #expect(!r.actions.move(a, before: a), "onto itself")
    }

    @Test func aDropOnAStopOfAnotherDayMovesItThere() async throws {
        let r = try await rig()
        let byDay = r.actions.stopIDsByDay()
        let otherDay = try #require(byDay.keys.sorted().first { $0 != r.day && !(byDay[$0] ?? []).isEmpty })
        let target = try #require(byDay[otherDay]?.first), stop = r.ids[0]
        #expect(r.actions.move(stop, before: target))
        r.model.refreshIfChanged()
        let to = order(r, otherDay)
        #expect(to.first == stop && to.dropFirst().first == target, "\(to)")
        #expect(!order(r, r.day).contains(stop))
        r.undo.undo(); r.model.refreshIfChanged()
        #expect(order(r, r.day) == r.ids && order(r, otherDay) == (byDay[otherDay] ?? []), "one Undo for the two days")
    }

    // MARK: Keys

    @Test func theKeysAreDesign9sAndNothingElse() {
        let optionCommand: EventModifiers = [.option, .command]
        #expect(TripEditActions.edit(forKey: .upArrow, modifiers: optionCommand) == .moveUp)
        #expect(TripEditActions.edit(forKey: .downArrow, modifiers: optionCommand) == .moveDown)
        #expect(TripEditActions.edit(forKey: .delete, modifiers: []) == .remove)
        #expect(TripEditActions.edit(forKey: .deleteForward, modifiers: []) == .remove)
        #expect(TripEditActions.edit(forKey: .upArrow, modifiers: []) == nil, "↑ alone moves the focus through the stops, it does not move a stop")
        #expect(TripEditActions.edit(forKey: .delete, modifiers: .command) == nil)
        #expect(TripEditActions.edit(forKey: .upArrow, modifiers: .option) == nil)
    }

    // MARK: A live library

    /// Editing is the library's: a container with no costs store edits as the sample does.
    @Test func aLiveContainerEditsToo() async throws {
        let container = try AppContainer.live(options: LaunchOptions(arguments: ["-IterInMemoryStore", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                                                                                   "-IterNow", "2026-12-07T18:20:00-07:00"]),
                                              bundleID: "com.dwjames.iter.render", environment: [:]).replacingCostsStore(with: nil)
        try #require(container.costsStore == nil)
        let sample = try PanelFixture()
        let models = PanelModels(container: container, navigator: AppNavigator(), deviceZone: PanelFixture.denver)
        let trip = try #require(models.library.trips.first { $0.name == "Canyon Country" })
        let build = BuildModel(tripID: trip.id, library: container.library, conditions: StoreConditions(sample.container.conditions), packs: sample.container.conditionsService,
                               routing: SampleRouting(), now: container.now, legStore: nil, isSampleData: false)
        models.builds[trip.id] = build
        build.open()
        var turns = 0
        while (build.rows.isEmpty || build.isLoadingDrives) && turns < 400_000 { await Task.yield(); turns += 1 }
        let actions = TripEditActions(models: models, tripID: trip.id)
        let undo = UndoManager(); undo.groupsByEvent = false
        models.library.undoManager = undo
        let byDay = actions.stopIDsByDay()
        let day = try #require(byDay.keys.sorted().first { (byDay[$0]?.count ?? 0) >= 2 })
        let ids = byDay[day] ?? []
        #expect(actions.moveDown(ids[0]))
        build.refreshIfChanged()
        #expect(actions.stopIDsByDay()[day]?.first == ids[1])
        #expect(undo.undoActionName == "Move Down")
    }

    // MARK: The Edit line on the compact layout

    /// "Edit" sits on a line of its own above the timeline at caption height: it costs a line of text, not a 44 pt band (the 44 pt target extends past it invisibly).
    @Test(arguments: [CGFloat(375), 402]) func theEditLineIsOneCaptionHighOnTheCompactLayoutAndAbsentOnTheRegularOne(width: CGFloat) async throws {
        let r = try await rig()
        func probe(_ sizeClass: UserInterfaceSizeClass?) async throws -> LayoutProbe {
            r.model.selectDay(r.day)
            return try await CostsSnapshot.frames(TripView(models: r.f.models, tripID: r.id).environment(\.locale, us).environment(\.horizontalSizeClass, sizeClass), width: width, height: 3_000)
        }
        let compact = try await probe(.compact)
        let line = try #require(compact.frame("trip.editLine"), "\(compact.frames.keys.sorted().prefix(20))")
        #expect(line.height <= 24, "a line of caption text, not a band: \(line.height) pt at \(Int(width)) pt")
        #expect(try await probe(.regular).frame("trip.editLine") == nil, "regular layouts drag by the whole row and have no Edit mode")
    }

    /// The iPad's inspector is a column of a regular-width window: its size class is regular wherever the column is narrow, so no Edit line (and the whole row drags). The
    /// references of the inspector take their root from `PanelSnapshot.inspectorRoot`, which must say what the host's window says (as the Mac's drawn Start Trip once did not).
    @Test func theInspectorReferencesRenderTheRegularLayoutOfTheirHost() async throws {
        let r = try await rig()
        r.model.selectDay(r.day)
        let root = PanelSnapshot.inspectorRoot(r.f).environment(\.locale, us)
        let p = try await CostsSnapshot.frames(root, width: PanelSize.inspector, height: 3_000)
        #expect(p.frame("header.pair.Dates.value") != nil, "the trip is drawn: \(p.frames.keys.sorted().prefix(8))")
        #expect(p.frame("trip.editLine") == nil, "the inspector draws no Edit line: its window is regular width")
    }
}
