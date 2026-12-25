import Foundation
import CoreData
import SwiftData
import Testing
import IterModel
@testable import IterStore

/// V5 to V6 (DESIGN 1.7) from a V5 store this suite builds with the frozen V5 classes. Never the real store.
@Suite struct V5toV6Tests {
    static func at(_ seconds: Int) -> Date { Date(timeIntervalSinceReferenceDate: 790_000_000 + TimeInterval(seconds)) }
    let fixedNow = Date(timeIntervalSinceReferenceDate: 800_000_000)

    // Something in every V5 column: a filed, pinned trip with a light, a lodging and a waypoint stop, a start place and a transfer
    // timing; an unfiled trip with none; a saved place filed in a location folder.
    static let tripFolder = Folder(id: UUID(), name: "Fall 🍂", kind: .trips, sortOrder: 1, createdAt: at(1), updatedAt: at(2),
                                   isPinned: true, pinnedAt: at(3))
    static let placeFolder = Folder(id: UUID(), name: "Utah", kind: .locations, sortOrder: 0, createdAt: at(4), updatedAt: at(5))
    static let arch = Place(id: UUID(), curatedID: "delicate-arch", externalID: "ext-1", name: "Delicate Arch 北極", locality: "Utah, US",
                            coordinate: Coordinate(latitude: 38.7436, longitude: -109.4993), timeZoneIdentifier: "America/Denver",
                            category: .landscape, bestLight: [.sunset, .night], facing: 110, blurb: "blurb", notes: "notes\nline",
                            walkInMinutes: 50, elevationMeters: 1480.5, popularity: 94, tags: ["arch", "hike"], origin: .curated,
                            isSaved: true, folderID: placeFolder.id, sortOrder: 2, isPinned: true, pinnedAt: at(6), createdAt: at(7),
                            updatedAt: at(8), sources: ["osm", "wikipedia"],
                            citations: [Citation(source: "wikipedia", url: URL(string: "https://example.org/arch"), title: "Arch",
                                                 retrievedAt: at(9), licence: LicenceTag(key: "cc-by-sa", mayStore: true))],
                            verification: .confirmed, discoveredAt: at(10),
                            horizon: HorizonProfile(azimuthStepDegrees: 10, elevationsDegrees: (0..<36).map { Double($0) / 4 }))
    static let moab = Place(id: UUID(), name: "Lodging in Moab", coordinate: Coordinate(latitude: 38.5733, longitude: -109.5498),
                            timeZoneIdentifier: "America/Denver", category: .street, origin: .user, createdAt: at(11), updatedAt: at(12))
    static let canyon = Trip(id: UUID(), name: "Canyon Country", startDay: LocalDay(year: 2026, month: 12, day: 8), dayCount: 3,
                             stops: [Stop(id: UUID(), place: arch, dayIndex: 0, session: .goldenEvening, setUpBufferMinutes: 35, note: "n"),
                                     Stop(id: UUID(), place: moab, dayIndex: 0, session: .night, fixedArrival: LocalTime(hour: 21, minute: 0),
                                          kind: .lodging),
                                     Stop(id: UUID(), place: arch, dayIndex: 2, session: .goldenMorning, driveNote: "Fuel in Hanksville",
                                          dwellMinutes: 20, kind: .waypoint)],
                             notes: "Four days", transferTimings: [2: .eveningBefore], folderID: tripFolder.id, sortOrder: 3,
                             isPinned: true, pinnedAt: at(13), createdAt: at(14), updatedAt: at(15), startPlaceID: moab.id)
    static let dayTrip = Trip(id: UUID(), name: "Day trip", startDay: LocalDay(year: 2027, month: 1, day: 2), dayCount: 1,
                              createdAt: at(16), updatedAt: at(17))
    static let runID = UUID(), stopVisitID = UUID(), deletedTripID = UUID(), peerID = UUID()

    /// Trip mode's, the tombstone's and the sync peer's records, which V6 does not change.
    static func writeOtherRecords(_ context: ModelContext) {
        let run = IterSchemaV5.TripRunRecord(id: runID)
        context.insert(run)
        run.tripID = canyon.id
        run.stateRaw = "paused"
        run.startedAt = at(20)
        run.currentStopID = canyon.stops[1].id
        run.updatedAt = at(21)
        let visit = IterSchemaV5.StopVisitRecord(id: stopVisitID)
        context.insert(visit)
        visit.runID = runID
        visit.stopID = canyon.stops[0].id
        visit.statusRaw = "done"
        visit.arrivedAt = at(22)
        visit.updatedAt = at(23)
        let tombstone = IterSchemaV5.DeletionRecord()
        context.insert(tombstone)
        tombstone.entityRaw = "trip"
        tombstone.entityID = deletedTripID
        tombstone.deletedAt = at(24)
        let peer = IterSchemaV5.SyncPeerRecord(id: peerID)
        context.insert(peer)
        peer.peerName = "iPhone"
        peer.lastSentToken = "token-7"
        peer.pairingKeyRef = "pairing-1"
    }

