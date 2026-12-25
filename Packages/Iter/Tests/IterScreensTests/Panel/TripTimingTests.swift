import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// G-A item 3 (wave 1, 25 Dec): a stop's timing is edited from its card: the light window, the set-up time, the time at the stop and, for a waypoint or a lodging, a fixed arrival
// (DESIGN 2.4 module 2a; the Timing module's words are the lead's ruling of 25 Dec). Each is a `TripEditActions` value that is one undo step named by the library's own word. Each test
// makes the change and reads what a person would notice in the day: the Leave of the drive that follows, or the one into the stop, moves by the right amount. Then Undo, and Redo.

@MainActor @Suite("Trip: a stop's timing (G-A item 3)", .serialized) struct TripTimingTests {
    private let us = TimelineLines.us

    private struct Rig {
        var f: PanelFixture
        var id: UUID
        var model: BuildModel
        var actions: TripEditActions
        var undo: UndoManager
    }

    private func rig() async throws -> Rig {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        f.navigator.apply(.trip, detent: .large, tripID: id)
        let model = f.models.buildModel(for: id)
        #expect(await PanelFixture.wait(.seconds(60)) { !model.rows.isEmpty && !model.isLoadingDrives && model.rows.allSatisfy { $0.drive.map { $0.state == .ready } ?? true } })
        let undo = UndoManager()
        undo.groupsByEvent = false
        f.models.library.undoManager = undo
        return Rig(f: f, id: id, model: model, actions: TripEditActions(models: f.models, tripID: id), undo: undo)
    }

    private func stop(_ r: Rig, _ id: UUID) -> BuildStop { r.model.stops.first { $0.id == id }! }
    private func driveInto(_ r: Rig, _ id: UUID) -> BuildDrive? { r.model.rows.compactMap(\.drive).first { $0.toStopID == id } }
    private func refreshed(_ r: Rig) { r.model.refreshIfChanged() }

    /// A stop and the one after it on its day, found in the sample: the day's stops in the order the timeline shows them.
    private func pairs(_ r: Rig) -> [(stop: BuildStop, next: BuildStop?)] {
        var out: [(BuildStop, BuildStop?)] = []
        for (_, ids) in r.actions.stopIDsByDay().sorted(by: { $0.key < $1.key }) {
            for (i, id) in ids.enumerated() { out.append((stop(r, id), i + 1 < ids.count ? stop(r, ids[i + 1]) : nil)) }
        }
        return out
    }

    private func isFlexible(_ s: BuildStop?) -> Bool {
        guard let s else { return false }
        return s.kind != .light && s.fixedArrival == nil
    }

    /// A light stop with a window and no time set at it, followed on its day by a lodging fixed to a time.
    private func lightBeforeFixedLodging(_ r: Rig) -> (stop: BuildStop, next: BuildStop)? {
        for p in pairs(r) {
            guard p.stop.kind == .light, p.stop.windowStart != nil, p.stop.windowEnd != nil, p.stop.dwellMinutes == 0, let next = p.next, next.kind == .lodging, next.fixedArrival != nil else { continue }
            if driveInto(r, next.id)?.spareSeconds != nil { return (p.stop, next) }
        }
        return nil
    }

    /// A waypoint with a stop after it, whose drive says how much spare it has.
    private func waypointBeforeABoundStop(_ r: Rig) -> (stop: BuildStop, next: BuildStop)? {
        for p in pairs(r) {
            guard p.stop.kind == .waypoint, p.stop.shootUntil != nil, let next = p.next else { continue }
            if driveInto(r, next.id)?.spareSeconds != nil { return (p.stop, next) }
        }
        return nil
    }

    private func lightWithDriveIn(_ r: Rig, windows: Int = 1, room: Int = 0) -> BuildStop? {
        for p in pairs(r) {
            let s = p.stop
            guard s.kind == .light, s.options.count >= windows, s.windowStart != nil, s.setUpBy != nil, s.setUpBufferMinutes + room <= 120 else { continue }
            if driveInto(r, s.id)?.leaveBy != nil { return s }
        }
        return nil
    }

    private func flexibleTimedForward(_ r: Rig) -> BuildStop? {
        for p in pairs(r) {
            let s = p.stop
            guard isFlexible(s), s.arriveAbout != nil else { continue }
            if driveInto(r, s.id)?.leaveBy != nil { return s }
        }
        return nil
    }

    /// How much the drive's spare changed, in minutes.
    private func spareChange(_ before: BuildDrive, _ after: BuildDrive) -> Double? {
        guard let a = before.spareSeconds, let b = after.spareSeconds else { return nil }
        return (b - a) / 60
    }

    private func minutes(_ a: Date?, _ b: Date?) -> Double? {
        guard let a, let b else { return nil }
        return a.timeIntervalSince(b) / 60
    }

    private func local(_ date: Date, in zone: TimeZone) -> LocalTime {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return LocalTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    @Test func theSampleHasWhatTheseTestsNeed() async throws {
        let r = try await rig()
        for (s, n) in pairs(r) {
            print("TIMING stop \(s.name) kind \(s.kind) window \(String(describing: s.windowStart))-\(String(describing: s.windowEnd)) options \(s.options.map(\.kind)) session \(s.session) setUp \(s.setUpBufferMinutes) dwell \(s.dwellMinutes) fixed \(String(describing: s.fixedArrival)) time \(String(describing: s.time)) about \(String(describing: s.arriveAbout)) shootUntil \(String(describing: s.shootUntil)) next \(n?.name ?? "-")")
        }
        #expect(lightBeforeFixedLodging(r) != nil, "a light stop followed by a lodging fixed to a time")
        #expect(lightWithDriveIn(r, windows: 2) != nil, "a light stop with two windows and a drive into it")
        #expect(flexibleTimedForward(r) != nil, "a flexible stop timed forward")
        #expect(waypointBeforeABoundStop(r) != nil, "a waypoint with a stop after it")
    }

    // MARK: Time at stop

    /// A drive's spare is its leave-by less the time the stop before frees you: a longer stay at the stop leaves less of it, and the Leave, which the stop after fixes, stays.
    @Test func aLightStopsTimeAtStopTakesItsSpareFromTheDriveThatFollows() async throws {
        let r = try await rig()
        let found = try #require(lightBeforeFixedLodging(r))
        let (s, next) = (found.stop, found.next)
        let drive0 = try #require(driveInto(r, next.id)), free0 = try #require(s.shootUntil), start = try #require(s.windowStart)
        #expect(r.actions.timing(for: s.id)?.dwellMinutes == 0 && r.actions.timing(for: s.id)?.windowEnd == s.windowEnd)
        #expect(r.actions.setDwell(s.id, minutes: 30))
        refreshed(r)
        #expect(stop(r, s.id).dwellMinutes == 30)
        let free1 = try #require(stop(r, s.id).shootUntil), drive1 = try #require(driveInto(r, next.id))
        #expect(minutes(free1, start) == 30, "free to leave 30 min after the window starts: \(free1)")
        #expect(drive1.leaveBy == drive0.leaveBy, "the Leave is the lodging's to fix")
        #expect(spareChange(drive0, drive1) == -(minutes(free1, free0) ?? .nan), "the spare is what is left: \(String(describing: drive0.spareSeconds)) then \(String(describing: drive1.spareSeconds))")
        #expect(r.undo.undoActionName == "Change Time at Stop", "\(r.undo.undoActionName)")
        r.undo.undo(); refreshed(r)
        #expect(stop(r, s.id).dwellMinutes == 0 && driveInto(r, next.id)?.spareSeconds == drive0.spareSeconds, "one Undo puts the spare back")
        r.undo.redo(); refreshed(r)
        #expect(stop(r, s.id).dwellMinutes == 30 && driveInto(r, next.id)?.spareSeconds == drive1.spareSeconds, "Redo takes it again")
        #expect(!r.actions.setDwell(UUID(), minutes: 30), "a stop that is not in the trip has none")
        #expect(!r.actions.setDwell(s.id, minutes: 30), "the same value is no edit")
    }

    /// With the stop after it free of any fixed time, the Leave follows the stop: it moves by as much as the stop frees you later.
    @Test func withNothingFixedAfterItTheNextLeaveMovesByTheDifference() async throws {
        let r = try await rig()
        let found = try #require(lightBeforeFixedLodging(r))
        let (s, next) = (found.stop, found.next)
        #expect(r.actions.freeArrival(next.id), "the lodging is no longer fixed to a time")
        refreshed(r)
        let leave0 = try #require(driveInto(r, next.id)?.leaveBy), free0 = try #require(stop(r, s.id).shootUntil)
        #expect(r.actions.setDwell(s.id, minutes: 30))
        refreshed(r)
        let free1 = try #require(stop(r, s.id).shootUntil), leave1 = try #require(driveInto(r, next.id)?.leaveBy)
        #expect(minutes(free1, free0) != 0, "the stop frees you at another time: \(free0) then \(free1)")
        #expect(minutes(leave1, leave0) == minutes(free1, free0), "the next Leave moves as the stop frees you: \(String(describing: minutes(leave1, leave0))) against \(String(describing: minutes(free1, free0)))")
        r.undo.undo(); refreshed(r)
        #expect(driveInto(r, next.id)?.leaveBy == leave0)
        r.undo.redo(); refreshed(r)
        #expect(driveInto(r, next.id)?.leaveBy == leave1)
    }

    @Test func aWaypointsTimeAtStopIsTheTimeItFreesYouAndTakesTheSpareOfTheDriveAfter() async throws {
        let r = try await rig()
        let found = try #require(waypointBeforeABoundStop(r))
        let (s, next) = (found.stop, found.next)
        let drive0 = try #require(driveInto(r, next.id)), free0 = try #require(s.shootUntil)
        #expect(r.actions.setDwell(s.id, minutes: s.dwellMinutes + 30))
        refreshed(r)
        let free1 = try #require(stop(r, s.id).shootUntil), drive1 = try #require(driveInto(r, next.id))
        #expect(minutes(free1, free0) == 30, "\(String(describing: minutes(free1, free0)))")
        #expect(spareChange(drive0, drive1) == -30, "30 min less spare: \(String(describing: spareChange(drive0, drive1)))")
        #expect(r.undo.undoActionName == "Change Time at Stop")
        r.undo.undo(); refreshed(r)
        #expect(driveInto(r, next.id)?.spareSeconds == drive0.spareSeconds && stop(r, s.id).dwellMinutes == s.dwellMinutes)
        r.undo.redo(); refreshed(r)
        #expect(driveInto(r, next.id)?.spareSeconds == drive1.spareSeconds && stop(r, s.id).dwellMinutes == s.dwellMinutes + 30)
    }

    // MARK: Set-up time

    @Test func theSetUpTimeMovesTheLeaveIntoTheStopTheOtherWay() async throws {
        let r = try await rig()
        let s = try #require(lightWithDriveIn(r, room: 10))
        let leave0 = try #require(driveInto(r, s.id)?.leaveBy), by0 = try #require(s.setUpBy)
        #expect(r.actions.timing(for: s.id)?.setUpMinutes == s.setUpBufferMinutes)
        #expect(r.actions.setSetUp(s.id, minutes: s.setUpBufferMinutes + 10))
        refreshed(r)
        let after = stop(r, s.id)
        #expect(after.setUpBufferMinutes == s.setUpBufferMinutes + 10)
        #expect(minutes(after.setUpBy, by0) == -10, "set up 10 min earlier: \(String(describing: minutes(after.setUpBy, by0)))")
        let leave1 = try #require(driveInto(r, s.id)?.leaveBy)
        #expect(minutes(leave1, leave0) == -10, "and leave 10 min earlier: \(String(describing: minutes(leave1, leave0)))")
        #expect(r.undo.undoActionName == "Change Set-Up Time", "\(r.undo.undoActionName)")
        r.undo.undo(); refreshed(r)
        #expect(stop(r, s.id).setUpBufferMinutes == s.setUpBufferMinutes && driveInto(r, s.id)?.leaveBy == leave0)
        r.undo.redo(); refreshed(r)
        #expect(driveInto(r, s.id)?.leaveBy == leave1)
        #expect(r.actions.setSetUp(s.id, minutes: 500) && stop(r, s.id).setUpBufferMinutes == 120, "the stepper's range is 0 to 120")
        #expect(r.actions.setSetUp(s.id, minutes: -5) && stop(r, s.id).setUpBufferMinutes == 0)
    }

    // MARK: Light window

    @Test func aDifferentLightWindowMovesTheLeaveIntoTheStopByTheWindowsDifference() async throws {
        let r = try await rig()
        let s = try #require(lightWithDriveIn(r, windows: 2))
        let other = try #require(s.options.first { $0.kind != s.session })
        let leave0 = try #require(driveInto(r, s.id)?.leaveBy), start0 = try #require(s.windowStart)
        #expect(r.actions.timing(for: s.id)?.windows.map(\.kind) == s.options.map(\.kind))
        #expect(r.actions.setLightWindow(s.id, to: other.kind))
        refreshed(r)
        let after = stop(r, s.id)
        #expect(after.session == other.kind && after.windowStart == other.start, "the stop is on \(other.kind)")
        let leave1 = try #require(driveInto(r, s.id)?.leaveBy)
        #expect(minutes(leave1, leave0) == minutes(other.start, start0), "the Leave moves as the window does: \(String(describing: minutes(leave1, leave0))) against \(String(describing: minutes(other.start, start0)))")
        #expect(r.undo.undoActionName == "Change Light Window", "\(r.undo.undoActionName)")
        r.undo.undo(); refreshed(r)
        #expect(stop(r, s.id).session == s.session && driveInto(r, s.id)?.leaveBy == leave0)
        r.undo.redo(); refreshed(r)
        #expect(stop(r, s.id).session == other.kind && driveInto(r, s.id)?.leaveBy == leave1)
        #expect(!r.actions.setLightWindow(s.id, to: other.kind), "the same window is no edit")
    }

    // MARK: Fixed arrival

    @Test func theFixedArrivalSwitchStartsAtThePlansTimeMovesWithItAndGoingOffRestoresThePlan() async throws {
        let r = try await rig()
        let s = try #require(flexibleTimedForward(r))
        let plan = try #require(s.arriveAbout), leave0 = try #require(driveInto(r, s.id)?.leaveBy)
        let planTime = local(plan, in: s.timeZone)
        let timing = try #require(r.actions.timing(for: s.id))
        #expect(timing.fixedArrival == nil && timing.planArrival == planTime, "the switch is off and the plan's own time is the one it starts at: \(String(describing: timing.planArrival)) against \(planTime)")
        // On: fixed at the plan's own time.
        #expect(r.actions.fixArrival(s.id))
        refreshed(r)
        let on = stop(r, s.id)
        #expect(on.fixedArrival == planTime, "\(String(describing: on.fixedArrival)) against \(planTime)")
        #expect(on.time.map { local($0, in: s.timeZone) } == planTime, "it still arrives when it did")
        #expect(r.undo.undoActionName == "Change Arrival Time", "\(r.undo.undoActionName)")
        let leaveOn = try #require(driveInto(r, s.id)?.leaveBy)
        // Half an hour later: the Leave into it moves by half an hour.
        let later = LocalTime(hour: planTime.hour + (planTime.minute + 30) / 60, minute: (planTime.minute + 30) % 60)
        try #require(later > planTime, "the sample's stop is not at the end of the day")
        #expect(r.actions.setArrival(s.id, to: later))
        refreshed(r)
        #expect(stop(r, s.id).fixedArrival == later && stop(r, s.id).time.map { local($0, in: s.timeZone) } == later)
        #expect(minutes(driveInto(r, s.id)?.leaveBy, leaveOn) == 30, "\(String(describing: minutes(driveInto(r, s.id)?.leaveBy, leaveOn)))")
        #expect(r.undo.undoActionName == "Change Arrival Time")
        // Off: exactly the plan's own again, the Leave too.
        #expect(r.actions.freeArrival(s.id))
        refreshed(r)
        let off = stop(r, s.id)
        #expect(off.fixedArrival == nil && off.arriveAbout == s.arriveAbout && off.time == s.time, "the plan's own time is back")
        #expect(driveInto(r, s.id)?.leaveBy == leave0, "and so is the Leave: \(String(describing: driveInto(r, s.id)?.leaveBy)) against \(leave0)")
        // Each step undoes by itself.
        r.undo.undo(); refreshed(r)
        #expect(stop(r, s.id).fixedArrival == later, "Undo of Off puts the later time back")
        r.undo.undo(); refreshed(r)
        #expect(stop(r, s.id).fixedArrival == planTime && driveInto(r, s.id)?.leaveBy == leaveOn)
        r.undo.undo(); refreshed(r)
        #expect(stop(r, s.id).fixedArrival == nil && driveInto(r, s.id)?.leaveBy == leave0, "and Undo of On is the plan again")
        r.undo.redo(); refreshed(r)
        #expect(stop(r, s.id).fixedArrival == planTime)
        #expect(!r.actions.freeArrival(UUID()) && !r.actions.fixArrival(UUID()))
    }

    /// A lodging is fixed to a time in the sample: the switch is on, and Off is the plan timing it again, one step that Undo takes back.
    @Test func aFixedLodgingHasTheSwitchOnAndOffFreesIt() async throws {
        let r = try await rig()
        let lodging = try #require(pairs(r).map(\.stop).first { $0.kind == .lodging && $0.fixedArrival != nil })
        let fixed = try #require(lodging.fixedArrival)
        #expect(r.actions.timing(for: lodging.id)?.fixedArrival == fixed)
        #expect(r.actions.freeArrival(lodging.id))
        refreshed(r)
        #expect(stop(r, lodging.id).fixedArrival == nil && r.actions.timing(for: lodging.id)?.fixedArrival == nil)
        #expect(r.undo.undoActionName == "Change Arrival Time")
        r.undo.undo(); refreshed(r)
        #expect(stop(r, lodging.id).fixedArrival == fixed, "Undo fixes it to the time it had")
        #expect(!r.actions.fixArrival(lodging.id), "already fixed: the switch is on")
    }

    @Test func aLightStopHasNoFixedArrival() async throws {
        let r = try await rig()
        let s = try #require(pairs(r).map(\.stop).first { $0.kind == .light })
        #expect(!r.actions.fixArrival(s.id) && !r.actions.setArrival(s.id, to: LocalTime(hour: 9, minute: 0)), "only a waypoint or a lodging is fixed to a time")
        #expect(stop(r, s.id).fixedArrival == nil)
    }

    @Test func aWaypointHasNoLightWindowOrSetUpToEdit() async throws {
        let r = try await rig()
        let s = try #require(pairs(r).map(\.stop).first { $0.kind == .waypoint })
        #expect(!r.actions.setLightWindow(s.id, to: .goldenEvening) && !r.actions.setSetUp(s.id, minutes: 10), "those are a light stop's")
        #expect(r.actions.timing(for: s.id)?.kind == .waypoint && r.actions.timing(for: s.id)?.windows.isEmpty == true)
    }

    // MARK: The words

    @Test func theWordsAreTheRulings() {
        typealias W = TripEditActions.TimingWords
        #expect(W.title == "Timing" && W.lightWindow == "Light window" && W.setUpTime == "Set-up time" && W.timeAtStop == "Time at stop")
        #expect(W.fixedArrival == "Fixed arrival" && W.arriveBy == "Arrive by")
        #expect(W.untilWindowEnds == "Until the window ends" && W.noSetTime == "No set time" && W.overnight == "Overnight")
        #expect(W.windowEnds(at: "8:07 AM") == "Window ends at 8:07 AM" && W.leaveAt("8:07 AM") == "Leave at 8:07 AM")
        #expect([W.changeLightWindow, W.changeSetUpTime, W.changeTimeAtStop, W.changeArrivalTime] == ["Change Light Window", "Change Set-Up Time", "Change Time at Stop", "Change Arrival Time"])
        #expect(TripEditActions.setUpMinutes == 0...120 && TripEditActions.setUpStep == 5 && TripEditActions.dwellMinutes == [15, 30, 45, 60, 90, 120, 180])
    }
}
