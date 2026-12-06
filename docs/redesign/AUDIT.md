# Iter audit before the map-first redesign

Written 2026-12-06 on branch `rebuild` (worktree `Iter-rebuild`, commit `b1296f6c`, identical to `main`). No source file was changed. The aim: tell the designer and the builders what exists, what to keep, and what the app measures today, before Iter becomes map-first like Apple Maps, with Flighty-style dense detail, on Liquid Glass.

The labels used throughout:
- **(run)** means it was measured on this Mac today. The commands are in section 6.
- **(code)** means it was read in the source, with file and line.
- **(img)** means it was seen in a committed render. Paths are relative to `Design/snapshots/rebuild/` unless they start with `Design/` or `docs/`.

Paths under `Packages/Iter/Sources/` are written without that prefix, for example `IterScreens/Find/FindMapView.swift:85`.

---

## 1. Goals against code

### The owner's November goals (22 Nov)

| Goal | Today | Evidence |
|---|---|---|
| Full rebuild of the Mac and iOS apps | **Met** | `project.yml` and `project-ios.yml` define the `Iter`, `Iter iOS` and `IterWidgets` targets. There are 16 package targets in `Packages/Iter/Package.swift`. 2,025 package tests run (section 6) |
| As free as possible | **Met** | No source needs a key or an account (`IterSources/Registry/SourceCatalogue.swift`). Settings ▸ Keys says no key is needed (`Mac/Sources/Settings/KeysSettingsPane.swift`) |
| Good sources | **Partial** | The forecast is NOAA HRRR, then GFS, then MET Norway. There are also METAR/TAF, NWS, SWPC, the HMS smoke feed, terrain tiles and USGS (`docs/DATA-PROVIDERS.md`). Missing: light pollution (Bortle) and seeing are stubs that always answer "no source". GIBS cloud imagery, EUMETSAT and IEM radar have adapters, but nothing draws them (`IterScreens/Go/GoMapLayer.swift:93`, an empty `overlays` builder) |
| Find places with AI, searching maps, Google, Reddit and others | **Partial** | `IterDiscovery/DiscoveryEngine.swift` sends the search to Apple Maps search and POIs, OpenStreetMap Overpass, USGS names, Wikipedia, Wikivoyage and Commons. Foundation Models is wrapped in `IterAI`, with `BasicQueryParser` as the fallback. **Reddit and Google always show as unavailable** (`IterDiscovery/SourceStatus.swift:73-85`) |
| Weather and sky data for each spot | **Met** | `IterConditions` (the `ConditionsService` actor), `IterSky/ForecastSkyIndex.swift` and `IterSky/LiveSkyIndex.swift` |
| A trip-building experience | **Met** | `IterFeatures` `BuildModel`, `IterScreens/Build/TripBuilderPanel.swift`, the `IterPlan` scheduler (backward schedule, dwell, start place, issues) |
| iOS trip mode with Maps: ETA, leave times, current weather, forecast, live sky index | **Met in code, never run on a device** | The `IterGo` engine. `iOS/Sources/Go/GoController.swift`. ETA comes from `MKDirections.calculateETA` (`IterSourcesLive/Apple/MapKitDirections.swift:74`). Also `IterScreens/Go/Sections/GoHeroCard.swift`, `GoConditionsSection.swift`, the Live Activity, the Dynamic Island and the widget (`Widgets/Sources`). No drive, no background run and no Live Activity has run on a phone (ROADMAP "Do first") |
| Military sources as much as possible | **Partial** | Only three sources are military-origin: METAR from military airfields through NOAA AWC (`SourceCatalogue.swift:150-154`), the World Magnetic Model and MGRS (`SourceCatalogue.swift:339-348`). USNO is a test oracle only (decision D10). Everything else is civil government or open data |

### The four stages

| Stage | Today | Evidence |
|---|---|---|
| Find | **Partial.** The pipeline and the UI work. It is not a Maps-grade search: no live completion, no recent searches, Apple POIs cannot be selected, Reddit and Google are off | `IterFeatures/Find/FindModel.swift:136-140` (suggestions are a local parse of the text). `IterScreens/Find/FindMapView.swift:85` (no `mapFeatureSelection`) |
| Conditions | **Met.** Every value has a source line and its state is shown honestly. It lives on a full page that replaces the map | `IterScreens/Conditions/*`, `PlacePageScreen.swift`. On the Mac this is the `.place` route (`Mac/Sources/Shell/DetailView.swift:24-27`) |
| Build | **Met** | `IterScreens/Build/*`, `IterUI/TripBuilder/*`. Mac: route map plus the system inspector (`DetailView.swift:36-75`) |
| Go (iPhone) | **Met in code** (engine and UI). Not checked on a device | `IterGo` (232 tests), `IterScreens/Go/*`, `iOS/Sources/Go/*`, `Widgets/Sources/*` |

### Every number the app shows, where it comes from, and how its freshness is shown

| Number | Where it appears | Where it comes from | How freshness is shown |
|---|---|---|---|
| Sky Index score (0-100) in the score chip | Find rows, pins and card. Place page header. Trip stops. Outlook rows. Go | `ForecastSkyIndex` (`IterSky/ForecastSkyIndex.swift`), from the composite forecast in `ConditionsService` (HRRR, then GFS, then MET Norway for gaps). Find reads it through `IterFeatures/Find/FindScores.swift` ("the headline window of today") | **Find chips show none.** `FindScore` has no age field, only a confidence (`FindScores.swift:6-25`); low confidence draws the chip faded. Place page: `ConditionsStateLine` reads "Stale, as of HH:MM", "Quick forecast from MET Norway; NOAA forecast loading" or "Forecast from …, offline" (`IterScreens/Conditions/ConditionsFormat.swift:168-190`). The sources foot puts a warning symbol on any stale line (`ConditionsAroundModules.swift:200-219`). Stale means older than 3 h (`IterSky/Freshness.swift:9`) |
| Live Sky Index | Conditions "Now" module ("Live Sunset 64 (forecast 58)"). Go conditions section | `LiveSkyIndex` blends the nearest METAR/NWS observation (weighted by distance and age), the first hours of the HRRR nowcast and the forecast (`IterSky/LiveSkyIndex.swift`) | An observation older than 90 min is dropped and labelled (`ConditionsAroundModules.swift:113-116`). In Go, `GoFreshnessNote` lists stale or offline inputs (`IterScreens/Go/Sections/GoFreshnessNote.swift`), and the hero stops sounding certain after 15 min (`GoText.swift:72-79`) |
| Window times (sunrise, sunset, golden hour, blue hour, night) and the chip's time | Everywhere | Computed on the device by `IterAstro` and `IterSky` `LightEngine`, shortened by the 72-azimuth terrain horizon where one is cached. Shown in the stop's own time zone | Not needed (computed). Never labelled with a day, see rough spot 3 |
| Temperature, wind, visibility, cloud | Conditions Hourly (`ConditionsAroundModules.swift:49`). Now (`:123`). Go conditions | Composite forecast. Now uses the nearest station's observation | The Now title gives station, distance and age: "Canyonlands Field (KCNY), 38 km, 47 min ago" (`ConditionsFormat.swift:198-206`). Hourly has no age of its own; it relies on the page's state line |
| Drive time | Find rows ("39 min drive"). Build drive rows and trip totals. Go | `MKDirections`, with `departureDate` set when a departure is known (`MapKitDirections.swift:57-74`). Find asks for at most 10 visible rows, 2 at a time (`FindSupport.swift:29`, `FindModel+DriveTimes.swift:21-38`) | Find shows "~25 min straight-line" until the router answers (`FindTypes.swift:155-158`). Build labels each row "With traffic", "Typical", "Sample drive time" or "No road route found. Showing a straight-line estimate" (`IterScreens/Build/BuilderDrive.swift:105-117`). Totals get "(estimated)". Go has an "offline estimate" label and stale-ETA lines in `GoFreshnessNote` |
| Distance | Find rows ("34 km from you" or "from the search centre") | Great-circle distance (`FindTypes.swift:208-212`) | Not needed |
| Leave-by, arrive, set-up, shoot-until | Build stop cards and drive rows. Go hero | `IterPlan` scheduler (backward from the window start). Go uses the live schedule and freezes the times at departure | Go only, through the freshness note. **The Go headline has no day word** (rough spot 3) |
| Confidence (Low, Medium, High) | Window rows, outlook, Go | Lead time, missing inputs, staleness (`IterSky`) | Three bars (`IterUI/Conditions/ConfidenceIndicator.swift`). Rows fade further out |
| "5 sources searched · 0 s" | Find results header | `DiscoveryEngine` source statuses | Per-source chips behind "Sources ›" |