    func writeV5Store() throws -> URL {
        let dir = try TestSupport.makeTempDirectory("iter-v5")
        try Self.writeV5Copy(trips: [Self.canyon, Self.dayTrip], places: [Self.arch], folders: [Self.tripFolder, Self.placeFolder],
                             to: dir, extra: Self.writeOtherRecords)
        return dir
    }

    /// Writes the V5 store with the frozen V5 classes in a folder of its own, then copies the store's files into `dir`, the folder the tests
    /// hash and open. These tests need a V5 store with frames in its WAL, as an app that was killed leaves it, and nothing but the opener may
    /// touch the copy. So the writer's container is held open across the copy (a close checkpoints the WAL and empties it, and when that
    /// close came was up to Core Data: three of these tests failed three runs in five), and its late close lands on the scratch original,
    /// which is removed afterwards. The `#require` pins the claim: a copy with an empty `-wal` fails loudly instead of weakening the tests.
    static func writeV5Copy(trips: [Trip], places: [Place] = [], folders: [Folder] = [], to dir: URL, named name: String = "Iter.store",
                            extra: (ModelContext) -> Void = { _ in }) throws {
        let writerDir = try TestSupport.makeTempDirectory("iter-v5-writer")
        defer { try? FileManager.default.removeItem(at: writerDir) }
        let writer = try V5Writer.write(trips: trips, places: places, folders: folders, to: writerDir.appending(path: name), extra: extra)
        try withExtendedLifetime(writer) {
            for suffix in ["", "-wal", "-shm"] {
                let source = writerDir.appending(path: name + suffix)
                if FileManager.default.fileExists(atPath: source.path) {
                    try FileManager.default.copyItem(at: source, to: dir.appending(path: name + suffix))
                }
            }
        }
        let walBytes = (try? dir.appending(path: name + "-wal").resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        try #require(walBytes > 0, "the copied V5 store's -wal is empty, so these tests would no longer prove the opener leaves a WAL untouched")
    }

    func byID<T: Identifiable>(_ values: [T]) -> [T] where T.ID == UUID { values.sorted { $0.id.uuidString < $1.id.uuidString } }

    @MainActor @Test func everyRecordSurvivesWithTheNewFieldsAtTheirDefaults() throws {
        let dir = try writeV5Store()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v5)
        do {
            let container = try IterStoreSchema.makeContainer(url: url)
            let library = LibraryStore(container: container, clock: { [fixedNow] in fixedNow })
            let snapshot = library.librarySnapshot()
            // Every V5 column of every trip, stop, place and folder, through the values; `costs` at its default is part of each.
            #expect(byID(snapshot.trips) == byID([Self.canyon, Self.dayTrip]))
            #expect(byID(snapshot.places) == byID([Self.arch, Self.moab]))
            #expect(byID(snapshot.folders) == byID([Self.tripFolder, Self.placeFolder]))
            #expect(snapshot.trips.allSatisfy { $0.costs == StoredTripCosts() && $0.stops.allSatisfy { $0.costs == StoredStopCosts() } })
            // No day setting is written by the migration: nil, which reads as the defaults (8:00 AM, 8 h, no latest arrival, Morning
            // Of), never 480 stored in their place. The transfers read as before.
            let canyon = try #require(snapshot.trips.first { $0.id == Self.canyon.id })
            let costs = try #require(canyon.costs)
            #expect(costs.dayStartMinutes == nil && costs.drivingLimitMinutes == nil && costs.latestArrivalMinutes == nil
                    && costs.transferTimingDefaultRaw == nil && costs.dayStartOverrides.isEmpty)
            #expect(canyon.transferTimingDefault == .morning)
            #expect((0..<3).map { canyon.transferTiming(intoDay: $0) } == [.morning, .morning, .eveningBefore])
            #expect(library.costs.vehicles().isEmpty)
            let records = try library.context.fetch(FetchDescriptor<TripRecord>())
            #expect(records.allSatisfy { $0.dayStartOverridesRaw == "" && !$0.avoidTolls && !$0.avoidHighways && $0.fuelReservePercent == nil })
            #expect(try library.context.fetch(FetchDescriptor<StopRecord>()).allSatisfy { !$0.isSkipped && $0.roleRaw == nil })

            let run = try #require(try library.context.fetch(FetchDescriptor<TripRunRecord>()).first)
            #expect(run.id == Self.runID && run.tripID == Self.canyon.id && run.stateRaw == "paused" && run.startedAt == Self.at(20)
                    && run.currentStopID == Self.canyon.stops[1].id && run.updatedAt == Self.at(21))
            let visit = try #require(try library.context.fetch(FetchDescriptor<StopVisitRecord>()).first)
            #expect(visit.id == Self.stopVisitID && visit.runID == Self.runID && visit.statusRaw == "done" && visit.arrivedAt == Self.at(22))
            #expect(library.deletions.all() == [LibraryTombstone(entity: .trip, id: Self.deletedTripID, deletedAt: Self.at(24))])
            let peer = try #require(try library.context.fetch(FetchDescriptor<SyncPeerRecord>()).first)
            #expect(peer.id == Self.peerID && peer.peerName == "iPhone" && peer.lastSentToken == "token-7" && peer.pairingKeyRef == "pairing-1")
        }
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url, options: nil)
        #expect(metadata[NSStoreModelVersionIdentifiersKey] as? [String] == ["6.0.0"])
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v6)
    }

    @Test func theOpenerBacksUpAV5StoreBeforeItsFirstV6Open() throws {
        let dir = try writeV5Store()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
        let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let before = try TestSupport.storeHashes(dir: dir)
        let now = fixedNow
        let folder: URL
        do {
            let outcome = try StoreOpener(storeURL: url, backupsDirectory: backups, clock: { now }, scratchDirectory: scratch).open()
            folder = try #require(outcome.backupFolder)
            #expect(outcome.recovered == nil && outcome.activeURL == url)
            #expect(try ModelContext(outcome.container).fetch(FetchDescriptor<TripRecord>()).map(\.name).sorted() == ["Canyon Country", "Day trip"])
        }
        #expect(folder.lastPathComponent == StoreBackup.folderName(for: now, prefix: "pre-v6-"))
        // The raw files as they were, one `.iter` per trip, the version found, and nothing left in the scratch folder.
        #expect(try TestSupport.storeHashes(dir: folder) == before)
        let iterFiles = TestSupport.names(in: folder).filter { $0.hasSuffix(".iter") }
        let names = try iterFiles.map { try ITERFileV1.decode(Data(contentsOf: folder.appending(path: $0))).plan.name }
        #expect(names.sorted() == ["Canyon Country", "Day trip"])
        let info = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: "backup.json"))) as? [String: Any]
        #expect(info?["schemaVersionFound"] as? String == "5.0.0")
        // Every entity counted.
        #expect(info?["counts"] as? [String: Int] == ["trips": 2, "stops": 3, "places": 2, "folders": 2, "runs": 1, "visits": 1,
                                                      "tombstones": 1, "syncPeers": 1, "vehicles": 0])
        #expect(TestSupport.names(in: scratch).isEmpty)
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v6)
        // Opened again, it is current: no second backup.
        let again = try StoreOpener(storeURL: url, backupsDirectory: backups, clock: { now }, scratchDirectory: scratch).open()
        #expect(again.backupFolder == nil)
        #expect(TestSupport.names(in: backups) == [folder.lastPathComponent])
    }

    /// The copy is opened on V6 before the real store is: if V6 cannot open it, the store is not touched and no backup is left.
    @Test func aV5StoreV6CannotOpenIsLeftUntouched() throws {
        struct Refused: Error {}
        let dir = try writeV5Store()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
        let before = try TestSupport.storeHashes(dir: dir)
        let containers = StoreContainerFactory(openCurrent: { _ in throw Refused() }, openLegacyV4: StoreContainerFactory.live.openLegacyV4)
        let opener = StoreOpener(storeURL: url, backupsDirectory: backups, containers: containers, scratchDirectory: dir)
        do {
            _ = try opener.open()
            Issue.record("a V5 store was opened although its copy could not be")
        } catch StoreOpenError.backupFailed(_) {
        } catch {
            Issue.record("unexpected \(error)")
        }
        #expect(try TestSupport.storeHashes(dir: dir) == before)
        #expect(TestSupport.names(in: backups).filter { $0.hasPrefix("pre-v6-") }.isEmpty)
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v5)
    }

    /// No recovery for a store at V5 or later: the copy opens, the real open fails, and the app stops with `openFailed`. No manifest,
    /// no recovered store; the backup is kept; the opener adds no change of its own (the store's bytes, still V5). The injected
    /// failure comes before anything migrates.
    @Test func aV5StoreWhoseRealOpenFailsStopsAndWritesNoManifest() throws {
        let dir = try writeV5Store()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
        let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let before = try TestSupport.storeHashes(dir: dir)
        let opener = StoreOpener(storeURL: url, backupsDirectory: backups, containers: .failingCurrent(for: url), scratchDirectory: scratch)
        do {
            _ = try opener.open()
            Issue.record("a V5 store whose open failed was not stopped")
        } catch StoreOpenError.openFailed(_) {
        } catch {
            Issue.record("unexpected \(error)")
        }
        #expect(try TestSupport.storeHashes(dir: dir) == before)
        #expect(!TestSupport.names(in: dir).contains { $0.contains("recovered") || $0 == RecoveryManifest.fileName })
        #expect(TestSupport.names(in: backups).filter { $0.hasPrefix("pre-v6-") }.count == 1)
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v5)
    }

    /// A manifest naming a V5 store (a store the V5 app recovered): it is backed up before it is migrated,
    /// never migrated with no backup.
    @Test func aManifestNamingAV5StoreIsBackedUpBeforeItIsMigrated() throws {
        let dir = try TestSupport.makeTempDirectory("iter-v5-manifest")
        defer { try? FileManager.default.removeItem(at: dir) }
        let activeName = "Iter-recovered-2026-12-01-101500.store"
        try Self.writeV5Copy(trips: [Self.dayTrip], to: dir, named: activeName)
        let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
        let manifest = RecoveryManifest(activeFileName: activeName, originalFileName: "Iter.store",
                                        backupFolder: backups.appending(path: "pre-v5-2026-12-01-101500").path,
                                        recoveredAt: Self.at(30), noticeShown: true, skippedFiles: [])
        try RecoveryManifest.encoder().encode(manifest).write(to: dir.appending(path: RecoveryManifest.fileName))
        let before = try TestSupport.storeHashes(dir: dir, storeName: activeName)
        let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let now = fixedNow
        do {
            let outcome = try StoreOpener(storeURL: dir.appending(path: "Iter.store"), backupsDirectory: backups, clock: { now },
                                          scratchDirectory: scratch).open()
            #expect(outcome.activeURL.lastPathComponent == activeName)
            #expect(try ModelContext(outcome.container).fetch(FetchDescriptor<TripRecord>()).map(\.name) == ["Day trip"])
        }
        let folder = backups.appending(path: StoreBackup.folderName(for: now, prefix: "pre-v6-"), directoryHint: .isDirectory)
        #expect(try TestSupport.storeHashes(dir: folder, storeName: activeName) == before)
        #expect(try StoreSchemaDetector.detect(storeURL: dir.appending(path: activeName)) == .v6)
    }

    /// An old app's store whose real open gets through its first stage and then fails (V4 to V5 committed, then V5 to V6 failing,
    /// both made here by hand): the open stops with `openFailed` and the store stays at V5. No recovered store, no manifest; the
    /// backup is kept.
    @Test func anOldStoreHalfUpgradedByAFailedOpenStopsWithoutRecovery() throws {
        let dir = try TestSupport.copyFixtureStore("v4-realistic")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Iter.store")
        let backups = dir.appending(path: "Backups", directoryHint: .isDirectory)
        let scratch = dir.appending(path: "scratch", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let real = url.standardizedFileURL
        let halfway = StoreContainerFactory(
            openCurrent: { requested in
                guard requested.standardizedFileURL == real else { return try StoreContainerFactory.live.openCurrent(requested) }
                let schema = Schema(versionedSchema: IterSchemaV5.self)
                _ = try ModelContainer(for: schema, migrationPlan: V6DowngradeTests.PlanToV5.self,
                                       configurations: [ModelConfiguration(schema: schema, url: requested, cloudKitDatabase: .none)])
                throw InjectedFailure(label: "the V5 to V6 stage")
            },
            openLegacyV4: StoreContainerFactory.live.openLegacyV4)
        let now = fixedNow
        let opener = StoreOpener(storeURL: url, backupsDirectory: backups, clock: { now }, containers: halfway, scratchDirectory: scratch)
        #expect { try opener.open() } throws: { error in
            if case StoreOpenError.openFailed = error { true } else { false }
        }
        #expect(try StoreSchemaDetector.detect(storeURL: url) == .v5)
        #expect(!TestSupport.names(in: dir).contains { $0.contains("recovered") || $0 == RecoveryManifest.fileName })
        #expect(TestSupport.names(in: backups).count == 1, "the backup is kept")
    }

    @Test func v6IsTheLastStepAndLightweight() {
        #expect(IterMigrationPlan.schemas.count == 6)
        #expect(IterMigrationPlan.schemas.last.map { ObjectIdentifier($0) } == ObjectIdentifier(IterSchemaV6.self))
        #expect(IterMigrationPlan.stages.count == 5)
        #expect(IterMigrationPlan.stages.allSatisfy { if case .lightweight = $0 { true } else { false } })
        #expect(IterSchemaV6.versionIdentifier == Schema.Version(6, 0, 0))
        #expect(StoreSchemaVersion.current == .v6 && StoreSchemaVersion.current.versionString == "6.0.0")
    }
}
