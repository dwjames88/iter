import Foundation
import CoreData
import SwiftData
import IterModel
@testable import IterStore

/// A clock that moves one second on every read, from a fixed start, so every stamp the store makes is the same on every run.
final class V5FixtureClock: @unchecked Sendable {
    private var now: Date
    init(start: Date) { now = start }

    func read() -> Date {
        defer { now = now.addingTimeInterval(1) }
        return now
    }
}

/// The fixed ids and dates of the v5 fixture. All content is invented: no real person, address or booking.
enum V5FixtureData {
    enum Kind: UInt8 { case folder = 1, place, trip, stop, run, visit, deletion, peer }

    /// `F5<kind>-0000-4000-8000-0000000000<nn>`: readable and impossible to mistake for a random id.
    static func id(_ kind: Kind, _ n: UInt8) -> UUID {
        UUID(uuid: (0xF5, 0x00, 0x00, kind.rawValue, 0x00, 0x00, 0x40, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, n))
    }

    static func isFixed(_ id: UUID) -> Bool { id.uuid.0 == 0xF5 && id.uuid.1 == 0 && id.uuid.2 == 0 && id.uuid.6 == 0x40 }

    /// A UTC instant.
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// The store clock starts here and ticks one second per read.
    static let clockStart = date(2026, 11, 30, 12, 0)
    /// What the open that writes `expected.json` reads as "now" (it stamps the flattened folders with it).
    static let openedAt = date(2026, 12, 1, 12, 0)
    /// Every date in the fixture is before this. A date at or after it is `Date.now` leaking in, which would make a second run differ.
    static let latestAllowed = date(2026, 12, 2)

    static let writtenBy = "V5FixtureWriter: the live IterSchemaV5 classes through LibraryStore's public API (rebuild eb15d892); fixed ids F5xxxxxx-0000-4000-8000-..., fixed clock from 2026-11-30T12:00:00Z; written once"
}

/// Everything one writer run produces. The store folder holds `Iter.store` (+ `-wal`, `-shm`) as left when every container is released.
struct V5FixtureOutput {
    var storeFolder: URL
    var asWritten: V5Dump
    var expected: V5Dump
    var hashes: Data
    /// Sizes of the three store files as released.
    var fileSizes: [String: Int]
    /// The columns that no repository can reach, and the direct write used for each.
    var directWrites: [String]
}

/// Writes the v5 fixture store with today's code. The store is filled through `LibraryStore`'s repositories, the way the app
/// does it; the only direct record writes are the ones listed in `directWrites` (no repository reaches those columns) and the
/// final re-assignment of ids (the repositories give every new record a random id, and the fixture must be the same on every run).
@MainActor
enum V5FixtureWriter {
    typealias D = V5FixtureData