---

## 2. Module map

Line counts are Swift lines (`wc -l`). Test counts are the counts Swift Testing reported in today's run (section 6). Verdicts are for a map-first redesign:
- **KEEP** means it stays as it is.
- **REWORK** means keep the logic and change the API or the look.
- **REPLACE** means build it new.

### Package `Packages/Iter` (16 libraries, one tool)

| Target | Owns | Lines | Tests | UI? | Verdict | Reason |
|---|---|---:|---:|---|---|---|
| `IterModel` | Value types, provenance (`Sourced`, `DataState`), weather fields, the coordinate parser | 1,608 | 54 | none | **KEEP** | Pure value types; the base of everything |
| `IterAstro` | Sun, moon and galactic-centre positions and events | 738 | 38 | none | **KEEP** | Pure. Benchmarks hold (section 6) |
| `IterSky` | Light windows, Forecast and Live Sky Index, terrain, confidence, staleness | 1,923 | 158 | none | **KEEP** | The core of the "accurate" goal. Calibration is a data task, not a redesign task |
| `IterPlan` | Scheduler, live schedule, offline ETA, alarm plan, day layout, builder rows | 1,424 | 129 | none | **KEEP** | Pure, and the Flighty-style times come from here |
| `IterStore` | SwiftData V1 to V5, migration, backup, repositories with undo, `.iter` v1 and v2, merge | 4,791 | 202 | none | **KEEP** | Touches the owner's real data; do not disturb |
| `IterSources` | Provider protocols, registry, cache, HTTP, rate limiter, key vault | 2,549 | 66 | none | **KEEP** | Clean seam for new providers |
| `IterSourcesLive` | MapKit and feed adapters, GRIB2, Terrarium, WMM, MGRS | 7,238 | 419 | MapKit services only | **KEEP** | A Maps-like search adds one completer adapter here; nothing is replaced |
| `IterAI` | Foundation Models wrapper (weak-linked) | 665 | 20 | none | **KEEP** | Small and fakeable |
| `IterDiscovery` | The Find pipeline: plan, area, fan-out, verify, merge, rank, cite | 2,926 | 108 | none | **KEEP** | Grounding rule tested |
| `IterConditions` | `ConditionsService` actor, composite forecast, observations, nowcast, offline packs | 2,260 | 55 | none | **KEEP** | |
| `IterGo` | Trip-mode engine: run state, location policy, ETA refresh, notifications, snapshot writer | 4,717 | 232 | UIKit only for battery (`Power/DevicePowerMonitor.swift`) | **KEEP** | Engine tested with scripted traces |
| `IterGoActivity` | Live Activity attributes and content, `GoSnapshot` | 1,332 | 17 | none | **KEEP** | The data contract for the widgets |
| `IterSync` | A placeholder type | 6 | 1 | none | **REPLACE or delete** | Not a redesign concern (ROADMAP) |
| `IterFeatures` | `@MainActor @Observable` models per stage (`FindModel`, `ConditionsModel`, `BuildModel`, `GoModel`, `LibraryModel`, `SettingsModel`), preferences, launch options, `AppContainer` | 8,848 | 259 | **none** (no SwiftUI import) | **KEEP, extend** | Models already hold map content (`FindMapContent`, `BuildModel.mapContent`, `cameraRegion`). A map-first shell needs one shared selection and map-state owner across the stages; add it, do not rewrite |
| `IterUI` | Tokens (generated), colours, fonts, ramp, `ScoreChip`, sidebar parts, Trip Builder parts, glass controls, text helpers | 4,809 | 119 (64 snapshot issues fail, section 6) | SwiftUI | **REWORK** | Keep tokens, `ScoreChip`, `WindowSymbol`, the `Text/*` helpers and the `DataState` and confidence views. Rework the controls (`MapControlStack`, `GlassCircleButtonStyle`, `PlaceActionStyle`) and the card components for the new surfaces. `SourceLine`, `LeaveByCard`, `LiveSkyCard` and `NextStopCard` are built but **used by no screen** (only by snapshots) |
| `IterScreens` | Shared screens: Find, Conditions, Build, Go, Library, maps, phone compositions | 9,848 | 148 (they record but do not compare, section 7) | SwiftUI + MapKit | **REPLACE the layout and map layer, REWORK the content** | The five `Map` views, the cards and the page structure are what the redesign changes. The Conditions modules, Go sections and Builder rows hold good content worth porting |
| `iter-tokens` (tool) | Exports and imports `Design/tokens.json` | 92 | — | none | **KEEP** | |

### Other targets

| Target | Owns | Lines | Tests | Verdict | Reason |
|---|---|---:|---:|---|---|
| `Packages/IterUpdater` (`IterUpdater`, `IterReleaseKit`, `IterReleaseTool`, `UpdaterFixture`) | Mac self-updater and release tool | 949 + 143 + 144 + 53 | 78 + 13 (not run today) | **KEEP** | No UI in the library (Foundation, CryptoKit, Security) |
| Mac app `Iter` (`Mac/Sources`) | Window, sidebar, detail routing, commands, Settings panes, updater screens, recovery and store-failure views, smoke switches | 2,386 | 44 hosted (`Tests/Hosted/Mac`, not run today) | **REWORK** | The detail is routed per section (`DetailView.swift`), with the place page replacing the map. Map-first needs one persistent map with cards over it. Keep the commands, Settings, updater, recovery and safety wiring |
| iOS app `Iter iOS` (`iOS/Sources`) | Phone shell (one always-on sheet with the tabs inside, D6), iPad split view, Go controller, sharing, Settings, first-run | 2,335 | 75 hosted (`Tests/Hosted/iOS`, not run today) | **REWORK** | The phone shell is already the Maps pattern (map plus sheet). Keep it and rebuild what is inside the sheet. The iPad shell is a sidebar plus detail, not map-first |
| `IterWidgets` (`Widgets/Sources`) | Live Activity, Dynamic Island, the "Next Stop" Home and Lock Screen widget | 1,152 | rendered by the iOS hosted tests | **KEEP, restyle** | Values-in views over `GoSnapshot`. Two deprecation warnings (`GoWidgetViews.swift:252-253`) |

**Code with no UI in it, which can sit under a new shell untouched:**
- `IterModel`, `IterAstro`, `IterSky`, `IterPlan`
- `IterStore`, `IterSources`, `IterSourcesLive` (MapKit services only, no views)
- `IterAI`, `IterDiscovery`, `IterConditions`
- `IterGo` (UIKit only for battery state), `IterGoActivity`
- `IterFeatures` (no SwiftUI import)
- `IterUpdater`

That is about 41,000 lines and about 1,730 tests. The redesign touches `IterUI`, `IterScreens`, the two app shells and the widget views: about 20,500 lines.

---

## 3. Screen inventory

The snapshot folders:
- `mac/` holds hosted whole-window renders. Map tiles draw in them, glass and annotations do not (section 7).
- `screens/` holds package offscreen renders. There is no map in them.
- `ios/screens/` and `ios/` hold offscreen iOS renders.
- `ios/sim/` holds real simulator screenshots, with glass and maps drawn.
- `go/` holds Go renders.

