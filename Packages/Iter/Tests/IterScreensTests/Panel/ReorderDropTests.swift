import CoreGraphics
import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// Found by real taps and by reading the code (26 Dec, the lead's three defects of a stop's drag on the iPhone): a drop knew only which stop it landed on, so dropping a stop on the one
// directly below it did nothing (a silent no-op) and no stop could be made last by a drop. A drop now knows where it landed: the upper half of a stop's card puts the dragged stop
// BEFORE it (the old rule), the lower half AFTER it. The decision is one small pure function; the move is one undo step named as before. And in the iPhone's Edit mode a hold lifts
// the row, because the rows carry no context menu there.

@MainActor @Suite("Trip: a drop knows which half it landed on", .serialized) struct ReorderDropTests {
    // MARK: The pure decisions

    @Test func theUpperHalfIsBeforeAndTheLowerHalfIsAfter() {
        typealias S = DropSide
        #expect(S.side(atY: 0, height: 100) == .before && S.side(atY: 49.9, height: 100) == .before)
        #expect(S.side(atY: 50, height: 100) == .after && S.side(atY: 99, height: 100) == .after && S.side(atY: 100, height: 100) == .after)
        #expect(S.side(atY: 10, height: 0) == .before, "a card not measured yet keeps today's rule")
        #expect(S.side(atY: -5, height: 100) == .before, "a point above the card is its upper half")
    }

    /// The insertion index counts the day without the stop that moves (`BuildModel.moveStop`); nil is a drop that changes nothing.
    @Test func whereTheStopLandsInTheTargetsDay() {
        typealias A = TripEditActions
        func p(_ day: Int, _ index: Int, _ count: Int) -> A.Position { A.Position(day: day, index: index, count: count) }
        // The same day, three stops (0, 1, 2).
        #expect(A.dropIndex(from: p(0, 0, 3), target: p(0, 1, 3), side: .before) == nil, "just above the stop that is already below it: where it stands")
        #expect(A.dropIndex(from: p(0, 0, 3), target: p(0, 1, 3), side: .after) == 1, "the lower half of the next stop: one place down")
        #expect(A.dropIndex(from: p(0, 0, 3), target: p(0, 2, 3), side: .before) == 1)
        #expect(A.dropIndex(from: p(0, 0, 3), target: p(0, 2, 3), side: .after) == 2, "the lower half of the day's last stop: last")
        #expect(A.dropIndex(from: p(0, 2, 3), target: p(0, 0, 3), side: .before) == 0)
        #expect(A.dropIndex(from: p(0, 2, 3), target: p(0, 0, 3), side: .after) == 1)
        #expect(A.dropIndex(from: p(0, 2, 3), target: p(0, 1, 3), side: .before) == 1)
        #expect(A.dropIndex(from: p(0, 2, 3), target: p(0, 1, 3), side: .after) == nil, "just below the stop that is already above it: where it stands")
        #expect(A.dropIndex(from: p(0, 1, 3), target: p(0, 0, 3), side: .after) == nil, "the second stop on the lower half of the first")
        #expect(A.dropIndex(from: p(0, 1, 3), target: p(0, 1, 3), side: .before) == nil && A.dropIndex(from: p(0, 1, 3), target: p(0, 1, 3), side: .after) == nil, "onto itself")
        // Another day, two stops there (0, 1).
        #expect(A.dropIndex(from: p(0, 1, 3), target: p(1, 0, 2), side: .before) == 0)
        #expect(A.dropIndex(from: p(0, 1, 3), target: p(1, 0, 2), side: .after) == 1)
        #expect(A.dropIndex(from: p(0, 1, 3), target: p(1, 1, 2), side: .before) == 1)
        #expect(A.dropIndex(from: p(0, 1, 3), target: p(1, 1, 2), side: .after) == 2, "the lower half of another day's last stop: the end of that day")
    }

    /// In the iPhone's Edit mode a hold lifts the row: no menu there. Everywhere else the menu stays.
    @Test func anEditingCompactRowHasNoMenuAndEveryOtherRowKeepsIt() {
        typealias V = DayTimelineView
        #expect(!V.offersMenu(isCompact: true, isEditing: true), "the iPhone in Edit mode")
        #expect(V.offersMenu(isCompact: true, isEditing: false), "the iPhone outside Edit mode")
        #expect(V.offersMenu(isCompact: false, isEditing: false), "the Mac and the iPad")
        #expect(V.offersMenu(isCompact: false, isEditing: true), "the Mac and the iPad never edit in this sense")
    }

    // MARK: The moves, through the library, one undo step each

