# Store fixtures

Everything here was written by the OLD code (`Tools/LegacyFixtureGen`, module `IterData`) by the `IterFixtureGen` tool. Nothing was
copied from a real user store. These are the oracle for the rebuild's Phase 1: the new `IterStore` must open each store and
produce the same data as `expected.json`.

## Layout

| Path | What it is | Written by |
| --- | --- | --- |
| `stores/v1/` | A schema V1 store (places, trips, stops; no folders). | Frozen `IterSchemaV1` classes, `Schema(versionedSchema:)`, no migration plan. Fixed UUIDs and dates. |
| `stores/v2/` | A V2 store: folders (trips, locations), filing, a pinned trip, one **nested** trip folder. | Frozen `IterSchemaV2` classes. Fixed UUIDs and dates. |
| `stores/v3/` | A V3 store: folder pins, place pins, one nested location folder, one stop whose `place` is nil (broken link). | Frozen `IterSchemaV3` classes. Fixed UUIDs and dates. |
| `stores/v4-realistic/` | A photographer's library: 4 trips (one 5 days with 9 stops, drive notes, two `eveningBefore` transfers), a filed trip, a pinned trip, a pinned trip folder, location folders, a pinned place, saved curated spots, an edited curated spot, own spots, Apple Maps places (`externalID`), unicode/emoji. | The OLD live API: `IterSchema.makeContainer(url:)` + `IterStore(container:)` and its public methods (`createTrip`, `addStop`, `setDriveNote`, `setTransferTiming`, `setSaved`, `createUserSpot`, `editPlace`, `createFolder`, `moveTrips`, `movePlaces`, `setPinned`...). IDs and `updatedAt`/`pinnedAt` come from the API (random / now). |
| `stores/<name>/Iter.store` (+ `-wal`, `-shm`) | The SwiftData SQLite store, named as on the Mac. Copy the whole folder before opening: opening a store may write to it. | see above |
| `stores/<name>/as-written.json` | The store read back BEFORE any migration (V1-V3 with the frozen schema and no migration plan; V4 with the live classes). Fields that version does not have are absent. | `IterFixtureGen` |
| `stores/<name>/expected.json` | The oracle: a copy of the fixture opened with the OLD current code (`IterSchema.makeContainer(url:)` then `IterStore(container:)`, which migrates to V4 and runs `flattenFolders`), then read back. | `IterFixtureGen` |
| `model-hashes.json` | Model identity evidence: per `IterSchemaV1...V4` the Core Data model SwiftData builds (`NSManagedObjectModel.makeManagedObjectModel(for:)`): entity name, `managedObjectClassName`, `versionHash`, attributes, relationships; and for every store the `NSStoreModelVersionHashes` / `NSStoreModelVersionIdentifiers` metadata before migration and after the old open. | `IterFixtureGen` |
| `documents/*.iter` | One `.iter` v1 document per trip in `v4-realistic`: the exact bytes of `TripDocument(trip: record.plan, exportedAt: 2026-09-21T14:13:20Z).encoded()`, named with `TripDocument.suggestedFileName(forTripNamed:)`. | Old `TripDocument` |
| `documents/older-shape/*.iter` | **Synthesized**, not written by an old build: two of the files above with every `driveNote` key (per stop) and the `transferTimings` key (trip) removed at JSON level, everything else unchanged. This is the shape of v1 files exported before drive notes and transfer timings existed. The old `TripDocument.decode` reads them with those fields defaulted (`""`, `[:]`). | `IterFixtureGen` |

Each document was checked to decode with the old `TripDocument.decode` and to equal the plan it came from; each older-shape file
was checked to decode to that plan with `driveNote = ""` and `transferTimings = [:]`.

## The v5 fixture (written by today's code; never regenerate)

`stores/v5/`, `model-hashes-v5.json` and `documents/v6-shaped/` are NOT from the old tool above. `stores/v5/` was written once, on the pre-V6 tree, by `Tests/IterStoreTests/V5Fixture/V5FixtureWriter.swift`: a store created with the LIVE `IterSchemaV5` classes (`IterStoreSchema.makeContainer(url:)`, at a temporary URL) and filled through `LibraryStore`'s repositories, with fixed ids (`F5<kind>…`) and a fixed clock, so that every column of all eight entities is non-default on at least one record (`V5FixtureTests` proves it from the live Core Data model, not from a list). The few columns no repository reaches were set directly and are listed in the writer: `SyncPeerRecord` (nothing writes it), folder `parent` (folders are one level deep, two are nested so the flattening runs), `timeZonePolicyRaw` (`TimeZonePolicy` has only `spot`), and every record's `id` (the repositories give new records random ones). `Iter.store`, `-wal` (0 bytes) and `-shm` are the files as left when every container was released; `as-written.json` is that store read back with the plain container and no fixup (two folders still nested); `expected.json` is a second copy opened through `StoreOpener` with a fixed clock (nested folders flattened, `updatedAt` of the flattened ones = 2026-12-01T12:00:00Z). Both use the dump format below, with `tripRuns`, `stopVisits`, `deletions`, `syncPeers`, `childIDs` and the V5 columns added; `ExpectedStore` still loads them. `model-hashes-v5.json` records the entity hashes of the live V5 classes and the fixture store's own `NSStoreModelVersionHashes` / `NSStoreModelVersionIdentifiers` (`5.0.0`). **Never regenerate these files**: they are the oracle the V5 to V6 step is proved against, and a regenerated one would be written by the code under test. The writer only runs when asked (`ITER_WRITE_V5_FIXTURE=<this folder>`) and refuses where the fixture exists; the tests only open copies and check at the end that the committed bytes are unchanged. `documents/v6-shaped/` holds two hand-written `.iter` v2 libraries whose trips and stops carry the `costs` objects a V6 build will write (all keys, and the sparse form for unpriced trips); `V6ShapedFileReadTests` proves a build without V6 reads them.