    /// Builds the store in `workDirectory` (a sandbox folder), reads it back twice, and returns what a caller would commit.
    static func run(in workDirectory: URL) async throws -> V5FixtureOutput {
        try V5Sandbox.requireInsideTemp(workDirectory)
        let storeFolder = workDirectory.appending(path: "written", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: storeFolder, withIntermediateDirectories: true)
        let storeURL = storeFolder.appending(path: "Iter.store")
        try V5Sandbox.requireInsideTemp(storeURL)

        var directWrites: [String] = []
        do {
            let container = try IterStoreSchema.makeContainer(url: storeURL)
            let clock = V5FixtureClock(start: D.clockStart)
            let store = LibraryStore(container: container, clock: { clock.read() })
            try fill(store, directWrites: &directWrites)
            store.flush()
            if let failure = store.lastSaveError { throw V5SandboxError(description: "the last save failed: \(failure)") }
        }
        // `LibraryStore` schedules a save task that holds it until it runs; let those run so every container is released.
        for _ in 0..<8 { await Task.yield() }

        var fileSizes: [String: Int] = [:]
        for name in V5Committed.storeFiles {
            let attributes = try? FileManager.default.attributesOfItem(atPath: storeFolder.appending(path: name).path)
            fileSizes[name] = (attributes?[.size] as? Int) ?? -1
        }

        // Read 1: the written files, with the plain container and no fixup, before anything else opens them.
        let asWrittenDir = try V5Sandbox.copyStore(from: storeFolder, label: "as-written")
        defer { try? FileManager.default.removeItem(at: asWrittenDir) }
        let asWrittenURL = asWrittenDir.appending(path: "Iter.store")
        let asWrittenMetadata = try V5FixtureHashes.metadata(ofStoreAt: asWrittenURL)
        let asWritten: V5Dump
        do {
            let container = try IterStoreSchema.makeContainer(url: asWrittenURL)
            let context = ModelContext(container)
            asWritten = try V5Dump.read(from: context, fixture: "v5", writtenSchemaVersion: "5.0.0", generator: D.writtenBy,
                                        flattenedFolderIDs: try V5Dump.nestedFolderIDs(in: context))
        }

        // Read 2: a second, fresh copy opened the way the app opens a store (`StoreOpener`, which flattens), with a fixed clock.
        let openedDir = try V5Sandbox.copyStore(from: storeFolder, label: "expected")
        defer { try? FileManager.default.removeItem(at: openedDir) }
        let openedURL = openedDir.appending(path: "Iter.store")
        let expected: V5Dump
        let afterOpenMetadata: V5FixtureHashes.StoreMetadata
        do {
            let openedAt = D.openedAt
            let opener = StoreOpener(storeURL: openedURL, backupsDirectory: openedDir.appending(path: "Backups", directoryHint: .isDirectory),
                                     clock: { openedAt }, scratchDirectory: openedDir.appending(path: "scratch", directoryHint: .isDirectory))
            try FileManager.default.createDirectory(at: opener.scratchDirectory, withIntermediateDirectories: true)
            let outcome = try opener.open()
            guard outcome.backupFolder == nil, outcome.recovered == nil else {
                throw V5SandboxError(description: "the written store was not opened as current: backup \(String(describing: outcome.backupFolder))")
            }
            expected = try V5Dump.read(from: ModelContext(outcome.container), fixture: "v5", writtenSchemaVersion: "5.0.0",
                                       generator: D.writtenBy, flattenedFolderIDs: asWritten.flattenedFolderIDs)
        }
        for _ in 0..<4 { await Task.yield() }
        afterOpenMetadata = try V5FixtureHashes.metadata(ofStoreAt: openedURL)

        guard let model = V5FixtureHashes.liveModel() else { throw V5SandboxError(description: "no Core Data model for IterSchemaV5") }
        let hashes = try V5FixtureHashes.document(model: model, asWritten: asWrittenMetadata, afterOpen: afterOpenMetadata)
        try selfCheck(asWritten: asWritten, expected: expected)
        return V5FixtureOutput(storeFolder: storeFolder, asWritten: asWritten, expected: expected, hashes: hashes,
                               fileSizes: fileSizes, directWrites: directWrites)
    }

    /// What must hold of any run, whatever the machine: the counts, fixed ids, and no leaked `Date.now`.
    private static func selfCheck(asWritten: V5Dump, expected: V5Dump) throws {
        func fail(_ text: String) -> V5SandboxError { V5SandboxError(description: "writer self-check: \(text)") }
        let counts = [expected.folders.count, expected.places.count, expected.trips.count, expected.stops.count,
                      expected.tripRuns.count, expected.stopVisits.count, expected.deletions.count, expected.syncPeers.count]
        guard counts == [5, 6, 5, 16, 2, 2, 3, 1] else { throw fail("record counts \(counts)") }
        guard asWritten.flattenedFolderIDs == [D.id(.folder, 3), D.id(.folder, 5)] else { throw fail("nested folders \(asWritten.flattenedFolderIDs)") }
        if let loose = expected.allIDs.first(where: { !D.isFixed($0) }) { throw fail("a record kept a random id: \(loose)") }
        let latest = D.latestAllowed.timeIntervalSinceReferenceDate
        var stamps: [Double] = []
        for f in expected.folders { stamps += [f.createdAt, f.updatedAt] + [f.pinnedAt].compactMap { $0 } }
        for p in expected.places { stamps += [p.createdAt, p.updatedAt] + [p.pinnedAt, p.discoveredAt].compactMap { $0 } }
        for t in expected.trips { stamps += [t.createdAt, t.updatedAt] + [t.pinnedAt].compactMap { $0 } }
        for r in expected.tripRuns { stamps += [r.updatedAt] + [r.startedAt, r.endedAt].compactMap { $0 } }
        for v in expected.stopVisits {
            stamps += [v.updatedAt] + [v.departedForAt, v.arrivedAt, v.leftAt, v.plannedLeaveBy, v.plannedArrival].compactMap { $0 }
        }
        stamps += expected.deletions.map(\.deletedAt) + expected.syncPeers.compactMap(\.lastSyncAt)
        if let late = stamps.first(where: { $0 >= latest }) { throw fail("a date at or after the cut-off (Date.now leaked): \(late)") }
    }