    private struct Rig {
        var f: PanelFixture
        var model: BuildModel
        var actions: TripEditActions
        var undo: UndoManager
        var day: Int
        var ids: [UUID]
    }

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
        return Rig(f: f, model: model, actions: actions, undo: undo, day: day, ids: byDay[day] ?? [])
    }

    private func order(_ r: Rig, _ day: Int) -> [UUID] { r.actions.stopIDsByDay()[day] ?? [] }
    private func arrive(_ r: Rig, _ day: Int) -> Date? { r.model.dayFacts.first { $0.dayIndex == day }?.arrive }

    /// Does the drop, reads the order and the day's Arrive, undoes (all back), redoes (all moved again).
    private func dropAndUndo(_ r: Rig, _ stop: UUID, onto target: UUID, y: CGFloat, expect expected: [UUID], name: String, day: Int? = nil) throws {
        let day = day ?? r.day
        let before = order(r, day), arriveBefore = arrive(r, day)
        #expect(r.actions.move(stop, onto: target, side: DropSide.side(atY: y, height: 100)), "the drop moved it")
        r.model.refreshIfChanged()
        #expect(order(r, day) == expected, "\(order(r, day).map { String($0.uuidString.prefix(4)) }) against \(expected.map { String($0.uuidString.prefix(4)) })")
        let arriveAfter = arrive(r, day)
        #expect(r.undo.undoActionName == name, "\(r.undo.undoActionName)")
        r.undo.undo(); r.model.refreshIfChanged()
        #expect(order(r, day) == before && arrive(r, day) == arriveBefore, "one Undo puts it and the day's Arrive back")
        r.undo.redo(); r.model.refreshIfChanged()
        #expect(order(r, day) == expected && arrive(r, day) == arriveAfter, "Redo moves it again")
        r.undo.undo(); r.model.refreshIfChanged()
    }

    @Test func theLowerHalfOfTheStopDirectlyBelowMovesTheStopDownOnePlace() async throws {
        let r = try await rig()
        let (a, b, c) = (r.ids[0], r.ids[1], r.ids[2])
        try dropAndUndo(r, a, onto: b, y: 80, expect: [b, a, c] + r.ids.dropFirst(3), name: "Move Down")
    }

    @Test func theUpperHalfOfTheStopDirectlyBelowStaysAtNoChange() async throws {
        let r = try await rig()
        #expect(!r.actions.move(r.ids[0], onto: r.ids[1], side: DropSide.side(atY: 20, height: 100)), "just above the stop below it: where it stands")
        #expect(!r.undo.canUndo, "no step was made")
        #expect(order(r, r.day) == r.ids)
    }

    @Test func theLowerHalfOfTheDaysLastStopMakesTheStopLast() async throws {
        let r = try await rig()
        let last = r.ids[r.ids.count - 1], a = r.ids[0]
        try dropAndUndo(r, a, onto: last, y: 90, expect: Array(r.ids.dropFirst()) + [a], name: "Move Down")
    }

    @Test func theUpperHalfKeepsTodaysRuleBeforeTheTarget() async throws {
        let r = try await rig()
        let (a, b, c) = (r.ids[0], r.ids[1], r.ids[2])
        try dropAndUndo(r, c, onto: a, y: 10, expect: [c, a, b] + r.ids.dropFirst(3), name: "Move Up")
        try dropAndUndo(r, a, onto: c, y: 10, expect: [b, a, c] + r.ids.dropFirst(3), name: "Move Down")
    }

    @Test func theLowerHalfOfAStopAboveGoesRightAfterIt() async throws {
        let r = try await rig()
        let (a, b, c) = (r.ids[0], r.ids[1], r.ids[2])
        try dropAndUndo(r, c, onto: a, y: 90, expect: [a, c, b] + r.ids.dropFirst(3), name: "Move Up")
        #expect(!r.actions.move(b, onto: a, side: DropSide.side(atY: 90, height: 100)), "the second stop on the lower half of the first is where it stands")
        #expect(!r.actions.move(c, onto: c, side: .before) && !r.actions.move(c, onto: c, side: .after), "onto itself")
    }

    @Test func aDropOnAnotherDaysStopMovesItThereBeforeOrAfter() async throws {
        let r = try await rig()
        let byDay = r.actions.stopIDsByDay()
        let other = try #require(byDay.keys.sorted().first { $0 != r.day && !(byDay[$0] ?? []).isEmpty })
        let theirs = byDay[other] ?? []
        let stop = r.ids[0]
        // The lower half of the other day's last stop: the end of that day.
        try dropAndUndo(r, stop, onto: theirs[theirs.count - 1], y: 90, expect: theirs + [stop], name: "Move to Day", day: other)
        // The upper half of its first: the start of that day.
        try dropAndUndo(r, stop, onto: theirs[0], y: 10, expect: [stop] + theirs, name: "Move to Day", day: other)
        // The lower half of its first: second there.
        try dropAndUndo(r, stop, onto: theirs[0], y: 90, expect: [theirs[0], stop] + theirs.dropFirst(), name: "Move to Day", day: other)
        #expect(order(r, r.day) == r.ids, "the first day is whole again after the Undos")
    }

    @Test func theOldBeforeEntryPointIsTheUpperHalf() async throws {
        let r = try await rig()
        let (a, b, c) = (r.ids[0], r.ids[1], r.ids[2])
        #expect(r.actions.move(c, before: b))
        r.model.refreshIfChanged()
        #expect(Array(order(r, r.day).prefix(3)) == [a, c, b])
    }
}
