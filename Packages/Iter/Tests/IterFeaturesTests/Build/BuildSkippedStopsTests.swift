import Foundation
import Testing
import IterModel
import IterPlan
@testable import IterFeatures

// E25 (g), RP12, DESIGN 4.4 Skipped stop (wave 2R, B2 item 2): a stop the costs store marks skipped is left out of the plan, so the legs
// bridge it, and keeps its row in its place as a `BuildStop` with `isSkipped` and no number.

@MainActor
private func skip(_ name: String, in trip: MontanaTrip, store: InMemoryCostsStore, _ skipped: Bool = true) {
    let id = trip.stopID(name)
    var fields = store.stopCosts(id)
    fields.isSkipped = skipped
    store.setStopCosts(fields, for: id, actionName: "Skip Stop", undoManager: nil)
}

@MainActor
@Suite("Build: skipped stops") struct BuildSkippedStopsTests {
    @Test func kootenaiFallsSkippedBridgesLibbyToSandpointAndKeepsItsRowWithNoNumber() async throws {
        let m = try MontanaTrip(kootenai: true)
        let model = m.model()
        let store = InMemoryCostsStore(now: { montanaNow })
        skip("Kootenai Falls", in: m, store: store)
        model.attachCosts(store: store)
        #expect(await m.load(model))

        // One leg Libby to Sandpoint, the fixture's (121 min, 169,464 m); none is asked for Kootenai Falls.
        let into = try #require(model.drive(into: "Sandpoint"))
        #expect(into.fromName == "Libby" && into.seconds == 7_260 && into.meters == 169_464)
        #expect(m.routing.requestCount == 5)
        #expect(model.drive(into: "Kootenai Falls") == nil)
        // Sunday as SAMPLE-DATA section 6 draws it: Sandpoint 10:53 AM PDT, Spokane 12:18 PM PDT.
        #expect(model.stop(named: "Sandpoint")?.arriveAbout == Date(timeIntervalSince1970: 1_812_909_180))
        #expect(model.stop(named: "Spokane")?.arriveAbout == Date(timeIntervalSince1970: 1_812_914_280))

        // The row is in its place: after the bridging Leave row, before Sandpoint's own row.
        let libby = m.stopID("Libby"), kootenai = m.stopID("Kootenai Falls"), sandpoint = m.stopID("Sandpoint"), spokane = m.stopID("Spokane")
        #expect(model.rows.filter { $0.day == 1 }.map(\.id) == [
            "transfer-1", "header-1", "stop-\(libby)", "drive-\(sandpoint)", "stop-\(kootenai)", "stop-\(sandpoint)", "drive-\(spokane)",
            "stop-\(spokane)", "addStop-1"])
        let row = try #require(model.stopRows.first { $0.id == kootenai })
        #expect(row.isSkipped && row.number == 0 && row.name == "Kootenai Falls" && row.time == nil && row.issues.isEmpty && row.score == nil)
        // Numbers count the kept stops only, with no gap; the map has no pin for it; arrow keys pass over it.
        #expect(model.stopRows.filter { !$0.isSkipped }.map(\.number) == [1, 2, 3, 4, 5])
        #expect(model.stopRows.filter { !$0.isSkipped }.map(\.name) == ["Logan Pass", "Lodge at Whitefish Lake", "Libby", "Sandpoint", "Spokane"])
        #expect(model.mapContent.waypoints.map(\.number) == [1, 2, 3, 4, 5] && !model.mapContent.waypoints.contains { $0.stopID == kootenai })
        #expect(model.mapContent.legs.count == 5 && !model.stopIDs.contains(kootenai))
        // Day 2's stops: 3, with 1 skipped. The header counts the kept stops.
        #expect(model.dayHeaders().map(\.stopCount) == [2, 3] && model.header?.stopCount == 5)
        #expect(model.dayFacts.map(\.stops) == [2, 3] && model.dayFacts.map(\.skipped) == [0, 1])
        // The trip itself still has the stop: it can be un-skipped.
        #expect(model.trip?.stops.count == 6)

        // Un-skipping puts it back in the plan, numbered, with a drive in and a drive out.
        skip("Kootenai Falls", in: m, store: store, false)
        model.refreshIfChanged()
        #expect(await m.load(model))
        let back = try #require(model.stopRows.first { $0.id == kootenai })
        #expect(!back.isSkipped && back.number == 4 && model.stop(named: "Sandpoint")?.number == 5)
        #expect(model.drive(into: "Sandpoint")?.fromName == "Kootenai Falls")
    }

    @Test func withNoStoreNothingIsSkipped() async throws {
        let m = try MontanaTrip(kootenai: true)
        let model = m.model()
        #expect(await m.load(model))
        let row = try #require(model.stop(named: "Kootenai Falls"))
        #expect(!row.isSkipped && row.number == 4)
        #expect(model.stopRows.allSatisfy { !$0.isSkipped } && model.dayFacts.map(\.skipped) == [0, 0])
    }

    @Test func aSkippedFirstStopMakesTheNextOneFirst() async throws {
        let m = try MontanaTrip()
        let model = m.model()
        let store = InMemoryCostsStore(now: { montanaNow })
        skip("Logan Pass", in: m, store: store)
        model.attachCosts(store: store)
        #expect(await m.load(model))
        let logan = m.stopID("Logan Pass"), lodge = m.stopID("Lodge at Whitefish Lake")
        // The lodge is the trip's first stop: driven to from the start place, at the 8:00 AM start, and numbered 1.
        let into = try #require(model.drive(into: "Lodge at Whitefish Lake"))
        #expect(into.fromStart && into.fromName == "Great Falls" && into.leaveCaption == .dayStart)
        #expect(shownTime(into.leaveBy, in: montanaDenver) == "08:00" && model.stop(named: "Lodge at Whitefish Lake")?.number == 1)
        #expect(model.rows.filter { $0.day == 0 }.map(\.id) == ["transfer-0", "header-0", "stop-\(logan)", "stop-\(lodge)", "addStop-0"])
        #expect(model.startPlace?.firstLeaveBy == into.leaveBy)
        #expect(model.dayFacts[0].stops == 1 && model.dayFacts[0].skipped == 1 && model.dayFacts[0].routeFrom == "Great Falls")
    }

    @Test func aSkippedOvernightEndsNothingSoSundayOpensWhereYouLastWere() async throws {
        let m = try MontanaTrip()
        let model = m.model()
        let store = InMemoryCostsStore(now: { montanaNow })
        skip("Lodge at Whitefish Lake", in: m, store: store)
        model.attachCosts(store: store)
        #expect(await m.load(model))
        let logan = m.stopID("Logan Pass"), lodge = m.stopID("Lodge at Whitefish Lake")
        // No night ends Saturday: Sunday opens at Logan Pass on the leg that bridges the lodge, leaving at its 8:00 AM start with no
        // arrival to rest after, so no flag.
        let into = try #require(model.drive(into: "Libby"))
        #expect(into.fromName == "Logan Pass" && into.transferTiming == .morning && into.leaveCaption == .dayStart)
        #expect(into.leaveBy == Date(timeIntervalSince1970: 1_812_895_200))
        #expect(model.lastSchedule?.dayFlags == [:])
        // The skipped lodge closes Saturday's card: no kept stop of its day follows it.
        #expect(model.rows.filter { $0.day == 0 }.map(\.id) == ["transfer-0", "header-0", "stop-\(logan)", "stop-\(lodge)", "addStop-0"])
        #expect(model.dayFacts[1].routeFrom == "Logan Pass" && model.dayFacts[0].routeTo == "Logan Pass")
        #expect(model.stopRows.filter { !$0.isSkipped }.map(\.number) == [1, 2, 3, 4])
    }
}