    // MARK: - Filling the store

    private static func fill(_ store: LibraryStore, directWrites: inout [String]) throws {
        func record<T>(_ value: T?, _ what: String) throws -> T {
            guard let value else { throw V5SandboxError(description: "missing \(what)") }
            return value
        }
        let day = { (m: Int, d: Int) in LocalDay(year: 2026, month: m, day: d) }

        // ---- Folders (public API). The trips folders are created in the order Fall, Zebra, Alpine so that flattening
        // Alpine (nested under Fall at the end) renumbers them.
        let fFall = store.folders.create(name: "Fall Trips 🍂", kind: .trips)
        let fZebra = store.folders.create(name: "Zebra Trips", kind: .trips)
        let fAlpine = store.folders.create(name: "Älpine Archive", kind: .trips)
        let fSpots = store.folders.create(name: "Favourite Spots 📍", kind: .locations)
        let fLookouts = store.folders.create(name: "Lookouts", kind: .locations)
        let fDoomed = store.folders.create(name: "Doomed Folder", kind: .trips)
        store.folders.setPinned(fFall, true)

        // ---- Places
        let mesa = try record(CuratedSpots.spot(id: "mesa-arch"), "curated mesa-arch")
        let delicate = try record(CuratedSpots.spot(id: "delicate-arch"), "curated delicate-arch")
        let user = store.places.createUserSpot(
            name: "Zürich Überblick 北极光 🌌", locality: "Sample County, UT", coordinate: Coordinate(latitude: 38.6123, longitude: -109.5011),
            timeZoneIdentifier: "America/Denver", category: .astro, bestLight: [.night, .sunset],
            notes: "Invented viewpoint for the fixture.\nSecond line, with a tab\tand ünïcode.", walkInMinutes: 15)
        let user2 = store.places.createUserSpot(
            name: "Ünterwegs Rast", locality: "Sample County, AZ", coordinate: Coordinate(latitude: 36.9041, longitude: -111.4558),
            timeZoneIdentifier: "America/Phoenix", category: .desert, bestLight: [.sunrise], notes: "Invented rest stop.", walkInMinutes: 3)
        let doomedSpot = store.places.createUserSpot(
            name: "Doomed Spot", coordinate: Coordinate(latitude: 40.0, longitude: -105.0), timeZoneIdentifier: "America/Denver")
        let maps = Place(
            id: D.id(.place, 4), externalID: "FIXTURE-MAPITEM-0001", name: "Hollow Pine Pullout 🌲", locality: "Sample County, CA",
            coordinate: Coordinate(latitude: 36.5702, longitude: -121.9488), timeZoneIdentifier: "America/Los_Angeles",
            category: .coast, bestLight: [.sunset, .night], facing: 262.5, blurb: "A made-up roadside pullout.",
            notes: "Invented. No real address or booking.", walkInMinutes: 12, elevationMeters: 87.25, popularity: 77,
            tags: ["pullout", "fixture", "coast"], origin: .appleMaps)
        let scout = Place(
            id: D.id(.place, 5), externalID: "scout-fixture-0042", name: "Café Lumière Rooftop ☕️", locality: "Sample City, FR",
            coordinate: Coordinate(latitude: 48.8584, longitude: 2.2945), timeZoneIdentifier: "Europe/Paris", category: .urban,
            bestLight: [.blueHour, .midday], facing: 12, blurb: "An invented rooftop.", walkInMinutes: 5, elevationMeters: 35,
            popularity: 31, tags: ["rooftop", "fixture"], origin: .scout)
        let doomedMaps = Place(
            id: D.id(.place, 8), externalID: "FIXTURE-MAPITEM-0099", name: "Doomed Pullout", locality: "Sample County, NV",
            coordinate: Coordinate(latitude: 39.0, longitude: -117.0), timeZoneIdentifier: "America/Los_Angeles", category: .landscape,
            origin: .appleMaps)
        store.flush()

        // ---- Trip 1: five days, all three stop kinds, two evening-before transfers, a start place (set later), pinned.
        let t1 = store.trips.create(name: "Ünïcode Canyon Loop ✨", startDay: day(10, 10), dayCount: 5)
        let s1 = store.trips.addStop(mesa, to: t1, day: 0, session: .goldenMorning)
        let s2 = store.trips.addStop(maps, to: t1, day: 0, session: .blueEvening)
        let s3 = store.trips.addStop(user.value(), to: t1, day: 1, session: .night)
        let s4 = store.trips.addStop(delicate, to: t1, day: 1, session: .night)
        let s5 = store.trips.addStop(scout, to: t1, day: 3, session: .blueMorning)
        store.flush()
        store.trips.setBuffer(s1, minutes: 35)
        store.trips.setDwell(s1, minutes: 45)
        store.trips.setNote(s1, to: "Arrive 30 min early 🌅")
        store.trips.setDriveNote(s1, to: "Park at the north lot; about 20 minutes from the junction.")
        store.trips.setKind(s2, to: .waypoint)
        store.trips.setDwell(s2, minutes: 20)
        store.trips.setFixedArrival(s2, to: LocalTime(hour: 11, minute: 30))
        store.trips.setDriveNote(s2, to: "Fuel up before the pullout.")
        store.trips.setKind(s3, to: .lodging)
        store.trips.setDwell(s3, minutes: 600)
        store.trips.setFixedArrival(s3, to: LocalTime(hour: 18, minute: 0))
        store.trips.setBuffer(s3, minutes: 0)
        store.trips.setNote(s3, to: "Check-in is invented; nothing is booked.")
        store.trips.setBuffer(s4, minutes: 5)
        store.trips.setSession(s4, to: .blueEvening)
        store.trips.setBuffer(s5, minutes: 45)
        store.trips.setNote(s5, to: "Rooftop, 北京时间 not used.")
        store.trips.setDriveNote(s5, to: "Tram from the old town.")
        store.trips.setTransferTiming(t1, intoDay: 2, to: .eveningBefore)
        store.trips.setTransferTiming(t1, intoDay: 4, to: .eveningBefore)
        store.trips.setNotes(t1, to: "Invented fixture trip.\nSecond line with ünïcode and 🧭")
        store.trips.setPinned(t1, true)
        // `timeZonePolicyRaw`: no repository writes it, and `TimeZonePolicy` has the one case `spot`, so a value other than
        // "spot" cannot be produced by typed code at all. Set the column itself. `TripRecord.value()` reads it as `.spot`.
        t1.timeZonePolicyRaw = "home"
        directWrites.append("TripRecord.timeZonePolicyRaw = \"home\" on trip 1 (and, through duplicate, trip 6): no repository sets it and TimeZonePolicy has only `spot`")

        // ---- Trip 2: three days, filed in the pinned folder.
        let t2 = store.trips.create(name: "Coastal Weekend 🌊", startDay: day(11, 6), dayCount: 3)
        let s6 = store.trips.addStop(maps, to: t2, day: 0)
        let s7 = store.trips.addStop(mesa, to: t2, day: 2)
        store.flush()
        store.folders.moveTrips([t2], to: fFall, index: nil)

        // ---- Trip 3: no stops.
        let t3 = store.trips.create(name: "Empty Plan", startDay: LocalDay(year: 2026, month: 12, day: 1), dayCount: 1)

        // ---- Trip 4: fourteen days, filed in the folder that is nested at the end.
        let t4 = store.trips.create(name: "Fourteen Day Odyssey", startDay: LocalDay(year: 2027, month: 3, day: 1), dayCount: 14)
        let s8 = store.trips.addStop(mesa, to: t4, day: 0)
        let s9 = store.trips.addStop(user.value(), to: t4, day: 6)
        let s10 = store.trips.addStop(delicate, to: t4, day: 13)
        let s11 = store.trips.addStop(maps, to: t4, day: 13)
        store.flush()
        store.trips.setTransferTiming(t4, intoDay: 13, to: .eveningBefore)
        store.folders.moveTrips([t4], to: fAlpine, index: nil)

        // ---- Trip 5: to be deleted (tombstone), with a stop whose place nothing else uses (pruned).
        let t5 = store.trips.create(name: "Doomed Trip", startDay: LocalDay(year: 2026, month: 12, day: 24), dayCount: 2)
        let sDoomed = store.trips.addStop(doomedMaps, to: t5, day: 0)
        store.flush()

        // ---- Place state through the repositories.
        let mesaRecord = try record(s1.place, "mesa record")
        let delicateRecord = try record(s4.place, "delicate record")
        let mapsRecord = try record(s2.place, "maps record")
        let scoutRecord = try record(s5.place, "scout record")
        store.places.setSaved(mesa, true)
        store.places.setSaved(maps, true)
        store.places.setPinned(mesaRecord, true)
        store.places.setSources(mesaRecord, to: ["nps", "wikipedia"])
        store.places.setCitations(mesaRecord, to: [
            Citation(source: "wikipedia", url: URL(string: "https://example.org/fixture/mesa"), title: "Invented article",
                     retrievedAt: D.date(2026, 11, 2, 9, 30), licence: LicenceTag(key: "cc-by-sa", mayStore: true)),
            Citation(source: "nps", title: "Invented park page without a link", retrievedAt: D.date(2026, 11, 2, 9, 31)),
        ])
        store.places.setVerification(mesaRecord, to: .confirmed, discoveredAt: D.date(2026, 11, 2, 9, 29))
        store.places.setHorizon(mesaRecord, to: HorizonProfile(azimuthStepDegrees: 5, elevationsDegrees: (0..<72).map { Double($0 % 12) * 0.5 }))
        store.places.setSources(scoutRecord, to: ["osm", "wikivoyage"])
        store.places.setCitations(scoutRecord, to: [
            Citation(source: "osm", url: URL(string: "https://example.org/fixture/rooftop"), title: "Invented map entry",
                     retrievedAt: D.date(2026, 11, 3, 18, 0), licence: LicenceTag(key: "odbl", mayStore: true)),
        ])
        store.places.setVerification(scoutRecord, to: .singleSource, discoveredAt: D.date(2026, 11, 3, 17, 55))
        store.places.setSources(mapsRecord, to: ["apple.mapkit"])
        store.places.setVerification(user, to: .userPlaced)
        store.places.updatePlace(user, blurb: "Invented blurb typed by the user.")
        store.folders.movePlaces([mesaRecord, user, user2], to: fSpots, index: nil)
        var edit = PlaceEdit(mapsRecord)
        edit.folderID = fLookouts.id
        edit.isPinned = true
        edit.tags = ["pullout", "fixture", "coast", "filed"]
        store.places.editPlace(mapsRecord, edit)
        store.flush()

        // ---- Ids. Every new record got a random id; replace them all, then save, before anything refers to an id.
        fFall.id = D.id(.folder, 1)
        fZebra.id = D.id(.folder, 2)
        fAlpine.id = D.id(.folder, 3)
        fSpots.id = D.id(.folder, 4)
        fLookouts.id = D.id(.folder, 5)
        fDoomed.id = D.id(.folder, 6)
        mesaRecord.id = D.id(.place, 1)
        delicateRecord.id = D.id(.place, 2)
        user.id = D.id(.place, 3)
        user2.id = D.id(.place, 6)
        doomedSpot.id = D.id(.place, 7)
        for (n, trip) in [t1, t2, t3, t4, t5].enumerated() { trip.id = D.id(.trip, UInt8(n + 1)) }
        for (n, stop) in [s1, s2, s3, s4, s5, s6, s7, s8, s9, s10, s11, sDoomed].enumerated() { stop.id = D.id(.stop, UInt8(n + 1)) }
        directWrites.append("every record's `id` is re-assigned once, right after creation, to a fixed value (the repositories give new records random ids); nothing is created or edited that way")
        store.flush()
        guard maps.id == mapsRecord.id, scout.id == scoutRecord.id else { throw V5SandboxError(description: "a place lost its fixed id") }

        // ---- Things that refer to an id by value, written after the ids are fixed.
        store.trips.setStartPlace(t1, to: user.id)
        let t6 = store.trips.duplicate(t1, name: "Ünïcode Canyon Loop ✨ (copy)")
        t6.id = D.id(.trip, 6)
        for (n, stop) in t6.orderedStops.enumerated() { stop.id = D.id(.stop, UInt8(13 + n)) }
        store.flush()

        // ---- Deletions through the repositories: they write the tombstones.
        store.trips.delete(t5)
        store.places.deletePlace(doomedSpot)
        store.folders.delete(fDoomed)
        store.flush()
        let tombstones = try store.context.fetch(FetchDescriptor<DeletionRecord>()).sorted { $0.deletedAt < $1.deletedAt }
        for (n, tombstone) in tombstones.enumerated() { tombstone.id = D.id(.deletion, UInt8(n + 1)) }

        // ---- Trip mode: a finished run with every optional set, an armed one, and two visits.
        let started = D.date(2026, 10, 10, 13, 0)
        let run1 = store.runs.createRun(id: D.id(.run, 1), forTrip: t1.id, state: .active, startedAt: started)
        store.runs.restore(run1, state: .finished, currentStopID: s3.id, startedAt: started, endedAt: D.date(2026, 10, 14, 19, 30))
        _ = store.runs.createRun(id: D.id(.run, 2), forTrip: t2.id)
        let v1 = store.runs.upsertVisit(runID: run1.id, stopID: s1.id, .exact(
            status: .done, departedForAt: D.date(2026, 10, 10, 13, 5), arrivedAt: D.date(2026, 10, 10, 13, 40),
            leftAt: D.date(2026, 10, 10, 14, 30), plannedLeaveBy: D.date(2026, 10, 10, 13, 0), plannedArrival: D.date(2026, 10, 10, 13, 35)))
        let v2 = store.runs.upsertVisit(runID: run1.id, stopID: s2.id, .exact(
            status: .skipped, departedForAt: nil, arrivedAt: nil, leftAt: nil, plannedLeaveBy: nil,
            plannedArrival: D.date(2026, 10, 10, 15, 0)))
        v1.id = D.id(.visit, 1)
        v2.id = D.id(.visit, 2)

        // ---- The sync peer: nothing in the app writes this entity yet (no repository, no caller). Insert it.
        let peer = SyncPeerRecord(id: D.id(.peer, 1))
        store.context.insert(peer)
        peer.peerName = "Fixture iPad 🧪"
        peer.lastSyncAt = D.date(2026, 11, 20, 8, 15)
        peer.lastSentToken = "fixture-token-0001"
        peer.pairingKeyRef = "iter.pairing.fixture-peer-1"
        directWrites.append("SyncPeerRecord inserted and filled directly (IterSchemaV5.swift:207-218): no repository and no other code writes this entity")

        // ---- Nesting: folders are one level deep and no repository nests them; the old app's stores did. Set `parent`.
        fAlpine.parent = fFall
        fLookouts.parent = fSpots
        directWrites.append("FolderRecord.parent (and so .children) set on two folders: FolderRepository keeps folders one level deep and has no call that nests")
        store.flush()
        guard store.context.hasChanges == false else { throw V5SandboxError(description: "unsaved changes remain") }
        _ = (s6, s7, s8, s9, s10, s11, t3, t4, t5, t6, v1, v2, sDoomed)
    }
}