Every name below exists as `-light.png` and `-dark.png` unless the path ends in `.png`.

**Note on the old renders.** The top level of `Design/snapshots/` (explore-*, spot-*, locations-*, onboarding-*, settings-weather-*, update-*) shows the **pre-rebuild app** and does not match the code. `Design/SCREENS.md` and the per-component sections of `Design/COMPONENTS.md` also describe the old app (their own banners say so).

### Mac

| Surface | Source | Snapshots | What the user does |
|---|---|---|---|
| Main window: sidebar plus detail | `Mac/Sources/Shell/MainWindow.swift`, `WindowShell.swift`, `Sidebar/SidebarView.swift`, `IterUI/Sidebar/*` | `mac/mac-sidebar-sample-banner`, `sidebar-panel`, `sidebar-parts` | Moves between Find, All Trips (pinned trips and folders) and Saved Places (folders) |
| Sidebar search field | `IterUI/Sidebar/SidebarSearchField.swift` | (in every `mac/` window) | Types a place or a request. Return runs Find |
| Sidebar bottom bar: legend popover and + menu | `IterUI/Sidebar/SidebarBottomBar.swift:52,56`, `Mac/Sources/Sidebar/ScoreLegendView.swift` | `mac/mac-sidebar-legend` | Reads what the colours and scores mean. Adds a trip, folder or spot |
| Find: full-bleed map with a floating glass card | `IterScreens/Find/FindEntry.swift`, `FindCardLayout.swift`, `FindMapView.swift`, `FindPins.swift` | `mac/mac-find-empty`, `mac-find-searching`, `mac-find-results`, `mac-find-basic-search`, `mac-find-source-down`, `screens/find-*` | Searches. Sees results as score-chip pins and a ranked list. Filters by kind, changes the order, opens Sources |
| Find: results card (order menu, filter chips, source list, lookup card) | `FindResultsCard.swift`, `FindProgressViews.swift`, `FindRowView.swift` | `screens/find-results`, `find-lookup`, `find-sources-list`, `find-suggestions` | Picks a result. Reads why it is there and which sources found it |
| Find: place card (photo or Look Around or satellite, actions, sources) | `FindPlaceCard.swift`, `FindImagery.swift`, `FindCardContent.swift` | `mac/mac-find-place-card`, `screens/find-place-card` | Add to Trip, Save, Open in Maps, Share, More. Reads the light and the score |
| Find: own spot card with coordinates, Add Spot mode, Adjust Location crosshair, Move This Spot tip | `FindCoordinateSection.swift`, `FindMapView.swift:251-276`, `FindTips.swift` | `mac/mac-find-own-spot-card`, `screens/find-place-card-own-spot` | Drops a pin, drags their own pin, reads MGRS and magnetic bearing |
| All Trips (grid of trip cards, folders) | `IterScreens/Library/AllTrips.swift` | `mac/mac-allTrips-empty`, `mac-allTrips-populated`, `screens/all-trips-*` | Opens, shares, moves or deletes trips (context menus) |
| Trip: route map plus the Trip Builder in the inspector | `Mac/Sources/Shell/DetailView.swift:36-75`, `IterScreens/Build/TripRouteMap.swift`, `TripBuilderPanel.swift` | `mac/mac-trip`, `screens/builder-panel-*`, `builder-*` | Reads days, stops and drives. Picks the window, kind, dwell, set-up and notes. Reorders by drag. Changes transfer timing |
| Trip Builder: header (share, More), meta row, day selector, day cards, stop cards, drive and transfer rows | `IterScreens/Build/BuilderHeader.swift`, `BuilderRows.swift`, `BuilderStop.swift`, `BuilderDrive.swift`, `IterUI/TripBuilder/*` | `builder-header-card`, `builder-meta-row`, `builder-day-selector`, `builder-stop-card`, `builder-drive-segments`, `builder-footer`, `screens/builder-panel-conflict`, `builder-panel-drive-failed`, `builder-panel-start-place` | As above |
| Add Stop popover; set-up time popover; stop context menu | `BuilderRows.swift:130`, `IterUI/TripBuilder/StopCard.swift:121`, `BuilderStop.swift:33` | — | Adds a saved place to a day. Edits the walk-in and set-up time |
| Saved Places (map plus list, folders) | `IterScreens/Library/SavedPlaces.swift` | `mac/mac-savedPlaces`, `mac-savedPlaces-folder`, `screens/saved-places*` | Browses, edits and files saved places |
| Place page (Conditions) | `IterScreens/Conditions/PlacePageScreen.swift`, `ConditionsPlanModules.swift` (When to Go, Outlook, Windows and factors), `ConditionsSkyModules.swift` (timeline, compass, scrubber), `ConditionsAroundModules.swift` (Hourly, Now, Good to Know, Sources) | `mac/mac-place-complete`, `mac-place-loading`, `mac-place-quick`, `mac-place-stale`, `mac-place-offline`, `mac-place-outOfCoverage`, `screens/conditions-*`, `screens/place-page` | Reads the forecast, factors, sun and moon positions and the hourly table. Chooses a day |
| Sheets: New Trip, Change Dates, Edit Place | `IterScreens/Library/Sheets.swift:23,128,202` | `mac/mac-sheet-new-trip`, `screens/sheet-new-trip-template`, `sheet-change-dates-warning`, `sheet-place-editor-own-spot` | Names and dates a trip. Edits a place |
| Recovery notice; store-failure window | `Mac/Sources/Shell/RecoveryNoticeView.swift`, `App/StoreFailureView.swift` | `mac/mac-recovery-notice`, `mac-store-failure` | Reads where the backup is |
| Import confirmation, notices, Reset All Data alert, file importer and exporter | `MainWindow.swift:114-140` | — | Imports and exports `.iter` files |
| Settings: General, Search, Sources & Credits, Keys, Updates | `Mac/Sources/Settings/*`, `Updates/UpdatesSettingsPane.swift` | `mac/mac-settings-general`, `mac-settings-search`, `mac-settings-sources`, `mac-settings-keys`, `mac-settings-updates` | Map style, Show Daylight, ordering, learn from the library, source toggles, credits, update channel |
| Update window | `Mac/Sources/Updates/UpdateWindowView.swift` | Only pre-rebuild: `Design/snapshots/update-*.png` | Installs an update |
| Menus: File, Edit, View (Trip Builder, Map Style), Go (Find ⌘1, Trips ⌘2, Saved ⌘3), Conditions (Refresh ⌘R), Trip (Change Dates, Export, Send to iPhone), Debug | `Mac/Sources/Shell/ShellCommands.swift`, `Debug/DebugCommands.swift` | — (menus do not render) | Keyboard-first use. The menu named "Go" is navigation, not the Go stage |

### iPhone

