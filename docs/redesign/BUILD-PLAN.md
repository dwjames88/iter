# Iter redesign: build plan

Written 6 December 2026, revised the same day after [REVIEW-1.md](REVIEW-1.md) and [REVIEW-2.md](REVIEW-2.md). It turns [DESIGN.md](DESIGN.md) into phases. Each phase lists its workers, the files each worker owns (no file has two owners in a phase), what the phase deletes, and the commands that prove it. Section numbers such as "2.4" and item numbers such as "E7" and "P6" refer to DESIGN.md. Script names and switches are the rig's real ones, from [RIG.md](RIG.md). Revised on 21 December 2026 for the road-trip premise (DESIGN.md, "Changes for the road-trip premise"): the two-team section below, wave 2R, and the rows each phase gained.

## Two teams

Since 21 December 2026 two teams build in this repository: the Iter lead's workers (every worker in this plan whose letter does not start with TC) and the trip-costs team's (the workers TC1 to TC10). **`~/Developer/claude/iter-rebuild/COORDINATION.md` is their working agreement**: the channel between the two leads, the builder slots, the machine and git rules, the touch points T1 to T7, and the lead's dated answers. This plan agrees with it; where the two differ, COORDINATION's machine and git rules hold and this plan is corrected.

- **The trip-costs team's worktree and branches.** `~/Developer/Active/Iter-wt-costs`, branch `trip-costs` cut from `rebuild`; further branches are prefixed `trip-`. It keeps current by merging `rebuild` into its branch, never the other way, and never touches `rebuild`, `main`, a `redesign-*` branch or a worktree of the lead's.
- **Its folders, new and its own:** `Packages/Iter/Sources/IterCosts/**` and `Packages/Iter/Tests/IterCostsTests/**`; `Packages/Iter/Sources/IterFeatures/Costs/**` and `Packages/Iter/Tests/IterFeaturesTests/Costs/**`; `Packages/Iter/Sources/IterScreens/Costs/**` and `Packages/Iter/Tests/IterScreensTests/Costs/**`; `Design/snapshots/redesign/costs/**`; `Tools/epa/**` and `Tools/regions/**`; from phase 3, `IterTripAI/**` and `IterIntents/**` with their tests. Every other file it edits is under a grant below, for the stated purpose and round only.
- **Who merges.** The Iter lead alone merges into `rebuild`, `--no-ff`, after checking the paths a branch touched against its grants. The trip-costs team hands work over under "## READY" in its STATE.md: the branch, the commit, `git diff --name-only rebuild...<branch>`, and the proving lines (snapshot tests run twice). Nothing is pushed; `main` waits for the owner.
- **One design authority.** DESIGN.md is the authority for both teams. The trip-costs team proposes (its PLAN.md), the lead rules, and the ruling is written into DESIGN.md and this plan before it is built.

**Grants of the lead's files to the trip-costs team** (each for its purpose only, on its branch, proved as stated):

