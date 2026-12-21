import Foundation
import Testing
import IterGo
import IterModel
import IterStore
@testable import IterFeatures

@MainActor
@Suite("StoreRunPersistence")
struct GoStorePersistenceTests {
    @Test func roundTripWithVisitsAndSidecar() throws {
        let rig = try GoRig()
        let store = try #require(rig.store)
        let p = rig.persistence
        let runID = UUID(), tripID = goID(100), s1 = goID(1), s2 = goID(2)
        let visit = PersistedVisit(stopID: s1, statusRaw: "arrived", departedForAt: goH(9), arrivedAt: goH(9.5), plannedLeaveBy: goH(9))
        p.save(PersistedRun(id: runID, tripID: tripID, stateRaw: "active", startedAt: goH(8), currentStopID: s1,
                            visits: [visit, PersistedVisit(stopID: s2, statusRaw: "pending")]))
        // RunSuppression has no public initialiser: build one through its Codable form.
        let json = "{\"stopID\":\"\(s2.uuidString)\",\"from\":\"atStop\",\"to\":\"betweenStops\",\"cause\":\"time\",\"restOfRun\":true}"
        let suppression = try JSONDecoder().decode(RunSuppression.self, from: Data(json.utf8))
        let sidecar = RunSidecar(pausedFrom: .driving, suppressions: [suppression])
        p.saveSidecar(sidecar, runID: runID)

        let loaded = try #require(p.activeRun(tripID: tripID))
        #expect(loaded.id == runID)
        #expect(loaded.stateRaw == "active")
        #expect(loaded.currentStopID == s1)
        #expect(loaded.startedAt == goH(8))
        #expect(loaded.visits.first { $0.stopID == s1 } == visit)
        #expect(loaded.visits.count == 2)
        #expect(p.loadSidecar(runID: runID) == sidecar)
        // One record in the store, under the engine's id.
        #expect(store.runs.runs(forTrip: tripID).count == 1)
        #expect(store.runs.runs(forTrip: tripID)[0].id == runID)
        #expect(store.runs.run(id: runID)?.startedAt == goH(8))

        p.saveVisit(runID: runID, PersistedVisit(stopID: s1, statusRaw: "done", departedForAt: goH(9), arrivedAt: goH(9.5), leftAt: goH(10.5)))
        p.saveSidecar(nil, runID: runID)
        #expect(p.activeRun(tripID: tripID)?.visits.first { $0.stopID == s1 }?.statusRaw == "done")
        #expect(p.loadSidecar(runID: runID) == nil)

        p.save(PersistedRun(id: runID, tripID: tripID, stateRaw: "finished", startedAt: goH(8), endedAt: goH(12), currentStopID: nil))
        #expect(p.activeRun(tripID: tripID) == nil)
        #expect(store.runs.runs(forTrip: tripID)[0].stateRaw == "finished")
        #expect(store.runs.run(id: runID)?.endedAt == goH(12))
    }

    @Test func undoOfAnArrivalClearsTheDatesInTheStore() throws {
        let rig = try GoRig()
        let store = try #require(rig.store)
        let p = rig.persistence
        let runID = UUID(), tripID = goID(100), s1 = goID(1)
        p.save(PersistedRun(id: runID, tripID: tripID, stateRaw: "active", startedAt: goH(8), currentStopID: s1,
                            visits: [PersistedVisit(stopID: s1, statusRaw: "arrived", departedForAt: goH(9), arrivedAt: goH(9.5))]))
        #expect(store.runs.visit(runID: runID, stopID: s1)?.arrivedAt == goH(9.5))
        // "Not yet": back to en route, arrival gone.
        p.saveVisit(runID: runID, PersistedVisit(stopID: s1, statusRaw: "enRoute", departedForAt: goH(9)))
        let visit = try #require(store.runs.visit(runID: runID, stopID: s1))
        #expect(visit.arrivedAt == nil && visit.leftAt == nil)
        #expect(visit.departedForAt == goH(9) && visit.statusRaw == "enRoute")
    }

    @Test func aLeftoverFileFromAnEarlierBuildIsIgnored() throws {
        let rig = try GoRig()
        let runID = UUID()
        let old = rig.directory.appendingPathComponent("go-run-\(runID.uuidString).json")
        try FileManager.default.createDirectory(at: rig.directory, withIntermediateDirectories: true)
        try Data("{\"engineRunID\":\"\(runID.uuidString)\"}".utf8).write(to: old)
        rig.persistence.save(PersistedRun(id: runID, tripID: goID(100), stateRaw: "armed"))
        #expect(rig.persistence.loadSidecar(runID: runID) == nil)
        #expect(rig.persistence.activeRun(tripID: goID(100))?.id == runID)
    }

