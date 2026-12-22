import Foundation
import Testing
import IterGo
import IterGoActivity
import IterModel
import IterPlan

/// Go starts from the legs Build already worked out: planned times at once, no routing call for a leg it has, live ETAs
/// replace them only as they arrive, and a missing leg is the only thing Go routes.
@MainActor
@Suite("Planned legs in Go") struct PlannedLegsGoTests {
    @Test func storedLegsMeanNoRoutingAtStartAndPlannedTimesShow() async throws {
        let w = simDay()
        let h = SimHarness(w)
        await h.start()
        #expect(h.routing.calls == 0)
        #expect(h.last.phase == .armed)
        let planned = try #require(w.plannedLegs[LegKey(w.home.id, w.stop(0).id)])
        let drive = try #require(h.last.drive)
        #expect(drive.source == .planned)
        #expect(abs(drive.driveSeconds - planned.seconds) < 1)
        #expect(h.last.leave?.leaveBy != nil)
        #expect(h.last.next?.id == w.stop(0).id)
    }

    @Test func offlineStillHasPlannedTimes() async throws {
        let w = simDay()
        let h = SimHarness(w)
        h.routing.setOffline(true)
        await h.start()
        let leaveBy = try #require(h.last.leave?.leaveBy)
        // Run until the live request is due (30-60 min before leave-by it is every 5 minutes) and fails offline.
        await h.advance(to: leaveBy.addingTimeInterval(-25 * 60))
        #expect(h.routing.calls >= 1)
        #expect(h.last.freshness.isOffline)
        let planned = try #require(w.plannedLegs[LegKey(w.home.id, w.stop(0).id)])
        let drive = try #require(h.last.drive)
        #expect(abs(drive.driveSeconds - planned.seconds) < 1, "the planned drive time is still what Go shows")
        #expect(h.last.leave?.leaveBy == leaveBy, "and the leave-by did not move")
        #expect(h.routing.maxRunning <= 1)
    }

    @Test func aMissingLegIsRoutedOnceAndOnlyThatLeg() async throws {
        var w = simDay()
        // The leg into S1 is missing; the one into S2 is there.
        w.plannedLegs[LegKey(w.home.id, w.stop(0).id)] = nil
        let h = SimHarness(w)
        await h.start()
        #expect(h.routing.etaCalls == 1)
        #expect(h.routing.routeCalls == 0)
        #expect(h.last.drive?.source == .live)
        // Nothing else is asked about: the next ETA waits for its cadence.
        await h.advance(by: 60)
        #expect(h.routing.calls == 1)
        #expect(h.routing.maxRunning == 1)
    }

    @Test func aLiveEtaReplacesThePlannedOneOnlyWhenItArrives() async throws {
        let w = simDay()
        let h = SimHarness(w)
        await h.start()
        #expect(h.last.drive?.source == .planned)
        let leaveBy = try #require(h.last.leave?.leaveBy)
        h.routing.setTraffic { a, b, _ in SimWorld.driveSeconds(a, b) * 1.5 }
        await h.advance(to: leaveBy.addingTimeInterval(-28 * 60))
        #expect(h.routing.calls >= 1)
        #expect(h.last.drive?.source == .live)
        let planned = try #require(w.plannedLegs[LegKey(w.home.id, w.stop(0).id)])
        #expect(try #require(h.last.drive).driveSeconds > planned.seconds * 1.4)
        #expect(h.routing.maxRunning == 1)
    }

    @Test func aLegThatStartsFarFromTheTravellerIsNotTaken() async throws {
        let w = simDay()
        let h = SimHarness(w)
        // The traveller is 80 km from where the stored leg starts: the plan says nothing about their drive, so ask from here.
        let far = RunFixture.offset(w.home.coordinate, east: -80_000)
        await h.start()
        #expect(h.routing.calls == 0)
        h.feed([LocationFix(coordinate: far, accuracyM: 5, speedMs: 0, courseDeg: nil, timestamp: h.clock.now.addingTimeInterval(10))])
        await h.advance(by: 60)
        #expect(h.routing.etaCalls == 1)
        #expect(h.routing.maxRunning == 1)
    }