| Grant | Files | Purpose and when | Proved by |
|---|---|---|---|
| G1 | `Packages/Iter/Package.swift` | Its own target blocks at the end of the targets list (now), and the word `"IterCosts"` in `IterFeatures`' and `IterScreens`' dependency lists (TC3, TC4), each a one-line commit. The file keeps its one owner per phase in the tables; the lead resolves the merge | `swift build -j 2` |
| G2 | its folders above | Now | its own tests |
| G3 | `IterPlan/Schedule/Scheduler.swift`, `ScheduleTypes.swift`, `Packages/Iter/Tests/IterPlanTests/**` | E25, now, one round. The new parameters are defaulted so no caller changes; every existing scheduler test passes untouched; nothing the app shows today moves | `swift test -j 2 --filter IterPlanTests`, `--filter IterFeaturesTests`, and `--filter 'IterScreensTests\.PanelReferenceTests'` comparing, never recording |
| G4 | `IterModel/Trip.swift`, `IterStore/Schema/**`, `IterStore/Mapping/RecordMapping.swift`, `IterStore/Documents/ITERFileV2.swift`, `IterStore/Repositories/TripRepository.swift` (`duplicate`), `Packages/Iter/Tests/IterStoreTests/Migration/**` | V6 (DESIGN.md 1.7), wave 2R, one schema step, carrying the trip-costs fields and the lead's phase 2 store needs, which the lead lists first. Additive, optional or defaulted only; old exports still import; never the real store, nor a copy of it | a migration test from a V5 store the test builds; `--filter IterStoreTests` |
| G5 | one new file in each app target: `iOS/Sources/App/IterShortcuts.swift`, `Mac/Sources/App/IterShortcuts.swift` | App Intents (RP25), phase 3. The wiring of Search for "along the way" and "a trip from a sentence" is the lead's search worker's, with the team | the phase 3 commands |
| G6 | `Tools/epa/**`, `Tools/regions/**` | The EPA bundle's build scripts; the US state outlines (Census 1:5,000,000) for a leg's fuel region (DESIGN.md 6.6); now | WP3's spot checks; the region tests in `IterCostsTests` |
| G7 | `Packages/Iter/Sources/IterSourcesLive/EIA/**`, new `Packages/Iter/Sources/IterSources/Providers/FuelPriceProviding.swift`, `Packages/Iter/Tests/IterSourcesLiveTests/EIA/**`; and **one registration commit each** for the EPA data (change 4) and EIA (RP32) touching exactly `IterSources/Registry/SourceCatalogue.swift`, `Attribution.swift` and `docs/DATA-PROVIDERS.md`, after the source's terms are read and cited in it | The EIA fetcher as soon as the team's order allows; the registrations in wave 2R, after Y (which owns `docs/DATA-PROVIDERS.md` in phase 1 wave D), each widened by G8 | parsers tested on saved files, failing closed; `--filter IterSourcesLiveTests` |
| G8 | For each of the three registration commits (the EPA catalogue, EIA prices, the Census state outlines), six files: `IterSources/Registry/SourceCatalogue.swift`, `Attribution.swift`, `docs/DATA-PROVIDERS.md`, `Packages/Iter/Tests/IterSourcesTests/SourceRegistryTests.swift` (one key line and one pin line), `Packages/Iter/Sources/IterModel/Provenance.swift` (one `DataKind` case added at the end), `Packages/Iter/Sources/IterFeatures/Settings/SettingsModel.swift` (one label line in `kindName(_:)`; in the EIA commit, one more line: `.fuelPrice` in the set that makes a source switchable, so EIA's row has its switch, "Applies the next time Iter opens.", DESIGN.md 6.6, R9-1) | The cases and their labels in Settings ▸ Sources & Credits: `.vehicleEconomy` "Vehicle fuel economy", `.fuelPrice` "Fuel prices", `.stateBoundaries` "State boundaries". The EPA catalogue and the state outlines are bundled and stay without a switch. EIA's descriptor, written in its commit, sets `maxRetries: 0` and `maxBodyBytes: 131_072` (DESIGN.md E26, 6.6); if E1's field is not yet on `rebuild`, the commit sets `maxRetries: 0` alone and a follow-up commit adds `maxBodyBytes` once it is. Wave 2R, after Y. Supersedes change 4's "an existing kind is used" | a whole-package build after each commit; `--filter IterSourcesTests` and the Settings tests; no snapshot recorded over; the commit says whether `DataKind` is stored anywhere |

## Rules for every phase

1. **Toolchain.** Every script pins Xcode.app (27.3 since 20 December) through `DEVELOPER_DIR` (RIG.md section 1). The default toolchain on this Mac is a beta.
2. **Floor.** Deployment targets stay macOS 26.0 and iOS 26.0. Anything newer sits behind `#available` with the fallback DESIGN.md names. Each phase ends with a build and a hosted test run on the **iOS 26.5** runtime (iPhone 17 Pro) as well as 27.2.
3. **Never the real app or the real store.** Mac work uses the render copy (`com.dwjames.iter.render`) through `scripts/shot-mac.sh` and `scripts/smoke-mac.sh`, whose window is never visible. iOS work uses the rig's own simulators ("Iter Shots *"), booted without Simulator.app, always with an in-memory store and sample data.
4. **The engine is read-only except for exactly these files**, each named by an engine item in DESIGN.md 1.6 and each with one owner. Nothing else in `IterModel`, `IterAstro`, `IterSky`, `IterStore`, `IterAI`, `IterDiscovery`, `IterSync`, `IterUpdater`, `IterPlan`, `IterSources`, `IterSourcesLive`, `IterConditions`, `IterGo` or `IterGoActivity` is touched. (`IterFeatures` is the view-model layer; its E items are in the phase tables.)

   | File | Item | Owner, phase |
   |---|---|---|
   | `IterSources/Providers/SearchCompleting.swift` (new) | E2, the protocol | N, phase 1 |
   | `IterPlan/Schedule/Scheduler.swift`, `ScheduleTypes.swift` | E8, E21 | P, phase 1 |
   | `IterGoActivity/GoSnapshotSamples.swift` | E23 | P, phase 1 |
   | `IterConditions/ReportAssembler.swift` | E16 | C1, phase 1 |
   | `IterPlan/Live/LiveSchedule.swift` | E22 | G, phase 2 |
   | `IterGo/Snapshot/GoSnapshotBuilder.swift`, `IterGoActivity/GoSnapshot.swift` | E24 (b), the terrain-adjusted end in Go; the station's id in the snapshot | G, phase 2 |
   | `IterSourcesLive/Apple/MapKitSearchCompleter.swift` (new), `MapKitPlaceSearch.swift` | E2 (the adapter), E3 | Q, phase 3 |
   | `IterGo/Handoff/NavigationHandoff.swift` | E9 | H, phase 3 |
   | `IterGo/Notifications/**` (wording, and the one new trigger of DESIGN.md 7.3) | 7.3 | O, phase 4 |
   | `IterPlan/Schedule/Scheduler.swift`, `ScheduleTypes.swift` | E25, the day start | TC2, now (grant G3) |
   | `IterGo/Engine/GoEngine.swift`, `GoEngineState.swift` | Planned legs in memory only (DESIGN.md 1.7): no route line in the run state, abandoned run state swept, the snapshot cleared at the end of a run | Y, phase 1 wave D |
   | `IterSources/Providers/FuelPriceProviding.swift` (new), `IterSourcesLive/EIA/**` (new) | RP32, the EIA fetcher (DESIGN.md 6.6) | TC6, now (grant G7) |
   | `IterSources/Registry/SourceCatalogue.swift`, `Attribution.swift`, `IterModel/Provenance.swift` (one `DataKind` case each) | RP20 (EPA), RP32 (EIA) and the Census state outlines: one registration commit each | TC5, wave 2R (grants G7, G8) |
   | `IterModel/Trip.swift`, `IterStore/Schema/**`, `IterStore/Mapping/RecordMapping.swift`, `IterStore/Documents/ITERFileV2.swift`, `IterStore/Repositories/TripRepository.swift` | V6 (DESIGN.md 1.7) | TC7, wave 2R (grant G4) |
   | `IterDiscovery/AreaResolution.swift` | RP23, a corridor area along a route | Q, phase 3 |
5. **A replacement removes what it replaces** in the same phase, with its tests and its tracked snapshots (`git rm`). No screen is left reachable by two paths after phase 2.
6. **A phase is closed** when its commands pass, its renders exist and have been looked at, and its gates hold. A worker reports the command output, not a summary of it.
7. **Renders are looked at.** `scripts/shot-mac.sh` and `scripts/shot-ios.sh` draw glass, map tiles and annotations. Their limits are RIG.md section 9. `scripts/shot-mac.sh` captures at the display's scale, which is **1x on this Mac**: a 1280 × 820 pt window gives a 1280 × 820 px PNG, so a position read from a Mac shot is in points, and from a wireframe PNG (2x) in half-points. Mac shots also show an inactive window. The 27.2 iPhone is the two-display "Duo" shape, so phone layout is judged on iPhone 17 Pro with `ITER_SHOT_RUNTIME="iOS 26.5"`. The iPad is the iPad Pro 13-inch on 26.5, which is the size wireframe 11 is drawn at. Nothing taps, scrolls or drags.
8. **One sample.** Every screen compared with a wireframe is launched in sample mode with the fixed clock, so its numbers are those of [wireframes/SAMPLE-DATA.md](wireframes/SAMPLE-DATA.md).
9. **The machine.** At most **two** compiling workers at a time, **one per team**: the trip-costs team's only while `~/Developer/claude/iter-rebuild/slots/suarez-may-build` exists (the lead removes it, and says so in COORDINATION.md, for a quiet-machine measurement). One heavy command at a time inside a builder, `-j 2` for `swift` and `-jobs 2` for `xcodebuild`, in the background with a log. **One** simulator booted at a time, by whoever holds `~/Developer/claude/iter-rebuild/sim.lock`, shut down after every simulator script; never a simulator run beside a full test run; and `memory_pressure` showing 45% free or more before a heavy command (a build, a test run, a simulator). On 2026-12-20 four builders and several simulators exhausted this 16 GB Mac's memory, WindowServer aborted and the owner's login session ended.
10. **The session.** With the screen locked, Mac screenshots and the display link do not work; with no login session, the simulators do not. Workers never wake or unlock the Mac: that work waits for the owner.
11. **iOS references** are recorded on iOS 27.2. The 26.5 floor is checked by the hosted suite and by screenshots, not by pixels.

## The key screens and the switches that render them

**Switches that exist today** (RIG.md): `-IterInMemoryStore`, `-IterSampleDataEnabled`, `-IterFirstRun`, `-IterLocation`, `-IterSeedTrip`, `-IterAppearance light|dark`, `-IterWindowSize WxH`, `-IterSheetDetent peek|half|full`, `-IterFindQuery <text>`, `-IterFindSelect first|saved`, `-IterOpenPlace first`, `-IterSection`, `-IterTab`, `-IterGoSampleRun`, `-IterSeedPins N`, `-IterSeedPinsSpan`, `-IterMapCamera lat,lon,span`, `-IterPanBench [seconds]`, `-IterSmokeQuitAfter`.

**Switches the redesign adds** (worker N in phase 1 unless a phase is named):

| Switch | Values | Effect |
|---|---|---|
| `-IterShell` | `new`, `old` | Phase 1 only. Removed in phase 2 |
| `-IterNow` | an ISO 8601 time | Fixes the clock handed to `AppContainer.sample(options:now:)` (E20). Without it the sample trip starts "tomorrow" from the launch time and the sample scores move with the date |
| `-IterPanel` | `home`, `suggest`, `results`, `place`, `trip`, `go` | The panel's state at launch |
| `-IterSheetDetent` | `small`, `medium`, `large` | iPhone. The rig's `peek`, `half`, `full` stay as aliases for good, so `scripts/shot-set.sh` keeps working |
| `-IterGoSample` | a `GoSample` case, for example `leaveSoon` | Shows the Go tray from `GoSample.<case>.snapshot(now: renderNow)` (E20) |
| `-IterInspector` | `YES`, `NO` | Mac and iPad: the trip inspector |
| `-IterClock` | `12`, `24` | Overrides the clock format for a render |
| `-IterState` | `loading`, `empty`, `offline`, `stale`, `nolocation` | Phase 2: puts the shown screen in that state, from the models' preview states |
| `-IterMapMode`, `-IterLayer` | `explore`, `driving`, `satellite`; `radar`, `cloud`, `daylight`, `light` | Phase 3 |
| `-IterSeedTrip` | `montana` (beside `YES`) | Wave 2R (T): seeds the Montana road sample of SAMPLE-DATA section 6, its vehicle, its stay and its **seeded regional average** (Rocky Mountain, $3.098, week of Jun 7, 2027), with `-IterNow 2027-06-12T07:30:00-06:00`; the trip-costs team hands the rig worker the fixture. Its test vector A takes the seeded week when it runs at the sample's clock |
| `-IterPanel` | `summary`, `garage` (beside the values above) | Wave 2R (T): opens Summary or the Garage in the trip's stack |
| `-IterSheet` | `tripSettings`, `vehicle` | Wave 2R (T): presents the sheet over the trip, for renders |

The rig's own screen switches are **kept and re-pointed**, not deleted, so that `scripts/shot-set.sh <folder>` produces the "after" set under the same file names as `docs/redesign/baseline/`: `-IterTab find` and `-IterSection find` open Home (Results when `-IterFindQuery` is given); `-IterSection trip` opens the seeded trip; `-IterSection trips` and `places` open Home's See All lists; `-IterFindSelect` and `-IterOpenPlace` open the place card; `-IterTab go -IterGoSampleRun YES` starts Go.

**The sample launch** used for every comparison with a wireframe:

```
SAMPLE="-IterNow 2026-12-07T18:20:00-07:00 -IterLocation 38.5733,-109.5498 -IterSeedTrip YES"
```
(`shot-ios.sh` and `shot-mac.sh` add the in-memory store, sample data and no first-run guide themselves.)

The six key screens, each rendered in every phase from 1 on:

| # | Screen | Switches after `$SAMPLE` | Wireframe |
|---|---|---|---|
| K1 | Home at three detents | `-IterPanel home -IterSheetDetent small` / `medium` / `large` | 01, 02, 03 |
| K2 | Suggestions while typing | `-IterPanel suggest -IterFindQuery arch` | 04 |
| K3 | Results with pins | `-IterPanel results -IterFindQuery "viewpoints near Canyonlands"` | 09 (sidebar) |
| K4 | Place card | `-IterPanel place -IterFindQuery "viewpoints near Canyonlands" -IterFindSelect saved -IterSheetDetent large` | 05, 09, 14 |
| K5 | Trip day timeline | `-IterPanel trip -IterSheetDetent large` (Mac and iPad: `-IterInspector YES`) | 06, 10, 11 |
| K6 | Go tray | `-IterPanel go -IterGoSample leaveSoon -IterSheetDetent small` and `medium` (no `$SAMPLE`: the Go sample carries its own clock) | 07, 08 |

**How to render them:**

```
# iPhone, the true phone shape (iPhone 17 Pro on iOS 26.5), and the 27.2 runtime (Duo shape)
ITER_SHOT_RUNTIME="iOS 26.5" scripts/shot-ios.sh iphone light build/shots/k4-place.png $SAMPLE -IterShell new -IterPanel place -IterFindSelect saved -IterSheetDetent large
scripts/shot-ios.sh iphone dark  build/shots/k4-place-dark-27.png $SAMPLE -IterShell new -IterPanel place -IterFindSelect saved -IterSheetDetent large

# iPad (iPad Pro 13-inch (M5) on iOS 26.5; the 27.2 runtime has no iPad)
scripts/shot-ios.sh ipad light build/shots/k5-ipad-trip.png $SAMPLE -IterShell new -IterPanel trip -IterInspector YES

# Mac window: glass, tiles and pins drawn; never visible; 1x; inactive-window look
scripts/shot-mac.sh build/shots/k5-mac-trip.png -- $SAMPLE -IterShell new -IterPanel trip -IterInspector YES
scripts/shot-mac.sh --size 761x600 build/shots/k4-mac-min.png -- $SAMPLE -IterShell new -IterPanel place -IterFindQuery "viewpoints near Canyonlands" -IterFindSelect saved

# the before/after set, same names as docs/redesign/baseline/
scripts/shot-set.sh build/after
```

Contrast and text size on the simulator are set with `xcrun simctl ui <udid> increase_contrast enabled` and `content_size accessibility-extra-extra-extra-large` on the rig's own device before a shot; phase 5 adds a `--matrix` option to `shot-set.sh` for that.

---

## Phase 0. The rig (built)

The rig worker's phase, already in the tree: the Xcode pin, `shot-mac.sh`, `shot-ios.sh`, `shot-set.sh`, `bench-launch.sh`, `bench-pins.sh`, the `Rig/` folder, and the baseline images in `docs/redesign/baseline/`. RIG.md is its report. Two things from the first draft of this plan are still to do and stay with that worker:

| Worker | Owns | Still to do |
|---|---|---|
| T (rig) | `scripts/**`, `Rig/**`, `Packages/Iter/Tests/*/Support/**`, `Tests/Hosted/*/Support/**`, `TESTING.md`, `TESTING-iOS.md`, `docs/PERFORMANCE.md`, `docs/redesign/RIG.md` | 1. `IterScreensTests` and the hosted Mac tests compare against references and write only with `ITER_SNAPSHOT_RECORD=1` (today they rewrite tracked PNGs under `Design/snapshots/` on every run). 2. A reference sidecar records the macOS build each PNG was made on; a compare against a reference from another build reports "reference from another OS build" and skips, instead of failing on text rasterisation. 3. `docs/PERFORMANCE.md` rewritten around the rig's baselines |

**To-dos 1 and 2 close before phase 1 starts.** They are the only work in the test `Support/` folders. From phase 1 on, T owns `scripts/**` and `Rig/**` only, and each test bundle's `Support/` folder goes with that bundle's owner in the phase tables.

**Snapshots.** The 64 failing component checks are 32 names recorded on 23 Nov, before macOS 27.2.1. Only the components that survive the redesign are re-recorded (DESIGN.md 4.7, "Keep as is": `WindowSymbol`, `ConfidenceIndicator`, `DataStateView`, `FactorRow`, `SourceLine`, the token swatches). The others are left failing-by-drift for one phase and are deleted with their components in phase 2; they are not re-recorded, because that would write references for views about to be removed. From phase 1, new references go to `Design/snapshots/redesign/`, never into `Design/snapshots/rebuild/`.

**Deletes:** nothing.

**Proves it.**
```
cd Packages/Iter && swift test --filter IterUITests        # surviving components pass; the rest listed as known drift
swift test --filter IterScreensTests && git status --short  # no tracked PNG changed
scripts/bench-launch.sh                                     # Find: window appeared 386 ms, content ready 523 ms; trip 1,013 ms (RIG.md baselines)
scripts/bench-pins.sh                                       # 0, 40, 500, 2,000 pins on the current app: p95 8.3, 18.8, 789, 6,768 ms
ITER_BENCH=1 swift test -c release --filter EngineBenchmark # the five engine figures
```

---

## Phase 1. Thin shell: the structure, on sample data

**Goal.** See the new structure in the simulator before anything else is built: one map, one panel, the six key screens, in sample mode at the fixed clock, so each can be laid beside its wireframe and compared number for number. That means the values the screens show must exist first: the view-model and engine items behind every number in the wireframes are built in wave A, the screens over them in wave B, the shells in wave C. Search runs through the sample catalogue; nothing can be edited yet; the camera only frames what is shown. The new shell runs only with `-IterShell new`; the app the owner has keeps its screens, but its trip times change, because E21 (the margin) and E23 (the Go sample) are engine changes and are meant to.

It also takes the largest risks first: `MKMapView` under the system sheet, sidebar and inspector (DESIGN.md 3.7), 2,000 pins (P6, P7), the search field in the sheet (overrule 5, decided below), and a 12-hour clock in every layout.

Four waves, because later workers build on earlier ones; wave D, after both shells were built, gathers what they share. **Wave D starts only when S's review fixes are merged**: V changes three of S's files (`PanelRoot`, `PanelMetrics`) in the same change as the shells, because an enum case deleted in the Panel while a shell still passes it does not compile. Inside wave A one ordering matters: N lands `SearchCompleting.swift` (a protocol and one value type) first, and F1 and the sample completer build on it.

| Wave | Worker | Owns (creates unless marked) | Builds |
|---|---|---|---|
| A | **M1 (map core, iOS host)** | `Packages/Iter/Sources/IterMap/Core/**`, `IterMap/iOS/**`, `Packages/Iter/Tests/IterMapTests/**`, `Packages/Iter/Sources/IterFeatures/Map/**`, new `Tests/IterFeaturesTests/Map/**`, `Packages/Iter/Package.swift` (edit: the new target) | E1 `MapSession`. The shared coordinator: annotation classes and the bitmap cache of 3.2, the clusterer of 3.3 (MapKit's clustering identifiers at first; Iter's own clusterer replaced them in this phase), the diffing of annotations and overlays. The iOS `UIViewRepresentable` host. A debug handle the rig's `-IterSeedPins` and `-IterPanBench` can drive. P6 and P7 |
| A | **M2 (Mac host, overlays, controls)** | `IterMap/Mac/**`, `IterMap/Overlays/**`, `IterMap/Controls/**` | The `NSViewRepresentable` host and its safe-area insets (3.7), with the check that the Apple Maps mark moves. Route, area and leg-direction overlays. The control cluster of 3.5 on both platforms (location, 3D, compass, zoom work; Map Modes shows a stub menu). The mark's bottom inset on iPhone |
| A | **U (UI kit)** | `Design/tokens.json`, `Design/TOKENS.md`, `IterUI/Tokens/**`, `IterUI/Score/**`, `IterUI/Text/**`, and new `IterUI/Status/**`, `IterUI/Rows/**`, `IterUI/Timeline/**`, `IterUI/Light/**`, `IterUI/Modules/**`, `IterUI/Resources/**` (the five custom symbols); `Packages/Iter/Tests/IterUITests/**` | The token changes of section 5 (`scripts/tokens.sh`), `ScoreChip` reworked with its clock-format widths (4.1), `StatusLabel`, `PlaceRow`, `TripRow`, the timeline rows, `LightBar`, `WeekGrid`, `CloudBars`, `ActionTile`, `FactPairs`, `ModuleCard`, `DayStrip`, the formats of 6.1 and the transfer sentence of E8 (c), each with component snapshots in light, dark, Increase Contrast, AX3, and a 12-hour and a 24-hour clock |
| A | **N (navigation and sample)** | `IterSources/Providers/SearchCompleting.swift` (new), `IterFeatures/App/AppNavigator.swift`, `AppRoute.swift`, `LaunchOptions.swift`, `AppContainer+Live.swift` (the clock and the sample completer only), new `IterFeatures/App/IterPerf.swift`, new `IterFeatures/Sample/SampleCompleter.swift`; `Tests/IterFeaturesTests/App/**`, `Tests/IterFeaturesTests/Sample/**` | E2 (the protocol half, first), E13, E12, E20, and every new switch in the table above. M1 and M2 read the switches; they do not own the file |
| A | **P (plan and trip values)** | `IterPlan/Schedule/Scheduler.swift`, `ScheduleTypes.swift`; `IterFeatures/Build/BuildValues.swift`, `BuildRowFactory.swift`; `IterGoActivity/GoSnapshotSamples.swift`; `Tests/IterPlanTests/**`, `Tests/IterFeaturesTests/Build/**`, `Tests/IterGoActivityTests/**`, `Tests/IterGoTests/**` (new `GoSampleLightTests.swift`, and expectations that quote a plan or fixture time), `Tests/IterScreensTests/Build/**` and `Go*.swift`, `Tests/Hosted/iOS/Go/**` (expectations only) | E21 (the margin in the plan), E8 (a) and (b), E7, E17, E23, with the tests each item names. Re-records the old Trip Builder and Go references that the two engine changes move; they are deleted in phases 2 and 4 |
| A | **F1 (find and library values)** | `IterFeatures/Find/FindModel.swift`, `FindScores.swift`, `FindTypes.swift`, `FindModel+Results.swift`, new `RecentSearches.swift`; `IterFeatures/Library/LibraryRows.swift`, `LibraryModel.swift`; `Tests/IterFeaturesTests/Find/**`, `Tests/IterFeaturesTests/Library/**` | E4 (completions and local matches in `FindModel`, fed by whatever `SearchCompleting` the container holds), E5, E6, E18, E19 |
| A | **C1 (conditions values)** | `IterFeatures/Conditions/ConditionsModel.swift`, `ConditionsDerivation.swift`, `ConditionsTypes.swift`; `IterConditions/ReportAssembler.swift`; `Tests/IterFeaturesTests/Conditions/**`, `Tests/IterConditionsTests/**` | E15, E16 |
| A | **T (rig)** | `scripts/**`, `Rig/**` | Re-points `-IterSeedPins` and `-IterPanBench` at M1's debug handle when `-IterShell new`; maps the rig's screen switches onto `-IterPanel`; adds the six K screens to `shot-set.sh` as a second list, named `key-…`. **Shots and renders the owner reads** (DESIGN.md R10-9; REVIEW-5 notes 1 to 3), in this row and every T row after it: the status bar's time set to the sample's clock (`xcrun simctl status_bar … override --time`, from `-IterNow`); the simulator's time zone set to the sample's, America/Denver (the process's `TZ`), so a row never reads "MST" as a foreign zone; and for Go, location permission granted and the simulator's location set to the sample's "here" (`simctl privacy … grant location`, `simctl location … set 38.5742,-109.5486` for Canyon Country's Go sample, as MAP-PERF C9 did), so the puck shows |
| B | **S (screens)** | new `IterScreens/Panel/**` (`HomeView`, `SuggestionsView`, `ResultsView`, `PlaceCardView`, `TripView`, `GoTrayView`, `PanelRoot`, `Panel/Support/**`), new `Packages/Iter/Tests/IterScreensTests/Panel/**` | The six screens as values-in views, laid out to section 2 and section 7.1, bound read-only to the models in sample mode with the wave A values. Buttons exist; most do nothing yet |
| C | **I (iOS shell)** | new `iOS/Sources/Shell2/**` (`PhoneShell2`, `PadShell2`, `SheetSearchField`), `iOS/Sources/App/IterIOSApp.swift` (edit: the switch), `project-ios.yml` (edit: link `IterMap`), new `Tests/Hosted/iOS/Shell2/**` | The persistent sheet with the detents of 1.2; the iPad split view and inspector of 1.3 (the sidebar hides under 1180 pt); the map created once. Go on the map (7.1): only you, the next stop selected and the straight leg to it, and one framing command on entering Go. The search field of overrule 5: the trial below ran both routes, and the system route and its switch are deleted |
| C | **A (Mac shell)** | new `Mac/Sources/Shell2/**` (`MainWindow2`, `SidebarPanel`, `PlaceCardHost`, `TripInspector`), `Mac/Sources/App/AppShell.swift` (edit: the switch), `project.yml` (edit: link `IterMap`), new `Tests/Hosted/Mac/Shell2Tests.swift` | The window of 1.4: sidebar panel, map detail, floating card with the docking rule, inspector, the toolbar of 2.10 |
| D | **V (shell consolidation)**, merged into `rebuild` as a706319e | new `Packages/Iter/Sources/IterShell/**`, new `Packages/Iter/Tests/IterShellTests/**`, `Packages/Iter/Package.swift` (edit: the new target; M1 has finished), `Mac/Sources/Shell2/**`, `iOS/Sources/Shell2/**`, `Packages/Iter/Sources/IterFeatures/App/PanelPathSplit.swift`, `Packages/Iter/Tests/IterFeaturesTests/App/PanelPathSplitTests.swift`, `Tests/Hosted/Mac/Shell2Tests.swift`, `Tests/Hosted/iOS/Shell2/**`; for items (6), (7) and the `.inspector` case only: `Packages/Iter/Sources/IterScreens/Panel/PanelRoot.swift`, `Packages/Iter/Sources/IterScreens/Panel/Support/PanelMetrics.swift`, `Packages/Iter/Sources/IterFeatures/App/AppNavigator.swift`, `Packages/Iter/Tests/IterFeaturesTests/App/AppNavigatorPanelTests.swift` | Moves the code both shells use today into one package target, `IterShell` (on `IterFeatures`, `IterUI`, `IterScreens` and `IterMap`), so both shells and phase 2's map wiring use one copy: the models and session set-up, the layers loop, the stack-path rules, the clock locale, the search handlers. Only that, not a general shell framework. A package target, because its rules can be tested with `swift test`, where the hosted suites cannot lay out a sheet or a split view. Then: the path split by kind (DESIGN.md 1.3, 1.4), so a search with a trip open stays in the sidebar and a card never goes into a hidden sidebar; a stop-row tap selects the stop's place; the iOS shell reads the Panel's `GoTrayHeightKey` instead of measuring the tray. From REVIEW-4 ("The shells, for the consolidation brief"), one copy of each: (1) the `Shell2` class, identical in both shells but for `applyLaunch`'s detent; (2) `Shell2Map`, and its 20 ms wait for size and insets goes from **both** shells (R9); (3) `clockLocale`; (4) `inPlace` and `rootLevel`; (5) the pushed-path binding (the Mac adds the floating card); (6) the search actions, written three times with different clearing rules (`PanelRoot`, `SheetSearchField`, `SidebarPanel`): one rule for what clearing a search does, in `AppNavigator.clearSearch()` (in `IterFeatures`, not `IterShell`, which the Panel cannot import), called by the Panel and both shells, none keeping its own; (7) the trip's Share and More items, written three times: they exist once, as the Panel's public `PanelTripMenuItems`, and the shells' copies go; (8) the More circle, redrawn in `SheetSearchField` with literal numbers: use `PanelSearchRow`'s. Also: delete `Shell2Root.old`; delete `PanelPresentation.inspector` (no Panel view reads it; the hosts pass what they pass for the sidebar; if V finds a view that must differ in the inspector, it reports that instead of keeping the case); `PhoneShell2` reads `GoTrayHeightKey` (no 150 ms sleep, no 205 fallback); the Mac's `Shell2Map` passes the Go session, so Go draws on the Mac's map as on the iPhone's (DESIGN.md 7.1; REVIEW-4 L10). Granted on 21 December for a first-framing fix: `Packages/Iter/Sources/IterFeatures/Map/MapSession.swift` and `Packages/Iter/Tests/IterFeaturesTests/Map/MapSessionTests.swift` (from M1, which has finished) |
| D | **Y (planned legs in memory; a fit's room)** | branch `redesign-legs`, worktree `Iter-wt-land`: `Packages/Iter/Sources/IterFeatures/Build/PlannedLegStore.swift`, `IterFeatures/Build/BuildModel+Conditions.swift`, `IterFeatures/App/AppContainer.swift`, `IterFeatures/App/AppContainer+Live.swift`, `IterGo/Engine/GoEngine.swift`, `IterGo/Engine/GoEngineState.swift`, new `Packages/Iter/Tests/IterFeaturesTests/Build/PlannedLegMemoryTests.swift` and the existing `BuildPlannedLegsTests.swift`; `IterMap/Core/MapController+Camera.swift`, `IterFeatures/Map/MapSession+Camera.swift`, `IterFeatures/Map/CameraCommand.swift`, `Packages/Iter/Tests/IterMapTests/CameraFramingHostTests.swift`, `Packages/Iter/Tests/IterFeaturesTests/Map/MapSessionFramingTests.swift`; `docs/ARCHITECTURE.md` and `docs/DATA-PROVIDERS.md` for this round | (a) **Planned drive legs in memory only** (DESIGN.md 1.7, change 5): `PlannedLegFileStore` deleted; a launch sweep of old `*.legs` files; Go's run state without the route line; abandoned run state swept; Go's snapshot cleared when a run ends; the two documents say so. (b) **A fit's room is the framing area inset by 40 pt**, the pan rules keep 8 (DESIGN.md 3.6, "Changes after the camera was fixed" CA8), with the camera tests |
| D | **V2 (the second shell pass)** | branch `redesign-shell2`, worktree `Iter-wt-m1`: `iOS/Sources/Shell2/**`, `Mac/Sources/Shell2/**`, `Packages/Iter/Sources/IterShell/**`, `Packages/Iter/Tests/IterShellTests/**`, `Tests/Hosted/**` (P's hosted Go tests included, for this wave), `Packages/Iter/Sources/IterScreens/Panel/PanelRoot.swift`, `IterScreens/Panel/HomeView.swift` (the Home level's view), `IterScreens/Panel/Support/PanelChrome.swift`, `HomeParts.swift`, `HomeRows.swift`, the Panel references it re-records for Home and the bar (`Design/snapshots/redesign/screens/**`, S having finished), `Packages/Iter/Sources/IterFeatures/App/AppNavigator*.swift`, `PanelPathSplit.swift`, and `Packages/Iter/Sources/IterFeatures/Map/MapSession.swift` with `Packages/Iter/Tests/IterFeaturesTests/Map/MapSessionTests.swift` for the search's identity and the `firstLaunch` guard only (the hold, settle and reveal logic is Z's, after V2 merges) | The prompt "Search or plan a trip" (DESIGN.md R7-1); Home's order, the trip first, Trips with New Trip, then Saved Places and Recents (RP4); the title in the bar at the small detent; the Mac sidebar at 300 pt and the docked card; the search's identity passed with `searchSubmitted` ("Changes after the camera was fixed", Not to ship 2); a tap on a stop row; Results with no query; the inspector's `NavigationStack` re-checked. **From REVIEW-5** (DESIGN.md, "Rulings on REVIEW-5"): one open trip, `showTrip` closing the open one or popping to its root, `openTrip` reading `split.trip` (R5-M4, R10-1); the iPad's toggle hides and never closes, and the toggle stays in the trailing controls (R5-S9, R10-2); **Close** on the trip's root page in the inspector, Mac and iPad (R10-3); the floating card one slot (R5-M3, R10-4); the clear button or Esc ends the search with a card over Results (R5-M5, R10-5); rule 1 once per window, `firstLaunch` a no-op after the session's first camera (R5-S1, R10-7); `showTrip` drops a trailing Suggestions, and the Mac's blur rule reads `isSearching` (R5-S6); the iPad's cancelled inset task returns before setting insets (R5-S7); the iPad's Search button with its word (R5-S9). Y keeps the camera fit files and stays out of `MapSession.swift`; Z takes the map session's hold, settle and reveal logic after V2 has merged |
| D | **E1 (the source size cap)**, the lead's; may be built at any time from now | `Packages/Iter/Sources/IterSources/Core/SourceDescriptor.swift`, `Packages/Iter/Sources/IterSources/HTTP/**`, `Packages/Iter/Tests/IterSourcesTests/SourceHTTPTests.swift`, new `Packages/Iter/Tests/IterSourcesTests/SourceHTTPBodyCapTests.swift` | DESIGN.md E26 and R9-3, as wave 2R's row E1 states it; if it merges in this wave, 2R's E1 is done |
| D | **Z (camera follow-up 3)**, the lead's; starts after Y's branch `redesign-legs` has merged, and takes Y's camera files | `Packages/Iter/Sources/IterFeatures/Map/MapSession+Camera.swift`, `CameraCommand.swift`, `MapLayers+Models.swift`, `Packages/Iter/Sources/IterMap/Core/**` (the host, `MoveTracker`, the camera fit, `PinContent.swift`, `AnnotationFlattener.swift`, `PinClusterer.swift`), `Packages/Iter/Tests/IterMapTests/**`, `Packages/Iter/Tests/IterFeaturesTests/Map/**` except `MapSessionTests.swift`; and, **once V2 has merged**, `Packages/Iter/Sources/IterFeatures/Map/MapSession.swift` (the hold, settle and reveal logic), `MapSessionTests.swift`, and the Go assertions of `Tests/Hosted/iOS/Shell2/Shell2Tests.swift` and `Tests/Hosted/Mac/Shell2Tests.swift` | DESIGN.md "Rulings on REVIEW-5": **R5-M1** (a fit on its way is never replaced by rule 5's pan: track the serial the map last settled on, re-apply the fit and defer the reveal to its settle, R10-6); **R5-M2** (a size change is never the user's move, in the host, R10-6); **R5-S2** (a pending results framing survives a rule 5 pan); **R5-S3** (restore `reason == .goFollowing` and `isFollowingGo` in both hosted Go tests; assert the Go fit's points and pictures; re-host or delete the vacuous detent assertion); **R5-S4** (a selected pin's name at its laid-out width in fits, R10-8); **R5-S5** (a result matched to a stop by name and coordinate, R10-8); **R5-S8** (one settle timer, no duplicate Go fit). The tests REVIEW-5 names, the hosted suites on iOS 26.5 and 27.2 and the Mac |

**The second shell pass** (the lead's, after V merges) takes **RP4's re-order**: Home reads the Next Trip card, Trips, Saved Places, Recents (`IterScreens/Panel/HomeView.swift`), so the first showing to the owner has the trip first. Its file list is added to this table and the check when it starts.

**The trip-costs team during phase 1.** Its rows of wave 2R marked "now" (TC1 to TC4, TC2's E25, TC6's fetcher) run during phase 1 on their grants, one builder at a time while its slot file exists; the check counts them in wave D.

**Deletes:** nothing. This phase only adds screens. (The switch is the one temporary second path; phase 2 removes it.)

**Proves it.**
```
cd Packages/Iter && swift build
swift test --filter IterMapTests --filter IterUITests --filter IterFeaturesTests --filter IterScreensTests
swift test --filter IterPlanTests --filter IterGoTests --filter IterGoActivityTests --filter IterConditionsTests   # E7, E8, E15 to E19, E21, E23
swift test --filter IterShellTests   # wave D: the shared shell rules, the path split by kind
scripts/tokens.sh check
scripts/render.sh && scripts/smoke-mac.sh --no-build -- -IterShell new -IterPanel home
scripts/test-mac.sh --only Shell2Tests
scripts/test-ios.sh                                         # 27.2;  ITER_IOS_RUNTIME="iOS 26.5" scripts/test-ios.sh  for the floor
scripts/shot-set.sh build/phase1 all key-                   # the K screens (named key-…), Mac, iPhone (26.5 and 27.2) and iPad, light and dark
ITER_SHOT_RUNTIME="iOS 26.5" scripts/shot-ios.sh iphone light build/phase1/k5-24h.png $SAMPLE -IterShell new -IterPanel trip -IterSheetDetent large -IterClock 24
scripts/bench-pins.sh         # Mac render copy: current app and new shell, 0 / 40 / 500 / 2,000 pins, same run
scripts/bench-pins.sh --ios   # the same on the simulator
grep -rn "_variant\|NSSelectorFromString\|setValue(.*forKey: \"_" Packages/Iter/Sources/IterMap Packages/Iter/Sources/IterScreens/Panel Mac/Sources/Shell2 iOS/Sources/Shell2   # nothing
```

**E24 (a)** (`BuildStop.effectiveWindow` and `terrainLostSeconds`, in `IterFeatures/Build/BuildValues.swift` and `BuildRowFactory.swift`) belongs to worker P and is wanted before the screens worker builds the trip screen: without it a stop row shows the window's own end and no terrain line, and K5 will differ from wireframe 06 by those two lines.

**After the first build of the kit** (7 December): the kit worker's follow-ups are listed in DESIGN.md, "Changes after the first build" (phone rows of three lines, action tiles four across with `ActionTileStyle`, the week grid's grouping, the timeline's plate gap and large-text fixes). The screens worker builds from DESIGN.md as it now stands; the chip sizes there are the built ones.

**After REVIEW-3** (20 December): the fixes to the six screens are listed in DESIGN.md, "Changes after REVIEW-3": the lead's decisions D1 to D17, the kit's follow-ups, and every must-fix and should-fix item of [REVIEW-3.md](REVIEW-3.md). D15 and D17 are phase 2's (C and F) and D16 is phase 3's (Q).

**Look at:** each K PNG beside its wireframe, and each number against SAMPLE-DATA.md. Check by eye: one map behind everything; the Apple Maps mark above the small sheet and above the Go tray; the mark right of the Mac card; nothing under the Dynamic Island; chip widths equal down a column; the timeline lane holding "10:40 AM"; no clipped text at the default size.

**Decided in this phase, by trying both:** the search field. K1 and K2 were rendered with `.searchable(placement: .toolbarPrincipal)` and with the hosted `UISearchBar`, against the four checks of DESIGN.md overrule 5. The system route failed: on iOS 26.5 the field landed in the bottom bar with an empty bar row above it, and offscreen its focus and text never reached the search binding. The hosted bar is the field of the iPhone sheet and the iPad sidebar; the system route, its launch switch and `SearchFieldChoice` were deleted with their tests (4b963554). The Mac sidebar keeps the system `.searchable(placement: .sidebar)`, which works there.

**Gates.**
- **Map gate.** P7 at 2,000 pins. P6 as a **relative** gate from one run of `scripts/bench-pins.sh` (and `--ios`) on this Mac: the new map's p95 frame interval at 2,000 pins is no worse than the current app's at 40 pins in the same run, and no more than 1.5 × its own at 40 pins. The absolute budget (p95 ≤ 16.7 ms, hitches under 5 ms per second) is measured on a real iPhone when one can be installed on; that is blocked today on the owner signing in to Xcode, and it does not hold this phase. MapKit's clustering failed on its first measurements, and the model-side clusterer is built (DESIGN.md 3.3, MAP-PERF.md): the gate is measured on it, on a quiet machine. If the Mac mark does not follow the insets, the Mac map ends at the sidebar's edge (3.7).
- **Structure gate.** The lead looks at the six screens beside the wireframes and shows them to the owner. Phase 2 proceeds on the lead's judgement unless the owner objects.
- P3 (iPhone launch) is recorded as the baseline.

---

## Phase 2. Live data in Plan, Go, Search and Light; the old app comes out

**Goal.** The new shell is the only shell. Search, Home and the Library, the place card, the trip and Go run on the real models and can be edited. F and X take the files V2 holds in phase 1 wave D (Home's views and `Support/Home*`, `PanelChrome.swift`, `PanelRoot.swift`, the shells, `AppNavigator`, `Tests/Hosted/**`, the screens references) only after V2 has merged. The road-trip rows that live in the files these workers already make live (RP4 to RP7, RP13, RP21, RP28) are theirs; the road core waits for wave 2R. Everything the old shells and screens did still works, in its new home (DESIGN.md 1.5).

Workers run in parallel; the views and the values they show exist from phase 1 and the models exist already.

| Worker | Owns | Does |
|---|---|---|
| **F (find and library)** | `IterFeatures/Find/**`, `IterFeatures/Library/**`, `IterScreens/Panel/Home*`, `Suggestions*`, `Results*`, `IterScreens/Panel/Support/Home*` (`HomeParts`, `HomeRows`), `IterScreens/Find/**`, `IterScreens/Library/**` except `Sheets.swift`; `Tests/IterFeaturesTests/Find/**`, `Library/**`, `Tests/IterScreensTests/Find/**`, `Library/**` | Makes Home, Suggestions (local rows and the sample completer until phase 3) and Results live and interactive on `FindModel` and `LibraryModel`. The window and day chips. Sort, filters, the Sources popover with its military mark. All states of 2.1 to 2.3. Removes `FindPinClusterer`, `FindCluster`, `FindMapContent.clusters` and `FindModel+QuickChoices.swift` (the quick choices become the chips). **Home's place rows show the symbol of the place's kind** (arch) where the library has it (DESIGN.md 2.1; "Changes after REVIEW-3", D17): the library's `PlaceRow` gains the place's kinds, which it does not carry yet. **The road-trip premise:** RP4's labelled New Trip button by the Trips header (the order is in from phase 1's second shell pass); RP5's values, `LibraryModel.nextTripStart` carrying the card's three lines (DESIGN.md 2.1: that day's first Leave, its Driving and Distance totals, that night's stay, Light here from the conditions model the place card uses), drawn in the card in wave 2R; RP6's chips in their ruled order and wording, searching the sample catalogue with a fixed result in sample mode until phase 3's live categories |
| **C (place card)** | `IterFeatures/Conditions/**`, `IterScreens/Panel/PlaceCard*`, `IterScreens/Panel/Modules/**`, `IterScreens/Panel/Support/Place*` (`PlaceModules`, `PlaceHeaderLayout`, `PlaceText`), `IterScreens/Conditions/**`; `Tests/IterFeaturesTests/Conditions/**`, `Tests/IterScreensTests/Conditions/**` | Binds the modules of 2.4, including Why (3a) and the summary line. Ports the content of the old Conditions modules (factors, hourly, now, sources) into them. The military marks of 6.5. All states of 2.4. Add to Trip, Save, Edit, Share. **The default day** ("Changes after REVIEW-3", D15): a `ConditionsModel` given no day opens on the first day whose intent window has not ended (E15's rule for the week, E6's "next" for the chip). It lands here, with the deletion of the old screens, whose references it would otherwise move; until then the Panel's own `follow` selects the chip's day and window. **`ConditionsModel` exposes the sources still loading**, so the quick-forecast foot can append them when they fit on its one line ("Quick forecast from MET Norway · NOAA loading…", DESIGN.md 2.4 States); until then it reads "Quick forecast from MET Norway". **RP13: the road place's order** (DESIGN.md 2.4): header, actions, Light here, More from Apple Maps, Worth knowing, Look, the closed Light and Sky disclosure, Why this place, Sources; the photo spot keeps its order |
| **B (trip)** | `IterFeatures/Build/**`, `IterUI/Text/TripText.swift`, `IterScreens/Panel/Trip*`, `IterScreens/Panel/Support/TripTimeline.swift`, `IterScreens/Build/**`, `IterScreens/Phone/**`, `IterScreens/Library/Sheets.swift`, `IterScreens/Sheets/**`; `Tests/IterFeaturesTests/Build/**`, `Tests/IterScreensTests/Build/**`, `Phone/**`, new `Tests/IterScreensTests/Sheets/**`, `Tests/IterPlanTests/**` except `LiveSchedule*Tests.swift` | Makes the header, day strip and timeline live on `BuildModel`. Editing: window, set-up, walk-in, dwell, notes, reorder, add and remove stops, start place, undo. All states of 2.5. The modal sheets of 2.8 restyled (`IterScreens/Library/Sheets.swift` moves to `IterScreens/Sheets/`), and **the Score Legend sheet built there** from the Mac's `ScoreLegendView`. **RP21:** a trip's distances in tenths, each day's and the trip's the sum of the legs' as shown (DESIGN.md 6.1; `TripText`; the header reads "432.7 mi"). **R7-3, one instant, one row** (DESIGN.md 4.4), in `IterScreens/Panel/Support/TripTimeline.swift` (`TripTimeline.items`) and `TripView.swift`: no Park row into a flexible stop timed forward (its module's "about" time is the arrival), and no Leave row after a stop with no time spent at it when the leg after it is timed forward. **R7-4:** in `TripView.swift` every stop's plate shows its number, the waypoint included (today `.waypoint` draws `mappin`); only the lodging (bed) and the start place (house) show a symbol |
| **G (Go in the app)** | `IterPlan/Live/LiveSchedule.swift` (E22), `IterFeatures/Go/**`, `IterScreens/Panel/Go*`, `IterScreens/Go/**`, `iOS/Sources/Go/**`; `Tests/IterPlanTests/LiveSchedule*Tests.swift`, `Tests/IterGoTests/**`, `Tests/IterFeaturesTests/Go/**` and `Go*.swift`, `Tests/IterScreensTests/Go*.swift`, `Tests/Hosted/iOS/Go/**`, `Tests/Hosted/iOS/GoWiring/**` | **E22: Late, Missed and Leave now judged on arrival at the stop, with its tests.** Binds the tray and the medium and large content of 7.1 to `GoModel`: status first, by the state table of 7.1 (the clock word from `GoLeaveStatus`; the fit word from `GoStayInfo` only at a stop). Start Trip, the permission flow, End Trip, the undo row. **`GoSnapshot` carries the station's id** (the tray parses it from the station's name today) **and the day's sun events**, so the tray computes no astronomy (`GoTrayText` calls `Astronomy().sunEvents` today; REVIEW-4 note 12). Hands the map Go's position and the leg's road path (X draws them and runs rule 13's following). `GoText` gains the day word and the vocabulary of 6.3. **RP7's values** in `IterFeatures/Go`: Light here at "here" (the stop you are at, else your location, else the last stop passed) from the conditions model the place card uses, tonight's stay, the next leg's fuel, and the "If you stay for golden hour here" what-if through the scheduler with Undo; the three modules' views are the trip-costs team's, placed in wave 2R. Also `IterScreens/Panel/Support/GoTray*` |
| **X (shells and map wiring)** | `iOS/Sources/**` except `Go/`, `Mac/Sources/**`, `IterShell/**`, `Tests/IterShellTests/**`, `Design/tokens.json`, `Design/TOKENS.md`, `IterMap/**`, `IterFeatures/Map/**`, `IterFeatures/App/**`, `IterFeatures/Sample/**`, `Settings/**`, `Sharing/**`, the two files at the root of `IterScreens/`, `IterScreens/Panel/PanelRoot*`, `IterScreens/Panel/Support/**` except `Home*` (F), `Place*` (C), `GoTray*` (G) and `TripTimeline.swift` (B), `IterScreens/Maps/**`, `IterUI/**` except `Text/TripText.swift`, `Tests/Hosted/**` except `iOS/Go/**` and `iOS/GoWiring/**`, `Tests/IterUITests/**`, `Tests/IterMapTests/**`, `Tests/IterFeaturesTests/App/**`, `Map/**`, `Sample/**`, `Settings/**` and `Sharing/**`, `Tests/IterScreensTests/Maps/**`, `Panel/**`, `Support/**` and its two root test files, `project.yml`, `project-ios.yml`, `Package.swift` | `Shell2` becomes the shell (folders renamed to `Shell`). `MapSession` wired to the four models: layers, selection both ways, the camera rules of 3.6, the framing area. In Go (7.1): following and its re-frame cadence (rule 13), the routed leg in place of phase 1's straight line, the driven part dimmed. Mac commands rewritten to section 8 (map-mode items stubbed until phase 3). `Mac/Sources/App/SmokeSwitches.swift` reads `-IterPanel` (and the rig's aliases). Settings, sharing, import, recovery, store failure and the updater re-attached unchanged. Deletes the old shells and the old UI kit below. **The `layout/*` tokens take 1.4's numbers** when the old shell is deleted (`Window2Layout` holds them until then). **Share becomes a `ShareLink`** on every card and trip. **The new shell reads the rig's switches** the phase 1 rows did not carry: `-IterFindSelect` and `-IterInspector` on both shells (today only the old iOS shell reads the first and only the Mac the second), `-IterOpenStop` (the Mac's today) adopted into `LaunchOptions` or renamed, and a day switch so K5 opens on Thursday as wireframe 06 does; the iOS shell calls `IOSRig.rootAppeared` with the new shell, not the old one. **The road-trip premise:** the search prompt, "Search or plan a trip" (RP4 as amended by R7-1; `Panel/Support/PanelChrome.swift`, and the Mac and iPad sidebars' field), never shortened; **RP28**, the first-run guide's three pages (DESIGN.md 2.8). In the kit, with B: the Park row's "Arrive about" branch removed (`IterUI/Timeline/TimelineRows.swift`, R7-3) and the waypoint's plate drawn with its number (R7-4). The rest of `Panel/Support/**` stays X's |
| **TC1, TC3, TC4, TC6 (the trip-costs team)** | their folders and grants, as in wave 2R | Continue the work packages marked "now" in wave 2R, one builder at a time |
| **T (rig)** | `scripts/**`, `Rig/**` | `-IterShell` removed from every script; `shot-set.sh` writes the after set. `IOSRig.rootAppeared` takes the new shell. The shot scripts pass `-IterClock 12` and, for K5, the day switch, and use `-IterFindSelect`, `-IterInspector` and `-IterOpenStop` as X names them |