    /// At launch the engine-state file of a run nothing will resume is deleted (it holds the last Apple Maps drive time); the file of the
    /// run each trip would pick back up stays, and the sidecars beside them are not touched.
    @Test func anAbandonedRunsEngineStateIsSweptAtLaunchAndAnActiveRunsIsKept() throws {
        let rig = try GoRig()
        let store = try #require(rig.store)
        let p = StoreRunPersistence(store: store, directory: rig.directory)
        let tripA = store.trips.create(name: "A", startDay: LocalDay(year: 2027, month: 1, day: 1), dayCount: 1).id
        let tripB = store.trips.create(name: "B", startDay: LocalDay(year: 2027, month: 1, day: 1), dayCount: 1).id
        let started = UUID(), active = UUID(), finished = UUID(), orphan = UUID()
        p.save(PersistedRun(id: started, tripID: tripA, stateRaw: "active", startedAt: goH(7)))      // abandoned: a later run replaced it
        rig.clock.set(goH(9))
        p.save(PersistedRun(id: active, tripID: tripA, stateRaw: "active", startedAt: goH(8)))
        p.save(PersistedRun(id: finished, tripID: tripB, stateRaw: "finished", startedAt: goH(8), endedAt: goH(12)))
        // `orphan` has no record at all (its trip was deleted).
        let states = FileEngineStateStore(directory: rig.directory)
        for run in [started, active, finished, orphan] { states.save(GoEngineState(), runID: run) }
        p.saveSidecar(RunSidecar(pausedFrom: .atStop), runID: finished)

        p.removeAbandonedEngineState(from: states)

        #expect(states.load(runID: active) != nil)
        #expect(states.load(runID: started) == nil && states.load(runID: finished) == nil && states.load(runID: orphan) == nil)
        #expect(p.loadSidecar(runID: finished)?.pausedFrom == .atStop)
    }

    @Test func aFreshInstanceFindsTheRunAndItsSidecar() throws {
        let rig = try GoRig()
        let store = try #require(rig.store)
        let runID = UUID()
        rig.persistence.save(PersistedRun(id: runID, tripID: goID(100), stateRaw: "armed"))
        rig.persistence.saveSidecar(RunSidecar(pausedFrom: .atStop), runID: runID)
        let again = StoreRunPersistence(store: store, directory: rig.directory)
        // A relaunch needs no cache: the record has the run's id and the sidecar file is named by it.
        #expect(again.loadSidecar(runID: runID)?.pausedFrom == .atStop)
        #expect(again.activeRun(tripID: goID(100))?.id == runID)
    }

    @Test func engineRunRestoresOnANewEngine() async throws {
        let rig = try GoRig()
        let world = rig.world
        let a = rig.engine()
        await a.start(world.input, at: nil, alreadyThere: false)
        await a.perform(.leaveNow)
        #expect(a.run?.phase == .driving)
        rig.clock.advance(by: 600)
        await a.perform(.arrived)
        await a.perform(.doneHere)
        await a.perform(.leaveNow)
        let before = try #require(a.run)
        #expect(before.phase == .driving)
        #expect(before.targetStopID == world.stops[1].id)
        #expect(before.visits[world.stops[0].id]?.status == .done)
        a.stop()

        let b = rig.engine()
        #expect(b.run == nil)
        #expect(await b.restore(world.input))
        let after = try #require(b.run)
        #expect(after.id == before.id)
        #expect(after.phase == before.phase)
        #expect(after.targetStopID == before.targetStopID)
        #expect(after.visits == before.visits)
        #expect(after.startedAt == before.startedAt)
        b.stop()
    }

    @Test func pausedRunKeepsItsSidecarAcrossRelaunch() async throws {
        let rig = try GoRig()
        let a = rig.engine()
        await a.start(rig.world.input, at: nil, alreadyThere: false)
        await a.perform(.leaveNow)
        await a.perform(.pause)
        a.stop()
        let b = rig.engine()
        #expect(await b.restore(rig.world.input))
        #expect(b.run?.phase == .paused)
        #expect(b.run?.pausedFrom == .driving)
        b.stop()
    }
}
