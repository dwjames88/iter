import Foundation
import Testing
import IterGo
import IterModel
import IterStore
@testable import IterFeatures

// The widget's file (go-snapshot.json in the App Group) is rewritten on every engine cycle during a run. A run that was abandoned
// (its trip deleted, a later run started on the trip) never reaches the finish that drops the drive, so the last file, with its drive
// seconds and metres from Apple Maps, would stay until the next run. At launch, with no active run, such a file becomes the idle
// snapshot. A finished run's file (no drive; the widget shows "Trip complete"), an idle file, a missing file and one that does not
// decode are left alone.

@MainActor
@Suite("Widget snapshot at launch")
struct WidgetSnapshotAtLaunchTests {
    private let launch = goH(30)

    /// A snapshot as the engine writes it mid-run: a drive, a leave-by, a schedule, the next stop.
    private func inProgress(_ phase: GoPhase, tripID: UUID = goID(100), runID: UUID = goID(900)) -> GoSnapshot {
        let stop = GoStopInfo(id: goID(1), number: 1, name: "Delicate Arch", locality: "Moab", kind: .light, dayIndex: 0,
                              coordinate: Coordinate(latitude: 38.74, longitude: -109.5), timeZoneIdentifier: "America/Denver")
        return GoSnapshot(generatedAt: goH(9), tripID: tripID, tripName: "Utah", runID: runID, phase: phase, next: stop, remainingCount: 2,
                          leave: GoLeaveInfo(leaveBy: goH(9.5), status: .early),
                          drive: GoDriveInfo(arrival: goH(10.2), driveSeconds: 2_460, driveMeters: 41_300, source: .live, asOf: goH(9)),
                          schedule: [GoScheduleItem(stop: stop, leaveBy: goH(9.5), arrival: goH(10.2))])
    }