**Deletes** (with their tests and their PNGs under `Design/snapshots/rebuild/`):

| Area | Files | By |
|---|---|---|
| iOS shell and tabs | `iOS/Sources/Shell/PhoneShell.swift`, `PadShell.swift`, `IOSShell.swift`; `iOS/Sources/Screens/FindTab.swift`, `TripsTab.swift`, `SavedTab.swift`, `PadDetail.swift`, `PhoneScreens.swift`, `PhoneSupport.swift` | X |
| iOS Go tab | `iOS/Sources/Go/GoTab.swift` | G |
| Mac shell | `Mac/Sources/Shell/DetailView.swift`, `WindowShell.swift`, `Routes.swift`, `Lazy.swift`; `Mac/Sources/Sidebar/SidebarView.swift`, `ScoreLegendView.swift` (after B has built the legend sheet in `IterScreens/Sheets/`); the old `MainWindow.swift` and `ShellCommands.swift` bodies | X |
| Find screens | all of `IterScreens/Find/` | F |
| Conditions screens | `IterScreens/Conditions/PlacePageScreen.swift`, `ConditionsEntry.swift`, `ConditionsPlanModules.swift`, `ConditionsSkyModules.swift`, `ConditionsAroundModules.swift`, `ConditionsParts.swift` (content ported into `Panel/Modules/`; `ConditionsFormat.swift` moves there) | C |
| Trip screens | all of `IterScreens/Build/`; all of `IterScreens/Phone/` | B |
| Library screens | `IterScreens/Library/AllTrips.swift`, `SavedPlaces.swift`, `LibraryEntry.swift`, `LibrarySupport.swift` (the folder goes once B has moved `Sheets.swift` out) | F |
| Go screens | `IterScreens/Go/GoRootView.swift`, `GoSheetContent.swift`, `GoStartView.swift`, `GoFlow.swift`, `GoMapLayer.swift`, `GoMapCamera.swift`, `GoScheduleSection.swift`, `GoScreenContract.swift`, `GoSectionBridge.swift`, `GoUndoBanner.swift`, `GoPermissionRow.swift`, `Sections/GoHeroCard.swift`, `Sections/GoAlertsSection.swift`, `Sections/GoConditionsSection.swift`, `Sections/GoFreshnessNote.swift` (their content is ported into `Panel/Go*`). Kept and restyled: `Sections/GoText.swift`, `GoFinishedView.swift` | G |
| Map leftovers | `IterScreens/Maps/DaylightLayer.swift` (ported into `IterMap`) | X |
| UI kit | everything in the "Delete" column of DESIGN.md 4.7 | X (the files), with U's replacements already in place |
| Engine leftovers | `FindPinClusterer`, `FindCluster`, `FindMapContent.clusters`, `FindModel+QuickChoices.swift` and their tests | F |
| Switches | `-IterShell`, `-IterFindQuick`. The rig's screen switches (`-IterTab`, `-IterSection`, `-IterFindSelect`, `-IterOpenPlace`, `peek`/`half`/`full`) are **kept** as aliases of `-IterPanel` and the new detents | X, T |
| Docs | banners on `Design/SCREENS.md` and `Design/COMPONENTS.md` saying they describe a removed app (the rewrite is phase 5) | X |