    /// Relaunched with nothing stored (the legs are kept in memory only) and no signal: Go still has a drive time, it is the
    /// straight-line estimate between the places, no road distance is claimed, and it is labelled an estimate in every position: for
    /// the first stop before any fix, for the next stop after one is skipped, and from a fix.
    @Test func withNoStoredLegsAndNoSignalGoShowsTheStraightLineEstimateAndLabelsIt() async throws {
        var w = simDay()
        w.plannedLegs = [:]
        let h = SimHarness(w)
        h.routing.setOffline(true)
        await h.start()
        // No fix yet: the drive into S1 is the straight line from the start place, and it says so (not "Planned drive").
        let first = try #require(h.last.drive)
        #expect(abs(first.driveSeconds - Leg.estimate(from: w.home.coordinate, to: w.stop(0).place.coordinate).seconds) < 1)
        #expect(first.source == .offlineEstimate && first.driveMeters == nil)
        // S1 skipped: S2 is the next stop, still with no fix and no leg, from the start place: the same words.
        await h.perform(.skip(w.stop(0).id))
        #expect(h.last.next?.id == w.stop(1).id)
        let later = try #require(h.last.drive)
        #expect(later.source == .offlineEstimate && later.driveMeters == nil)
        #expect(abs(later.driveSeconds - Leg.estimate(from: w.home.coordinate, to: w.stop(1).place.coordinate).seconds) < 1)
        // A fix: the answer is the straight line from where the traveller is, and it says so.
        let here = RunFixture.offset(w.home.coordinate, east: 2_000)
        h.feed([LocationFix(coordinate: here, accuracyM: 5, speedMs: 0, courseDeg: nil, timestamp: h.clock.now.addingTimeInterval(10))])
        await h.advance(by: 120)
        let drive = try #require(h.last.drive)
        #expect(drive.source == .offlineEstimate && drive.driveMeters == nil)
        #expect(abs(drive.driveSeconds - Leg.estimate(from: here, to: w.stop(1).place.coordinate).seconds) < 1)
        #expect(h.last.freshness.isOffline)
        #expect(h.routing.maxRunning <= 1)
    }

    /// The old meaning stays: a drive that a router worked out and Build handed over reads as the planned drive, next stop or later; a
    /// leg that Build marked as an estimate, or that is not stored, does not.
    @Test func aRoutedPlannedLegStillReadsAsPlannedAndAnEstimatedOneDoesNot() async throws {
        let w = simDay()
        let routed = SimHarness(w)
        await routed.start()
        let storedLeg = try #require(w.plannedLegs[LegKey(w.home.id, w.stop(0).id)])
        #expect(routed.last.drive?.source == .planned && abs((routed.last.drive?.driveSeconds ?? 0) - storedLeg.seconds) < 1)

        // Build's own "Estimated" leg into S1 (never routed): its seconds are used, and it is not called a planned drive.
        var marked = w
        let home = w.home.coordinate, s1 = w.stop(0).place.coordinate
        marked.plannedLegs[LegKey(w.home.id, w.stop(0).id)] = Leg(from: home, to: s1, seconds: 1_234, meters: 1, isEstimate: true)
        let hm = SimHarness(marked)
        hm.routing.setOffline(true)      // an estimated leg is routed when there is a network (`holdsPlannedLeg`); offline its figure stands
        await hm.start()
        let drive = try #require(hm.last.drive)
        #expect(drive.source == .offlineEstimate && abs(drive.driveSeconds - 1_234) < 1)
    }

    /// The snapshot file outlives the run and carries the drive for the widgets while it goes. When the run finishes it keeps none,
    /// even for a run ended with stops still to do (those still have a "next" stop, and with it a drive and a leave-by).
    @Test func theSnapshotFileKeepsNoAppleMapsDriveOnceTheRunIsFinished() async throws {
        let w = simDay()
        let h = SimHarness(w)
        h.routing.setTraffic { a, b, _ in SimWorld.driveSeconds(a, b) * 1.5 }
        await h.start()
        let leaveBy = try #require(h.last.leave?.leaveBy)
        await h.advance(to: leaveBy.addingTimeInterval(-28 * 60))
        let going = try #require(h.store.read())
        #expect(going.drive?.source == .live && going.leave != nil && going.sources.contains("Apple Maps"))
        #expect(going.sourceDetails?.contains { $0.name == "Apple Maps" } == true)

        await h.perform(.end)
        let done = try #require(h.store.read())
        #expect(done.phase == .finished && done.runID == going.runID)
        #expect(done.next?.id == w.stop(0).id, "the stop it was heading to is still named")
        #expect(done.drive == nil && done.leave == nil && done.alternative == nil)
        #expect(!done.sources.contains("Apple Maps") && done.sourceDetails?.contains { $0.name == "Apple Maps" } != true)
        let runID = try #require(going.runID)
        #expect(h.engineState.load(runID: runID) == nil, "and the engine's own state file is gone")
    }
}
