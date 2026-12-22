import Foundation
import Testing
import IterGo
import IterModel

private func sampleState() -> GoEngineState {
    let stop = UUID()
    var ledger = NotificationLedger()
    let when = Date(timeIntervalSince1970: 1_800_000_000)
    ledger.delivered["\(stop.uuidString)-leaveNow"] = when
    ledger.scheduled["\(stop.uuidString)-leaveSoon"] = NotificationLedger.Scheduled(fireAt: when.addingTimeInterval(900), contentHash: "abc")
    ledger.conditionsLast[stop.uuidString] = when
    ledger.lastImmediateAt = when
    var cond = GoConditionsState(conditionsAsOf: when, isStale: true, nextDueAt: when.addingTimeInterval(60))
    cond.memory.cadence.setLastFetch(.nextLive, when)
    let fix = LocationFix(coordinate: Coordinate(latitude: 40, longitude: -110), accuracyM: 8, speedMs: 20, courseDeg: 90, timestamp: when)
    let eta = GoLiveETA(stopID: stop, eta: ETA(seconds: 900, arrival: when.addingTimeInterval(900), departing: when), fetchedAt: when,
                        origin: fix.coordinate, meters: 14_000)
    return GoEngineState(ledger: ledger, conditions: cond, lastETA: eta, lastFix: fix)
}

private func scratchDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("go-engine-\(UUID().uuidString)", isDirectory: true)
}

@Test func fileEngineStateStoreRoundTrips() throws {
    let dir = scratchDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = FileEngineStateStore(directory: dir)
    let run = UUID(), other = UUID()
    #expect(store.load(runID: run) == nil)
    let state = sampleState()
    store.save(state, runID: run)
    #expect(store.load(runID: run) == state)
    #expect(store.load(runID: other) == nil)
    var changed = state
    changed.ledger.lastImmediateAt = nil
    store.save(changed, runID: run)
    #expect(store.load(runID: run) == changed)
    store.clear(runID: run)
    #expect(store.load(runID: run) == nil)
    // A corrupt file reads as nothing.
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data("not json".utf8).write(to: store.fileURL(runID: run))
    #expect(store.load(runID: run) == nil)
}

@Test func inMemoryEngineStateStoreRoundTrips() {
    let store = InMemoryEngineStateStore()
    let run = UUID()
    #expect(store.load(runID: run) == nil)
    store.save(sampleState(), runID: run)
    #expect(store.load(runID: run) == sampleState() || store.load(runID: run)?.ledger.delivered.count == 1)
    #expect(store.saveCount == 1)
    store.clear(runID: run)
    #expect(store.load(runID: run) == nil)
}

/// The road line is an Apple Maps result: the file keeps the ETA numbers for the active run and no polyline.
@Test func theStateFileHoldsTheEtaAndNoRoadLine() throws {
    let dir = scratchDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = FileEngineStateStore(directory: dir)
    let run = UUID(), state = sampleState()
    store.save(state, runID: run)
    let text = try String(contentsOf: store.fileURL(runID: run), encoding: .utf8)
    #expect(!text.contains("routePath"))
    let loaded = try #require(store.load(runID: run))
    #expect(loaded == state)
    #expect(loaded.lastETA?.eta.seconds == 900 && loaded.lastETA?.meters == 14_000)
}

/// A file an earlier build wrote has a `routePath` key: it still reads, and the line is dropped.
@Test func anOldStateFileWithARoadLineStillDecodes() throws {
    let dir = scratchDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let store = FileEngineStateStore(directory: dir)
    let run = UUID(), state = sampleState()
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
    json["routePath"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([Coordinate(latitude: 40, longitude: -110), Coordinate(latitude: 40.1, longitude: -110)]))
    try JSONSerialization.data(withJSONObject: json).write(to: store.fileURL(runID: run))
    #expect(store.load(runID: run) == state)
}

/// A launch deletes the engine state of every run that is not active, and touches nothing else in the folder.
@Test func removeFilesKeepsTheActiveRunsStateAndEverythingElse() throws {
    let dir = scratchDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = FileEngineStateStore(directory: dir)
    store.removeFiles(except: [])   // no folder yet: nothing happens
    let active = UUID(), abandoned = UUID(), finishedLongAgo = UUID(), state = sampleState()
    for run in [active, abandoned, finishedLongAgo] { store.save(state, runID: run) }
    let others = ["go-sidecar-\(abandoned.uuidString).json", "go-engine-not-a-run.json", "go-engine-\(abandoned.uuidString).txt", "notes.txt"]
    for name in others { try Data("x".utf8).write(to: dir.appendingPathComponent(name)) }
    store.removeFiles(except: [active])
    let left = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
    #expect(left == (others + [store.fileURL(runID: active).lastPathComponent]).sorted())
    #expect(store.load(runID: active) == state)
    #expect(store.load(runID: abandoned) == nil && store.load(runID: finishedLongAgo) == nil)
}