`Preferences.mapStyle` is read through a shim until phase 3 migrates it (E11).

**Proves it.**
```
cd Packages/Iter && swift build && swift test                 # every bundle; IterUITests no longer lists known drift
grep -rn "FindPinClusterer\|PlacePageScreen\|TripBuilderPanel\|PhoneShell\b\|GlassGeometry\|_variant\|FindQuickChoice" Packages Mac iOS Widgets   # nothing
grep -rn "\.font(\.system(size:" Packages/Iter/Sources Mac/Sources iOS/Sources Widgets/Sources                                   # nothing
scripts/render.sh && scripts/smoke-mac.sh --no-build
scripts/smoke-mac.sh --no-build -- -IterPanel trip -IterSeedTrip YES -IterInspector YES
scripts/test-mac.sh
scripts/test-ios.sh && ITER_IOS_RUNTIME="iOS 26.5" scripts/test-ios.sh
scripts/shot-set.sh build/after                               # the before/after set and the K screens; plus each state with -IterState
scripts/bench-launch.sh                                       # gates P1, P2
scripts/bench-pins.sh && scripts/bench-pins.sh --ios          # P6 again, with real result pins
```
Without `-IterSampleDataEnabled` the render copy uses the live sources with an in-memory store (AUDIT section 7): one hidden live run of a search and a place card, read from the log, proves the real wiring.