    private func finished() -> GoSnapshot {
        GoSnapshot(generatedAt: goH(20), tripID: goID(100), tripName: "Utah", runID: goID(900), phase: .finished,
                   summary: GoTripSummary(startedAt: goH(8), endedAt: goH(20), stops: []))
    }

    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("widget-launch-\(UUID().uuidString)", isDirectory: true)
    }

    private func bytes(_ store: AppGroupSnapshotStore) -> Data? { try? Data(contentsOf: store.fileURL) }

    private func encoded(_ snapshot: GoSnapshot) throws -> Data { try JSONEncoder().encode(snapshot) }

    /// A library with one trip, with or without a run in the given stored state.
    private func library(run state: StoredRunState?) throws -> StoreRunPersistence {
        let rig = try GoRig()
        let store = try #require(rig.store)
        let trip = store.trips.create(name: "Utah", startDay: LocalDay(year: 2027, month: 1, day: 15), dayCount: 1)
        if let state { store.runs.createRun(id: goID(900), forTrip: trip.id, state: state) }
        return StoreRunPersistence(store: store, directory: rig.directory)
    }

    // MARK: No run is active: an abandoned file goes

    @Test func anAbandonedDrivingSnapshotBecomesIdleWithNoDrive() throws {
        let persistence = try library(run: nil)
        let snapshots = InMemorySnapshotStore(inProgress(.driving))
        persistence.replaceAbandonedWidgetSnapshot(in: snapshots, at: launch)
        let after = try #require(snapshots.read())
        #expect(after == .idle(at: launch))
        #expect(after.phase == .idle && after.drive == nil && after.leave == nil && after.schedule == nil && after.next == nil)
        #expect(after.tripName == "" && after.runID == nil)
    }

    @Test func everyRunInProgressPhaseIsReplaced() throws {
        let persistence = try library(run: nil)
        for phase in [GoPhase.armed, .driving, .atStop, .betweenStops, .paused] {
            let snapshots = InMemorySnapshotStore(inProgress(phase))
            persistence.replaceAbandonedWidgetSnapshot(in: snapshots, at: launch)
            #expect(snapshots.read() == .idle(at: launch), "\(phase)")
        }
    }

    @Test func aPausedSnapshotWithNoActiveRunBecomesIdle() throws {
        let persistence = try library(run: .finished)   // the trip's only run is over
        let snapshots = InMemorySnapshotStore(inProgress(.paused))
        persistence.replaceAbandonedWidgetSnapshot(in: snapshots, at: launch)
        #expect(snapshots.read() == .idle(at: launch))
    }

    /// The file on disk is rewritten: read back, it is the idle snapshot. (JSONEncoder does not promise one key order for two encodes,
    /// so this compares decoded values; the tests that leave a file alone compare its bytes before and after.)
    @Test func theFileOnDiskBecomesTheIdleSnapshot() throws {
        let persistence = try library(run: nil)
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = AppGroupSnapshotStore(directory: dir)
        try file.write(inProgress(.driving))
        #expect(file.read()?.drive?.driveMeters == 41_300)
        let before = try #require(bytes(file))
        persistence.replaceAbandonedWidgetSnapshot(in: file, at: launch)
        #expect(bytes(file) != before)
        #expect(file.read() == .idle(at: launch))
        #expect(file.read()?.drive == nil)
    }

    /// A run whose trip is gone is not one a relaunch would resume (the same test as the engine-state sweep).
    @Test func aRunWhoseTripWasDeletedHoldsNothing() throws {
        let rig = try GoRig()
        let store = try #require(rig.store)
        let persistence = StoreRunPersistence(store: store, directory: rig.directory)
        persistence.save(PersistedRun(id: goID(900), tripID: goID(555), stateRaw: "active", startedAt: goH(8)))   // no such trip
        let snapshots = InMemorySnapshotStore(inProgress(.driving, tripID: goID(555)))
        persistence.replaceAbandonedWidgetSnapshot(in: snapshots, at: launch)
        #expect(snapshots.read() == .idle(at: launch))
    }

    // MARK: Left alone

    @Test func anActiveRunLeavesTheFileByteForByte() throws {
        for state in [StoredRunState.armed, .active, .paused] {
            let persistence = try library(run: state)
            let dir = directory()
            defer { try? FileManager.default.removeItem(at: dir) }
            let file = AppGroupSnapshotStore(directory: dir)
            try file.write(inProgress(.driving))
            let before = try #require(bytes(file))
            persistence.replaceAbandonedWidgetSnapshot(in: file, at: launch)
            #expect(bytes(file) == before, "\(state)")
        }
    }

    @Test func anActiveRunWritesNothingToTheStore() throws {
        let persistence = try library(run: .active)
        let snapshots = InMemorySnapshotStore(inProgress(.driving))
        persistence.replaceAbandonedWidgetSnapshot(in: snapshots, at: launch)
        #expect(snapshots.writeCount == 0 && snapshots.read() == inProgress(.driving))
    }

    @Test func oneActiveRunAmongSeveralTripsKeepsTheFile() throws {
        let rig = try GoRig()
        let store = try #require(rig.store)
        let day = LocalDay(year: 2027, month: 1, day: 15)
        let a = store.trips.create(name: "A", startDay: day, dayCount: 1)
        let b = store.trips.create(name: "B", startDay: day, dayCount: 1)
        store.runs.createRun(id: goID(901), forTrip: a.id, state: .finished)
        store.runs.createRun(id: goID(902), forTrip: b.id, state: .active)
        let persistence = StoreRunPersistence(store: store, directory: rig.directory)
        let snapshots = InMemorySnapshotStore(inProgress(.driving, tripID: b.id, runID: goID(902)))
        persistence.replaceAbandonedWidgetSnapshot(in: snapshots, at: launch)
        #expect(snapshots.writeCount == 0)
        #expect(snapshots.read()?.drive?.driveSeconds == 2_460)
    }

    /// "Trip complete" is existing behaviour and its file holds no drive.
    @Test func aFinishedSnapshotIsLeftByteForByte() throws {
        let persistence = try library(run: .finished)
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = AppGroupSnapshotStore(directory: dir)
        try file.write(finished())
        let before = try #require(bytes(file))
        persistence.replaceAbandonedWidgetSnapshot(in: file, at: launch)
        #expect(bytes(file) == before)
        #expect(file.read()?.phase == .finished)
    }

    @Test func anIdleSnapshotIsNotRewritten() throws {
        let persistence = try library(run: nil)
        let earlier = GoSnapshot.idle(at: goH(2))
        let snapshots = InMemorySnapshotStore(earlier)
        persistence.replaceAbandonedWidgetSnapshot(in: snapshots, at: launch)
        #expect(snapshots.writeCount == 0 && snapshots.read() == earlier)
    }

    @Test func aMissingFileStaysMissing() throws {
        let persistence = try library(run: nil)
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = AppGroupSnapshotStore(directory: dir)
        persistence.replaceAbandonedWidgetSnapshot(in: file, at: launch)
        #expect(!FileManager.default.fileExists(atPath: file.fileURL.path))
        let memory = InMemorySnapshotStore()
        persistence.replaceAbandonedWidgetSnapshot(in: memory, at: launch)
        #expect(memory.writeCount == 0 && memory.read() == nil)
    }

    @Test func aFileThatDoesNotDecodeIsLeftAlone() throws {
        let persistence = try library(run: nil)
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = AppGroupSnapshotStore(directory: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let junk = Data("{\"version\": 1, \"phase\": \"driving\", \"this is\": not json".utf8)
        try junk.write(to: file.fileURL)
        persistence.replaceAbandonedWidgetSnapshot(in: file, at: launch)
        #expect(bytes(file) == junk)
        // A file from a newer version of the app is the same: the reader cannot show it either.
        var newer = inProgress(.driving)
        newer.version = GoSnapshot.currentVersion + 1
        let newerData = try encoded(newer)
        try newerData.write(to: file.fileURL)
        persistence.replaceAbandonedWidgetSnapshot(in: file, at: launch)
        #expect(bytes(file) == newerData)
    }
}