## Two more V6-shaped documents (a shared trip file, and an Evening Before default)

Also in `documents/v6-shaped/`, hand-written like the two above, and frozen the same way (they are read by a build with no V6 in it, and are never regenerated from a V6 build). `shared-trip-with-withheld-marker.iter` is ONE trip (`kind` "trip") in the SHARED form of `~/Developer/claude/iter-trip-costs/v6/TRIP-FILE-FORMS.md` section 3: five stops that each carry a `costs` object without `stayURL`, `stayConfirmation` and `stayNotes` (the other stop keys are all present somewhere, `isSkipped` always), the trip's own `costs` object with all 17 keys, and the top-level marker `"withheld": ["stop.costs.stayURL", "stop.costs.stayConfirmation", "stop.costs.stayNotes"]`. `trip-with-evening-before-default.iter` is one trip of five days whose `costs` object holds `"transferTimingDefault": "eveningBefore"` (the key and values of V6-FIELDS.md) and whose per-day `transferTimings` are written AGAINST MORNING, as today's build writes them: `{"1": "eveningBefore", "3": "eveningBefore", "4": "eveningBefore"}`, the transfer into day index 2 being Morning and so not listed. The two files `V5Fixture/PreV6ReadsAMarkedTripFileTests.swift` and `V5Fixture/PreV6ReadsAnEveningBeforeDefaultTests.swift` pin what today's build does with them: it reads both without error, to exactly what each is without `withheld` and `costs`, it imports and merges them like that, it ignores a `withheld` of any shape, and what it exports carries neither `withheld` nor `costs`.

## Dump format (`expected.json`, `as-written.json`)

Pretty JSON with sorted keys. Dates are JSON numbers: `timeIntervalSinceReferenceDate` (full Double precision). UUIDs are
uppercase strings. Arrays are sorted by `id`, except a trip's `stopIDs`, which are in `orderedStops` order (day, sortOrder, id).

- `fixture`, `writtenSchemaVersion` (`"1.0.0"`...), `generator` (notes), `flattenedFolderIDs` (folders that were nested in the written store).
- `folders`: every stored field (`id`, `name`, `kindRaw`, `sortOrder`, `createdAt`, `updatedAt`, `isPinned`, `pinnedAt`) plus `parentID`, sorted `tripIDs`, `placeIDs`.
- `places`: every stored field plus `folderID`, sorted `stopIDs`.
- `trips`: every stored field (incl. `transferTimingsRaw`) plus `folderID`, `stopIDs` and, in `expected.json` only, `plan`: the old `TripPlan` from `record.plan`, encoded like `TripDocument.encoded()` (sorted keys, ISO-8601 dates). A stop whose place is nil is absent from `plan.stops`.
- `stops`: every stored field plus `tripID`, `placeID` (null for the broken link in `v3`).

In `expected.json` every `parentID` is null: the old open flattened nested folders (the child keeps its content, loses its parent,
each kind is renumbered 0, 1, 2... with a child right after its former parent). `flattenFolders` also sets the flattened folders'
`updatedAt` to the time of generation, so those values (the ids in `flattenedFolderIDs`) change on every regeneration and a
comparison should skip them.

## Regenerating

From the worktree root:

    swift run --package-path Tools/LegacyFixtureGen IterFixtureGen Packages/Iter/Tests/IterStoreTests/Fixtures

It deletes and rewrites `stores/`, `documents/` and `model-hashes.json` (this README is left alone). The tool uses
`@testable import IterData` (debug builds enable testability) to reach the frozen `internal` classes. It works in a temp folder and
copies finished stores out once every container is released.

V1-V3 stores are written with fixed UUIDs and dates, so `as-written.json` and `expected.json` reproduce exactly (apart from the
flattened folders' `updatedAt` above); the SQLite files themselves are not byte-identical between runs. **`v4-realistic` IDs and
dates change on every regeneration** (the old API assigns random IDs and `.now`), as do its dump and the documents, which embed
those IDs. Regenerate only on purpose, and commit the whole set together.

### Dump mode (a store this repo has never seen)

    swift run --package-path Tools/LegacyFixtureGen --scratch-path <scratch> IterFixtureGen --dump <storeDir> <out.json>

Used by the cut-over dry run on the owner's own store. `<storeDir>` is never opened: the whole folder (`Iter.store`, `-wal`, `-shm`) is
copied into a fresh temp folder first, and every read happens on those copies. The tool finds the written schema version by comparing the
store's `NSStoreModelVersionHashes` with the entity hashes of `IterSchemaV1...V4` (a full dictionary match; V2 and V3 share the Trip and Stop
hashes but not Folder/Place), then writes three files next to `<out.json>` (its `.json` suffix is replaced by each of these):
`<out>.as-written.json` (frozen-schema read, no migration; a V4 store is read with a plain container, so nothing is flattened),
`<out>.expected.json` (a second copy opened with the old `IterSchema.makeContainer(url:)` + `IterStore(container:)`, with each trip's `plan`;
the oracle for the new code) and `<out>.schema.json` (`writtenSchemaVersion`, the raw `NSStoreModelVersionIdentifiers` and hashes, how they matched).
Both dumps use the format above and carry `flattenedFolderIDs`. Stdout shows counts only, never a name or note. It exits non-zero (and still writes
`<out>.schema.json`) if no schema version matches.