**Ownership was checked by script** against the real file list (`python3 docs/redesign/ownership-check.py`) for phase 1, its wave D (with Y, V2, E1 and the trip-costs team's rows marked now), wave D once Y has merged (Z in Y's place: M1's and Y's camera files go to Z, which takes `MapSession.swift`, `MapSessionTests.swift` and the hosted Go tests from V2 only when V2 has merged, a hand-over with no overlap, so that state needs no check of its own), phase 2 (with the `Panel/Support` split and the trip-costs team's folders), wave 2R and phase 3: no file has two owners in any of them, and in phase 2 no file under the shells, `IterScreens`, `IterUI`, `IterFeatures`, `IterMap` or their tests is without one. `Package.swift` is counted for its owner in each phase; the trip-costs team's target blocks in it are grant G1's.

**Hosted tests added:** one `MKMapView` per window for its whole life (acceptance 3.7-1); selection round trip (row to pin, pin to row); the camera does not move on a score refresh; back steps one level; every row of the "old screens to new homes" tables has a test that reaches its new home; the glass counter (P15) reads at most 2 on each key screen; every timeline row's time equals the one above plus the duration shown (2.5 acceptance 1), on the sample trip and on `BuildPreviewData.canyonCountry(.driveDoesNotFit)`.

**Gates:** P1, P2 (launch no slower than the rig's baseline), P5, P10; P6 (relative) and P7.

---

## Wave 2R. The road core

**Goal.** Trip planning as the core (DESIGN.md, "Changes for the road-trip premise"): the stored fields of V6, the day start in the plan, the Costs bar, the Day pane, the drive row's fuel lines, stop kinds and Skip, the Stay module, Summary, the Garage, Trip Settings, fuel prices per leg, the EPA and EIA sources, and the two kit standards. **When:** right after phase 2's trip worker (B) has landed and before phase 3, because B makes `TripView` and `BuildModel` live and the road core goes into the same files; one owner per file. Rows marked **now** need nothing of phase 2 and run already, in the trip-costs team's folders and grants (its work packages are numbered as in its PLAN.md, section 3).

**Order.** TC7 (V6) and B2 (the day settings into the scheduler) first; J (the routes, the kit's drive row, the Settings hosts) and E1, the size cap, beside them (E1 may already have merged in phase 1 wave D); then TC5's EIA registration; then E2, the wiring, so the EIA provider never runs in the app without the cap; then TC8 places the views; then the lead's reviewer measures them, as it measured the six screens.

| Worker | Owns | Does |
|---|---|---|
| **TC1 (IterCosts)**, now | `Packages/Iter/Sources/IterCosts/**`, `Packages/Iter/Tests/IterCostsTests/**`, `Tools/epa/**`, `Tools/regions/**` (G6); its target blocks in `Package.swift` (G1) | WP1, WP2, WP2b, WP3: vehicles and the EPA catalogue (manual entry until the terms are read), fuel, lodging, day and trip totals computed from `IterPlan`'s values through `TripCostInputs`, the three distances, the per-leg price order (`FuelPriceResolver`, with the "latest available" mark from day 10 and the day-35 limit, both in whole UTC days: DESIGN.md 6.6) and the region table (`FuelRegions`, from the bundled state outlines), the formats of DESIGN.md 6.1. The Montana vectors, the price cases, P16 |
| **TC2 (E25)**, merged into `rebuild` (c318d14b, in 37776c6f) | `IterPlan/Schedule/Scheduler.swift`, `ScheduleTypes.swift`, `Packages/Iter/Tests/IterPlanTests/**` (G3, one round) | WP4: E25 (DESIGN.md 1.6), defaulted so no caller changes and nothing the app shows moves |
| **TC3 (models)**, now | `Packages/Iter/Sources/IterFeatures/Costs/**`, `Packages/Iter/Tests/IterFeaturesTests/Costs/**` (G2); the word `"IterCosts"` in `IterFeatures`' dependencies (G1) | WP5: `GarageModel`, `TripCostsModel`, `TripSettingsModel`, `StayModel`, `NextMoveModel` |
| **TC4 (views)**, now | `Packages/Iter/Sources/IterScreens/Costs/**`, `Packages/Iter/Tests/IterScreensTests/Costs/**`, `Design/snapshots/redesign/costs/**` (G2); the word `"IterCosts"` in `IterScreens`' dependencies (G1) | WP6: the Costs bar, the Day pane, the Summary (each naming a gas price's source once, at the highest level it covers: DESIGN.md 6.6, R7-2), Garage, the vehicle sheet, Trip Settings, the Stay module, Price here, LightHere, Go's Tonight and Fuel, and **StatTable** and **InlineValueField** from kit tokens only (change 3), with previews and Mac references, run twice |
| **TC6 (the EIA fetcher)**, now | `Packages/Iter/Sources/IterSourcesLive/EIA/**`, new `IterSources/Providers/FuelPriceProviding.swift`, `Packages/Iter/Tests/IterSourcesLiveTests/EIA/**` (G7) | WP3b: the weekly averages on demand (DESIGN.md 6.6, R9-2): GET only, the whole national file (no location sent); current for 7 days from the figure's Monday (UTC); a request that brings no newer week is a failure; a failure that reached a server waits 6 hours, an attempt that never reached one 60 seconds; one request per attempt, no retry; nothing requested and nothing kept used when the source is switched off (R9-1); parsers that fail closed, tested on saved files; no email or device identifier in a request. The "latest available" mark (from day 10) and the day-35 limit are TC1's resolver's |
| **TC5 (three registrations)** | `IterSources/Registry/SourceCatalogue.swift`, `Attribution.swift`, `docs/DATA-PROVIDERS.md`, `Packages/Iter/Tests/IterSourcesTests/SourceRegistryTests.swift`, `Packages/Iter/Sources/IterModel/Provenance.swift`, `Packages/Iter/Sources/IterFeatures/Settings/SettingsModel.swift` (G7, G8, change 4) | One commit each for the EPA data, EIA and the Census state outlines, each after its terms are read and cited in it (the EPA credit "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy."; EIA's "Source: U.S. Energy Information Administration" with the publication date, no logo). Each adds one `DataKind` case at the end (`.vehicleEconomy`, `.fuelPrice`, `.stateBoundaries`), its label in `kindName(_:)` ("Vehicle fuel economy", "Fuel prices", "State boundaries"), and one key line and one pin line in `SourceRegistryTests`; says whether `DataKind` is stored anywhere. The EIA commit also puts `.fuelPrice` in `SettingsModel`'s set of switchable kinds (on by default, applies the next time Iter opens: R9-1) and writes EIA's descriptor with `maxRetries: 0` and `maxBodyBytes: 131_072` (R9-2, R9-3); `SourceCatalogue.swift` has one owner, TC5. **Neither team waits on the other:** if the EIA registration is ready before E1's field is on `rebuild`, it registers with `maxRetries: 0` alone and adds the `maxBodyBytes` line in a follow-up commit once the field exists; E2's wiring test pins both values either way, so the wiring cannot land without the cap. After Y has merged. Proved by a whole-package build after each commit, `--filter IterSourcesTests` and the Settings tests; no snapshot recorded over |
| **TC7 (V6)**, first | the files of G4 | One schema step (DESIGN.md 1.7): the trip-costs fields after change 2 and RP32, `VehicleRecord`, and the lead's phase 2 store needs, which the lead lists in this row before the grant opens; a migration test from a V5 store the test builds; the `.iter` export and `duplicate` carry the fields |
| **B2 (trip values)**, first, the lead's | `IterFeatures/Build/**`, `Packages/Iter/Tests/IterFeaturesTests/Build/**` | `BuildModel` passes the trip's day settings into the scheduler (E25), with the 8:00 AM default, which is the caller's and not the scheduler's, and drops skipped stops; `BuildRowFactory` carries `StopSchedule.dayStart` into `BuildDrive` so the Leave row can read "Day start"; `TripSchedule.dayFlags` feed the Day pane's flags, with the words of DESIGN.md 2.5 and R10-10; each time a flag's line names is read as `~/Developer/claude/iter-trip-costs/e25/FLAG-TEXT-INPUTS.md` sets out (the free instant `prev.departAt ?? prev.arriveBy` and its verb, the timed-back test `safetyMargin > 0`, the setting's time from `DaySettings`), with no new schedule field; `BuildDayHeader` carries the Day pane's figures (E7: leave, arrive, distance in tenths, stops and skipped, flags); `TripCostInputs` is called in the recompute. Canyon Country's Friday is re-timed forward here (E25 c): SAMPLE-DATA is regenerated in this wave with the figures the trip-costs tests confirm |
| **J (routes, the kit, Settings)**, the lead's | `IterFeatures/App/AppRoute.swift`, `AppNavigator.swift`, `Preferences.swift`, `IterScreens/Panel/PanelRoot.swift`, `IterUI/Timeline/**`, `iOS/Sources/Settings/**`, `Mac/Sources/Settings/**`, `Packages/Iter/Package.swift`; `Packages/Iter/Tests/IterFeaturesTests/App/**`, `Packages/Iter/Tests/IterUITests/**` | `.tripSummary(UUID)` and `.garage` in the trip's stack (E13); the drive row's fuel lines (the fuel always exactly "2.8 gal · $8.67 at $3.098"; the source line only when the day's sources differ, R7-2), the skipped row, "Day start" and "No rest" on the Leave row (FLAG-TEXT-INPUTS.md section 1 gives the test for each), the short weekday of a time on another date (DESIGN.md 6.1, Time inside a day), and the numbered plates in the kit (DESIGN.md 4.4); the two last-used prices in `Preferences`; the Garage as a Settings section (iOS) and pane (Mac). Moves StatTable and InlineValueField into `IterUI` when the kit is next open (change 3) |
| **E1 (the source size cap)**, the lead's, first; may be built from now (phase 1 wave D) | `Packages/Iter/Sources/IterSources/Core/SourceDescriptor.swift`, `Packages/Iter/Sources/IterSources/HTTP/**`, `Packages/Iter/Tests/IterSourcesTests/SourceHTTPTests.swift`, new `Packages/Iter/Tests/IterSourcesTests/SourceHTTPBodyCapTests.swift` | **R9-3** (DESIGN.md E26): `RequestPolicy.maxBodyBytes: Int?` (nil = no cap, so no existing descriptor changes), honoured by `SourceHTTP` and `URLSessionTransport`: the transfer is cancelled at the cap, an over-cap body is an error like any other failure, nothing over the cap is kept in the session memo; tests at the cap, one byte over, and the memo. Proved by `swift build -j 2` and `--filter IterSourcesTests` |
| **E2 (the EIA wiring)**, the lead's, after E1 and TC5's EIA registration | `Packages/Iter/Sources/IterFeatures/App/AppContainer+Live.swift`, new `Packages/Iter/Tests/IterFeaturesTests/App/EIAWiringTests.swift` | **R9-4**: `EIAFuelPriceProvider(http:cache:)` built in `AppContainer+Live.swift` with the `http` and the persistent `SourceCache` built there, used only while the source is on (R9-1); the sample container gets none (the rig seeds the sample's average). Its test pins EIA's descriptor at `maxBodyBytes: 131_072` and `maxRetries: 0` and that the sample container has no provider, so the wiring cannot land without the cap. Proved by `swift build -j 2`, `--filter IterSourcesLiveTests`, `--filter IterFeaturesTests` |
| **TC8 (placement)**, after B and J | `IterScreens/Panel/TripView.swift`, `PlaceCardView.swift`, `GoTrayView.swift`, `IterScreens/Panel/Support/HomeParts.swift`, for this round | Places the trip-costs views in the Panel (the rulings' placement table, with change 1): the header's Days and Trip Settings, the Costs bar, the Day pane, the Moon caption, 2a's kind, Skip, three distances and Price here, the Stay module, the road place's Light here, Go's three modules and the stay question, the Next Trip card's three lines |
| **T (rig)** | `scripts/**`, `Rig/**` | `-IterSeedTrip montana`, which seeds the Montana sample with its vehicle, stay and **seeded regional average** (Rocky Mountain, $3.098, week of Jun 7, 2027; not a value EIA published), at `-IterNow 2027-06-12T07:30:00-06:00`; `-IterPanel summary`, `garage`; `-IterSheet tripSettings`, `vehicle`. The trip-costs team hands it the fixture; its vector A takes the seeded week at the sample's clock |
| Reviewer, the lead's | reads only | Measures every placed view against DESIGN.md and the frames 15 to 19, as REVIEW-3 and REVIEW-4 measured the six screens |

**Deletes:** the trip's More items Rename, Change Dates… and Set Start Place…, and the Change Dates sheet, once Trip Settings is placed (TC8, J).

**Proves it.**
```
cd Packages/Iter && swift build -j 2
swift test -j 2 --filter IterCostsTests            # Montana, the price cases, rounding, the parts-add-up property test, P16
swift test -j 2 --filter IterPlanTests             # E25's vectors and every earlier scheduler test
swift test -j 2 --filter IterStoreTests            # V5 to V6 from a store the test builds; old exports import
swift test -j 2 --filter IterSourcesTests          # the size cap: at the cap, one byte over, nothing over-cap memoised (E26)
swift test -j 2 --filter IterSourcesLiveTests      # the EIA parsers on saved files; the fetch rules of 6.6 (7 days from the Monday, 6 h, 60 s)
swift test -j 2 --filter IterFeaturesTests         # the Costs models; BuildModel's day settings and skipped stops
swift test -j 2 --filter IterScreensTests          # the Costs views, twice, comparing; the Panel references
MONTANA="-IterNow 2027-06-12T07:30:00-06:00 -IterSeedTrip montana"
ITER_SHOT_RUNTIME="iOS 26.5" scripts/shot-ios.sh iphone light build/2r/trip-montana.png $MONTANA -IterPanel trip -IterSheetDetent large   # frame 15
ITER_SHOT_RUNTIME="iOS 26.5" scripts/shot-ios.sh iphone light build/2r/summary.png $MONTANA -IterPanel summary -IterSheetDetent large      # frame 16
scripts/shot-mac.sh build/2r/summary-mac.png -- $MONTANA -IterPanel summary -IterInspector YES                                            # frame 17
```

**Gates:** P16; parts add up on Canyon Country and Montana (DESIGN.md 2.5 acceptance 12); every control labelled (principle 12, the accessibility walks of section 9); the reviewer's findings closed or ruled.

---

## Phase 3. The Maps functions

**Goal.** What makes it feel like Maps: live completion, recents, physical features, POI taps, pins and Move, Look Around, the Map Modes menu, light direction, imagery, the multi-stop hand-off, the full Mac menus. And the road-trip rows that need them: Find a Place to Stay (RP15), stops along the way (RP23), a trip from a sentence (RP24), App Intents (RP25), the menu items (RP26), Save Current Location (RP27), Open Day in Maps (E9).

| Worker | Owns | Does |
|---|---|---|
| **Q (search)** | new `IterSourcesLive/Apple/MapKitSearchCompleter.swift`, `IterSourcesLive/Apple/MapKitPlaceSearch.swift`, `IterDiscovery/AreaResolution.swift` (the corridor area), `IterFeatures/Find/**`, `IterScreens/Panel/Suggestions*`, `Home*` and `Support/Home*` (Recents and category chips), `IterScreens/Panel/Trip*` (the Find a Place to Stay link, the Find Stops Along the Way row and the Open Day in Maps button only), `IterScreens/Sheets/**` (New Trip's Describe Your Trip field and the Draft Trip sheet's host), tests | E2 (the `MKLocalSearchCompleter` adapter; the protocol and `FindModel`'s side are in from phase 1), E3, E14. Suggestions complete (2.2) on live completions, highlights, the offline and throttled lines, Recents with delete and clear, category chips that search the visible map, Search This Area. **Find a Place to Stay** (RP15, in place of the Find Hotels link of D16): hotels, campgrounds and RV parks within 15 km of the night's place in MapKit's relevance order, memory only, Use This Place moving the lodging stop; at the end of a day with no lodging stop, on the Day pane's flag and in the Stay module. **The road chips' live categories** (RP6). With the trip-costs team (TC9): **stops along the way** (RP23: the Ask Iter row, the trip's row, Results with the "Along Day 3's route" chip, Add on the right leg and day) and **a trip from a sentence** (RP24: the Suggestions row, the Describe Your Trip field, the Draft Trip sheet). The **Open Day in Maps** button on the Day pane, on H's URL. Signposts for P4 |
| **L (map layers)** | `IterMap/**`, `IterFeatures/Map/**`, `IterFeatures/App/Preferences.swift`, tests | E10, E11. **Save Current Location** in the location control's menu (RP27). The Map Modes menu (2.7) with persistence and migration from `mapStyle`. Light direction (3.4) driven by the card's day and window. Daylight ported. Imagery tile overlays with the timestamp plate and the states of 3.4; Radar disabled until approved. Leg labels. `selectableMapFeatures` on iOS; the long-press and context-menu pin drop; Move with the crosshair; What's Here on Mac |
| **K (place extras)** | `IterScreens/Panel/PlaceCard*`, `IterScreens/Panel/Modules/**`, new `IterScreens/Look/**`, tests | Look Around preview and viewers and their failing states (2.9), Apple's place detail (2.8) with its fallback, share links with `place-id`, Copy Coordinates |
| **H (hand-off)** | `IterGo/Handoff/**`, its tests | E9: the `/directions` URL with waypoints and `place-id`, and one per trip day for Open Day in Maps ("Part 1", "Part 2" over 15 points); `openMaps` kept for one stop |
| **A (Mac)** | `Mac/Sources/**` except `App/IterShortcuts.swift`, `Tests/Hosted/Mac/**` | Section 8 complete: every item, every shortcut, the context menus, with RP26's: Trip ▸ Trip Settings… (no key), Summary, Open Day in Apple Maps, Find Stops Along the Way…; Iter ▸ Garage…; **File ▸ Close Trip** (no key, enabled while a trip is open; DESIGN.md R10-3) and ⌥⌘I Show / Hide Trip Inspector, which hides only (R10-2). iPad gets the same shortcuts |
| **TC9 (IterTripAI)**, the trip-costs team | `Packages/Iter/Sources/IterTripAI/**`, `Packages/Iter/Tests/IterTripAITests/**`; its target block (G1) | WP7 and WP8: the corridor and the sentence pipelines, pure, against fakes; Q wires them into Search |
| **TC10 (IterIntents)**, the trip-costs team | `Packages/Iter/Sources/IterIntents/**`, `Packages/Iter/Tests/IterIntentsTests/**`, `iOS/Sources/App/IterShortcuts.swift`, `Mac/Sources/App/IterShortcuts.swift` (G5) | WP9: ten App Shortcuts and two indexed entities (RP25), the dialog strings tested word for word |

**Deletes:** the `mapStyle` shim and the Settings ▸ Map Style control (Mac and iOS); `FindSuggestions`' local-only path where the completer now supplies the rows; the old Add Spot mode banner code if any survived the port; `IterGo`'s legacy `?daddr=` URL builder.

**Proves it.**
```
cd Packages/Iter && swift test --filter IterSourcesLiveTests --filter IterFeaturesTests --filter IterMapTests --filter IterGoTests --filter IterScreensTests
scripts/test-mac.sh && scripts/test-ios.sh && ITER_IOS_RUNTIME="iOS 26.5" scripts/test-ios.sh
scripts/shot-set.sh build/phase3 all key-                       # the K screens again
scripts/shot-ios.sh iphone light build/phase3/k4-satellite.png $SAMPLE -IterPanel place -IterFindSelect saved -IterMapMode satellite   # light direction over imagery
scripts/shot-ios.sh iphone light build/phase3/k3-cloud.png $SAMPLE -IterPanel results -IterFindQuery "viewpoints near Canyonlands" -IterLayer cloud   # the timestamp plate
log show --last 2m --predicate 'subsystem == "com.dwjames.iter" && category == "perf"' | grep search.   # P4 intervals
```
Package tests added: the completer adapter against a scripted `MKLocalSearchCompleter` double (publishes within 5 ms; no request per keystroke beyond `queryFragment`); "Half Dome" resolves to a physical feature in a recorded response; the hand-off URL for 1, 2, 9 and 16 stops (14 waypoints at most); recents keep ten and survive relaunch; the preference migration; each imagery state of 3.4 from a scripted tile loader.

**Gates:** P4, P8, P9. Maps-parity items 1 to 16, 20 to 28 of MAPS-PARITY section 3 each have a test or a render named in the phase report (17 to 19 are owner decision O9).

---

## Phase 4. Go outside the app, and the iPad pass

| Worker | Owns | Does |
|---|---|---|
| **W (widgets)** | `Widgets/Sources/**`, `Tests/Hosted/iOS/Go/**` | The Live Activity, Dynamic Island and widgets of 7.2 and 7.4: status first, self-updating countdowns and progress, the strip drawn to scale, tinted and clear appearances, the stale style, one activity per day. **The Today widget** (RP29): the next move and Light here, from the same values as Go and the Next Trip card, with its frame drawn first. Removes the two deprecated `+` on `Text` |
| **O (notifications)** | `IterGo/Notifications/**` (wording and the "drive got longer" trigger only), tests | 7.3: titles and bodies in the vocabulary of 6.3 with day words; the new trigger at +10 min |
| **P (iPad)** | `iOS/Sources/Shell/Pad*`, `Tests/Hosted/iOS/Shell/Pad*` | The size-class rules of 1.3 at every iPad width (full, two-thirds, half, Slide Over), the sidebar auto-hide under 1180 pt, keyboard shortcuts, pointer hover, the Go tray as the sidebar's first section (7.1) |
| **G (Go polish)** | `IterScreens/Panel/Go*`, `iOS/Sources/Go/**` | The finished summary, offline plate, Low Power wording, the next-best stop line |

**Deletes:** the old widget view code replaced in `Widgets/Sources/Views/` (`GoParts.swift` pieces that drew the old chip and the old "Arrive in" layout); the old Go snapshots under `Design/snapshots/rebuild/go/`.

**Proves it.**
```
ITER_SNAPSHOT_RECORD=1 scripts/test-ios.sh                    # writes Design/snapshots/redesign/go/* for every GoSample × presentation
scripts/test-ios.sh && ITER_IOS_RUNTIME="iOS 26.5" scripts/test-ios.sh
cd Packages/Iter && swift test --filter IterGoTests --filter IterGoActivityTests
scripts/shot-ios.sh ipad light build/phase4/ipad-go.png -IterPanel go -IterGoSample leaveSoon
scripts/shot-ios.sh ipad light build/phase4/ipad-trip.png $SAMPLE -IterPanel trip -IterInspector YES
```
Renders to look at: every `GoSample` in the Lock Screen, compact, minimal and expanded presentations, in light, dark, tinted and clear, with `leaveSoon` laid beside wireframe 12; the iPad at four widths.

**Cannot be proven headlessly** (goes on the owner's device checklist): a Live Activity running on the system, notification delivery and actions, background location on a real drive, the hand-off into Apple Maps.

**Gates:** P14.

---

## Phase 5. Hardening: accessibility, performance, references, documents

| Worker | Owns | Does |
|---|---|---|
| **V (verification)** | `Tests/Hosted/**`, `Packages/Iter/Tests/**/Snapshots/**`, `Design/snapshots/redesign/**` | The eight-state matrix (DESIGN.md section 9) for K1 to K6 on iPhone, K3 to K5 on Mac and iPad, and for **Summary, the Garage and Trip Settings** on all three; the arithmetic checks, which **include the costs**: on Canyon Country and Montana every Day pane's and Summary's distance, driving, fuel, lodging and total is the sum of its parts as shown, and every fuel figure names its price's source and date; AX5; a 12-hour and a 24-hour clock; Double-Length; one right-to-left language; iPhone landscape; Mac at 761 × 600, 960 × 640, 1280 × 820 and full screen. Records the final references. Runs the DESIGN-STANDARDS checklist on the renders and files each "no" |
| **R (repairs)** | whatever V files, by ticket, one owner per file | Fixes |
| **Z (performance)** | `IterMap/**`, `IterFeatures/App/IterPerf.swift`, `docs/PERFORMANCE.md` | All budgets P1 to P15 measured and written down with the commands; tuning where a budget is missed. The real-iPhone run of P6 if a phone can be installed on by then |
| **T (rig)** | `scripts/**`, `Rig/**` | `shot-set.sh --matrix` |
| **D (documents)** | `Design/GLASS-RULES.md`, `TOKENS.md`, `COMPONENTS.md`, `SCREENS.md`, `HIERARCHY.md`, `IOS-REFERENCE.md`, `FIGMA-MAP.md`, `README.md`, `CHANGELOG.md`, `docs/ARCHITECTURE.md`, `docs/ROADMAP.md` | Rewrites them to match what was built; GLASS-RULES loses the private variant, the measured radii and the in-sheet tab bar; SCREENS and COMPONENTS are replaced, not patched |

**Known test debts**, filed by V and fixed by R: `FindResultsTargetTests.theDayIsTheWeekGridsFirstColumnEverywhereAndAtEveryHour` holds the main actor about 2.4 s; `SourceZoneRowTests`, `BuildDrivesTests.closingCancelsQueuedAndRunningLookups` and three Find place-card snapshot tests have failed only under load (INTEGRATION-1 section 7 lists them; none failed in its runs); the snapshot helper may take a picture before layout settles under extreme load (INTEGRATION-1 section 7a). `PanelMetrics.hitSlop` assumes a 20 pt line, so at large text sizes the hit areas come out a little smaller or larger than meant: size them from the measured line (REVIEW-4 note 11).

**Deletes:** `Design/snapshots/rebuild/` in full (the old app's renders) once `Design/snapshots/redesign/` is complete; `Design/snapshots/` top-level pre-rebuild renders and `Design/snapshots-before-firstlight/` if the owner agrees (they describe an app two generations old); any `#if` or dead type the earlier phases left. `docs/redesign/baseline/` is kept: it is the "before".

**Proves it.**
```
scripts/test.sh                                               # everything: both packages, Mac hosted, iOS on 27.2 and 26.5
scripts/bench-launch.sh
scripts/bench-pins.sh && scripts/bench-pins.sh --ios
scripts/shot-set.sh build/final all --matrix                  # the eight states, AX5, both clocks, Double-Length, Arabic
ITER_BENCH=1 swift test -c release --filter EngineBenchmark
```

**Gates:** every **gate** budget; every MUST on the checklist answered yes on a render; the owner's first-look checklist (TESTING.md, TESTING-iOS.md) done on a real Mac window and a real iPhone. That last step is a person's, and it is the first time drag, menus, hover and a running Live Activity are seen for real.

---

## What happens to the existing snapshot tests

| Today | Becomes |
|---|---|
| `IterUITests`: 119 tests, 64 failing on macOS 27.2.1 by text rasterisation | Phase 0 re-records the survivors. Phase 1 adds the new components. Phase 2 deletes the tests of deleted components. From then on the bundle is a gate again |
| `IterScreensTests`: 148 tests that write PNGs and compare nothing | Phase 0 makes them compare. Phase 1 adds `Panel/` screens, driven by the package's preview fixtures for state coverage (`FindPreviewData`, `ConditionsPreviewData`, `BuildPreviewData`, `GoSample`). Phase 2 deletes the old screen tests with their screens |
| `Tests/Hosted/Mac` window snapshots (`mac-*`), which draw no glass or pins | Structure is judged on `scripts/shot-mac.sh` PNGs instead, which draw both. The hosted tests stay for behaviour (one map per window, selection, camera) and lose their role as pictures |
| `Tests/Hosted/iOS` shell, Go, widget renders | Shell replaced in phases 1 and 2; Go and widgets in phase 4 |
| References under `Design/snapshots/rebuild/` | Frozen; deleted in phase 5. New references under `Design/snapshots/redesign/` with the OS build recorded beside them |
| `docs/redesign/baseline/` (the rig's before set) | Kept; `scripts/shot-set.sh build/after` writes the after set under the same names |
| Tolerance | Unchanged, plus the "reference from another OS build" skip, so a system update shows as a warning to re-record, not as 64 failures |

---

## Risks

| # | Risk | Sign | Answer |
|---|---|---|---|
| 1 | `MKMapView` in a representable does not sit cleanly under the system sheet, sidebar and inspector (safe areas, gestures passing through, the mark's position on either platform) | Phase 1 renders | It is the first thing built, by two workers (M1, M2). Fallbacks in DESIGN.md 3.7. If the sheet's background interaction does not reach a hosted `MKMapView` on 26.0, the map stays hosted but the sheet is presented from a UIKit container; the screens do not change |
| 2 | MapKit clustering misses the relative frame gate or flickers at 2,000 pins; many `.required` annotations overlap | P6, P7 in phase 1 | **Happened**: MapKit re-formed clusters while the map slid and held the main thread at 2,000 pins. The model-side clusterer, same annotation classes, is the design (DESIGN.md 3.3) |
| 3 | The system search field misbehaves inside the sheet (it moves to the bottom toolbar on iOS 26, or shows a title row, or cannot report focus) | Phase 1 K1, K2, rendered both ways | **Happened** on iOS 26.5 (the bottom bar, an empty bar row, no focus offscreen). The hosted `UISearchBar` is the field (DESIGN.md overrule 5) |
| 4 | Public regular glass on the Mac card is hard to read over bright imagery | `scripts/shot-mac.sh --dark` and light over Satellite in phase 3 | Explore is the default mode, which is the easy case. Fallback: opaque card. Decided at the owner's first look |
| 5 | A 12-hour clock or a long locality breaks an alignment that held in the wireframes | Phase 1 K5 with both clocks; phase 5 matrix | Widths are measured from the widest time; second lines truncate at the tail; no fixed heights |
| 6 | The 27.2 simulator offers only the "iPhone Duo" shape | Known | Phone layout is judged on iPhone 17 Pro on 26.5; both are rendered |
| 7 | Launch slows because the map and panel are created together | P1, P2 at phase 2 | The panel's lists are lazy; conditions for off-screen rows are not requested; the map applies annotations after first frame |
| 8 | Scope: phase 1 is no longer thin under the surface (ten workers; the values behind every wireframe number) and phase 2 holds most deletions | Either overruns | Phase 1's value items are small and each is tested on its own; if one lags, its screen shows the old value for that one figure and the phase report says which. In phase 2, if one stage lags, it ships its phase 1 view for one more phase and the old screen for that stage stays deleted, never restored |
| 9 | Engine edits leak past the files in rule 4 | Diff review | Rule 4 is a closed list of files, each with one owner; a phase report lists every file touched outside `IterUI`, `IterScreens`, `IterMap`, `IterFeatures`, the shells and the widgets, and each must be on that list |
| 10 | Directions and completer throttling during development | `MKError.loadingThrottled` in logs | Sample data by default; live runs are single, deliberate, and logged |
| 11 | Several workers in one worktree | Conflicts | The ownership tables above; `Package.swift` and each project spec have exactly one owner per phase; the rig worker alone owns `scripts/` and `Rig/` |
| 12 | Score accuracy (uncalibrated factors, no light pollution or seeing) is unchanged by a redesign | Owner expectation of "accurate" | The design shows the working (sources, ages, confidence, Why) and never hides a gap; calibration stays a data task on the roadmap, and the night card says which inputs are missing |
| 13 | E21 and E23 change numbers the current app and its tests show (every trip leave-by moves earlier by the margin; the Go sample's times move) | Old tests and references fail in phase 1 | P owns those tests and re-records the old Trip Builder and Go references once; the changes are the point, and the CHANGELOG says so. E22 changes when Go says Late; its tests pin the three cases at two walk-in lengths |
| 14 | The absolute frame budget is never measured because no phone can be installed on | The owner has not signed in to Xcode | The relative gate holds the phases; the real-iPhone run is on the owner's checklist and is the first item of phase 5 if it becomes possible |