| Surface | Source | Snapshots | What the user does |
|---|---|---|---|
| Shell: full-screen map plus one always-on system sheet (peek, half, full) with the tab bar inside it: Find, Trips, Saved, Go | `iOS/Sources/Shell/PhoneShell.swift`, `IOSShell.swift` | `ios/shell-phone-find`, `shell-phone-trips`, `shell-phone-saved`, `shell-phone-go`, `ios/sim/phone-find-peek.png`, `phone-find-half.png`, `phone-find-full.png` | Drags the sheet. Switches tabs |
| Find tab: idle with Today, Tomorrow and Near You quick choices; searching; results; lookup; Add target | `iOS/Sources/Screens/FindTab.swift`, `IterScreens/Phone/PhoneFind.swift`, `IterScreens/Find/*` | `ios/screens/find-idle-half`, `find-searching-full`, `find-results-half`, `find-results-full`, `find-add-target-full`, `ios/sim/p11-find-quick-choices.png`, `p11-find-results.png`, `p11-find-today-over.png`, `p11-find-daylight-*` | Searches (`.searchable`). Picks a quick choice. Picks a result |
| Place card pushed in the sheet; place page at full height | `iOS/Sources/Screens/PhoneScreens.swift`, `IterScreens/Conditions/PlacePageScreen.swift` | `ios/screens/find-place-card-full`, `place-page-full`, `ios/sim/p11-place-tiles.png`, `p7-place-full.png` | As on the Mac |
| Trips tab: list, folder, trip builder pushed with the Start Trip bar; the map shows the route | `iOS/Sources/Screens/TripsTab.swift`, `IterScreens/Phone/PhoneTripsList.swift`, `PhoneTripSections.swift`, `PhoneScreens.swift:76` | `ios/screens/all-trips-half`, `all-trips-full`, `trip-folder-half`, `map-trips-overview`, `ios/sim/p7-trips-half.png`, `p7-trip-builder-half.png`, `p7-trip-builder-full.png`, `p11-trip-builder-sample.png` | Plans. Edit mode reorders. Start Trip arms Go |
| Saved tab | `iOS/Sources/Screens/SavedTab.swift`, `IterScreens/Phone/PhoneSavedList.swift` | `ios/screens/saved-places-full`, `saved-folder-half`, `ios/sim/p7-saved-half.png` | Browses and files places. Adds one to a trip |
| Go tab: start (trips, from a stop, empty); running (hero card, conditions, schedule, alerts, freshness, undo banner, permission rows); finished; End Trip dialog | `iOS/Sources/Go/GoTab.swift`, `GoController.swift`, `IterScreens/Go/*` | `go/go-screen-*-full-ios`, `go-screen-*-half-ios`, `go-section-*-ios`, `go-screen-start-*`, `go-screen-finished-view-ios`, `ios/sim/p11-go-peek-light.png`, `p11-go-half-*`, `p11-go-full-*` | Navigate (hands off to Apple Maps), Leave Now, I'm Here, Skip, Done Here, End |
| Settings sheet: root, Search, Sources & Credits, Keys, Debug | `iOS/Sources/Settings/IOSSettingsScreen.swift` | `ios/settings/settings-root`, `settings-search`, `settings-sources`, `ios/sim/p7-settings.png`, `p7-settings-sources.png` | As on the Mac |
| First-run guide | `iOS/Sources/Shell/FirstRunGuide.swift` | `ios/sim/p11-first-run.png` | Reads three pages once |
| Sheets: New Trip, Change Dates, Place editor; recovery notice; store failure | `iOS/Sources/Shell/IOSRoot.swift:61-80`, `IOSStoreFailureView.swift` | `ios/screens/sheet-new-trip`, `sheet-change-dates`, `sheet-place-editor` | |
| Sharing: open `.iter`, import dialog, share trip or library | `iOS/Sources/Sharing/SharingCenter.swift` | — | AirDrop and Files |
| Live Activity (Lock Screen), Dynamic Island (compact, minimal, expanded), "Next Stop" Home and Lock Screen widget | `Widgets/Sources/Extension/*`, `Views/*` | `go/go-activity-*-ios`, `go/go-widgets-*-ios` | Glances while driving |

### iPad

| Surface | Source | Snapshots | What the user does |
|---|---|---|---|
| Split view: sidebar with Find, Trips, Saved Places, Go, Settings | `iOS/Sources/Shell/PadShell.swift` | `ios/shell-pad`, `ios/sim/p7-ipad-trips.png` | Navigates |
| Find: map with floating card, search in the navigation bar | `iOS/Sources/Screens/PadDetail.swift:33-43` | `ios/screens/pad-find-results`, `ios/sim/p7-ipad-find.png`, `p7-ipad-find-daylight.png` | As on the Mac |
| Trip: route map plus inspector builder plus Start Trip bar | `PadDetail.swift:46-76` | `ios/screens/pad-trip-inspector`, `ios/sim/p7-ipad-trip.png` | |
| All Trips, Saved Places, place page, Go detail, Settings in the detail | `PadDetail.swift`, `PadShell.swift:13-19` | `ios/screens/pad-all-trips`, `pad-saved-places` | |
| Compact width (Slide Over, narrow Split View) | Falls back to `PhoneShell` | — | |

---

## 4. The map today

| Topic | What exists | File and line |
|---|---|---|
| Framework | **SwiftUI `Map` only.** There is no `MKMapView`; the one `NSViewRepresentable` is the glass view. Five maps: Find `IterScreens/Find/FindMapView.swift:85`; Trip `IterScreens/Build/TripRouteMap.swift:52` (Mac, iPad and the iPhone Trips tab); Saved Places `IterScreens/Library/SavedPlaces.swift:194` (also `Phone/PhoneSavedList.swift:217`); Go `IterScreens/Go/GoMapLayer.swift:57`; a static satellite thumbnail in the place card `IterScreens/Find/FindImagery.swift:46` (`interactionModes: []`) | as listed |
| Annotations | All are SwiftUI `Annotation` with custom solid views:<br>- Find pins (score chip) `FindMapView.swift:208,217`, view `FindPins.swift:9`<br>- Find clusters `FindMapView.swift:94`, view `FindPins.swift:89`<br>- Trip numbered plates and start house `TripRouteMap.swift:61-72` (`WaypointPlate` at `:114`)<br>- Saved pins `SavedPlaces.swift:197`<br>- Go plates, cluster badges and user dot `GoMapLayer.swift:61,72`<br>- One `Marker` in the thumbnail `FindImagery.swift:48`<br>`UserAnnotation()` appears in 4 maps | as listed |
| Overlays | Area outline: `MapPolygon` `FindMapView.swift:89`. Night side (Show Daylight): `DaylightTerminator`, a `MapPolygon` plus `MapPolyline` (`IterScreens/Maps/DaylightLayer.swift:56-67`). Trip legs: `MapPolyline`, dashed when estimated, thinned paths (`TripRouteMap.swift:55-59`). Go route `GoMapLayer.swift:68`. **No tile overlays.** The Go `overlays` builder is empty, waiting for cloud imagery (`GoMapLayer.swift:93`). The ROADMAP notes SwiftUI `Map` has no tile-overlay content | |
| Selection | Find: `Map(selection:)` with string tags; a tap on a cluster zooms to its members (`FindMapView.swift:164-176`). Saved: `$selected` (`SavedPlaces.swift:194`). Trip: `onTapGesture` on a plate selects the stop (`TripRouteMap.swift:70`). Go: none. **No `mapFeatureSelection`**, so Apple's own POIs and labels cannot be selected | |
| Camera | Find starts at `.userLocation(fallback: .automatic)` or `-IterMapCamera` (`FindMapView.swift:70`). It animates to a resolved search area (`:135-138`). It pans only when the selection is out of view and never zooms out (`:179-184`). It reports the viewport on `.onEnd` for clustering (`:111-116`), and width changes are debounced 150 ms (`:14-26,128-133`). Trip: fits once, refits while untouched, otherwise only pans; follows the selection only if it is off-centre (`TripRouteMap.swift:88-118`). Go: `GoMapCamera.frame` fits you, the next stop and today's stops (`GoMapCamera.swift:26`, `GoMapLayer.swift:118`); a hand move stops following; a recentre glass button (`GoMapLayer.swift:96`) | |
| Map styles | Preference `mapStyle`, default **"hybrid"** (`IterFeatures/App/Preferences.swift:55`). Options Hybrid, Standard, Satellite (`Settings/SettingsModel.swift:38`). Find uses `.realistic` elevation (`FindMapView.swift:50-56`). Trip and Saved use `BuildMapStyle` (`TripRouteMap.swift:8`). Go forces `.standard`, muted at night (`GoMapLayer.swift:82`). Changed only from View ▸ Map Style on the Mac (`Mac/Sources/Shell/ShellCommands.swift:83-89`) or Settings (`Mac/Sources/Settings/SettingsView.swift:28`, `iOS/Sources/Settings/IOSSettingsScreen.swift:35`). **There is no switcher on the map** | |
| Map controls | Find: `MapScaleView` (`FindMapView.swift:105`); `MapUserLocationButton`, `MapCompass`, and `MapZoomStepper` on the Mac, inside `MapControlStack` with Add Spot (`:233-249`; component `IterUI/Controls/MapControlStack.swift`). **Trip map and Saved map: no controls at all**, and the trip map leaves out pitch (`TripRouteMap.swift:52`). Go: recentre only | |
| Look Around | Availability is checked per selected place (`IterFeatures/Find/FindModel+Selection.swift:146`, `IterSourcesLive/Apple/MapKitLookAround.swift:35`). `LookAroundPreview` is in the Find place card only (`FindImagery.swift:20-31`). It falls back to satellite. Not on Saved, Trip or Go | |
| Search and completion | Mac: sidebar search field. iPhone: `.searchable` (`iOS/Sources/Screens/FindTab.swift:27`). iPad: `PadDetail.swift:40`. As-you-type "suggestions" are a **local classification** of the text into lookup, Ask Iter or feature-in-area (`FindModel.swift:136-140`). Lookup is `MKLocalSearch` (`IterSourcesLive/Apple/MapKitPlaceSearch.swift:40`) plus saved places. POIs come from `MKLocalPointsOfInterestRequest` (`MapKitPOIGazetteer.swift:45`); geocoding from `MKGeocodingRequest` (`MapKitGeocoder.swift:52`). **No `MKLocalSearchCompleter`**: no live completion and no recent searches | |
| Directions and drive times | `MapKitDirections.swift:57-74`: `calculate()` for routes, `calculateETA()` for Go, with `departureDate` set. Find: up to 10 rows, 2 at a time. Build: legs cached and packed (`<tripID>.legs`). Go: ETA refresh at most one in flight. Navigate hands off to Apple Maps (`IterGo/Handoff/NavigationHandoff.swift:28`). No route alternatives and no step list in the app | |
| How many annotations it has been tried with | Find caps results at **40** (`Preferences.swift:52`). The largest map test asserts **6** pins (`Packages/Iter/Tests/IterFeaturesTests/Find/FindModelResultsTests.swift:180`). The clusterer test uses **2** items (`Tests/IterScreensTests/Find/FindLogicTests.swift:167`). The sample trip has 9 stops. The 31-pin Explore timings in `docs/PERFORMANCE.md` are the **old app**. Nothing has been tried above 40 | |
| Clustering | A fixed Web Mercator grid of 48 pt cells. **Off below 0.1° of longitude span**, and adjacent cells never merge (`IterFeatures/Find/FindSupport.swift:54-105`). Own spots never cluster. Go groups pins with `GoMapPins.groups` | |

---

## 5. Design system as built

**Tokens.**
- `Design/tokens.json` is the source of truth, generated into `IterUI/Tokens/TokenValues.swift` by `scripts/tokens.sh`.
- Token counts by group: colour (accent 7, light ramp 10, map 5, background 5, sky 4, text 4, status 3, cloud 3, route 2 and others), space 8, grid 6, radius 4, size 17, stroke 11, layout 14, chart 6, event (the score chip's metrics) 26, type 19.

**Palette.** It is called "First Light": espresso ink, cream paper, one coral accent. The Light Index ramp runs from white to deep orange. Warning is violet and danger is raspberry, each always with an icon (`Design/TOKENS.md`). The renders show the cream paper as opaque cards over the map (img: `ios/sim/p11-find-results.png`, `mac/mac-trip-light.png`).

**Type.** There are five levels (`Design/HIERARCHY.md`).
- Place and trip names use New York (serif); the Go hero's "Leave by 15:29" is also serif (img: `ios/sim/p11-go-half-light.png`). Everything else is SF.
- **57 `.font(.system(size:))` call sites use fixed sizes that do not scale with Dynamic Type.** Examples: the trip plates at `TripRouteMap.swift:62,124` and the score chip's own `IterFont.eventScore(size:)` (`IterUI/Tokens/IterFont.swift:24-36`).

**Icons.** SF Symbols only: 286 `systemImage:` or `Image(systemName:)` call sites, no custom symbol set.

**Motion.**
- 22 `withAnimation`, `.animation` or `.transition` call sites. Four views read Reduce Motion.
- None of these are used: `symbolEffect`, `contentTransition`, `matchedGeometryEffect`, navigation zoom transitions, `sensoryFeedback`, `glassEffectID` or `glassEffectTransition`.

**Glass and material call sites** (code):

| API | Count | Where, and the pattern |
|---|---:|---|
| `.glassEffect(` | 6 | - Search field capsule, interactive (`IterUI/Sidebar/SidebarSearchField.swift:64`)<br>- Map control capsule, interactive (`IterUI/Controls/MapControlStack.swift:47`)<br>- 32 pt corner circle, interactive (`IterUI/Controls/GlassCircleButtonStyle.swift:23`)<br>- Add Spot and Adjust Location mode banner capsule (`FindMapView.swift:301`)<br>- iPhone undo capsule (`IterScreens/Phone/PhoneUndo.swift:83`)<br>- iOS and iPad Find card background (`FindCardLayout.swift:61`) |
| `GlassEffectContainer` | 10 | Around each of the above, plus the builder header buttons (`BuilderHeader.swift:18`, `IterUI/TripBuilder/TripHeaderCard.swift:82`), the Find card corner buttons (`FindResultsCard.swift:29`, `FindPlaceCard.swift:136`), Search Here (`FindProgressViews.swift:171`) and the Go hero actions (`GoHeroCard.swift:221`) |
| `.buttonStyle(.glass)` | 3 | Search Here (`FindProgressViews.swift:173`), Go recentre (`GoMapLayer.swift:105`), Go secondary actions (`GoHeroCard.swift:259`) |
| `.buttonStyle(.glassProminent)` | 3 | Go hero primary (`GoHeroCard.swift:259`), Go flow (`GoFlow.swift:208`), iPhone Start Trip bar (`iOS/Sources/Screens/PhoneScreens.swift:76`) |
| `NSGlassEffectView` | 1 | The Mac Find card's background, set through KVC to the **private `_variant` 17** (sidebar glass) (`FindCardLayout.swift:66-79`) |
| Materials (`.regularMaterial`, `.thinMaterial`, `.bar` and so on) | **0** | — |
| System glass by component | — | The iPhone system sheet (`PhoneShell.swift:15-23`), the `.inspector` (`DetailView.swift:52`, `PadDetail.swift:55`), toolbars, the sidebar `List`, `TabView`, `.searchable` |
| `ConcentricRectangle` | **0** | — |
| `isOnGlass` environment | set on the Mac card, the phone sheet and the iPad (false) | `IterUI/Controls/GlassFill.swift` |

**Where the code departs from `Design/GLASS-RULES.md`:**
1. **Private SPI for glass.** The Mac card's "sidebar variant" is set by KVC on `_variant` (`FindCardLayout.swift:67-75`). The rule allows "`NSGlassEffectView` in its sidebar variant", but that variant is not public. A future macOS can change it without warning; the code then falls back to default glass with no error.
2. **No `ConcentricRectangle` anywhere.** The rules say panels, imagery and prominent buttons use it. The code uses a fixed `RoundedRectangle(cornerRadius: 27.5)` (`FindCardLayout.swift:19`, `IterUI/Tokens/GlassGeometry.swift:6`) and `IterRadius` tokens.
3. **36 pt glass circles** in the Trip Builder header (`BuilderHeader.swift:32`) against the rule's 32 pt.
4. **Glass in the content layer.** The Go hero card is a solid content card, yet its Navigate and Leave Now buttons are `.glassProminent` and `.glass` inside it (`GoHeroCard.swift:221-259`; img: `ios/sim/p11-go-half-light.png`). The rules keep glass to the navigation and controls layer.
5. **The rules conflict with each other on iOS touch targets.** 32 pt corner buttons, versus "44 pt minimum touch target on iOS". The 32 pt circles ship on iPhone (`FindResultsCard.swift:31`, `FindPlaceCard.swift:149`).
6. **"Controls over photos use clear glass with the 35 % dim."** No `.clear` glass exists. No control sits on a photo today, so the rule is unused rather than broken.
7. **Accent tint.** There are 18 `.tint(` call sites; 14 set the accent. Several are on secondary controls: `PlaceActionStyle.swift:25` (the rule allows this one), `GoPermissionRow.swift:27`, `GoUndoBanner.swift:28`, `AllTrips.swift:195,318`, `PhoneSavedList.swift:92` and `PhoneTripsList.swift:159`. Check each against "accent only on the one main action".
8. **iOS Find card glass is not in a `GlassEffectContainer`** (`FindCardLayout.swift:61`). It is a single element, so this is minor.
9. **The documents themselves are out of date.** `Design/COMPONENTS.md` and `Design/SCREENS.md` describe the old app. `docs/PERFORMANCE.md` describes the old app's `IterPerf` scripts and Explore screen; none of that instrumentation exists in the rebuild (`grep IterPerf` finds nothing). `TESTING.md` says maps are blank in Mac snapshots; they are not (section 7).

---

## 6. Baseline, measured now on this Mac

**Environment (run).**
- macOS 27.2.1 (build 26B131), arm64.
- **Two Xcodes are installed.** `xcode-select` points at **Xcode-beta 27.0 (27A5209h)**, Apple Swift 6.4, which is what a bare `swift` or `xcodebuild` uses. **Xcode 27.2 (27B52)** is at `/Applications/Xcode.app`, Apple Swift 6.4.2, with SDKs macOS 27.2, iOS 27.2 and iOS Simulator 27.2.
- Simulator runtimes: iOS 26.5, iOS 27.0 (never use it, TESTING-iOS) and iOS 27.2 (`com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4`). **The 27.2 runtime offers only the "iPhone Duo" device type.**
- Deployment targets: macOS 26.0 and iOS 26.0.

**1. Package tests.**

The first run used the default toolchain, Xcode-beta 27.0:
```
cd Packages/Iter && /usr/bin/time -p swift test
```
- 2,025 tests in 16 bundles. **15 bundles pass. IterUITests fails: "Test run with 119 tests in 24 suites failed after 121.082 seconds with 64 issues."**
- Per bundle: Store 202, Sources 66, SourcesLive 419, Sky 158, Screens 148 (289 s), Plan 129, Model 54, Go 232, GoActivity 17, Features 259, Discovery 108, Conditions 55, Astro 38, AI 20, Sync 1, UI 119.
- `real 527.25 user 504.45 sys 42.58` (includes an incremental build). Exit 1.

The second run used Xcode 27.2 with a clean scratch build:
```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --scratch-path $TMPDIR/…
```
- Identical result: IterUITests "failed after 142.278 seconds with 64 issues"; every other bundle passes (Screens 298.7 s).
- `real 818.54` (includes a clean build). Exit 1.

What fails: the 64 issues are every IterUITests component snapshot, light and dark, 32 names. They differ from their references by 1.4 % to 8.9 % of pixels, for example "go-leave-by-card-light differs from reference: 69628/936000 pixels differ (7.439%)" and "conditions-data-state-light … (8.722%)". The diff images show only glyph outlines and card edges, not layout. So this is text and edge rasterisation on macOS 27.2.1, with the same result on both toolchains. The references were recorded on 23 Nov.

**Side effect, now reverted.** `swift test` rewrote 90 tracked PNGs (`Design/snapshots/rebuild/screens/*` and `harness-selftest-*`), because IterScreensTests always records (section 7). They were restored with `git checkout -- Design/snapshots`; the worktree is clean apart from `docs/redesign/`.

**2. Mac render copy** (`scripts/render.sh` does not set `DEVELOPER_DIR`; I exported Xcode 27.2):
```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer scripts/render.sh
→ Built …/build/render/Iter.app (Debug, com.dwjames.iter.render)   real 37.07  user 163.93
DEVELOPER_DIR=… ITER_DD=build/DD-render-release scripts/render.sh --release
→ Built …/build/render/Iter.app (Release, com.dwjames.iter.render)  real 107.82 user 496.08 (fresh derived data)
```

**3. Hidden smoke launch** (Debug copy, `open -g -j -n`, never fronted):
```
scripts/smoke-mac.sh --no-build
→ Status: quit by itself after 10s / Ready line: smoke: ready trips=0 stops=0 route=find / SMOKE PASS   (real 10.63)
scripts/smoke-mac.sh --no-build -- -IterSeedTrip YES -IterSection trip -IterSmokeQuitAfter 8
→ Status: quit by itself after 10s / Ready line: smoke: ready trips=3 stops=9 route=trip / SMOKE PASS  (real 10.39)
```

**4. iOS simulator build**, per TESTING-iOS §4. The build only; the destination is the existing "Iter Rebuild" 27.2 device, which was not booted:
```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodegen generate --quiet
xcodebuild -project Iter.xcodeproj -scheme "Iter iOS" -destination "platform=iOS Simulator,id=567445B6-…" \
  -derivedDataPath build/DerivedData-iOS build
→ ** BUILD SUCCEEDED **   real 32.68
```
Two warnings: `'+' was deprecated in iOS 26.0` at `Widgets/Sources/Views/GoWidgetViews.swift:252,253`.

**5. Benchmark named in docs/PERFORMANCE.md** (default toolchain):
```
ITER_BENCH=1 swift test --filter EngineBenchmark            (real 53.74)
ITER_BENCH=1 swift test -c release --filter EngineBenchmark (real 118.59)
```

| Call (µs per call) | Debug today | Release today | PERFORMANCE.md "after", Debug / Release |
|---|---:|---:|---|
| `nextEvent`, no forecast | 459.9 | 154.7 | 456 / 143 |
| `nextEvent`, 8-day forecast | 554.4 | 159.0 | 495 / 145 |
| `dayLight`, 8-day forecast | 1933.4 | 333.4 | 1927 / 303 |
| outlook, 8 days (per day) | 1843.4 | 288.6 | 1743 / 257 |
| `LocalDay` + `adding(days:)` | 1.3 | 1.0 | — |

Release is 8 % to 12 % slower than the old figures, which were measured on another tree and toolchain.

**6. Launch to ready** (the closest the repo has to first frame).

The `-IterSmokeQuitAfter` "smoke: ready" line fires once the window content has appeared, and for a seeded trip once the Build rows have loaded. It polls every 100 ms (`Mac/Sources/Shell/SmokeRun.swift:30-37`). I timed `open` to that line with a small script in `$TMPDIR` (same safe launch as `smoke-mac.sh`, render id checked, stops only its own process):

| Build | Find (`route=find`) | Seeded trip (`route=trip`, rows loaded) |
|---|---|---|
| Debug | 477, 445, 438 ms | 1108, 1083, 1095 ms |
| Release | 1008 (first launch after signing), 429, **48,333**, then 426, 429, 434, 411, 425, 410 ms | 1004, 977, 1010 ms |

There is no first-frame or camera-settle instrumentation in the rebuild (`IterPerf` and `-IterPerfScript` are gone). One Release launch took 48 s to reach ready and did not reproduce in 6 more runs.

**What behaves or renders differently on 27 from what the docs say (they were written for 26):**
- **Component snapshots fail on macOS 27.2.1** with both toolchains (above). Text rasterisation differs, so the 23 Nov references no longer match.
- **The default toolchain is a beta.** `scripts/render.sh`, `scripts/test.sh` and `test-mac.sh` call bare `xcodebuild` or `swift`, so on this Mac they build with Xcode-beta 27.0 unless `DEVELOPER_DIR` is exported. Only `test-ios.sh` sets it.
- **iOS 27.2 simulator.** The runtime offers only "iPhone Duo", a two-display device.
  - The tab bar draws as a vertical capsule on the trailing edge, and the status bar is also on the trailing edge.
  - **`xcrun simctl io <udid> screenshot file.png` fails as TESTING-iOS §4 writes it**: "Cannot choose between 2 displays. Specify one with --display: --display=3 LCD-1 (primary-1) 2007x2853 / --display=1 LCD (primary) 1398x2034". Use `--display=1`.
  - On my 27.2 screenshot of Find (sample data, Page AZ), the map's location-control capsule overlapped the status-bar capsule at top right.
  - For a real phone shape, the documented fallback is still an iPhone 17 Pro on iOS 26.5.
- **The Mac Find card's private glass variant** is commented "macOS 26 and 27" (`FindCardLayout.swift:69`). Whether it still draws as sidebar glass on 27.2 cannot be checked headlessly.
- **`FoundationModels` is weak-linked** because the 27 SDK's `@Generable` code refers to symbols iOS 26 lacks (TESTING-iOS known limit 3). The simulator reports "Basic search: AI not set up".

---

## 7. Rendering tools: how to get a PNG of any screen headlessly

### Mac

1. **Component and screen renders in the package (offscreen, no app).**
   - `cd Packages/Iter && swift test --filter IterScreensTests` (or `IterUITests`).
   - The harness is `Tests/IterScreensTests/Support/Snapshot.swift:67` (`Snapshot.record`). It renders a SwiftUI view in an offscreen `NSWindow` and writes `Design/snapshots/rebuild/screens/<name>-light|dark.png`.
   - **IterScreensTests always writes and never compares**, so it dirties the tree on every run.
   - IterUITests compares against `Design/snapshots/rebuild/*.png` with a tolerance and writes `actual`, `reference` and `diff` images to `$TMPDIR/IterSnapshotFailures/<name>-*/`. `ITER_SNAPSHOT_RECORD=1` re-records.
   - Go screens and sections render through `GoSnapshotHarness` and are written only with `ITER_SNAPSHOT_RECORD=1`, to `Design/snapshots/rebuild/go/`.
   - Sample data comes from `FindPreviewData`, `ConditionsPreviewData` and similar types in `IterFeatures`, at a fixed date.
2. **Whole windows of the real Mac shell.**
   - `scripts/test-mac.sh [--only ShellTests]` builds the render copy and runs the hosted tests. It writes `Design/snapshots/rebuild/mac/<name>-light|dark.png`.
   - Not run in this audit: it also rewrites tracked PNGs.
3. **A live hidden launch.**
   - `scripts/render.sh --run --wait N -- <switches>` or `scripts/smoke-mac.sh -- <switches>`. It always uses `com.dwjames.iter.render`, `-IterInMemoryStore YES -IterSampleDataEnabled YES` and a fixed `-IterLocation`.
   - **It produces no PNG.** There is no self-capture switch, and capturing the screen is off-limits. Use route 2 for window images.
4. **Switches.**
   - `-IterSection find|trips|places|trip`, `-IterSeedTrip YES`, `-IterMapCamera lat,lon,span`, `-IterMapTime <ISO>`, `-IterLocation lat,lon`, `-IterStorePath`, `-IterSmokeQuitAfter N`.
   - The Debug menu has Seed Sample Trip and Show Layout Grid.
   - Without `-IterSampleDataEnabled` the render copy uses the **live** network sources, still with an in-memory store and throwaway keys (`IterFeatures/App/AppContainer+Live.swift:58-84`). That is how to render real data.

**What the Mac route cannot show.**
- **Liquid Glass** draws as a faint flat fill; the sidebar has no material, so its text sits straight on the map (img: `mac/mac-find-results-light.png`).
- **`Annotation` views do not draw** in hosted window snapshots: no score-chip pins and no numbered trip plates (img: `mac/mac-find-results-light.png`, `mac/mac-trip-light.png`).
- **Map tiles, `MapPolyline` and `MapPolygon` *do* draw** (the red area box and the route lines in the same images). This corrects TESTING.md's "maps are blank".
- Also not shown: menus, popovers in flight, hover, drag and drop, the window toolbar's glass, and the NSGlassEffectView variant.

### iOS and iPadOS

1. **Hosted iOS tests.**
   - `scripts/test-ios.sh` sets Xcode 27.2, picks the "Iter Rebuild" device on 27.2, boots it without Simulator.app, and runs `IterAppTests iOS` through `simctl spawn … xctest`.
   - `ITER_SNAPSHOT_RECORD=1` writes the Go, widget and Live Activity renders to `Design/snapshots/rebuild/go/` and the shell renders to `ios/`.
   - `ITER_IOS_FILTER=…` picks XCTest cases; `ITER_IOS_RUNTIME="iOS 26.5"` is the fallback.
2. **Package tests on a simulator.** `scripts/test-ios-package.sh IterScreensTests` (UIKit offscreen renders, for example `ios/screens/*`).
3. **Whole app, real rendering.**
   - Create your own device, boot it headless, install `build/DerivedData-iOS/…/Iter.app`, then run `xcrun simctl launch <udid> com.dwjames.iter.ios -IterInMemoryStore YES -IterSampleDataEnabled YES -IterSeedTrip YES -IterFirstRun NO -IterLocation lat,lon <switches>`, wait about 10 s, and run `xcrun simctl io <udid> screenshot --display=1 out.png`.
   - **On the 27.2 runtime `--display=1` is required.** I did exactly this today on a throwaway "Iter Audit 27.2" device, which I then deleted. It took four screens in about one minute.
   - Here **Liquid Glass, MapKit tiles and annotations all draw** (img: `ios/sim/p11-find-results.png`).
   - Switches: `-IterTab find|trips|saved|go`, `-IterSheetDetent peek|half|full`, `-IterOpenPlace first`, `-IterFindQuery <text>`, `-IterFindSelect saved`, `-IterFindQuick today|tomorrow|nearyou`, `-IterSettings root|sources`, `-IterFirstRun YES|NO`, `-IterGoSampleRun YES`, `-IterSection trip`, `-IterMapCamera`, `-IterMapTime`.

**What the iOS route cannot show.**
- No tap, scroll or drag, so every state needs a switch. The sheet's in-between detents and drag physics cannot be shown.
- A Live Activity or Dynamic Island running on the system.
- Notifications and their actions.
- Background location and a real drive (`simctl location … start` exists but was not used).
- Apple Intelligence (the simulator says "Basic search: AI not set up").
- **Launching without `-IterLocation` and without sample data is the real wiring and shows the system location alert.** I triggered it once with a bare launch, and it survived relaunches until the device was erased. Always pass `-IterLocation`.

---

## 8. Rough spots a user would hit today (ranked)

1. **Search is not Maps-grade.**
   - No live completion as you type, no recent searches, and Apple's own map POIs cannot be tapped.
   - Suggestions are a local text classification (`IterFeatures/Find/FindModel.swift:136-140`). There is no `MKLocalSearchCompleter`, and no `mapFeatureSelection` in `FindMapView.swift:85`.
2. **Pins overlap and hide each other.**
   - Score-chip pins are wide, and clustering is a fixed grid that switches off below 0.1° of span and never merges neighbouring cells (`IterFeatures/Find/FindSupport.swift:59-105`).
   - Find: chips 69 and 70 overlap (img: `ios/sim/p11-find-results.png`).
   - Trip map plates 1/5 and 4/6/bed overlap, and the trip map has no grouping at all (img: `ios/sim/p11-trip-builder-sample.png`).
3. **The Go leave-by has no day.**
   - It reads "Leave by 15:29 / in 22 hr, 21 min" with "On time" (img: `ios/sim/p11-go-half-light.png`).
   - `GoText.leaveHeadline` formats the time only (`IterScreens/Go/Sections/GoText.swift:63-67`), although `dayWord` exists in the same file (`:432`).
4. **The Conditions page takes the map away.**
   - On the Mac, opening a saved place replaces the map with a scrolling page (`Mac/Sources/Shell/DetailView.swift:24-27`; img: `mac/mac-place-complete-light.png`). This breaks the map-first goal.
   - In that render the sidebar still shows All Trips highlighted.
5. **Score chips do not say which day or window, or how old the data is.**
   - The Find card puts a "17:09 · 41" chip beside "Sunrise at 07:25" and "Best: Mon, Oct 12 · Sunrise 83" (img: `mac/mac-find-place-card-light.png`).
   - The same place shows 41, 53 and 58 on three Mac screens (`mac-find-place-card`, `mac-place-complete`, `mac-trip`).
   - Find chips carry no age (`IterFeatures/Find/FindScores.swift:6-25`).
6. **The Apple Maps legal label is covered.** The sheet clips the Apple Maps logo and legal link at bottom left on iPhone (img: `ios/sim/p11-find-results.png` shows "Apple M…" cut off; `ios/sim/p11-go-half-light.png`).
7. **The trip and saved maps have no map controls.** No compass, zoom, user-location button or scale; pitch is disabled (`TripRouteMap.swift:52-79`, `SavedPlaces.swift:194-211`).
8. **No map style switcher on the map.**
   - Hybrid is forced as the default everywhere (`Preferences.swift:55`); it changes only via View ▸ Map Style or Settings.
   - Go silently uses Standard (`GoMapLayer.swift:82`).
9. **No weather on the map.** The cloud, radar and smoke imagery adapters exist but nothing draws them (`GoMapLayer.swift:93`, an empty overlays builder). SwiftUI `Map` has no tile overlays (ROADMAP).
10. **iPhone trip builder layering.** The Start Trip bar sits over the day selector cards, and day content draws below the tab bar (img: `ios/sim/p11-trip-builder-sample.png`).
11. **Go map framing at the start of a run.**
    - The map shows the whole multi-day trip, and stop 1 is under the sheet's edge (img: `ios/sim/p11-go-half-light.png`; same on my 27.2 run).
    - The docs promise "frames you, the next stop and today's stops".
12. **A Trip Builder transfer row looks wrong and reads badly.**
    - It says "16:25 Leave by · Drive to the next area the [Morning] before the shoot" (img: `mac/mac-trip-light.png`, the Day 3 to Day 4 row).
    - The leave time does not match a morning transfer, and the sentence is garbled. Needs a check in `IterUI/TripBuilder/DriveSegmentRow.swift` and the scheduler.
13. **Night scores leave out light pollution and seeing.** Both are stubs that always answer "no source" (DATA-PROVIDERS), so a Milky Way score ignores the Bortle class.
14. **Score factors are uncalibrated.** Every factor added in the rebuild is a first guess (ROADMAP "The sky index"). This is an accuracy risk on every number.
15. **Reddit and Google never contribute**, though the owner asked for them (`IterDiscovery/SourceStatus.swift:73-85`).
16. **Dynamic Type.** 57 fixed-size `.font(.system(size:))` call sites, including map plates and score chips.
17. **The Mac card glass relies on private SPI** (`FindCardLayout.swift:67-75`). It can degrade silently on a macOS update.
18. **There is no visual regression gate.**
    - IterUITests fails on this OS (64 issues), so it cannot gate anything today.
    - IterScreensTests always rewrites 90 tracked PNGs without comparing (`Tests/IterScreensTests/Support/Snapshot.swift:67`).
19. **There is no performance instrumentation in the rebuild.**
    - `docs/PERFORMANCE.md`'s `-IterPerfScript`, `IterPerf` and resize scripts belong to the old app and are absent.
    - Camera settle, selection and pan cost are unmeasured on today's maps, and nothing has been tried above 40 pins.
    - One Release launch took 48 s to reach ready (did not reproduce).
20. **Go's hero buttons crowd at half height.** "Leave Now" wraps to two lines on the 27.2 simulator, and these glass buttons sit inside a content card (`GoHeroCard.swift:85,221-259`).
21. **Duplicated headers in the iPhone Find sheet.** "Find" title, "2 Places", the area, "Basic search: AI not set up" and "3 sources searched · 2 s" leave about one and a half results visible at half height (img: `ios/sim/p11-find-results.png`).
22. **Unused components drift.** `IterUI` `SourceLine`, `LeaveByCard`, `LiveSkyCard` and `NextStopCard` are snapshotted but no screen uses them; Go and Conditions draw their own versions.
23. **No offline base map** (a MapKit limit, ROADMAP). Pinned trips keep their conditions and legs, but the map is blank without a signal.

---

## 9. Open items

**Owner decisions still open** (BLUEPRINT §15 and ROADMAP):
- **D1: is the developer team paid?** Every profile shows a 365-day life. If it is paid, WeatherKit, Live Activity push, time-sensitive notifications and CloudKit sync become possible. The build is designed for a free team until the owner checks developer.apple.com ▸ Membership.
- **D2: Reddit.** Off. It needs the owner to apply for free OAuth credentials and decide where the key lives.
- **D3: Google.** Optional user key, off. Today it shows as unavailable.
- **D5: attribution placement.** The default (a quiet source line with the data plus full credits in Settings) is in place. It still has to be re-checked against each licence. The Apple Maps legal label being covered (rough spot 6) belongs here.
- **D6: iPhone sheet with the tabs inside.** Decided on a simulator, then on an iPhone 17 Pro on iOS 26.5. Not checked on a real phone.
- **D7 and 10b: Bonjour peer sync.** Not built; `IterSync` is a placeholder. Owner to say whether to build it or delete the target.
- **Data asks that need the owner:**
  - a NASA Earthdata login (light-pollution grid)
  - reading or approving the EUMETSAT and IEM licences (imagery is off by default)
  - deleting or keeping the old OpenWeather, Windy and Google keys
- **An iPhone backup** (Download Container), for a dry run of the iPhone store migration.
- **The first-look checklist** (TESTING.md and TESTING-iOS.md) has not been done on real devices. Nothing about glass, map pins, drag, menus, the Live Activity, background location, real feeds, Apple Intelligence or the first real-store launch has been seen by a person.
- **No version has been cut or released** (ROADMAP Housekeeping).

**Blocked:**
- **Drawing cloud and radar imagery** needs `MKMapView` (tile overlays) or a future SwiftUI `Map` API. That map-framework choice belongs to the redesign leads.
- **Live Activity updates while Iter is suspended** need push, so they wait on D1.
- **Figma.** Node ids were last checked on 22 Nov; four components are not drawn in Figma (`Design/FIGMA-MAP.md`).
- **The component snapshot gate** is blocked until the references are re-recorded on macOS 27.2.1. That writes tracked files, so it is a lead's call.

---

## 10. Twelve images that show the app as it is

All paths are under `Design/snapshots/rebuild/`. The Mac images show maps without glass or pins (section 7). The `ios/sim/` images are real simulator screenshots with glass and maps.

1. `mac/mac-find-results-light.png`: Mac Find, results card over the satellite map with the area outline
2. `mac/mac-find-place-card-light.png`: Mac Find, place card (actions, satellite imagery, sources)
3. `mac/mac-trip-light.png`: Mac trip, route map plus the Trip Builder inspector
4. `mac/mac-allTrips-populated-light.png`: Mac All Trips
5. `mac/mac-savedPlaces-light.png`: Mac Saved Places
6. `mac/mac-place-complete-light.png`: Mac place page (Conditions)
7. `ios/sim/p11-find-results.png`: iPhone Find, half sheet with pins
8. `ios/sim/p11-place-tiles.png`: iPhone place card
9. `ios/sim/p11-trip-builder-sample.png`: iPhone trip builder with the route map
10. `ios/sim/p11-go-half-light.png`: iPhone Go, running
11. `go/go-activity-drivingOnTime-ios-light.png`: Live Activity and Dynamic Island render
12. `ios/sim/p7-ipad-trip.png`: iPad trip with the inspector
