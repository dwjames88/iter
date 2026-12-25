# Iter redesign: design spec

Written 6 December 2026 on branch `rebuild`. No source file was changed. This is the spec the builders follow. It rests on three documents in this folder, which are its ground truth:

- [AUDIT.md](AUDIT.md): what exists, what to keep, what the app measures today.
- [MAPS-PARITY.md](MAPS-PARITY.md): what Maps does and what the public APIs allow.
- [DESIGN-STANDARDS.md](DESIGN-STANDARDS.md): the Liquid Glass and HIG rules (G1 to G38, T1 to T6, C1 to C4, A1 to A4), the Flighty teardown and the review checklist.

Wireframes are in [wireframes/](wireframes/) as SVG at exact point sizes with a PNG beside each. They show structure and density in greyscale. They do not draw glass. Where a wireframe and this text disagree, this text wins.

**Wireframes.**

| File | Shows |
|---|---|
| `01-iphone-home-small`, `02-…-medium`, `03-…-large` | The iPhone sheet at each detent on Home |
| `04-iphone-search-completions` | Suggestions while typing "mesa" |
| `05-iphone-place-card` | The place card at the large detent |
| `06-iphone-trip-day-timeline` | A trip day as a timeline |
| `07-iphone-go-tray`, `08-iphone-go-medium` | Go: the tray, and the medium detent |
| `09-mac-main-place-card` | Mac: results in the sidebar, the place card over the map, light direction |
| `10-mac-trip-inspector` | Mac: Library in the sidebar, the trip in the inspector |
| `11-ipad-trip` | iPad Pro 13-inch, portrait (1032 × 1376, the device the rig renders): sidebar hidden, the trip in the inspector |
| `12-go-live-activity` | Lock Screen, Dynamic Island and widgets |
| `13-components` | Score chip sizes and states, map pins, statuses, source lines, the light bar |
| `14-mac-minimum-window-docked-card` | Mac at 761 × 600: the place card docked in the sidebar, narrow layout |
| `15-iphone-trip-road-day` | A road day with its costs (the Montana sample, Sun Jun 13), on two screens: the top of the trip, and scrolled to the timeline |
| `16-iphone-trip-summary` | Summary on iPhone |
| `17-mac-summary-inspector` | Mac: Summary in the trip's inspector |
| `18-iphone-garage-vehicle` | The Garage, and the vehicle sheet's form |
| `19-iphone-trip-settings` | Trip Settings |
| `21-iphone-vehicle-chooser` | The trip's vehicle chooser, pushed from Summary's Vehicle row (the Montana sample: one vehicle, chosen; its own Edit; Add Vehicle) |
| `20-iphone-trip-mixed-prices` | The trip in the mixed-price state, drawn for the builder (Montana, Sun Jun 13: Libby priced at $3.199, the rest on the EIA week; not the default sample state) |

`wireframes/generate.py` redraws them all (`python3 docs/redesign/wireframes/generate.py`).

**Words used here.**
- **Panel** means the one surface that holds search, Library, results and cards: the sheet on iPhone, the sidebar column on iPad and Mac.
- **MUST** and **SHOULD** mean what they mean in DESIGN-STANDARDS.
- **[26.0]** works at Iter's floor. **[27+]** needs `if #available(iOS 27, macOS 27, *)` and has a stated fallback.
- **EST** is my estimate of a system metric. The build measures it and the layout does not depend on the exact value.
- Sizes are points. "iOS" covers iPhone and iPad.

**Sample data used in every wireframe.** One sheet, [wireframes/SAMPLE-DATA.md](wireframes/SAMPLE-DATA.md), holds every number drawn, and every number in it came out of the repository's own sample data run through the real engine, with the engine changes this spec makes (E8, E21, E23) applied where the sheet says so. Planning frames: the app's sample mode with the clock fixed at Mon 7 Dec 2026, 6:20 PM in Moab; the trip "Canyon Country" runs Tue 8 to Fri 11 Dec. Go frames: `GoSample.leaveSoon` as corrected by E23, Sat 24 Oct 2026, 4:17 PM. Road frames (15 to 19): the trip-costs team's Montana sample, "Montana Loop", Sat 12 to Sun 13 Jun 2027, at Sat 12 Jun 2027, 7:30 AM MDT, with a seeded regional fuel average; its figures are that team's fixture, confirmed when its tests are green (SAMPLE-DATA section 6). Formats are US English (12-hour clock, miles, Fahrenheit), as the simulator shows by default.

---

## 0. Direction and principles

### 0.1 The design in one paragraph

Iter is a road-trip planner on one map. A trip is days; a day is drives, stops and a place to sleep, with times in each stop's own zone and distances, fuel and lodging costs that add up on screen. Photography is two capabilities inside it: saved places, and the light at any place, at any stop on its planned day, and where you stand. Iter opens on a map and never leaves it. One panel holds everything you type and everything you keep. Selecting a thing shows its card in that panel (or, on a wide Mac window, beside it) and the map re-frames around it. A trip day is a pane of its figures over a timeline: when to leave, how long and how far the drive is, what it costs, where you sleep, when the light is. Every time, figure and score is large, exact, in tabular digits, and says its day, its source and its age. On the road the panel becomes a tray with one countdown and one button, your next move beside the light where you are, and the Lock Screen carries the same line.

**Modes and capabilities.** Iter has two modes: **Plan** (a trip, its days and stops, Summary and Trip Settings) and **Go** (a trip under way, section 7). **Search** (2.2, 2.3) and **Light** (scores, windows and sky: 2.4 modules 3 to 8, and Light here in 2.1 and 7.1) are capabilities used inside both. These are the words the user reads and the words of these documents; the earlier stage names Find, Conditions and Build are not used. The code keeps its names: `FindModel`, `ConditionsModel` and `BuildModel`, and their folders `Find`, `Conditions` and `Build`, are not renamed.

### 0.2 Principles

1. **One map per window.** It is created once and lives until the window closes. Nothing replaces it. Everything else floats over it.
2. **One owner of camera and selection.** A single `MapSession` object per window holds what is selected, what is drawn and where the camera should go. Screens ask it; they never move a map themselves.
3. **System surfaces first.** Sheet, sidebar, inspector, toolbar, menus, popovers and alerts are the system's, unpainted. Custom glass is two clusters at most: the map controls, and one more (the Mac place card, or the iPhone Search Here button).
4. **The answer first, then the working.** Each card opens with one display number (a countdown or a score), then the facts behind it, then the sources.
5. **Time is the axis.** Lists of stops are timelines. Rows are departure-board lines: one subject, one time, one score, columns aligned.
6. **Never a number alone.** A score always travels with its window symbol, its time and its day word when the day is not today. Its source and age are on the card or one tap away.
7. **Status is said three ways.** A symbol, a word and a role colour. Never colour alone, never a ramp colour.
8. **Honest about gaps.** "No forecast", "Estimated", "Offline", "Stale, as of 6:29 AM" are states with their own design, not error pop-ups.
9. **Nothing moves the map but the user's intent.** The camera rules in section 3.6 are a closed list.
10. **Delete what is replaced.** Each build phase names the files it removes. No old path stays reachable.
11. **Parts add up.** Every total is the sum of the parts shown beside it, in the units shown: legs to a day, days to the trip, fuel and lodging to the total, each computed from the figures as displayed (6.1). A total over a part that is still loading is "–"; a total over an estimate says so ("drives estimated").
12. **Every control says what it does.** A control has a visible label, or is a standard symbol whose words are in its menu, its tooltip (`.help` on the Mac) and its VoiceOver label; symbol-only controls are the system's own (Back, Share, the Mac card's Close, the More circle beside the search field, the map controls). Nothing essential is reachable only through an unlabelled overflow: Trip Settings, the gas price, the vehicle, the day start, the booking, Add Stop and Find Stops Along the Way each have a labelled control on the trip or on the stop's card, and More repeats them and holds the rare actions (Duplicate, Move to Folder, Delete). An input sits beside what it changes: the price under the fuel cost, the vehicle at the top of Summary, the nights beside the stay's price.

### 0.3 Where this spec overrules the lead, and why

| # | Lead's direction | This spec | Why |
|---|---|---|---|
| 1 | The map layer was left open; MAPS-PARITY recommends staying on SwiftUI `Map` | **The map is `MKMapView`** in one representable per platform (`IterMapView`) | The 27.2 SwiftUI MapKit interface has no tile overlay at all (checked: no "tile" symbol), so weather imagery cannot be drawn there. `MKMapView` also brings view reuse with collision priorities (`displayPriority`, `collisionMode`; its clustering is not used, 3.3), `selectableMapFeatures` on iOS, and exact edge padding for framing. The cost is building the control stack ourselves, which section 3.5 specifies |
| 2 | Clustering "proven at 2,000" | **Iter's own clusterer in the map layer** (`PinClusterer`, 3.3), from the real picture sizes, not the old grid. `FindPinClusterer` is removed | The grid ignores real pin sizes, which is why chips overlap today. MapKit's own clustering was chosen first; in phase 1 it re-formed clusters while the map slid and held the main thread at 2,000 pins, so the named fallback, a clusterer that hands MapKit at most 250 finished annotations, became the design |
| 3 | Mac: "the place card as a card over the map" | Kept, with one rule added: when the free map would be under 620 pt wide, the card **docks into the sidebar** (same view, pushed over the list) | At 1280 pt with the inspector open, a 360 pt card leaves a 200 pt sliver of map. A sliver is worse than a docked card |
| 4 | iPad "follows the same structure" | On iPad the place card lives **in the sidebar column**, never as a floating card | At 26.0 there is no system floating panel on iPad, and DESIGN-STANDARDS 2.3 forbids a hand-built one. The iPadOS 26 sidebar already floats as glass over the map (img: `ios/sim/p7-ipad-trip.png`) |
| 5 | iPhone: "the search field at its top" | The field is a **hosted `UISearchBar`** (minimal style) at the top of the panel's root page, with the More button beside it, on the iPhone sheet and in the iPad sidebar. The system `.searchable` route is removed. The Mac sidebar uses the system `.searchable(placement: .sidebar)` on the root page of the sidebar's stack | **Decided by trying both in phase 1** (K1, K2), against four checks: the field shows at the small detent with no title row; it stays at the top of the sheet rather than moving to the bottom bar on iOS 26; focusing it lets Iter raise the detent and Cancel restores it; it is gone on a pushed card. The system route, `.searchable(placement: .toolbarPrincipal)`, failed: on iOS 26.5 the field landed in the bottom bar with an empty bar row above it, and offscreen its focus and text never reached the search binding. The hosted bar passes all four. On the Mac the system field works in the sidebar |
| 6 | "Weather imagery on the map if the audit's adapters can feed it" | Two layers only: **radar** (IEM NEXRAD, United States, off until the owner approves the licence) and **yesterday's cloud** (NASA MODIS true colour, labelled with its date). No geostationary cloud, no smoke polygons | Those two are the only adapters that serve Web Mercator `{z}/{x}/{y}` tiles an `MKTileOverlay` can draw. GIBS geostationary layers are EPSG:4326 WMTS and EUMETSAT is WMS; `SmokeAnalysis` keeps a polygon count but no geometry. Saying "live cloud" for a day-old image would break principle 8 |
| 7 | "Large tabular numerals" | The display size is the system `largeTitle` in bold, tabular (34 pt iPhone, 26 pt Mac). No fixed 56 pt numerals | T1: text scales with Dynamic Type. A bold `largeTitle` beside 15 pt secondary text carries the hierarchy |
| 8 | "Completions on screen within a tenth of a second of the keystroke settling" | Split into what Iter controls: local rows in the next frame; Apple's completions on screen within 100 ms **of the completer delivering them** | The completer waits and calls the network on its own schedule (MAPS-PARITY 4.6). A budget Iter cannot control is not a budget |
| 9 | Maps parity item 17 (route alternates, steps list) and 19 (avoid tolls) | **Not built** in this rebuild. Real route lines and per-leg time and distance are | Maps does this better after hand-off, each alternate costs directions quota, and the engine throws steps away today. Listed as owner decision O9 |
| 10 | "Tapping Apple's own points of interest where the platform allows" | iPhone and iPad: yes. **Mac: Control-click ▸ What's Here?** instead | macOS has no public API to select base-map features (MAPS-PARITY 4.2) |
| 11 | "Mac menus and shortcuts that agree with Maps" | ⌘1 to ⌘4 become map modes and ⌘R becomes Directions, as in Maps. Refresh Conditions moves to ⇧⌘R | Iter no longer has sections to switch between, so ⌘1 to ⌘3 are free. Owner decision O6 records the ⌘R change |
| 12 | G31 asks for the iPhone search field at the bottom of the screen | The field is at the top of the sheet | At the small detent the top of the sheet is the bottom of the screen, which is where Maps puts it. When the sheet is raised the field rises with it; a second field at the screen's bottom would be a duplicate |
| 13 | MAPS-PARITY 9 and 11: the place card replaces the list in place, and swiping the card down steps back | The card is **pushed** in the panel's navigation stack; dragging the sheet down only changes the detent | A push gives the system's back button, its edge swipe and its title handling for nothing. A drag that sometimes resizes and sometimes navigates is a custom gesture on a system sheet; Back steps exactly one level instead, and a card in a stack has no Close (R3 in "Changes after the shells were built") |

Everything else in the lead's direction stands.

### 0.4 The owner's goals and where each is met

| Goal (22 Nov, 6 Dec and 21 Dec 2026) | Where |
|---|---|
| **A road-trip planner through and through, with location saving for photographers** (21 Dec) | 0.1; 2.1 (the trip first); 2.4 (any stop's card, stop kinds, Stay); saved places (2.1, 2.4 module 2, 2.9) |
| **Plan my next move while checking on the light at the local spot** (21 Dec) | 7.1 (Light here, Tonight and Fuel under the tray; "If you stay for golden hour here"); 2.1 (the Next Trip card's three lines) |
| Mileage, time and duration; a pane with each day's figures | 2.5 (the header, the Day pane), 2.12 (Summary), 4.4 (the drive row's second line) |
| A car that pulls its mpg; the gas cost; the gas price easy to find and change; "gas station prices for gas stations along the way, not just a fixed number" | 2.14 (Garage), 2.5 (the Costs bar), 2.12, 2.4 (Price here), 4.6 (InlineValueField), 6.1, 6.6 (a price per leg, with its source) |
| Hotels attached to the trip | 2.4 (the Stay module); Find a Place to Stay (phase 3) |
| Trip settings with real choices | 2.13 (Trip Settings) |
| Siri: find stops along the way, a trip from a sentence, voice control | Phase 3 (BUILD-PLAN; the closing section, RP23 to RP25) |
| Everything free | No paid source or account (O15, O39) |
| Find places; use AI to search maps and other sources | 2.2 (Ask Iter row, completions), 2.3 (results with sources), 2.4 module 11 (why, citations) |
| Google, Reddit and other sources | Listed as "Not set up" until the owner supplies access (O15); the Sources popover shows every source asked |
| Good, free sources | Source lines on every figure (6.1, 6.2); Sources grouped by tier (6.5); radar waits on a licence (O8) |
| **Military sources as much as possible** | 6.5: the shield and the origin label on every figure that came from one. Today that is a station observation from a military airfield (the Now module, Why, Go's station line); no forecast source is military yet, Military listed first under Sources and in Settings, and the on-device military standards (MGRS, World Magnetic Model) named. More military models are O23 |
| Weather and sky data for places | 2.4 modules 3 to 9 |
| A trip-planning experience | 2.5, 4.4, 2.12 to 2.14 |
| Trip mode with ETA, leave times, current weather, forecasting, live sky index | Section 7; the one definition of leave-by and spare in 6.4 |
| Functions of Maps on Mac and iOS | Section 3, 2.7, 2.9, section 8; MAPS-PARITY section 3 item by item in BUILD-PLAN phase 3 |
| The feeling of Flighty | 0.2 principles 4 to 7; 4.4 (timeline, Tight), 7.2 (Live Activity) |
| Accurate | 0.2 principle 11 (parts add up), 6.4 (the engine's arithmetic, shown one tap from every time), 6.1 (durations, distances and costs that add up), SAMPLE-DATA.md (every wireframe number from the engine or the trip-costs fixture) |
| Fast | Section 10 |
| Full of details | 2.4 (twelve modules, Why), 3.4 (light direction, imagery) |
| Liquid Glass by the HIG | Section 12 |

---

## 1. Structure per platform

### 1.1 The pieces, all platforms

| Piece | What it is | Owner type |
|---|---|---|
| **Map** | One `IterMapView` per window, full-bleed | `MapSession` (new, `IterFeatures/Map/`) |
| **Panel** | Search field, then Home (Library), Suggestions, Results, and pushed levels: place cards, the trip, its stops, Summary, Garage | `AppNavigator` (extended: `path: [AppRoute]`, `detent`) |
| **Place card** | One view, `PlaceCardView`, shown in the panel or in the Mac floating card | `FindModel` selection plus one `ConditionsModel` |
| **Trip** | Header and Costs bar, day strip, the Day pane and one day's timeline (2.5) | `BuildModel`; the costs from `IterCosts` through the trip-costs models in `IterFeatures/Costs` |
| **Summary** | The trip's figures on one level, `.tripSummary(UUID)`: Vehicle and Price, Days, By Leg, Lodging (2.12) | `BuildModel` and the trip-costs models |
| **Garage** | The vehicles, `.garage` (2.14); also a section of Settings | `GarageModel` (`IterFeatures/Costs`) |
| **Trip Settings** | A modal sheet: the trip, each day, vehicle and fuel, lodging (2.13) | `TripSettingsModel` (`IterFeatures/Costs`) |
| **Go** | Tray, conditions, today's timeline | `GoModel` |
| **Map controls** | One custom glass cluster | `MapSession` |

**One open trip** (R10-1). One trip is open at a time, on every platform. Opening another trip closes the open one first: its stops and its inspector levels go with it, and the sidebar's levels stay. Opening the trip that is already open pops the inspector to the trip's root page, and shows the inspector if it is hidden. The map, the window title, the inspector and Home's highlighted row all read the one open trip.

### 1.2 iPhone

One full-screen map. One system sheet, always presented, never dismissed (`interactiveDismissDisabled`). No tab bar.

**Detents.**

| Detent | API | Height | Shows |
|---|---|---|---|
| Small | `.height(smallDetent)` | 76 at the default text size (the first estimate, 104, less its 28 pt home-indicator clearance). Scales with Dynamic Type: `@ScaledMetric(relativeTo: .body)`, at most 120. A detent this low (under about 100 pt) is drawn by the system as the **inset pill**: a capsule floating inside the screen's edges, holding the top row and nothing under it. Not the 104 pt card first drawn in wireframe 01: that card left a dead lower half and pushed the Apple Maps mark onto the map's labels | The top row only: the search field on Home and Results; the title and one fact line on a card |
| Small, Go running | `.height(goDetent)` | Measured: the tray's content plus its padding under the facts, 4 pt in the sheet (which already keeps the home indicator's area clear) and 16 on the Mac and iPad, rounded up to a whole point, capped at 280. It differs by case: REVIEW-4 measured 181 to 227 pt with the earlier 16 pt padding (the first estimate was 204) | The Go tray (section 7.1) |
| Medium | `.medium` | system, about half | Top row plus the first screenful |
| Large | `.large` | system | Everything; the sheet goes edge to edge and near-opaque by itself |

- `presentationBackgroundInteraction(.enabled(upThrough: .medium))`, `presentationDragIndicator(.visible)`. No `presentationBackground` (G3).
- The sheet's content is a `NavigationStack(path:)` bound to `AppNavigator.path`.
- The search field is the hosted `UISearchBar` on the stack's root page (overrule 5); a pushed level has none.
- **Which detent when.** Launch: medium. Focusing search: large. Submitting a search: medium. Tapping a list row: medium. Tapping a pin: the detent does not change (small stays small, and shows the name). Opening a trip: medium. Starting a trip: small (the tray). The user's own drag is never overridden afterwards.
- **Modal work** (New Trip, Trip Settings, Vehicle, Edit Place, Settings, Import, Apple's place detail; Draft Trip from phase 3) is a second, ordinary sheet over the panel. At most one at a time (G27). The panel is the app's main surface, not "a sheet" for that rule.
- Landscape and compact height: `.medium` is unavailable there, so the detents are small and large. Nothing else changes.

**How you move.**

```
Home ──type──▶ Suggestions ──Return or tap──▶ Results ──tap row or pin──▶ Place card
  │                                               ▲                          │
  │◀────────────── clear (x) ─────────────────────┘◀──────── back ───────────┘
  ├──tap trip──▶ Trip (header, Costs bar, day strip, Day pane, timeline) ──tap stop──▶ Place card (stop context)
  │                 ├──Days pair, or Fuel, Lodging or Total──▶ Summary ──Vehicle──▶ Garage
  │                 └──Trip Settings──▶ Trip Settings (a modal sheet)
  ├──tap saved place or pin──▶ Place card
  └──Start Trip──▶ Go becomes the root; Search button pushes Home on top of it
```

Back steps exactly one level. Swiping the sheet down never navigates; it only changes the detent.

### 1.3 iPad

Layout follows the size class.

- **Compact width** (Slide Over, narrow windows): the iPhone layout, unchanged.
- **Regular width:** `NavigationSplitView` with two columns. The sidebar column is the panel (`navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 400)`). The detail is the map, full-bleed under the sidebar. A trip opens in `.inspector` on the trailing edge (`inspectorColumnWidth(min: 380, ideal: 400, max: 480)`).
- The place card pushes inside the sidebar column.
- **The path splits by kind, not by position.** The sidebar's stack holds Suggestions, Results and place cards; the inspector's holds the trip, its stops, Summary and Garage; each Back pops its own stack. When the sidebar is hidden (a narrow window with a trip open) a place card is pushed in the inspector's stack, never into the hidden sidebar.
- **Hide is not close** (R10-2). The inspector toggle hides and shows the inspector; the trip stays open, on the path, on the map. The toggle stays in the window's top trailing controls whether the inspector shows or not: while it shows, the inspector's trailing group holds the toggle, More and Share (wireframe 11); while it is hidden, the trailing capsule keeps the toggle alone, and Share and More travel with the inspector. **Close** on the trip's root page closes the trip (2.5, R10-3).
- When a trip opens and the window is under 1180 pt wide (sidebar 360 + inspector 400 would leave under 420 pt of map), `columnVisibility` becomes `.detailOnly`; the sidebar button brings it back over the map. That covers every iPad in portrait, the 13-inch included. Wireframe: `11-ipad-trip`.
- Search is the hosted `UISearchBar` at the top of the sidebar's root page, as on the iPhone (overrule 5). While the sidebar is hidden, the leading toolbar group shows the sidebar button and a Search button; Search shows the sidebar and focuses the field (⌘F does the same).
- Go runs on iPad as it does today; its tray is the first section of the sidebar column.
- [27+] Nothing in the layout needs 27. `presentationPlacement(.leading)` is not used (owner decision O1).

### 1.4 Mac

One window scene. `NavigationSplitView` (sidebar, detail) plus `.inspector`.

| | Min | Ideal | Max | Token |
|---|---:|---:|---:|---|
| Window | 761 × 600 | 1280 × 820 | none | `layout/windowMinWidth`, `windowMinHeight` (unchanged) |
| Sidebar | 280 | 300 | 360 | `layout/sidebarMin`, `sidebarIdeal` 280→300, `sidebarMax` 320→360 |
| Inspector (trip) | 380 | 440 | 560 | `layout/inspectorMin` 280→380, `inspectorIdeal` 320→440, `inspectorMax` 420→560 |
| Place card | 360 fixed | | | `layout/placeCardWidth` (new) |
| Free map for a floating card | 620 | | | `layout/placeCardFreeMapMin` (new) |

- **Sidebar** = the panel: `.searchable(text:placement: .sidebar)` on the root page of the sidebar's stack (the system field works here; overrule 5), then a `List` with `.listStyle(.sidebar)`. Search results replace the Library in the same list, as in Maps for Mac.
- **Detail** = the map, under the toolbar, the sidebar and the inspector (`.ignoresSafeArea()`), with the map's safe-area insets set from them (section 3.7).
- **Place card** floats at the map's top-leading corner: 12 pt from the sidebar's trailing edge, 12 pt under the toolbar, 360 wide, as tall as its content up to 12 pt above the window bottom, scrolling inside. While cards float, the floating card is **one slot** (R10-4): a second result, or any other push of a place from the sidebar, replaces it, and its Close returns to the list it was opened from (2.4 acceptance 5). Focusing the search field or submitting a search closes a floating card first; and when cards begin to float (the window widens), the sidebar's trailing run of place levels collapses to the last, so two cards never stack (R14-7). When `detailWidth − inspectorWidth < 620` it docks: the same view pushes into the sidebar list's place, with the system Back and Share and no Close (2.4). Wireframe: `09-mac-main-place-card`.
- **Trip** = the inspector. The sidebar keeps showing the Library with the open trip selected (one open trip, 1.1). The toolbar's inspector toggle hides and shows the inspector and never closes the trip (R10-2); it stays in the toolbar's trailing group either way (2.10). **Close** on the trip's root page in the inspector closes the trip (2.5, R10-3). A stop's detail, Summary and Garage push inside the inspector (`NavigationStack` in the inspector), so the map stays visible. Wireframes: `10-mac-trip-inspector`, `17-mac-summary-inspector`.
- **The path splits by kind, not by position**, as on the iPad (1.3): the sidebar's stack holds Suggestions, Results and a docked place card; the inspector's holds the trip, its stops, Summary and Garage; each Back pops its own stack. A search with a trip open stays in the sidebar. When the sidebar is hidden, a place card that cannot float (the free map under 620 pt) is pushed in the inspector's stack, never into the hidden sidebar.
- **Toolbar:** section 2.10. **Menus:** section 8.
- Opening the inspector in a window under 1040 pt wide collapses the sidebar (`columnVisibility = .detailOnly`); hiding the inspector or closing the trip restores it. The user can re-open the sidebar at any time.
- Test sizes: 761 × 600, 960 × 640, 1280 × 820, 1728 × 1117 (full screen).

### 1.5 Old screens to new homes

"Removed" means the screen is not carried over and its file is deleted in the phase shown in BUILD-PLAN.md.

**Mac**

| Old surface (AUDIT section 3) | New home |
|---|---|
| Main window: sidebar with Find, All Trips, Saved Places | Sidebar panel: search, then Library (Trips, Saved Places, Recents). The three section rows are **removed**: there is one map, so there is nothing to switch between |
| Sidebar search field (custom glass capsule) | **Removed.** `.searchable(placement: .sidebar)` (G5, G31) |
| Sidebar bottom bar: legend popover and + menu | **Removed.** + is a toolbar menu and File menu items (G25). The legend is Help ▸ Score Legend and a row in the Map Modes menu |
| Find: full-bleed map with a floating glass card | The map, plus results in the sidebar |
| Find: results card (order, filters, sources, lookup) | Results in the sidebar (section 2.3). Sources is a popover from the results header |
| Find: place card | `PlaceCardView` in the floating card (section 2.4) |
| Find: own spot card, Add Spot, Adjust Location, Move tip | Place card for an own spot; Drop Pin and Move (section 2.9) |
| All Trips (grid of trip cards) | **Removed as a page.** Trips are rows in the Library with folders as disclosure groups. Reason: a full page takes the map away |
| Trip: route map plus Trip Builder inspector | The map plus the trip inspector (section 2.5). Day cards and stop cards become a timeline |
| Trip Builder header, meta row, day selector, day cards, stop cards, drive rows | Trip header, day strip, timeline rows (section 4) |
| Add Stop popover; set-up popover; stop context menu | Add Stop: a popover from the timeline's Add Stop row, or drag from the sidebar. Set-up and walk-in: fields in the stop's detail. Context menu: kept |
| Saved Places (map plus list card) | Library ▸ Saved Places rows; pins always on the map |
| Place page (Conditions), a full page | **Removed as a page.** Its modules move into the place card (section 2.4). Reason: it replaced the map (rough spot 4) |
| Sheets: New Trip, Change Dates, Edit Place | New Trip and Edit Place kept as system sheets, restyled as grouped forms (section 2.8). Change Dates, with Rename and Set Start Place, becomes **Trip Settings** (2.13) |
| Recovery notice; store-failure window | Kept unchanged |
| Import confirmation, notices, Reset alert, file panels | Kept unchanged |
| Settings: General, Search, Sources & Credits, Keys, Updates | Kept. General gains Units and Time Format; Map Style moves out to the Map Modes menu; a **Garage** pane is added (2.14); Sources & Credits keeps its switches as 2.8 states them |
| Update window | Kept unchanged |
| Menus | Rewritten (section 8). The menu named "Go" is **removed** |

**iPhone**

| Old surface | New home |
|---|---|
| Shell: map plus sheet with a tab bar inside (Find, Trips, Saved, Go) | Map plus sheet; **tab bar removed** (resolves D6 and G20) |
| Find tab: idle with Today, Tomorrow, Near You | Home. The three quick choices become the window and day chips on Results (section 2.3) and the category chips on Home |
| Find tab: searching, results, lookup, Add target | Suggestions and Results |
| Place card pushed in the sheet; place page at full height | One place card (section 2.4); the page is **removed** |
| Trips tab: list, folder, trip builder, Start Trip bar | Home ▸ Trips; Trip (section 2.5). The floating Start Trip bar is **removed**; Start Trip sits in the trip header |
| Saved tab | Home ▸ Saved Places |
| Go tab: start, running, finished, End Trip dialog | Go as the sheet's root while a trip runs (section 7). Start is the Start Trip button on a trip |
| Settings sheet | Kept; opened from the More button beside the search field; a **Garage** section is added (2.14) |
| First-run guide | Kept; three pages rewritten for the road-trip premise (2.8) |
| Sheets: New Trip, Change Dates, Place editor; recovery; store failure | Kept, except Change Dates, which becomes Trip Settings (2.13); the launch states beside them, opening, updating, failure and recovery, are 2.11's (R19-12) |
| Sharing | Kept unchanged |
| Live Activity, Dynamic Island, Next Stop widget | Kept, restyled (section 7) |

**iPad**

| Old surface | New home |
|---|---|
| Split view sidebar with Find, Trips, Saved Places, Go, Settings | Sidebar panel as on the Mac. Settings moves to the More button |
| Find: map with floating card, search in the navigation bar | Map; search and results in the sidebar |
| Trip: route map plus inspector plus Start Trip bar | Map plus inspector; Start Trip in the trip header |
| All Trips, Saved Places, place page, Go detail, Settings in the detail | Library rows; place card in the sidebar; Go tray in the sidebar; Settings as a sheet |
| Compact width falls back to the phone shell | Unchanged |

### 1.6 What the view models must add

The engine stays as it is except for these. Nothing else in the 41,000 lines changes.

| # | Where | Add | Needed by |
|---|---|---|---|
| E1 | `IterFeatures/Map/MapSession.swift` (new) | `@MainActor @Observable final class MapSession`: `selection: MapSelection?` (`.place(id)`, `.stop(tripID, stopID)`, `.dropped`, `.appleFeature(MapFeatureRef)`), `layers: MapLayers` (results, saved, trip, go, dropped pin, light direction, area outline, imagery), `command: CameraCommand?` with a serial number, `visibleRegion`, `insets`, `mode: MapMode`, `tracking: TrackingMode`, `heading`. Value types only; no MapKit import | Everything in section 3 |
| E2 | `IterSources/Providers/SearchCompleting.swift` (new; phase 1) and `IterSourcesLive/Apple/MapKitSearchCompleter.swift` (new; phase 3) | `protocol SearchCompleting` (`update(fragment:region:)`, `results: AsyncStream<[SearchCompletion]>`, `resolve(_:) async throws -> [Place]`) and its `MKLocalSearchCompleter` adapter. `SearchCompletion`: `id`, `title`, `subtitle`, `titleHighlights`, `subtitleHighlights`, `kind` (`.place`, `.query`). The protocol and the value type land first, in phase 1, because the sample completer (E20) and `FindModel` (E4) build on them | Suggestions |
| E3 | `IterSourcesLive/Apple/MapKitPlaceSearch.swift` | Add `.physicalFeature` to `resultTypes`; set `regionPriority` | "Half Dome" finds the dome |
| E4 | `IterFeatures/Find/FindModel.swift` | `completions: [SearchCompletion]`, `localMatches: [PlaceMatch]`, `select(_ completion:)`. Feed the completer on every change of `text` with no added debounce | Suggestions |
| E5 | `IterFeatures/Find/RecentSearches.swift` (new) | `RecentSearches` (ten entries, `UserDefaults`, no schema change): `entries`, `record(_:)`, `remove(_:)`, `clear()`. **When the MapKit completer lands (phase 3), a recent search records the words he typed, never a completion's title** (Apple's title is Map Data; O43 item 2, R13-7) | Home ▸ Recents |
| E6 | `IterFeatures/Find/FindScores.swift` | `FindScore` gains `day: LocalDay`, `end: Date`, `band: LightBand?`, `asOf: Date?`, `source: SourceID?`, `isStale: Bool`. `FindModel` gains `scoreTarget: FindScoreTarget` (`day: LocalDay?`, `kind: LightWindowKind?`). A nil day means "next": the first day on which the window has not ended in the place's zone. A nil kind means the place's own intent window, as `FindScore.headline` picks it today | Chips that say their day, window and age |
| E7 | `IterFeatures/Build/BuildValues.swift`, `BuildRowFactory.swift` (values only) | `BuildDrive.arrive: Date?` (= `leaveBy` + the drive: when you park if you leave at leave-by). `BuildDrive.marginSeconds` (= `StopSchedule.safetyMargin`, E21). `BuildDrive.parkBy` (= `StopSchedule.arriveBy`). `BuildDrive.spareSeconds: TimeInterval?` = `StopSchedule.leaveBy` − the previous stop's `StopSchedule.departAt`, and **nil** wherever the scheduler makes no such check: the trip's first stop; a leave after an overnight stay, or the first leave of a day (the effective morning rule; this covers a lodging or waypoint that opens a day, which E8 (a) times backward with the margin and 4.4 draws as a planned stop); a stop with no constraint inside a day (`Scheduler.StopTiming.constraint == nil`: a lodging with no fixed arrival, a waypoint); an evening-before drive. `LeaveRule` (`.deadline`, `.afterOvernight`, `.flexible`, `.eveningBefore`) is defined in `IterPlan` and carried on `StopSchedule`, because the scheduler is what knows it; `BuildDrive.rule` passes it through. `BuildStop.windowStart`, `windowEnd`, `setUpBy`. `BuildDayHeader.light: DayLightSpans`: the morning events (civil dawn, sunrise, +6° up) at the day's first light stop and the evening events (+6° down, sunset, civil dusk) at its last, each with the stop it came from. `BuildDayHeader.drivingSeconds` and the trip header's total are **the sum of the durations shown**, in whole minutes, for every leg driven that day (sample trip: 595 min in all; days 7, 343, 95 and 150). From wave 2R `BuildDayHeader` also carries the Day pane's figures (2.5): the day's first leave and its last arrival with their zones, its distance (the sum of its legs' tenths of a mile, 6.1), its stops and skipped stops, its flags, and its night (every day has one, the last included; whether a stay covers it: 2.5, Nights), which the trip-costs adapter prices; the trip header's distance is the sum of the days' (sample trip: 432.7 mi; days 5.1, 249.4, 68.8 and 109.4). Definitions: section 6.4 | Timeline, spare, Tight, light bar |
| E8 | `IterPlan/Schedule/Scheduler.swift`, `ScheduleTypes.swift`; `IterUI/Text/TripText.swift`; tests in `Tests/IterPlanTests/SchedulerTests.swift` | (a) A lodging or waypoint that opens a day is timed backward from the next bound stop of its own day: it must be left by that stop's leave-by, so its own arrive-by is that minus its dwell and its leave-by that minus the drive and the margin. Today it is chained from the previous day's last stop: the sample trip's Friday fuel stop reads "arrive 19:02" on Thursday and puts 2 h 06 min of Friday's driving on Thursday. (b) `StopSchedule.transferTiming` reports the rule actually used: `.morning` when the previous stop is an overnight lodging, whatever the trip's setting (today it reports `.eveningBefore` for Thursday's Mesa Arch, which was scheduled by the morning rule). (c) The transfer sentence is built from parts from that effective rule, not concatenated: "Leave by 6:08 AM · Thu, Dec 10" (rough spot 12). It is the one-line form, for VoiceOver and notifications; on the timeline the shoot day's first Leave row says it ("Leave Lodging in Moab · Latest time to leave", 4.4) | Timeline |
| E9 | `IterGo/Handoff/NavigationHandoff.swift` | Build `https://maps.apple.com/directions?destination=…&waypoint=…&mode=driving` with the rest of today's stops as waypoints (14 at most) and `place-id` when the MapKit identifier is known; and, for **Open Day in Maps** (2.5), one such link per trip day with the day's stops in order, split into "Part 1", "Part 2" over 15 points. Keep `openMaps` as the fallback for one stop | Navigate, Directions, Open Day in Maps |
| E10 | `IterFeatures/Map/ImageryCatalog.swift` (new) | The drawable layers: those with `scheme == .xyz`, filtered by coverage at the map centre, each with `validTime(now:)` and its attribution. `MapSession.layers.imagery: ImageryChoice?` | Weather imagery |
| E11 | `IterFeatures/App/Preferences.swift` | `mapMode` (`explore`, `driving`, `satellite`; replaces `mapStyle`, default `explore`; old `hybrid` and `satellite` migrate to `satellite`, old `standard` to `explore`), `satelliteLabels` (default true), `scorePinsBy`, `showLightDirection`, `imageryLayerID`, `units`, `timeFormat` | Map Modes menu, formats |
| E12 | `IterFeatures/App/IterPerf.swift` (new) | `os.signpost` intervals and events named in section 10, plus a frame-time recorder protocol the shells implement | Budgets |
| E13 | `IterFeatures/App/AppNavigator.swift`, `AppRoute.swift` | `path: [AppRoute]`, `detent: PanelDetent`; routes `.results`, `.stop(trip: UUID, stop: UUID)`, `.go`, `.allTrips`, `.savedPlaces`; from wave 2R `.tripSummary(UUID)` and `.tripVehicle(UUID)` (the trip's vehicle chooser), both in the trip's stack; `.garage` is a route for Settings and `-IterPanel garage` only (R16-1) (1.3, 1.4) | Panel navigation, Summary, Garage |
| E14 | `IterFeatures/Find/FindModel+Selection.swift` | `whatsHere(at: Coordinate) async -> Place?` (reverse geocode plus nearest POI within 150 m) and `selectAppleFeature(_ ref: MapFeatureRef)` | Mac What's Here, iOS POI taps |
| E15 | `IterFeatures/Conditions/ConditionsModel.swift`, `ConditionsDerivation.swift`, `ConditionsTypes.swift` | `ConditionsModel.week: [WeekRow]`: one row each for golden morning, golden evening and night, seven days each, starting on the first day whose sunrise or sunset window has not ended in the place's zone (Tue 8 Dec at the sample clock), every cell with score, confidence and load state. Read from the reports the feed already holds for the outlook days (`report.daylight.windows`); no new request and no change of `selectedDay` to fill it. Selecting a cell calls `select(day:)` and `scrub(toWindow:)` | Light This Week (REVIEW-1 S1) |
| E16 | `IterConditions/ReportAssembler.swift` (expose what it already has), `IterFeatures/Conditions/ConditionsTypes.swift` | `ConditionsModel.freshness: [FreshnessFact]`: `label`, `sourceID`, `sourceName`, `origin: SourceOrigin?`, `issuedAt: Date?`, `fetchedAt: Date`, `isStale`. Built from `Provenance`, beside today's pre-formatted `ProvenanceLine` strings ("run 12Z"), which the new screens do not use | Source lines with a local run time, an age and a military mark (S1, S2) |
| E17 | `IterFeatures/Build/BuildValues.swift`, `BuildRowFactory.swift` | `BuildDayHeader.moonIllumination: Double` and `moonPhaseName`, from the `DayLight` the model already computes for the day | The day's Moon figure (S1) |
| E18 | `IterFeatures/Find/FindTypes.swift`, `FindModel+Results.swift` | `DriveTime.meters: Double?` (the route's road distance) and two more `FindDriveBasis` cases, `.typicalTraffic` and `.liveTraffic`, from `Route.isTrafficAware` | "38 min drive · 28 mi" in Find rows (S1). Until the router answers, a row shows the straight-line distance with the word "away" |
| E19 | `IterFeatures/Library/LibraryRows.swift`, `LibraryModel.swift` | `PlaceRow` gains `origin`, `isSaved`, `score: FindScore?` and `drive: DriveTime?`, filled through the same `FindScoreSource` and router queue that Find rows use, for rows on screen only | Scores and drive times on Home and in the Mac sidebar; own spots kept out of Home. Home's list is `LibraryModel.homePlaces`: pinned first, then nearest by straight line, then name (2.1). The Next Trip card reads `LibraryModel.nextTripStart` (`NextTripStart`: `counts`, `target`, `leaveBy`, `arriveBy`, `driveIsEstimate`); from phase 2 (F) it also carries the card's three lines (2.1): that day's first leave, Driving and Distance totals, that night's stay, and Light here at your location |
| E20 | `IterFeatures/Sample/SampleCompleter.swift` (new), `IterFeatures/App/LaunchOptions.swift`, `AppContainer+Live.swift` | A `SearchCompleting` (E2) for sample mode that completes from the curated catalogue's names. `-IterNow <ISO 8601 time>` fixes the clock handed to the sample services in `AppContainer+Live.swift` (`SampleServices.make(now:)`). `-IterGoSample <case>` shows the Go tray from `GoSample.<case>.snapshot(now: renderNow)`. With `-IterNow`, sample mode also seeds two recent searches ("viewpoints near Canyonlands", "Dead Horse Point") | Phase 1 screens that match the wireframes number for number (S9) |
| E21 | `IterPlan/Schedule/Scheduler.swift`, `ScheduleTypes.swift`; tests in `Tests/IterPlanTests/SchedulerTests.swift`, `SchedulerV2Tests.swift` | **One leave-by everywhere.** `Scheduler.run` subtracts the same safety margin Go subtracts: `leaveBy = constraint − leg.seconds − LiveSchedule.safetyMargin(forDriveSeconds: leg.seconds)` (the one function, 5 min + 10% of the drive, already in `IterPlan`). `driveDoesNotFit` is judged against that leave-by; an evening-before drive must be done a margin before the arrive-by. A flexible stop chained inside a day takes no margin (its leave-by is the moment the stop before it frees you). A flexible stop that opens a day is the exception: by E8 (a) it is timed backward from the next bound stop, so its leave-by is that stop's deadline less its dwell, the drive and the margin (the sample trip's Friday fuel stop: leave by 12:44 PM). New field `StopSchedule.safetyMargin: TimeInterval`. Tests: for every stop with a deadline in the sample trip, `leaveBy + leg + margin == arriveBy`; the plan's leave-by equals `LiveSchedule`'s for the same leg and drive time; a leg whose free time falls inside the margin reports `driveDoesNotFit` | The same leave-by, spare and fit word in the plan and in Go (O21) |
| E22 | `IterPlan/Live/LiveSchedule.swift`; tests in `Tests/IterPlanTests/LiveScheduleTests.swift`, `LiveScheduleGoTests.swift` | **Go counts the walk-in.** Today Late and Missed compare the car-park arrival with `setUpBy` and the window's end, so the walk-in is free: at Delicate Arch (50 min walk-in) Go says "Leave now" until you would reach the arch 30 min into a 42-minute window. Change: `atStop = departing + drive + walkIn`; Missed when `atStop > window.end`; Late when `atStop > setUpBy`, with `late(by:)` = `atStop + setUp − window.start` (how long after the window starts you are ready) and `arrivesAfterSetUpBy` = `atStop − setUpBy`; "Leave now" lasts from leave-by until then, which is exactly the margin. `LiveStop.projectedArrival` stays the car-park time and a new `LiveStop.projectedReady` carries `atStop + setUp`. Tests: the three cases at an 8 min and a 50 min walk-in; "Leave now" lasts exactly the margin; a stop with no walk-in behaves as today | Late, Missed and Leave now that are true at the stop (O24) |
| E23 | `IterGoActivity/GoSnapshotSamples.swift`; tests in `Tests/IterGoActivityTests/`, and a new `Tests/IterGoTests/GoSampleLightTests.swift` (that bundle can see `IterSky`) | **The Go sample agrees with the light engine.** Today the fixture lays Mesa Arch's blue evening 22 min after its sunset and makes every golden window 60 min; `LightEngine` starts blue evening at sunset. Change: every window in the fixture is the engine's for the fixture's place and date (Mesa Arch, Sat 24 Oct 2026: golden evening 5:52 to 6:29 PM, blue evening 6:29 to 6:56 PM); the frame's sunset is fixed at that time and each case moves `renderNow` instead (`leaveSoon`: 4:17 PM, so "leave in 11 min" stands). The fixture's own copy of the margin is asserted equal to `LiveSchedule.safetyMargin`. The new test asserts each fixture window against `LightEngine.sessionWindow` within 60 s | Go screenshots the owner can check (O26) |
| E24 | (a) `IterFeatures/Build/BuildValues.swift`, `BuildRowFactory.swift`; (b) `IterGo/Snapshot/GoSnapshotBuilder.swift`, `IterGoActivity/GoSnapshot.swift` | **The terrain-adjusted window reaches the trip and Go.** The light engine already gives it (`LightWindow.effectiveSpan`; on the place card `WindowDetail.effectiveSpan` and `terrainLostSeconds`). (a) `BuildStop.effectiveWindow: TimeSpan?` and `terrainLostSeconds: TimeInterval?`, from the stop's conditions report for its day. (b) The Go snapshot's window carries `effectiveEnd: Date?`, so "Light ends in" counts to it. Until (a) is in, a stop row shows the window's own end and no terrain line | Stop rows and Go that say when direct light is really on the place (2.4, 4.4, 6.4, O27) |
| E25 | `IterPlan/Schedule/Scheduler.swift`, `ScheduleTypes.swift`; tests in `Tests/IterPlanTests/SchedulerDayStartTests.swift`. Built by the trip-costs team (merged on `rebuild` at 37776c6f). `IterFeatures/Build/BuildModel.swift` passes the trip's day settings, with the 8:00 AM default, and drops skipped stops in wave 2R; `BuildRowFactory` carries `StopSchedule.dayStart` into `BuildDrive` for the caption | **The day start**, as built. Before it a day with no bound stop (no light stop, no fixed arrival) had no times at all. **API**, all additive: `schedule(trip:start:windows:legs:days: DaySettings = .none)` and `suggestOrdering(…, days:)`; `DaySettings` (`start`, `startOverrides` by day index, `drivingLimitMinutes`, `latestArrival`, each a `LocalTime` or minutes; `.none` gives the schedule exactly as before, no start and no flag); `DayFlag` (`beforeDayStart`, `noRest`, `overDrivingLimit`, `pastLatestArrival`); `StopSchedule.dayStart`; `TripSchedule.dayFlags` by day index. **The 8:00 AM default is the caller's** (BuildModel), not the scheduler's. **Rules.** The day start governs flexible stops only: a bound stop's times come from its window or fixed arrival and are never measured against it, so a bound opener (a sunrise stop) is never moved or flagged. (a) A day's start is its own override or the trip's, on the day's date in the zone of the place the day starts from (the previous stop's, else the start place's, else the stop's own). (b) A flexible stop opening a day under the morning rule leaves at the start, or when the previous stop frees you if that is later (its departure, or its arrival for an overnight lodging), which flags the day `noRest`; the stops after it are chained: arrive = leave + the drive, depart = arrive + the dwell, no margin. With no drive into it (the trip's first stop with no start place) it is arrived at then. (c) When a bound stop follows in the day, that is done only if the run still leaves for the bound stop by its leave-by; otherwise the run is timed back as E8 (a) does, and the day is **flagged by cause**: `noRest` when the previous stop frees you after the leave-by it is timed back to (the hotel reached at 9:00 AM, a stop due at 10:00 AM: "leave by 8:34 AM", `noRest` only, though the run would fit from the start); `beforeDayStart` when leaving at the start would miss the bound stop too and that leave-by is before the start ("Leave by 5:40 AM, before your 8:00 AM day start"); both when both hold. (d) Each day's driving, every drive as the timeline shows it on the day it is driven, over `drivingLimitMinutes` flags `overDrivingLimit`. (e) An arrival after `latestArrival`, on its date in that stop's zone, flags `pastLatestArrival`; every arrival on that day's clock counts, a drive made the evening before arriving on that evening's day. (f) Flags move no time and compare minutes as shown. (g) Skipped stops are dropped by the caller; stops are paired in order, so the legs bridge them (a skipped overnight ends nothing; a skipped first stop makes the next one first). A Leave row whose leave-by is the stop's `dayStart` reads **"Day start"** in secondary text, the sibling of "Latest time to leave", and one that left later because the previous stop freed you reads **"No rest"** (4.4). On the Day pane each flag states the times that conflict (2.5, R10-10); every time it names is read from `StopSchedule` and the caller's `DaySettings`, with no new field (the trip-costs team's FLAG-TEXT-INPUTS.md). Tests: the Montana sample (SAMPLE-DATA section 6: leave Great Falls 8:00 AM MDT, Sandpoint 10:53 AM PDT, Spokane 12:18 PM PDT) and the edges (a drive past midnight, no rest, a 7:30 AM start on one day, a start across a change of daylight time, a skipped overnight, a skipped first stop), the instants in `SchedulerDayStartTests`. **Canyon Country's Friday** with an 8:00 AM start, pinned by test: leave Delicate Arch 8:00 AM ("Day start"), Fuel in Hanksville 10:06 AM (shown "about 10:06 AM", as every forward-timed flexible stop is, 4.4), leave 10:26 AM; Goblin Valley's leave-by stays 3:28 PM, with 5 h 2 min spare (10:26 AM to 3:28 PM). The built sample still shows the backward day (D3: leave 12:44 PM) until wave 2R passes the day settings into the scheduler; SAMPLE-DATA is regenerated then. **No live trip is re-timed before Trip Settings exists** (R14-2): where a container has no costs store (every live container until TC7), BuildModel schedules with no day settings, as today; live trips take the 8:00 AM start and the 8-hour limit at TC7's merge, and Trip Settings is placed (TC8) before any showing. **Montana**: the frames and SAMPLE-DATA are the authority (both days leave at 8:00 AM); the trip-costs preview data moves to carry the day start | Times on a road day; the Day pane's Leave, Arrive and flags (2.5) |
| E26 | `IterSources/Core/SourceDescriptor.swift` (`RequestPolicy`), `IterSources/HTTP/**` (`SourceHTTP`, `URLSessionTransport`); tests in `Tests/IterSourcesTests/` | **A response size cap** (R9-3). `RequestPolicy.maxBodyBytes: Int?`, nil = no cap, so no existing descriptor changes. `SourceHTTP` and `URLSessionTransport` honour it: the transfer is cancelled when the body reaches the cap, an over-cap body is an error like any other failure, and nothing over the cap is ever kept in the session memo. EIA's descriptor sets 131,072 bytes (128 KiB) and no retries (6.6), in the trip-costs team's EIA registration commit (a follow-up commit for the cap if the field is not yet there); the provider keeps its own check before decoding (`EIAMapping.maxBodyBytes`) as a second one. Lands in wave 2R before the EIA provider runs in the app | The EIA source (6.6) |

Not added, and designed around: smoke polygons (no geometry kept), route steps and alternates (O9), light pollution and seeing (still stubs; the night score says so in its "why"), the walk back to the car (the scheduler frees you at the window's end and starts the next drive at once; O20), a spare figure in Go when you are not at a stop (`StayCost` exists only at a stop; 7.1 says what the tray shows instead), wind direction in Go (`GoWeatherInfo` has speed only).

Nothing is added for military sources: the engine already carries what the screens show (`SourceTier.military`, `SourceOrigin.label`, `StationObservation.isMilitary` and `originLabel`, `GoSourceInfo.tier`, `SourceRow.isMilitaryOrigin`). Section 6.5 says where each appears.

**New targets, built by the trip-costs team** (BUILD-PLAN, "Two teams" and wave 2R): `IterCosts` (vehicles and the bundled EPA fuel-economy data, fuel, the per-leg fuel price of 6.6 with its region table, lodging, and day and trip totals; pure values computed from what `IterPlan` already produces, through one adapter, `TripCostInputs`, with no second schedule, which orders a trip's stops by day and position as the scheduler does, never trusting the stored array's order, R13-10), the EIA fetcher in `IterSourcesLive/EIA` behind a new `IterSources/Providers/FuelPriceProviding.swift` (no `IterCostsLive` target), `IterTripAI` (phase 3: stops along the way, a trip from a sentence) and `IterIntents` (phase 3: App Intents). Their models are in `IterFeatures/Costs` and their views in `IterScreens/Costs`.

### 1.7 What is stored

**Apple Maps data.** Nothing from Apple Maps is written to disk, to the store, to an export (`.iter`), to the App Group or to the search index **except a Place ID** (the `MKMapItem` identifier): not a distance, a duration, a route line, a search result, an address, a phone number or a category, nor anything derived from one (a fuel cost computed from a routed distance is shown, not stored). The rule is the Apple Developer Program License Agreement of 2026-10-29, Attachment 6, sections 2.5 and 2.2; Apple's documentation exempts Place IDs. The owner's own inputs are his data and are stored: vehicles, prices, nights, booking text, day settings, notes, and a start made from his current location (his device's coordinates, with no name from Apple's geocoder). Directions are asked for again when a trip opens; until a route answers, a leg is Iter's straight-line estimate, labelled (6.1). Planned drive legs are kept **in memory only** (built, merged as 681f3dfb): `PlannedLegFileStore` is gone, old `*.legs` files and abandoned run state are swept at launch, and the finished run's snapshot keeps no drive (O41 asks the owner whether he wants a short trip-scoped cache instead). Other values derived from Apple Maps are still kept outside memory. The legs worker found them and did **not** change them; each needs a reading of the terms before any change: a saved place's locality (stored: `IterStore/Schema/IterSchemaV5.swift:58`, set in `IterFeatures/Find/FindModel+Lookup.swift:48`, and written into `.iter` exports, `IterStore/Documents/ITERFileV2.swift:328`); place names in recent searches (UserDefaults, `IterFeatures/Find/RecentSearches.swift:19-25`); drive minutes and leave-by in local notification text (`IterGo/Notifications/`); leave-by and arrival in the Live Activity's content (`IterGoActivity/GoActivityContent.swift`); the last live ETA in the active run's engine state (`go-engine-<run>.json`, `IterGo/Engine/GoEngineState.swift`). Left as they are on purpose: `StopVisitRecord.plannedLeaveBy` and `plannedArrival`, and `citationsJSON`. Open for the owner (O43). The terms reading of 22 December (round 13, "O43, widened") found more, the largest being Apple places saved or used as stops; this rule stands as written until he rules.

**One schema step, V6, in wave 2R.** Additive fields only, each optional or defaulted; a migration test from a V5 store the test builds; old exports still import; the `.iter` export and `TripRepository.duplicate` carry the new fields. Money is an integer (cents; a price in thousandths of a unit per gallon or kWh), never a floating value.

| Where | Field | Type and default | For |
|---|---|---|---|
| `Trip` | `vehicleID` | `UUID?`, nil = the Garage's default vehicle | the vehicle the trip is costed on |
| | `fuelBasisRaw` | `String?` raw: `combined`, `highway`, `custom`; nil = combined | the mpg used |
| | `customMPG` | `Double?` | the custom basis only |
| | `gasPriceMilli`, `gasPriceSetAt`, `gasPriceGradeRaw` | `Int?` (thousandths of a dollar per gallon), `Date?`, `String?` raw `regular`, `midgrade`, `premium`, `diesel` (nil = the vehicle's) | the trip's own gas price, his figure (order 2 of 6.6): "Your price, entered Jun 11" |
| | `electricityPriceMilli` | `Int?` (per kWh) | electric and plug-in hybrid |
| | `dayStartMinutes`, `dayStartOverrides` | `Int?` (minutes after local midnight; nil = 480, 8:00 AM); `[Int: Int]` by day, default empty | E25 |
| | `drivingLimitMinutes`, `latestArrivalMinutes` | `Int?` (nil = 480, **0 = no limit**, n = n minutes, read as not set (480) outside 60 to 960 in steps of 30; turned into a type at one place, with a test, and no other code compares the field with 0); `Int?` (nil = no limit) | E25's flags |
| | `fuelGradeRaw` | `String?` raw `regular`, `midgrade`, `premium`, `diesel`; nil = the vehicle's | the trip's own fuel grade (2.13): a row in one trip's settings never changes what other trips on that vehicle cost |
| | `transferTimingDefaultRaw` | `String?` raw `morning`, `eveningBefore`; nil = Morning Of | the trip-wide default for driving into a new area (2.13); a day's own choice on the timeline is kept whenever it differs. Written once, in the V6 step (TC7, grant G4 widened: `Trip.swift`, `RecordAccessors.swift`'s two default lines, `TripRepository.setTransferTiming`); B2 tests it end to end (R14-2) |
| | `avoidTolls`, `avoidHighways` | `Bool`, false (two states, not optional) | the route Iter asks for (2.13, Route; R12-1) |
| | `fuelReservePercent` | `Int?`, nil = no check; 0 to 50 in steps of 5 | the fuel range check (2.13, 6.7) |
| | `nightlyBudgetCents` | `Int?` | the Stay module's budget check; the draft trip |
| `Stop` | `roleRaw` | `String?` raw: `photo`, `sight`, `food`, `fuel`, `charge`, `rest`, `waypoint`, `lodging`; nil = from `kind` | the stop kind (2.4). Beside `kind`, which the scheduler still reads (`photo` = `.light`, `lodging` = `.lodging`, the rest `.waypoint`); a raw string, so older builds still decode newer files |
| | `isSkipped` | `Bool`, false | Skip (E25 g) |
| | `stayNights`, `stayTotalCents` | `Int?` (nil = 1), `Int?` (nil = unpriced) | the stay |
| | `stayURL`, `stayConfirmation`, `stayNotes` | `String?` | the booking; a stay not on Apple Maps keeps what he types in the notes |
| | `stayMapItemID` | `String?` | a Place ID, for the system place card |
| | `fuelPriceMilli`, `fuelPriceSetAt`, `fuelPriceGradeRaw` | `Int?`, `Date?`, `String?` (as the trip's) | his price at a Fuel stop, typed from the pump (order 1 of 6.6): "Libby, entered Jun 11" |
| new `VehicleRecord` | `id`, `name`, `year?`, `make?`, `model?`, `trim?`, `kindRaw`, `fuelGradeRaw`, `cityMPG?`, `highwayMPG?`, `combinedMPG?`, `kWhPer100Miles?`, `rangeMiles?`, `tankGallons?`, `epaID?`, `isDefault`, `createdAt`, `updatedAt` | each optional or defaulted. No `isOverridden`: "EPA 32" and Reset are derived from `epaID` (a stored figure that differs from the catalogue's is shown with Reset; after a catalogue update a revised rating shows the stored figure with Reset offered, and is never changed silently) | the Garage (2.14) |
| `Preferences` (UserDefaults, no schema) | `lastGasPriceMilli`, `lastElectricityPriceMilli` | `Int?` | the next trip's starting price |

**V6 as ruled** (V6-RULINGS.md decisions 1 to 16; R15-5). The store's columns carry the `…Raw` names above; **the `.iter` key names are the contract**, whatever the columns are called. **An unknown raw value is kept, never erased**: every `…Raw` column (`roleRaw`, `fuelBasisRaw`, `gasPriceGradeRaw`, `fuelGradeRaw`, `transferTimingDefaultRaw`, `fuelPriceGradeRaw`, and the Garage's `VehicleRecord.kindRaw` and `fuelGradeRaw`) holds what was stored; a build that does not know a value reads it as none for behaviour and writes the stored string back unchanged on any write that did not change that field, in the store, the snapshots and the `.iter` file, with a test per column. **The same rule covers** `dayStartOverridesRaw` and `transferTimingsRaw`, the store's older raw columns (`StopRecord.sessionRaw` and `kindRaw`, `FolderRecord.kindRaw`, `PlaceRecord.categoryRaw`, `originRaw` and `verificationRaw`, and the lists `bestLightRaw` and `sourcesRaw`, a list kept whole when the typed list equals what the stored one reads as) and every setter that writes a raw column from a typed value (`category`, `bestLight`, `sources` and `verification` among them), which writes only when the typed value differs from what the stored string reads as (R18-6, R19-8). Changing one day's start or transfer timing never erases another day's entry this build cannot read, in both codecs and in `duplicate` (R19-8). Known limit: an entry this build cannot read is kept in the store but not written to a file, and a day start outside 0 to 1439 in a file is dropped on import (R20-u). It does not reach the `.iter` file's older fields: a file holding a time-zone policy this build does not know is refused whole and writes nothing, as one of `formatVersion` 3 is. Known limits: a stored time-zone policy this build does not know is exported as "spot"; an unknown value in a place's or folder's older raw column is lost if he edits that very column and then undoes the edit. A vehicle whose kind this build does not know stays listed and selectable and its fuel cost is unknown (the dash and the existing unknown caption), never worked as gasoline; its form reads "Kind not known to this version" under Fuel, Save off until he picks a kind (2.14), and TC7 lands the kept-and-written-back half and this visible half together (R16-4); an unknown grade behaves as no grade set. V6's first build knows the two refill roles `fuel` and `charge`. **A file with no `costs` key leaves this device's costs as they are**, for the trip and each stop; `formatVersion` stays 2. **A `costs` value this build cannot read** (of another JSON type, or an object with none of the keys a V6 writer always writes) is read the same way and counted: the import's result says how many trips and stops had one, a number and nothing from the file, and its summary says so (2.8, Import; R18-5). **Per-day transfer timings are written against Morning Of** by every writer, whatever the trip's default, so the list alone says every day's timing; a file with no readable `costs` is read as it says: a listed day takes the file's timing, an unlisted day is Morning Of, this device's trip-wide default is kept and the days are stored against it (R18-4). A transfer into a day the trip does not have (at or past its day count) is Morning Of, read from the record as from the trip value (R19-10). Known limit: a day chosen equal to the trip's default is sent as following it, so the two devices show the same days when the file is sent, can part only after he changes the trip's default on the receiving device, and agree again with the next file sent. **Two trip-file forms**, chosen by each caller with no default: the **complete** form carries every field and is written by Send to iPhone, every library file, and every trip file the store writes for itself (a backup's); the **shared** form leaves out `stayURL`, `stayConfirmation` and `stayNotes`, names them in a top-level `withheld` list of key paths (an unknown name in it is ignored; a `withheld` value that is not a list of strings and not null reads as the three booking names, and the booking values present in such a file are not taken, R19-9; a withheld name that belongs to a price's group keeps the whole group from this device: a price is never split, R20-z), and is written by File ▸ Export…, the iOS share sheet, the trip card's Share and Build's Share; the share sheet's caption says the booking details are left out. The library file stays complete, and Share Library on the phone and Export Library and Send Library on the Mac say what it holds before he sends it: "Includes booking links, confirmation numbers and stay notes." (R18-8). On import a withheld key keeps this device's value, for any key the file's trip or stop `costs` stores as well (R18-5); a key not withheld takes the file's value, nil included, except the three booking fields; an import as a copy of a shared file leaves the three empty. **On any merge, in either form and from the library file, only a value replaces a value** for `stayURL`, `stayConfirmation` and `stayNotes`: an absent or empty one never replaces one this device holds, and there are no flag columns (R18-3). Known limit, in his words: "Clearing a booking's link, confirmation or notes on one device does not clear it on the other, and a later Send to iPhone or library file from the other device, once the trip has changed there, brings it back: clear it on both." (R19-6, corrected by R20-u); it is not shown at the clear control. The same three keys are what Siri never speaks (2.15), kept in one list in code: `PrivateStayField` (`IterModel/PrivateStayField.swift`, grant G20), whose raw values are the `.iter` keys, read by both the shared-file writer and Siri's dialog builder. **The Garage stays off the `.iter` file**; a trip whose vehicle id this device cannot resolve reads the Garage's default. **No recovery for a store at V5 or later**: if the real open fails after the rehearsal on a scratch copy passed, the app stops with `openFailed`, writes no manifest, and leaves the store as it was; the manifest path detects the file's version and backs it up before it migrates, or refuses. **A V4 library is rehearsed too** (R18-7), V4 to V6 on a scratch copy: a failed rehearsal stops with `openFailed`, writes no manifest, leaves the store byte for byte as it was and never falls through to the rebuild from a backup; **no path rebuilds a library from its backup** (R19-7, correcting R18-7): a V4 library whose real upgrade fails after its rehearsal passed stops like every other failed upgrade (`openFailed`, no manifest, the store's files as they were, its one `pre-v6-` backup kept); a library an earlier build already rebuilt still opens its rebuilt store through its manifest, and its one-time notice is shown then if it never was (2.11). The scratch copies (`iter-detect-*`, `iter-backup-scratch-*`) are removed on every path, and leftovers are removed at launch before detecting; at most one `pre-v6-` backup is kept while the store's bytes are unchanged. **The store is opened off the main thread at launch**, on both platforms, behind 2.11's launch states (Opening Your Library; Updating Your Library); a failed open ends in the store failure view, never in an empty library; no build containing the store upgrade is opened on the owner's own library before this exists (R19-12). **The costs store** is one per container with undo per window and per-field inverses (section 8, Edit), and no edit's undo writes a cost column it did not change: the snapshots carry the cost columns, an edit's restore does not write them, and a delete's undo restores them with the record. The trip-wide transfer default is a V6 column (`transferTimingDefaultRaw`).

**Open for the owner on V6** (each with the default built meanwhile): (1) a trip file from an older build merged over a newer trip here: keep this device's costs and bookings (built) or blank them; (2) what a single trip he sends to someone else may carry: the shared form without the booking link, confirmation and stay notes (built); (3) an upgrade that cannot open his library, a V4 library included: stop and leave it untouched (built) or carry on with a library rebuilt from the backup's trip files, which lacks folders, pins, saved flags, stop kinds and Go history; (4) whether a dry run of the upgrade may be made on a copy of his library before he upgrades (not made; only he can allow or run it); (5) "Send to iPhone" is AirDrop, whose picker lists every nearby device that accepts it: it sends the complete form meanwhile; (6) a whole-library file carries every booking link, confirmation and note and can be sent to anyone: kept complete with the line that says so (built), or without them.

An EIA weekly average is a government figure in the public domain, not Map Data: the source layer caches it as 6.6 says, outside the store. Not stored: a stay's address and phone number (Map Data: the system place card shows them through the Place ID). A stay's name is its lodging stop's place name: `stayName` is not stored, because the trip-costs team found no case where the two must differ; a stay that is not on Apple Maps is a dropped pin he names, with anything else in `stayNotes`.

---

## 2. Screens and states

Type styles are named as in section 5.2. Unless a row says otherwise: margins are 16 (iPhone, iPad) and 12 (Mac); controls on the panel are `.bordered` or `.borderedProminent` buttons, never glass (G5); numbers are tabular.

### 2.1 Home (Library)

Wireframes: `01-iphone-home-small`, `02-iphone-home-medium`, `03-iphone-home-large`; Mac: the sidebar in `10-mac-trip-inspector`.

**Layout, iPhone, top to bottom.**

| Part | Geometry | Content and type | API |
|---|---|---|---|
| Grabber zone | 20 high | System grabber | `presentationDragIndicator(.visible)` |
| Top row | 48 high; field fills, then 8, then a 44 circle | Search field, prompt **"Search or plan a trip"**, one string at every detent, in the small detent's pill, in the iPad and Mac sidebars and in Go's search row; it is never shortened (measured whole in the small detent's pill at the default size, frame 01). More button (ellipsis): Settings, Sources & Credits, Score Legend, Import… | `SheetSearchField`: a hosted `UISearchBar` (minimal style) with the More `Menu` beside it, on the panel's root page (overrule 5); the Mac's field is the sidebar's (1.4) |
| Sample row | 26 high, only in sample mode | Flask symbol, "Sample data · scores are made up" (`footnote`, secondary). The same words everywhere sample data shows, except the Go tray, which has no sample row and says "Sample sky" in its status row (7.1) | `Label` |
| Go banner | 56 high, only when a trip is armed or paused | "Canyon Country · leave in 28 min" and Resume | `Button`, `.borderedProminent` |
| Category chips | 12 below the top row; chips 36 high in a 44 high scroll row, 8 apart | Road categories first, in this order: Fuel (`fuelpump`), Food (`fork.knife`), Lodging (`bed.double`), Sights (`ticket`), Viewpoints (`binoculars`), Parks (`leaf`), Rest Areas (`cup.and.saucer`), then EV Chargers (`ev.charger`) only when the Garage holds an electric vehicle, then **Photo Spots** (`camera`), a menu of the photo kinds the search understands (Arches, Lakes, Waterfalls, Peaks, Beaches, Canyons, Lighthouses). Symbol plus word, `subheadline` medium. A road chip searches the visible map for that category among Apple Maps' points of interest (phase 3, Q); a photo kind fills the field with its word and searches the visible map (`FindModel.searchHere()` with that kind). In sample mode every chip searches the sample catalogue and gives the same rows at every launch. **No chip searches nothing** (W4): a category the OS cannot search is not shown, with no stand-in; on OS 26 there is no Rest Areas chip, Sights are Landmark, Museum and National Monument (Visitor Center joins on 27), and the Viewpoints chip exists on 26 only if the owner says yes to O46 | Horizontal `ScrollView`; `Button`, `.bordered`, `.buttonBorderShape(.capsule)`; Photo Spots a `Menu` in the same style |
| Next Trip card | 16 below; at least 104 high, about 180 with its three lines (it grows with its text), corner 16, padding 16, fill `background/module` on glass | The trip comes first on Home: the current trip (one whose days include today), else the next. Reads `LibraryModel.nextTripStart`. Overline "Next Trip" ("Today" on a day of the trip) and, trailing, what the countdown counts to (`footnote` semibold, secondary). Name (`title2`, serif) and the countdown to `target` (`title2` bold, tabular, trailing) share one line, separated by one flexible gap of at least 8 pt and no other spacing, so "Canyon Country" and "21 h 24 min" fit on one line at 375 pt. A hairline, then labelled pairs (4.6) with stated shares of the width, 28% / 14% / 58%, because the third holds a place name and the longest label ("First stop · 3:44 PM tomorrow"); these shares keep the three pairs on one row at 375 and 402 pt: Dates "Dec 8 – 11"; Stops "9"; "First stop · 3:44 PM tomorrow" (from `arriveBy`) over "Horseshoe Bend". **The trailing overline, by case:** no start place (`counts == .firstStop`): "First stop in". A start place and a routed drive (`.leave`): "Leave in". A start place and a straight-line drive (`.leave` with `driveIsEstimate`): "**Leave in about**": the countdown rests on a guessed drive, and the word says so; nothing else on the card changes, and opening the trip shows the routed leave-by. A start place and no drive time yet (`leaveBy == nil`): "First stop in". **The three lines**, under a second hairline, when the trip's first day is today or tomorrow, or on a day of a trip under way while Go is not running; each 20 high (the third 28, for its chip), the label (`footnote` semibold, secondary), then the value 8 pt after it (`footnote`, tabular): (1) **"Today's drive" or "Tomorrow's drive"**: that day's first Leave, its Driving total and its Distance total, the figures of that day's Day pane (2.5), never its first leg alone: "7 min · 5.1 mi · leave 8:47 PM"; (2) **"Tonight" or "Tomorrow night"**, the night after that drive: its stay as booked, with Go's Tonight's builder (7.1): its name and the booking's total, with "· 3 nights" when more than one ("Lodge at Whitefish Lake · $189.00", "Lodge at Whitefish Lake · 3 nights · $567.00"), or "No place to stay" on a night with no stay (2.5, Nights); on the last day's night with no stay the line is absent and the card has two lines, with no gap; (3) **"Light here"**: the next window at your location, its start and its countdown, and the compact chip trailing: "Night 6:31 PM · in 11 min" with 38. Every Light here figure comes from the conditions model the place card uses; there is no second light computation. The countdown part drops when the line does not fit whole, as Go's leave-by line drops its window part. Without your location the third line is absent. The lines are not shown while Go runs: Go's own modules carry them (7.1) | `Button` with a plain style; `TimelineView(.everyMinute)` |
| Section: Trips | Header 28 below: title `headline`; trailing, a **New Trip** button (`plus` and the words, `.bordered`, `.buttonBorderShape(.capsule)`, `.controlSize(.small)`) and "See All" `subheadline`; at the accessibility text sizes the capsule takes its own row under the title row (R20-ab) | Row 60 high: name `headline`; dates and stops `subheadline`; trailing "today", "tomorrow", or the start date in the 6.1 form, with its year when that is not the current year ("Jan 22, 2027"). A folder is a row with a chevron | `TripRow` |
| Section: Saved Places | Header as Trips', with "See All" alone trailing | Saved places only (own spots that are just a lodging or a fuel stop stay under See All; E19). Order (`LibraryModel.homePlaces`): pinned first, then nearest by straight line from you, then by name; with no location, pinned then name. Not by drive time: road times exist only for rows on view and would shuffle the list as they arrive. Three rows at medium. Row: PlaceRow (4.3), 76 high: name; the figure line by the rule of 6.1 ("about 38 min drive" in the sample), always whole; the locality, which may shorten at the tail; regular score chip trailing; under the chip the day word, with the zone when it is not the device's ("tomorrow · PST"), `caption2` | `PlaceRow` (section 4.3) in a `LazyVStack` |
| Section: Recents | Header as Trips', with "Clear" alone trailing | Row 48 high: clock symbol; query or place name `body`; "2 places · today" `footnote` | swipe to delete: `.swipeActions` |

"See All" pushes the full list (folders as sections, edit mode for moving and deleting). On Mac and iPad the same content is a sidebar `List`: sections "Trips", "Saved Places", "Recents"; the current or next trip is the first Trips row, with the card's three lines under it in its text column while that trip is not open in the inspector (where its Day pane shows them); New Trip is in the toolbar's Add menu and the File menu (2.10, section 8). The Trips header's New Trip button is wired to the New Trip sheet if that view exists, and is otherwise not drawn; it is the kit's ink capsule (not the system blue), its label on one line (R14-7); folders are `DisclosureGroup`s (two levels at most, G25); rows are 28 high single-line or 40 high two-line; a saved place is two lines, its name over "Sunrise 7:24 AM tomorrow", with a compact chip; "Show All 12" expands in place.

**States.**

| State | What shows |
|---|---|
| First launch, empty library | Top row and chips, then one `ContentUnavailableView`: "No trips or places yet", "Plan a trip, search for a place, or touch and hold the map to drop a pin.", and a **New Trip** button. No fake rows |
| Loading scores | Chips show the window symbol and time with "–" in place of the score and a slow pulse on the dash (none under Reduce Motion). Rows never jump: the chip's size is fixed |
| No forecast | Chip in the no-forecast style (section 4.1) |
| Offline | A single inline row under the top row: wifi-slash symbol, "Offline. Showing saved data.", `footnote`. Chips keep their last values with the stale mark |
| Location denied | Drive times are absent (the row shows locality only). No banner here; the location button explains (section 3.5) |
| Sample data | The sample row above |

**Acceptance.**
1. At the small detent only the grabber and the top row are visible; the Apple Maps mark and Legal link show 10 pt above the sheet.
2. At medium the Next Trip card is fully visible without scrolling on a 402 × 874 screen.
3. With no library, exactly one empty-state view shows and no section header.
4. Every chip whose window is not today has a day word under it, or (compact chips) in the line beside it.
5. Swiping a recent away removes it and it does not come back after relaunch.
6. With `-IterNow 2026-12-07T18:20:00-07:00` and the sample library, the rows read as in wireframe 03: Mesa Arch 7:24 AM 58, Delicate Arch 4:14 PM 31, Goblin Valley 4:20 PM 46, each "tomorrow"; Eastern Sierra Autumn shows "Jan 22, 2027".
7. The sheet reads, top to bottom: the top row, the chips, the Next Trip card, Trips (with New Trip), Saved Places, Recents.
8. With the sample clock the card's three lines read "Tomorrow's drive  7 min · 5.1 mi · leave 8:47 PM", "Tomorrow night  Lodging in Page" and "Light here  Night 6:31 PM · in 11 min" with a compact 38. On a day of several legs the drive line is that day's totals, never its first leg.

**Category symbols.** One SF Symbol per kind, none shared with a light window (`sun.haze`, `sunrise`, `sunset`, `moon.haze`, `moon.stars`) or a status (4.2). A place row shows its `FeatureKind` symbol when it has one, else its `PlaceCategory` symbol.

| `FeatureKind` | Symbol | | `PlaceCategory` | Symbol |
|---|---|---|---|---|
| viewpoint | `binoculars` | | landscape | `mountain.2` (kept) |
| arch | custom `iter.arch` | | desert | custom `iter.butte` (replaces `sun.dust`, which reads as a light symbol) |
| peak | `mountain.2` | | coast | `water.waves` (kept) |
| lake | `water.waves` | | waterfall | `drop` (kept) |
| waterfall | `drop` | | forest | `tree` (kept) |
| beach | `beach.umbrella` | | urban | `building.2` (kept) |
| canyon | custom `iter.canyon` | | architecture | `building.columns` (kept) |
| lighthouse | `light.beacon.max` | | street | `figure.walk` (kept) |
| glacier | `snowflake` | | wildlife | `pawprint` (kept) |
| hot spring | `flame` | | astro | `star` (replaces `sparkles`, which Ask Iter uses) |
| cave, bridge | custom `iter.cave`, `iter.bridge` | | | |
| castle | `building.columns` | | | |

The five custom symbols are template SVGs in the asset catalogue, drawn on the SF Symbols grid at the regular weight. Ask Iter uses `sparkle.magnifyingglass`. A military source is marked with `shield.lefthalf.filled`, as `SourceLine` does today.

### 2.2 Suggestions (typing)

Wireframe: `04-iphone-search-completions`.

Focusing the field raises the sheet to large and shows Cancel in place of the More button. The list replaces Home with a cross-fade.

| Order | Row | Geometry | Content | Source |
|---|---|---|---|---|
| 1 | Ask Iter | 60 high module, corner 14 | `sparkle.magnifyingglass`. "Ask Iter for **mesa** photo spots" (`body`). Second line (`footnote`): the sources that will be asked, "Maps, OpenStreetMap, USGS and Wikipedia" (in sample mode "Sample places"). **Before the first run of a session the line says nothing about Apple Intelligence**, because the model learns that only from a run. After a run that came back basic (`FindModel.isBasicSearch`) the line leads with "Basic search · " until a later run is not basic | `FindModel.suggestions.ask`, `isBasicSearch` |
| 2 | Saved (header `footnote` semibold) | Rows 56 high | Your saved places and trips that match. Each keeps **the place's own window** (not the Results target). Second line: the window's name, start and day word, "Sunrise 7:24 AM tomorrow", "Golden hour 4:14 PM tomorrow" (6.4 names). Compact chip trailing | `FindModel.localMatches` |
| 3 | Completions. Header "Apple Maps" live and "Sample Places" in sample mode (E20) | Rows 52 high | Title with the typed characters in bold (`titleHighlights`), subtitle `subheadline`. A query completion shows a magnifier and "Search Nearby". Rows that repeat a Saved row are left out | `FindModel.completions` |
| 4 | Coordinates | One row | When the text parses as a coordinate or MGRS: "Drop a pin at 38.3895, −109.8686" | existing coordinate parser |

With an empty field the list is Recents, then the category chips as rows. A recent search is the words he typed, never a completion's title (E5).

- Return runs `FindModel.submit()`. Tapping the Ask row runs `askIter()`. Tapping a completion resolves it (one request) and goes to its place card, or to Results for a query completion.
- Mac and iPad: the same rows in the sidebar list under the field. `.searchSuggestions` is not used, so the layout is the same everywhere.

**States.** Completer has not answered yet: rows 1, 2 and 4 show at once; nothing spins. The completer failed, is throttled or there is no network: rows 1, 2 and 4 stay, and one `footnote` line shows under them, word for word from `FindModel.completionNotice.text`: `.unavailable` "Apple Maps suggestions are unavailable right now."; `.offline` "Offline. Suggestions come from your library." The built strings match this spec; the screen prints `text` and writes no copy of its own.

**Acceptance.**
1. After each keystroke, rows 1, 2 and 4 reflect the new text in the next frame (budget P4).
2. Typing "mesa" with the sample completer shows "**Mesa** Arch" with only "Mesa" bold (the sample catalogue has no trailhead entry).
3. With the network off, saved matches still appear and the offline line shows.
4. Esc (Mac) or Cancel (iPhone) restores Home with its scroll position.
5. The field's clear button, or Esc, ends the search whenever Results is anywhere in the sidebar's stack, a card over it included: the results, their pins and the card go together (R10-5).

### 2.3 Results

Wireframe: the sidebar in `09-mac-main-place-card`.

| Part | iPhone | Mac | Content | API |
|---|---|---|---|---|
| Top row | as Home, the field shows the query with a clear button | search field with clear | | |
| Header | 44 high | 28 high | "2 Places" (`headline`), area name (`subheadline`, secondary, shortened at the tail and dropped first when space runs out). Trailing, in this order: **Sort Now** (only while `FindModel.isOrderStale`; below), the Sort menu (`arrow.up.arrow.down`: Best Light, the default; Nearest; Shortest Drive; along a route, its own three, under Results along a route), and Sources (a popover of source rows: name, origin with the shield for a military source, state word, count, reason) | `Menu`; `.popover` |
| Chips | 36 high | 24 high | **Every row is scored on one shared window**, judged at the search area (`FindModel.scoreTarget`; `resolvedScoreTarget` says what it comes to). First, the window chip: its label is the resolved window's name ("Sunrise", "Golden hour"); its menu is Next Light (the default: the next sunrise or golden hour that has not ended), Sunrise, Golden Hour, Morning Blue Hour, Evening Blue Hour, Night, then Each Place's Own. Second, the day chip: its label is the resolved day ("Today", "Tomorrow", then "Sat, Dec 12"); its menu is Next (the default), Today, Tomorrow, Pick a Date…. The menu's checkmark stays on Next Light and Next while `followsClock`; the labels always say what they resolve to. With Each Place's Own the window chip reads "Own Window" and each row's chip carries its own symbol. Then kind filters with counts ("Arch 1"). The row scrolls sideways | `Menu` in `.bordered` capsule; `Toggle` with `.toggleStyle(.button)` |
| Search This Area | iPhone: a floating glass capsule over the map (section 3.5). Mac and iPad: a 26 high row here | | Shown only after the map has moved more than a third of its span away from the searched area; absent while the searched area is on screen | `Button` |
| Rows | 76 high | 64 high | PlaceRow (4.3). Name (`headline`). The figure line by the rule of 6.1 (`subheadline`, secondary), always whole: "38 min drive · 28 mi" for a routed drive, "about 38 min drive" for an estimate. "Arch · 1 source" (`footnote`, secondary, may shorten at the tail), led by the bookmark symbol when the place is saved. While its score is quick (`FindScore.isQuick`) it reads "Quick forecast · Arch", without the source count, which returns when the score is final; a low score's reads "Low confidence · Arch · 1 source". So a dashed chip always has its reason beside it (4.1), and the quick line ends whole. Regular chip trailing; the day word under it when not today | `PlaceRow` |
| Foot | | | Labelled pairs on one aligned column (`footnote`): **Scores for** "Sunrise tomorrow, Tue, Dec 8" (the resolved target; followed by " · GMT−7" when `resolvedScoreTarget.zoneIsEstimate`); **Forecast** "NOAA HRRR · 42 min ago"; **Searched** "5 sources in 2 s" | `Grid` |

- Selecting a row selects its pin; tapping a pin scrolls the list to its row and highlights it (selection fill, never a coral outline).
- While discovery runs, rows arrive as sources answer; the header reads "Searching… 3 of 5 sources".
- **Order.** While `FindModel.sortPhase == .ordering` the rows stand in the engine's order with loading chips, and nothing moves. When every score the sort needs has resolved or failed, or 2 s have passed, the order is set **once**, with `motion/standard`; a row with no score goes last. After that (`.sorted`) a row that arrives is placed by the sort without moving the rows above it, and a score that arrives or changes moves nothing: it sets `isOrderStale`.
- **Sort Now.** While `isOrderStale`, a button shows in the header, leading the Sort menu, so no row moves to make room for it. `Button("Sort Now", systemImage: "arrow.up.arrow.down")`, `.buttonStyle(.bordered)`, `.buttonBorderShape(.capsule)`, `.controlSize(.small)`, label `footnote` semibold [Mac: 11 pt semibold], no tint; about 95 pt wide [80], with a 44 pt high touch area on iOS. It fades in over `motion/quick`. Tapping it calls `FindModel.sortNow()`: the rows move to their places with `motion/standard`, the selected row stays selected and is scrolled into view if it left, and the button leaves. It also leaves when the order comes to agree again, and when a sort is chosen from the menu. It never shows during `.ordering`. VoiceOver: "Sort now. Scores have changed since the list was ordered.", announced once when it appears.
- **Results along a route** (phase 3, Q; W6, W-RULINGS.md). A row's figure line is the detour alone, what the stop adds to the drive, as 6.1 defines it (A stop added into a drive; R17-3): routed, "9 min more · 3.9 mi more" (A→B 105.3 mi in 112 min; A→X 48.2 mi in 51 min and X→B 61.0 mi in 70 min: 121 − 112 = 9 min, 109.2 − 105.3 = 3.9 mi; the brief's worked vector), no "about" (a routed figure is measured, 6.1), the miles in tenths worked from the legs' shown tenths and the minutes from shown minutes, "On the way" for zero or less, never "0 min"; estimated, "about 7 min more" with no distance (6.1). The straight-line distance from the route appears only in the place card's facts, labelled "straight line from the route". Opened by Find Fuel Stops (2.5), the area is the stretch, "Along the route from Libby to Spokane", with only the Fuel (or EV Chargers) chip on (R20-v). The Sort menu along a route offers **Least Detour** (the default), **Route Order** and **Best Light** (R17-10), with these ties (R18-2): Least Detour by the row's shown minutes, then the detour's own seconds (the split's, or the routed drives' once they have answered), then position along the route, then name; Route Order by position along the route, then shown minutes, then name; Best Light by the light score, highest first, rows with no score last as in Find, ties in Least Detour's order; an "On the way" row sorts by the minutes computed, zero or less. Names compare after folding case, accents and punctuation, and equal names fall to the row's id, so the order is always total; a score that is not a finite number counts as no score. A row whose drive is gone, or a Viewpoints or Photo Spots row with no light window that day, keeps what the split adds and states no clock time. An unknown straight-line distance shows "–" and is spoken "no data, straight line from the route"; a whole distance is spoken grouped, "1,050 miles" (R19-4). The order is set once after the bounded wait, and a routed detour that arrives later sets Sort Now and moves no row.
- When the target follows the clock and a window ends, the chips' labels change by themselves, every row's chip returns to loading, and the order is set again by the same bounded wait.

**States.**

| State | What shows |
|---|---|
| Searching, nothing yet | Header with progress; three placeholder rows (`redacted(reason: .placeholder)`) |
| No results | `ContentUnavailableView.search(text:)` plus two buttons: Search This Area, Ask Iter |
| A source is down | Rows from the others; Sources shows a warning symbol; the foot adds "OpenStreetMap did not answer." |
| All sources failed | `ContentUnavailableView`: "Search could not reach its sources", Try Again |
| Offline | Saved matches only, under the offline row |
| Drive time pending, failed, or an estimate | The figure line by 6.1: "about 25 min drive", never a distance and never "0 min". With no location, no figure line |
| A place whose time zone is an estimate | The chip's caption carries the offset the time is shown in: "tomorrow · GMT−7" (4.1). Opening the place looks its zone up; when that lands the time and caption are redrawn in the place's own zone, in place |

**Acceptance.**
1. Return puts pins on the map and rows in the list in the same frame as the first results; the camera frames all results clear of the panel and controls. Every row's chip shows the same window symbol and day as the two chips above the list.
2. Changing the day chip to Tomorrow changes every chip's time, score and day word, and the foot line.
8. Rows do not change order while their chips are loading; the order is set once, at most 2 s after the rows arrive.
9. A score that arrives after the order is set moves no row, and Sort Now appears in the header without moving any row. Tapping it reorders the list and removes it.
10. A row whose drive is an estimate, pending or failed reads "about N min drive" with no distance; no row ever reads "0 min".
11. A row whose zone is an estimate shows "GMT" and its offset in the chip's caption, and loses it when the lookup lands.
3. Tapping a pin highlights its row and scrolls it into view.
4. Clearing the field returns to Home; the pins of unsaved results leave the map.
5. A result with low confidence shows the dashed chip, its pin shows the same dashed outline, and its third line begins "Low confidence". A result whose score is a quick forecast shows the same dash, and its third line reads "Quick forecast · Arch", whole.
7. On a 375 pt and a 402 pt phone no result row has more than three text lines, and its figure line is whole.
6. With the sample clock, "viewpoints near Canyonlands" from Moab gives two rows as in wireframe 09: Mesa Arch, "38 min drive · 28 mi", "Arch · 1 source" with the bookmark, 7:24 AM, 58; and Dead Horse Point, "22 min drive · 16 mi", "Viewpoint · 1 source", 7:23 AM, 55.

### 2.4 Place card

Wireframes: `05-iphone-place-card`; Mac: the card in `09-mac-main-place-card`.

One view, `PlaceCardView`, in three containers: the iPhone sheet (pushed), the iPad sidebar (pushed), the Mac floating card (or docked). It replaces both the old Find place card and the old Conditions page. It is the card of any place and of any stop, in one of two orders:

- **A photo spot** (a place whose kind or category is a photo kind, and a stop of kind Photo) keeps the modules below in their order.
- **A road place** (fuel, food, lodging, rest, parking, any Apple Maps point of interest not of a photo kind, and a stop of kind Sight, Food, Fuel, Rest, Waypoint or Lodging) shows: 1 Header; 2 Actions; 2a This stop and 2b Stay when opened from a trip; **Light here**, one compact module (4.6), at the stop's planned arrival when opened from a trip, else now; **More from Apple Maps**, a row that opens the system place card (2.8), where ratings and hours live; 9 Worth knowing; 10 Look; one **Light and Sky** disclosure, closed, holding modules 3, 3a, 4, 6, 7, 5 and 8 in the photo order; 11 Why this place; 12 Sources. Its Light here figures are module 3's for the same place, day and window.

**Chrome.**
- A card in any stacked presentation (the iPhone sheet, the iPad sidebar, the iPad inspector, the Mac sidebar when the card is docked, the Mac inspector): the system navigation bar, or the Panel's own bar where the shell asks for it (`showsBars`), and both draw the same. Leading: the system Back, which steps back exactly one level, to the list the card was opened from, at the scroll position it had (acceptance 5), and keeps the edge swipe. Trailing: Share (`ShareLink`). **No Close**: it did what Back does, and two controls for one action is one too many. Owner decision O30 records it. The Panel's iPhone references show the card as the phone shows it: without the Panel's own bar, which the phone does not use. The inline title is the place name, hidden while the large name is on screen (`toolbarTitleDisplayMode(.inline)`).
- Mac floating card: Share and Close as two 28 pt plain circular buttons at the card's top-trailing corner (fills, not glass: they sit on the card's glass), and **no Back**. Esc closes. It is the only card with a Close, because it is in no stack to go back in; Close steps back one level, to the list it was opened from. While cards float it is one slot: another place replaces it (R10-4). (The trip's root page in an inspector has the same Close, for the same reason: 2.5, R10-3.)
- Small detent (iPhone): the title bar plus one line: compact chip, then "Sunrise 7:24 AM tomorrow · in 13 h" (`subheadline`).

**Body.** The module numbers are names, used throughout this spec; **a photo spot's order on screen is 1, 2 (2a, 2b), 3 (3a), 4, 6, 7, 5, 8, 9, 10, 11, 12**: the answer, the week, then the sky that explains the score (6, 7), then sun and moon. iPhone sizes, Mac in brackets. Every height is a **minimum**: a module is as tall as its content plus 16 [12] pt of padding on all four sides, and it grows with the text size. Nothing in a module is positioned from its bottom edge.

| # | Module | Geometry | Content and type | Data |
|---|---|---|---|---|
| 1 | Header | large chip at the top-trailing corner; the name beside it, centred on the chip's height; then two full-width lines | Name (`title` bold, serif; Mac `title2`), wrapping to two lines beside the chip (with the 12-hour large chip, 170 wide, the name column is 188 pt on a 402 pt phone and 161 on a 375); a name that needs a third line puts the chip under it instead, as at `accessibility1`. Locality (`subheadline`, secondary), full width. Facts (`footnote`): kind or category, drive, road distance, then one word from 6.3: "Arch · 38 min drive · 28 mi · Single source" when opened from results (the result's verification), "Desert · 38 min drive · 28 mi · Saved" when opened from the library; the drive part follows 6.1, so with an estimate these read "Arch · about 38 min drive · Single source" and "Desert · about 38 min drive · Saved". With an estimated zone the caption under the chip reads "tomorrow · GMT−7" until the lookup lands (4.1). Under the chip, trailing: the day word (`caption`) | `PlaceCard`, `FindScore` (E6), E18 |
| 2 | Actions | tiles 56 [44] high, 8 apart, corner 12 [8] | Add to Trip (the one prominent action), Save or Saved, Directions, More. Symbol over word. **Four across on a 375 pt and a 402 pt phone at the default text size.** Metrics, layout rule and fallbacks: ActionTile, 4.6. More: Share, Edit, Move Pin, Look Around, Copy Coordinates, More from Apple Maps, Delete | `Button` with `ActionTileStyle` (4.6), not the system bordered style; `ViewThatFits`; `Menu`. Add to Trip opens a menu of trips and days, with New Trip… last |
| 3 | Next light | at least 184 [142] high, corner 16 [12]; 22 [16] more with the terrain line | Overline: the window's name and "in" ("Sunrise in", "Golden hour in") and, trailing, "tomorrow, Tue, Dec 8" (`footnote` semibold). **Display: "13 h 04 min"** (`display`), counting to the window's start. Trailing: "7:24 AM" (`timeLarge`), the window's start. Status: confidence bars, "58 Good · High confidence"; while the score is provisional, "Quick forecast" in place of the confidence word ("58 Good · Quick forecast"), never "High confidence" beside a dashed chip, and the bars at level none (all three drawn empty, in the same slot, so nothing moves when the full forecast lands); trailing, when the light ends: "golden until 8:05 AM" for a sunrise window, "until sunset 4:56 PM" for golden hour, and with terrain "direct light until 4:46 PM" (`footnote`; on its own line in a narrow panel). **Terrain line**, only when the skyline changes the window (`WindowDetail.terrainLostSeconds`): `mountain.2`, then in `footnote`, primary colour, "Sun clears the ridge at 7:32 AM, 8 min after sunrise" (a morning window: the effective start) or "Sun goes behind the ridge at 4:46 PM, 10 min before sunset" (an evening window: the effective end). The minutes are the difference of the two clock times as displayed (6.1), the same figure a stop's terrain line gives, so Thursday's card reads "Sun clears the ridge at 7:34 AM, 9 min after sunrise" (7:25 AM to 7:34 AM). It may wrap to two lines. Light bar for that day with the window outlined; the now tick only when the day is today; the bar is not changed for terrain (eight minutes is under 2 pt of it). Foot: the source line "NOAA HRRR · run 5:00 PM · 42 min ago", and trailing **Why 58** with a chevron, which opens module 3a. The foot is **one line in every state** and never wraps, so the module is the same height quick and final (States) | `ConditionsModel.headline`, `windows` (`effectiveSpan`, `terrainLostSeconds`), `timeline`, `freshness` (E16) |
| 3a | Why 58 | a disclosure under module 3 on iPhone and iPad; a popover from the link on Mac. Rows 44 [28] high | Title "Why 58", then one caption line (`footnote`, secondary) that says what the values measure: "Averages over the window, 7:24 AM to 8:05 AM", the scored window's own start and end as displayed. One `FactorRow` per contributor, in the engine's order: name, the measured value, a bar left or right of a centre line, and the signed points ("High and mid cloud · 45% · +23", "Low cloud · 50% · −20", "Ridge on the horizon · −6", "Rain chance · 17% · −3", "Haze · +2", "Visibility · 11 mi · +2"). The values are means over the window, each forecast hour weighted by its overlap (`LightEngine.aggregate`), so they can differ from module 6, which shows one hour: here visibility 11 mi (18.48 km) and low cloud 50%, against 12 mi and 49% at 7:00 AM. Both stand. Under them, each note in words ("The ridge delays direct light by 8 min", the terrain line's figure) and each confidence cause ("No light-pollution source", "No seeing source" on a night window). Foot: the source line for each field that fed a row. The rows are the engine's contributors; they are not presented as a sum | `WindowDetail.contributors`, `notes`, `causes`, `freshness`; the kept `FactorRow` |
| 4 | Light this week | about 288 high on a phone, the legend under the grid; at least 160 on Mac | Three windows (Sunrise, Golden hour, Night) by seven days, starting on the first day whose sunrise or sunset window has not ended in the place's zone (E15). **iPhone and iPad sidebar:** seven equal columns across the module; each window's label (symbol and word, `footnote`) on its own line 4 pt above its seven tiles, 12 pt below the row before it; every cell a 44 × 44 pt target around a 28 pt high tile. **Mac:** an 88 pt label column (26 with symbols alone in a narrow panel) and a 28 pt row pitch. The legend, "Dashed: low confidence or quick forecast", sits under the grid on phones and in the iPad sidebar, and in the title row at the trailing edge on the Mac card (under the grid in a narrow panel). Today's or the selected cell has an ink outline; a cell is dashed when its score has low confidence or comes from a quick forecast (`WeekCell.isProvisional`). Tapping a cell selects that day and window for modules 3, 5 and 6 and for the map's light direction. Detail: WeekGrid, 4.6 | `ConditionsModel.week` (E15) |
| 5 | Sun and moon | at least 138 [104] high | "On Map" switch (draws light direction, section 3.4). Rows: Sunrise 7:24 AM · 119° ESE; Sunset 4:58 PM · 241° WSW; Moon 0%, new · rises 7:23 AM · 125° SE. At night adds Milky Way core: best 2:10 to 4:40 AM, 172° S. These are the events themselves; module 3 gives the window (6.4) | `ConditionsModel.compassDay`, `compass` |
| 6 | Sky at the window | at least 198 [154] high | Title "Sky at Sunrise · 7:00 AM tomorrow" (the day word follows the time, 6.1). Then **the summary**: one or two short sentences in `subheadline`, built on the device from the two strongest contributors and the notes ("High cloud should catch colour. Low cloud may block the horizon."). When Apple Intelligence writes it instead, a line under it says "Written on this device by Apple Intelligence". Left: High, Mid, Low cloud as bars with percentages. Right: Visibility, Wind (speed, direction; gust in VoiceOver and at large), Rain, Temperature. Foot: the source line, and "MET Norway agrees" or "MET Norway differs by 30% cloud" | `ConditionsModel.hours` at the window, `windows`, `comparison`, `freshness` |
| 7 | Hour by hour | at least 96 high, horizontal scroll | One column per hour for the selected day: time, cloud glyph, temperature, wind; the windows shaded | `hours` |
| 8 | Now | shown when an observation under 90 min old exists | "Now at Canyonlands Field (KCNY) · 24 mi · 18 min ago": live score beside the forecast score, cloud, visibility, wind. When the station is military: the shield and the engine's origin label, "Hill AFB (KHIF) · Military airfield, via NOAA Aviation Weather Center" | `observation` (`isMilitary`, `originLabel`), `live` |
| 9 | Worth knowing | rows at least 44 [28] high | Drive from here by 6.1: "38 min · 28 mi · Typical traffic", or "about 38 min · straight-line estimate". Time zone, only when it is an estimate: "Shown in GMT−7 · estimated from longitude". Elevation. Coordinates (decimal and MGRS, tap to copy) and magnetic declination, each with its origin: "MGRS · military-origin standard, computed on device", "World Magnetic Model (NGA and UK DGC) · computed on device". Horizon, for each golden window the skyline changes: "Sunrise: the ridge delays direct light until 7:32 AM" ; "Golden hour: the ridge ends direct light at 4:45 PM". Walk in. Smoke, aurora and alerts when present. Your notes | `PlaceCard.drive`, `Place.elevationMeters`, `horizon`, `smoke`, `aurora`, `alerts`, `SourceOrigin.label` |
| 10 | Look | 200 high, corner concentric with the card | Look Around preview when a scene exists, else a licensed photo, else nothing. Tap opens the viewer (section 2.9) | `LookAroundAvailability`, `PlaceCard.photo` |
| 11 | Why this place | | The reason line, with "Written on this device by Apple Intelligence" when the model wrote it. Citations as links | `PlaceCard.why`, `citations` |
| 12 | Sources | | **One row per distinct source**, never one line per figure or feed: its source line (6.1: name, run time, age) and under it what it supplies, the labels of its figures joined ("Cloud layers, rain, wind, temperature"). Rows grouped Military, Government, Open data, On device, in `SourceTier` order (6.5); a warning symbol on a stale row; attribution text. A sample run is one row, "Sample data · run 6:00 PM · just now", over everything it supplies | `freshness` (E16), `attributions` |

**Narrow panel** (under 300 pt of content width: the docked Mac card, Slide Over): the action tiles go two by two, by the ActionTile rule; in module 3 "golden until" drops to its own line and the light bar keeps only its sunrise and sunset labels; module 4 labels its rows with symbols alone. Wireframe 14.

A stop opened from a trip shows the same card with a module 2a after 2: **This stop**. Its facts line names the trip and day and gives the **three distances**, in tenths inside a trip (6.1): "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls" (from the previous stop, driven that day up to this stop, from the trip's start). A **Fuel** stop's 2a opens with **Price here**: an InlineValueField labelled with the vehicle's grade ("Regular, per gallon"), captioned "Prices every leg from here to your next priced fuel stop" or, once typed, "Entered Jun 11 · used on 2 legs", with a Clear button. It is where the price on the pump goes, one tap from the stop, which answers "Hard to find the manually add gas price once the trip is setup." Nothing on the card says or implies that Apple's place card has a price. Then: **Kind**, a menu (a stop's stored road role yields to its kind, so a kind changed in the trip never leaves a lodging showing Fuel with Price here): Photo (`camera`), Sight (`ticket`), Food (`fork.knife`), Fuel (`fuelpump`), Charge (`ev.charger`), Rest (`cup.and.saucer`), Waypoint (`smallcircle.filled.circle`), Lodging (`bed.double`); a change of kind sets the default dwell when the dwell still equals the old kind's (Sight 60 min, Food 45, Fuel 15, Charge 30 and not locked, Rest 15, Waypoint 0 and locked, Photo by its window, Lodging overnight). **Fuel and Charge** are the two refill roles (R15-4): the range check counts the role that refills the trip's vehicle (Fuel for gas, diesel and a plug-in hybrid; Charge for an electric vehicle), through one function; **a stop of the other role** (Fuel on an electric trip, Charge on a trip whose vehicle takes fuel) is an ordinary stop to the check and says so in one line, "Does not count as a refill for this trip's vehicle", under Kind and in the Add confirmation; no other kind shows the line. Both read the one string `CostsText.notARefill` (`IterCosts`; R17-2). Price here shows only at a Fuel stop of a trip that is not electric; on a trip with no vehicle it is offered there too, labelled per gallon with no grade (R18-14), and Go's Fuel module follows the same rule (7.1, R19-5). **A stop that becomes Charge holds no typed price**, whatever its earlier role, and one Undo restores its role, dwell and price together; a stop changed from Fuel to another role and back (Fuel, Rest, Fuel) keeps its price. **A typed price prices legs only while the stop's role is Fuel** and Fuel refills the trip's vehicle: kept under another role it is neither shown nor read, and the legs after the stop are priced as if nothing were typed there; back to Fuel, they are priced from it again, its "Entered …" date unchanged. The EV Chargers chip gives the Charge role, the Fuel chip the Fuel role, and the spine's plate shows the kind's symbol (4.4). **Skip this stop**, a `Toggle`: the stop stays on the timeline, greyed, with no number and no times, and its legs are bridged (E25 g). The window picker (Photo only), set-up minutes, walk-in minutes, dwell or shoot-until, note. Its first action tile reads **Remove** in place of Add to Trip ("Remove from Trip" is 104 pt wide and would never fit a tile; the module above it says which trip); the Save tile saves the stop's place.

A lodging stop adds module **2b, Stay**, after 2a: **Nights** (a stepper, 1 to 30) and the dates they cover ("Sat, Jun 12 → Sun, Jun 13 · 1 night", derived), with, when some nights fall after the trip, "2 of 3 nights in this trip" (2.5, Nights; 2.12's worked example); **Total price** (a currency field, two decimals) with its nights beside it: "$189.00 per night" when the total divides evenly by the nights, else the total with its nights, "$500.00 for 3 nights" (never a rounded per-night figure; each Day pane shows its own night's exact share, 2.5); **Confirmation**; **Booking link**, with an **Open** control spoken "Open booking link" (R20-j); **Notes**; **More from Apple Maps** (the system place card through `stayMapItemID`, which shows the address, phone number, ratings and hours: none of them is Iter's data or stored, 1.7); **Find a Place to Stay** (phase 3); **Remove Booking**, which removes the total, the confirmation, the link and the notes and **keeps Nights**: the nights are how long he stays there, and a stay exists without a booking (R18-13). Over the trip's nightly budget a warning StatusLabel states the amount for the whole stay, exact (the total less the budget times the nights): "Over your $200.00 a night budget by $12.00" for one night at $212.00; "Over your $200.00 a night budget by $36.00 for 3 nights" for 3 nights at $636.00 (the amount is for the whole stay, so it says so). The stay is the stop's place; choosing another place moves the lodging stop (Use This Place, phase 3).

**States.**

| State | What shows |
|---|---|
| Loading | Header and actions at once (they need no network). Modules 3 to 8 as placeholders of their final height. Nothing shifts when data lands |
| Quick forecast | Module 3's foot, on its one line in place of the source line: "Quick forecast from MET Norway"; "· NOAA loading…" is appended only when it fits on the line and once the model names the sources still loading (phase 2). In a sample run: "Quick forecast · Sample data". Never a second line: the module is the same height quick and final, and nothing below it moves when the full forecast lands. The status beside the chip says "Quick forecast" in place of the confidence word, and the confidence bars are at level none (4.6); the chip and every week cell whose score is quick carry the dash until the full forecast replaces it |
| Stale | Chip with the clock mark; foot "Stale, as of 6:29 AM"; a Refresh button in the foot |
| Offline | Offline row under the header; modules show last good values with ages; module 8 hidden |
| Out of coverage, or no forecast | Module 3 keeps the time and the light bar (computed on the device) and replaces the score with "No forecast for this place" and the reason; modules 6 to 8 hidden; sun and moon still work |
| Past day | "This day has passed" and a Today button |
| Location denied | Module 9's drive row reads "Turn on Location to see the drive from here", opening Settings |
| Own spot | Header shows coordinates as the locality; More has Move Pin and Delete |
| A stop whose place has left the library | The stop's page shows the not-found state, `ContentUnavailableView` "This place is no longer in your library", never the previous card's content (R14-7) |

**Acceptance.**
1. With the network off and no cache, the header, actions, sun and moon and light bar still render with correct times.
2. The countdown in module 3 and the chip's time name the same window; the day word appears whenever the window is not today.
3. Tapping Wed 9 in the Golden hour row of module 4 changes modules 3, 5 and 6 to Wednesday's golden hour and redraws the light direction on the map; the map does not move.
4. Each module has at most one display-size number (T4). The card as a whole has two, in two modules: the header's large chip and module 3's countdown.
5. Back (Close on the Mac's floating card) returns to the list at the scroll position it had.
6. At `accessibility1` the large chip moves under the name. The action tiles are four across at the default text size on 375 and 402 pt phones, two by two from `xxLarge`, and one column of full-width rows from `accessibility3`. At AX5 no text is clipped and no module has a fixed height.
7. "Why 58" lists the engine's contributors with their signed points, and every row names its source.
8. With the sample clock the card for Mesa Arch reads as in wireframe 05: 7:24 AM, 58, "13 h 04 min"; the week grid starts Tue 8 with 58, 81, 82, 75, 27, 82, 83 for sunrise; "Sky at Sunrise · 7:00 AM tomorrow" reads high cloud 44%, low cloud 49%, visibility 12 mi; Why 58, under "Averages over the window, 7:24 AM to 8:05 AM", reads low cloud 50% and visibility 11 mi.
9. On a 402 × 874 phone at the large detent the header, the actions, Next light and the whole week grid are on the first screen. The card is about 2,300 pt long in all (EST), a little over three screens.
10. A road place (a fuel stop opened from a trip) shows, in order: Header, Actions, This stop, Light here at its planned arrival, More from Apple Maps, Worth knowing, Look, the closed Light and Sky disclosure, Why this place, Sources. Its Light here figures equal module 3's for the same place, day and window.
11. A lodging stop shows Stay after This stop; at $189.00 for 1 night and a $200 budget no budget line shows; at $212.00 it reads "Over your $200.00 a night budget by $12.00"; at $500.00 for 3 nights the price reads "$500.00 for 3 nights" and no budget line shows ($500.00 is under 3 × $200.00). No address or phone field exists.
12. Turning on Skip this stop greys the stop on the timeline with no number and no times, bridges its legs, and changes the day's and the trip's figures in the same frame; Undo restores them.

### 2.5 Trip

Wireframes: `06-iphone-trip-day-timeline`, `10-mac-trip-inspector`, `11-ipad-trip` (Canyon Country: no vehicle and no prices, as sample mode has none), `15-iphone-trip-road-day` (the Montana sample: the Costs bar, the Day pane and the drive rows with figures).

| Part | iPhone [Mac] | Content and type | API |
|---|---|---|---|
| Bar | system bar in the panel; on Mac and iPad the inspector's top | Back (iPhone, and wherever the trip is not the inspector's root). **Close only in the inspector presentation** (R14-7): on the Mac and iPad the trip's **root page** in the inspector shows **Close** at the leading edge, where a pushed level shows Back: the floating card's xmark control (2.4 chrome), the same size and tap target; a pushed level in the inspector (a stop, Summary, Garage) shows Back and no Close; never both (R10-3). Close removes the trip from the path, the map and the title, and the inspector closes. Share menu (Share Trip…, Send to iPhone on Mac, Export…). More: Trip Settings…, Duplicate, Move to Folder, Delete (Trip Settings absorbs Rename, Change Dates and Set Start Place, 2.13) | `ShareLink`, `Menu` |
| Header | name line 44 [30] high, then the facts | Name (`title` bold serif [`title2`]). Trailing, in this order: **Trip Settings**, a `.bordered` capsule with `slider.horizontal.3` and the words, never the symbol alone; **Start Trip**, prominent, when the trip's first day is today or tomorrow, on every platform (112 × 44 on iOS; the Mac's large control size in the inspector; it stays the one tinted control, G9; Go runs on the Mac's map as on the iPhone's, L10). The name is never shortened to make room for a button: while Start Trip shows, Trip Settings moves to the start of the readiness line's row as a labelled button (44 pt on iOS), and the name line is measured at 375 and 402 pt with the longest sample name ("Eastern Sierra Autumn"). Under the name, labelled pairs (4.6) on four equal columns: **Dates** "Dec 8 – 11"; **Days** "4 · 3 nights" (the trip's nights: Nights, below); **Driving** "9 h 55 min"; **Distance** "432.7 mi", the sum of the days' distances (6.1), with no "about": the readiness line's "drives estimated" carries the estimate for Distance and Driving alike. Tapping Days pushes Summary (2.12) | `Button`, `.borderedProminent`; `Grid` |
| Costs bar | a hairline, then FactPairs on three equal columns, at least 52 [40] high, then the Gas price line | **Fuel** "$48.64", caption the gallons, "15.7 gal" (an electric vehicle: "125.3 kWh"); **Lodging** "$189.00", the sum of the counted nights' shares, caption the counted nights that have a stay ("1 night", "2 nights · 1 unpriced"; Nights, below), absent when the trip has no stay; its two numbers are one unit, nights: a night is unpriced when any stay covering it has no price, so "unpriced" never exceeds "nights" (R13-10); **Total** "$237.64", Fuel + Lodging as shown, caption empty or "drives estimated". Then, full width, the **Gas price** line (6.6, R7-2): the label (`caption`), then (`footnote`, secondary) the one source that prices every priced leg, "EIA Rocky Mountain average, week of Jun 7" or "Your price, entered Jun 11", or, where the legs have several, **"Gas prices"** and their count, "2 sources", which opens Summary; and trailing, **Your price**, an InlineValueField (4.6; empty, its prompt "Add"), with a `.bordered` **Use Averages** beside it once set; on a phone the field wraps under the sources. An electric vehicle: "Your price" "$0.160" "per kWh" only. At the bar's foot, in every state (no vehicle and electric included), one full-width row, one line: **"Summary"** with a trailing chevron, the kit's row height (44 [28]), its whole width the target, read by VoiceOver as the button "Summary" (R12-2); it and the "Gas prices" line each carry the hint "Opens Summary" (R20-g). It is the marked way into Summary; tapping Fuel, Lodging or Total, or the header's Days, is a shortcut to the same level. The price edits in place, one tap to focus. **While the Your price field has focus and at least one leg is priced by a regional average**, a caption under the field reads "Replaces the regional average on 4 legs" ("on 1 leg"), the count being the legs a typed price would take over (6.6 order 2), shown on focus before he types; none when no leg is on an average (R12-4). The caption is drawn only while the field has focus, and nothing is reserved for it at rest: the row grows by one line and only what lies under it moves, with the kit's standard animation and none under Reduce Motion; while focused, the caption is the field's spoken hint (R13-3). Pricing one stretch is a Fuel stop's Price here. States: no vehicle: Fuel "–" with a `.bordered` **Choose Vehicle** button as its caption (it opens the trip's vehicle chooser, 2.12), and Total = Lodging, captioned **"lodging only"** (spoken with the total), so the two dashes can be told apart (each Day pane's Day total likewise its Lodging, so Summary's days add up to its totals row); partly priced keeps Total "–" (R14-10); a leg with no price: Fuel and Total "–", Fuel's caption "15.7 gal · 4 of 5 legs priced", and the leg's drive row carries **Add Price**; no stay priced: Lodging "–"; a drive loading: Fuel and Total "–" (L5); an empty trip: no bar. The sample trip (no vehicle, no prices): Fuel "–" with Choose Vehicle, Lodging "–" with "2 nights · 2 unpriced", Total "–", and no Gas price line, because it has no price. A trip with no vehicle and a typed price, his own or a Fuel stop's, has the Gas price line naming it ("Libby, entered Jun 11"); the figures appear when he chooses a vehicle (R18-14) | FactPairs; `InlineValueField` |
| Readiness line | at least 20 [16] high | One status: "Forecasts for all 9 stops" (check), or "2 stops waiting for a forecast", or "Offline pack built 5:55 PM" / "Offline pack could not be built" (warning). It ends " · drives estimated" when any leg of the trip is an estimate (6.1). In sample mode it leads with the flask and "Sample data", so the sample reads "Sample data · forecasts for all 9 stops · drives estimated" | `conditionsProgress`, `BuildPackState` |
| Day strip | cells at least 56 [44] high, equal width, 8 apart (6 apart while cells would otherwise be under 84 wide); a cell is never under 81 wide, and the strip scrolls sideways when the days do not fit at that width; the selected day is always in view (scrolled to on open, on a change of day and at every text size) | "Thu 10" (`subheadline` semibold), "2 stops" (`caption`), and the day's best score in a 20 [16] pt ramp dot at the bottom trailing corner, inset 6; the cell's text starts 8 from its leading edge, and the count and the dot are never closer than 4 pt. From `accessibility1` the dot is replaced by the score as text on a third line ("best 82"). A warning symbol replaces the dot when the day has a conflict. Selected: card fill and a 1.5 pt ink outline | `ScrollView(.horizontal)`; `Button` |
| Day pane | title 24 [18] high, the route line, two rows of pairs, the flags | Replaces the day title. **Title** "Day 3 · Thu, Dec 10" (`headline`); trailing, from phase 3 (E9), **Open Day in Maps** (`.bordered`, `map` and the words), which opens Apple Maps with the day's stops in order ("Part 1", "Part 2" over 15 points); no button before phase 3. **Route line** (`subheadline`, secondary): where the day leaves from (the night's lodging, the previous day's last stop, or the start place) to its last stop, "Lodging in Moab → Delicate Arch". An evening-before drive belongs to the day it is driven on: its Leave row is that day's, that day's Arrive is its arrival and the route line ends at its destination; the next day's route line leaves from that destination (R20-y). **Pairs**, two rows of four equal columns (FactPairs): **Leave**, the day's first Leave row's time, "6:08 AM"; **Arrive**, the timeline's time at the day's last stop: its Park row, "2:54 PM", or a flexible stop's forward-timed arrival, which is "about" (4.4, D3) and so labels the pair **Arrive about**, as the Next Trip card's overline reads "Leave in about"; **Driving** "1 h 35 min"; **Distance** "68.8 mi", the sum of the day's legs; **Stops** "2" ("3" with "1 skipped" as its caption); **Fuel** "$26.02" with "8.4 gal" as its caption ("8.4 gal · 2 of 3 legs priced" and Fuel "–" when a leg has no price); **Lodging**, the share of the day's night in the stay that covers it (Nights, below), the last day included; "–" when no stay covers it; **Day total**, Fuel + Lodging as shown. Leave and Arrive carry the zone's abbreviation when it differs from the device's (6.1), "12:18 PM PDT"; where that does not fit its column, the zone moves under the time. Unknown is "–". Under the pairs, full width, a **Gas price** line only when the trip's priced legs have more than one source (6.6, R7-2): the day's one source, "Gas price  EIA Rocky Mountain average, week of Jun 7", or, when the day's own legs differ, "Gas prices  2 sources" (each of its drive rows then names its own). With one source for the whole trip the Day pane has no gas line: the Costs bar names it. Editing is in the Costs bar and on Fuel stops. **Flags** under the pairs, StatusLabels (4.2). **A flag states the times that conflict, each taken from the schedule, and never a cause the flag does not guarantee** (R10-10). Dangers first, then the warnings in the order of the day: **Does not fit** (danger); **No rest** (danger, `noRest`) with one line under it (`footnote`, secondary) naming the time the previous stop freed you and the time it conflicts with: "Arrives 9:00 AM, after the 8:00 AM day start" when the opener left when the previous stop freed you, "Arrives 9:00 AM, after the 8:34 AM leave-by" when it was timed back; the verb is "Leaves" when that time is the previous stop's own departure and not an arrival; a time on another date takes 6.1's Time inside a day; **Leaves before 8:00 AM** (warning, `beforeDayStart`; the setting's time; the exact leave-by is on the Leave row, "Leave by 5:40 AM, before your 8:00 AM day start"); **Over 8 h of driving** (warning, `overDrivingLimit`; the limit's figure); **No fuel stop for 312.4 mi · range about 290 mi** (warning, on the day in which the range runs out, with the fuel range check on: 6.7; with an estimated drive in the stretch, "No fuel stop for at least 312 mi · range about 290 mi" when the bound alone exceeds the range, else the day's note reads "Drives estimated · fuel range not checked"; on an electric vehicle, "No charging stop for …" (R15-4); under either form of the warning, and not under the note "Drives estimated · fuel range not checked", a worded button, **Find Fuel Stops** (**Find Charging Stops** on an electric vehicle; a plug-in hybrid takes Find Fuel Stops), from phase 3 with the find-stops screens: it opens Results along the stretch, from its first stop (or the trip's start place) to the stop that ends the drive on which the range runs out, with only the Fuel (or EV Chargers) chip on, its area "Along the route from Libby to Spokane", spoken the same; nothing is added until he picks; it stands or falls with the range check (O44; R20-v)); **Arrives after 10:00 PM** (warning, `pastLatestArrival`; the setting's time); **No place to stay** with a **Find a Place to Stay** button from phase 3 (warning; on a night with no stay: Nights, below); then "Drives estimated" in secondary text with no symbol. Where both `noRest` and `beforeDayStart` hold, the pane reads No rest with its line, then Leaves before 8:00 AM. **A day's flags travel as values** (`DayPaneFlag`: a kind and its figures, an instant, a duration, a distance, with its role danger, warning or note), never as composed words; the Day pane composes the words with its one time formatter, the one it uses for Leave and Arrive, in the view's locale, so a 24-hour clock cannot disagree with itself. **One function orders every flag of a day**, the schedule's, the cost model's and the fuel range warnings alike (`DayPaneFlag.ordered`, called once through `forDay`, the range warnings inside the call), in this paragraph's order; the pane appends nothing (R14-2). **"Does not fit"** shows at most once per day, with no figure; the stop's own row says which stop and by how much. For an evening-before drive it shows on the pane of the day that makes the drive, where its Leave row is, as Arrives after does, and not on the day it drives into (R20-x). **"Drives estimated"** is a note. **A setting's time** ("Leaves before 8:00 AM", "Arrives after 10:00 PM") is printed as set, with no zone abbreviation, because a setting is a wall time; the scheduler compares it on the clock of the place where the leaving or the arriving happens: on a Mountain trip with a 10:00 PM latest arrival, a Pacific arrival at 9:30 PM PDT raises nothing and one at 10:15 PM PDT raises the flag, and the day start likewise. **Two fuel range warnings on one day** are two lines, in trip order, never merged. Thursday in the sample: Stops 2, Fuel, Lodging and Day total "–", flags No place to stay and Drives estimated | FactPairs, `StatusLabel` |
| Light bar | 12 [10] high, full width, then the Moon caption | A day with no Photo stop has neither: the bar marks stop windows and the pane holds the trip's figures. The day's light; this day's stop windows outlined. Under the bar's labels, trailing, the day's Moon, "Moon 4%" (`caption`, secondary; E17), which was a pair of the day title. Each label under it is the event **at the stop whose window it marks**: the sunrise label is the first light stop's sunrise ("7:25 AM", Mesa Arch) and the sunset label the last light stop's sunset ("4:56 PM", Delicate Arch), so the bar never disagrees with the row beneath it. Between them "12 AM", "12 PM", "12 AM" | `LightBar` (section 4.5), E7 |
| Edit (iPhone) | one caption-height line above the timeline; it adds 18.3 pt; compact width only | Trailing **Edit**, **Done** while editing; shown when the trip has two or more stops. Edit mode shows the system grab handle on stop rows (R22a-3) | the system's edit mode |
| Timeline | section 4.4 | Rows: leave, drive, park (with its margin), walk in, set up, stop, spare, overnight | `TimelineRow` in a `LazyVStack`; drag to reorder with `.draggable` / `.dropDestination` |
| Stop actions | a stop row's context menu, on every platform, and the same as its VoiceOver actions | **Move Up**, **Move Down** (absent, not greyed: Move Up on the day's first stop, Move Down on the day's last; Move to Day crosses into another day), **Move to Day** with the other days by their day-strip titles, a divider, **Remove from Trip** last with the destructive role (R22a-2) | `.contextMenu`; custom accessibility actions |
| Add Stop | 44 [32] high row at the day's end | Opens one shared page of saved places and "Search…" (R22a-1). Top to bottom: a filter field with the prompt "Search Saved Places"; a row **Search…**, which closes the page and starts the map search; the header "Saved Places" with the line "Nearest to <stop> first", left out when there is nothing to measure from; a row per saved place, with a check on those already on the day (VoiceOver "Added"), a row that adds read "Add <name>". With no saved places: "No Saved Places" over "Places you save appear here.". A filter that matches nothing: the system's own search-unavailable view, with Search… still reachable | `.popover` (Mac, iPad), 400 by 440 pt; pushed list (iPhone) |
| Find Stops Along the Way | 44 [32] high row after Add Stop, from phase 3 | A labelled row (`point.bottomleft.forward.to.point.topright.scurvepath` and the words) that opens Results with the area chip "Along Day 3's route" (the closing section, RP23) | `Button` |

**Nights** (R8-1, R8-2). Every one of these rules is stated here once; the other sections point to it.

- **Every day has a night**, the last day included: the night after that day. A night is **covered** when a stay covers it: a lodging stop on that day, or an earlier stay whose nights reach it.
- **The trip's nights** are every night before the last day, and the last day's night when a stay covers it: nights = days − 1, plus 1 when a stay covers the last day's night. Canyon Country: "4 · 3 nights" (no stay on Friday's night); Montana: "2 · 1 night" (Spokane is a rest stop). A covered night is in the Lodging sum, the nights count and the unpriced count; the last day's pane then shows its Lodging figure. Reason: a price he typed for a lodging stop he placed inside the trip never counts for nothing.
- **A night with no stay** is a night before the last day that no stay covers. It is the one condition for "No place to stay" anywhere (the Day pane's flag, the timeline's Overnight row and its Find a Place to Stay link, the Next Trip card, Go's Tonight). The last day's night with no stay is the normal end of a trip at home: its pane's Lodging reads "–" and nothing is flagged, and the card's night line and Go's Tonight are absent.
- **A night's share.** A stay's total is split over its nights in whole cents; the remainder goes one cent each to the earliest nights, so the shares sum to the typed total exactly: $500.00 over 3 nights is $166.67, $166.67, $166.66.
- **A stay that runs past the trip.** Its nights after the trip's last counted night belong to no day and are in no total: not the Lodging sum, not the nights count, not the unpriced count. Summary's row for that stay says so (2.12).

- **One level, one container, one type size:** the trip's name `title` serif [`title2`]; a day in its Day pane, `headline`; a stop in its module, `headline`; a leg on the spine, `subheadline` secondary. One display-size number per module (T4).
- Selecting a stop row selects its plate on the map and pushes the stop's place card (iPhone, iPad sidebar) or pushes it inside the inspector (Mac).
- Selecting a drive row selects that leg on the map (thicker line) and frames it.
- Changing a stop's window re-runs the schedule; times that change show the old value struck through beside the new one ("5:53 AM ~~6:08 AM~~"). The struck value stays until the trip is closed or the next edit, and Undo restores it; it does not vanish on a timer.
- Other days' routes draw dimmed on the map; the day strip changes the active day.

**States.**

| State | What shows |
|---|---|
| Empty trip | `ContentUnavailableView`: "No stops yet", "Add a saved place, or search and choose Add to Trip." with an Add Stop button. No Costs bar and no Day pane |
| No vehicle, no price, no stay priced | The Costs bar's states above; the Day pane's Fuel and Day total "–"; drive rows have no second line (4.4) |
| Drive times loading | A trip's roads are fetched when the trip is open, whatever level or sheet size shows (R22a-5). Drive rows show "Working out the drive…" with the row's height reserved; the Leave and Park rows show "–:––" in the lane; Walk in and Set up keep their times, which come from the window, not the drive. While any drive of the trip is loading, every total that depends on it shows "–": the header's Driving and Distance, the Costs bar's Fuel and Total, and the Day pane's Driving, Distance, Fuel and Day total for the day that holds it. They fill in when the drives have landed |
| Drive failed | Row status "No drive time. Retrying at 2:02 PM." (warning) |
| No road route | Row status "Estimated · no road route found"; the map leg is dashed |
| Does not fit | Leave row status "Does not fit · short 9 min" (danger); the day cell shows the warning symbol; a suggestion row offers "Reorder this day: 0 conflicts instead of 1" with Apply |
| Offline | Offline row; cached legs and scores with ages |
| Sample data | The readiness line leads with the flask and "Sample data"; drive rows say "Estimated" |

**Acceptance.**
1. For every stop the rows read in time order, and each row's time equals the time above it plus the duration shown between them, to the minute (6.1).
2. A leave whose spare is under 10 min reads "Tight · 4 min spare" with the warning symbol. Tapping it shows the arithmetic in the engine's terms (6.4), for example: "Night starts 6:33 PM − set up 20 min − walk in 10 min − margin 10 min − drive 51 min = leave by 5:02 PM. Free at 4:58 PM (the sunset window ends). Spare 4 min."
3. A leave with no deadline check shows no fit word and no spare figure: "Latest time to leave" after an overnight stay or for the first leave of a day; "No fixed arrival" into a stop with no fixed time, timed forward inside a day, whose own time then reads "about 5:19 PM" with no Arrive row (R7-3); "Evening before · arrive about 6:40 PM" for an evening-before drive. None of them ever reads "0 min spare". A lodging or waypoint that opens a day is drawn as a planned stop (acceptance 9).
4. The transfer between days is dated on the shoot day, never the evening before: under "Day 3 · Thu, Dec 10" the first row reads "Leave Lodging in Moab" over "Latest time to leave", with 6:08 AM in the lane. VoiceOver and notifications use the one-line form, "Leave by 6:08 AM · Thu, Dec 10" (E8 c).
5. Selecting day 3 in the strip changes the timeline and the highlighted route in the same frame; the map re-frames only if day 3's stops are not all visible.
6. Reordering a stop by drag can be undone with ⌘Z or shake.
7. With the sample clock, Thu, Dec 10 reads as in wireframe 06: 6:08 AM, 38 min, 6:46 AM (9 min margin), 6:55 AM (walk in 10 min), 7:05 AM, 7:25 AM (82), spare 5 h 50 min, 1:57 PM Fits, 57 min, 2:54 PM (10 min margin), 3:04 PM (walk in 50 min), 3:54 PM, 4:14 PM (77); the day's driving reads 1 h 35 min and the bar's labels 7:25 AM and 4:56 PM.
8. The leave-by on a trip row and Go's leave-by for the same leg and drive time are the same instant (E21).
9. With the sample clock, Fri, Dec 11 reads: 12:44 PM Leave Delicate Arch, "Latest time to leave" (no fit word, no spare, no "No fixed arrival"), 2 h 6 min, 2:50 PM (18 min margin), 3:08 PM Fuel in Hanksville (no "about"), 3:28 PM, 24 min, 3:52 PM (8 min margin), 4:00 PM, 4:20 PM Goblin Valley (81); the day's driving reads 2 h 30 min. When wave 2R passes the day settings into the scheduler (E25), Friday is re-timed forward, as the trip-costs test pins it: Leave Delicate Arch 8:00 AM, "Day start", 2 h 6 min, Fuel in Hanksville "about 10:06 AM" (20 min stop), the Spare row at 10:26 AM, "Spare 5 h 2 min", then 3:28 PM Leave Fuel in Hanksville, Goblin Valley's leave-by as before.
10. With the sample clock the header reads Dates "Dec 8 – 11", Days "4 · 3 nights" (Friday's night has no stay), Driving "9 h 55 min", Distance "432.7 mi", and the Costs bar Fuel "–" with Choose Vehicle, Lodging "–" with "2 nights · 2 unpriced", Total "–". Thursday's Day pane reads "Lodging in Moab → Delicate Arch", Leave 6:08 AM, Arrive 2:54 PM, Driving 1 h 35 min, Distance 68.8 mi, Stops 2, Fuel, Lodging and Day total "–", the flags No place to stay and Drives estimated; "Moon 4%" is under the light bar; the drive rows read "38 min · 27.8 mi" and "57 min · 41.0 mi" with no second line.
11. With the Montana sample (SAMPLE-DATA section 6) the header reads Days "2 · 1 night", Driving "10 h 17 min", Distance "501.2 mi"; the Costs bar Fuel "$48.64" ("15.7 gal"), Lodging "$189.00" ("1 night"), Total "$237.64" (no caption: the fixture's legs are routed, not estimated); day 2's pane (the last day; no stay covers its night) "Lodge at Whitefish Lake → Spokane", Leave "8:00 AM", Arrive about "12:18 PM PDT" (on a phone the zone under the time), Driving "5 h 3 min", Distance "267.8 mi", Stops "3" ("1 skipped"), Fuel "$26.02" ("8.4 gal"), Lodging "–", Day total "$26.02", and no gas line; the drive into Sandpoint reads "2 h 1 min · 105.3 mi" over "3.3 gal · $10.22 at $3.098" and "Enters PDT (−1 h)". The Costs bar's Gas price line reads "EIA Rocky Mountain average, week of Jun 7" with an empty Your price field; on the whole screen that source is named once.
12. Parts add up (0.2 principle 11), checked by a table test on both samples: each day's Distance, Driving, Fuel and Lodging are the sums of its rows' figures as shown, the header's and the Costs bar's are the sums of the days', and Total is Fuel + Lodging as shown.
13. A new gas price typed in the Costs bar changes every fuel figure on the screen (the bar, every Day pane, every drive row) in the same frame, and Summary and Go show the same price. Wherever a fuel cost is shown, the price it was worked at is shown beside it, and its source is named once, at the highest level it covers (6.6, R7-2). A price of $3.199 typed on Libby's card prices legs 4 and 5 (SAMPLE-DATA section 6, the mixed state; frame 20): the Costs bar reads Fuel "$49.21", Total "$238.21", "Gas prices  2 sources"; Day 1's pane "Gas price  EIA Rocky Mountain average, week of Jun 7"; Day 2's pane Fuel "$26.59" and "Gas prices  2 sources"; the drive from Whitefish names the EIA week and the two drives from Libby name "Libby, entered Jun 11".
14. Every control on the trip has a visible label, or a standard symbol whose words are in its menu, tooltip and VoiceOver label (0.2 principle 12). Trip Settings, the gas price, the vehicle (Choose Vehicle, or Summary's Vehicle row), Add Stop and Find Stops Along the Way each have a labelled control on the trip screen; More holds only Trip Settings…, Duplicate, Move to Folder and Delete.
15. At 375 and 402 pt, with "Eastern Sierra Autumn", the name is whole on its line and no button covers it.
16. Nights (R8-1, R8-2), a table test on the Montana trip: a lodging stop added at Spokane at $120.00 makes Days "2 · 2 nights", Lodging "$309.00" ("2 nights"), day 2's Lodging "$120.00" and no flag; with no stay on the last day's night day 2's pane reads Lodging "–" with no flag. The worked example of 2.12 (a 3-night stay running past the trip) gives Days "2 · 2 nights" and Lodging "$378.00". A stay of $500.00 for 3 nights inside a trip has shares $166.67, $166.67, $166.66.

### 2.6 Go

Section 7 holds the whole Go design: tray, sheet content, Live Activity, notifications and widgets.

### 2.7 Map Modes menu

One system `Menu` from the first map control. No custom chooser, so no extra glass.

| Section | Items | Control |
|---|---|---|
| Map | Explore (standard, muted emphasis, realistic elevation), Driving (standard with traffic), Satellite (imagery with labels) | `Picker`, inline |
| Score pins by | Next Light, Sunrise, Golden Hour, Night | `Picker`, inline |
| Show | Labels (Satellite only, on by default), Light Direction, Daylight, Radar (United States), Yesterday's Cloud | `Toggle`s; Radar and Cloud exclude each other |
| | Score Legend… | `Button`, opens a popover or sheet with the ramp and the status words |

- Default mode: Explore. Reason: the HIG asks for muted emphasis when custom annotations must stand out (G34), and score pins read poorly over satellite colour. The old default (hybrid) remains one tap away, and the choice persists (O7).
- Go no longer forces its own style; it uses the user's mode, muted at night as today.
- Radar is disabled with the reason "Needs approval in Settings ▸ Sources" until the owner approves the IEM licence (O8).

**Acceptance.** The menu opens from its button with the system's motion; choosing Satellite changes the map within one frame of dismissal and survives relaunch; with Radar on, a plate on the map names the layer and its valid time.

### 2.8 Modal sheets

All are system sheets with a grouped `Form`, Cancel leading and the confirming action trailing (G27), `.tint(nil)` at the root, no custom background. An edit anywhere else takes effect at once; inside a modal sheet it takes effect on the confirming action, and Cancel changes nothing.

**A form is a sheet unless it is opened from inside a sheet; then it is pushed on that sheet's stack** (R12-6): on iOS, Settings ▸ Garage's vehicle form and Trip Settings' vehicle chooser push the picker and the form; on the Mac, Trip Settings is a sheet, so its chooser pushes them too, and from the Settings window (not a sheet) the vehicle form is a window sheet. One body, two hosts: the pages and the form are written once and show the same content at the same positions below the bar. **Leaving a form with unsaved figures** (Cancel on a sheet, Back on a pushed form) asks "Discard Changes?" with **Discard Changes** and **Keep Editing**, only when something was typed: the app's one confirmation for unsaved figures. Add or Save sits trailing in the bar in both hostings.

| Sheet | Fields | Confirm |
|---|---|---|
| New Trip | Name, start date, days (stepper), template (optional), first stop (pre-filled when opened from a place); from phase 3 a "Describe Your Trip" field at the top, which fills the rest and opens Draft Trip; "Iter could not read all of that on this device. Fill in the rest below." shows whenever words remain unread or no destination was found, whoever read the sentence, the reader's matchers or the on-device model (R20-s) | Create |
| Trip Settings | Section 2.13. It replaces Change Dates, Rename and Set Start Place | Done |
| Vehicle | Section 2.14: the EPA picker, then the form | Next, then Add (Save when editing) |
| Draft Trip (phase 3) | One Day pane per day with its night and up to five lodging candidates ("Choose later" by default), the warnings, nothing saved before Create. **Every value row (the start, the days, the pace, each night among them) has its own Change and says where its value came from** (R17-4), whatever its origin: one origin line in secondary text under the value, **"From your words"** or **"Assumed"**, part of the row's spoken label; no row is presented as settled. Every field the sentence reader can set is a visible row with its origin and Change, and no reading reaches the trip through a field the sheet does not show. The reader's matchers run over the whole sentence: one distinct candidate for a field is used and reads "From your words". Two or more are a dispute: the field takes its default and reads "Assumed", and the row offers the candidates by name as one-tap choices beside Change. A place that does not resolve on the map is shown among the unread words as not understood, in his own words, and the default is used. With no candidate the field is left to the on-device model, which fills only an empty field and only from his words (every word of a place or vehicle it yields occurs in his sentence; a reading that adds a word he did not write is refused), and never replaces a reading or chooses between candidates. A day the reader finds in his words is his; its conflict with his count is the reader's problem line ("Day 5 is not in a 3-day trip"), whoever read the clause, and never a value differing from his words (R20-p). A field the model fills reads "From your words", since the line says where a value came from, not who read it (R17-4). A field nothing reads takes its default and reads "Assumed". An offer (Make It N Days, or a warning that a stop or a limit the model added brings up) changes nothing he said, and he chooses; the Draft checks budget against nights and stops against days by the same rule: nothing the model supplies may remove, change or dispute what he said (R20-q). The Make It N Days warning is the one choice about the spread of driving, and no control is offered that the scheduler cannot honour (no "arrive sooner"); with no lodging within 30 km of a wished place the warning names it. Create is one store action. A night's town from Apple's geocoder, saved as a stop he did not pick, waits on O43 item 7: built and tested, not placed until he rules (W8) | Create Trip |
| Edit Place | Name, category, facing, walk-in minutes, notes, coordinates (own spots) | Save |
| Add to Trip (iPhone only, when the menu would exceed eight items) | Trips, then days | tap to add |
| Settings (iOS) | General, Search, Sources & Credits, Keys. **Sources & Credits** (the Mac's pane alike) lists every source with its credit. A source has a switch there when its data is a search kind or a conditions kind (`SettingsModel`'s two sets of kinds): the search sources (Apple Maps search, points of interest and geocoder; OpenStreetMap; USGS GNIS; Wikipedia; Wikivoyage; Wikimedia Commons) with "Applies on the next search.", and the conditions and imagery sources (the NOAA, MET Norway, USGS elevation, terrain tile, NASA, EUMETSAT and IEM sources) and, from its registration, EIA's fuel prices with "Applies the next time Iter opens." No other source has a switch: Apple Maps directions and Look Around, the sample's conditions, what is computed on the device (the World Magnetic Model, the grid reference) and bundled data (the EPA catalogue, the state outlines) (R9-1, as corrected; the EIA source: 6.6) | Done |
| Import | Summary of what the file holds; Replace or Keep Both. After an import that met a `costs` value this build cannot read (1.7), the outcome's summary ends "Costs in this file could not be read. Yours were kept.", the second sentence only where a trip or stop already here kept its costs; an import as a copy, and a trip the merge added, read the first sentence alone (R18-5) | Import |
| First run | Three pages: (1) "Plan a road trip on the map: days, drives, stops and where you sleep, with times and costs that add up." (2) "Light at every stop and every saved spot: sunrise, golden and blue hour, and a light score for the day you'll be there." (3) "On the road: your next move, beside the light where you are." | Continue, then Done |
| Score Legend | The ramp with band words, the chip's parts, the status words | Done |
| Apple place detail | `mapItemDetailSheet(item:displaysMap: false)` for places that carry a MapKit identifier | system |

Mac presents the same forms as window sheets, and Apple's place detail as `mapItemDetailPopover` anchored to the More button.

**New Trip and Draft Trip: the sentence's words** (R20-r). Every string a person reads or hears from the sentence reader, quoted as written; "…" and "N" stand for what is filled in. No line calls a reading exact or certain.

| Where | Words |
|---|---|
| The reader line | "Read on this device by Apple Intelligence"; "Basic reading: AI unavailable (…)"; "Basic reading: AI did not answer"; "Basic reading: AI not set up" |
| New Trip, unread words | "Iter could not read all of that on this device. Fill in the rest below."; "Not understood: “…”" |
| Detail notes | "The first words of your sentence"; "N days for N nights"; "2 days for “a couple of days”"; "3 days for “a couple of nights”"; "The evening blue hour"; "The evening golden hour"; "N days, to include Day N" |
| Assumptions | "Assumed: N days for … of driving, up to … a day"; "Assumed: N days"; "Assumed: the one nearest …"; "Assumed: up to … of driving a day"; "Assumed: no driving limit"; "Assumed: your words gave two answers" |
| Dates and problems | "N days, Sat, Jun 12 to Tue, Jun 15"; "Day N is not in a N-day trip"; "No Saturday in this trip"; "… on Day N comes after … on Day N"; "This drive needs … at up to … a day; a trip is at most 60 days"; "Iter could not find “…”"; "Choose which “…” you mean"; "N days does not match your dates, which make N days" |
| Notes | "Left out “…”: a trip is 1 to 60 days"; "Not used: “…”, a total. A lodging budget is a price a night."; "Read the first 8 places on the way"; "Read the first 6 places for light" |
| Vehicle | "No “…” in your Garage: the trip uses your default vehicle"; "“…” matches N vehicles in your Garage: choose one" |
| The model's readings left out | "Kept … from your words; Apple Intelligence read …" (R20-ac); "Left out …: not in your words"; the other reasons given: "your words read otherwise", "not a date Iter can read", "no light in your words", "part of a longer name in your words", "not a vehicle name", "your words give it as a total", "your words say not to", "not said as the vehicle you are taking"; "And N more left out" |
| Over the limit | "N days means … of driving a day, over your … limit" |
| Nights | "Night at …, for the morning light there"; "Night at …, after the evening light there"; "… is not planned: no night before it"; "…: the drive goes on after it, so the night is not there"; "…: the night is at …, for the … there"; "… cannot be planned: that … is at …" |
| The Change button | "Start a Day Earlier" |
| Value words | "a return to the start"; "the light at “…”"; "leaving <date>" |

**Acceptance.** Every sheet has exactly one of Cancel-and-confirm or Done; none opens another sheet; each is fully usable at AX5 and by keyboard alone.

### 2.9 Pins, Move, Look Around, What's Here

| Action | iPhone and iPad | Mac | Result |
|---|---|---|---|
| Drop a pin | Touch and hold the map (`UILongPressGestureRecognizer`, 0.5 s) | Control-click ▸ Drop Pin; ⇧⌘D drops at the centre | One temporary pin and its place card. A second drop replaces it unless it was saved |
| Tap an Apple POI | `selectableMapFeatures = [.pointsOfInterest, .physicalFeatures]` | not available: Control-click ▸ What's Here? | The place card for that place, resolved with `MKMapItemRequest`; scores load as for any place |
| Move | More ▸ Move Pin | same, or drag an own pin | A fixed crosshair at the visible map's centre while the map moves under it; a glass capsule at the top with the live coordinate, Cancel and Done. The panel drops to small. Esc cancels and restores the pin exactly |
| Look Around | Tap the preview: `.lookAroundViewer(isPresented:initialScene:)`, full screen | ⌘K or tap: `MKLookAroundViewController` in an `NSViewControllerRepresentable`, in a resizable panel window | Closes with Esc or the system close control |

| State | What shows |
|---|---|
| Look Around: no scene | The module and the menu item are absent, not disabled |
| Look Around: the scene request fails or times out (5 s) | The module shows the licensed photo if there is one, else nothing. The menu item stays; choosing it shows "Look Around is not available here right now." as an inline notice on the card |
| What's Here, or a tapped Apple POI, cannot be resolved (offline, throttled) | A dropped pin at the point with its coordinates as the name; the card says "Could not look this place up. Showing the point." Light, sun and moon still work |
| Move while offline | Works; the locality updates when the network returns |

**Acceptance.** Dropping two pins leaves one. Cancel in Move leaves the coordinate unchanged to the last decimal. Where no Look Around scene exists the module and the menu item are absent, not disabled.

### 2.10 Mac toolbar

Unified toolbar over the map, system glass. Window title: "Iter" is never shown; the title is the context ("Search", or the open trip's name, truncated by the system).

| Group | Items | Notes |
|---|---|---|
| Leading | Sidebar toggle | system |
| Trailing 1 | Add menu (plus): New Trip…, New Folder, Drop Pin | `ToolbarItem`, `Menu` |
| Trailing 2 | Share (`ShareLink`; in a trip adds Send to iPhone and Export…). The trip's inspector on the Mac draws no second Share (R14-7) | `ToolbarSpacer(.fixed)` before it |
| Trailing 3 | Inspector toggle | enabled when a trip is open; hides and shows the inspector, never closes the trip (R10-2); stays in the toolbar whether the inspector shows or not |

Three groups, no prominent item (the prominent action lives on the place card), every item mirrored in the menus (section 8). `visibilityPriority(.high)` on Share and the inspector toggle, behind `if #available(macOS 26.1, *)` (it is macOS 26.1 and iOS 27.0); on macOS 26.0 the system's own overflow applies.

### 2.11 States that belong to the whole app

| State | Where it shows | Words |
|---|---|---|
| Offline | One inline row at the top of the panel's content, and a plate on the map only in Go | "Offline. Showing saved data." |
| Location not determined | The location button asks on first tap | system prompt |
| Location denied | Tapping the location button shows an alert with Open Settings | "Iter cannot see your location. Turn it on in Settings to centre the map and show drive times." |
| Map tiles unavailable | The map shows its own grid; pins, routes and the panel still work; in Go the offline plate adds "Download this area in Apple Maps before you leave" | |
| Sample data | One flask row per panel root | "Sample data · scores are made up" |
| Opening the library | A full page on the paper ground in the store failure view's layout, with a system `ProgressView` (indeterminate, no percentage) and no Cancel button; VoiceOver reads the title, then the body. No map, no library view and no command that needs the store is live behind it. Shown only once the open has taken longer than 0.5 s, so an ordinary launch never flashes it. Until the opener reports an older library (below), the host shows this state for every open: it is the launch gate's minimum (R19-12) | "Opening Your Library", no body |
| Updating the library | The same page, shown from the moment the opener has found a library older than this build's until the open ends, with no 0.5 s wait. It needs the opener to report that it found an older library, one signal before the rehearsal starts, which the lead adds to the opener after the store upgrade's commits merge; until then the Opening row shows (R19-12) | "Updating Your Library"; "Iter backs up your library, then updates it for this version. Keep Iter open until it finishes." |
| Store failure | The existing view, for every error the opener throws; never the empty library of 2.3 ("No trips or places yet") (R19-12). Its message says "Nothing was deleted." in place of "Nothing was changed or deleted.", on the iPhone and on the Mac (R20-w) | "Iter Couldn't Open Your Library" |
| Recovery | The existing notice, unchanged; it shows only for a library an earlier build rebuilt from its backup, once, if it was never shown (R19-7) | "Iter Rebuilt Your Library From a Backup" |

### 2.12 Summary

Wireframes: `16-iphone-trip-summary`, `17-mac-summary-inspector`.

`.tripSummary(UUID)`, titled **Summary**: the trip's figures on one level, pushed in the trip's stack (the sheet's on iPhone, the inspector's on iPad and Mac) from the header's Days pair and from the Costs bar's Fuel, Lodging and Total alike. One level, not a costs page and an all-days page: those would show the same days twice, with different columns, behind two different taps, which is the hidden-control fault the owner named. Sections in this order:

| Section | Content | API |
|---|---|---|
| **Vehicle and Price** | The inputs, beside what they change. **Vehicle**: "2023 Toyota Camry LE/SE · 32 mpg combined", a row that opens the trip's **vehicle chooser**, the one Trip Settings uses (2.13): a tap on a row chooses this trip's vehicle and writes it at once as one undo step, the chosen one marked; Add Vehicle under the rows; each row has a **visible Edit** control that pushes that vehicle's form, its target separate from the row's, each at least 44 pt [28], spoken "Edit 2023 Toyota Camry LE/SE", and "Edit Vehicle" in the row's context menu and swipe actions (R20-k); with an empty Garage the chooser shows Add Vehicle alone, and the first vehicle added is chosen for the trip (R14-10); where the row cannot hold the whole value on one line beside its label (a phone), the name sits over the basis, both trailing; "Choose Vehicle" when the trip has none; the row's hint is "Opens the vehicles to choose from", as in Trip Settings (R20-i). **Economy**: Combined 32, Highway 39, Custom (a field, 1.0 to 200.0 mpg), the three segments at full width wherever they fit, a 375 pt phone at the standard text size included; else the same labelled menu Trip Settings falls back to (`LabeledContent` with a menu picker) (R20-b); system controls keep the system's size (2.13, R20-a); the Vehicle row names the basis in use, "2023 Toyota Camry LE/SE · 27.5 mpg custom" for Custom; a plug-in hybrid adds "Costed on gas only." **Your price**: an InlineValueField (4.6), empty when the legs take the averages, captioned "entered Jun 11" once typed, with **Use Averages** beside it. Then one row per source in use, in trip order, always, each in **one two-line form on every platform** (6.6, R7-2): the source and its price (`footnote`), then its date and the legs it prices (`footnote`, secondary). Every named source carries its date. A typed trip price: "Your price · $3.098" over "entered Jun 11 · legs 1–3"; a Fuel stop's price: "Libby · $3.199" over "entered Jun 11 · legs 4–5"; a regional average: "EIA Rocky Mountain average · $3.098" over "week of Jun 7 · legs 1–5", with "latest available" after the week when it is (6.6); before the source is enabled, "Regional averages are off until their source is enabled". An electric vehicle: "Your price" "$0.160" "per kWh" only | `List` rows; segments, or a menu where they do not fit; InlineValueField |
| **Days** | The trip's Day panes (2.5), stacked, each a ModuleCard, with the Day pane's gas line rule (R7-2); tapping one selects its day on the trip and pops back to it; each pane in Summary shows that it opens: the house chevron (4.6) trailing its title line; the trip's own Day pane has none (R20-d). This is the by-day table's form at every width. Then a **totals row**, "Trip", shown and spoken (R20-e), a StatTable (4.6) of one row: Distance, Driving, Fuel, Lodging, Total, which equal the header's and the Costs bar's | ModuleCard, FactPairs, StatTable |
| **By Leg** | A `DisclosureGroup`, closed: a StatTable, one row per leg in trip order: Leg, numbered as the Vehicle and Price block counts the legs ("1 · Great Falls → Logan Pass"), Distance, Drive, Fuel (its caption the gallons and the price, "5.5 gal at $3.098"; the source is the block's; an unpriced leg "–", "no price"), and a totals row | `DisclosureGroup`, StatTable |
| **Lodging** | One row per stay: its name, the nights counted in the trip and the amount counted ("Lodge at Whitefish Lake · 1 night · $189.00"); a stay that runs past the trip adds, in secondary text, "2 of 3 nights in this trip", and its figure is the amount counted (2.5, Nights); an unpriced stay reads "Lodge at Whitefish Lake · 1 night · no price" with **Add Price** (one word per thing, as an unpriced leg), drawn as that one sentence, with no figure and no dash in the amounts' column (a dash is no data); By Leg's unpriced leg keeps "–" over "no price" (R20-n); a totals row, which equals the Costs bar's Lodging | `List` rows |
| Foot | `footnote`, secondary: "Fuel = each leg's gallons × that leg's price, rounded to the cent. Gallons = the leg's distance ÷ 32 mpg, rounded to a tenth. Days and the trip add the rounded legs; a leg with no price makes its day's and the trip's fuel '–'." (R13-8: the gallons are rounded to a tenth before the price is applied, as the rows show; 175.0 mi ÷ 32 = 5.47 → 5.5 gal, × $3.098 = $17.039 → $17.04) When a regional average is in use: "Source: U.S. Energy Information Administration, published Tue, Jun 8". When the vehicle's figures came from the EPA data: "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy." **An electric vehicle** has the formula foot too, mirroring the gas one with kWh: "Fuel = each leg's kWh × that leg's price, rounded to the cent. kWh = the leg's distance × 25.5 kWh/100 mi, rounded to a tenth. Days and the trip add the rounded legs; a leg with no price makes its day's and the trip's fuel '–'." Nothing gas-shaped shows for an electric vehicle: no gas line, no source rows, no economy options, no Use Averages, no fetch | |

**Worked example (not the sample's state): a stay that runs past the trip** (R8-2). On the 2-day Montana trip, the Lodge at Whitefish Lake booked for 3 nights from day 1 at $567.00: shares $189.00 each. The nights of Jun 12 and Jun 13 are inside the trip (Jun 13 is the last day's night, covered by the stay), $378.00; the night of Jun 14 is outside, $189.00, and in no total. The header reads Days "2 · 2 nights"; the Costs bar Lodging "$378.00" ("2 nights"), Total "$426.64" ($48.64 + $378.00); Day 1's Lodging "$189.00" (Day total $211.62), Day 2's Lodging "$189.00" (Day total $215.02; the two day totals sum to $426.64); Summary's Lodging row "Lodge at Whitefish Lake · 2 nights · $378.00" with "2 of 3 nights in this trip"; the Stay module (2.4) "Sat, Jun 12 → Tue, Jun 15 · 3 nights" and "2 of 3 nights in this trip"; Go's Tonight "Lodge at Whitefish Lake · WF-2231 · 3 nights · $567.00" (the booking as typed, 7.1).

**States.** No vehicle: the Vehicle row reads Choose Vehicle and every fuel figure "–". A leg with no price: its Fuel "–" and the totals over it "–" (6.6). A drive loading: every total that depends on it "–" (L5). An empty trip: Vehicle and Price only.

**Acceptance.**
1. Summary is reached from Days, Fuel, Lodging and Total, and is one level; Back returns to the trip at its scroll position.
2. With the Montana sample: Vehicle "2023 Toyota Camry LE/SE · 32 mpg combined", Your price empty, the source row "EIA Rocky Mountain average · $3.098" over "week of Jun 7 · legs 1–5"; Day 1 233.4 mi, 5 h 14 min, $22.62, $189.00, $211.62; Day 2 267.8 mi, 5 h 3 min, $26.02, –, $26.02; totals 501.2 mi, 10 h 17 min, $48.64, $189.00, $237.64.
3. Each column of By Leg sums to its totals row as shown, and those totals equal the Days totals.
4. A price typed here changes the Costs bar, every Day pane and every drive row in the same frame.
5. A stay that runs past the trip is counted as 2.5's Nights say: with the worked example above, Lodging "$378.00", the row's "2 of 3 nights in this trip", and the Lodging totals row equal to the Costs bar's.

### 2.13 Trip Settings

Wireframe: `19-iphone-trip-settings`.

The one place for a trip's settings (0.2 principle 12): a system sheet with a grouped `Form`, Cancel and Done (2.8, G27); a window sheet on the Mac. A segmented picker, a menu picker, a switch, a stepper and a compact date picker keep the system's own size, at the control size the design names, inside a row that is itself at least 44 [28] high; A1's minimum (28 [20]) is the bound for the control, G13 the reason (R20-a). Opened from the Trip Settings button on the trip's name line, More ▸ Trip Settings… and, on the Mac, Trip ▸ Trip Settings…. It absorbs Rename, Change Dates and Set Start Place. Only the trip's own gas price and the vehicle can also be changed elsewhere (the Costs bar, Summary), and they change the same stored values (1.7); a Fuel stop's price is typed on its card.

| Section | Field | Control | Default, range, units | States |
|---|---|---|---|---|
| Vehicle and fuel | Vehicle | a row, its hint "Opens the vehicles to choose from" (R20-h), that drills in, inside the sheet, to the Garage's list as a chooser (a tap chooses and returns; Add Vehicle pushes the picker, then the form, on the same stack, and the vehicle added becomes the draft's vehicle) | the Garage's default vehicle | "Choose Vehicle". Changing the vehicle clears the trip's own grade in the same undo step |
| | Economy | Combined, Highway, Custom (and a field) | Combined; custom 1.0 to 200.0 mpg, shown with one decimal always ("30.0 mpg custom") | |
| | Fuel range check | Off, or a reserve of 0% to 50% in steps of 5 | Off (`fuelReservePercent` nil); 15% when first turned on; a stored reserve off the steps shows as stored ("17%") (R15-3) | foot: "Assumes a full tank when the trip starts and at each Fuel stop." With no tank size on the vehicle the row reads "Needs the vehicle's tank size" and opens the vehicle; with no economy figure for the basis in use, "Needs the vehicle's economy", pushing the vehicle form; each with the hint "Opens the vehicle" (R20-l); a stored reserve outside 0 to 50 reads as switched off (6.7). The check: 6.7 |
| | Fuel grade | only the grades valid for the vehicle's kind (Gas, Hybrid, Plug-in Hybrid: Regular, Midgrade, Premium; Diesel: Diesel) | the **trip's** grade (`fuelGradeRaw`), defaulting to the vehicle's; it never edits the Garage. A typed price's grade is compared with the trip's effective grade (6.6) | hidden for an electric vehicle |
| | Your price | InlineValueField | empty: each leg takes 6.6's order; per gallon, or **per kWh on an electric trip** (`electricityPriceMilli`, unit "per kWh", undo name "Change Electricity Price"), the trip's one price row (R17-9) | prompt "Add"; "Use $3.098 (last used)" offered when no average is available; "Your $3.098 was for Regular" when the grade differs. An electric trip: "Use $0.160 (last used)" while it is empty; emptying the field clears the price, and its drives then take 6.6's order as any unpriced trip's do (R18-12). A plug-in hybrid is costed on gas: its Your price is the gas price, and its stored electricity price stays stored and unread (R15-4) |
| | Regional averages | read-only rows: each EIA area and week in use | | "Off until their source is enabled" (its switch in Settings ▸ Sources & Credits, 6.6); none on an electric trip |
| Trip | Name | `TextField` | 1 to 120 characters | Done disabled when empty |
| | Start date | `DatePicker` | the trip's | |
| | Days | `Stepper` | 1 to 60 | a warning row when stops would be dropped (Change Dates' rule) |
| | Start place | a row, its hint "Opens the places to start from" (R20-h): the trip's and the library's places, in one order (`BuildModel`'s, grant G11); "Current Location" and "Search…" when the host supplies them (placement, the lead's) | none | "None: the first stop". A start made from the current location stores his coordinates and no geocoder name (1.7) |
| | Folder | `Picker` | none | |
| Each day | Day start | time picker | 8:00 AM (E25) | |
| | Different start on a day | a row, its hint "Opens each day's start" (R20-h): each day, a time or "Trip default" | | |
| | Latest arrival | `Toggle` and a time, a wall time compared on the clock of the place where the arriving happens (2.5) | off; 10:00 PM when on; times to 11:59 PM only: an arrival after midnight cannot be set (the scheduler reads it on each day's own date, E25) | flags only (2.5) |
| | Driving limit | `Stepper`, half hours | 8 h; 1 to 16 h, or "No limit" (stored as 0, 1.7) | flags only; moves nothing |
| | Drive into a new area | Morning Of, Evening Before | Morning Of (`transferTimingDefaultRaw`, 1.7) | the trip-wide default; a day's own choice on the timeline's transfer menu (4.4) is kept whenever it differs from it. Until B2 builds the semantics in wave 2R the setting is stored but not placed |
| Route | Avoid tolls | `Toggle` (honoured by the planned route and by Go's live ETA alike, R14-2) | off | foot for the section: "Applies to the drives Iter plans. Apple Maps may choose its own route when you hand a drive to it." Not placed in the live app until the routing half is on `rebuild` (BUILD-PLAN wave 2R, R); a switch that changes nothing is not shown |
| | Avoid highways | `Toggle` | off | a change of either re-routes the trip's legs |
| Lodging | Nightly budget | currency field | none | used by the Stay module's budget check and the draft trip |
| Shown in | Units, Time format | read-only, reading "Miles" or "Kilometers" and "12-hour" or "24-hour", with "Change in Settings" | Settings ▸ General | |
| | Time zones | text: "Times are shown in each stop's own time zone." | | |

**Order of the sections** (R15-2): Vehicle and fuel first, then Trip, Each day, Route, Lodging, Shown in, so the gas price is found where he looks first (the owner's first complaint). At 375 pt, at the sheet's large detent, Your price is on the first screen without scrolling.

**Acceptance.** Cancel changes nothing. Done applies every change at once and the trip, its Day panes and Summary show them in the same frame. **Done is one undo step named "Trip Settings"**, the trip's own edits inside it included (name, dates, start place, folder): for the step's duration the library writes to the window's undo manager, so one Undo in that window puts back the whole of it (R18-16, corrected by R19-1). The trip's More menu holds Trip Settings…, Duplicate, Move to Folder and Delete, and no Rename, Change Dates or Set Start Place.

### 2.14 Garage, the vehicle picker and the vehicle form

Wireframe: `18-iphone-garage-vehicle`.

| Part | Content | API |
|---|---|---|
| **Garage** | `.garage`, a section of Settings on iOS and a pane of Settings on the Mac (Iter ▸ Garage…, section 8; phase 2), and the render switch `-IterPanel garage`; it is not a level of a trip's stack, and no trip control opens it (a trip reaches its vehicles through the chooser, `.tripVehicle(UUID)`, 2.12; R16-1). One row per vehicle: its name ("2023 Toyota Camry LE/SE", `headline`) over "32 mpg combined · 28 city · 39 highway · Regular" or "25.5 kWh/100 mi · 272 mi range" (`subheadline`, secondary); a checkmark on the default vehicle; a tap on a row opens that vehicle's form for editing (in the Garage only: a trip picks its vehicle in the chooser, 2.12, 2.13); delete by swipe or Control-click. A labelled **Add Vehicle** button. Foot: the EPA credit, "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy.", and the file's date in 6.1's Date form ("Fri, Nov 20, 2026" while that is not the current year), once the EPA data is registered | `List`; `.swipeActions`; `.contextMenu` |
| **Vehicle sheet: the picker** | Year (2027 to 1984), then Make, Model and Trim, each a list with a search field, sorted with numbers in numeric order; a trim row reads "2.5 L, 4 cyl, Automatic (S8), FWD" over "28 city · 39 highway · 32 combined · Regular". On the Mac, four pop-up buttons in that order, each enabled by the one before. **Enter Manually** skips the picker. Add Vehicle always opens the picker first. Cancel, then Next. Hosting as 2.8 states (a sheet, or pushed on the sheet it was opened from) | `NavigationStack` in the sheet; `.searchable`; `Picker(.menu)` on the Mac |
| **Vehicle sheet: the form** | Name (default the catalogue's, "2023 Toyota Camry LE/SE"); Kind (Gas, Diesel, Hybrid, Plug-in Hybrid, Electric); Fuel grade; City, Highway and Combined mpg (hidden for Electric), a figure that differs from the catalogue's (`epaID`) showing "EPA 32" and a **Reset** button, derived and not stored (1.7); kWh per 100 mi and range (Electric; shown for information on a Plug-in Hybrid); Tank (optional); Default vehicle. An electric vehicle never shows MPGe. Name and Combined (or kWh per 100 mi) are enough to save. **Default vehicle** stays a toggle in every state, in the Add form and in a saved vehicle's form, written on Save (a Cancel after flipping it changes nothing); disabled for a vehicle of an unknown kind until he picks one. **Delete Vehicle** (R16-3): at the foot of a saved vehicle's form only, never in the Add form, destructive and set apart; it does not ask first (as Delete Trip and a stop's Remove), acts at once, closes the form (discarding unsaved figures without "Discard Changes?"), and is one undo step that restores the vehicle with its default flag and its place. There is no "Set as Default Vehicle" button. The Garage list keeps its swipe, Control-click and Delete key (phase 2), calling the same model functions. **A vehicle of an unknown kind** (1.7): under Fuel the caption reads "Kind not known to this version"; Save is off until he picks a kind; a trip that uses it keeps it chosen, its Costs bar caption stays a statement, and both ways to the chooser name the vehicle and open it: Summary's Vehicle row and Trip Settings' Vehicle row (R18-9). **A vehicle's grade is always one its kind takes** (2.13's Fuel grade list), kept so by the store on every write, undo and redo, and no window's undo takes back another window's kind: an Electric vehicle holds no grade (Gas on Premium made Electric and then undone comes back Gas on Premium); a vehicle whose kind this build does not know keeps its grade string untouched. Known limit: figures that no longer fit the kind after edits in two windows read "–" and the form asks for them (R18-11). **Save writes only the fields he changed in the form**, onto the vehicle as it stands, by the same per-field merge undo uses, and the default only if he changed its toggle, so a Save in one window never reverts a rename made in another (R18-10). **Bounds:** mpg 1 to 200; kWh per 100 mi 1.0 to 200.0; range 1 to 1,000 mi; tank 1.0 to 200.0 gal. Every number field follows InlineValueField's entry rules (4.6): extra decimals and ambiguous grouping refused, never rounded. Add (Save when editing); leaving with unsaved figures asks "Discard Changes?" (2.8) | `Form` |

The EPA data is a new source (the closing section, RP20): bundled, read on the device, registered by DATA-PROVIDERS.md's rules once fueleconomy.gov's terms are read and cited, as its own data kind, listed in Settings ▸ Sources & Credits as **"Vehicle fuel economy"** (grant G8). **Until then the picker is absent** and the sheet opens on the form: manual entry only.

**States.** No vehicles: `ContentUnavailableView` with the `car` symbol, "No vehicles yet", "Add one to see fuel costs.", with Add Vehicle. The bundled catalogue cannot be read: the picker says so in one line, "Vehicle data could not be read", and still offers Enter Manually; the error is logged once. A vehicle deleted while a trip uses it: the trip falls back to the default vehicle, or to Choose Vehicle.

**Acceptance.** A vehicle added with only a name and a combined figure saves and costs the trip. Reset restores the EPA figure. The picker lists 2027 first and sorts "Model 3" before "Model 10".

### 2.15 Siri, Shortcuts and Spotlight (phase 3)

App Intents in the trip-costs team's `IterIntents` (RP25; W10, W11 in W-RULINGS.md). **Only trips are indexed**, by name and dates, with no stop, place or town names; a saved place is resolved when asked and never indexed. **No App Shortcut phrase carries a parameter whose values are his data** (a trip's or a place's name), and the parameter list is never pushed to the system, until he says yes (O47); without it Siri asks "Which trip?" or "Which place?" in its dialog. Static choices (a relative day, a stop kind) are fine. **Siri never speaks** a booking's confirmation number, its booking link or a stay's notes, in any intent, on any device, locked or not (R15-9): spoken are the place, the nights, the price and the drive. The three are shown in the snippet only on an unlocked device; locked, or where the system cannot tell, the snippet carries the spoken facts alone. They are the same three keys the shared trip file leaves out (1.7), kept in one list in code that both read, `PrivateStayField`. Whether Siri may say the confirmation number aloud is the owner's (O47); off until he says yes. Save This Spot stores his coordinates and the name "Dropped Pin", never a geocoder name. **An intent that opens the app** sets ONE request that every window can see, consumed once by one window (the key window on the Mac, else a new one); not a URL scheme. The same request serves the widget's and the Live Activity's deep links (phase 4) and the New Trip button. The intents declare `supportedModes`.

---

## 3. The map layer

### 3.1 The host

- New package target **`IterMap`** (depends on `IterFeatures`, `IterUI`, MapKit). It holds `IterMapView`: a `UIViewRepresentable` (iOS) and `NSViewRepresentable` (Mac) over one `MKMapView`, with its coordinator as the delegate.
- The view is created once per window by the shell and is never inside a navigation destination, a `TabView` page or a conditional branch.
- It reads `MapSession` (E1) and applies **diffs**: annotations by stable id, overlays by id, configuration by mode. It writes back the visible region, the heading, the user's gestures and taps. It creates no value in `updateUIView` that changes every pass (the "fresh `Date()`" loop in MAPS-PARITY 4.1 must not return).
- Modes map to configurations:

| Mode | Configuration [26.0] |
|---|---|
| Explore | `MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)`; `pointOfInterestFilter` including only `.nationalPark`, `.park`, `.beach`, `.campground`, `.hiking`, `.nationalMonument`, `.landmark`, `.castle`, `.fortress`, and on [27+] `.scenicView`, `.visitorCenter`, `.rangerStation`, `.restArea`, `.picnicArea` |
| Driving | `MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .default)` with `showsTraffic = true` set **on the configuration** (the `MKMapView` property is deprecated); POIs: fuel, EV charging, food, lodging, parking, and on [27+] `.restArea` |
| Satellite | `MKHybridMapConfiguration(elevationStyle: .realistic)`, or `MKImageryMapConfiguration` when Show Labels is off |

### 3.2 Annotations

Every annotation view is an `MKAnnotationView` subclass whose `image` is a cached bitmap. The bitmap is rendered once from the SwiftUI pin view with `ImageRenderer` at the screen scale and cached by (kind, score, window symbol, time text, state, colour scheme, contrast, size bucket). Views are reused through `dequeueReusableAnnotationView(withIdentifier:for:)`. Pins are content: solid plates, no glass, no material (G1).

Wireframe: `13-components`.

| Annotation | Visual size | Anatomy | Selected | Cluster family (3.3; MapKit never sees it) / priority |
|---|---|---|---|---|
| **Result pin** | plate 64 × 28 (the compact chip's size, its score column as wide as "100"), corner 9, tail 6 | Ramp fill by score; window symbol 13 pt; score `subheadline` bold. 1 pt `map/casing` halo, 0.75 pt hairline. A 13 pt ink bookmark badge at the top-trailing corner when the place is saved | plate 128 × 32 with a 12-hour clock (106 with 24-hour): symbol, time, score; 1.5 pt ink ring, 3 pt casing; the name under it, or above it while light direction is drawn so the rays do not cross it (`caption2` semibold, casing halo, 160 wide at most, two lines) | `"result"`; `.defaultHigh` for the ten best-ranked, else `.defaultLow`; `collisionMode = .rectangle` |
| Result, no score yet | same plate | "–" in place of the score | | same |
| Result, low confidence or quick forecast | same plate | 1 pt dashed ink outline (dash 3 2) on the plate, in every state including selected, matching its row chip | | same |
| **Saved place** (not a current result) | circle 28. It carries no score: a saved place shows a score plate only while it is also a search result (then it is the result pin with the bookmark badge). Owner decision O22 | `accent/emphasis` fill, white category symbol 13 pt, 1.5 pt casing | circle 36, ink ring, name under | `"saved"`; `.required` (`.defaultHigh` while a trip is open) |
| **Own spot** | circle 28 | ink fill, white pin symbol | as saved; draggable on Mac (`isDraggable`) | `"saved"` |
| **Dropped pin** | circle 28 | card fill, 2 pt ink ring, ink pin symbol | always selected | none; `.required` |
| **Trip stop** (active day) | circle 28 | `accent/emphasis` fill, stop number `footnote` bold white; lodging shows a bed, the start place a house | circle 36, ink ring, name under | `"stop"`; `.required` |
| Trip stop (other day) | circle 28 | `map/pinInactive` fill | | `"stop-dim"`; `.defaultHigh` |
| **Result cluster** | capsule 58 × 28 | card fill, 1.25 pt ink outline; a 16 pt dot in the ramp colour of the best member; the count `subheadline` bold | not selectable: tap zooms | made by Iter's clusterer (3.3) |
| Saved cluster | circle 32 | the saved place's style with the count | tap zooms | made by Iter's clusterer (3.3) |
| **Stop cluster** (active day and other days) | capsule 32 high, as wide as its label and never shortened (the widest on iOS, "11, 33 +10" with the bed and the house, is 140 pt; the footprint the clusterer reserves is the widest label's, so every label fits it) | the stop's style (other days dim), naming the stops in it and never how many: consecutive numbers as a range with an en dash ("3–5"), otherwise listed ("2, 7"), at most three numbers, then the first two and "+N" ("2, 5 +2"). A member without a number (the lodging, the start place) adds its symbol once after the numbers, and when it sits inside the range it **bridges** it: stops 4, 6, 7, 8 and 9 with the lodging that is stop 5 read "4–9" and a bed; a gap whose stop is not in the cluster still breaks the range ("4, 7"). A cluster of only such members is the symbol alone | tap zooms; VoiceOver "Stops 3 to 5", "Stops 2 and 7", "Stops 4 to 9, with lodging" | made by Iter's clusterer (3.3) |
| **Leg label** | capsule 22 high | "1 h 28 min" and, when flagged, the status symbol and word. Only on the selected leg and on any leg that is Tight or does not fit, and never dropped there. It keeps clear of stops, saved places, the selected pin and other labels: at the middle of its leg; where that is covered, at the nearest clear point along the leg; else beside the leg, up to 240 pt off it; else where it covers least. Results keep clear of it | | none; `.required` |
| **Leg direction** | circle 20 | card fill, 1 pt ink ring, an ink arrowhead pointing the way the leg is driven; one at the middle of each drawn leg of the active day (none on a leg inside one cluster, 3.3 point 7) | | none; `.defaultHigh` |
| **Light direction label** | capsule 22 high | window symbol, time, bearing: "7:24 AM · 119° ESE" | | none; `.defaultHigh` |
| **Apple POI** (iOS) | system | `MKMapFeatureAnnotation`, drawn by MapKit | system | system |
| **You** | system | `MKUserLocationView`, `showsUserLocation = true` | | system |

- Touch: on iOS every annotation view's bounds are at least 44 × 44 with the bitmap centred (A1). On Mac the bounds are the visual size, never under 28 × 28.
- At accessibility text sizes (`accessibility1` and up) pins render from a second size bucket at 1.25 ×.
- A place that is a stop of the open trip draws only as the stop, whatever id it carries: when the ids differ (a result with the catalogue's id, a stop that is not saved), it is matched by name and coordinate, as a result is matched to a saved place (R10-8).
- Two legs of one day never share a line: where their road paths coincide (out and back on the same road), the later leg is offset 5 pt to its right-hand side, so the order of the day reads from the direction marks.
- Dark and light: pin bitmaps are keyed by colour scheme, and the map configuration is not. Acceptance: changing the appearance re-renders the visible pins within one frame and leaves the camera and the selection untouched.
- `annotation.title` is set for VoiceOver ("Mesa Arch, sunrise 7:24 AM tomorrow, score 58, Good"); no system callout is shown (`canShowCallout = false`).

### 3.3 Clustering

Iter makes every cluster itself (`PinClusterer`, `ClusterEngine`, in `IterMap/Core`). MapKit clusters nothing: no annotation view has a `clusteringIdentifier`. MapKit's own clustering was the first design and Iter's the named fallback; in phase 1 MapKit re-formed clusters while the map slid and, at 2,000 result pins, held the main thread for most of each frame, so the fallback is the design (MAP-PERF.md).

1. The clusterer groups the places of one family (results; saved places and own spots; the active day's stops; other days' stops) whose pictures would collide at the most zoomed-out scale of the zoom bucket (a quarter of a zoom level), under the best-ranked of them, the seed. What it guarantees: no two groups of a family overlap anywhere in the bucket; families never merge; results and saved places keep clear of stops, leg labels and the selected pin; every place is in exactly one group. A lone place reserves its own picture's size (a stop its circle, not the capsule its cluster can be). A cluster is drawn at its seed, never at a centroid, which would break the no-overlap guarantee, and its id is its seed's. `ClusterEngine` hands MapKit, as ordinary annotations, the groups near the camera (the visible rect grown by half its size), **at most 250**, coarsening a bucket at a time where the visible rect alone holds more, and hands over again only when the camera leaves that window or crosses a bucket.
2. The selected annotation is never in a group, is `.required` with `zPriority = .max`, and no group or label is drawn over it.
3. Saved places and own spots group only with each other, and no result is drawn over one: this is how "saved places are never clustered away" is met (O14). A stop cluster names its stops and never counts them (3.2), because a count in a stop's own style cannot be told from a stop's number.
4. Tapping a cluster zooms to its members with the framing insets of 3.7. If the members would still collide at the closest zoom (within about 30 m of each other), the panel shows them as a list titled "3 places here" instead.
5. Groups depend only on the places, the zoom bucket and whether the map is turned or tilted, never on the viewport: nothing regroups while the map slides, turns or stays in its bucket, and zooming in and back out returns the same clusters. Iter adds no animation of its own; a hand-over is one removal and one addition in the same run-loop turn. **A tilted or turned map** (more than half a degree of either) is clustered at the smallest scale of the map's projection over the view, with each picture taken as the circle through its corners, which holds whatever the heading and pitch: a tilted map therefore clusters a little more than it strictly needs (a 72 × 42 chip is given 83 × 83), and a north-up flat map uses the exact boxes. Turning does not regroup; tilting regroups a bucket at a time, as zooming does. At 75° no scale keeps the strip by the horizon clear.
6. Proven at 2,000 result pins by budgets P6 to P8 (section 10).
7. **No drawn leg ends in empty map.** At every zoom each end of a drawn leg lies under the picture of a stop or of a stop cluster: the end of a leg's path that is at a stop inside a cluster is **replaced** by the cluster's coordinate, not added to, so the line never turns at the member's own place (a routed path keeps every other point), and a leg whose two stops are in one cluster is not drawn, nor its label or direction mark.

### 3.4 Overlays

Bottom to top. All are `MKOverlay`s with renderers; none is a SwiftUI view.

| Overlay | Geometry | Style | Level |
|---|---|---|---|
| **Weather imagery** | `MKTileOverlay` subclass fed by an `ImageryLayer` (E10); `canReplaceMapContent = false`; `minimumZ` and `maximumZ` from the layer | Radar alpha 0.6; Yesterday's Cloud alpha 0.75 | `.aboveRoads` |
| Daylight | the existing terminator polygon and line (`DaylightTerminator`), ported to `MKPolygon` and `MKPolyline` | night side `sky/night` at 0.25; line 1 pt | `.aboveRoads` |
| Search area | the area's rings as `MKPolygon` | no fill; 1.5 pt ink dashed 6 4 over a 4 pt casing | `.aboveRoads` |
| **Route, active day** | one `MKPolyline` per leg from the stored road path | 7 pt `map/casing` under 4 pt `route/active`; the selected leg 5 pt | `.aboveRoads` |
| Route, other days | same | 3 pt `route/inactive`, no casing | `.aboveRoads` |
| Route, estimated | straight segment | the same widths, dashed 4 3 | `.aboveRoads` |
| Go: driven part | the part of the leg behind you | `route/inactive` | `.aboveRoads` |
| **Light direction** | `MKGeodesicPolyline`s from the selected place | below | `.aboveLabels` |

A leg's ends follow the clusters (3.3 point 7): an end at a stop inside a cluster is replaced by the cluster's coordinate, under its picture, and a leg whose two stops are in one cluster is not drawn, nor its direction mark and label.

**Light direction** draws for the selected place and the selected day when "On Map" is on:

| Line | When | Style |
|---|---|---|
| Sunrise bearing | always | 2.5 pt `map/sun` over a 5.5 pt casing, solid |
| Sunset bearing | always | same |
| Sun now, or at the scrubbed time | sun above the horizon | 4 pt `map/sun`, solid, ending in a 10 pt sun dot |
| Moonrise, moonset | moon illumination over 10 % | 2 pt `map/moon`, dashed 2 5 |
| Milky Way core at its best time | night window selected and the core visible | 2 pt `map/moon`, dotted 1 4 |

Each line runs from the place for 0.42 of the visible map's shorter side, recomputed when the camera settles (never during a gesture), and ends in a label annotation. The lines hide when the visible span exceeds 300 km, because they would mean nothing at that scale.

**Imagery states.**

| State | What shows |
|---|---|
| Loading | The plate reads "Radar · loading…"; the map is drawn without the layer |
| A tile fails | That tile stays empty (`loadTile` returns no data; nothing is drawn in its place) |
| The layer fails outright (3 tile failures in 10 s, or no valid time) | The layer turns itself off; the plate reads "Radar is not available right now" for 6 s with Retry, then leaves |
| Out of date (radar frame over 20 min old; the cloud image not yesterday's) | The plate takes the warning role: "Radar · 12:20 PM · 41 min old" |
| Offline | The toggles are disabled with "Needs a connection" |
| Outside coverage | The toggle is disabled with the reason |

**Imagery honesty.** While an imagery layer is on, a solid plate (card fill, `footnote`) sits at the map's top-leading corner inside the safe area: "Radar · 1:00 PM · IEM NEXRAD" or "Cloud · yesterday, Sun 6 Dec · NASA MODIS". Tapping it opens Sources. Outside a layer's coverage the toggle is disabled with the reason.

### 3.5 Controls

One `GlassEffectContainer` holds every map control on a platform (custom glass cluster 1 of 2). Each control is a SwiftUI `Button` with `.glassEffect(.regular.interactive(), in: .capsule)` or `.circle`; symbols are monochrome (G10). They act through `MapSession`.

| Control | iPhone, iPad | Mac | Behaviour |
|---|---|---|---|
| Stack: Map Modes, Location, 2D/3D | One capsule, 44 wide, three 44 pt cells with hairline dividers. Top-trailing: 12 from the trailing safe edge, 8 under the top safe edge | Same capsule at 36 pt cells: 12 from the visible map's trailing edge, 12 under the toolbar | Map Modes opens the menu (2.7). Location cycles Off → Follow → Follow with Heading (Mac: Off → Follow), using `setUserTrackingMode`; its symbol is `location`, `location.fill`, `location.north.line.fill`. 2D/3D sets pitch 0 or 55 |
| Compass | 44 circle, 8 under the stack, only while heading ≠ 0 | 36 circle above the zoom capsule | A needle rotated by the heading; tap returns to north. Appears and leaves with `glassEffectTransition(.materialize)` |
| Zoom | none (pinch) | One capsule, two 36 pt cells (+, −), bottom-trailing, 12 above the bottom safe edge | `setCamera` at half or double the distance |
| Scale | none | system: `showsScale = true` | |
| Search This Area | A 44 high capsule, top centre, 8 under the top safe edge (custom glass cluster 2) | not on the map: a row in Results | Materialises when the map has moved off the searched area; runs `FindModel.searchHere()` |
| Move banner | Replaces Search This Area while moving a pin | Same, top centre of the visible map; the place card hides while it shows | Coordinate, Cancel, Done |

The built-in `MKMapView` controls are all off: `showsCompass = false` on both platforms; `showsUserTrackingButton = false` and `pitchButtonVisibility = .hidden` on iOS; `showsZoomControls = false` and `showsPitchControl = false` inside `#if os(macOS)` (they do not exist on iOS) so nothing is drawn twice.

Glass count per screen: iPhone 2 (stack, Search This Area or Move banner). iPad 1. Mac 2 (controls, place card). Never more (G2).

### 3.6 Camera rules

`MapSession` sends a `CameraCommand` with a reason. `IterMapView` runs it with `setVisibleMapRect(_:edgePadding:animated:)` or `setCamera(_:animated:)`. Under Reduce Motion every command runs unanimated (G33). A command is held until the map has a size and the shell has set its insets; then the latest command of each reason runs, in order. A shell with nothing over the map sets zero insets, so its commands are not held for ever.

**What moves the map** (a closed list):

| # | Event | Movement |
|---|---|---|
| 1 | First launch of a window | The last camera for that window if stored, else your location at a 60 km span, else the system default. Once per window: never again when the map view is re-made (the iPad crossing between compact and regular width) (R10-7) |
| 2 | A search is submitted | Frame all results, **always**, whether or not they are on screen already, in **one move**, made once the results have held still for 250 ms (the settle of "A framing holds"), however many arrive in that time. While that framing holds, a later change to the results frames again after the same settle, and the same results again move nothing. After the user has moved the map, results that only add to those last framed (a late result) move nothing, and results that do not contain them (another search, a narrower filter) frame. No results frame nothing and forget what was framed |
| 3 | A row is chosen in the panel | If the pin is outside the framing area: pan until it is inside, keeping the zoom. Never zoom out. If the span is over 200 km: zoom to a 20 km span around it |
| 4 | A pin is tapped on the map | No movement, unless the panel or a control covers it: then the smallest pan that uncovers it |
| 5 | The panel changes detent, or the Mac card appears | Only if the selected pin would be covered: the smallest pan that uncovers it. **A framing on its way is never replaced by this pan** (R10-6): while a fit has been issued and the map has not settled on it, a change of the framing area applies the fit again, and the reveal waits for the fit's own settle, then runs on the camera the fit leaves |
| 6 | A trip is opened | Fit the whole trip once: every stop's picture, not only its coordinate |
| 7 | A trip day is chosen | Fit that day, unless all of its stops are already visible |
| 8 | A leg is chosen | Fit the leg |
| 9 | A cluster is tapped | Zoom to its members |
| 10 | The location button, ⌘L | Follow, as in 3.5 |
| 11 | Zoom, rotate and pitch commands and keys | As commanded |
| 12 | Move Pin starts | Centre the pin in the visible map |
| 13 | Go starts, then while following | On entering Go: one framing command for you and the next stop inside the framing area (built in phase 1). While following (phase 2): keep you and the next stop framed, re-framed at most every 10 s and only when you have moved 5 % of the span. A gesture stops following until Location is tapped |
| 14 | A day or window is chosen on the place card | No movement; the light direction redraws |

**Visible means the whole picture.** In rules 3, 4, 5 and 7 a pin is visible when its whole picture, or the picture of the cluster that holds it, lies inside the framing area (the map less the insets, 3.7) with 8 pt to spare: a coordinate on screen is not a pin on screen. The skip in rule 7 is judged on the pictures as they are drawn now; rule 2 has no skip.

**A fit is solved, not estimated.** Every fit (rules 2, 6, 7, 8, 9 and 13) is worked out against the pictures as they are drawn at the zoom it ends on: the places are clustered at that zoom (3.3) and measured on their real bitmaps, the zoom is the finest at which their union fits the fit's room, and the union is centred in the framing area. The union is the **ink**: a selected pin's name counts at its own laid-out width, up to its 160 pt cap, not at the width the bitmap reserves for it (R10-8). In the dimension that decides the zoom no more than about 24 pt remain beyond the room, more only where the next finer zoom would change what is drawn so that it no longer fits. **A fit's room is the framing area inset by 40 pt**; the pan rules (3, 4 and 5) keep 8 pt. Reason: two results fitted to 8 pt sit in opposite corners of the map, one beside the controls and one on the Maps mark. (As built since 681f3dfb. Measured by worker Y on the phone at the small sheet: Results sit 60.0, 278.7, 116.7 and 282.9 pt from the free map's left, top, right and bottom, the right including the 72 pt control column; the Mac is not shot, the screen being locked.) **A fit's closest zoom** is `CameraFit.defaultMinimumSpanMeters`, 1,100 m: about 1,476 m across on the phone at the small sheet (computed, not shot).

**A framing holds.** A fit that frames content (results, a trip, a day, a leg, a cluster, Go) is the camera's framing until the user pans, zooms or rotates the map, or another command moves it; a new fit replaces it. While it holds, a change of the framing area (a sheet's detent, the Mac card floating or docking, an inspector opening or closing, the window resized, the device rotated, Split View or Stage Manager) applies the framing again to the free map as **one** animated move (unanimated under Reduce Motion), once the area has held still for 250 ms: a drag through any number of intermediate insets makes one move. A framing of results also waits until its content has held still that long. Rule 1's first-launch camera frames nothing the user asked for and is never applied again. With a pin selected and no framing on its way, rule 5 alone applies: the smallest pan that uncovers it, never a zoom and never a new fit. While a fit is held, or has been issued and the map has not yet settled on it (whether or not it shows the selected pin, and at any time in the session, not only at launch), the framing is applied again to the new area once it has held still, and rule 5's reveal waits for that fit's own settle (R10-6).

**Before the map is ready.** A command a shell issues before the map has a size and its insets (Go's selection and start, a trip's or results' fit) is held and runs when they arrive, in either order; the shells do not wait for the map. The settle that ends the map's own first layout is not a user's move: it ends neither Go's following nor a framing (only a settle reported as the user's, once the map is ready and after that first one, does). A change of the map's size is never the user's move: the framing is applied again, and Go keeps following (R10-6). A search made while Go runs is not framed when Go ends (R14-7). A framing area under 120 pt wide or high frames nothing: the fit waits and is applied when the area is usable. If what was framed is no longer shown (the trip was closed), the camera stays.

**What never moves the map:** data arriving (scores, drive times, conditions), a refresh, a timer or countdown tick, re-sorting, a filter chip, the Map Modes menu, opening or closing a modal sheet, hover, scrolling the panel, and the user's own detent drag when nothing is framed or selected (while a framing holds, the drag re-applies it once, as above; with a pin selected, rule 5 applies).

### 3.7 Safe areas, the Apple Maps mark and the legal link

The map view always fills the window. Its insets are set from the surfaces over it, so that MapKit places the mark and the Legal link itself and Iter never draws over them (G36).

| Platform | Inset for the mark and Legal | Framing area for the camera |
|---|---|---|
| iPhone | `directionalLayoutMargins.bottom` from the sheet's top at the **lowest resting detent of the panel's current root**, read from the sheet's frame at rest: on Home the top of the inset pill (1.2), while Go is the root the top of the tray (its measured height, up to 280). The mark's ink sits **10 pt** above it. MapKit pads its ink 8 pt inside the margin it is given (measured alike on iPhone iOS 26.5 and 27.2 and the iPad on 26.5), so the margin is the distance less 8: **96 on Home**; in Go the tray is its measured height, so the margin follows it: **216.4** in REVIEW-5's iPhone shot (`layoutMargins.bottom`, the mark's inset 182.4 + the safe area 34; the reviewer's measurement, iOS 26.5, 402 × 874). The reviewer measured the clear gap between the mark's last ink row and the surface's first row at 29 device pixels at 3x, **9.7 pt**, on Home and in Go alike; edge to edge (ink bottom 649.3 pt, tray top 659.3 pt) it is 30 pixels, 10.0 pt. MapKit places the mark on whole pixels, so the 10 pt gap is judged edge to edge to the device pixel, and 9.7 pt clear passes. It changes only when the root changes or the text size changes, and it does not follow the sheet upward, so the mark is covered only while the sheet is raised, as the HIG allows. Wireframes 01 and 07 | The map above the sheet's current top when the detent is small or medium, less 16 on every side, less the control stack's column on the trailing side. At large the last medium area is kept |
| iPad, regular | leading = sidebar width when the sidebar is shown; trailing = inspector width when shown. The inspector overlays the full-bleed map (the map view spans the window); the shell passes the part of it the inspector covers as the trailing inset (400 pt on the 13-inch iPad at 1032 pt, sidebar hidden or shown), and the system's safe area carries that width only while the sidebar is hidden. Measured on the 13-inch iPad, iOS 26.5, 1032 pt wide, in portrait; landscape and the 1376 pt layout are not measured (O-l) | The map between them, less 16, less the control column |
| Mac | `additionalSafeAreaInsets` on the `MKMapView`: top = toolbar height; left = sidebar width, plus card width + 12 while the floating card shows; right = inspector width | The same rectangle, less 16, less the control column |

- The insets are read from the surfaces' real frames (a `GeometryReader` on each), not from constants.
- **The camera is worked out from the area MapKit itself reports as visible** (`visibleMapRect`, which MapKit measures inside the map's safe area or layout margins, the same insets that place the mark and the Legal link). The framing insets are measured from the view's edges and are never handed to MapKit as padding, so no inset is counted twice. The framing area is the larger, edge by edge, of the shell's framing insets and what MapKit leaves out of its own area plus 16 pt and the control column: so the iPad inspector's measured overlap is the framing area's trailing inset even where the shell passes none.
- That `MKMapView` on macOS places the mark by `additionalSafeAreaInsets` is the documented meaning of the property but was not run here. Check in phase 1 (`mac-find-place-card` render). If the mark does not move, the fallback is to end the map view at the sidebar's trailing edge on Mac; nothing else in the spec changes.

**Acceptance for the map layer.**
1. Moving between Home, Results, a place, a trip and Go never recreates the map (one `MKMapView` instance per window for the window's life, asserted in a hosted test).
2. With the panel at any resting detent, the selected pin and its name are fully inside the framing area.
3. The Apple Maps mark and Legal link are fully visible at the small detent on iPhone, on Home and while Go is running, and, on Mac, with the sidebar, the card and the inspector all showing.
4. With 2,000 sample pins no two visible annotation frames overlap by more than 2 pt at five scripted camera positions.
5. Dragging the map, then letting a score refresh arrive, leaves the camera where the user put it.
6. The route for a leg with a stored road path follows the road; only "Estimated" legs are straight and dashed.

---

## 4. Components

All in `IterUI` unless marked. Every component takes plain values, has a preview with sample data, and has a component snapshot in light, dark, Increase Contrast and one accessibility size.

### 4.1 ScoreChip (reworked)

One unit: window symbol, time, score, on the ramp fill. It is content, never glass.

| Size | iOS, 24-hour / 12-hour | Mac, 24-hour / 12-hour | Layout | Type |
|---|---|---|---|---|
| Compact | **64** × 28, corner 9 | **56** × 24, corner 8 | symbol, score in a row; no time | symbol 13 [12]; score `subheadline` bold [11 pt bold] |
| Regular | 99 / **119** × 40, corner 12 | 82 / **99** × 34, corner 10 | symbol over time at the leading side; score trailing | time `caption2` semibold (11) [`caption`, 10]; score `title3` bold (20) [15] |
| Large | 148 / **170** × 56, corner 16 | 119 / **139** × 44, corner 13 | same | time `footnote` semibold (13) [11]; score `largeTitle` bold (34) [26] |

- **Width.** A chip's width is fixed by the clock format and the size, not by its own text: `ScoreChipMetrics.width(size:timeStyle:)` measures the widest time the format can show ("10:40 AM", or "20:40") once per text size, and **the score column is as wide as "100" at every size**, so every score in a column of chips ends on one right edge whatever its digits. The figures above are the built ones at the default text size. The time is never shortened and its type is never reduced to fit.
- A compact chip has no time, so the line beside it must say the window, the time and the day ("Sunrise 7:24 AM tomorrow").
- The chip scales with Dynamic Type up to `accessibility1` and is capped there (`dynamicTypeSize(...DynamicTypeSize.accessibility1)`); at larger sizes the row beside it also states the same facts as a line of text ("Sunrise 7:24 AM tomorrow · 58 Good"), which is the large-text alternative T1 asks for.
- The time on a chip is the instant the window **starts** (6.4). The symbol names the window.
- **Text colour** is chosen from the fill's luminance, in both appearances: ink `#1E0F0A` when the fill's relative luminance is 0.21 or more; black when it is 0.179 to 0.21; white below 0.179. This holds 4.5:1 at every score (section 5.5). It replaces the switch-score tokens.
- **States.**

| State | Drawing | Words nearby |
|---|---|---|
| Normal | fill, no stroke; a hairline when the score is under 45 | |
| Loading | symbol and time, "–" for the score | |
| No forecast | card fill, hairline, an en dash in the score's place at regular weight | "No forecast" |
| Low confidence, or a quick forecast | 1 pt dashed ink outline (dash 3 2). No fading. A quick forecast is a score from a forecast that is not yet complete (`WeekCell.isProvisional`, `FindScore.isQuick`, a headline whose tier is not complete) | "Low confidence" or "Quick forecast" on cards and rows that have room; never "High confidence" beside a dashed chip |
| Stale | a 12 pt clock badge at the top-trailing corner | "as of 6:29 AM" |
| Selected (in a grid) | 1.5 pt ink outline | |
| Increase Contrast | 1 pt ink outline on every chip | |

- The **day word** is not inside the chip. It sits under it (`caption2`) on rows and cards whenever the window's day is not today in the place's zone. The zone's abbreviation follows it when **the place's clock offset differs from the device's at that instant** (offsets are compared, not zone names: `FindScore.zoneAbbreviation(comparedTo:)`), as in "tomorrow · PST". The chip itself never carries a zone.
- **A time whose zone is an estimate** (`FindScore.zoneIsEstimate`; `PlaceZone.Basis.estimate`). The instant is exact; only the local clock it should be read on is a guess, and that guess can be an hour out. No chip state in the table below fits (the dashed outline means the score is uncertain or not yet final, the clock badge that it is old), so the chip is drawn as normal and **the caption always names the offset the time is shown in**: "tomorrow · GMT−7", and "GMT−7" alone when the day is today. That statement is exactly true. When a better basis arrives (the reverse lookup on selection, `.lookup`), the time is redrawn in the place's zone with `motion/numeric` and the caption returns to the ordinary rule; nothing else moves. VoiceOver: "Sunrise, 7:24 AM tomorrow at GMT minus 7, local time zone not confirmed, score 58".
- VoiceOver: one element, "Sunrise, 7:24 AM tomorrow, score 58, Good, high confidence"; "quick forecast" in place of the confidence while the score is quick.
- API: `ScoreChip(kind:time:score:size:state:)`; `WindowSymbol` is kept as it is.

### 4.2 StatusLabel (new)

Symbol, word, role colour: `Label` with `.labelStyle(.titleAndIcon)`. `footnote` on timeline rows, `headline` in the Go tray and on the Lock Screen; semibold for warning and danger. The words are the list in 6.3 and nothing else.

| Role | Symbol | Colour | Used for |
|---|---|---|---|
| ok | `checkmark.circle` | `text/primary` | Fits, On time, At stop, Confirmed |
| warning | `exclamationmark.triangle` | `status/warning` | Tight, Nearly time, Leave now, Estimated, Stale, a source that did not answer |
| danger | `xmark.octagon` | `status/danger` | Does not fit, Late, Missed, failed |
| info | `info.circle` | `text/secondary` | No forecast, Offline, Sample, Quick forecast |

### 4.3 PlaceRow and TripRow (new)

**PlaceRow** (Home's saved places and Results, on iPhone, in the iPad sidebar, and Results in the Mac sidebar). One rule everywhere.

- **Layout.** A 36 pt circle with the category symbol, 12, the text column, 10, then the **regular** chip with its day word under it, the pair centred on the row's height. (Mac: no circle; the Mac regular chip.) The circle is a decoration: it grows with the text up to `accessibility1` and stays 36 pt from there, and from `accessibility3` the phone row draws no circle and no symbol, so the figure line has the row's width. The text column is the row's width less 48, 10 and the chip. With a 12-hour clock at the default text size that is 193 pt on a 402 pt phone and 166 pt on a 375 pt phone at 16 pt margins, and 16 pt less wherever the sheet floats inset.
- **Three text lines at most.**

| Line | Style | Behaviour | Content |
|---|---|---|---|
| 1. Name | `headline` | Up to two lines, then shortened at the tail | The place's name |
| 2. Figure | `subheadline`, secondary | **One line, always whole: never wrapped, never shortened** (`lineLimit(1)` with `fixedSize(horizontal: true)`, chosen by `ViewThatFits`) | By the drive's state (6.1). Routed (`DriveTime.basis` `.typicalTraffic` or `.liveTraffic`, not `isEstimate`): "38 min drive · 28 mi" when both parts fit whole, otherwise "38 min drive". An estimate, pending or failed (`.straightLine`, or `isEstimate`): "about 38 min drive", with no distance. With no location the line is absent |
| 3. Detail | `footnote`, secondary | One line, shortened at the tail. **Dropped when the name takes two lines** | Saved places: the locality ("Canyonlands National Park, UT"). Results: kind and source count ("Arch · 1 source", "Viewpoint · 2 sources"), led by "Low confidence · " when that applies (the dashed chip's reason, 4.1); while the score is quick, "Quick forecast · " and the kind, with no source count ("Quick forecast · Arch"), and by an 11 pt `bookmark.fill` (accessibility label "Saved") when the place is in the library |

- A row is therefore at least 76 pt high with three lines and 64 with two [Mac: 64 and 48].
- **Dividers** between rows start at the row's text edge at every size, so they move with the text when the circle goes (from `accessibility3`). No row has more than three text lines, and nothing but line 1's overflow and line 3's tail is ever cut.
- The row carries nothing else. The words "Confirmed", "Single source" and "Saved" belong to the place card's facts line (6.3).
- The chip on a row is always the regular chip. The compact chip is for places with no room for a time: a list row whose second line states the window, time and day, the timeline's stop module, the Go tray. A compact chip on these rows would move "Sunrise 7:24 AM tomorrow" into the text column and push the locality or the kind out of it.
- VoiceOver reads every value whole, whatever is shortened on screen. From `accessibility1` the chip moves under the text and the row states the chip's facts as a line of text (4.1).
- Measured at the default size (SF, points): "about 38 min drive" 129; "about 16 h 32 min drive" 161; "38 min drive · 28 mi" 136; "1 h 52 min drive · 81 mi" 157; "16 h 32 min drive · 719 mi" 175; "16 h 32 min drive" 118. So a 402 pt phone shows drive and distance for every sample row, and a 375 pt phone drops the distance on the longest one.

**TripRow.** At least 60 high [Mac: 44 for the next trip, 28 for the rest]. A 36 circle with the route symbol; name `headline`, one line, tail-shortened; dates and stops `subheadline`, one line; trailing, on the name's line, "today", "tomorrow" or the start date with its year when that is not the current year ("Jan 22, 2027").

Rows are `Button`s with a plain style inside a `List` or `LazyVStack`; selection is the system list highlight in the sidebar and `selection/fill` in the iPhone sheet.

### 4.4 Timeline rows (new; replace the Trip Builder cards)

A day is a column of rows on a spine. iOS sizes, Mac in brackets. The times and the spare figure are the scheduler's, defined once in 6.4.

- **Lanes.** The time lane is the advance width of the widest time the clock format can show at the current text size, measured once ("10:40 AM" in `body` semibold): 78 [62] with a 12-hour clock at the default size (76 [60] were the estimates), 52 [42] with a 24-hour clock. Times are right-aligned in it and are never shortened or set smaller to fit. The spine centre is 20 [18] after the lane, so it stands 114 [92] pt from the panel's edge (16 + 78 + 20; Mac 12 + 62 + 18), and the stop's number plate (radius 13 [10]) clears the times' ink, which ends about 1.5 pt inside the lane, by about 8 [9] pt; the spine is a 2 pt `separator/default` line. **One content edge:** every row's text, and the stop module's leading edge, start at the plate's radius plus 8 [7] after the spine centre, at every text size (the plate scales with the text; rings and dots stay on the spine). From `accessibility2` the lane collapses and each time sits above its row's content, on the same content edge as every other row (the stop's time is not indented to its module's inner edge).
- **Rows.** Heights are minimums. Each row's time is the time above it plus the duration shown between them (6.1).
- **One instant, one row** (R7-3). No two rows show the same moment. A stop with no fixed time has no row for its arrival: its module's "about" time is the arrival. A stop with no time spent at it (a dwell of 0) has no Leave row when the leg after it is timed forward: the next Drive row follows its module. The arrive-type row that remains is the Park row, with its margin, before a bound stop or a stop timed backward (D3), where the park time differs from the time the module shows. The day's last arrival is the Day pane's pair (2.5), not a row.

| Row | Height | Time in the lane | Spine | Content |
|---|---|---|---|---|
| Leave | 52 [38] | `StopSchedule.leaveBy` (it includes the margin, E21), `body` semibold [13 semibold] | 10 pt ink dot | "Leave Mesa Arch" `headline`. Under it one line, by the leg's rule (E7): a StatusLabel from 6.3 when there is a deadline check (**Fits**, **Tight · 4 min spare**, **Does not fit · short 9 min**); otherwise secondary text with no symbol: "Latest time to leave" (after an overnight stay, for the first leave of a day, or for the trip's first stop from a start place), "No fixed arrival" (into a stop with no fixed time, timed forward inside a day: you leave when the previous stop frees you; absent after a stop with no time spent at it, whose module the Drive row follows), "Day start" (a departure at the day's start: the leave-by equals the stop's `dayStart`, E25), "No rest" (the day's flexible opener left after the day start, when the previous stop freed you: `dayStart` set, no margin, the leave-by after `dayStart`; in the timed-back case the row already carries its fit word and "Short by …" and gets no second caption), "Evening before" (an evening-before drive). A time on another date than the day's carries the short weekday (6.1, Time inside a day) |
| Drive | 36 [26], and 16 [13] more for each line under it (R19-11) | none | the spine is dashed (2 on, 4 off) for the whole stretch from the Leave dot (or the plate of a stop with no time spent at it) to the Park ring (or the plate of a stop with no fixed time), which is the drive; a 22 [18] pt circle with the car symbol sits on it | "57 min · 41.0 mi" `subheadline` medium, secondary: the duration is the time it ends at minus the time it starts at, as displayed (the Park row's, or a flexible stop's "about" time); the distance in tenths (6.1). Trailing: the basis, "With traffic", "Typical traffic", "Estimated" or "Sample" (`footnote`). **Lines under it** (`footnote`, secondary; **a row of their own after the drive row**, not a slot inside it, because a leave and its drive are one spoken element and a line inside it could not be reached by VoiceOver (R19-11); the timeline mapping carries the drive's index, and the trip-costs team's `DriveFuelLines` fills it, R14-2), each one line: the leg's fuel, always exactly "5.5 gal · $17.04 at $3.098" (with no price, "5.5 gal · no price" and **Add Price** beside it: borderless, tinted, in the line's `footnote`, its 44 [28] target taken by padding inside the label as `TimelineTap` does, so the line stays one line; it focuses the Costs bar's Your price field and scrolls to it, R12-3; while the leg's regional price is being fetched, "5.5 gal · –" with no Add Price); the price's source and date, "Libby, entered Jun 11", **only when the sources differ inside the row's day** (6.6, R7-2), wrapped after its comma where the column is narrower than the line; "Enters PDT (−1 h)" when the drive crosses into another clock offset, with or without a vehicle. The fuel lines are absent without a vehicle and while the drive loads. No lane time moves |
| Park | 34 [24] | `leaveBy` + the drive: when you park if you leave at leave-by, `subheadline` secondary | 7 pt ring | "Park · 10 min margin" `subheadline`: the margin is `StopSchedule.safetyMargin`, shown as the time between this row and the next. A drive into a flexible stop timed forward has **no Park row**: the stop's "about" time is its arrival (R7-3). Into a flexible stop timed backward (it opens a day, E8 a): the margin, as for any deadline. With no walk-in recorded, a second line in secondary text: "walk-in time not set" |
| Walk in | 34 [24] | `arriveBy` | ring | "Walk in · 50 min". Absent when the walk-in is zero or not set (Set up then starts at `arriveBy`) |
| Set up | 34 [24] | `setUpBy` | ring | "Set up · 20 min" |
| **Stop** | 80 [58]; 98 [72] with the terrain line | `window.start`, `body` semibold | 26 [20] pt `accent/emphasis` plate with the stop number. **Every stop's plate shows its number**, whatever its kind, as the map's pin does (3.2, R5, R7-4); only the lodging shows a bed and the start place a house, and a skipped stop has a hollow ring with no number. The kind's symbol leads the name in the module | A module (fill `background/module`, corner 14 [10]) on the content edge. Name `headline`, with the **compact** chip (64 [56] wide) trailing on the name's line (the lane already shows the window's start, so the chip repeats no time). Under them, across the module's full width, **one form for every window**: the window's name (6.4), then when its light ends: "Sunrise · until 8:07 AM", "Golden hour · until 4:56 PM", "Blue hour · until 5:26 PM", "Night · until 9:31 PM" (`footnote` secondary). "Until" is the end of direct light: the terrain-adjusted end when the skyline cuts the window (E24), so Delicate Arch on Thu, Dec 10 reads "Golden hour · until 4:46 PM". **Terrain line**, only when the skyline changes the window: `mountain.2` 12 pt [10], then `footnote` secondary, one line: "Ridge hides the first 9 min" (a morning window; Mesa Arch on Thu, Dec 10, 7:25 AM to 7:34 AM) or "Ridge hides the last 10 min" (an evening window; 4:46 PM to 4:56 PM). The minutes are the difference of the two clock times as displayed (6.1), not the engine's seconds rounded. Neither line is shortened; the window line wraps at its separator only if the module is narrower than the line. From `accessibility1` the chip moves to its own line under these, at its capped size: the score is never dropped |
| Spare | 34 [24] | the previous stop's `departAt` | ring | "Spare 5 h 50 min", secondary: `leaveBy − departAt`. Shown when it is 10 min or more; a smaller spare is the Tight status on the Leave row instead. Absent where the leg has no deadline check |
| Fixed-time lodging or waypoint | 80 [58] | its fixed arrival | a bed for the lodging; the waypoint's number (R7-4) | "Lodging in Moab · by 9:30 PM". The leg into it is Leave, Drive and Park with its margin, as for any deadline |
| Flexible stop (lodging, waypoint, or a Sight, Food, Fuel or Rest stop), timed forward (inside a day, or from the day start, E25) | 80 [58] | "about" and the estimated arrival | a bed for the lodging; every other kind its number | "Fuel in Hanksville · no fixed time · 20 min stop". No margin, no spare, no fit word; its light is on its card (Light here, 2.4), not on the row; the Leave row into it reads "No fixed arrival". No Park row before it; with no time spent at it (Montana's Sandpoint), no Leave row after it: "about 10:53 AM PDT", "Sandpoint · no fixed time", then the drive to Spokane (R7-3) |
| Flexible lodging or waypoint that opens a day, timed backward (E8 a, E21) | 80 [58] | its arrive-by, with no "about" | the same plate | Drawn as a planned stop, with the same module: the drive into it ends in a Park row with its margin, and the Leave row into it reads "Latest time to leave" (the day's first leave), with no fit word and no spare. Friday in the sample: leave 12:44 PM, 2 h 6 min, Park 2:50 PM · 18 min margin, Fuel in Hanksville 3:08 PM, 20 min stop, leave 3:28 PM |
| Overnight | 80 [58] | arrive time | plate with a bed | "Lodging in Moab", "Overnight"; on a night with no stay (2.5, Nights: no stay covers the day's night, on a day before the last), a **Find a Place to Stay** link at the day's end (phase 3; it replaces the Find Hotels hand-off). It does not show on a night an earlier stay covers, such as the second night of a 2-night stay, nor on the last day's night |
| Skipped stop | 44 [32] | none | a hollow plate in `map/pinInactive`, no number | The stop's name in secondary text and "Skipped" (`footnote`); no time, no chip. It sits in its place in the order, on the dashed stretch of the leg that bridges it, after that leg's Leave row; the bridged leg is one Drive row (E25 g). Skipped stops are not numbered, here or on the map |
| Transfer | as Leave plus Drive | | | By the effective rule (E8). Morning of: the shoot day's first Leave row, under that day's title: "Leave Lodging in Moab" over "Latest time to leave", with 6:08 AM in the lane. Evening before: "Evening before · arrive about 6:40 PM" on the previous day. A menu chooses Evening Before or Morning Of. The sentence "Leave by 6:08 AM · Thu, Dec 10" (E8 c) is the one-line form, for VoiceOver and notifications |

- The scheduler does not model the walk back to the car, so the timeline has no walk-out row (O20).
- Status from E7, only where `rule == .deadline`: Fits is `spareSeconds ≥ 600`; Tight is `0 ≤ spareSeconds < 600`; Does not fit is the scheduler's `.driveDoesNotFit(shortBySeconds:)`. An evening-before drive shows Does not fit only when the scheduler raises that issue (the drive would end inside the margin before the next morning's arrive-by); otherwise it has no fit word.
- The arithmetic opens from the status, or from the Leave row when there is none, as a popover (Mac, iPad) or a disclosure under the row (iPhone). It lists, in the engine's order, each part labelled: window start; − set up; − walk in; − **margin** ("5 min + 10% of the drive"); − drive; = leave by; the time the previous stop frees you; spare.
- Reorder: stop rows drag (`.draggable`, `.dropDestination`); the handle is the whole row on Mac and an Edit mode on iPhone, with the system grab handle on stop rows (2.5, Edit; R22a-3). A stop row's context menu and VoiceOver actions move it up, down or to another day, or remove it (2.5, Stop actions).
- VoiceOver reads a leave and its drive as one element: "Leave Mesa Arch by 1:57 PM. Drive 57 minutes to Delicate Arch, with a 10 minute margin. Fits." A drive with its fuel line adds "Fuel 5.5 gallons, 17 dollars 4 cents, at 3 dollars 9.8 cents per gallon" (the one spoken form of a price, R12-8), and the source only where the row shows one.

### 4.5 LightBar (new)

A capsule 12 [10] high showing one local day, midnight to midnight, in the place's zone.

- Segments, from the engine's sun events: night `sky/night` until civil dawn; blue hour `sky/blueHour` to sunrise; golden hour `sky/golden` until the sun is 6° up; day `sky/day`; golden hour from 6° to sunset; blue hour to civil dusk; night. On a place card the events are the place's. On a trip day the morning events are the first light stop's and the evening events the last light stop's (E7), so each label agrees with the stop row it sits above.
- Window outlines: each of the stop's or place's windows as a rounded rectangle 4 pt taller than the bar each side, 1.5 pt ink over a 3.5 pt card-colour casing so it reads on night and day segments alike.
- Now: a 2 pt ink tick over a 4 pt casing, 5 pt taller than the bar each side, **only when the bar's day is today**.
- The capsule's edge: a hairline in `separator/default` in light; in dark a 1 pt casing in the secondary text colour, because the night segment is nearly the dark panel's own colour (1.1:1) and without it the bar does not read as running the whole day; under Increase Contrast a 1 pt ink outline.
- Labels under it (`caption2` [`caption`]), three forms:
  - **sun** (place card, trip day): "12 AM", the sunrise symbol and time under the sunrise, "12 PM", the sunset symbol and time under the sunset, "12 AM".
  - **sun only** (a narrow panel): the sunrise and sunset labels alone.
  - **hours** (where the sun times are stated elsewhere): "12 AM", "6 AM", "12 PM", "6 PM", "12 AM"; with a 24-hour clock "00", "06", "12", "18", "24".
  - none (Go, where the tray carries the times).
- VoiceOver summary: "Light on Thursday, December 10. Sunrise 7:25 AM at Mesa Arch, golden hour until 8:07 AM. Golden hour from 4:14 PM at Delicate Arch, sunset 4:56 PM."
- It is drawn in a `Canvas`; it never animates except the now tick, which moves once a minute.

### 4.6 Other components

| Component | Anatomy and size | States | API |
|---|---|---|---|
| ActionTile | A tile 56 [44] high (a minimum; it grows with the text), corner 12 [8] continuous, 8 apart, equal widths. Inside, centred: the symbol in `body` semibold (17 pt [13]) in a 22 pt [16] high box, 4 pt, the label in `caption` semibold (12 pt [10]), one line, never scaled down. Insets: **4 horizontal, 7 vertical**. Fills: prominent `accent/emphasis` with a white label; normal `.fill.tertiary` on glass (`background/module` when opaque) with a primary label. **Layout rule:** four across when the widest label fits whole in a tile's width less 8; otherwise two rows of two, tiles still 56 high; from `accessibility3` one column of full-width rows 44 pt or taller, symbol beside word in `body`. At the default size "Add to Trip" is 65 pt and "Directions" 61 pt, and a tile is 86.5 pt wide on a 402 pt phone and 79.75 on a 375 (82.5 and 75.75 where the sheet floats inset), so four fit on both. At `xLarge` (label 74 pt) four fit on 402 only; from `xxLarge` (83 pt) it is two by two everywhere | prominent (one per row), normal, pressed (0.8 opacity), disabled (label `.tertiary`), done ("Saved" with `bookmark.fill`) | `ActionTileStyle: ButtonStyle` in `IterUI` (a content-layer fill, not glass). **Not** `.bordered` with `.controlSize(.large)`: its insets cannot be reduced and push a tile past 86 pt. `ViewThatFits(in: .horizontal)` picks the layout, with each label `fixedSize()`; `.hoverEffect(.highlight)` on iPad |
| FactPairs | labelled values on aligned columns: a `caption` label over a `subheadline` semibold tabular value [10 over 11 on Mac]; columns are equal; the one exception is the Next Trip card, whose shares are stated in 2.1; at least 37 [28] high. From `accessibility1` the pairs stack as rows, label leading and value trailing. A pair may carry a **caption** under its value (`footnote`, secondary), and the caption may be an **action** (the Costs bar's Choose Vehicle): `FactPairs.Fact` gains both, defaulted, so every existing call site is unchanged (grant G9). There is no second pair component. A pair can be **tapped**: `FactPairs(onTap:)` (nil keeps today's code path and pixels) and `Fact.isTappable` (default true, read only when `onTap` is set), so one row can hold both kinds (the header's Days opens Summary; Dates, Driving and Distance do not). The tap target is the pair's whole readout, at least 44 pt high on iOS; VoiceOver reads one element per pair (label, value, caption) with the button trait, a caption action its own element; on the Mac each tappable pair takes keyboard focus; the pressed and focused looks are `TimelineTap`'s focus ring and the system's plain pressed look. **In a row that mixes tappable and plain pairs every label sits on one line and every value on one line**: the 44 pt is hit area and row height, never an offset of the text (R12-1) | | `Grid`. Used wherever a plain run of dot-joined facts would otherwise stand: the trip header, the Costs bar, the Day pane, the Next Trip card, the Go tray, the Results foot, the Sky module in Go |
| StatTable (built first in `IterScreens/Costs` by the trip-costs team from kit tokens only; the lead moves it into `IterUI` with gallery references when the kit is next open) | Numeric columns: Summary's By Leg and totals rows. Header row `caption`, secondary; numbers `subheadline` [11 pt] tabular, right-aligned on the decimal point; the first column leading-aligned, semibold; a hairline (`separator/default`) above a semibold totals row; no fills, no stripes, no glass; rows 44 [28] high when they can be tapped. In a narrow width the Drive column goes first, then Lodging (the Total still includes it). A column's total is the sum of its cells as shown | from `accessibility1` each row stacks as FactPairs | `Grid` |
| InlineValueField (as StatTable: `IterScreens/Costs` first, the kit later) | A value that is also an input, beside the figure it changes: a system `TextField` showing "$3.098" in a `.fill.tertiary` rounded rectangle (content, not glass: G1, G5), its edge in the token `control/edge`, which takes `route/inactive`'s values (at least 3:1 on paper and on a module in both appearances; `separator/default` stays a hairline between contents, never a control's only boundary; R15-10), at least 44 [28] pt high, the unit after it in secondary text. Never a pencil-only control. Tap focuses it with the text selected; iOS `.decimalPad` with a keyboard Done; the Mac commits on Return or on losing focus, and Esc restores. Accepts "3.199", "$3.199", "3,199" in a comma locale; three decimals; more decimals than the field shows are refused, never rounded; a grouping separator counts only between groups of three digits ("189,50" and "0,5" in en_US are refused, not read as $18,950.00 and $5.000); digits of any script are read; an emptied field clears that price, a rule of the model (setting an empty price clears it), not of each view (R13-10); $0.500 to $20.000 a gallon, $0.010 to $2.000 a kWh. A value outside them keeps the old one and shows the StatusLabel "Enter a price from $0.500 to $20.000". A new value updates every cost in the same frame. A caption under the field (the Costs bar's "Replaces the regional average on 4 legs", 2.5) is drawn only while it has focus, nothing reserved at rest, grows with the kit's standard animation and none under Reduce Motion, and is the field's spoken hint while focused (R13-3). In the Costs bar, Summary and Trip Settings it sets the trip's own price (**Your price**, order 2 of 6.6) and is remembered as a suggestion, "Use $3.098 (last used)", for trips with no average; on a Fuel stop's card it sets that stop's price (**Price here**, order 1). Each records the grade it was typed for. VoiceOver: the one spoken form of a gas price (section 9, R12-8): label "Gas price", value "3 dollars 9.8 cents per gallon", trait text field; an empty field's value "none entered, per gallon" | idle, focused, invalid | `TextField` |
| LightHere (the trip-costs team's, `IterScreens/Costs`) | The light at one place, from **one derivation**: the place card's module 3, moved into one function that the module and LightHere both call (grant G10); no mapping copy and no second light computation. **Compact** (a road place's card, 2.4): title "Light at Logan Pass" (`footnote` semibold) with the compact chip trailing; the next window, or the window at the stop's planned arrival: its name, start and countdown or day word (`headline`); "8:52 PM – 9:31 PM · sunset 9:31 PM" (`subheadline`); the light bar of that day (hours labels) with the window outlined and the now tick when it is today; the source line. **Go** (7.1): the countdown is the module's display number, and a strip of the next four hours (time, cloud glyph, temperature; 2.4 module 7's columns) sits under the light bar: the hours available from now, up to four; with fewer than one it is omitted, never drawn empty and never another day's hours as today's (R14-4). "Here" is the stop you are at (within 1 km of one of today's stops), else your location, else the last stop passed | loading, no forecast (sun and windows still shown), offline (the cache with its age) | |
| DayStrip | section 2.5: cells at least 81 wide; text 8 from the leading edge; dot inset 6; text and dot at least 4 apart; scrolls sideways when the days do not fit, with the selected day always in view | selected, conflict, today (a dot under the date) | |
| WeekGrid | **Stacked (iPhone, iPad sidebar):** weekday over date above seven equal columns (48.3 pt each on a 402 pt phone, 44.4 on a 375; the module's side padding drops from 16 toward 8 before a column goes under 44). Per window: a label line 18 high (symbol 15, word `footnote`), 4 pt, a row of tiles 28 high and the column's width less 4, corner 8, score `subheadline` bold; 12 pt before the next label. Each cell's target is the full column width and 44 pt tall, centred on its tile; targets run into the label line above, which is not interactive, and never into each other. **Label column (Mac):** 88 wide, so "Golden hour" fits (26 with symbols alone when narrow), row pitch 28, tile 22 high, score 11 pt bold. **Window labels** (Sunrise, Golden hour, Night) show their symbols alone in a narrow panel and from `accessibility1`; from `accessibility1` the grid is a pinned label column of symbols beside a row of cells that scrolls sideways, with the selected day's column always in view. The weekday and date headers have no symbol form. The legend, "Dashed: low confidence or quick forecast", is under the grid in the stacked form, and in the title row, trailing, with the label column (Mac card; under the grid in a narrow panel) | selected, dashed (low confidence or quick forecast), no forecast (an en dash), loading | `Grid`; the stacked form is used whenever seven 44 pt columns and a label column do not both fit |
| CloudBars | three rows: label, an 8 pt bar, percentage | no data: an empty bar and "–"; a value that displays as "0%" draws the empty track and nothing in it (the bar follows the figure as displayed) | |
| ModuleCard | fill `background/module` (on glass: `.fill.tertiary`); corner `radius/module`; padding 16 [12]; title `footnote` semibold secondary with no upper-casing | | `.background(.fill.tertiary, in: .rect(cornerRadius:))` when `isOnGlass` |
| FreshnessLine | "NOAA HRRR · run 5:00 PM · 42 min ago" `footnote` secondary: source, the model run in the place's local time, age. A shield and the origin label lead it when the source is military (6.5). A warning symbol when stale | fresh, stale, offline, quick, sample (flask) | the kept `SourceLine`, fed by `FreshnessFact` (E16) |
| ConfidenceBars | the kept `ConfidenceIndicator` | none, low, medium, high. **None** draws all three bars empty, as a bar above the level is drawn (outlined in the secondary text colour, `IterStroke.thin`), in the same slot and size: no confidence is claimed yet, which is why it goes with "Quick forecast" | |
| SheetSearchField (iOS shell) | the iPhone sheet's and the iPad sidebar's search field (overrule 5): a hosted `UISearchBar`, minimal style, with its own Cancel while typing, and the More button beside it, on the root page only | idle, focused, with text | `UISearchBar` in a `UIViewRepresentable` (`HostedSearchBar`) |
| MapControlStack (`IterMap`) | section 3.5 | | |
| The chevron of a row that opens | The house's one form (R20-aa): `chevron.right` in `IterFont.footnoteSemibold`, the tertiary text colour, trailing the row; the size and weight of the system's own disclosure indicator in a list row. Every row that opens draws it, Go's Tonight included; the merged rows that draw it in other forms move to it in a kit pass of the lead's | hidden from VoiceOver; the row's hint says where it goes (section 9) | |

### 4.7 What happens to today's `IterUI`

| Keep as is | Rework | Delete (replaced, with its snapshots) |
|---|---|---|
| `Tokens/*` except as below; `Score/WindowSymbol`; `Text/DataText`, `InflectedCount`, `LightText`, `TimeText`, `TripText`; `Conditions/ConfidenceIndicator`, `DataStateView`, `FactorRow`, `SourceLine`; `Controls/PlatformStyles`, `StaticFields`; `TripBuilder/LightWindowPicker` | `Score/ScoreChip`, `ScoreChipMetrics` (sizes, text rule, states); `Tokens/IterFont` (text styles only, no fixed sizes); `Tokens/IterRamp` (text colour by luminance); `Controls/GlassFill` (`isOnGlass` fills turn opaque under Reduce Transparency); `TripBuilder/TripBuilderText` (folded into `Text/TripText`) | `Controls/GlassCircleButtonStyle`, `MapControlStack`, `PlaceActionStyle`; `Sidebar/*` (all five); `Go/GoCard`, `LeaveByCard`, `LiveSkyCard`, `NextStopCard`; `Tokens/GlassGeometry`; `TripBuilder/AddStopButton`, `BuilderType`, `DayCardBackground`, `DayCardHeader`, `DaySelector`, `DriveBadge`, `DriveSegmentRow`, `FindHotelsButton`, `NotePlaceholder`, `NumberBadge`, `OvernightNote`, `StopCard`, `TimeLabelColumn`, `TripHeaderCard`, `TripMetaRow` |

---

## 5. Tokens

`Design/tokens.json` stays the single source. This section lists exactly what changes in it and in `Design/TOKENS.md`. Everything not listed stays.

### 5.1 Colour

| Token | Change | Light | Dark |
|---|---|---|---|
| `light/rampText/switchScore/light`, `/dark` | **Removed.** Text colour comes from the fill's luminance (4.1) | | |
| `light/rampText/onBright` | **New.** Chip text on mid-luminance fills | `#000000` | `#000000` |
| `map/casing` | **New.** Halo under pins, routes and light lines | `#FFFFFF` | `#150C0A` |
| `map/plate` | **New.** Fill of clusters, labels and the imagery plate | `#FFFDF9` | `#1F1512` |
| `event/lowConfidenceOpacity` | **Removed.** Low confidence is a dashed outline and a word | | |
| `accent/primaryHC`, `accent/textHC` | **New.** Increase Contrast variants | `#A82E08` | `#FFA883` |
| `text/secondaryHC` | **New** | `#4A3B33` | `#D9C9BD` |
| `status/warningHC` | **New** | `#5B2A94` | `#DDBFFF` |
| `status/dangerHC` | **New** | `#7F0B46` | `#FFA3C8` |
| `accent/emphasisHC` | **New.** Stop plates, saved pins, prominent buttons under Increase Contrast | `#8A2607` | `#FFA883` |
| `route/activeHC` | **New.** The active day's route | `#A82E08` | `#FFA883` |
| `map/moonHC` | **New.** Moon lines | `#3B4763` | `#E3E9F7` |
| `map/pinInactiveHC` | **New.** Other-day stop plates | `#5E4E45` | `#B9A99E` |
| `light/ramp/*`, `sky/*` | No second set of colours: they encode a value. Under Increase Contrast every chip, ramp tile and pin plate gains a 1 pt ink outline, the light bar a 1 pt ink outline, and each of its segment boundaries a 1 pt casing-colour divider | | |
| Every other colour token | Keeps its value under Increase Contrast unless listed above; the pair is carried in a `highContrast` DTCG extension; `IterColor.color(for:)` resolves it from `colorSchemeContrast` | | |

Role rules that change:
- Stop plates and saved pins use `accent/emphasis`, not `accent/primary`, so their white numerals and symbols clear 4.5:1.
- The First Light paper (`background/window`) is no longer painted behind the panel, the sidebar, the inspector or sheets. Those are system glass (G3). Paper remains the ground of Settings-free full pages (recovery, store failure) and of widgets.
- On glass, module fills are `.fill.tertiary` and text is `.primary` and `.secondary` (vibrant). `text/*` tokens are for opaque grounds: widgets, the Live Activity, map plates, Mac sheets.

### 5.2 Type

Text styles only. No fixed sizes anywhere (the 57 `.font(.system(size:))` call sites go). Sizes below are the system defaults at the default text size; iOS scales with Dynamic Type, macOS does not.

| Token | Text style | Weight, design | iOS | Mac | Used for |
|---|---|---|---:|---:|---|
| `type/display` | `largeTitle` | bold, tabular | 34 | 26 | the one display number of a module |
| `type/name` | `title` (iOS), `title2` (Mac) | bold (iOS), semibold (Mac), serif | 28 | 17 | place and trip names on their own card |
| `type/nameSmall` | `title2` | semibold, serif | 22 | 17 | the Next Trip card |
| `type/timeLarge` | `title2` | semibold, tabular | 22 | 17 | a clock time beside a display number |
| `type/headline` | `headline` | semibold | 17 | 13 | row titles, section titles |
| `type/body` | `body` | regular; semibold tabular for timeline times | 17 | 13 | |
| `type/subheadline` | `subheadline` | regular | 15 | 11 | second lines |
| `type/footnote` | `footnote` | regular; semibold for module titles | 13 | 10 | facts, sources, statuses |
| `type/caption` | `caption` | regular or semibold | 12 | 10 | action tile labels |
| `type/caption2` | `caption2` | regular or semibold | 11 | 10 | day word under a chip, hour labels, chip time |

Removed tokens: `type/title/spot`, `type/title/section`, `type/score/*`, `type/time`, `type/timeSmall`, `type/event/*`, `type/moduleTitle`, `type/secondary`, `type/callout`, `type/bodyEmphasis`, `type/captionStrong`, and the `event/score/*` and `event/time/*` sizes. New York is used only by `type/name` and `type/nameSmall`, through `.fontDesign(.serif)`. Every number uses `.monospacedDigit()`; a number that changes in place uses `contentTransition(.numericText())`.

Smallest text: 11 pt on iOS, 10 pt on Mac (T2).

### 5.3 Spacing, sizes, radii, strokes

| Token | Change |
|---|---|
| `space/*`, `grid/*` | unchanged. The 8 pt grid and 16 pt inset hold; Mac content uses 12 |
| `grid/row/single`, `/double` | Mac only from now on (28 and 40 for sidebar rows come from the system list). **New** `grid/row/touch` = 44 for iOS rows |
| `size/hitTarget` | **Renamed** `size/hitTargetMac` = 28. **New** `size/hitTargetTouch` = 44 |
| `size/control/height`, `heightLarge` | **Removed.** Controls use `controlSize` |
| `size/mapPin`, `mapPinSelected` | unchanged (28, 36). **New** `size/pinPlate` 64 × 28 (the compact chip, so "100" fits), `size/pinPlateSelected` 106 × 32 with a 24-hour clock and 128 × 32 with a 12-hour clock, `size/clusterPlate` 58 × 28, `size/legDirection` 20 |
| `event/height/*`, `radius/*`, `padding/*`, `gap/*` | **Replaced** by the chip metrics of 4.1: `chip/compact`, `chip/regular`, `chip/large`, each with a height, corner, paddings and type for iOS and Mac. The width is not a token: it is measured from the widest time the clock format can show (4.1) |
| `radius/badge` 6, `control` 8, `card` 12 | unchanged, for standalone content shapes |
| `radius/panel` 16 | **Removed.** Floating panels use `ConcentricRectangle` |
| `radius/module` | **New**: 16 iOS, 12 Mac |
| `layout/*` | the changes in 1.4 |
| `stroke/focusRingWidth`, `focusRingOffset` | used only on custom controls (the timeline rows, the week grid cells); system controls draw their own |
| `timeline/spineGap`, `timeline/contentGap` | **New**: 20, 21 (iOS); 18, 17 (Mac): the gap is the plate's radius plus 7 [8] on the lane side, which with the times' ink ending about 1.5 pt inside the lane leaves the plate about 8 [9] pt clear of them, and plus 8 [7] on the content side. The lane's width is not a token: it is the measured advance width of the widest time the clock format can show (78 and 62 with a 12-hour clock at the default size; 52 and 42 with a 24-hour clock), which puts the spine 114 [92] pt from the panel's edge |
| `module/padding` | **New**: 16 iOS, 12 Mac, on all four sides of every module; module heights are minimums |
| `lightBar/height` | **New**: 12 iOS, 10 Mac |

Radii are derived, not picked (G12): the Mac place card is `.rect(corners: .concentric, isUniform: true)` inside `containerShape` of the window; imagery inside a card is concentric with the card; modules inside a system panel use `radius/module`, which is a fixed content shape. `GlassGeometry.cardCorner` 27.5 and the measured 32, 37, 39 to 52 values are deleted from code; they may stay in tests as expectations only.

### 5.4 Motion and haptics

| Token | Value | Used for |
|---|---|---|
| `motion/quick` | 0.2 s ease-out | fills, selection, struck-through old values |
| `motion/standard` | system `.snappy` | panel content changes, row insertion |
| `motion/camera` | 0.45 s, MapKit's own curve | every camera command |
| `motion/numeric` | `contentTransition(.numericText())` | countdowns and scores changing in place |

- Glass appears with `glassEffectTransition(.materialize)` and reshapes with `glassEffectID` in one namespace (G32). No opacity fades on glass.
- Push inside the panel is the system's. Modal sheets use `matchedTransitionSource` with `.navigationTransition(.zoom(sourceID:in:))` on iOS (G28); Mac uses the system sheet motion.
- Reduce Motion: camera commands are unanimated, numeric transitions are off, the loading pulse is off. `accessibilityPrefersCrossFadeTransitions` [26.4, behind `#available`] selects a cross-fade for panel pushes.
- Reduce Bright Effects [26.4]: Iter has no shimmer or flash to remove.
- Nothing animates for more than 0.5 s, and every animation can be interrupted.

| Haptic (iOS) | When | API |
|---|---|---|
| selection | a day, a window chip or a week-grid cell changes | `sensoryFeedback(.selection, trigger:)` |
| light impact | a pin drops; Move commits | `.impact(weight: .light)` |
| success | Add to Trip, Save, Start Trip | `.success` |
| warning | an edit makes a leg not fit | `.warning` |

No haptic is added to detent snaps (whether the system gives one is unverified; adding one could double it).

### 5.5 Contrast of every pair this spec introduces

WCAG 2.x ratios, computed for this spec from the hex values. Text needs 4.5:1 (3:1 when 18 pt or bold); graphics need 3:1.

| Pair | Light | Dark | Needs |
|---|---:|---:|---|
| Chip text on the ramp, worst score (rule of 4.1) | 4.62 (score 96) | 4.58 (score 66.5) | 4.5 |
| Chip text on the ramp at 0, 50, 100 | 18.62, 13.03, 4.66 | 18.06, 6.76, 7.25 | 4.5 |
| Old rule, for the record (white on dark 100; best of ink or white at dark 70) | | 2.57; 4.32 | fails |
| White on `accent/emphasis` (stop plate numerals, saved pin symbol, prominent button label) | 6.00 | 8.30 (ink on `#FF8A5C`) | 4.5 |
| White on `map/pinInactive` (other-day plate) | 4.51 | 4.91 | 3 (bold) |
| Ink on `map/plate` (cluster count, leg label, light label, imagery plate) | 18.33 | 16.48 | 4.5 |
| Selection ring (ink) against `map/casing` | 18.62 | 17.78 | 3 |
| `route/active` against `map/casing` | 4.40 | 8.30 | 3 |
| `map/moon` line against `map/casing` | 5.35 | 12.73 | 3 |
| `status/warning` on card, on module | 6.44, 5.56 | 8.14, 7.64 | 4.5 |
| `status/danger` on card, on module | 7.40, 6.39 | 7.24, 6.79 | 4.5 |
| `status/warning` on `selection/fill` | 5.44 | | 4.5 |
| `text/secondary` on module | 5.56 | 7.41 | 4.5 |
| `status/noForecast` on card | 4.99 | 6.39 | 4.5 |
| Light bar: ink tick on `sky/day`; ink outline on `sky/golden` | 14.12; 10.02 | | 3 |
| Light bar, dark: cream tick on `sky/day`; cream outline on `sky/golden` | | 3.52; 2.70 | 3 |
| Light bar outline with its casing (ink beside card colour) | 18.33 | 16.48 | 3 |
| `accent/primaryHC` on paper; white on it | 6.52; 6.86 | 10.27 | 4.5 |
| `text/secondaryHC` on paper | 10.15 | 11.98 | 4.5 |
| White on `accent/emphasisHC` (ink on it in dark) | 8.89 | 10.27 | 4.5 |
| `route/activeHC` against `map/casing` | 6.86 | 10.27 | 3 |
| `map/moonHC` against `map/casing` | 9.26 | 15.86 | 3 |
| White on `map/pinInactiveHC` (ink on it in dark) | 7.92 | 8.48 | 4.5 |
| `status/warningHC`, `status/dangerHC` on paper | 9.05; 9.78 | 11.91; 10.40 | 4.5 |
| Live Activity: white, and secondary `#D8CCC3`, on black | | 21.00; 13.34 | 4.5 |

The dark light-bar outline on the golden segment alone is 2.70:1, which is why the outline always carries its casing; with the casing the pair is 16.48:1. Text and symbols on system glass use the system's vibrant styles, whose contrast the system manages; they are checked on renders over the four test backdrops of G34, not by arithmetic.

---

## 6. Numbers and words

### 6.1 Formats

Formats follow the system's region and clock. The examples are US English, as in the wireframes; the second example in a row is the 24-hour, metric form.

| Thing | Format | Examples | API |
|---|---|---|---|
| Clock time | Hour and minute in the **place's** time zone, the engine's instant cut to the minute. 24-hour or 12-hour follows the system unless Settings ▸ General ▸ Time Format overrides it. **Every layout holds the widest 12-hour time, "10:40 AM", without shortening it or setting it smaller** (4.1, 4.4). The zone's abbreviation follows when the place's clock offset differs from the device's at that instant (offsets compared, not zone names; `PlaceZone.abbreviation(of:at:comparedTo:)`), and always, as "GMT−7", when the zone is an estimate (4.1); beside a chip it goes with the day word | 7:24 AM · 07:24 · 3:59 PM PST | `Date.FormatStyle(time: .shortened)` with the zone set |
| Day word | Relative to today **in the place's zone**: today, tonight (night windows), tomorrow; then the weekday for 2 to 6 days; then weekday, month, day | today · tomorrow · Sat · Sat, Dec 12 | `LocalDay` plus a formatter in `Text/TimeText` |
| Time with day | The day word follows the time whenever the day is not today. Always on leave-by times in Go | Leave by 6:08 AM tomorrow | |
| **Time inside a day** | Inside a day's pane or timeline the day is given by the pane, so a time on that day carries no day word, and a time on another date carries the **short weekday alone, measured from the pane's day**, never "today", "tomorrow" or "yesterday"; more than 6 days from the pane's day it takes the Date form. Each time is judged on its own, not against the row above | Leaves 11:10 PM Sat, after the 10:18 PM Sat leave-by (on Sun, Jun 13's pane) · Arrives 12:30 AM, after the 11:50 PM Sat leave-by (constructed: no test pins it) | `LocalDay` against the pane's day |
| Date | Weekday, month, day; the year only when it is not the current year | Thu, Dec 10 · Fri, Jan 22, 2027 | `Date.FormatStyle` |
| Date range | Month and days; the year only when it is not the current year | Dec 8 – 11 · Jan 22 – 24, 2027 | `Date.IntervalFormatStyle` |
| Duration | Minutes under an hour; hours and minutes above, minutes zero-padded only in countdowns and spare; days above 48 h, **except a sum of driving time** (R13-1). Rounded to the nearest minute when it stands alone | 38 min · 1 h 52 min · 13 h 04 min · 3 days |
| **Driving total** | A sum of driving time (a day's, a trip's: the header's Driving, the Day pane's, Summary's) stays in hours and minutes at any size, never days, because a driving total is not elapsed time; spoken "52 hours 10 minutes". A countdown to a start keeps its own form (Countdown, below) | 52 h 10 min | | `Duration.UnitsFormatStyle`, narrow width |
| **Durations beside clock times** | A duration shown between or beside two displayed clock times is the difference of those two times **as displayed**, so every row adds up and no line disagrees with the times around it; there the engine's seconds are never rounded on their own. This holds on the timeline, in terrain lines and on the place card alike. A day's or a trip's total is the sum of the durations shown | 6:08 AM, 38 min, 6:46 AM, 9 min margin, 6:55 AM (the engine's figures are 38 min 22 s and 8 min 50 s). Mesa Arch on Thu, Dec 10: sunrise 7:25 AM, direct light from 7:34 AM, so "Ridge hides the first 9 min" and "7:34 AM, 9 min after sunrise" (the engine's 493 s). The trip reads 9 h 55 min; the engine's own sum is 9 h 57 min | `Text/TripText` |
| Countdown | "in" plus a duration in text; the bare duration as a display number under an overline that says what it counts to. Under one minute: "now". Past: "6 min ago" | Sunrise in / 13 h 04 min | `TimelineView(.everyMinute)` in the app; self-updating text in widgets |
| Distance | Region units unless Settings overrides. **Outside a trip** (place rows, Results, a place card's facts and Worth knowing): one decimal under 10, whole above. **Inside a trip** (the trip header, the Day pane, drive rows, Summary, a stop's three distances, Go): one decimal at every length, tenths of a mile (tenths of a kilometre in a metric region), so that every sum reconciles. A leg's tenths are its metres converted and rounded half up once; a day's and a trip's are the sums of the legs' as shown, never a total converted on its own | 28 mi · 9.9 mi · 45 km · in a trip: 27.8 mi · 175.0 mi · 432.7 mi · 281.6 km | `Measurement.FormatStyle` |
| **Figures worked from shown figures** | Inside a trip every figure derived from other figures is computed from them **as shown**: gallons from the shown tenths of a mile and the mpg, a fuel cost from the shown gallons and the shown price, a total from the shown parts. Each leg is rounded in three steps, half up each time: its metres to tenths of a mile, those to tenths of a gallon (or kWh), then the price to cents; days and the trip add the rounded legs (R14-8). So at $3.199 the Montana trip's fuel reads $50.23, the sum of its five rounded legs, though 15.7 gal × $3.199 is $50.22: the sum of the shown legs wins (0.2 principle 11) | 1,750 tenths ÷ 32 mpg = 54.7 → 5.5 gal; 55 × $3.098 = $17.039 → $17.04 | the trip-costs team's `IterCosts` |
| Money | The region's currency, **two decimals always** (no whole-dollar form), from integer cents. Every money figure on screen is exact in cents and adds up with its neighbours: no rounded per-night figure (a total that does not divide evenly reads "$500.00 for 3 nights"), an over-budget amount stated for the whole stay. Unknown: an en dash | $17.04 · $237.64 · – | `Decimal.FormatStyle.Currency` |
| Price | Three decimals, from integer thousandths, with its unit when it stands alone | $3.098 · $3.098 per gallon · $0.160 per kWh | the same |
| Fuel | Gallons or kWh with one decimal; economy in whole mpg (a custom figure to one decimal), or kWh per 100 mi to one decimal. In a metric region fuel figures keep these US units, each with its unit named, and claim no reconciliation, until the metric-fuel round | 5.5 gal · 125.3 kWh · 32 mpg · 25.5 kWh/100 mi | |
| Fuel price's source | Named once, at the highest level where one source covers every fuel figure beneath it (6.6, R7-2); its name and date in one form wherever it is named; several, by their count | EIA Rocky Mountain average, week of Jun 7 · Libby, entered Jun 11 · Your price, entered Jun 11 · 2 sources | |
| Date as a stamp | Month and day, with the year only when it is not the current year; the verb before it says what it dates ("entered", "week of", "published" with the weekday) | entered Jun 11 · week of Jun 7 · published Tue, Jun 8 · week of Dec 14, 2026 | `Date.FormatStyle` |
| Clock offset crossed | On a drive into another offset: "Enters" and the new zone's abbreviation, with the change in hours | Enters PDT (−1 h) | `TimeZone.abbreviation(for:)` |
| Drive, on a row or a card's facts line | By what the figure is. **Routed** (`Route` with `isEstimate` false; `DriveTime.basis` `.typicalTraffic` or `.liveTraffic`): duration and road distance. **Anything else is a guess and says so**: a straight-line estimate before the router answers (`.straightLine`), a route that failed (it stays `.straightLine`), or a route flagged `isEstimate` (every drive in sample mode): "about" and the duration, with **no distance**. Never "0 min"; with no location, nothing | 38 min drive · 28 mi · about 38 min drive | `DriveTime` |
| Drive, in full (Worth knowing, a leg's arithmetic) | Duration, distance, then the basis word of 6.3; an estimate has no road distance | 38 min · 28 mi · Typical traffic · about 38 min · straight-line estimate | |
| Drive, on a timeline row | Duration and distance in tenths, with the basis as its own trailing label on the row, which is the row's mark when the leg is an estimate; the trip's readiness line then ends "drives estimated" | 38 min · 27.8 mi   Estimated | |
| **A stop added into a drive** (R16-5, R17-3) | Until **both** its own drives answer, the stop is timed as the drive Iter holds between its neighbours **split where the stop lies**, by one function, `Leg.estimates(splitting:at:)`. Build hands it whatever whole drive it holds in memory, routed or estimated, and never tests the mode itself. Both halves are estimates in every label, are never kept for Go, and are replaced when a routed answer arrives. One fact decides how the drive is split: **whether Iter knows where the road is**. **The road is known** (the whole drive is routed and its path has two or more points, of some length): the place is projected onto the drive's own path; the first half is the routed share up to that point plus one run out to the place, the second one run back plus the routed remainder; the run out and back together are `DetourEstimate`'s minutes and metres from the metres off the road (2 × 1.3 × the distance off the road at 70 km/h), the one rule, called from inside the split only; a place beyond an end of the drive projects onto that end. Worked on an **invented drive** (not Montana's Libby drive, which is 7,260 s and 169,464 m): a routed drive of 7,270 s and 125,600 m, the place halfway along it (f = 0.5) and 3,000 m off the road: 39 × 3,000 ÷ 17,500 = 6.69, so **7 min**; each half 3,635 + 210 = 3,845 s and 62,800 + 3,900 = 66,700 m; together 7,690 s = 7,270 + 420 and 133,400 m = 125,600 + 7,800. **The road is not known** (the whole drive is an estimate, or it has no path, or a path of no length): a straight line between the stops is not a road, so a place's distance from it is never read as a detour. With a and b the house's straight-line estimates (`Leg.estimate`) from the first stop to the place and from the place to the second, and d the one from end to end, the total is the whole plus the straight-line excess, max(0, a + b − d), in seconds and in metres, and both halves are a and b scaled by one ratio, the total ÷ (a + b), so they keep the proportion of a to b. A routed drive with no path keeps its time and gains the excess; a place on the straight line between the stops reads "On the way". **The row's figure is what the stop adds to the drive**, in every mode. **Its minutes are the day's change** (R18-1, correcting R17-3): the day's shown Driving with the stop added less the day's shown Driving without it; when the drive being split is an evening-before transfer the add changes two days, the stop's and the day that drive is driven on, and the minutes are the sum of both days' changes, "On the way" when they cancel (R19-3), one computation with `Scheduler.shownMinutes` over the same drives (the split's halves until both new drives have answered, the routed drives after), with the stop's time spent the one the add would give it; the first drive plus the second less the whole is the same number only while no later drive's shown minutes tip with its departure, and where they differ the day's change wins. Its miles are the two new drives' less the one they replace, in shown tenths (2.3). "On the way" for zero or less. **The figure is routed** (no "about", with its distance) only when three drives are routed, the two new ones and the one they replace, and their distances are known; otherwise "about" and no distance; it reads the same in the row and in the Add confirmation. Every other figure the confirmation states (a day's end, a day's Driving, a later day's start) says "about" when any drive it rests on is an estimate, an earlier day's included when a time is carried over ("Sunday starts about 19 min later" resting on Saturday's straight-line drive); the detour figure alone is judged on its three drives, so "9 min more · 3.9 mi more" beside "Day 2 ends about 6:42 PM" is right (R19-2, correcting R18-1). So the find-stops row, the Add confirmation, the timeline and the corridor's Least Detour sort read the same number. **Open**: what the day reads between the first answer and the second (being measured by the Build worker's follow-on) | on the timeline, each half: 1 h 4 min · 41.4 mi   Estimated (the routed drive alone: 2 h 1 min · 78.0 mi; the day adds the halves as shown, 82.8 mi) | `Leg.estimates(splitting:at:)` (G21) |
| Estimate | The word "about" before the number, never a tilde. On a countdown's overline: "Leave in about" | about 25 min drive | |
| Score | A whole number 0 to 100, no unit, no percent sign. Absent: an en dash | 58 · – | |
| Band word | After the score on cards | 58 Good | Poor 0–39, Fair 40–57, Good 58–73, Great 74–87, Epic 88–100 (the engine's `LightBand`; the thresholds stay in `IterSky/SkyTypes.swift` only) |
| Change | New value first, old value struck through after it, with words when it matters. It stays until the next edit or until the surface is closed | 5:53 AM ~~6:08 AM~~ · Sunset 74 (was 82) | |
| Bearing | Whole degrees and a 16-point compass word | 119° ESE | |
| Percentage | Whole number, in the region's form | 44% · 44 % | `FloatingPointFormatStyle.Percent` |
| Temperature, wind | Region units, whole numbers | 32°F · 11 mph WSW · 0 °C · 5 m/s WSW | `Measurement.FormatStyle` |
| Coordinates | Decimal degrees to four places; MGRS on the second line | 38.3890, −109.8677 | |
| Source line | Source, then the model run in the place's local time when known, then age. **The age counts from the fetch time for a forecast and from the observation time for an observation.** Age: "just now" under 1 min, minutes under 2 h, hours under 48 h, then the date | NOAA HRRR · run 5:00 PM · 42 min ago | `FreshnessFact` (E16), `Text/DataText` |
| Stale | "as of" and the clock time, with the day word when not today | Stale, as of 6:29 AM | |
| Line breaks | A title or sentence set on two lines never leaves a single word on the second: the break moves one word earlier, or a phrase is kept whole ("is finished") | Canyonlands Weekend / is finished | |

Stale limits are the engine's: a forecast over 3 h old, an observation over 90 min old, an ETA over 15 min old in Go.

### 6.2 Where the source and age of a number live

| Number | On the surface | One tap away |
|---|---|---|
| Score on a row or pin | window symbol, the window's start time, day word; dashed if low confidence or a quick forecast; clock badge if stale | the place card |
| Score on a place card | band, confidence, the source line in the same module | **Why 58** (2.4 module 3a): each contributor with its measured value, signed points and source |
| Score on a trip stop | the compact chip; the stop's window in words | the stop's card, which carries the source line and Why |
| Drive time | its basis word | the leg's arithmetic: router, departure time used, when it was fetched |
| Fuel cost (a drive row, a Day pane, the Costs bar, Summary, Go's Fuel) | the gallons and the price it was worked at ("5.5 gal · $17.04 at $3.098"); the price's source at the highest level it covers (6.6, R7-2) | Summary: the vehicle, the basis, every source with its legs, and the rule (2.12's foot: "Fuel = each leg's gallons × that leg's price, rounded to the cent. Gallons = the leg's distance ÷ 32 mpg, rounded to a tenth. Days and the trip add the rounded legs; a leg with no price makes its day's and the trip's fuel '–'.") |
| Total with no vehicle | "lodging only", spoken with the total (2.5) | |
| Lodging cost | the nights it covers | the stop's Stay module |
| Leave-by, arrive, set up, spare | the status | the arithmetic (4.4), which also gives Go's leave-by and margin |
| Live sky in Go | "Live" or "Forecast" beside it ("Sample sky" in a sample run), the station and its age | Sources |
| Results count | "3 sources in under 1 s" | Sources popover |

### 6.3 Status vocabulary

One word list, used everywhere, each with the role of 4.2. **A leg has the same fit word in the plan and in Go**: with E21 both subtract the same margin, so both read the same quantity (6.4). The figure can differ only when Go's drive time (live traffic) differs from the planned leg; Go's is then the current one. Go adds clock words as the leave-by approaches.

| Situation | Word | Role | Engine source |
|---|---|---|---|
| **Fit of a leg** (plan, and Go at a stop) | | | |
| Spare of 10 min or more | Fits | ok | 6.4; in Go `StayCost.latestDeparture − plannedDeparture` |
| Spare under 10 min | Tight · 4 min spare | warning | the same |
| The previous stop frees you after you must leave | Does not fit · short 9 min | danger | `ScheduleIssue.driveDoesNotFit(shortBySeconds:)`; in Go `StayCost.cutsShortBy` |
| No deadline check (after an overnight stay, or the first leave of a day; no fixed arrival, a flexible stop timed forward; an evening-before drive that fits) | no fit word and no spare figure; "Latest time to leave", "No fixed arrival", "Evening before" in secondary text | | E7 `LeaveRule` |
| **The clock** (Go only) | | | |
| More than 15 min before leave-by | On time | ok | `LiveStatus.early` |
| Within 15 min | Nearly time | warning | `.leaveSoon` |
| At or after leave-by, and still ready in time | Leave now | warning | `.leaveNow`; it lasts exactly the margin (E22) |
| Leaving now you are ready after the window starts | Late · 6 min | danger | `.late(by:)`: arrival at the stop + set up − window start (E22) |
| Leaving now you reach the stop after the window ends | Missed | danger | `.missed` (E22) |
| At the stop | At stop | ok | `.atStop` |
| **Drive basis** | | | |
| A road route with live traffic | With traffic | ok | `DriveBasis.trafficAware`, `ETASource.live` |
| A road route with typical traffic | Typical traffic (the engine's label "Typical" is replaced by these two words) | info | `DriveBasis.typical` |
| A straight-line estimate | Estimated · no road route | warning | `.estimate`, `.offlineEstimate` |
| Sample numbers | Sample | info | |
| **Data** | | | |
| Forecast still improving | Quick forecast (the chip and cells are dashed until it is complete) | info | `WeekCell.isProvisional`, `FindScore.isQuick`, a headline whose tier is not complete |
| Forecast older than its limit | Stale, as of 6:29 AM | warning | |
| No network | Offline | info | |
| Nothing could score the window | No forecast | info | |
| Outside every source's coverage | Out of coverage | info | |
| Confidence | Low, Medium, High confidence | info | |
| Place verification | On a place card's facts line: Confirmed · 2 sources; Single source. On a row (4.3), the count alone: 2 sources; 1 source | ok; info | |
| A place in your library, where no search verified it | Saved | info | |
| A search source failed | did not answer | warning | |
| Reddit, Google | Not set up | info (never shown as an error) | |

"With traffic" is used only where the engine has a traffic-aware figure; a leg planned days ahead reads "Typical traffic". A straight-line estimate is never "typical": it reads "Estimated" on the timeline and "estimated" in Go (`ETASource.planned` means a routed leg only; an estimate is `.offlineEstimate`, R11-9).

Words Iter does not use, because they are another product's: Leave Soon, Time to Leave, Good to Know, Where's My…, Tight Connection.

**One word per thing.** Fuel (the cost of the gas or charge), Lodging (the cost of the nights), Total (Fuel + Lodging), Stay (one booking), Gas price ("Gas prices" for several; **Your price** is the trip's own, **Price here** a Fuel stop's), regional average, Vehicle, Distance, Day start. A typed price is "entered"; a regional average is of a "week of"; buttons **Add Price** and **Use Averages**. **Driving** is a total of driving time (the trip header, the Day pane, Summary's columns); **Drive** is one leg (the drive row, By Leg, Go's "Drive · live"). No synonym is used for any of them on any surface.

Copy rules: verb labels on buttons ("Add to Trip", "Start Trip", "Navigate"); title-style capitals for titles and buttons, sentence style for explanations; no full stop in a label; no all-capitals text (T6).

### 6.4 Leave-by, ready and spare: the one definition

One definition, used unchanged on the trip timeline, in the Go tray, on the Live Activity and in notifications. It is the scheduler's arithmetic with three corrections this spec makes to the engine, each an item in 1.6: the plan applies the safety margin Go applies (E21, decided by the lead, O21); Go counts the walk-in (E22, O24); a flexible stop that opens a day is timed from its own day (E8).

**When a window starts** (`LightEngine.windows(for:on:)` in `IterSky/LightEngine.swift`; a stop's window is `LightEngine.sessionWindow(for:kind:on:)`, chosen by `Stop.session`). Unchanged:

| Window (`LightWindowKind`) | Name on screen | Starts | Ends |
|---|---|---|---|
| `blueMorning` | Blue hour ("Morning Blue Hour" in a menu that lists both) | civil dawn (sun 6° below) | sunrise |
| `goldenMorning` | Sunrise | **sunrise** | the sun 6° up |
| `goldenEvening` | **Golden hour** | **the sun 6° up, coming down** (about 40 min before sunset) | sunset |
| `blueEvening` | Blue hour ("Evening Blue Hour" in a menu that lists both) | sunset | civil dusk |
| `night` | Night | astronomical dusk | 3 h later, or astronomical dawn if sooner |

**One name per window, everywhere.** The evening golden window is called "Golden hour" wherever it is named: chips' labels and VoiceOver, the Results window chip and its menu, the week grid's row, the window picker, a suggestion's second line, the stop module, the Go tray. The word "Sunset" is kept for the event, the instant the sun sets (Sun and Moon, the light bar's label, "until sunset 4:56 PM"). So no screen says "Sunset 4:14 PM" for a window that starts at 4:14 and a sun that sets at 4:56. The morning window keeps the name "Sunrise" because it starts at sunrise. Title-style capitals in menus ("Golden Hour"), sentence style in lines. The kit's `LightText` carries the names.

A stop for the morning window is timed to sunrise itself, and a stop for golden hour to its start, not to sunset. The time on a chip, a pin and a timeline stop row is the window's start: "Sunrise 7:24 AM", "Golden hour 4:14 PM". The stop module's own line gives the end of the light in one form for every window ("Golden hour · until 4:56 PM", 4.4).

**Terrain.** The window above is the sun's, over a flat horizon. Where a place has a skyline the light engine also gives the span in which direct light reaches it (`LightWindow.effectiveSpan`): a ridge delays the start of a morning window and cuts the end of an evening one. For Mesa Arch on Tue, Dec 8 sunrise is 7:24:09 AM and the sun clears the ridge at 7:32:15 AM.

| What | Shows | Why |
|---|---|---|
| The chip, the pin, the timeline's lane time, every countdown to a window, leave-by and spare | The sun's window, unchanged | It is the moment the plan has you ready, and a skyline can only take light away inside the window: being ready at its start never costs any. The plan, the chip and Go keep one time |
| Wherever the end of the light is said in words ("until …", "Light ends in") | The terrain-adjusted end when there is one | Shooting "until 4:56 PM" behind a ridge that took the sun at 4:46 would be wrong |
| The place card's Next light module, and a stop's module | A terrain line that names the difference (2.4 module 3, 4.4) | The 7:32 has one home on each surface, beside the 7:24 it qualifies |
| Rows, pins, the week grid, the light bar | Nothing more | No room to say it truthfully; the card is one tap away |


**The plan** (`Scheduler.schedule(trip:start:windows:legs:)` and `Scheduler.timing(for:trip:window:)` in `IterPlan/Schedule/Scheduler.swift`), worked backward from the window:

| Step | Engine symbol | Rule |
|---|---|---|
| Ready | `StopSchedule.window.start` | You are set up when the window starts |
| Set up begins | `StopSchedule.setUpBy` | window start − `Stop.setUpBufferMinutes` (20 by default) |
| Park by | `StopSchedule.arriveBy` | `setUpBy` − `Place.walkInMinutes` (0 when not recorded); or the stop's fixed arrival |
| Safety margin | `StopSchedule.safetyMargin` = `LiveSchedule.safetyMargin(forDriveSeconds:)` | 5 min + 10% of the drive. One function, used by the plan and by Go (E21) |
| **Leave by** | `StopSchedule.leaveBy` | `arriveBy` − margin − the drive (`Leg.seconds`) |
| Free to leave a stop | `StopSchedule.departAt` | window start + dwell when a dwell is set, else the window's end. Nil after an overnight lodging |
| **Spare** | `leaveBy` − the previous stop's `departAt` (`freeAt` in `Scheduler.run`) | The time between being free of one stop and having to leave for the next. Under 10 min is Tight. Negative is the engine's `.driveDoesNotFit(shortBySeconds:)` |

Where there is no deadline there is no spare and no fit word (E7 `LeaveRule`):

| Leg | What the scheduler does | What the row shows |
|---|---|---|
| The trip's first stop with no start place | no leave-by | the stop row only |
| After an overnight stay, or the first leave of a day (the previous stop is a lodging you slept at, or is on an earlier day) | leave-by from the deadline, nothing to compare it with | "Latest time to leave" |
| Into a lodging or waypoint with no fixed arrival, inside a day (timed forward) | `leaveBy = freeAt`; arrival = that + the drive; no margin | "No fixed arrival", and the stop's time reads "about 5:19 PM"; no Park row (R7-3) |
| Into a lodging or waypoint with no fixed arrival that opens a day (timed backward, E8 a) | arrive-by = the next bound stop's leave-by − its dwell; leave-by = arrive-by − margin − the drive (E21) | Drawn as a planned stop: its time is its arrive-by with no "about", the Park row carries the margin, and the leave reads "Latest time to leave" (the first leave of a day), with no fit word and no spare. Friday: leave 12:44 PM, park 2:50 PM · 18 min margin, Fuel in Hanksville 3:08 PM |
| An evening-before drive | `leaveBy = freeAt`; the drive must end a margin before the next morning's arrive-by, else `.driveDoesNotFit` | "Evening before · arrive about 6:40 PM"; Does not fit only when the engine raises it |

**On the day** (`LiveSchedule.make(…)` in `IterPlan/Live/LiveSchedule.swift`):

| Step | Engine symbol | Rule |
|---|---|---|
| **Leave by** | `LiveStop.leaveBy` | `arriveBy` − margin − the drive (live, else offline estimate, else planned). The same expression as the plan's; with the same drive time it is the same instant |
| Spare, at a stop | `StayCost.latestDeparture` − `StayCost.plannedDeparture` | The next stop's leave-by minus when the current stop frees you: the plan's spare, with Go's drive time. Negative is `StayCost.cutsShortBy` |
| Spare, not at a stop | none: `StayCost` exists only while you are at a stop | Go shows the clock word (`LiveStop.status`) and the countdown to leave-by; it does not show a fit word or a spare figure (7.1) |
| Arrival at the stop | `atStop` = departing + drive + walk-in (E22) | What Late and Missed are judged on |
| Leave now | `.leaveNow` | now ≥ leave-by and `atStop ≤ setUpBy`. It lasts exactly the margin |
| Late | `.late(by:)` | `atStop > setUpBy`. The figure is how long after the window starts you would be ready: `atStop + setUp − window.start` |
| Missed | `.missed` | `atStop > window.end` |

**Worked from the sample trip** (Thu, Dec 10; SAMPLE-DATA section 4): Delicate Arch's golden hour starts 4:14 PM. Set up 20 min: 3:54 PM. Walk in 50 min: park by 3:04 PM. Margin 10 min (5 min + 10% of a 57 min drive): park at 2:54 PM. Drive 57 min: **leave Mesa Arch by 1:57 PM**. Mesa Arch's sunrise window ends 8:07 AM, so you are free at 8:07 AM. **Spare 5 h 50 min: Fits.** On the day Go's leave-by for that leg is the same 1:57 PM unless traffic changes the drive.

### 6.5 Military sources

The owner asked for military sources "as much as possible". The engine ranks them first (`SourceTier.military` is the lowest tier value) and labels them (`SourceOrigin.label`, for example "Military-origin (US Air Force) via NOAA Aviation Weather Center"). The design makes that visible wherever a figure came from one. The mark is the symbol `shield.lefthalf.filled` plus the word "Military" (never the symbol alone), as `SourceLine` already draws.

| Where | What shows | Engine field |
|---|---|---|
| Any source line (place card modules 3, 6, 12; Why; Go's freshness lines) | The shield, then the origin label before the source name, when `origin.tier == .military` | `FreshnessFact.origin` (E16), `SourceOrigin.label`. **Today no forecast source is military, so in practice the shield appears only on a military station observation** (O23) |
| Place card, Now (module 8) | "Hill AFB (KHIF) · Military airfield, via NOAA Aviation Weather Center · 18 min ago" | `StationObservation.isMilitary`, `originLabel` |
| Place card, Worth knowing | Words only, no shield (the shield marks data from a military source, not a standard): "MGRS · military-origin standard, computed on device"; "World Magnetic Model (NGA and UK DGC) · computed on device" | `SourceOrigin.computedOnDevice`, `label` |
| Place card, Sources (module 12), and Settings ▸ Sources & Credits | Sources grouped in tier order, **Military first**, then Government, Open data, Your key, On device; each group with its count | `SourceDescriptor.origin.tier`, `SourceRow.isMilitaryOrigin` |
| Results ▸ Sources popover | The same shield and label on a source of military origin | `SourceChip.sourceID` → descriptor |
| Go, weather and sky | The station line and the Sources list carry the shield when the observation is from a military airfield | `GoSourceInfo.tier`, `isMilitary` |
| Why 58 | A contributor fed by a military observation says so in its source line | `FreshnessFact.origin` |

Today the military share is: observations from military airfields through NOAA's aviation feed, and the two on-device standards. Adding a military forecast or aerosol model (the repository has probes for 557th Weather Wing, NAVGEM, NRL NAAPS, JTWC and USNO under `scripts/probes/military/`) is the owner's decision (O23); the design needs no change to show them.

### 6.6 Fuel prices

The owner asked for "gas station prices for gas stations along the way, not just a fixed number", and for everything free. No free source of per-station prices exists on any platform, so **per-station prices from any provider are not in this design**; nobody builds them. Iter prices **each leg** instead, from the best free figure, and names the price's source and date **once**, at the highest level where one source covers every fuel figure beneath it (RP32, as amended by R7-2).

**A leg's price, in this order** (`FuelPriceResolver` in the trip-costs team's `IterCosts`, pure):

| Order | The price | Its source, where it is named |
|---|---|---|
| 1 | His price at the last Fuel stop at or before the leg's start (an earlier day's included), typed on that stop's card (**Price here**, 2.4). It prices every leg until the next priced Fuel stop | "Libby, entered Jun 11" |
| 2 | The trip's own price, when he typed one (**Your price**: the Costs bar, Summary, Trip Settings, Siri) | "Your price, entered Jun 11" |
| 3 | The EIA weekly retail average for the area the leg starts in, the first of these that EIA publishes for the vehicle's product and grade: the state's own series; else its sub-region (New England, Central Atlantic, Lower Atlantic; West Coast less California); else its PADD region; else the U.S. | "EIA Rocky Mountain average, week of Jun 7"; from day 10 of its week with no newer week loaded, "EIA Rocky Mountain average, week of May 31, latest available" (the timeline below). Nothing when the source is off |
| 4 | None | none: the leg's drive row reads "5.5 gal · no price" with an **Add Price** button, and the captions count the priced legs |

**Typing a price over the averages** (R12-4). A typed trip price outranks the regional average (order 2 before order 3), so a price typed for one leg reprices every leg the average was pricing. While the Your price field has focus and at least one leg is on an average, a caption under it says so: "Replaces the regional average on 4 legs" ("on 1 leg"). Pricing one stretch is a Fuel stop's Price here (order 1).

**Where the source is named (R7-2).** Once, at the highest level where one source covers every fuel figure beneath it; a figure under that level shows its price and nothing more:

- A drive row's fuel line is always exactly "2.8 gal · $8.67 at $3.098".
- **One source for every priced leg of the trip:** the Costs bar's line names it, "Gas price  EIA Rocky Mountain average, week of Jun 7"; no Day pane and no drive row repeats it.
- **Sources differ between days:** the Costs bar reads "Gas prices  2 sources" (the count; tapping it opens Summary); each Day pane whose legs share one source names it on its own line, "Gas price  EIA Rocky Mountain average, week of Jun 7".
- **Sources differ inside a day:** that Day pane reads "Gas prices  2 sources", and each of that day's drive rows names its own source on the line under its fuel line, "Libby, entered Jun 11".
- **Summary** (2.12): its Vehicle and Price block always lists every source with the legs it prices, each in the two-line form with its date, "EIA Rocky Mountain average · $3.098" over "week of Jun 7 · legs 1–3"; its Day panes follow the Day pane rule; By Leg's rows show the price only, each leg numbered as the block counts them.
- A view that shows one fuel figure on its own names that figure's source: Go's Fuel module (7.1).
- "latest available", the grade note ("was for Regular") and "Finding the regional price…" attach to the source wherever it is named. A partly priced trip or day says so in its Fuel caption ("15.7 gal · 4 of 5 legs priced"), and the unpriced leg's drive row carries Add Price; sources are counted among the priced legs.

- **His typed price is never overridden by an average.** **Use Averages**, beside a typed trip price, clears it.
- **Grade.** A typed price carries the grade it was typed for and applies only to a vehicle of that grade. A mismatched one is kept, not deleted, and passed over (the leg takes the next order), and where it is shown it says so: "$3.199 was for Regular" on the stop's card, "Your $3.098 was for Regular" in the trip's field. Back on a vehicle of that grade, it is used again.
- **Short legs do not borrow** a neighbour's price: every order is free, and a leg's own figure is at least as right.
- **Electric** stays on his own price per kWh (order 2, else 4).
- **The region** comes from a bundled table of US state outlines (Census 1:5,000,000, in the trip-costs team's `Tools/regions`) and a pure function from the leg's start coordinate; then the area of order 3 (`FuelRegions`). Not a reverse geocode, and no Apple Maps data. Outside the US there is no regional price: the leg takes order 4. **Known limits, accepted** (the trip-costs team's READY entry of 01:25Z): a point in Canada or Mexico within 2 km of a state's outline takes that state (Windsor, Ontario reads Michigan); open water more than 2 km from a shore, and islands the Census file omits, get no state, so the leg takes order 4. The file is the Census Bureau's generalised 1:5,000,000 edition, with that caveat; against the 1:500,000 edition it agreed on 99.957% of a million land points (the team's measurement).
- **The area chain** (the trip-costs team's A17): state, then sub-region, then PADD region, then the U.S. The sub-region step exists because the West Coast (PADD 5) average includes California, so an Oregon or Nevada leg would be overpriced, while EIA publishes the figure without California in the same file. The chain is built **per product and grade** from the series EIA actually publishes for it (diesel has fewer state series than gasoline). The area's name on screen is EIA's own name for the series, unchanged: "EIA West Coast less California average, week of Jun 7". A step with no parsed figure this week falls to the next step, and the screen names the area actually used; a leg never takes another grade's or product's figure. Montana, Idaho and Washington legs are unaffected.
- **The source.** EIA weekly retail gasoline and diesel prices: public domain, credited "Source: U.S. Energy Information Administration" with the publication date ("published Tue, Jun 8"); no EIA logo anywhere. A fetch asks for the whole national file, so it sends no location, and it carries no email and no device identifier. The parsers fail closed to "no regional price" and are tested on saved files. It is a new source, registered by DATA-PROVIDERS.md's rules (grants G7, G8) as its own data kind, listed in Settings ▸ Sources & Credits as **"Fuel prices"**; the bundled state outlines are registered the same way, as **"State boundaries"**.
- **It can be turned off** (R9-1), in Settings ▸ Sources & Credits, as the conditions sources can (2.8): its kind is added to the conditions kinds that carry a switch. It is **on by default**. Its row reads, as theirs do, "Applies the next time Iter opens." **Off means off:** no request is made and kept figures are not used; a leg takes order 4 ("–" with Add Price) unless he typed a price (orders 1 and 2 are unchanged); Summary's block reads "Regional averages are off until their source is enabled" and Trip Settings' Regional averages row "Off until their source is enabled" (2.12, 2.13); nothing names a regional source, and "Finding the regional price…" never shows. The EPA catalogue ("Vehicle fuel economy") and the state outlines ("State boundaries") are bundled data, listed with no switch.
- **Fetching** (R9-2). Only when a trip needs a region's figure, never in the background. (a) A figure is **current for 7 days counted from its week's date** (its Monday, 00:00 UTC), not from the fetch; while it is current no request is made. A newer week is due **at** the next Monday 00:00:00 UTC (the figure is current while it is less than seven days old). (b) Once a newer week is due, a request that reaches EIA and brings no newer week **counts as a failure**, so between a Monday and EIA's publication there is at most one request per 6 hours. (c) An attempt that received no answer (offline, a host that cannot be reached, a connection lost mid-transfer, **any timeout**, before or after a connection, since the transport cannot tell the two apart) starts a **60-second** wait, not the 6 hours, so re-costing on every keystroke offline makes no request each time; A failure with no answer from the server is a no-answer **whatever name it arrives under**: the shared layer's `.http(status: -1)` (every URL error it does not list, a certificate failure among them) takes the 60-second wait, logged once per launch per distinct code; a status the server sent keeps the 6 hours. A cancel by the system takes the 60-second wait; **only a caller that cancels its own attempt** (he closed the trip) leaves no wait, and the next opening asks at once; every ending except success leaves a wait (R13-9 as amended by R14-5). (d) An answer that arrived and was unusable (an HTTP status the server sent, a body over the size cap, 128 KiB, E26, or a body that does not parse) starts the **6-hour** wait. The over-cap refusal is a string inside the decoding error, and nothing matches on its wording. Each failure leaves one log line per failure kind and file (status, parse failure, cap), with no location, so a change of format at EIA leaves a trace. (e) One attempt is **one request**: no automatic retry (EIA's descriptor sets no retries). The figures kept and the wait survive a relaunch. **An open trip re-asks** a grade whose last answer was empty on its next recompute, the provider's waits doing the spacing; a call that joined another grade's attempt is not counted as answered (R13-9). The check made when a figure is fetched uses the same whole-UTC-day rule as the one made when it is used, through the end of day 35.
- **Age** (counted in whole UTC days from the week's date, day 0 being its Monday, because a figure dated in UTC is aged in UTC). With no newer week loaded, the figure is marked **"latest available" from day 10** (R9-5) and is **usable through day 35 (day 35 used, day 36 not)**; from day 36 the leg takes order 4. A current figure is never marked: day 10 is three days after a newer week is due, past EIA's weekly publication with a holiday's delay.
- **One timeline, the sample's week of Mon, Jun 7, 2027** (published Tue, Jun 8): current, with no request, until a newer week is due from **Mon, Jun 14, 00:00 UTC** (Sun, Jun 13, 6:00 PM MDT; Unix 1,812,931,200). On Jun 14, **before EIA publishes** the week of Jun 14, the first trip that needs the figure makes one request; it brings only the week of Jun 7, which counts as a failure, so no request is made for 6 hours and the legs keep "week of Jun 7", unmarked. **After EIA publishes**, the next request (6 hours or more after the last failure) brings the week of Jun 14, which replaces it ("week of Jun 14", current until Mon, Jun 21, 00:00 UTC). If no newer week has loaded by **Thu, Jun 17, 00:00 UTC** (day 10; Wed, Jun 16, 6:00 PM MDT; Unix 1,813,190,400), the week of Jun 7 reads "week of Jun 7, latest available". It is used through day 35, Mon, Jul 12, and **used until Tue, Jul 13, 2027, 00:00 UTC (Mon, Jul 12, 6:00 PM MDT)**, Unix second 1,815,436,800 (R8-3); from then the leg takes order 4. Offline at any point, an attempt waits 60 seconds, not 6 hours. At the sample's clock (Sat, Jun 12, 7:30 AM MDT, 13:30 UTC) the figure is on day 5: current, unmarked.
- **While loading**, with nothing cached and the source on: "Finding the regional price…" and "–".
- **Where a cost depends on an unpriced leg**, its day's Fuel and Day total and the trip's Fuel and Total are "–", never the partial sum; the caption says how many legs are priced ("15.7 gal · 4 of 5 legs priced"), and the priced legs keep their own costs on their drive rows.
- **In a metric region** fuel figures keep their US units, each with its unit named, and claim no reconciliation, until the metric-fuel round.

### 6.7 The fuel range check

Opt-in, per trip (`fuelReservePercent`, 2.13; R12-1), pure arithmetic in `IterCosts` on the trip's legs in tenths, its Fuel stops in trip order and the vehicle. It **assumes a full tank when the trip starts and at each Fuel stop**, and the row's foot says so. **The range** is the tank × the trip's economy (the basis in use) × (1 − the reserve), shown with "about" and rounded **down** to a whole mile, never up: a 15.8 gal tank at 32 mpg with a 15% reserve is 429.76 mi, "about 429 mi" (an illustration). An electric vehicle uses its range figure × (1 − the reserve) the same way. **The stretch** is the exact sum, in tenths, of the legs from the start or the last Fuel stop that is not skipped; a night does not refill the tank. When a stretch is longer than the range, the Day pane of the day in which the range runs out carries the warning "No fuel stop for 312.4 mi · range about 290 mi" (2.5, Flags); a stretch that ends exactly at the range raises none. **The stretch is compared with the range as shown**, the rounded-down whole mile, never with the unrounded product, so the check never under-warns and over-warns by less than a mile (R13-2). With the illustration's 429.76 mi, shown "about 429 mi": a stretch of 429.0 mi raises nothing; 429.5 mi warns (it would be silent against the exact figure); 429.8 mi warns. The warning's words carry both figures, the stretch and the range, so the half-mile case explains itself. Flags only: it moves nothing and adds no stop. The warning's Find Fuel Stops button (2.5) opens Results along the stretch; nothing is added until he picks (R20-v). **Estimated drives** (R15-3): a stretch holding an estimated drive is judged on its **lower bound**, the measured legs' shown tenths plus each estimated leg's straight line. The bound is rounded **down** to the whole unit it is printed in and compared with the shown range by the same strict "greater than"; when it exceeds the range the warning prints it as a bound, in whole miles and never in tenths (tenths read as measured, 6.1): "No fuel stop for at least 312 mi · range about 290 mi". Otherwise each day the stretch touches reads one note, **"Drives estimated · fuel range not checked"**, spoken so, at the note's rank. **Measured first, two states** (R16-2): a measured stretch that passes the range warns where it passes, whatever follows, so a later unknown never withdraws an established fact; the check knows two states, measured or not, and **a drive still loading is an estimated one** (there is no "loading warns nothing"). The words "· fuel range not checked" appear exactly when the day's "Drives estimated" does, with no timer of their own. A later day of an unvouched stretch whose own drives are all measured reads its own note, **"Fuel range not checked · an earlier drive is estimated"**. The bound is worked from the estimated or loading drive's **two coordinates** (their straight line), never from that leg's stored metres (an estimate's metres are the straight line × 1.3, and a split half's are a forecast; neither is a lower bound). A stored reserve outside 0 to 50 reads as switched off, through one parse, the stored figure kept. With the check on and the vehicle lacking the economy figure the trip uses, Trip Settings shows "Needs the vehicle's economy", which pushes the vehicle form. So "at least 291 mi" against "about 290 mi" warns, and "at least 290 mi" against "about 290 mi" does not and reads the note: a bound of 290.9 is never a warning and never silent. The flag carries its length as one of two things, measured tenths or an at-least whole figure, so no view can print a bound in tenths. **The reserve is shown as stored**: a stored reserve that is not one of the steps reads as it is ("17%"), never "–", and the stepper's next press moves to the nearest step in that direction. A vehicle with no tank size: no check, and the row reads "Needs the vehicle's tank size".

## 7. Go

Wireframes: `07-iphone-go-tray`, `08-iphone-go-medium`, `12-go-live-activity`.

### 7.1 The tray

While a trip runs, Go is the root of the panel. The tray is the same at every detent; lower detents only add below it. Its times and words are the engine's (6.3, 6.4). Wireframes 07 and 08 draw `GoSample.leaveSoon` as corrected by E23: Sat 24 Oct 2026, 4:17 PM, heading for Mesa Arch's blue hour at 6:29 PM. The fixture trip is being restructured so that no sample case shows Late unless it is meant to; `leaveSoon` keeps every figure these frames and frame 12 show.

| Line | Type | Content |
|---|---|---|
| **1. Status** | StatusLabel in `headline`, semibold, role colour. Trailing: "Live sky" (`footnote`; "Sample sky" in a sample run) and a compact chip with the live score | The one word that says whether to move. It is the first line of the tray, above the countdown. Which word, and from which engine value, is in the table below |
| 2. Overline | `footnote` semibold, secondary | what the number counts to |
| 3. Display, with the primary button trailing (124 × 44, `.borderedProminent`) | `display` | the countdown |
| 4. Leave-by line | `headline` | the clock time with its day word, and the stop: "by 4:28 PM today · Mesa Arch". **One line:** it breaks only at " · " (no-break spaces inside each part) and drops its window part ("· golden hour 5:51 PM") when it does not fit, since the facts' third column already states the window |
| 5. Facts | FactPairs (4.6), three equal columns | **Drive · live** "1 h 20 min" (the label says the basis, one of three: `Drive · live`, `Drive · typical`, `Drive · estimated`. **A straight-line estimate is labelled an estimate wherever Go shows it; "typical" is used only for a leg that came from a route** (R11-9). With legs in memory only, the sample-data app's Go reads "Drive · estimated" until a route answers, then "Drive · live"; frames 07 and 08 draw `GoSample.leaveSoon`, whose leg is live, so they read "Drive · live"); **Arrive** "5:48 PM" (when you park, leaving at leave-by, or now once that has passed: max(leave-by, now) + the drive, so `leaveNow` at 4:18 PM reads 4:18 PM + 1 h 30 min = 5:48 PM); the window by name, **Blue hour** "6:29 PM" |

**The status line, by state.** A fit word needs a spare figure, and the engine gives Go one only while you are at a stop (`StayCost`). Where it gives none, the tray does not invent one.

| State | Status shows | From |
|---|---|---|
| Not at a stop: armed, between stops | the clock word: On time, Nearly time, Leave now, Late · 6 min, Missed | `LiveSchedule.next.status` (`LiveStatus`) |
| Driving | **On time** for `early`, `leaveSoon` and `leaveNow` alike (you have left, and you will be at the stop by set-up; "Leave now" is never shown to someone already driving); Late · 15 min; Missed | the same status |
| At a stop, a next leg with a deadline | the next leg's fit word: Fits, Tight · 4 min spare, or Does not fit · short 9 min; from "Nearly time" on, the clock word replaces Fits and Tight; Does not fit stays, because it says what the clock word hides (leaving on time cuts the shoot short) | `StayCost.latestDeparture − plannedDeparture`, `StayCost.cutsShortBy`; then `LiveStatus` |
| At a stop, no next leg with a deadline (the next stop is a lodging with no fixed time, or this is the trip's last stop) | At stop | `LiveStatus.atStop` |

| Phase (`GoPhase`, `LiveStatus`) | Status | Overline | Display | Leave-by line | Button |
|---|---|---|---|---|---|
| armed, the leave-by is not today (`GoSample.armedEarly`, Sat 9:11 PM) | On time | Leave | 6:23 AM | tomorrow, Sun, Oct 25 · Fisher Towers | Navigate |
| between stops, more than 15 min before leave-by (`betweenStops`, Sat 4:17 PM) | On time; no fit word | Leave in | 22 min | by 4:39 PM today · Mesa Arch | Navigate |
| `leaveSoon` (Sat 4:17 PM) | Nearly time | Leave in | 11 min | by 4:28 PM today · Mesa Arch | Navigate |
| `leaveNow` (Sat 4:18 PM; a 1 h 30 min drive, margin 14 min) | Leave now | Margin left | 13 min, counting down to the moment you would be late | set up by 6:09 PM · Mesa Arch | Navigate |
| driving, on time (`drivingOnTime`, Sat 5:01 PM) | On time | Arrive in | 21 min | at 5:22 PM · Dead Horse Point · golden hour 5:51 PM | Navigate |
| driving, `late` (`drivingLate`, Sat 5:01 PM) | Late · 15 min | Arrive | 5:46 PM | 15 min after set-up should begin · golden hour 5:51 PM | Navigate. Under the facts, the next-best stop the engine offers (`LiveAlternative`): "Or Mesa Arch for blue hour 6:29 PM · arrive 6:01 PM" |
| driving, `missed` (`drivingMissed`, Sat 5:01 PM) | Missed | Arrive | 7:01 PM | after golden hour ends at 6:28 PM · Dead Horse Point | Navigate; the next-best stop as above |
| at stop, before the window | At stop, or the next leg's fit word | Golden hour starts in | 22 min | starts 5:51 PM · Dead Horse Point. One-line forms (the inline widget, VoiceOver, the notification) read "Golden hour starts in 22 min". The old at-stop wording "Now Shooting" is never used before a window | Done Here (`.bordered`) |
| at stop, in the window (`atStopShooting`, Sat 5:53 PM) | Fits (the next leg: free 6:28 PM, leave by 7:43 PM) | Light ends in | 35 min, to the terrain-adjusted end when the snapshot has one (E24) | until 6:28 PM · next: leave by 7:43 PM for Moab lodging | Done Here |
| at stop, the next leg does not fit (`atStopStayCost`, Sat 5:58 PM) | Does not fit · short 24 min | Light ends in | 30 min | until 6:28 PM · next: leave by 6:04 PM for Moab lodging | Done Here |
| between stops, overnight (`betweenOvernight`, Sat 7:05 PM) | On time; no fit word | Leave | 4:55 AM | tomorrow, Sun, Oct 25 · Fisher Towers. When the engine suggests the evening drive (`suggestedDeparture`), a line under the facts: "Or drive tonight" | Navigate |
| a later window, forecast only (`nextWindowForecast`, Sun 9:00 AM) | On time | Leave in | 6 h 54 min | by 3:54 PM today · Delicate Arch | Navigate; the sky module says "Forecast 71" and no "Live" |
| paused | | Paused | | the trip name | Resume |
| finished (`finished`, Sun 7:00 PM) | | | | "Canyonlands Weekend is finished" · stops shot, best score. The title keeps "is finished" together: on two lines it breaks before "is", never before "finished" alone (6.1, Line breaks) | Close |

The cases in brackets are `GoSample` cases at their own clocks. `GoSample` is four feasible trips (`GoSamplePlan`: `mesaEvening`, `deadHorseEvening`, `bothEvenings`, `driveTonight`), each with the light engine's windows, so no case shows Late or Missed unless it is meant to. SAMPLE-DATA section 5 has every figure.

- The Late figure is the engine's (`lateBySeconds`, E22): in `drivingLate` you park at 5:46 PM against a set-up that should begin at 5:31 PM.
- The leave-by is the plan's leave-by (6.4). The arithmetic is one tap on the leave-by line, each part labelled: "Blue hour 6:29 PM − set up 20 min − walk in 8 min − margin 13 min − drive 1 h 20 min = leave by 4:28 PM."
- The leave-by time **always** carries its day word (fixes rough spot 3).
- When the freshness limit passes, the display stops counting: it shows the clock time instead ("4:28 PM") with "ETA from 3:59 PM" and the warning role, as `GoText` does today.
- An automatic arrival or departure shows an inline row above the status for two minutes: "Arrived at Mesa Arch" with a Not Yet button. It is a row, not glass.
- The primary button is on the panel, so it is `.borderedProminent`, not `.glassProminent` (fixes the glass-in-content departure in AUDIT section 5).

**Below the tray.**

| Detent | Adds |
|---|---|
| Medium | A row of three equal `.bordered` buttons: Leave Now (I'm Here while driving), Skip Stop, End Trip (confirms with a dialog). Then the three modules of **your next move beside the light where you are**: **Light here** (LightHere in its Go form, 4.6: the next window at the stop you are at, else your location, else the last stop passed; its countdown, times, light bar with the now tick, the next four hours (those available from now, up to four, omitted with fewer than one, R14-4), the source line); **Tonight** (one row: "Tonight", tonight's stay as booked, by the same builder as the Next Trip card's night line (2.1), and when two stays share a night, the later booking: its name, confirmation, its nights when more than one and the booking's total, "Lodge at Whitefish Lake · WF-2231 · $189.00" or "Lodge at Whitefish Lake · WF-2231 · 3 nights · $567.00", and the plan's arrival there. "Tonight" is the calendar day's night: after midnight, while still driving to that bed, it names the new day's night (a question for the owner's showing; R15-10). The booking's total differs on purpose from the Day pane's Lodging pair and Summary, which show the night's share and the nights counted in the trip; neither is to be changed to match the other. On a night with no stay (2.5, Nights), "No place to stay" with Find a Place to Stay from phase 3; on the last day with no stay covering its night the module is absent. A tap opens the stop's card at its Stay module; when it opens the stay the row draws the house chevron trailing (4.6), with the hint "Opens the stay"; none on a night with no stay or where there is nowhere to open (R20-t)); **Fuel** ("Fuel", the next leg's fuel with its price, and no "drive estimated" after it (the tray's "Drive · estimated" says so), "1.8 gal · $5.58 at $3.098", and, as the one fuel figure on the screen, its source, "EIA Rocky Mountain average, week of Jun 7" (6.6); at a Fuel stop, **Price here**, the field for the pump's price, which prices every leg to the next priced Fuel stop, offered wherever the trip is not electric, as in 2a: without a vehicle it is per gallon with no grade, beside Choose Vehicle (R19-5); under it, from phase 3, "Fuel stops on this leg", Along the Way for Fuel only). Then a "Sky at Mesa Arch" module: "Live 64 Good, steady" (`headline`), the regular chip with the window's time, and FactPairs on three equal columns: **Forecast** "60"; **Station KCNY** "6 min ago" (with the shield when the station is military); **Confidence** "Medium". "Today" with "2 stops left today", and a LightBar with the now tick and no labels |
| Large | Weather now, here and at the stop (temperature, cloud, visibility, wind speed, rain, each with station and age). Today's Day pane (2.5) and today's full timeline with done rows dimmed and ticked; the engine's next-best stop (`LiveAlternative`) where it offers one. Alerts. Freshness: one source line each for location, ETA (with the distance in tenths, as inside a trip: "Apple Maps, live · 51.0 mi · 2 min ago"), conditions and the offline pack. Permission rows when something is off. A Search button in the bar pushes Home over Go |

**If you stay for golden hour here.** At a stop, Go's stay-cost line ("Does not fit · short 24 min", from `StayCost`) gains the question it answers, at the medium and large detents, under the three modules, when the stop's window, or the next window there, ends after the plan's departure: a module titled "If you stay for golden hour here" (the window's name), with the new departure (the window's end), the arrival it gives at the next stop and at tonight's bed, and the flags it raises as StatusLabels (a deadline missed, "Arrives after your 10:00 PM latest arrival", no rest before tomorrow's start), then "Tomorrow unchanged · day start 8:00 AM" or what changes, and two `.bordered` buttons, **Stay for Golden Hour** and **Keep the Plan**. It is worked by the same scheduler (E25 for flexible stops), never a second engine. Staying sets the stop's shoot-until to the window's end; the plan changes only through the scheduler, the times that move show struck through (6.1, Change), and Undo restores them.

**The small detent is unchanged** by the three modules and the stay question: it is the tray (1.2, D14, L4).

**No search control at small and medium.** While Go is the root the tray has no search field and no Search button at the small and medium detents: the tray is the whole surface there. Pulling it to large shows the bar with Search, which pushes Home over Go (1.2).

**Small detent while Go runs** is the tray, its height measured from its content: the content plus the padding under the facts, 4 pt in the iPhone sheet (the sheet already keeps the home indicator's area clear) and 16 on the Mac and iPad, rounded up to a whole point so no fraction of the content overflows (`GoTrayHeightKey` publishes that figure), growing with the text size to 280 at most; beyond that the facts row moves to the medium detent. The map's bottom inset follows it (3.7), so the Apple Maps mark sits above the tray.

**iPad.** The tray is the first section of the sidebar column, the same five lines at the sidebar's width (320 to 400), with the medium content (the three modules included) under it in the same scroll; the map is beside it, not under it, so nothing is covered. There is no separate frame for it: it is the column of wireframe 08 from the tray's top down.

**The map in Go**, on every platform (the Mac's map as the iPhone's). While a Go session runs the map shows only three things: your position, the next stop as the selected stop (its number, or the bed or the house), and the leg from you to it, a straight line until routed paths arrive in phase 2. Results, saved places and the rest of the trip are not drawn. Entering Go issues one framing command for you and the next stop inside the framing area, above the tray (rule 13's framing); following and the re-frame cadence are phase 2's (rule 13). The whole multi-day trip is never framed at the start of a run (fixes rough spot 11). The location dot is where you are: before you leave, that is the start of the leg. From phase 2 the driven part of the leg dims and the route never runs under the next stop's name. Offline, the leg and the next stop stay, the offline plate shows, and the tray's status reads "Offline · ETA is an estimate".

**States.**

| State | What shows |
|---|---|
| No trip running | Go is not in the panel. Start Trip is on a trip whose first day is today or tomorrow; the Next Trip card shows the countdown |
| Location not granted | Start Trip asks, with one sentence: "Iter uses your location to time each leg and to know when you arrive." Without it Go runs on the plan's times and says "No location · using planned times" |
| Notifications not granted | A permission row at large; Go still works |
| Offline | above |
| Low Power or battery under 20% | "Updating less often to save battery" in the freshness lines |
| Sample run | no sample row: the status row reads "Sample sky" in place of "Live sky" |

**Acceptance.**
1. At the small detent the tray shows the status, the overline, the display number, the leave-by line, the three facts and the button, with nothing clipped at the default text size and a 12-hour clock. The detent is the tray's measured height, not a fixed figure (content plus 4 pt in the sheet, 16 on the Mac and iPad, rounded up to a whole point), and the leave-by line is one line.
2. The status is the tray's first line. At a stop, a next leg that reads Tight on the trip timeline reads Tight in the tray, with the same spare when the drive time is the same. Away from a stop the tray shows the clock word and never a spare figure.
3. A leave-by that falls tomorrow reads "tomorrow" beside its time.
4. With the ETA older than 15 minutes the display shows a clock time, not a countdown.
5. The map shows you and the next stop above the tray; the next stop's plate is never under the tray; the Apple Maps mark and Legal link are fully visible above the tray.
6. Navigate opens Apple Maps with the next stop as the destination and the rest of today's stops as waypoints.
7. With `-IterGoSample leaveSoon` (after E23) the tray reads as in wireframe 07: Nearly time, 11 min, by 4:28 PM today · Mesa Arch, 1 h 20 min, 5:48 PM, 6:29 PM, live sky 64.
8. At a 50 min walk-in, "Late" shows as soon as leaving now would put you at the stop after set-up should begin; "Leave now" lasts exactly the margin (E22).
9. At the medium detent Light here, Tonight and Fuel follow the buttons row; every Light here figure equals the place card's module 3 for the same place, day and window, and the small detent's height is what it was without them.
10. "Stay for Golden Hour" moves the plan only through the scheduler: every changed time shows struck through beside its new value, Undo restores the plan, and "Keep the Plan" changes nothing.

### 7.2 Live Activity and Dynamic Island

One activity per day of the trip, started when the run is armed within 8 hours of the first leave-by and ended one hour after the day's last window (within the HIG's eight-hour guidance; a multi-day trip gets a new activity each day). Views read `GoSnapshot` only.

| Presentation | Size | Content |
|---|---|---|
| **Lock Screen and banner** | at least 160 high | Leading: the status (StatusLabel, `subheadline` semibold); overline (`footnote` semibold); display countdown (`largeTitle` bold); "by 4:28 PM today · Mesa Arch" (`subheadline`). Trailing: large score chip, and under it "Live, steady · 4 min old" (`caption`). Bottom: a strip from now to the end of the window, **drawn to scale in time**, with marks at leave, arrive and window start, each labelled with its full clock time in `caption` ("4:28 PM leave", "5:48 PM arrive", "6:29 PM blue hour"; the first label starts at its mark, the second ends at its mark, the third ends at the strip's end, so they never collide); the window span is in its ramp colour; the strip's progress advances by itself |
| **Compact leading** | fits 52 wide | window symbol and the score (two digits, `subheadline` bold) |
| **Compact trailing** | fits 56 wide | the countdown, `subheadline` semibold, tabular |
| **Minimal** | inside a 28 pt circle | a ring that fills toward the next event, with the minutes inside when under 100, else the window symbol |
| **Expanded** | 160 high | Leading region: stop name (`headline`), the window and its time ("Blue hour 6:29 PM"). Trailing region: "Live 64" (`headline` bold), "forecast 60 · steady". Bottom region: one line with the status and the leave-by with its day word ("Nearly time · leave by 4:28 PM today"), then the display countdown and a Navigate button (white capsule, the one accent-free action; it opens the app's hand-off link) |

- Every leave-by on these surfaces carries its day word, and every clock time its AM or PM in a 12-hour format (6.1).
- Countdowns and progress use self-updating text and `ProgressView(timerInterval:)`, so they tick with no update from the app. The preferred text is `Text(.currentDate, format: .offset(to:allowedFields:maxFieldCount:sign:))` (iOS 18) limited to hours and minutes with `sign: .never`; the declaration is in the SDK, the exact text it prints was not run here, and the fallback is `Text(timerInterval:countsDown:showsHours:)`.
- Key text is medium weight or heavier. Margins are concentric with the island. Every presentation works in the tinted and clear appearances: the display number is `widgetAccentable()`, the chip falls back to an outline with the score.
- After `staleDate` the chip loses its fill, gains the clock badge, and the caption reads "as of 3:59 PM".
- The same views serve StandBy, CarPlay's Live Activity area and the Mac menu bar (where iPhone activities appear); the compact pair must read there too.
- The deprecated `+` on `Text` at `GoWidgetViews.swift:252-253` is replaced by string interpolation.

### 7.3 Notifications

Local only, as today. Words change; triggers do not.

| Notification | When | Title | Body | Actions |
|---|---|---|---|---|
| Nearly time | leave-by − 15 min (`LiveSchedule.leaveSoonLead`) | Leave in 15 min | Mesa Arch · leave by 4:28 PM · 1 h 20 min drive · blue hour 6:29 PM | Navigate |
| Leave now | at leave-by | Leave now for Mesa Arch | 1 h 20 min drive · park by 6:01 PM · set up by 6:09 PM | Navigate |
| Drive got longer | the live ETA grows by 10 min or more | Leave by 4:16 PM (was 4:28 PM) | Traffic added 11 min to the drive to Mesa Arch | Navigate |
| Late | when the status becomes `late` (E22) | Late for Mesa Arch · 6 min | Leaving now you are ready 6 min after blue hour starts at 6:29 PM | Navigate |
| Sky changed | the score moves 15 or more, or changes band | Blue hour at Mesa Arch now 72 (was 45) | High cloud moving in · live, 6 min old | Open |
| Window starting | at set-up time, at the stop, optional | Blue hour in 20 min | 6:29 PM at Mesa Arch | |

Every time carries its day word when it is not today. Interruption level stays `.active`. Identifiers stay stable per stop and kind so a new ETA replaces the pending request.

### 7.4 Widgets

| Family | Content |
|---|---|
| `systemSmall` (158 × 158) | Overline; display countdown (`title` bold, `widgetAccentable`); "by 4:28 PM today"; stop name; "Blue hour 6:29 PM"; compact chip at the top-trailing corner |
| `accessoryRectangular` | "Leave in 11 min" (`headline`); "by 4:28 PM today"; "Mesa Arch · live 64" |
| `accessoryInline` | "Leave 4:28 PM today · Mesa Arch" |
| `accessoryCircular` | the minimal ring |
| **Today**, a second widget (phase 4; its families and frame are drawn then) | Your next move and the light where you are: while a trip runs, the next leave-by with its day word and the stop ("Leave 4:28 PM today · Mesa Arch"), tonight's stay by name; with none running, the next trip's three lines of the Next Trip card (2.1). Then Light here at your last known location: the next window, its start and the compact chip. Figures from the same snapshot and conditions values as Go and the card; no second computation |

With no trip running the Go widgets show the next trip: its name, "starts tomorrow", and the first leave-by. With no trips: "No trip planned" and nothing else. A timeline entry is written at each leave-by, as today.

---

## 8. Mac menus and keyboard shortcuts

Every toolbar command is here (G16). Shortcuts that Maps has keep Maps' keys. Standard shortcuts keep their standard meaning. Items are disabled, not hidden, when they do not apply. Built with `.commands`: `CommandGroup(replacing:)` for standard groups, `CommandMenu` for Place and Trip.

| Menu | Item | Keys | Same as Maps | Notes |
|---|---|---|---|---|
| **Iter** | About Iter | | | |
| | Check for Updates… | | | kept |
| | Settings… | ⌘, | yes | |
| | Garage… | | | opens Settings at its Garage pane (2.14), with or without a trip open |
| **File** | New Trip… | ⌘N | | |
| | New Folder | ⇧⌘N | | in Trips or Saved Places, by focus |
| | Import… | ⌘O | | `.iter` files |
| | Export Trip… | ⇧⌘E | | |
| | Export Library… | | | |
| | Share ▸ | | yes | system share menu; holds Send to iPhone |
| | Close | ⌘W | yes | |
| | Close Trip | | | phase 3; enabled while a trip is open; the same as the inspector's Close (2.5, R10-3) |
| **Edit** | Undo, Redo | ⌘Z, ⇧⌘Z | yes | library and trip edits. The cost edits' undo names: "Change Gas Price", "Change Electricity Price", "Change Vehicle", "Change Economy", "Add Vehicle", "Edit Vehicle", "Delete Vehicle", "Set Default Vehicle"; clearing a gas price is "Use Averages", and clearing an electric trip's price is "Change Electricity Price" (R18-12). A stop's undo names follow the row's word (R18-15): a change of the Kind row is "Change Kind", whichever store writes it, and one step; skipping is "Skip Stop" and un-skipping "Unskip Stop". Add Stop, Move Up, Move Down, Move to Day and Remove from Trip are each one undo step named by that word, a move between days included (R22a-4). **The library's undo manager follows the key window on the Mac**, and on the phone the host gives the cost models the manager the library has, so a trip edit and a cost edit made together land on one stack (R18-16). **One costs store per container; undo belongs to the window** (R14-3): two windows on one trip read the same costs; an edit is undone in the window that made it, in the same stack as that window's trip edits, and a Garage edit made in the Mac's Settings window is undone there. **Two windows** (`SEAM-UNDO-NOTES.md` section 2, accepted): an undo puts back only the fields its own write changed, on the record as it stands, so it never silently discards a later edit another window made to a different field; the redo is registered the same way; on one field both windows changed, the last undo wins. A vehicle is undone per field; undoing a delete restores it with its default flag and its place in the list; an edit or add undone after another window deleted the vehicle does nothing, and an add undone after another window changed the vehicle does nothing (neither registers a redo); a write that changes nothing registers nothing and moves no date (R14-10) |
| | Cut, Copy, Paste, Delete, Select All | standard | yes | |
| | Copy Coordinates | ⌥⌘C | | selected place |
| | Search | ⌘F | yes | focuses the sidebar field |
| | Search This Area | ⇧⌘F | | |
| | Drop Pin | ⇧⌘D | yes | at the map centre |
| **View** | Explore | ⌘1 | yes | |
| | Driving | ⌘2 | yes | |
| | Satellite | ⌘4 | yes | ⌘3 is left free: Maps uses it for Transit, which Iter does not have |
| | Show Labels | | yes | Satellite only |
| | Show 3D Map | ⌘D | yes | |
| | Show Light Direction | ⌥⌘L | | |
| | Show Daylight | | | |
| | Show Radar; Show Yesterday's Cloud | | | |
| | Score Pins By ▸ Next Light, Sunrise, Golden Hour, Night | | | |
| | Zoom In, Zoom Out | ⌘+, ⌘− | yes | |
| | Rotate Left, Rotate Right | ⌥←, ⌥→ | yes | |
| | Snap to North | ⇧⌘↑ | yes | |
| | Go to Current Location | ⌘L | yes | |
| | Back | ⌘[ | | one level in the panel; Esc does the same |
| | Show Sidebar / Hide Sidebar | ⌃⌘S | yes | |
| | Show Trip Inspector / Hide Trip Inspector | ⌥⌘I | | phase 3; hides and shows only, never closes the trip (R10-2) |
| | Enter Full Screen | ⌃⌘F | yes | system |
| **Place** | Add to Trip ▸ | | | trips, then days, then New Trip… |
| | Save Place / Remove from Saved | ⌘S | | "Save" keeps its meaning: it saves the selected place |
| | Directions | ⌘R | yes | opens Apple Maps with the place, or the rest of the day when a stop is selected |
| | Look Around | ⌘K | yes | |
| | More from Apple Maps | | | system place detail |
| | Refresh Conditions | ⇧⌘R | | was ⌘R (O6) |
| | Previous Day, Next Day | ⌥⌘←, ⌥⌘→ | | the card's day, or the trip's day when the inspector has focus |
| | Move Pin | | | own spots and dropped pins |
| | Edit Place… | | | |
| | What's Here? | | | also in the map's context menu |
| **Trip** | Add Stop… | ⌘T | | |
| | Previous Stop, Next Stop | ↑, ↓ | | when the timeline has focus |
| | Trip Settings… | | | no key: ⌥⌘T is the system's Show Toolbar. It replaces Change Dates… and Set Start Place… (2.13) |
| | Summary | | | pushes Summary (2.12) in the inspector |
| | Open Day in Apple Maps | | | the selected day's stops in order; phase 3, with E9 |
| | Find Stops Along the Way… | | | Results along the selected day's route; phase 3 |
| | Send to iPhone | | | kept |
| | Duplicate Trip | | | no key: ⌘D is Show 3D Map, as in Maps |
| | Delete Trip | ⌘⌫ | | with the trip selected in the sidebar |
| **Window** | standard | | yes | |
| **Help** | Iter Help | ⌘? | yes | |
| | Score Legend | | | |
| | Data Sources and Credits | | | opens Settings ▸ Sources |
| **Debug** (debug builds) | Seed Sample Trip, Show Layout Grid, Load 2,000 Sample Pins | | | the third is new |

Mouse and trackpad on the map: double-click zooms in, ⌥-double-click zooms out, as in Maps (MapKit's default). Control-click on the map: Drop Pin, What's Here?, Search This Area, Copy Coordinates. Control-click on a pin or row: the Place items. Control-click on a trip row: the Trip items.

The same shortcuts work on iPad with a keyboard (`.keyboardShortcut` on the shared commands).

Removed: the menu named "Go" (Find ⌘1, Trips ⌘2, Saved ⌘3) and View ▸ Map Style ▸ Hybrid, Standard, Satellite.

---

## 9. Accessibility, per surface

Applies everywhere: system text styles (T1); 11 pt minimum on iOS and 10 pt on Mac (T2); 44 pt targets on iOS and 28 pt on Mac (A1); no meaning by colour alone (C2); every symbol labelled (A2); headings carry `.isHeader`. A row that opens carries a hint that says where it goes (R20-f). A row that puts a label and a value or control on one line stacks them, label first, from `accessibility1` (R20-m).

| Surface | VoiceOver | Dynamic Type (iOS) | Reduce Transparency | Increase Contrast | Reduce Motion | Keyboard (Mac, iPad) |
|---|---|---|---|---|---|---|
| **Map** | The map is one container. Rotor: Places (pins in rank order), Stops (in trip order). A pin reads "Mesa Arch, sunrise 7:24 AM tomorrow, score 58, Good". A cluster reads "12 places, best score 80. Double-tap to zoom."; a stop cluster names its stops: "Stops 3 to 5. Double-tap to zoom.", "Stops 4 to 9, with lodging." Routes and light lines are not elements; their facts are on the cards | Pins switch to the 1.25 × bucket at `accessibility1` | Pins and plates are opaque already | Pins gain a 1 pt ink outline; routes use `route/activeHC`; the casing widens by 1 pt | Camera commands are unanimated | Tab moves through pins in rank order when the map has focus; arrows pan; ⌘+ and ⌘− zoom |
| **Map controls** | "Map modes, menu", "Location, off. Double-tap to follow", "3D, off", "Compass, heading 34 degrees. Double-tap for north" | Symbols follow `imageScale`; buttons grow to 52 pt at accessibility sizes | System glass frosts by itself | System glass gains its border | Materialise becomes a fade | Each has a menu item with a shortcut |
| **Panel (sheet, sidebar)** | Reading order: search, chips, sections. The grabber is operable ("Sheet, half height. Swipe up or down to resize") | Rows grow; no row, card or module has a fixed height; a divider starts at its row's text edge at every size (4.3). From `accessibility1` the chip moves under the text and the row states the same facts as text; FactPairs stack as rows; the Next Trip card puts its countdown under the name | `isOnGlass` fills (`.fill.tertiary`) become `background/module`, opaque | Module fills gain a hairline; secondary text uses the HC token on opaque grounds | Content changes cross-fade | Full keyboard access; ⌘F focuses search; arrows move through rows; Return opens; Esc goes back one level |
| **Suggestions** | Each row reads title, subtitle and kind ("Apple Maps suggestion"). Bold highlights are not announced | Subtitles wrap to two lines | as panel | as panel | | arrows and Return from the field |
| **Place card** | Header reads name, locality, then the chip sentence. Module 3: "Sunrise tomorrow, Tuesday, December 8, 7:24 AM, in 13 hours 4 minutes. Score 58, Good, high confidence. NOAA HRRR, 42 minutes old." The week grid is a table with row and column headers; each cell reads "Wednesday, golden hour, 78, medium confidence" ("quick forecast" in place of the confidence while its score is quick). The LightBar has a summary. The action tiles read their word | The large chip moves under the name at `accessibility1`. The actions are four across while the widest label fits its tile (the default size on every phone), two rows of two from `xxLarge`, and from `accessibility3` one column of full-width rows with the word beside the symbol. The week grid scrolls sideways with the label column pinned and the selected day in view. Module heights follow their content | as panel; the Mac card's glass frosts by itself | chips outlined; dashed low-confidence outline stays distinct from the solid outline | numeric transitions off | Tab order follows the reading order; ⌘S, ⌘R, ⌘K act on it |
| **Timeline** | A leave and its drive are one element (4.4). A stop reads "Stop 6, Mesa Arch. Sunrise window starts 7:25 AM, until 8:07 AM. Score 82, Great." Custom actions: Move Up, Move Down, Move to Day, Remove from Trip, the same as the stop row's context menu (2.5, Stop actions; R22a-2). Status is spoken as its word | The time lane is as wide as the widest time in the current clock format and text size; from `accessibility2` the time moves above the row content and the lane collapses. The day strip's score dot becomes text ("best 82") from `accessibility1`, and the selected day stays in view in the strip at every size | as panel | spine and nodes use `text/primary` | struck-through old values appear without motion | ↑ and ↓ move through stops; ⌥⌘↑ and ⌥⌘↓ reorder; Delete removes, with undo |
| **Costs bar, Day pane, Summary** | Each pair reads label then value ("Fuel, 48 dollars 64 cents, 15.7 gallons"); a gas price is spoken in one form everywhere: label "Gas price", value "3 dollars 9.8 cents per gallon" (an empty field "none entered, per gallon"; an unpriced leg "no price"; a dash "no data"); on an electric trip the Your price field's label is "Electricity price", spoken and never shown (R18-12); a flag is spoken as its word; a StatTable is a table with row and column headers, each totals row read by the word it shows: Summary's Days row "Trip, …", By Leg's "Total, …" (R20-e); By Leg is a disclosure. Each Day pane in Summary is one button, "Day 2, Sunday, June 13", its hint "Shows Day 2 in the trip" (R20-c) | FactPairs stack as rows and StatTable rows stack as FactPairs from `accessibility1`; the Day pane's zone moves under its time; no figure is ever shortened | as panel | as panel | figures change in place without motion | every pair that pushes Summary is focusable; ↑ and ↓ move between Summary's Day panes; every other row is reached as the system reaches any control, and the arrow keys inside a segmented control or a field keep the system's meaning (R20-o) |
| **InlineValueField** | label "Gas price", value "3 dollars 9.8 cents per gallon", text field (the one form, R12-8; empty: "none entered, per gallon"); an invalid entry announces its StatusLabel | grows with the text; at least 44 pt high | its fill becomes `background/module`, opaque | a hairline around the field | | Tab reaches it; Return commits, Esc restores (Mac) |
| **Trip Settings, Vehicle, Garage** | Standard forms and lists; each row's label is its field's; a picker row reads its level ("Year, 2023") | Standard | Standard | Standard | Standard | Return confirms, Esc cancels; the Mac picker's four pop-up buttons are in Tab order |
| **Go tray** | The tray is one summary element first ("Nearly time. Leave in 11 minutes, by 4:28 PM today, for Mesa Arch. Drive 1 hour 20 minutes, arrive 5:48 PM. Blue hour 6:29 PM."), then the button. Light here, Tonight and Fuel follow as three elements, and the stay question as one with its two buttons. The countdown is not announced every minute; a change of status is, as an announcement | The small detent grows to 280 at most; beyond that the facts row moves to the medium detent. The status stays the first line at every size | as panel | as panel | | not on Mac |
| **Live Activity, widgets** | Each presentation has one label with the same sentence as the tray | System-managed sizes; text never under 11 pt | system | The chip falls back to outline plus number in tinted and clear | Animations are the system's, under 2 s | |
| **Modal sheets** | Standard forms | Standard | Standard | Standard | Standard | Return confirms, Esc cancels |
| **Menus, toolbar** | Standard; every toolbar item has a label | | | | | all commands reachable |

Every new view of the road-trip premise (the Costs bar, the Day pane, Summary, Trip Settings, Garage, the vehicle sheet, the Stay module, Go's three modules) has an accessibility walk in a **hosted** test per screen: no button without a label (0.2 principle 12). A package test cannot read the accessibility tree offscreen on this Mac, so the walk is carried by the S items of the trip-costs team's hand-check list (R13-6; R14-10). Tests that go with this (run on renders in the build plan): one key screen (K5, the trip) with a 12-hour and with a 24-hour clock in phase 1; each of the six key screens in eight states (light, dark, Reduce Transparency, Increase Contrast, Reduce Motion, Differentiate Without Colour, glass fully tinted, glass clear); iOS at AX5; the Double-Length pseudo-language; one right-to-left language. Right-to-left mirrors the panel and the timeline (the time lane moves to the trailing side); the map, the LightBar (time still runs left to right) and clock digits do not mirror.

---

## 10. Performance budgets

Each budget has a number, the build it applies to, and how it is measured. Release builds on this Mac unless a row says otherwise. "Signpost" means an `os.signpost` interval or event from `IterPerf` (E12). The rig's scripts are the measuring tools: `scripts/bench-launch.sh` and `scripts/bench-pins.sh` ([RIG.md](RIG.md) sections 5 and 6), whose baselines on the current app are quoted below. Budgets marked **gate** stop a phase from closing.

| # | Budget | Number | Measured by |
|---|---|---|---|
| P1 **gate** | Mac, launch, Find | From `open`, median of 10 after a warm-up: window appeared ≤ 400 ms (today 386) and content ready ≤ 540 ms (today 523, range 507 to 596). The audit's "410 to 434 ms" is the window-appeared moment plus its polling, so it is the same measurement | `scripts/bench-launch.sh` |
| P2 **gate** | Mac, launch, seeded trip | Content ready (the timeline rows are loaded), median of 10: ≤ 1,040 ms (today 1,013, range 988 to 1,054) | `scripts/bench-launch.sh` |
| P3 | iPhone, launch to first interactive frame | Recorded in phase 1 on the headless simulator; later phases stay within +10 % of it. Device target 800 ms (EST) | Signpost `launch.ready` against process start |
| P4 **gate** | Typing | Each keystroke reaches `queryFragment` in the same run-loop turn (no added debounce). Local rows (Ask, saved matches, coordinates) are on screen within 50 ms of the keystroke. Apple's completions are on screen within 100 ms of the completer's callback | Signposts `search.key`, `search.local.shown`, `search.completer.callback`, `search.completions.shown`; a package test with a scripted completer asserts the model publishes in under 5 ms |
| P5 | Selecting a pin or row | The card's header and actions are on screen within 100 ms; they need no network | Signposts `select.begin`, `card.header.shown` |
| P6 **gate** | Panning with 2,000 pins | **Relative, on the same machine in the same run** (`scripts/bench-pins.sh` for the Mac render copy and `--ios` for the simulator, sizes 0, 40, 500, 2,000): the new map at 2,000 pins has a 95th-percentile frame interval (a) no worse than the **current app at 40 pins** (Mac baseline today: 18.8 ms, 60 fps; the current app at 2,000 pins is 6,768 ms) and (b) no more than 1.5 × its own figure at 40 pins. Simulator and render-copy frame times show how much worse a load is, not what a phone does, so they carry no absolute number. **Absolute, on a real iPhone when one can be installed on** (blocked today on the owner signing in to Xcode): p95 ≤ 16.7 ms, no frame over 50 ms, hitch time under 5 ms per second, by Instruments ▸ Animation Hitches | `scripts/bench-pins.sh` prints `iter-pan: pins=N … interval-ms median=.. p95=.. max=.. hitch-ms-per-s=..`; the rig's `-IterSeedPins N` and `-IterPanBench` are re-pointed at the new map in phase 1 |
| P7 **gate** | Pins never pile up | With 2,000 pins, at five scripted camera positions no two visible annotation frames overlap by more than 2 pt, and the selected pin is in no cluster. `.required` annotations (stops, saved places, leg labels, the dropped pin) are included in the check | A package test puts each annotation where the map's own projection puts its coordinate and bitmap, and finds overlaps (in a test process MapKit does not move a view for a later camera); the probe's dump (`-IterMapProbeDump`) reads the live frames |
| P8 | Handing 2,000 pins to the map | ≤ 150 ms of main-thread time, once | Signpost `map.annotations.apply` |
| P9 | Pin bitmaps | First render of a new pin image ≤ 2 ms on average; the cache holds at most 600 images | Signpost `map.pin.render`; a counter in the debug overlay |
| P10 | Changing the trip day | Timeline and route change within 100 ms and in one publish | Signpost `trip.day.change`; `BuildModel.rowsPublishCount` rises by exactly one |
| P11 | Idle | With the map still and a card open, the app uses under 2 % of one core averaged over 10 s | `top -l` sample in the smoke script; guards against a render loop |
| P12 | Engine | The five `EngineBenchmark` figures stay within 10 % of today's (AUDIT section 6) | `ITER_BENCH=1 swift test -c release --filter EngineBenchmark` |
| P13 | Memory | With 2,000 pins on the map, resident memory is at most 60 MB above the empty map (EST; recorded in phase 2 and then held) | `footprint` on the render copy |
| P14 | Go | A new snapshot reaches the tray in the next frame; the Live Activity is updated at most once a minute | Existing Go tests; signpost `go.snapshot.shown` |
| P15 | Glass | At most two custom glass clusters per screen; no glass view inside a scrolling list | Every custom glass surface is made through one of two wrapper views (`MapControlCluster`, `FloatingGlassPanel`); in Debug and rig builds each adds itself to a per-window counter on appear and removes itself on disappear, and the rig's content-ready line prints `glass=N`. A hosted test asserts N ≤ 2 for each key screen. Code review covers the scrolling-list rule |
| P16 | Trip arithmetic | A trip of 200 stops recomputes every distance, duration, fuel and lodging figure, each day's and the trip's, in under 16 ms on this Mac in release (50 ms in a debug test) | A timed package test in `IterCostsTests` |

Rules that keep the numbers:
- No directions request for a row that is not on screen; at most two in flight (unchanged).
- The completer is the only thing called per keystroke. A suggestion is resolved only when chosen.
- `MapSession` publishes annotation changes as diffs; scores arriving update the bitmap of the pins concerned, never the whole set.
- Light-direction lines and imagery timestamps are recomputed when the camera settles, never during a gesture.
- Nothing in a view body creates a `Date()`, a formatter or a random id.

---

## 11. Owner decisions

Each has the default the build uses until the owner says otherwise.

| # | Decision | Default | What the other choice costs or buys |
|---|---|---|---|
| O1 | **Minimum OS.** Stay at 26.0 or move to 27.0 | **Stay at 26.0.** Nothing in this spec needs 27. Three niceties are used behind availability checks: toolbar `visibilityPriority` (macOS 26.1), new POI categories in the Explore filter, `accessibilityPrefersCrossFadeTransitions` (26.4) | 27 would allow `presentationPlacement(.leading)` for an iPad floating panel and remove a few branches; 26 users would lose the app |
| O2 | **The private Mac glass variant** (`_variant` 17) | **Removed.** The Mac card uses public `.glassEffect(.regular, …)` | Keeping it risks a silent change on any macOS update and breaks G4 |
| O3 | **The iPhone tab bar inside the sheet** (D6) | **Removed.** One sheet, search at the top, Library below, Go as the root while a trip runs | Keeping tabs keeps the G20 conflict and the duplicated headers |
| O4 | **Dark-mode chip contrast and fixed chip text** | **Fixed:** text colour by luminance (4.5:1 at every score), chip text in text styles from 11 pt | The old look has white on bright orange at 2.57:1 |
| O5 | **Measured radii against concentric shapes** | **Concentric** in code; the measured values survive only as test expectations | |
| O6 | **⌘R** | **Directions**, as in Maps. Refresh Conditions moves to ⇧⌘R. ⌘1, ⌘2, ⌘4 are map modes | Keeping ⌘R for Refresh disagrees with Maps |
| O7 | **Default map mode** | **Explore** (muted standard). Satellite stays one keystroke away and the choice persists | Hybrid as default looks richer but pins and routes read worse on it |
| O8 | **Radar on the map** (IEM NEXRAD licence) | **Off** and disabled until approved in Settings ▸ Sources. Yesterday's Cloud (NASA) is available | Approving it adds live precipitation over the United States |
| O9 | **Route alternates, the steps list, avoid tolls and highways** | **Not built.** Directions hands off to Apple Maps | Building them needs engine changes (keep `MKRoute.steps`, request alternates) and more directions quota |
| O10 | **New York (serif) for place and trip names** | **Kept**, for those two uses only. All numbers and all other text are SF | Dropping it makes Iter plainer and loses the First Light voice |
| O11 | **Units and time format** | **Follow the system**, with overrides in Settings ▸ General | |
| O12 | **Go on iPad** | **Kept** as today (the tray in the sidebar) | Removing it simplifies the iPad shell |
| O13 | **Light direction on the map** | **On** by default when a place is selected | Off is calmer; it is the detail photographers ask for |
| O14 | **Saved places at low zoom** | They group with each other (a count badge) rather than overlap | Never grouping them means overlapping pins in dense libraries |
| O15 | **Reddit and Google** (D2, D3) | **Unchanged:** off, listed as "Not set up" in Sources, never as an error | Needs the owner's credentials |
| O16 | **Developer team** (D1) | **Free team assumed:** local Live Activity updates, `.active` notifications | A paid team allows push updates and time-sensitive alerts |
| O17 | **Component snapshot references** | **Re-recorded once** on macOS 27.2.1 in phase 0, then compared | Without it there is no visual gate |
| O18 | **The first-run guide** | **Kept**, three pages rewritten | Could be dropped: the new Home explains itself |
| O19 | **What a "Sunrise" or "Sunset" stop is timed to** (REVIEW-1 B1) | **The engine's windows, unchanged** (6.4): a Sunrise stop is ready at sunrise; a Sunset stop is ready when golden hour starts (the sun 6° up, about 40 min before sunset); blue hours and night are their own windows a stop can choose. Chips and pins show the window's start | Timing a Sunrise stop to blue hour instead (30 min earlier) or a Sunset stop to sunset itself changes every leave-by; it is a change in `LightEngine`, not in the design |
| O20 | **What "spare" measures** (B1) | **The engine's quantity**: leave-by minus the time the previous stop frees you. Under 10 min reads Tight (the 10 min line is this design's; the engine has none). No spare figure and no fit word where there is no deadline check: after an overnight stay, into a stop with no fixed arrival, on an evening-before drive (lead's decision after REVIEW-2 S1). The walk back to the car is not counted | Counting the walk out, or measuring slack before the window instead, needs scheduler changes |
| O21 | **The safety margin** | **One leave-by everywhere** (lead's decision, 6 Dec): the plan subtracts the same margin Go subtracts, 5 min + 10% of the drive, from one function (E21). Every place that shows a leave-by can show the margin as a labelled part of its arithmetic, and the timeline shows it as the Park row's "10 min margin" | Without it the time read the night before is later than the time Go gives on the day. A different margin (a flat 10 min, or none) is one constant |
| O22 | **Saved places on the map** (M1) | A saved place that is not a search result is a 28 pt circle with its category symbol and no score | Showing the next window's score on every saved pin is livelier and costs a conditions request per saved place on screen |
| O23 | **More military sources** (S2) | **None added in this redesign.** No military forecast source exists in the engine today, so the shield shows only on an observation from a military airfield. What the engine already has is marked wherever it shows (6.5) | The repository has probes for 557th Weather Wing, NAVGEM, NRL NAAPS, JTWC and USNO. Each is an adapter in the engine; the design shows any of them with no change |
| O24 | **Go and the walk-in** (REVIEW-2 S3) | **Fixed in the engine** (lead's decision): Late, Missed and "Leave now" are judged on arrival at the stop itself, drive plus walk-in (E22) | Leaving it as it is, Go says "Leave now" long after a stop with a long walk-in can still be made |
| O25 | **The light bar on a trip day** (REVIEW-2 S6) | Morning events from the day's first light stop, evening events from its last, so each label matches the stop row under it | One place for the whole bar is simpler to explain and can disagree with a row by a minute or two |
| O26 | **The Go sample** (REVIEW-2 M1) | **Corrected to the light engine** (lead's decision): every window in `GoSample` is `LightEngine`'s for its place and date (E23) | A hand-laid fixture makes every Go screenshot look wrong to anyone who checks a sunset time |
| O27 | **Terrain and the window** (first build) | The chip, the plan and every countdown use the sun's window; the end of the light in words is the terrain-adjusted end; a terrain line on the place card and on a stop names the difference ("Sun clears the ridge at 7:32 AM, 8 min after sunrise") | Timing a stop to the terrain-adjusted start instead would have you arrive 8 min later at Mesa Arch and miss the glow before the sun clears the ridge; it is a scheduler change |
| O28 | **The evening golden window's name** (first build) | "Golden hour" everywhere; "Sunset" only for the event | Calling the window "Sunset" matches the engine's own name and puts "Sunset 4:14 PM" on screen 42 min before the sun sets |
| O29 | **A drive that is a guess** (first build) | "about 38 min drive", no distance, on every row and facts line; in sample mode that is every drive | Showing the straight-line distance too ("21 mi away") does not fit a phone row |
| O30 | **Close on a pushed card** (after the shells were built, R3) | **No Close** on a card pushed in a stack (iPhone sheet, iPad sidebar and inspector, the Mac's docked card): the system Back and Share. Close only on the Mac's floating card and, from R10-3, on the trip's root page in an inspector. To be put to the owner at the structure gate | Apple Maps shows an X on its place cards; the owner may prefer it. It would sit beside Back and do the same thing |
| O31 | **The premise** (21 Dec; the closing section) | **A road-trip planner through and through**, in the owner's words, with location saving for photographers. Plan and Go are the modes; Search and Light are capabilities used in both. The code keeps `FindModel`, `ConditionsModel`, `BuildModel` | Keeping the photo spot as the lead object keeps the four stages and puts the trip second on Home |
| O32 | **Distance inside a trip** (RP21) | **Tenths** ("432.7 mi"), every derived figure computed from the figures shown; outside a trip whole miles above 10 (6.1) | Whole miles everywhere read cleaner and leave sums that miss by a mile |
| O33 | **Trip Settings** (RP19) | **One sheet** that absorbs Rename, Change Dates and Set Start Place; More keeps Trip Settings…, Duplicate, Move to Folder, Delete (2.13) | Separate items keep each one tap nearer and scatter the settings he could not find |
| O34 | **Stop kinds** (RP12) | **Photo, Sight, Food, Fuel, Charge (R15-4), Rest, Waypoint, Lodging, and Skip**, stored as a `roleRaw` string beside `kind` (1.7), so the scheduler is unchanged and older builds still read newer files | New `StopKind` cases are tidier in code and break older builds reading newer files |
| O35 | **The day start** (E25) | **8:00 AM**, per trip, with a different start per day; the driving limit (8 h) and the latest arrival (off) only flag a day and move nothing | Limits that move stops would re-plan a trip behind his back |
| O36 | **Here and next** (RP5, RP7) | **Go and the Next Trip card**, with Light here, Tonight and Fuel; not a third mode | A separate next-move screen would repeat Go |
| O37 | **Costs and all days** (the closing section, change 1) | **One level, Summary** (2.12) | Two levels show the same days twice, behind two taps |
| O38 | **Apple Maps data** (changes 2 and 5) | **Nothing stored but a Place ID** (1.7; the values still kept outside memory are O43); a stay's address and phone number are not stored; his own inputs are | Storing them breaks the licence agreement's map terms |
| O39 | **Gas station prices** (RP32) | **Open for the owner.** Default (RP32): a price per leg, from his price typed at the last Fuel stop, else his trip price, else the EIA weekly regional average, else none, its source and date named once, at the highest level it covers (6.6, R7-2). No per-station prices: no free source exists | He asked to "pull gas station prices for gas stations along the way, not just a fixed number"; per-station prices need a paid or keyed source, against "I want everything free" and no Google |
| O40 | **His Apple Developer Program membership** | **Open for the owner.** Default: unconfirmed; nothing in this spec depends on it (O16 assumes a free team) | Active: TestFlight to a second phone, installs that last a year, and the licence agreement's map terms bind beyond doubt. Not active: installs expire within days and the second phone waits |
| O41 | **Planned drive legs on disk** (1.7) | **Open for the owner.** Default, built (merged as 681f3dfb): memory only. Relaunched with no signal, trip mode shows straight-line estimates, labelled, until a route answers | A trip-scoped cache with a short expiry keeps routed legs offline; whether that is the "temporary and limited basis" Apple's terms allow is his call, under his agreement with Apple |
| O42 | **Closing a trip on the Mac and iPad** (R10-3) | **Close** (the floating card's xmark) on the trip's root page in the inspector, where Back would be; the inspector toggle only hides; from phase 3 File ▸ Close Trip | He may prefer the toggle to close the trip, or an X elsewhere (the toolbar, the sidebar's trip row) |
| O43 | **Apple Maps data Iter keeps outside memory** (1.7; widened in round 13 from the terms reading, TERMS-O43.md) | **Open for the owner, in part.** The largest finding: a place saved or added as a stop from Apple search keeps Apple's name, coordinate, time zone and category for good, which is likely outside the terms and contradicts 1.7 as written; only a Place ID is documented as storable. The eight items, the scout's options and the lead's calls are in "Round 13", "O43, widened". Ruled by the lead: item 6 (the widget file after an abandoned run). Waiting for him: items 1, 5, 7 and 8. No change: items 2, 3 and 4. Two new surfaces wait on item 7 as well: adding a place found along a route as a stop (W7) and Draft Trip's overnight towns (W8 (c)), both built and tested, not placed | Item 7: keep Apple's values (a bet, not a reading of the terms), a non-Apple coordinate and name where discovery has one, the Place ID alone, or Apple's written permission |
| O44 | **Three more trip settings** (R12-1, the lead's scope decision) | **Avoid tolls and avoid highways**: accepted (they change the route he drives, so every distance, time and cost). **A fuel range check**: accepted, opt-in. **Travellers and a per-person line**: refused for now, no field (a share that does not divide evenly cannot be shown exact without unequal shares; that is expense splitting) | He may veto any of the three, or ask for the per-person line, which is one optional field in a later step |
| O45 | **The "Co-Authored-By: Claude" trailer on unpushed commits** | **The owner decides.** 98 of the 417 unpushed commits on `rebuild` at cb3c652a carry it (93 from 6 December, 5 from 21 December). Default: strip it in one pass, trees unchanged, before `main` is fast-forwarded (BUILD-PLAN phase 5); no commit made since carries a byline | `main`'s pushed history already carries the trailer, so he may prefer to leave the unpushed ones alike |
| O46 | **Photo spots along a planned route and the open sources** (W5) | **Open for the owner.** Default: built both ways; the live app passes no open sources, so Photo Spots along the way means his saved places, Iter's catalogue and Apple Maps | Yes: the search boxes along his planned route go to the open sources Find already uses (OpenStreetMap, USGS, Wikipedia, Wikivoyage, Wikimedia Commons), which is his itinerary leaving the device; no: fewer spots along the way, and on OS 26 no Viewpoints chip (2.1) |
| O47 | **His trip and place names in Siri phrases** (W11) | **Open for the owner.** Default: no App Shortcut phrase carries a parameter whose values are his data, and Siri asks "Which trip?" or "Which place?" | Yes: "Open Montana Loop in Iter", "Add Whitefish to my trip in Iter", given Apple's statement that it may extract App Shortcuts display representation values to train its models |

---

## 12. The DESIGN-STANDARDS checklist against this spec

Answered against the spec. "Render" means the answer must be confirmed on a rendered screen in the phase named in BUILD-PLAN.md; the spec alone cannot prove it.

**Glass**

| # | Question | Answer |
|---|---|---|
| 1 | Is every glass surface a control or navigation element floating above content? | Yes. Glass: system sheet, sidebar, inspector, toolbar, menus, popovers; the map control cluster; Search This Area and the Move banner; the Mac place card (a floating panel, G7). Rows, modules, chips, pins and the timeline are content |
| 2 | At most two custom glass clusters? | Yes: 3.5 counts them per platform. P15 counts them at run time |
| 3 | No custom background behind system bars, sheets or popovers? | Yes. `presentationBackground` and the paper ground behind panels are removed (5.1) |
| 4 | All glass public API? | Yes. `_variant` goes (O2); the grep in G4 must return nothing |
| 5 | No glass on glass? | Yes. Buttons on the panel and on the Mac card are `.bordered` or `.borderedProminent`; modules are fills. The hosted search bar is a system field, not glass |
| 6 | Neighbouring custom glass in one container? | Yes: one `GlassEffectContainer` for all map controls |
| 7 | Text-bearing glass regular? | Yes: the Mac card is `.regular`. Render: legibility over satellite snow |
| 8 | Clear glass only over media? | Yes, by not using clear glass at all. The Look Around preview has no overlaid controls of Iter's |
| 9 | At most one tinted control, colour on the background? | Yes: one `.borderedProminent` per view (Add to Trip, Start Trip, Navigate); none of the glass controls is tinted |
| 10 | Bar glyphs monochrome? | Yes: no `.tint` on toolbar or map controls |
| 11 | Nested corners concentric? | **Partly, by choice.** Floating glass (the Mac card, the map controls) and imagery inside a card are concentric by rule (5.3). Modules, tiles and chips inside a system panel keep fixed radii (16, 14, 12): they are content shapes, and the sheet's own corner is the system's and changes with the detent. Render at 400% |

**Layout**

| # | Question | Answer |
|---|---|---|
| 12 | Three or fewer toolbar groups, no text sharing a background with symbols? | Yes (2.10) |
| 13 | At most one prominent bar action, trailing? | Yes: none in the toolbar |
| 14 | (Mac) Every toolbar command in the menu bar with a shortcut? | **Partly.** Every toolbar command has a menu item (section 8). The Add menu's items have keys; Share has a menu and no key, as in Maps and Safari |
| 15 | Tab bar only navigates, every tab reachable? | Not applicable: there is no tab bar (O3) |
| 16 | Content under sidebar and inspector; nothing important at the bottom of a sidebar or Mac window? | Yes. The sidebar's bottom bar is removed; the place card's sources foot is information, not an action |
| 17 | System sheets with a grabber, system detents, no custom background, correct Cancel and Done? | Yes (1.2, 2.8). The small detent is a custom height, which G26 allows |
| 18 | Layout follows the size class? | Yes (1.3) |
| 19 | Mac window works at 761 × 600? | Yes by rule (1.4: the sidebar collapses under 1040 with the inspector open; the card docks under 620 of free map). Render at the four test sizes |

**Type**

| # | Question | Answer |
|---|---|---|
| 20 | All text in system text styles, none under 11 pt (iOS) or 10 pt (Mac)? | Yes (5.2). The chip's 7 to 10 pt text is gone |
| 21 | At AX5 nothing clips or overlaps? | Yes by rule after REVIEW-1: every module, card, tile and row height is a minimum; the time lane and the chip are sized from the widest time; the action tiles, FactPairs, the day strip and the Next Trip card have stated large-size layouts (2.4, 4.4, 4.6, section 9). Render, with a 12-hour clock |
| 22 | Tabular digits for times, durations, distances, scores, countdowns? | Yes |
| 23 | Exactly one display-size number per module? | Yes per module: place card module 3 (the countdown), the Go tray, the Live Activity. The place card as a whole has two, in two modules (the header's large chip and the countdown); 2.4 acceptance 4 now says so |
| 24 | Section headers title-style? | Yes |
| 25 | Survives double-length and right-to-left? | Yes by rule (rows grow, second lines truncate at the tail, timeline mirrors). Render |

**Colour**

| # | Question | Answer |
|---|---|---|
| 26 | Body text 4.5:1, large or bold 3:1, light and dark? | Yes for every pair in 5.5. Text on system glass is the system's vibrancy: render over the four backdrops |
| 27 | Every state survives greyscale and Differentiate Without Colour? | Yes: the wireframes are greyscale and every state is still told apart (dashed outline on chips and on pins, clock badge, status symbols and words) |
| 28 | Low confidence by a mark or word? | Yes: dashed outline plus the words; the dash also marks a quick forecast, and the word beside it says which; opacity is no longer used |
| 29 | Custom colours switch under Increase Contrast? | Yes: accent, emphasis, secondary text, status, route, moon line and inactive plate have HC values; the ramp and the sky colours keep theirs and gain outlines (5.1) |
| 30 | Coral only for the one action, selection, route and sun? | Yes. Selection on the map is ink, not coral; scores and statuses never use it |
| 31 | Widgets keep their key number in tinted and clear? | Yes: `widgetAccentable` on the display number (7.2, 7.4) |

**Motion**

| # | Question | Answer |
|---|---|---|
| 32 | Glass appears by morphing or materialising? | Yes (5.4) |
| 33 | Reduce Motion turns flights and count-ups into instant changes? | Yes (3.6, 5.4) |
| 34 | Sheet and popover motion starts from its control? | Yes on iOS (zoom transition from the source); system motion on Mac |
| 35 | Every animation interruptible? | Yes: none is over 0.5 s and none blocks input |
| 36 | No custom shimmer or flash? | Yes: the only custom pulse (loading dash) is off under Reduce Motion and is not a brightness flash |

**Accessibility**

| # | Question | Answer |
|---|---|---|
| 37 | iOS targets 44 pt, Mac 28 pt? | Yes. The week grid's cells are 44 × 44 pt targets on iPhone and iPad (the stacked form, 2.4 module 4) and 28 pt rows on Mac. A system control keeps the system's own size inside a row at least 44 [28] high, A1's minimum (28 [20]) its bound (2.13, R20-a) |
| 38 | VoiceOver names every icon and reads a chip as one sentence? | Yes (4.1, section 9) |
| 39 | Headings have the trait and follow reading order? | Yes |
| 40 | Custom translucent surfaces opaque under Reduce Transparency? | Yes: `isOnGlass` fills (4.7) |
| 41 | Readable with the glass setting at both ends? | Render, in phase 5 |
| 42 | Charts have a spoken summary? | Yes: LightBar, week grid as a table, cloud bars as values |

**Map**

| # | Question | Answer |
|---|---|---|
| 43 | Map interactive everywhere, nothing non-interactive permanently over it? | Yes. Plates over the map (imagery, leg labels) are tappable |
| 44 | Every map control legible over city, desert, snow and night? | Render: regular interactive glass, monochrome symbols |
| 45 | Selected pin distinct by outline or colour, not scale alone? | Yes: ink ring plus casing, plus the expanded plate and the name |
| 46 | Overlapping pins cluster and expand on zoom? | Yes (3.3); P7 tests it |
| 47 | Apple Maps mark and Legal link visible above the sheet's lowest position? | Yes by rule (3.7): the inset follows the lowest resting detent of the current root, so it holds while Go runs. Render; the Mac inset is the one unverified mechanism, with a fallback |
| 48 | Selected spot never under the sheet or a control? | Yes: camera rules 3 to 5 and the framing area |

**Density of detail**

| # | Question | Answer |
|---|---|---|
| 49 | Rows read like departure-board lines? | Yes: PlaceRow, TripRow, timeline rows; times and chips align on fixed lanes |
| 50 | Every number shows its source and age, or has one tap to it? | Yes (6.2). "Why 58" is designed (2.4 module 3a); a trip stop's chip reaches its source through the stop's card |
| 51 | Changed values shown as deltas in words? | Yes (6.1 Change): a struck-through old value stays until the next edit or until the surface closes; notifications say "Leave by 4:16 PM (was 4:28 PM)" |
| 52 | Small detent shows only the current phase's one line? | Yes for the search field and for a card (the title and one fact line). **Partly** for Go: the tray at small is five lines, status first. Accepted: it is the navigation-tray pattern the lead asked for, and its first three lines are the one fact |
| 53 | Tight or impossible leg flagged in words with its arithmetic one tap away? | Yes (2.5, 4.4) |
| 54 | A countdown wherever time is the question? | Yes: Next Trip card, place card module 3, Go tray, Live Activity, widgets |
| 55 | Nothing copied from Flighty? | Yes: no artwork, names or copy; statuses avoid its phrases (6.3); the hues are Iter's violet and raspberry; layouts come from system components |

### What this spec could not verify

1. That `MKMapView` on macOS moves the Apple Maps mark with `additionalSafeAreaInsets` (3.7). Fallback stated.
2. That MapKit's clustering holds the frame budget at 2,000 pins on the reference devices (P6). Settled in phase 1: it did not, and Iter's clusterer replaced it (3.3).
3. Whether `.searchable(placement: .toolbarPrincipal)` behaves in the persistent sheet (overrule 5's four checks), and the height of its row, and so the small detent's height (1.2). Settled in phase 1: it does not, and the hosted `UISearchBar` is the field (overrule 5); the small detent is the system's inset pill (1.2).
4. The exact text `Text(.currentDate, format: .offset(…, sign: .never))` prints in a Live Activity (7.2). Fallback stated.
5. That `mapItemDetailSheet` over the persistent sheet looks right on iPhone (2.8). Fallback: the row opens Apple Maps at `place?place-id=`.
6. How the public regular glass of the Mac card reads over bright satellite imagery (checklist 7). Fallback: an opaque card in `background/content` with a shadow, which is a content-layer card and breaks no rule.
7. That the iPhone's `directionalLayoutMargins` move the Apple Maps mark (no header says so); checked in phase 1 on K1 and K6.
8. That many `.required` annotations (stops, saved places, leg labels) keep the P7 overlap under 2 pt; P7 now includes them.
9. iPhone landscape. The system decides how a sheet is presented in compact height; the rule is in 1.2 (small and large detents only), no frame is drawn, and phase 1 renders it.
10. Nothing here was seen on a device or with real glass; the wireframes show structure only.
11. Whether "12:18 PM PDT" fits a quarter of the Day pane on a 375 pt phone at the default size (2.5 moves the zone under the time if not); whether App Intents declared in a package target are extracted for App Shortcuts on Xcode 27.3 (phase 3).

---

## Changes after REVIEW-1 and REVIEW-2

### After REVIEW-1

Every finding in [REVIEW-1.md](REVIEW-1.md), with what changed or why it was not taken. The lead's decisions on B1, S2, S3, S5, S9, S13, S14, S15 and the structure gate are followed. Where REVIEW-2 changed an answer again (the margin, the sample numbers), the REVIEW-2 table below is the current one.

#### Blocker

| Id | What changed |
|---|---|
| B1 | One definition, taken from the engine and stated once in **6.4** with file and symbol: `Scheduler.schedule` and `Scheduler.timing` (`IterPlan/Schedule/Scheduler.swift`), `LightEngine.windows` (`IterSky/LightEngine.swift`), `LiveSchedule.make` (`IterPlan/Live/LiveSchedule.swift`). Ready is the window's start; spare is leave-by minus the time the previous stop frees you; a Sunset stop is timed to the start of golden hour. E7, 4.4, 2.5, 6.3, 7.1 to 7.4 and the acceptance tests use it. The invented "ready 16:08 against 16:12" reading is gone. Owner decisions O19, O20, O21. Every sample timeline was redone from the scheduler's own output (SAMPLE-DATA.md section 4) and each row adds up. Found on the way and recorded: Go's leave-by is earlier than the plan's by a safety margin of 5 min + 10% of the drive (O21, risk 13) |

#### Should fix

| Id | What changed |
|---|---|
| S1 | Added E15 (week rows), E16 (structured freshness with local run time and origin), E17 (the day's moon), E18 (road distance and traffic basis in Find), each with an owner in BUILD-PLAN phase 2; also E19 (scores and drives on library rows) and E20 (sample completer, fixed clock, Go sample switch) |
| S2 | New section 6.5 and goal table 0.4. Military origin shows on source lines, the Now module's station, Why, the Sources popover, Settings and Go, with the shield and the engine's own label; Military is the first group under Sources. Owner decision O23 for more military models. Frame 13 draws the mark |
| S3 | The chip and the timeline lane are sized from the widest time the clock format can show (4.1, 4.4, 5.3): regular chip 104 wide (since rebuilt at 119: see "Changes after the first build") and lane 76 wide with a 12-hour clock (measured at 78 [62] since the shells were built, R13). Nothing is shrunk. The timeline stop row uses the compact chip, since the lane already carries the window's time. All wireframes are redrawn with a 12-hour clock; phase 1 renders K5 with both clocks |
| S4 | 3.7: the mark's inset follows the lowest resting detent of the panel's current root, so it rises to clear the Go tray. Acceptance 3.7-3 and 7.1-5; frame 07 |
| S5 | One vocabulary (6.3): the fit words Fits, Tight and Does not fit are the same in the plan and in Go, from the same engine quantity; Go adds clock words from "Nearly time" on. The status is the tray's first line, in `headline` (7.1), and leads the Lock Screen presentation (7.2) |
| S6 | Every module, card, tile and row height is a minimum, with 16 [12] pt of padding on all sides (2.4, 4.6, 5.3). Frames 05 and 09 redrawn; legends sit inside the padding |
| S7 | Large-size layouts stated: action tiles four across, two by two, or one column from `accessibility3` (2.4 module 2); FactPairs stack; the Next Trip card grows; the day strip's dot becomes text from `accessibility1` (2.5, section 9) |
| S8 | A symbol per `FeatureKind` and `PlaceCategory`, none shared with a window or a status (2.1). Category chips are the kinds the search understands; "Trailheads" and "Dark Sky" are gone because the engine has no such kind. Frames 02 and 03 redrawn |
| S9 | One sheet, `wireframes/SAMPLE-DATA.md`, produced by running the repository's sample mode through the real scheduler and light engine at a fixed clock; Go frames use `GoSample.leaveSoon`. All frames redrawn from it. Two sources, not one, for the reason the sheet gives: the repository has no single fixture covering planning and Go, and its three preview fixtures disagree with each other. BUILD-PLAN renders the K screens with the same clock (`-IterNow`) |
| S10 | "Why 58" designed as module 3a of the place card (factors with signed points, notes, confidence causes, sources). A one- or two-sentence summary built from the contributors leads the Sky module, labelled when a model writes it |
| S11 | New component FactPairs (4.6) replaces the dot-joined runs in the trip header, the day title, the Next Trip card, the Go tray, the Results foot and Go's sky module. The day's sunrise and sunset moved onto the light bar's own labels. Dot-joined text remains only on secondary second lines |
| S12 | BUILD-PLAN: `project.yml` to the Mac shell worker and `project-ios.yml` to the iOS shell worker in phase 1; all switches to N, with the map workers as readers; `PanelRoot` and `Panel/Support` to X in phase 2; `IterUI/Text/TripText.swift` to B in phase 2 |
| S13 | Taken as proposed: M1 (map core, iOS host, clustering, the bench handle, P6 and P7) and M2 (Mac host and insets, overlays, controls, the mark checks), with separate folders |
| S14 | P6 is relative on the simulator and the render copy: against the current app at 40 pins and against the new map's own 40-pin figure, in one run of `scripts/bench-pins.sh`. The absolute 16.7 ms budget is for a real iPhone when one can be installed on |
| S15 | The system route is now the default: `.searchable(placement: .toolbarPrincipal)`. The hosted `UISearchBar` is the fallback. Settled by trying both in phase 1 on K1 and K2 against four stated checks (overrule 5, BUILD-PLAN phase 1). Reversed after the shells were built: the system route failed and the hosted bar is the field ("Changes after the shells were built", R1) |

#### Minor

| Id | What changed, or why not |
|---|---|
| M1 | The spec stands and the wireframes changed: a saved place that is not a result is a circle with its category symbol (3.2). Whether saved pins should carry scores is owner decision O22 |
| M2 | A compact chip's row states the window, time and day in its second line ("Sunrise 7:24 AM tomorrow"); 2.1 acceptance 4 says so. Frames 04 and 10 |
| M3 | No now tick on a day that is not today (4.5). Frames 05, 09, 14 |
| M4 | No moon lines at 0% (the sample moon). Frame 09 |
| M5 | The low-confidence pin is dashed in every state (3.2). Frame 13 |
| M6 | Search This Area shows only after the map has moved off the searched area (2.3); the compass only while the map is rotated (3.5). Frames 09 and 10 |
| M7 | The readiness line is drawn in 06, 10 and 11. The walk-out row is removed: the scheduler does not model it (4.4, O20) |
| M8 | The stop module starts 7 [6] pt clear of the plate (4.4) |
| M9 | The status is its own line now; the uneven separator is gone |
| M10 | Caret, clipped caption, strip scale (to scale in time, 7.2), route under the label (7.1), and leg order (direction marks and an offset for shared roads, 3.2) all corrected |
| M11 | Formats and words unified in 6.1 and 6.3: "tomorrow", "Stale, as of", "No forecast", Estimated as warning, an en dash at regular weight, start dates instead of "in 19 weeks", "With traffic" only for a traffic-aware figure, "Typical traffic" replacing the engine's "Typical" |
| M12 | 2.4 acceptance 4 and 6 rewritten; P1 uses the rig's numbers in both documents; checklist 37 now says the week grid's cells are 32 pt targets and names the full-size alternative |
| M13 | `showsTraffic` on the configuration; `.restArea` marked [27+]; `visibilityPriority` behind macOS 26.1; `showsZoomControls` and `showsPitchControl` inside `#if os(macOS)` |
| M14 | Device names are the rig's; the four Go files and `FindModel+QuickChoices.swift` are in phase 2's deletions; `SmokeSwitches.swift` is X's; P15 is a counter in the two glass wrapper views |
| M15 | States added for imagery (3.4), Look Around and What's Here (2.9). Frame 14 is the Mac at 761 × 600 with the card docked. **Not drawn:** the iPad Go tray (it is the column of frame 08 beside the map, described in 7.1) and iPhone landscape (how the system presents a sheet in compact height could not be checked without running; the rule is in 1.2 and phase 5 renders it) |
| M16 | Drive figures are the sample router's own (38 min and 28 mi to Mesa Arch, 56 min and 41 mi on to Delicate Arch); the invented return leg is gone |

#### Notes

| Id | |
|---|---|
| N1, N2 | Listed as overrules 12 and 13 in 0.3 |
| N3 | Unchanged (O14) |
| N4 | B1 → O19 to O21; S2 → O23; S3 → both clocks hold, samples drawn in 12-hour as the US simulator shows; M1 → O22 |
| N5 | Agreed; nothing to change |
| N6 | The ratios in 5.5 were computed for this spec from the hex values; four more were added for the new high-contrast tokens (checklist 29) |

Review table 1 items not otherwise covered: what a category chip does is in 2.1; a dark-and-light acceptance test is in 3.2; a trip stop's chip reaches its age through the stop's card (6.2). Two Flighty patterns stay out, as DESIGN-STANDARDS marks them "later": a shareable trip ETA (it needs a server or a share extension) and a flourish on the finished summary.

### After REVIEW-2

Every finding in [REVIEW-2.md](REVIEW-2.md). The lead's decisions of 6 December are followed and recorded as owner decisions with those defaults: one leave-by everywhere (O21), no fit word without a deadline (O20), Go counts the walk-in (O24), the Go sample corrected (O26).

#### Should fix

| Id | What changed |
|---|---|
| S1 | E7: `spareSeconds` is nil, and `LeaveRule` says why, for a stop with no constraint, an evening-before drive and a leave after an overnight stay. 4.4 and 6.4 say what each row shows instead ("No fixed arrival", "Evening before", "Latest time to leave"); 2.5 acceptance 3. SAMPLE-DATA explains the Friday fuel stop |
| S2 | First half gone with O21: E21 makes the plan subtract Go's margin, so the same leg has the same leave-by, spare and fit word in both (6.3, 6.4, 2.5 acceptance 8). Second half: 7.1 has a table of what the status shows in each state and from which engine value; away from a stop it is the clock word from `LiveStatus` and never a spare figure. Acceptance 7.1-2 rewritten |
| S3 | E22: `LiveSchedule` judges Late, Missed and Leave now on arrival at the stop (drive plus walk-in), with tests; owner G in phase 2. 6.3, 6.4, 7.1 and 7.3 reworded and their figures redone. BUILD-PLAN rule 4 now lists exactly the engine files the E items name |
| S4 | E2's protocol (`IterSources/Providers/SearchCompleting.swift`) moves to worker N in phase 1; the MapKit adapter stays with Q in phase 3 |
| S5 | BUILD-PLAN: `Tests/Hosted/iOS/Go/**` to G in phase 2; phase 0's two test-support to-dos close before phase 1 starts and each test bundle's `Support/` then goes with the bundle's owner; the Score Legend sheet is B's to build; `IterScreens/Library/` is F's except `Sheets.swift`, which is B's. Ownership of phases 1 and 2 re-checked file by file |
| S6 | Frame 11: the stop's second line wraps instead of clipping (4.4 says it is never truncated). The trip day's light bar takes its sunrise label from the first light stop and its sunset label from the last (2.5, 4.5, E7, O25), so frames 06, 10 and 11 read 4:56 PM above Delicate Arch |

#### Minor

| Id | What changed, or why not |
|---|---|
| M1 | E23 corrects the fixture to the light engine's windows (blue hour 6:29 to 6:56 PM), with a test against `LightEngine`; frames 07, 08 and 12 and section 7 are redrawn from it |
| M2 | FactPairs are equal columns everywhere (Go tray now three, sky module three); the one exception, the Next Trip card, has its shares stated in 2.1 |
| M3 | "Sky at Sunrise · 7:00 AM tomorrow" |
| M4 | "Curated" is gone: the card's facts line ends "Single source" from results and "Saved" from the library, and "Saved" is in 6.3 |
| M5 | One form everywhere: "Sample data · scores are made up" |
| M6 | The Delicate Arch pin and label moved clear of the control stack (frames 01, 02) |
| M7 | Frame 14: both rays sit inside the visible map and carry their time labels. The same collision with the search-area outline is fixed in frame 09 |
| M8 | "today" on the Lock Screen, the expanded island and the rectangular widget; AM and PM on the strip labels (7.2, 7.4, frame 12) |
| M9 | Frame 13: pins on two evenly pitched rows; the status samples share four columns |
| M10 | The no-forecast dash is drawn at regular weight |
| M11 | The stop module starts 7 pt (6 on Mac) clear of the plate's outer edge, stroke included |
| M12 | "Jan 22, 2027" (2.1, frame 03) |
| M13 | 6.4 no longer says the design adds nothing to the scheduler: it lists E8, E21 and E22. SAMPLE-DATA says which frames assume which engine item |
| M14 | E8 makes `StopSchedule.transferTiming` report the rule actually used, and the transfer sentence reads that; SAMPLE-DATA corrected |
| M15 | Frame 11 is redrawn at the rig's iPad, the 13-inch in portrait (1032 × 1376). That exposed a wrong threshold: the sidebar now hides when a trip opens under 1180 pt of width, not 1024 (1.3) |
| M16 | "Between stops, waiting" shows On time and no fit word (7.1) |

#### Notes

| Id | |
|---|---|
| N1 | BUILD-PLAN rule 7: `scripts/shot-mac.sh` captures at the display's scale, which is 1x on this Mac |
| N2 | Nothing to change |
| N3 | E20 now names `AppContainer+Live.swift` (`SampleServices.make(now:)`) as where the clock is handed over |

Two things changed that REVIEW-2 did not ask for, because the lead asked that phase 1 screens match the wireframes number for number. The engine items whose values those screens show (E4 to E8, E15 to E19, E21, E23) move into phase 1 under three new workers. And the trip's driving total is the sum of the durations shown (9 h 55 min; the engine's own sum is 9 h 57 min), by the rule in 6.1.

---

## Changes after the first build

7 December 2026. The UI kit now exists as rendered components (`Design/snapshots/redesign/components/` in the kit's worktree). Building it showed where the spec and a phone did not fit. This section lists every change made to bring the two into line; the sections named carry the detail.

### Decisions

| # | Question | Decision | Where |
|---|---|---|---|
| 1 | **Place and result rows on a phone.** With the 12-hour regular chip at 119 pt the text column is 166 to 193 pt; the first build cut the figure line, the second ran to five lines | **Three text lines at most.** Name, up to two lines. The figure line ("38 min drive · 28 mi"), one line and always whole; its distance drops when both parts do not fit. One detail line that may shorten at the tail (the locality for a saved place; kind and source count for a result), dropped when the name takes two lines. The regular chip stays; the compact chip is not used on these rows. Results say "2 sources" or "1 source", and mark a saved place with the bookmark symbol instead of the word | 4.3, 2.1, 2.3, 6.3 |
| 2 | **The week grid on a phone.** 44 pt targets leave no room for a label column | **Keep the stacked form the kit built**: each window's label on its own line above seven 44 × 44 pt cells. Reason: a cell is the one control that picks a day and a window in one tap, so it is the cell that must be full size; a whole-column target would pick only the day. Two changes to the build: the label sits 4 pt above its own tiles and 12 pt below the row before it, so each label reads with its row; the legend moves into the title row (on the Mac card only since REVIEW-3, D12; on phones it sits under the grid). The module is about 268 pt high (built: 314; first spec: 198), and about 288 since REVIEW-3 put the legend under the grid on phones. The card's order becomes 1, 2, 3, 4, 6, 7, 5, 8 to 12, so the sky that explains the score follows the week and Sun and Moon comes after it. The first screen at the large detent holds the header, the actions, Next light and the whole grid; the card is about 2,300 pt long | 2.4, 4.6, checklist 37 |
| 3 | **Action tiles.** The system's large bordered button insets push a tile past 86 pt, so the build went two by two | **Four across at 375 and 402 pt at the default text size**, with a tile style of the kit's own: 56 pt high, insets 4 horizontal and 7 vertical, symbol `body` semibold, label `caption` semibold on one line. "Add to Trip" is 65 pt and the narrowest tile's inner width is 67.75 pt. Two by two from `xxLarge` (and at `xLarge` on a 375 pt phone); one column from `accessibility3`. The stop card's tile reads "Remove" | 4.6, 2.4 |
| 4 | **Other things in the renders** | See the list below | |

### Not to ship as rendered

| Render | Where | Change |
|---|---|---|
| `timeline-thursday-light-12h-ios` | Both stop rows: the number plate is about 4 pt from the time ("7:25 AM" and plate 6) while rings sit 12 pt away | Spine 22 pt [18] after the lane, so the plate clears the times by 8 pt (4.4, 5.3); 20 [18] after the measured lane since the shells were built (R13) |
| `timeline-thursday-light-12h-ios`, `-ax3-` | Drive rows: the spine is dashed only below the car | Dashed for the whole stretch from the Leave dot to the Park ring (4.4) |
| `timeline-thursday-ax3-12h-ios` | Both stop modules: no score at all | From `accessibility1` the compact chip moves to its own line under the window line; the score is never dropped (4.4) |
| `timeline-thursday-ax3-12h-ios` | "7:25 AM" and "4:14 PM" and their modules start about 17 pt to the right of every other row's text | One content edge for every row at every text size (4.4) |
| `rows-phone-light-12h-ios`, `-375-` | Trips, second row, trailing: "Jan 22" | "Jan 22, 2027": the year shows when it is not the current year (4.3, 6.1) |
| `rows-phone-light-12h-ios`, `-375-` | Every place and result row | The three-line rule of decision 1 |
| `modules-card-light-12h-ios`, `-375-` | Action tiles: two by two and 74 pt high | Four across, 56 pt high (decision 3) |
| `modules-card-light-12h-ios`, `-375-` | Week grid: each label floats midway between two rows of tiles; the legend is a line of its own | Decision 2's spacing; the legend under the grid on phones (REVIEW-3, D12) |
| `modules-card-375-light-12h-ios` | Day strip: "2 stops" and the score dot are about 2.5 pt apart | Text 8 pt from the cell's leading edge, dot inset 6, never under 4 pt apart; cells 6 apart under 84 pt and never under 81 wide (2.5, 4.6) |

`score-chip-light-12h-ios` and `modules-grid-hit-light-12h-ios` ship as rendered.

### Spec brought into line with the build

| Item | Change | Where |
|---|---|---|
| Score chip widths | The built ones: iOS compact 64, regular 99 and 119, large 148 and 170; Mac 56, 82 and 99, 119 and 139. The score column is as wide as "100" at every size | 4.1 |
| Layouts that assumed the old widths | **Rows:** decision 1. **Stop module:** the 64 pt chip sits on the name's line and the window line runs the module's full width, so it needs no wrap. **Place card header:** the name column is 188 pt (402) or 161 pt (375) beside the 170 pt chip; a name needing a third line puts the chip under it. **Day strip, Next Trip card:** no chip, unchanged. **Go tray, Lock Screen, widget:** the wider chips fit where they were; frames redrawn. **Map pins:** the result plate becomes 64 × 28 so "100" fits, selected 128 × 32 (12-hour) or 106 × 32 | 4.3, 4.4, 2.4, 3.2, 5.3 |
| Stop module second line | One form for every window: "Sunrise · until 8:07 AM", "Golden hour · until 4:56 PM" | 4.4 |
| E21 and flexible stops | A flexible stop chained inside a day takes no margin; one that opens a day is timed from the next bound stop, less the drive and the margin (Friday's fuel stop, leave by 12:44 PM) | 1.6 |
| Suggestions acceptance | "Mesa Arch", not "Mesa Arch Trailhead" | 2.2 |
| Driving totals | The trip's and each day's are the sum of the durations shown: 595 min; days 7, 343, 95, 150 | 1.6 (E7), SAMPLE-DATA |
| `LeaveRule` | Defined in `IterPlan` and carried on `StopSchedule` | 1.6 (E7) |
| Week grid's first day | The first day whose sunrise or golden hour window has not ended (Tue 8 at the sample clock) | 1.6 (E15), 2.4 |
| Source line age | From the fetch time for a forecast, from the observation time for an observation | 6.1 |
| Military mark | No forecast source is military today, so the shield shows only on a military station observation; MGRS and the magnetic model are named in words without it | 6.5, 0.4, O23 |
| At-stop wording | Before a window: "Blue hour starts in 22 min"; never "Now Shooting" | 7.1 |
| Go fixture | Being restructured so no case shows Late unless meant to; `leaveSoon` keeps the figures of frames 07, 08 and 12 | 7.1, SAMPLE-DATA |
| Timeline gaps | `timeline/spineGap` 22 [18] (20 [18] since the shells were built, R13), `timeline/contentGap` 21 [17] | 5.3 |

### After the value workers (navigation, conditions, plan, find, library)

7 December, later. The view models behind every number are built and merged. Seven things they settled needed a design decision; each is written into the section named.

| # | Question | Decision | Where |
|---|---|---|---|
| 1 | **Results order and Sort Now.** Every row scores one shared window; the order is set once after a bounded wait; a later score moves nothing | The two chips show what the shared target resolves to. **Sort Now** is a small bordered capsule in the Results header, leading the Sort menu, shown only while `isOrderStale`, so it never moves a row | 2.3 |
| 2 | **A time whose zone is an estimate** | No chip state fits. The chip is drawn as normal and its caption names the offset the time is shown in, "tomorrow · GMT−7", which is exactly true; the lookup on selection replaces it in place. The zone abbreviation otherwise shows when the clock offsets differ, not the zone names | 4.1, 6.1, 2.3, 2.4 |
| 3 | **A drive that is a guess** | "about 38 min drive", with no distance, for a straight-line estimate, a failed route and a route flagged as an estimate (every drive in sample mode). "38 min drive · 28 mi" only for a routed drive. Never "0 min" | 6.1, 4.3, 2.4, 2.5 |
| 4 | **Home.** The Next Trip card's leave-by can rest on a straight-line drive | The overline reads "Leave in about". Saved places are ordered pinned, nearest by straight line, name | 2.1 |
| 5 | **Terrain and the window start** | The chip, the plan and countdowns keep the sun's window. The end of the light in words is the terrain-adjusted end. A terrain line on the place card and on a stop names the difference. New engine item E24 | 6.4, 2.4, 4.4, 1.6, O27 |
| 6 | **Words** | The evening golden window is "Golden hour" everywhere; "Sunset" is only the event. Suggestions header: "Apple Maps" live, "Sample Places" in sample mode. The Ask row says nothing about Apple Intelligence before the first run. `completionNotice.text` matches 2.2 word for word | 6.4, 2.2, O28 |
| 7 | **Go** | While driving, `early`, `leaveSoon` and `leaveNow` all read "On time". Before a window at a stop: "Golden hour starts in 22 min". The 7.1 table now quotes the restructured `GoSample` cases at their own clocks | 7.1, SAMPLE-DATA 5 |

**For the kit worker** (each uses what the kit has; none is a new component):

1. `LightText`: `goldenEvening` is named "Golden hour" (was "Sunset"); `blueMorning` and `blueEvening` are "Blue hour", with "Morning Blue Hour" and "Evening Blue Hour" kept for menus that list both. Symbols unchanged.
2. `PlaceRow` figure line: built from `DriveTime`. `basis` `.typicalTraffic` or `.liveTraffic` and `isEstimate == false`: "38 min drive · 28 mi", falling back to "38 min drive" when both do not fit whole. Otherwise (`.straightLine`, or `isEstimate`): "about 38 min drive", no distance. `drive == nil`: no line. Never "0 min".
3. The caption under a chip (`caption2`): day word, then " · " and the zone abbreviation when `FindScore.zoneAbbreviation(comparedTo:)` is not nil. When `FindScore.zoneIsEstimate`: always " · GMT−7" (the fixed-offset zone's own abbreviation), and that alone when the day is today. VoiceOver adds "local time zone not confirmed".
4. Timeline stop module: an optional third line, `terrainNote: String?`. `mountain.2` at 12 pt [10], 4 pt, the text in `footnote` secondary, one line, under the window line; the module grows from 80 to 98 pt [58 to 72]. Strings: "Ridge hides the first 9 min", "Ridge hides the last 10 min" (the minutes as displayed; corrected after REVIEW-3, D1).
5. `WeekGrid`, Mac label column: 88 pt (was 66), so "Golden hour" fits.
6. No kit work for Sort Now (a system bordered button, 2.3), the Next Trip card (strings), or the Next light module's terrain line (a `Label` in `footnote`).

### Frames redrawn

After the kit: 02, 03 (three-line rows, built chip), 04 (compact chip), 05 (large chip, stacked week grid, new module order), 06, 10, 11 (plate gap, compact chip on the name's line, one stop-line form), 07, 08, 12 (chip sizes), 09, 14 (Mac chips, result rows, module order, pin plates), 13 (chip and pin sizes).

After the value workers: 02, 03 ("about … drive"), 04 (the Ask row's second line), 05, 09, 14 (facts line, terrain line, "Golden hour" in the week grid, estimated drives in results), 06, 10, 11 (readiness line, terrain lines, "until 4:46 PM"). Frames 01, 07, 08, 12 and 13 are unchanged.

---

## Changes after REVIEW-3

20 December 2026. [REVIEW-3.md](REVIEW-3.md) reviewed the six panel screens (K1 to K6) as built against this spec, the wireframes and SAMPLE-DATA. It found places where the spec contradicted itself, where the sample data was wrong, and where the build departed from the spec. The lead decided each; the decisions are below, and every section named is corrected in place. This section is the one list of what the fixer of the six screens owes.

### Decisions

| # | Review | Question | Decision | Where |
|---|---|---|---|---|
| D1 | M4 | **Terrain minutes.** The trip took the difference of the displayed times (7:25 to 7:34 = 9); the card rounded the engine's 493 s (8) | **The difference of the times as displayed**, wherever a duration stands beside two displayed clock times. Mesa Arch on Thursday reads "Ridge hides the first 9 min" in the trip and "Sun clears the ridge at 7:34 AM, 9 min after sunrise" on the card. The engine's 493 s is not rounded on its own | 6.1, 2.4 modules 3 and 3a, 4.4, the kit list of "After the value workers", SAMPLE-DATA 4; frames 06, 10, 11 |
| D2 | ruling c | **Visibility at Mesa Arch, 7:00 AM Tue 8 Dec.** SAMPLE-DATA's 11 mi came from converting the dump's one-decimal "18.5" | **12 mi** (18.53 km = 11.515 mi) in "Sky at Sunrise · 7:00 AM". Why 58's rows are averages over the window (visibility 18.48 km = 11 mi, low cloud 50%); module 6 shows that hour (12 mi, 49%). Both stay, and the Why list says what it measures in one caption line, "Averages over the window, 7:24 AM to 8:05 AM": the scored window's own start and end as displayed | 2.4 module 3a and acceptance 8, SAMPLE-DATA 3; frame 09 |
| D3 | M5 | **Friday's fuel stop.** 4.4 and 6.4 gave a flexible stop "about", no margin and no fit word; E21 and E8 (a) time a flexible stop that opens a day backward, with the margin | **A flexible stop timed backward with the margin is drawn as a planned stop**: its lane shows its arrive-by with no "about", its drive's Park row carries the margin, and its drive carries no "No fixed arrival". The leave into it is the day's first and reads "Latest time to leave", with no fit word and no spare; the fuel stop's own leave stays as built. "about" and "No fixed arrival" remain only for a flexible stop timed forward, which has no margin. Friday: leave 12:44 PM, 2 h 6 min, park 2:50 PM · 18 min margin, Fuel in Hanksville 3:08 PM, 20 min, leave 3:28 PM | 4.4, 6.3, 6.4, E7, 2.5 acceptance 3 and new 9, SAMPLE-DATA 4 (a Friday table) |
| D4 | M8 | **Go's Arrive once leave-by has passed** | **max(leave-by, now) + the drive**: once leave-by has passed, the arrival is what leaving now gives. `leaveNow` at 4:18 PM reads 4:18 PM + 1 h 30 min = 5:48 PM | 7.1 line 5, SAMPLE-DATA 5 |
| D5 | M10 | **The Next Trip card at 375 pt** | The three pairs share **28 / 14 / 58** (was 30 / 16 / 54), which keeps one row at 375 and 402 pt. The name and the countdown are separated by one flexible gap of at least 8 pt | 2.1; frames 02, 03 |
| D6 | ruling a | **"433 mi" or "about 433 mi"** | **No "about"**: the readiness line's "drives estimated" carries the estimate for Distance and Driving alike. The figure is "432.7 mi" since the road-trip premise put a trip's distances in tenths (RP21) | 2.5 header |
| D7 | ruling b | **The first leave of a day** | **"Leave Lodging in Moab · Latest time to leave"**, with the time in the lane. 2.5 acceptance 4 is reworded to its intent: the transfer is dated on the shoot day, never the evening before. E8 (c)'s sentence, "Leave by 6:08 AM · Thu, Dec 10", stays for the one-line forms: VoiceOver and notifications | 2.5 acceptance 4, 4.4 (Leave and Transfer rows), 6.4, E8 |
| D8 | ruling d | **Close on a place card** | **Steps back exactly one level** and returns to the list it was opened from, at the scroll position it had. **Open, to be decided by the lead on the running shell:** whether Back is dropped on a card where Close does the same. Closed after the shells were built (R3): a card in a stack has Back and no Close | 2.4 chrome |
| D9 | ruling e | **"Does not fit" or "Nearly time" at a stop** | **Does not fit stays ahead of Nearly time.** From Nearly time on, the clock word replaces Fits and Tight | 7.1 |
| D10 | ruling f | **Drives loading** | The Leave and Park rows show "–:––" (2.5 States, the rule unchanged); Walk in and Set up keep their times. Kit follow-up 1 | 2.5 States |
| D11 | ruling g | **The arithmetic on a phone; Add Stop** | **Build to the spec.** The leave-by arithmetic is a disclosure under the row on iPhone and a popover on Mac and iPad (4.4, unchanged). Add Stop is a row on the timeline's spine at the day's end (2.5 and wireframe 10, unchanged). Kit follow-up 2 | |
| D12 | ruling h, M2, S5 | **What a dash means** | **Low confidence, or a quick forecast**: a score from a forecast that is not yet complete (in code `WeekCell.isProvisional`, `FindScore.isQuick`, a headline whose tier is not complete). The week grid's legend reads "Dashed: low confidence or quick forecast", under the grid on phones and in the title row on the Mac card. While a score is provisional, the status line beside the chip says "Quick forecast" in place of the confidence word (never "High confidence" beside a dashed chip), module 3's foot reads "Quick forecast from MET Norway. NOAA loading…", and a Results row with a quick score says "Quick forecast" in its third line (both made exact after REVIEW-4: a one-line foot, L3; "Quick forecast · Arch", L2) | 2.3, 2.4 modules 3 and 4 and States, 3.2, 4.1, 4.3, 4.6, 6.2, 6.3, section 9, checklist 28; frames 05, 09, 13 |
| D13 | ruling i | **`status/warning` is violet** | **No change**: violet, as the tokens specify. Checked: 6.56:1 on white, 10.66:1 on black | |
| D14 | ruling j, M6, N14 | **The small Go detent** | **Measured from the tray's content, capped at 280 pt**: 204 was an estimate and the built tray measures about 217 (after REVIEW-4, L4: the content plus 4 pt under the facts in the sheet, 16 on the Mac and iPad, rounded up to a whole point). Line 4, the leave-by line, stays on one line: it breaks only at " · " and drops its window part when it does not fit, since the facts' third column already states it. A sample run has no separate sample row: the status row reads "Sample sky" in place of "Live sky" | 1.2, 2.1, 3.7, 6.2, 7.1 (lines 1 and 4, the small detent, States, acceptance 1) |
| D15 | ruling k | **The place card's default day** | A `ConditionsModel` given no day opens on the first day whose intent window has not ended (E15's rule for the week, E6's "next" for the chip). It lands in phase 2 with the deletion of the old screens, whose references it would otherwise move; until then the Panel's own `follow` selects the chip's day and window | BUILD-PLAN phase 2 (C) |
| D16 | N9 | **Find Hotels** | The link at the end of a day with no lodging stop (4.4) is built in phase 3 with the Maps functions. Since the road-trip premise it is **Find a Place to Stay**, a search in the app, not a hand-off (RP15) | BUILD-PLAN phase 3 (Q, which takes `IterScreens/Panel/Trip*` for the link only) |
| D17 | N11 | **Kind symbols on Home** | Home's place rows show the symbol of the place's kind (arch) where the library has it. The library's rows carry no kind yet, so this lands in phase 2 with live data | BUILD-PLAN phase 2 (F) |

**For the kit worker:**

1. `LeaveRow` and `ParkRow` take a `TimelineTime`, as the stop row does, so a leg whose drive is loading draws "–:––" in the lane (D10).
2. The timeline gets the Add Stop row: on the spine at the day's end, a dashed plus on the spine centre and the label on the content edge, 44 [32] pt high (D11, 2.5, wireframe 10).
3. The kit's share of M13 (`LightBar`, `TimeText`), S11 (`LightBar`) and S15 (`ConfidenceIndicator`) in the list below.

### Not to ship as rendered

The rest of REVIEW-3's must-fix and should-fix items. Each is **fix to the spec as written**; the evidence and the files are in [REVIEW-3.md](REVIEW-3.md).

1. M1, K4: the selected week cell has no outline (2.4 module 4, 4.1). Fix to the spec as written.
2. M3, K4: the terrain line starts 13 pt right of the status line and wraps (2.4 module 3, wireframe 05). Fix to the spec as written.
3. M6, K6: the small tray is clipped (1.2, 7.1 acceptance 1, with D14). Fix to the spec as written.
4. M7, K6: a finished trip offers Leave Now, Skip Stop and End Trip, and an empty Today (7.1). Fix to the spec as written.
5. M9, K1: the loading references show nothing loading (2.1 States). Fix to the spec as written.
6. M11, K2: the Ask Iter text starts 12 pt right of every row's text (2.2, wireframe 04). Fix to the spec as written.
7. M12, K1 Mac sidebar: Recents is drawn in the sheet's header style (2.1, wireframe 10). Fix to the spec as written.
8. M13, K5 at AX3: the Share symbol spills over its circle, the sunset label is lost, numbers split from their units (4.5, section 9). Fix to the spec as written.
9. S1, K4: Sky at the window is one stacked column, not two (2.4 module 6, wireframe 09). Fix to the spec as written.
10. S2, K4: Sun and Moon spends a row on On Map and does not align its times (2.4 module 5, wireframe 09). Fix to the spec as written.
11. S3, K4: Worth Knowing breaks phrases and has the wrong origin words (2.4 module 9, 6.5). Fix to the spec as written.
12. S4, K4: Now lacks the live score beside the forecast score, and its wind has no direction (2.4 module 8). Fix to the spec as written.
13. S5, K3 and K4: "Quick forecast" is never said (D12). Fix to the spec as written.
14. S6, K3: "0 Places" shows over a failed and an empty search (2.3). Fix to the spec as written.
15. S7, K3: the day chip's menu lacks "Pick a Date…" (2.3). Fix to the spec as written.
16. S8, K2 Mac: rows wrap a time away from its window name (4.3). Fix to the spec as written.
17. S9, K1 Mac sidebar: the "Desert Favourites 3" folder row is missing (wireframe 10). Fix to the spec as written.
18. S10, K5: Add Stop is a capsule at the margin, not a row on the spine (D11). Fix to the spec as written.
19. S11, dark: the light bar's night is invisible on black (4.5, 5.5). Fix to the spec as written.
20. S12, K6: the leave-by line breaks inside phrases (D14). Fix to the spec as written.
21. S13, K6 paused: an empty status line and an empty display row (7.1). Fix to the spec as written.
22. S14, K4 narrow cards: the day word strays from its chip at 280 pt; the docked Mac card keeps word labels and five light-bar labels (2.4 narrow panel, wireframe 14). Fix to the spec as written.
23. S15, K4: the confidence glyph is a ring with a dot, not bars (2.4 module 3, wireframes 05 and 09). Fix to the spec as written.
24. S16, K1 at AX3: a name hyphenated over three lines and a wrapped figure line (4.3, 4.6). Fix to the spec as written.

### Frames redrawn

After REVIEW-3: 02, 03 (the Next Trip card's shares, D5); 05 (the week legend under the grid, D12; the sky module's 12 mi is below the frame's edge, so only the SVG carries it); 06, 10, 11 ("Ridge hides the first 9 min", D1); 09 (12 mi, D2; the legend's words, D12); 13 (the dashed chip and pin labelled "low confidence or quick forecast", D12; the hairline under the chip states moves down 8 pt to clear the label's second line). Frame 14's SVG carries the new legend below the frame's edge; its PNG is unchanged. Frames 01, 04, 07, 08 and 12 are unchanged: 07 draws its tray in 204 pt, which is what that content measures at the frame's own spacing (D14 measures the built tray the same way), its leave-by line is already one line, and neither 07 nor 08 is a sample run. On macOS 27.3 the generator reproduces untouched frames byte for byte, so each redrawn PNG differs from the last only where its SVG does.

---

## Changes after the shells were built

21 December 2026. The iPhone and iPad shell (`PhoneShell2`, `PadShell2`), the Mac shell (`MainWindow2`) and the map's follow-up ([MAP-PERF.md](MAP-PERF.md)) were built, and the lead looked at real renders. The decisions below are final unless marked open, and every section named is corrected in place. Where the build still differs from them, "Not to ship as built" says so.

### Decisions

| # | Question | Decision | Where |
|---|---|---|---|
| R1 | **The search field** (overrule 5's trial) | **A hosted `UISearchBar`** on the iPhone sheet and in the iPad sidebar; the system `.searchable` route is removed. On iOS 26.5 the system field landed in the bottom bar with an empty bar row above it, and offscreen its focus and text never reached the search binding. The Mac sidebar uses the system `.searchable(placement: .sidebar)` on the root page of the sidebar's stack, where it works | Overrule 5, 1.2, 1.3, 1.4, 2.1, 4.6, "What this spec could not verify" 3; BUILD-PLAN switch table, phase 1 (I, "Decided in this phase", the proof commands), risk 3 |
| R2 | **The iPhone's small detent** | **The system's inset pill**: a detent under about 100 pt (`.height(76)` at the default size, at most 120), a capsule inside the screen's edges holding the top row. Not the 104 pt card of wireframe 01: the card left a dead lower half and pushed the Apple Maps mark onto the map's labels. The mark's margin is read from the sheet's top at rest | 1.2, 3.7; frame 01 |
| R3 | **Back and Close** (closes D8's open question) | A card pushed in a stack (the iPhone sheet, the iPad sidebar, the iPad inspector, the Mac sidebar when the card is docked) has the system Back at the leading edge and Share at the trailing edge, and **no Close**: two controls for one action is one too many, and Back keeps the edge swipe. Close exists only on the Mac's floating card, which has no stack to go back in (amended by R10-3: on the Mac's floating card and on the trip's root page in an inspector, the same reason). Open for the owner at the structure gate (O30): Apple Maps uses an X here. Made exact after REVIEW-4 (L6): the same holds for the Panel's own bar, and the floating card has no Back | Overrule 13, 1.4, 2.4 chrome and acceptance 5, section 11 (O30), the D8 row; frame 05 |
| R4 | **The map in Go, phase 1** | On every platform (made explicit after REVIEW-4, L10: the Mac's map too). While Go runs the map shows only your position, the next stop as the selected stop (its number, or the bed or the house), and the leg from you to it, a straight line until routed paths arrive in phase 2. Entering Go issues one framing command for you and the next stop inside the insets (rule 13's framing); following and the re-frame cadence stay in phase 2 | 7.1, 3.6 rule 13; BUILD-PLAN phase 1 (I) and phase 2 (G, X); frames 07, 08 |
| R5 | **A cluster of trip stops** | It **names its stops and never counts them**: a capsule 32 high in the member style; consecutive numbers as a range with an en dash ("3–5"), otherwise listed ("2, 7"), at most three numbers, then the first two and "+N" ("2, 5 +2"); a member without a number (the lodging, the start place) adds its symbol once after the numbers, and a cluster of only such members is the symbol alone; such a member inside the range bridges it ("4–9" and a bed; VoiceOver "Stops 4 to 9, with lodging"; after the camera was fixed). VoiceOver "Stops 3 to 5", "Stops 2 and 7". Saved-place and result clusters keep their count. A count in a stop's own style cannot be told from a stop number | 3.2, 3.3 point 3, section 9 (Map) |
| R6 | **Legs that end in empty map** | None does: a cluster sits at its seed member (a centroid would break the no-overlap guarantee); a leg's end at a stop inside a cluster is replaced by the cluster's coordinate (made exact after the camera was fixed: replaced, not added to); a leg whose two stops are in one cluster is not drawn, nor its label or direction mark | 3.2 (Leg direction), 3.3 point 7, 3.4 |
| R7 | **Who makes the clusters** | **Iter's own clusterer**, not MapKit: the fallback of 3.3 point 6 is the design. What it guarantees: no two groups of a family overlap, families never merge, results and saved places keep clear of stops, labels and the selected pin; groups depend only on the places and the zoom bucket, so nothing regroups during a pan or a turn; a cluster's id is its seed's; at most 250 annotations handed to MapKit; a lone place reserves its own picture's size. A tilted or turned map is clustered at the projection's smallest scale with circular footprints, so it clusters a little more than strictly needed | Overrules 1 and 2, 3.2 (the cluster rows and the family column), 3.3 points 1, 2, 5 and 6, P7's test column, "What this spec could not verify" 2; BUILD-PLAN M1, the map gate, risk 2 |
| R8 | **"Visible"** in camera rules 3, 4, 5 and 7 | The whole picture of the pin, or of the cluster that holds it, inside the framing area (the map less the insets) with 8 pt to spare. Rule 6 frames every stop's picture, not its coordinate. (Rule 2 lost its skip after the camera was fixed, and a fit's room became 40 pt: that section) | 3.6 |
| R9 | **A camera command sent too early** | `MapSession` holds it until the map has a size and the shell has set its insets, then runs the latest command of each reason in order. A shell with nothing over the map sets zero insets | 3.6, first paragraph |
| R10 | **Where a leg label sits** | Never dropped on a selected or flagged leg. It keeps clear of stops, saved places, the selected pin and other labels: the middle of its leg first, then along the leg, then beside it up to 240 pt away, else where it covers least. "Beside the leg" is open (below) | 3.2 (Leg label) |
| R11 | **Which stack a level goes in** | The panel's path **splits by kind, not position**: the sidebar's stack holds Suggestions, Results and place cards; the inspector's holds the trip and its stops; each Back pops its own stack. When the sidebar is hidden (a narrow window with a trip open) a place card that cannot float is pushed in the inspector's stack, never into the hidden sidebar. The build still splits by position; V (BUILD-PLAN phase 1, wave D) fixes it | 1.3, 1.4; BUILD-PLAN phase 1 (wave D, V), phase 2 (X owns `IterShell`); `ownership-check.py` |
| R12 | **Search while Go runs** | No search control at the small and medium detents; pulling the tray to large shows the bar with Search (7.1, unchanged) | 7.1 |
| R13 | **The timeline's spine** | The gap is 20 pt on iOS (was 22), which puts the spine's centre 114 pt from the panel's edge (16 + 78 + 20) and the plate about 8 pt clear of the times' ink; the Mac stays 18 (12 + 62 + 18 = 92, clearance 9). The lane is the measured advance width of the widest time: 78 [62] at the default size, not the estimated 76 [60]. The drive row's 22 [18] pt car circle is a different thing and stays | 4.4 (Lanes), 5.3 (`timeline/spineGap`), the S3 row, the first build's rows; frames 06, 10, 11 |
| R14 | **The kit, as built** | A cloud bar whose value displays as "0%" draws the empty track and nothing in it. The place row's circle stops growing from `accessibility1`, and from `accessibility3` the phone row draws no circle and no symbol, so the figure line has the row's width. The week grid's window labels have a symbol-only form (a narrow panel, and from `accessibility1`, where the grid becomes a pinned symbol column beside cells that scroll sideways); the weekday and date headers have none. The light bar has a sun-only label form (a narrow panel), and its capsule's edge is a hairline in `separator/default` in light, a 1 pt casing in the secondary text colour in dark, and a 1 pt ink outline under Increase Contrast | 4.3, 4.5, 4.6 (CloudBars, WeekGrid) |

### Not to ship as built

1. The Panel's own bar (`PanelRoot` with `showsBars`: the Mac's docked card and the inspector) still draws Close beside Share. Fix to R3 and L6.
2. The path splits by position (`PanelPathSplit`), so a search with a trip open goes to the inspector and a card can be pushed into a hidden sidebar. Fix to R11 (V).
3. The iOS shell measures the Go tray itself (`PhoneShell2`) instead of reading the Panel's `GoTrayHeightKey`. V, which also makes a stop-row tap select the stop's place (BUILD-PLAN wave D).
4. `Shell2Map` in both shells still waits for the map's size and insets (a 20 ms loop) before it sends a command; `MapSession` now holds the command itself (R9), so the wait goes from both. V. (REVIEW-4 found the Mac's.)
5. Module 3's quick-forecast foot reads "Quick forecast from MET Norway" (a sample run: "Quick forecast · Sample data") on one line; it appends "· NOAA loading…" once `ConditionsModel` names the sources still loading. Phase 2 (C). (Made exact after REVIEW-4, L3.)

### Open, to be judged on the running app

| # | Question | As built or measured | What decides it |
|---|---|---|---|
| O-a | **The Apple Maps mark's gap above the sheet.** The spec says about 10 pt (3.7, G36) | 18 pt on iOS 26.5, because MapKit pads 8 pt inside the margin it is given (MAP-PERF.md, F5). iOS 27.2 and the iPad are being measured | **Closed after the camera was fixed:** the three paddings agree (8 pt), so the margin is the distance less 8, 96 on Home and, in Go, the tray's measured height less 8 (216.4 in REVIEW-5's shot), and the gap is 10 edge to edge (3.7) |
| O-b | **The Mac inspector's stack.** 1.4 says a stop's detail pushes inside the inspector's own `NavigationStack` | Built without one: a push inside `.inspector` on macOS 27.3 logged a layout cycle and dropped the detail view (`TripInspector`). Found with the screen locked | A re-check on an unlocked Mac. 1.4 stands until then |
| O-c | **The new map's late frames** | Median 8.3 ms, as the old app, but about 15% of frames arrive one refresh late (p95 16.7 ms at any pin count; MapKit's own render time 4.4 ms against 1.6 in those frames) | The bare-map experiment in MAP-PERF.md. Section 10's budgets are unchanged |
| O-d | **Saved places and results on one phone screen** | With about 330 saved places among 2,000 pins, the results collapse into a few clusters (MAP-PERF.md, "Open") | The lead, from a real Results render |
| O-e | **Go's first framing at the medium detent** | Far too wide in one render taken under heavy load | A re-shot render |
| O-f | **The Mac's scale bar** | MapKit puts it top-left of the free map; wireframe 09 draws it at the bottom beside the mark | The first Mac render |
| O-g | **A leg label beside its leg, up to 240 pt off it** (R10) | Built; it cleared the last overlap on a crowded phone at 0.5° | The lead, from a real shot |
| O-h | **The kind symbol at AX3** (R14) | At AX3 a phone row carries no kind symbol; the kind is still in the row's third line where the row has one | The AX3 references, by the second review |

### Frames redrawn

After the shells were built: 01 (the small detent as the inset pill, with the mark 10 pt above it as 3.7 says; R2); 05 (Back and Share, no Close; R3); 06, 10 and 11 (the measured lane, 78 [62], and the spine gap, 20 [18]: on iOS the times move 2 pt right and the spine stays at 114; on the Mac the spine and the rows move 2 pt right, to 92; R13); 07 and 08 (Go draws only you, the leg and the next stop: the dimmed lodging and stop 1 are gone; the leg is still drawn on the road, as phase 2 draws it; R4). Each redrawn PNG differs from the last only where its SVG does.

### Frames not redrawn

13 draws a result cluster and no stop cluster, so R5 moves nothing in it. 02 and 03 are the medium and large detents, which R2 leaves as they were. 09 keeps the scale bar at the bottom until O-f is judged. 04 already draws the search row with Cancel, as the hosted bar has it, and 11 draws the iPad's Search button with the sidebar hidden, as 1.3 says. No frame draws a stop cluster, a tilted map or a card in the inspector's stack.

---

## Changes after REVIEW-4

21 December 2026. [REVIEW-4.md](REVIEW-4.md) re-measured every REVIEW-3 item on the fixed screens and read both shells. The lead decided what it asked; the decisions are below, and every section named is corrected in place. With "Changes after REVIEW-3" and "Changes after the shells were built", this is what the fixer of the six screens and V (BUILD-PLAN wave D) owe.

### Decisions

| # | Review | Question | Decision | Where |
|---|---|---|---|---|
| L1 | N-S2 | **The confidence bars while a score is quick** | **Level none**: all three bars drawn empty, as the kit draws a bar above the level (outlined in the secondary text colour, `IterStroke.thin`), in the same slot and size. No confidence is claimed yet, which is why it goes with "Quick forecast"; nothing moves when the full forecast lands | 2.4 module 3, 4.6 (ConfidenceBars) |
| L2 | N-S6 | **A quick Results row's third line** | **"Quick forecast · Arch"**: the source count returns when the score is final, so the line ends whole. Corrects the wording D12 gave | 2.3 (rows, acceptance 5), 4.3 (line 3), the D12 row |
| L3 | N-S1, the foot ruling | **Module 3's foot while quick** | **One line in every state, never wrapped**; the module is the same height quick and final. A sample run: "Quick forecast · Sample data". A live run: "Quick forecast from MET Norway", with "· NOAA loading…" appended only when it fits on the line and once the model names the sources still loading (phase 2) | 2.4 module 3 and States, the D12 row, "Not to ship as built" 5 of the shells round; BUILD-PLAN phase 2 (C) |
| L4 | the Go tray padding ruling, N-S12 | **The padding under the tray's facts** | **4 pt in the sheet** (it already keeps the home indicator's area clear), **16 on the Mac and iPad**. The published small-detent height (`GoTrayHeightKey`) is the content plus that padding, rounded up to a whole point | 1.2, 3.7, 7.1 (the small detent, acceptance 1), the D14 row |
| L5 | note 7 | **Totals while drives load** | Every total that depends on a loading drive shows "–": the header's Driving and Distance, and the driving total of the day that holds it. They fill in when the drives have landed. Beside D10's "–:––" | 2.5 States |
| L6 | note 1 | **R3 and the Panel's own bar** | On the Mac's floating card: Share and Close at the trailing edge, **no Back**. In every stacked presentation (sheet, sidebar, inspector): Back at the leading edge, Share at the trailing edge, **no Close**, whether the bar is the system's or the Panel's own (`showsBars`). The Panel's iPhone references show the card as the phone shows it, without the Panel's bar | 2.4 chrome, the R3 row, "Not to ship as built" 1 of the shells round |
| L7 | note 10 | **The Sources module** | **One row per distinct source** with what it supplies, never one line per figure or feed. 2.4 said "one source line per field", which is how a sample run drew nine identical lines; corrected | 2.4 module 12 |
| L8 | note 9 | **A word alone on a title's last line** | The finished tray's title keeps "is finished" together. General rule, new in 6.1: a title or sentence on two lines never leaves a single word on the second | 6.1 (Line breaks), 7.1 (finished) |
| L9 | N-S8, N-S9 | **Large text: the selected day and the dividers** | In a week grid or day strip at accessibility sizes the selected day is always in view. A divider's inset is its row's text edge at every size | 2.5 (Day strip), 4.3, 4.6 (DayStrip, WeekGrid), section 9 (Panel, Place card, Timeline) |
| L10 | note 13 | **Go on the Mac's map** | As on the iPhone's: R4 applies to both shells. The shared layers loop of V passes the Go session | 7.1, the R4 row; BUILD-PLAN wave D (V) |

**Also decided, in BUILD-PLAN:** V's list from REVIEW-4's "The shells, for the consolidation brief" (one `Shell2`, one `Shell2Map` and its 20 ms wait gone from both shells, one `clockLocale`, one `inPlace` and `rootLevel`, one pushed-path binding, one clearing rule in `AppNavigator.clearSearch()`, `PanelTripMenuItems` once, the More circle from `PanelSearchRow`, `Shell2Root.old` and `PanelPresentation.inspector` deleted, `PhoneShell2` reading `GoTrayHeightKey`). Wave D starts once S's review fixes are merged, because V edits `PanelRoot` and `PanelMetrics` in the same change as the shells. Phase 2: `GoSnapshot` carries the day's sun events (note 12). Phase 5: `PanelMetrics.hitSlop` from the measured line (note 11).

### Not to ship as built

REVIEW-4's must-fix and should-fix items. Each is **fix to the spec as written**; the evidence and the files are in [REVIEW-4.md](REVIEW-4.md).

1. N-M1, K4: "tomorrow" sits 3 pt above the locality's baseline (2.4 module 1, wireframe 05). Fix to the spec as written.
2. N-M2, K4: the ridge symbol ends 2 pt before its words (2.4 module 3, wireframe 05). Fix to the spec as written.
3. N-M3, K2 Mac: the dividers start 23 pt right of the text (4.3, L9; wireframe 10 draws none in the sidebar). Fix to the spec as written.
4. N-M4, K1 Mac sidebar: the trip rows and Recents have two text edges (2.1, wireframe 10). Fix to the spec as written.
5. N-S1, K4 quick: the Next light module grows by a line (L3). Fix to the spec as written.
6. N-S2, K4 quick: the bars draw high beside "Quick forecast" (L1). Fix to the spec as written.
7. N-S3, K4: Sun and Moon's columns stop short of the module's edge (2.4 module 5). Fix to the spec as written.
8. N-S4, K4: Hour by Hour opens on fragments of a column (2.4 module 7). Fix to the spec as written.
9. N-S5, K4 narrow cards: the source line breaks inside a phrase; the Mac's symbols sit on rows of their own (2.4 narrow panel, R14, wireframe 14). Fix to the spec as written.
10. N-S6, K3: the quick row's third line is cut (L2). Fix to the spec as written.
11. N-S7, K2: the Ask glyph is 6 pt off the symbol column (2.2). Fix to the spec as written.
12. N-S8, AX3: the dividers start where the circle used to end (L9). Fix to the spec as written.
13. N-S9, K5 AX3: the strip hides the selected day (L9). Fix to the spec as written.
14. N-S10, K6 `atStopStayCost`: the sample mark goes when the sky word yields (7.1 States, D14). Fix to the spec as written.
15. N-S11, K6 `drivingMissed`: line 4 wraps; "after golden hour ends at 6:28 PM" is its droppable window part (D14). Fix to the spec as written.
16. N-S12, K6: a grey line under the two tallest trays (L4: the height rounded up). Fix to the spec as written.
17. N-S13, code: two terrain rules; one function in `TripText`, called by both (6.1, D1). Fix to the spec as written.
18. N-S14, code: "provisional" worked out four ways; one `isProvisional` per value type, in one file (4.1, D12). Fix to the spec as written.

### Open, to be judged on the running app

| # | Question | As built | What decides it |
|---|---|---|---|
| O-i | **Go's facts repeat the display while driving** | "Arrive 5:46 PM" is the display and again a fact (`drivingLate`, `drivingMissed`); "Arrive in 21 min" stands beside "Drive · live 21 min" (`drivingOnTime`). 7.1's facts are the same in every phase (REVIEW-4 note 6) | The lead, on the running tray |
| O-j | **Home's rows at AX3 carry no kind** (O-h) | No circle and no kind symbol; REVIEW-4 judges the rows still readable as places | Stays as built until the phase 5 size pass |

### Frames not redrawn

No decision of this round changes a frame. 05 and 09 draw module 3 and the Results rows in the final state (bars at high, the source line, "Arch · 1 source"); L1 to L3 change only the quick state, which no frame draws. 07 and 08 already put 44.5 pt between the facts' ink and the screen's bottom, against about 46 under L4 (REVIEW-4's arithmetic), so the tray's padding is drawn to within 1.5 pt. No frame draws drives loading, the Sources module, the finished tray, an accessibility size or the Mac in Go.

---

## Changes for the road-trip premise

21 December 2026. The owner, that day:

> "After further thought, Iter should be a roadtrip planner througha and through, while allowing for location saving for photographers. I want to be able to plan my nect move while checking on the light conditions at the local spot and have it accurate, beautiful to use *liquid glass*, and feature-rich."

The trip-costs team, the second team building in this repository (BUILD-PLAN, "Two teams"), proposed what that changes in 31 rows, called RP1 to RP31 here (R1 to R14 are the round after the shells were built), and then a 32nd, fuel prices per leg. The lead ruled on each on 21 December, and on eleven details the proposal and this spec left open. The decisions are final unless the owner overrules one, and every section named is corrected in place. Unchanged: one map and one panel, the shells, the map layer and its camera rules, the kit and tokens, sections 6 and 9 except where a row says, and the measured review.

### Decisions

| # | Change | Ruling | Phase | Where |
|---|---|---|---|---|
| RP1 | The premise: trip planning is the core; photography is saved places and the light at a place and on a stop's day | Accepted | this round | 0.1, 0.4; README; DESIGN-STANDARDS |
| RP2 | Plan and Go are the modes; Search and Light are capabilities used in both | Accepted for the words the user reads and for these documents. Not a code rename: `FindModel`, `ConditionsModel`, `BuildModel` and their folders keep their names | this round | 0.1, 2.10 (the window title), DESIGN-STANDARDS 4.3 |
| RP3 | Two principles: parts add up; every control says what it does | Accepted | this round | 0.2 (11, 12), 2.5, 2.8, section 9 |
| RP4 | Home: the trip first, then Trips, Saved Places, Recents; a labelled New Trip; a prompt that names planning (the proposal's "Search places, or plan a trip", replaced by R7-1's "Search or plan a trip") | Accepted. The re-order is the lead's, in the second shell pass ahead of phase 2, so the first showing to the owner has the trip first | 1 (the order); 2 (F: New Trip; X: the prompt) | 2.1 |
| RP5 | The Next Trip card's three lines: the day's drive, the night's bed, Light here | Accepted | 2 (F: the values); 2R (the placement) | 2.1, E19 |
| RP6 | Road chips first, then Photo Spots | Accepted in order and wording. Live categories in phase 3; in sample mode every chip gives a fixed, reviewable result | 2 (F), 3 (Q) | 2.1 |
| RP7 | Go: Light here, Tonight and Fuel under the tray; "If you stay for golden hour here" | Accepted. The small detent is unchanged; Light here takes every figure from the conditions model the place card uses; staying changes the plan only through the scheduler, with Undo | 2 (G: the values); 2R (the placement) | 7.1, 4.6 (LightHere), section 9 |
| RP8 | The header: Days in place of Stops; the Costs bar; a labelled Trip Settings button | Accepted. The name line is measured at 375 and 402 pt with the longest sample name; the name never shortens for a button | 2R | 2.5 |
| RP9 | The Day pane in place of the day title | Accepted. A day reads: the pane (title, route line, two rows of four pairs, flags), the light bar, the timeline. A zone that does not fit its column moves under the time | 2R | 2.5, E7 |
| RP10 | The drive row's second line | Accepted; the kit change is the lead's | 2R | 4.4 |
| RP11 | E25, the day start | Accepted, and granted now to the trip-costs team (BUILD-PLAN G3) | now; 2R (`BuildModel` passes the settings) | 1.6 (E25), 2.5 acceptance 9, 4.4, SAMPLE-DATA |
| RP12 | Stop kinds and Skip | Accepted | 2R | 2.4 (2a), 4.4, 1.7, O34 |
| RP13 | The road place's card order | Accepted | 2 (C) | 2.4 |
| RP14 | The Stay module | Accepted with change 2 | 2R | 2.4 (2b), 1.7 |
| RP15 | Find a Place to Stay in the app, in place of the Find Hotels hand-off | Accepted | 3 (Q) | 2.4, 2.5, 4.4, D16 |
| RP16, RP17 | A Costs level and an All Days level | Accepted as **one** level, Summary (change 1) | 2R | 1.1 to 1.4, 2.12, E13, O37 |
| RP18 | The Garage, the vehicle picker and form | Accepted | 2R | 2.14, 1.5, section 8 |
| RP19 | Trip Settings, which absorbs Rename, Change Dates and Set Start Place | Accepted | 2R | 2.13, 2.5 (More), 2.8, section 8, O33 |
| RP20 | The EPA fuel-economy data, a new source | Accepted with change 4; manual entry only until its terms are read | 2R | 2.14; BUILD-PLAN rule 4 |
| RP21 | Distance in tenths inside a trip; formats for money, price, gallons, kWh, mpg | Accepted as one rule of 6.1: inside a trip a distance shows tenths and every figure derived from shown figures is computed from them as shown; outside a trip whole miles above 10 stay. The trip header's "433 mi" is "432.7 mi" | this round | 6.1, 6.2, 2.5, 4.4, 7.1, E7, D6, SAMPLE-DATA, O32 |
| RP22 | Two kit standards, StatTable and InlineValueField | Accepted with change 3 | 2R | 4.6 |
| RP23 | Search serves a trip: stops along the way | Accepted | 3 (Q, with the trip-costs team's `IterTripAI`) | 2.5 (Find Stops Along the Way), section 8 |
| RP24 | A trip from a sentence; the Draft Trip sheet | Accepted | 3 (Q, with the trip-costs team's `IterTripAI` and its Draft Trip view) | 2.8 |
| RP25 | Ten App Shortcuts and two indexed entities | Accepted; registered in phase 3 (G5) | 3 | BUILD-PLAN phase 3 |
| RP26 | Menu items | Accepted: Trip Settings… with no key (⌥⌘T is the system's Show Toolbar), Summary for Costs, Open Day in Apple Maps, Find Stops Along the Way…, Iter ▸ Garage… under Settings… | 3 (A) | section 8 |
| RP27 | Save Current Location in the location control's menu | Accepted; the lead's | 3 (L) | BUILD-PLAN phase 3 |
| RP28 | First-run copy for the premise | Accepted | 2 (X) | 2.8 |
| RP29 | The Today widget | Accepted | 4 (W) | 7.4 |
| RP30 | Owner decisions | Accepted | this round | section 11 (O31 to O41) |
| RP31 | V6, the stored fields and `VehicleRecord` | Accepted in shape, with change 2 and the conditions of grant G4; with RP32 it carries the grade of a typed price and a Fuel stop's price | 2R, first | 1.7 |
| RP32 | **Fuel prices per leg** (ruled 23:02Z), in place of "fuel stops are places without prices and the price is his own figure" | Accepted: his price at the last Fuel stop, else his trip price, else the EIA weekly regional average, else "–" with Add Price; his typed price never overridden; the grade guard; no borrowing by short legs; electric on his own price; every fuel figure names its source and date (amended by R7-2: the source is named once, at the highest level it covers); a Fuel stop's card opens with Price here. **The lead's change:** a leg's region comes from a bundled table of US state outlines and a pure function, not a reverse geocode, so no Apple Maps data is used; outside the US there is no regional price. The source: EIA, public domain, credited with the publication date, no logo, fetched on demand, cached 7 days, usable to 35 days marked "latest available". Per-station prices from any provider are not in the design | the fetcher as soon as the trip-costs team's order allows (G7); the display in 2R | 6.6, 1.7, 2.4, 2.5, 2.12, 2.13, 4.4, 4.6, 6.1 to 6.3, 7.1, O39 |
| Change 1 | Costs and All Days | **One level**, `.tripSummary(UUID)`, titled "Summary", pushed from the Days pair and the Costs bar alike: Vehicle and Price; Days (the Day panes stacked, each selecting its day and popping, with a totals row); By Leg (closed); Lodging. The levels added to the routes are two, `.tripSummary(UUID)` and `.garage`, both in the trip's stack. Reason: the two levels showed the same days twice behind two taps, which is the owner's complaint, "what control is hidden under which button" | 2R | 2.12, 1.1 to 1.4, E13 |
| Change 2 | The stored stay | No `stayAddress` and no `stayPhone`: an address and a phone number of a place found through Apple Maps are Map Data, shown by the system place card through `stayMapItemID` and never stored; a stay not on Apple Maps keeps what he types in `stayNotes`. `stayName` dropped too: the trip-costs team found no case where it must differ from the stop's place. Everything else of the proposal's field table stands, `role` as a raw string beside `kind` and money as integers included | 2R | 1.7, 2.4 (2b) |
| Change 3 | Where the two kit standards are built | In `IterScreens/Costs`, from kit tokens only; the lead moves them into `IterUI`, with gallery references, when the kit is next open. The trip-costs team does not edit `IterUI` | 2R | 4.6 |
| Change 4 | The EPA registration | One commit touching exactly `SourceCatalogue.swift`, `Attribution.swift` and `docs/DATA-PROVIDERS.md`, after the fueleconomy.gov terms page has been read and is cited in it; each registration adds its own `DataKind` case at the end, with its Sources & Credits label (grant G8, which replaced "an existing kind is used") | 2R | 2.14; BUILD-PLAN rule 4 |
| Change 5 | Apple Maps data | Nothing from Apple Maps is written to disk, the store, an export, the App Group or the search index except a Place ID (the Developer Program License Agreement of 2026-10-29, Attachment 6, 2.5 and 2.2). That covers distances, durations, route lines, search results, addresses, phone numbers, categories and anything derived from them. His own inputs are his data | now | 1.7, O38 |

**The details, ruled by the lead on 21 December.**

| # | Question | Decision | Where |
|---|---|---|---|
| X1 | Nights in the Days pair, when a night has no stay | The calendar's nights (days − 1), **amended by R8-1** (every day has a night; plus 1 when a stay covers the last day's night): Canyon Country reads "4 · 3 nights". The Costs bar's Lodging caption counts the nights with a stay ("2 nights · 2 unpriced"); Thursday's Day pane flags "No place to stay" | 2.5 |
| X2 | The sample trip has no vehicle and no prices | Sample mode gets none: frames 06, 10 and 11 show the true state (dashes, Choose Vehicle, drive rows with no second line), and the figures are drawn in one new Montana frame, 15. K5 and the sample tests do not move | 2.5; frames |
| X3 | "Driving" or "Drive" | **Driving** is a total of driving time (the header, the Day pane, Summary's columns); **Drive** is one leg (the drive row, By Leg, Go's "Drive · live") | 6.3 |
| X4 | The Next Trip card's three lines | Shown when the trip's first day is today or tomorrow, or on a day of a trip under way with Go not running. "Today's drive" or "Tomorrow's drive": that day's first Leave, its Driving total and its Distance total; "Tonight" or "Tomorrow night", the same night; Light here at your location now | 2.1 |
| X5 | Keys and the Garage's menu item | No key for Trip Settings… or Summary; Iter ▸ Garage… under Settings…, opening Settings at its Garage pane with or without a trip open | section 8 |
| X6 | Open Day in Maps | Arrives with E9 in phase 3 (H); no button on the Day pane before then | 2.5, E9 |
| X7 | Metric | Distance follows the region (tenths of a kilometre). Fuel figures keep US units with each unit named and claim no reconciliation in a metric region, until the metric-fuel round | 6.1, 6.6 |
| X12 | The Montana sample's regional average (ruled after RP32) | A **seeded** sample figure, as every sample figure is (sample mode never fetches): regular gasoline, Rocky Mountain, $3.098, week of Mon, Jun 7, 2027, 5 days old at the sample's clock and read "week of Jun 7". It is not a value EIA published; EIA's own figure for the week of 2026-12-14 ($3.098, fetched 2026-12-21) belongs to the parser's fixture test. The proposal's case A dated it Dec 14, 180 days before the sample's clock and past the 35-day limit. Typed prices in the sample are dated inside the sample's own time ("entered Jun 11") | 6.6, SAMPLE-DATA section 6; BUILD-PLAN 2R (T seeds it) |
| X8 | Phase 2's owners of `Panel/Support/` | Split by prefix: `Home*` to F, `Place*` to C, `GoTray*` to G, `TripTimeline.swift` to B; the rest, `PanelChrome.swift` (the prompt) included, stays X's | BUILD-PLAN phase 2 |
| X9 | `Tools/epa/` | The trip-costs team's, now and in 2R (grant G6) | BUILD-PLAN |
| X10 | Who stops storing planned legs | Worker Y, phase 1 wave D, branch `redesign-legs`; Y owns `docs/ARCHITECTURE.md` and `docs/DATA-PROVIDERS.md` for that round | BUILD-PLAN phase 1 |
| X11 | E25 (c) and Canyon Country's Friday | E25 as accepted (as built since: R9-6 to R9-9; the Friday figures are test-pinned and no longer "about"). Friday stays as built (D3) everywhere it appears; when wave 2R passes the day settings into the scheduler it is re-timed forward (leave Delicate Arch 8:00 AM, Fuel in Hanksville about 10:06 AM, leave about 10:26 AM), the exact figures confirmed then by the trip-costs tests and SAMPLE-DATA regenerated in that wave. A Leave row at the day start reads "Day start" | E25, 2.5 acceptance 9, 4.4, SAMPLE-DATA |

**Words settled against section 6** (6.3, 6.6): a typed price is "entered" wherever it is dated (the proposal had "set" for the trip's price and "entered" for a stop's); the Day pane's line is "Gas price" or "Gas prices" (it had "Gas"); the button that clears a typed trip price is "Use Averages" everywhere (Summary had "Use Regional Averages"); the trip's field is "Your price" everywhere (Trip Settings had "Your gas price"); a date stamp is month and day with the year only when not the current year (a new 6.1 row), and the EIA credit carries its publication date in 6.1's date form.

**From the proposal's amendments of 22:50Z to 22:54Z**: the economy bases are Combined, Highway and Custom (`IterCosts` has the web planner's three, so City is dropped: 1.7, 2.12, 2.13); `stayName` is not stored (1.7); a typed price records its grade (1.7, 6.6).

**Where the proposal met an earlier closing section, the closing section was followed.** A flexible stop timed forward shows "about" (D3), so a forward-timed last arrival labels its Day pane pair **Arrive about**. Sight, Food, Fuel and Rest stops keep their numbers on the spine and the map, because a stop cluster names its stops by number and only the lodging and the start place go without one (R5); their kind's symbol leads their name instead. The Sight kind's symbol is `ticket`, because the proposal's `binoculars` is the viewpoint kind's (2.1).

### Not to ship as built

1. **Built since 681f3dfb** (Y): planned drive legs are no longer saved to disk: legs in memory only, old `.legs` files and abandoned run state swept at launch, the finished run's snapshot keeps no drive (1.7). O41 still asks the owner whether he wants a short trip-scoped cache instead.
2. Home's order (Saved Places before Trips), its prompt ("Places, spots or a request") and its chips (Viewpoints first): RP4 and RP6 (phase 1's second shell pass; phase 2 F and X).
3. A trip's distances in whole miles ("433 mi", "38 min · 28 mi"): RP21 (phase 2, B, `TripText`).
4. The trip's Stops pair, the day title with Moon as a pair, and the More menu's Rename, Change Dates and Set Start Place: RP8, RP9, RP19 (wave 2R).

### Open, for the owner

The lead is putting these to him; none blocks a worker. Section 11 has each with its default.

| # | He chooses between |
|---|---|
| O39 | **Gas station prices.** His words: "you need to pull gas station prices for gas stations along the way, not just a fixed number." With "I want everything free" and no Google there is no per-station price source. The default (RP32, 6.6): a price per leg from his price typed at a Fuel stop, else his trip price, else the EIA weekly regional average, each with its source and date; or he names a paid or keyed per-station source |
| O40 | **Whether his Apple Developer Program membership is active.** It decides TestFlight and a second phone, installs that last a year, and whether the licence agreement's map terms bind beyond doubt |
| O41 | **Planned drive legs.** Memory only (the default, built since 681f3dfb: relaunched with no signal, trip mode shows labelled straight-line estimates until a route answers), or a trip-scoped cache with a short expiry, which is his call under his agreement with Apple |

### Frames redrawn

01 (the new prompt; it did not fit the small detent's pill whole, which R7-1 resolved: "Changes after the road-trip frames were read"). 02 and 03 (the trip first: the chips in the ruled order, the Next Trip card with its three lines from SAMPLE-DATA section 1, then Trips with New Trip, then Saved Places; the card stays whole at the medium detent). 06, 10 and 11 (Days "4 · 3 nights", Distance "432.7 mi"; the Costs bar in the sample's true state, Fuel "–" with Choose Vehicle, Lodging "–" with "2 nights · 2 unpriced", Total "–"; Trip Settings at the start of the readiness row on iOS, where Start Trip shows, and on the name line on the Mac; the Day pane in place of the day title, with the flags No place to stay and Drives estimated; "Moon 4%" under the light bar; "38 min · 27.8 mi" and "57 min · 41.0 mi"; on the Mac the sidebar's prompt). Frames 04, 05, 07, 08, 09, 12, 13 and 14 are byte-identical: the generator reproduces them unchanged.

### Frames drawn

15 (a road day with its costs, on two screens), 16 (Summary on iPhone), 17 (Summary in the Mac inspector), 18 (the Garage and the vehicle form), 19 (Trip Settings), all from the Montana sample with its seeded regional average (SAMPLE-DATA section 6). On a phone Summary's totals row drops its Driving column, by StatTable's narrow rule; the Mac shows all five. Frame 18 shows the EPA credit as it reads once the EPA data is registered; until then the sheet opens on the form and the Garage has no credit.

### Frames to draw

| Frame | What it must show | Why not now |
|---|---|---|
| 08, Go at medium | The tray and the buttons unchanged; LightHere in its Go form (the next window at "here" with its countdown as the display number, its times, today's light bar with the now tick, the next four hours, the source line); Tonight (the stay's name, confirmation, price and the plan's arrival, or "No place to stay"); Fuel (the next leg's gallons, cost, price, source and date, or Choose Vehicle); at a stop, "If you stay for golden hour here" | No fixture has the light at your location in `GoSample.leaveSoon` (you are in Moab between stops), and the Go sample has no vehicle, price or booking. Frame 07 (the small detent) is unchanged by the rulings |
| A road place's card | Libby, a Fuel stop opened from the trip: Header, Actions, This stop with Price here first, Kind, Skip and the three distances, Light here at its planned arrival, More from Apple Maps, Worth knowing, the closed Light and Sky disclosure | The Montana sample has no light figures from the engine |
| The Stay module | Lodge at Whitefish Lake: Nights 1, "Sat, Jun 12 → Sun, Jun 13 · 1 night", $189.00 and "$189.00 per night", WF-2231, the link, notes, More from Apple Maps, Remove Booking | Belongs on the road place's card above |
| The vehicle picker | Year, Make, Model, Trim, each with a search field; the Mac's four pop-up buttons | Drawn when the EPA data is registered (RP20) |
| A partly priced day | Fuel "–" with "8.4 gal · 2 of 3 legs priced", the unpriced leg's drive row with "no price" and Add Price | One more state of frame 15; 6.6 states it in words |
| The Today widget | Phase 4 (RP29) | Its families are decided then |

---

## Changes after the camera was fixed

21 December 2026. The map camera was rebuilt after the first real shots of both shells ([MAP-PERF.md](MAP-PERF.md), "The camera after the first real shots" and "C7 to C9"); its "Open" section asked for the wording below. Every section named is corrected in place.

### Decisions

| # | Question | Decision | Where |
|---|---|---|---|
| CA1 | **A submitted search** (rule 2) | Always frames its results, in one move made once they have held still for 250 ms. "Skipped when already visible" stays for rule 7 only. After the user has moved the map, results that only extend those last framed move nothing, and different or narrower results frame | 3.6 rule 2, "Visible means the whole picture" |
| CA2 | **A framing holds** | A framing of content follows the free map: one animated move after the area has held 250 ms, until the user moves the map. The first launch's camera is never applied again; a selected pin gets rule 5 only; an area under 120 pt either way defers the fit | 3.6 ("A framing holds", "What never moves the map") |
| CA3 | **Where the camera is worked out** | From the area MapKit itself reports as visible, so no inset is counted twice; the framing area is the larger, edge by edge, of the shell's insets and what MapKit leaves out, so the iPad inspector's measured overlap is the trailing inset | 3.7 |
| CA4 | **The fit** | Solved, not estimated: clustered at the zoom it ends on, measured on the real pictures, centred in the framing area, no more than about 24 pt of slack in the deciding dimension | 3.6 ("A fit is solved") |
| CA5 | **A stop cluster's label** | A member showing a symbol bridges a range: "4–9" with the bed; VoiceOver "Stops 4 to 9, with lodging". As wide as its label, never shortened; the clusterer reserves the widest label's footprint | 3.2, R5, section 9 |
| CA6 | **A leg that ends at a stop inside a cluster** | Its path's end is replaced by the cluster's coordinate, not added to | 3.3 point 7, 3.4, R6 |
| CA7 | **The Apple Maps mark** | MapKit pads its ink 8 pt inside the margin on all three measured runtimes, so the margin is 96 on Home and 196 in Go for a visible gap of 10 (the Go figure is stale since the tray is its measured height: 216.4 in REVIEW-5's shot, a clear gap of 9.7 pt, 10.0 edge to edge; 3.7, R10-11). Closes O-a | 3.7, O-a |
| CA8 | **A fit's breathing room** | **A fit's room is the framing area inset by 40 pt**; the pan rules keep 8 pt. Two results fitted to 8 pt sit in opposite corners of the map, one beside the controls and one on the Maps mark | 3.6 ("A fit is solved") |
| CA9 | **Commands issued before the map is ready** (worker V, commits 059e725a and 3e1ab1bd, merged as a706319e) | A command a shell issues before the map has a size or insets survives the map's first layout and the insets' arrival, in either order. The map's first-layout settle is not a user's move: a settle counts as the user's only once the map is ready and after the first settle it ever reported, so it no longer ends Go's following or a held framing. Rule 5's reveal is skipped while a fit that shows the selected pin is held, or was issued since the map became ready and the map has not settled since: the framing is applied again to the new area instead. After a settle, rule 5 works as before. **As built this covers the launch case only** (REVIEW-5, R5-M1): after the map's first settle a later fit on its way is still replaced by the pan. R10-6 makes the rule hold for every fit on its way, at any time; not yet built The shells' 20 ms wait loops are gone | 3.6 ("A framing holds", "Before the map is ready") |
| CA10 | **The iPad's inspector inset** (V's measurement) | The inspector overlays the full-bleed map; the shell passes the part the inspector covers as the trailing inset, 400 pt on the 13-inch iPad at 1032 pt, sidebar hidden or shown; the system's safe area carries that width only while the sidebar is hidden | 3.7 |

### Not to ship as built

1. **Built since 681f3dfb** (Y): CA8, fits leave 40 pt and the pan rules 8 (3.6).
2. The search's identity: the session infers "another search" from the pins, because the shells call `searchSubmitted()` for every change of the result set with nothing better; a new query whose results contain the whole previous set is not framed after a gesture. The shells pass the search's identity (the query or its generation) with `searchSubmitted`, and the inference goes (MAP-PERF.md, "Open"). Worker V2, the second shell pass (BUILD-PLAN phase 1, wave D).

### Open, to be judged on the running app

| # | Question | As built | What decides it |
|---|---|---|---|
| O-l | **The iPad inspector in landscape and at 1376 pt** | Measured only on the 13-inch iPad, iOS 26.5, 1032 pt wide, portrait: the trailing inset is the inspector's 400 pt overlap | A measurement of the landscape and 1376 pt layouts, sidebar hidden and shown |
| O-k | **Go and a dragged sheet** | With the next stop selected, raising the sheet from small to medium applies rule 5 (the stop uncovered), not the framing again, so you (the puck) could go under the sheet | A shot of the drag, on an unlocked Mac |

### Frames not redrawn

No frame draws a camera's fit to the point (the frames show the map's content where the sample's coordinates put it), a stop cluster with a bridged range, or the mark's gap at more than the 10 pt 3.7 already gave.

---

## Changes after the road-trip frames were read

21 December 2026. The lead read frames 01, 02, 15 and 16 against the owner's two complaints, "UI hard to read for each day" and "The hierarchy of information and controls is not defined well.", and ruled four changes. Each is corrected in place in the sections named. Where an earlier ruling says otherwise, this section is the newer one and overrides it.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R7-1 | **The search prompt is "Search or plan a trip"**: one string at every detent, in the iPad and Mac sidebars and in Go's search row, never shortened | Frame 01 had to shorten RP4's "Search places, or plan a trip" to "Search places, or plan a…" in the small detent's pill; a shortened prompt on the first screen is not acceptable | RP4's prompt | 2.1 (top row); RP4's row; round 6's "Frames redrawn"; DESIGN-STANDARDS 1.11; BUILD-PLAN phase 2 X |
| R7-2 | **A gas price's source is named once**, at the highest level where one source covers every fuel figure beneath it. A drive row's fuel line is always exactly "2.8 gal · $8.67 at $3.098". One source for the trip: the Costs bar names it and no Day pane or drive row repeats it. Sources differ between days: the Costs bar reads "Gas prices  2 sources" (it opens Summary) and each Day pane with one source names it. Sources differ inside a day: that Day pane reads "Gas prices  2 sources" and each of its drive rows names its own source on the line under its fuel line. Summary's Vehicle and Price block always lists every source with the legs it prices; its Day panes follow the Day pane rule. "latest available", the grade note and "Finding the regional price…" attach wherever the source is named | Frame 15 printed "EIA Rocky Mountain average, week of Jun 7" five times on one screen | RP32's "every fuel figure names its source and date where it is shown"; round 6's Costs bar list "Your price on 3 legs · Libby, entered Jun 11, on 2 legs" and its Day pane line naming an unpriced leg | 6.6 ("Where the source is named"), 2.5 (Costs bar, Day pane, acceptance 11 and 13), 2.12 (Vehicle and Price, Days, By Leg), 4.4 (Drive, VoiceOver), 6.1, 6.2, 7.1 (Go's Fuel keeps its source: it is the one fuel figure on its screen), O39, RP32's row; BUILD-PLAN J, TC4 |
| R7-3 | **One instant, one row.** (a) A stop with no fixed time has no row for its arrival: its module's "about" time is the arrival, the day's last stop included. (b) A stop with no time spent at it has no Leave row when the leg after it is timed forward: the next Drive row follows its module. (c) Leave rows and their captions ("Day start", "Latest time to leave", "No fixed arrival") are otherwise unchanged. The arrive-type row that remains is the Park row, with its margin, before a bound stop or a stop timed backward (D3). The day's last arrival is the Day pane's "Arrive about" pair, not a row | Frame 15 showed Libby's arrival twice and Sandpoint's instant three times. Sandpoint has no stop length in the fixture (`"dwellMin": 0`), so (b) applies to it. The lead's first wording kept an Arrive row "as the day's last arrival"; it meant the Day pane's pair, and this row supersedes that wording | 4.4's Park row "Into a flexible stop timed forward: 'Arrive about' and no margin"; 2.5 acceptance 3's "No fixed arrival · arrive about 5:19 PM" | 4.4 (One instant, one row; Leave, Drive, Park, the flexible stop row), 2.5 acceptance 3, 6.4, SAMPLE-DATA section 6; BUILD-PLAN phase 2 B (`TripTimeline.swift`, `TripView.swift`) and X (`TimelineRows.swift`) |
| R7-4 | **Every stop's plate shows its number**, on the timeline as on the map, whatever its kind; only the lodging (a bed) and the start place (a house) show a symbol, and a skipped stop keeps its hollow ring with no number. The kind's symbol leads the name in the module | Frame 15 drew Sandpoint, a waypoint, with its symbol where Libby showed its number. That came from 4.4's "plate with a bed, or the waypoint's symbol", which contradicted 3.2 (the map's trip-stop pin numbers every stop but the lodging and the start place) and R5 (a cluster names stops by number). Resolved in favour of 3.2 | 4.4's lodging-or-waypoint plate rows | 4.4 (Stop; fixed-time and flexible lodging or waypoint rows); frame 15; BUILD-PLAN phase 2 B (`TripView.swift`, today `.waypoint` draws `mappin`) and X (the kit's plate) |
| A17 | **A sub-region step in order 3** (the trip-costs team's A17, accepted 21 Dec): state, else the sub-region EIA publishes (New England, Central Atlantic, Lower Atlantic; West Coast less California), else PADD region, else the U.S.; the chain built per product and grade from the series EIA publishes; the area named on screen by EIA's own series name; a step with no parsed figure this week falls to the next, and the screen names the area used, never another grade or product | The West Coast (PADD 5) average includes California, which overprices an Oregon or Nevada leg; EIA publishes the figure without California in the same file. Montana, Idaho and Washington legs are unaffected: no sample figure or frame changes | RP32's three-step order (state, PADD, U.S.) | 6.6 (order 3, the region, the area chain). 1.7, 2.13, 4.4, 7.1 and O39 name "the regional average" without its steps and stand |
| G8 | **Three new data kinds.** Each registration (the EPA catalogue, EIA prices, the Census state outlines) adds one `DataKind` case at the end, listed in Settings ▸ Sources & Credits: `.vehicleEconomy` "Vehicle fuel economy", `.fuelPrice` "Fuel prices", `.stateBoundaries` "State boundaries". The EIA registration also adds `.fuelPrice` to the set that makes a source switchable (R9-1) | Granted to the trip-costs team (BUILD-PLAN G8); a kind of their own keeps each source's credit and its listing apart | Change 4's "if a new `DataKind` case breaks an exhaustive switch, an existing kind is used" | 6.6, 2.14, Change 4's row; BUILD-PLAN G7, G8, TC5, rule 4's table |

**The mixed-price state** (R7-2), drawn once so a builder sees it: SAMPLE-DATA section 6 and frame 20. It is case C's figures of the trip-costs PLAN 2.13.4 with case A's source for legs 1 to 3: no trip price, legs 1 to 3 on the seeded EIA week of Jun 7 at $3.098, Libby's own $3.199 entered Jun 11 pricing legs 4 and 5. Leg cents 1,704, 558, 867, 1,056 and 736; Day 1 $22.62; Day 2 $26.59; fuel $49.21; with lodging $189.00 the total is $238.21. `-IterSeedTrip montana` seeds case A; frame 20 is not the default sample state.

### Frames redrawn

01, 02 and 03 (R7-1: the prompt whole; frame 01's pill shows "Search or plan a trip" with room before the microphone). 10 and 17 (R7-1: the Mac sidebar's field). 15 (R7-2: the Costs bar is the one place that names the EIA week, once on the screen; R7-3: no Arrive rows, no Leave row after Sandpoint; R7-4: Sandpoint's plate reads 4). 16 and 17 (R7-2: the Day panes have no gas line; the Vehicle and Price block keeps "EIA Rocky Mountain average · $3.098 · week of Jun 7 · legs 1–5"). Frames 06, 10 and 11 draw Thursday, whose stops are all bound: R7-3 and R7-4 change nothing in them. Every other frame is byte-identical.

### Frames drawn

20, the mixed-price state (Montana, Sun Jun 13, on two screens as frame 15): the Costs bar Fuel "$49.21", Total "$238.21", "Gas prices  2 sources"; Day 2's pane Fuel "$26.59", Day total "$26.59", "Gas prices  2 sources"; the drive from the lodge "2.8 gal · $8.67 at $3.098" over the EIA week, the drives from Libby "3.3 gal · $10.56 at $3.199" and "2.3 gal · $7.36 at $3.199", each over "Libby, entered Jun 11".

---

## Changes after the adapter was written

21 December 2026. The trip-costs team, writing the adapter that prices a trip's nights and legs, asked five questions (their A18), and on 22 December four more about the EIA source (their A19; rows R9-1 to R9-4, and R9-5, the lead's ruling on when a figure is marked "latest available"), then E25 as the trip-costs team built it (R9-6 to R9-9). The lead answered on 21 December; three answers change this spec and two confirm it. Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R8-1 | **Every day has a night**, the last day included. The last day's night is in the trip when a stay covers it (a lodging stop on the last day, or an earlier stay whose nights reach it); it is then in the Lodging sum, the nights count and the unpriced count, and the last day's pane shows its Lodging figure. With no stay on the last day's night the pane reads "–" and nothing is flagged. **A night with no stay** (a night before the last day that no stay covers) is the one condition for "No place to stay" anywhere, stated once in 2.5 ("Nights"); on the last day with no stay the Next Trip card's night line and Go's Tonight are absent. The Days pair: nights = days − 1, plus 1 when a stay covers the last day's night | A price he typed for a lodging stop he placed inside the trip must never count for nothing; ending a trip at home is the normal case, so the last night is never flagged | X1's "the calendar's nights (days − 1)"; 2.5's Day pane "'–' with no stay and on the last day"; 4.4's Overnight link "when the day ends with no lodging stop", which also fired on the second night of a 2-night stay | 2.5 (Nights; the Days pair, the Costs bar's Lodging caption, the Day pane's Lodging and flag, acceptance 10, 11 and 16), E7, 2.1 (the card's second line), 2.4 (Stay), 4.4 (Overnight), 7.1 (Tonight), X1; SAMPLE-DATA sections 4 and 6 |
| R8-2 | **A stay that runs past the trip.** Its nights after the trip's last counted night belong to no day and are in no total (not the Lodging sum, the nights count or the unpriced count). Summary's row for it says, in secondary text, "2 of 3 nights in this trip", and its figure is the amount counted. A stay's total splits into per-night cents with the remainder one cent each to the earliest nights, so when every night is inside the trip the shares sum to the typed total exactly ($500.00 over 3 nights: $166.67, $166.67, $166.66). Go's Tonight shows the booking as typed (its nights when more than one, the booking's total); the Day pane and Summary show the night's share and the nights counted. The two figures differ on purpose | The adapter must say what a trip counts when a booking runs past it; the booking's total is what he checks at the desk, the share is what the trip spends | Round 6's Day pane "the remainder on the first night" (written by the spec, not ruled), which differs when the remainder is 2 cents or more | 2.5 (Nights), 2.12 (Lodging; the worked example; acceptance 5), 2.4 (Stay), 7.1 (Tonight) |
| R8-3 | **The 35-day limit is counted in whole UTC days**: a regional average is "usable through the 35th UTC day after its week's date (day 35 used, day 36 not)". The sample's week of Mon, Jun 7, 2027: used until Tue, Jul 13, 2027, 00:00 UTC (Mon, Jul 12, 6:00 PM MDT); the last second used is Unix 1,815,436,799 and the first not used is Unix 1,815,436,800 (= 21,012 days × 86,400 s, 2027-07-13T00:00:00Z), the instants the trip-costs tests pin | A figure dated in UTC is aged in UTC | Nothing overridden: round 6's "usable through Mon, Jul 12, 2027, and from Jul 13" was right once read in UTC, and this row makes it precise (those are UTC dates; in Denver the figure stops at 6:00 PM on Jul 12) | 6.6 (the source), SAMPLE-DATA section 6; BUILD-PLAN TC6 |
| R8-4 | **Summary's source rows, one two-line form on every platform**, each with its date: "Your price · $3.098" over "entered Jun 11 · legs 1–3"; "Libby · $3.199" over "entered Jun 11 · legs 4–5"; "EIA Rocky Mountain average · $3.098" over "week of Jun 7 · legs 1–5". Every named source carries its date | A18's point 4: a missing date was an omission, not a rule; the Mac drew one line and the iPhone two | 2.12's single-line rows of rounds 6 and 7 | 2.12 (Vehicle and Price; acceptance 2), 6.6 (Summary); SAMPLE-DATA section 6; frame 17 |
| R9-1 | **EIA is switchable** in Settings ▸ Sources & Credits, on by default, as the conditions sources are (its kind joins the conditions kinds that carry a switch). Corrected the same day: the first wording, "every source that makes a network request can be turned off in that one place", is withdrawn; the switches are what 2.8 lists, as the code has them, and this spec adds none but EIA's. It sends no location (the whole national file is fetched). Off means off: no request, kept figures not used; a leg takes order 4 unless he typed a price; the regional rows read their off state; nothing names a regional source. The switch applies the next time Iter opens, and its row says so in the words the other conditions sources use. The EPA catalogue and the state outlines are bundled and have no switch | Every network source answers to the owner in one place; the live container is built at launch | Nothing: 2.12 and 2.13 already drew the off state | 6.6, 2.8 (Settings), 1.5 (Mac Settings), 2.13; BUILD-PLAN G8 (one more line in `SettingsModel.swift`'s set of switchable kinds) |
| R9-2 | **The fetch rules.** (a) Current for 7 days counted from the figure's week (its Monday, UTC), not from the fetch; (b) a request that reaches EIA and brings no newer week counts as a failure: at most one request per 6 hours between a Monday and EIA's publication; (c) an attempt that never reached a server starts a 60-second wait, not the 6 hours; (d) a server reached and failing, a timeout after connecting, an unusable or over-cap body: the 6 hours; (e) one attempt is one request, no automatic retry. With R9-5 and R8-3 they make one timeline, written out for the sample's week | An offline phone that re-costs on every keystroke must not make a request each time, nor wait 6 hours once back online | 6.6's "cached 7 days; one retry per 6 hours after a failure" | 6.6 (Fetching, Age, the timeline; order 3's source text) |
| R9-3 | **A response size cap in the engine**: `RequestPolicy.maxBodyBytes` (nil = no cap), honoured by `SourceHTTP` and `URLSessionTransport`; the transfer is cancelled at the cap, an over-cap body is an error, nothing over the cap is kept in the session memo. EIA's descriptor: 128 KiB, and no retries; the provider's own check stays as a second one | The bound belongs to the transport, so no provider can download an unbounded body | Nothing | 1.6 (E26), 6.6; BUILD-PLAN rows E1 (may be built from now, phase 1 wave D or wave 2R) and, for the descriptor's two values, TC5 (G8) |
| R9-4 | **The wiring**: `EIAFuelPriceProvider(http:cache:)` is built in `IterFeatures/App/AppContainer+Live.swift`, with the `http` and the persistent cache built there; the sample container gets no provider and passes the seeded average (R11; BUILD-PLAN E2). After R9-3 (E1) and the EIA registration, so the provider never runs in the app without the cap; E2's test pins the descriptor's two values | One owner for the live container; the sample never fetches | Nothing | BUILD-PLAN wave 2R row E2 |
| R9-5 | **"Latest available" from day 10** of the figure's week (whole UTC days, day 0 its Monday) when no newer week has loaded; the figure stays usable through day 35 (R8-3). Ruled by the lead on 22 December, adopting the trip-costs team's rule (`lateFrom`) | Under R9-2 (b) a Monday request made before EIA publishes counts as a failure, so "latest available once a newer week has failed to load" would mark the newest published week on the day the next one is due | 6.6's "once a newer week has failed to load" and order 3's "after a failed fetch" | 6.6 (Age, the timeline, order 3) |
| R9-6 | **E25 as built** (the trip-costs team's commit c318d14b, on `rebuild` at 37776c6f): `DaySettings` (`start`, `startOverrides`, `drivingLimitMinutes`, `latestArrival`; `.none` is the schedule exactly as before), `DayFlag` (`beforeDayStart`, `noRest`, `overDrivingLimit`, `pastLatestArrival`), `StopSchedule.dayStart`, `TripSchedule.dayFlags`. The 8:00 AM default is the caller's (BuildModel, wave 2R), not the scheduler's | Defaulted parameters change no caller and move nothing the app shows today | E25's "`dayStartMinutes`, default 8:00 AM" inside the scheduler | 1.6 (E25), 4.4 (Leave: "Day start") |
| R9-7 | **Flags by cause** (accepted 22 December). A flexible opening run that would fit forward from the day start but not from a later previous arrival raises `noRest` (the hotel reached at 9:00 AM, a stop due at 10:00 AM, "leave by 8:34 AM"); a run that does not fit even from the day start raises `beforeDayStart` when its leave-by is before the start; both when both hold. A bound opener (a sunrise stop) is never flagged or moved | Read literally, E25 (c) and (d) gave no flag for the 9:00 AM hotel and a wrong `beforeDayStart` when the run fits from the start | E25 (c), (d) | 1.6 (E25) |
| R9-8 | **The latest arrival** sees every arrival on that day's clock, a drive made the evening before included. A latest arrival after midnight cannot be expressed: Trip Settings offers times to 11:59 PM | One day's clock for the limit and the driving total alike; `LocalTime` is read on each day's own date | E25 (f) | 1.6 (E25), 2.13 |
| R9-9 | **Canyon Country's Friday with an 8:00 AM start is test-pinned**: leave Delicate Arch 8:00 AM, Fuel in Hanksville 10:06 AM, leave 10:26 AM, Goblin Valley's leave-by 3:28 PM with 5 h 2 min spare. The built sample shows the backward day until wave 2R passes the day settings | The figures are no longer a forecast of the spec's | Round 6's "about 10:06 AM, leave about 10:26 AM … confirmed then" (the hedge, not the screen's "about" of a forward-timed stop, 4.4) | 1.6 (E25), 2.5 acceptance 9, X11, SAMPLE-DATA section 4 |

A18's other two points confirm the spec as it stands at round 7: a stay that runs past the trip is counted as R8-2 says (point 1), and the several-sources line "Your price on 3 legs · Libby, entered Jun 11, on 2 legs" no longer exists (point 4): R7-2 replaced it with "Gas prices  2 sources", and the string survives only in R7-2's row of the closing section above.

### Open, to be judged on the running app

| # | Question | As built | What decides it |
|---|---|---|---|
| O-m | **A day that opens with a bound stop whose leave-by is before the day start** (a sunrise stop at 5:04 AM against an 8:00 AM start) | Unflagged: the day start governs flexible stops only (R9-7) | Whether a photo day should carry a flag once every trip has an 8:00 AM start; adding it is one condition (E25-NOTES) |
| O-n | **A short night before a bound opener** (the lodging reached at 3:00 AM, leave by 4:30 AM) | Unflagged | Whether it matters; a `minimumRestMinutes` setting would raise the existing `noRest` |

### The day flags' words (settled after REVIEW-5, R10-10)

| Flag | Day pane | Leave row |
|---|---|---|
| `noRest` | "No rest" (danger), with "Arrives 9:00 AM, after the 8:00 AM day start" (left when freed) or "Arrives 9:00 AM, after the 8:34 AM leave-by" (timed back); "Leaves" when the time is the previous stop's own departure; a time on another date takes 6.1's Time inside a day | "No rest" when the opener left when freed, after the day start; nothing more in the timed-back case |
| `beforeDayStart` | "Leaves before 8:00 AM" (warning; the setting's time) | "Leave by 5:40 AM, before your 8:00 AM day start" |
| `overDrivingLimit` | "Over 8 h of driving" (warning) | none |
| `pastLatestArrival` | "Arrives after 10:00 PM" (warning) | none |

### Frames redrawn

17 (R8-4: Summary's source row in the two-line form on the Mac). R9-1 to R9-4 change no frame. No sample figure moves under R8-1, R8-2 or R8-3 (SAMPLE-DATA section 6, "Nights"), so no other frame changes; every other frame is byte-identical. The worked example of 2.12 is not drawn: it is not a state of the sample.

---

## Rulings on REVIEW-5

22 December 2026. [REVIEW-5](REVIEW-5.md), an independent review of the code at a706319e (the camera merges, the shell consolidation and `MapSession`'s first layout), found 5 must-fix, 9 should-fix and 8 notes, and asked five questions. The lead ruled on them, and on the day flags' words left open in "Changes after the adapter was written". Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R10-1 | **One trip is open at a time**, on every platform. Opening another trip closes the open one first (its stops and inspector levels go with it; the sidebar's levels stay); opening the trip that is already open pops the inspector to its root and shows the inspector if hidden. The map, the window title, the inspector and Home's highlighted row all read the one open trip | R5-M4: trips stacked on the path, and the title, the map and the inspector named different trips; 1.4 says "the open trip", and R11 makes the trip the inspector's root | Nothing written; the built `showTrip` appends | 1.1 ("One open trip"), 1.4 |
| R10-2 | **Hide is not close**, on the Mac and the iPad alike. The inspector toggle (and from phase 3 ⌥⌘I, "Show Trip Inspector / Hide Trip Inspector") hides and shows; the trip stays open, on the path, on the map, in the title. The toggle stays in the window's top trailing controls whether the inspector shows or not; on iPad the trailing capsule keeps the toggle alone while the inspector is hidden, and Share and More travel with the inspector | R5-S9: the iPad's "Hide Inspector" closed the trip while the Mac's only hid it; one button, two rules | Nothing written; the built iPad toggle closes. Frames 10 and 11 agree (the Mac's toggle is in the toolbar; the iPad's is in the inspector's trailing group while it shows) | 1.3, 1.4, 2.10 (Trailing 3), section 8 |
| R10-3 | **Close on the trip's root page in an inspector** (Mac and iPad): the floating card's xmark control (2.4 chrome), the same size and tap target, where a pushed level shows Back. A pushed level (a stop, Summary, Garage) shows Back and no Close; the root shows Close and no Back; never both. Close removes the trip from the path, the map and the title, and the inspector closes. iPhone unchanged (the trip is a pushed level with Back). From phase 3 the Mac's File ▸ Close Trip, no key, enabled while a trip is open | R5-M4 and question 1: the Mac had no way to close a trip. R3's own reason: Close exists where there is no stack to go back in | R3's "Close exists only on the Mac's floating card" (now: on the floating card and on the trip's root page in an inspector); O30's "Close only on the Mac's floating card" | 2.5 (Bar), 2.4 chrome, R3, O30, O42 (new, for the owner), section 8 (File); frames 10 and 11; BUILD-PLAN phase 3 A |
| R10-4 | **On the Mac, while cards float, the floating card is one slot**: a second result, or any other push of a place from the sidebar, replaces it; Close returns to the list it was opened from. Stacked cards (iPhone, iPad sidebar, a docked Mac card) are unchanged | R5-M3: a second result pushed the first card into the sidebar and both showed the second place | Nothing | 1.4 (Place card), 2.4 chrome |
| R10-5 | **The field's clear button, or Esc, ends the search** whenever Results is anywhere in the sidebar's stack, a card over it included: the results, their pins and the card go together | R5-M5: on the Mac the clear button over a card left the search, its pins and the card | Nothing | 2.2 acceptance 5 |
| R10-6 | **A framing on its way is never replaced by rule 5's pan**: while a fit has been issued and the map has not settled on it, an inset change applies the fit again and rule 5's reveal waits for the fit's own settle, at any time in the session. **A change of the map's size** (a window resize, a rotation, Split View, Stage Manager) **is never the user's move**: the framing is applied again, and Go keeps following | R5-M1: after the map's first settle a fit on its way was still replaced by the pan, on the camera the fit was leaving; R5-M2: a resize was taken for a gesture | CA9's launch-only wording (corrected in place) | 3.6 (rule 5, "A framing holds"), CA9 |
| R10-7 | **Rule 1 runs once per window**, never again when the map view is re-made (the iPad crossing compact and regular width) | R5-S1: the camera jumped to the first-launch region on such a crossing | Nothing | 3.6 rule 1 |
| R10-8 | **A result that is the same place as a stop of the open trip draws only as the stop**, matched by name and coordinate when the ids differ, as for saved places. **"The union is centred"** in a fit means the ink: a selected pin's name counts at its own laid-out width, up to 160 pt, not at the reserved block | R5-S5: a result drew on its own stop under the catalogue's id; R5-S4: Go's content sat 29 pt right of centre | Nothing | 3.2, 3.6 ("A fit is solved") |
| R10-9 | **Shots and renders the owner will read** carry the sample's clock in the status bar, the sample's time zone (Mountain) and, for Go, the simulator's location set to the sample's "here", so the puck shows | REVIEW-5 notes 1 to 3: the status bars showed the host's clock, Results rows read "MST" under a Pacific simulator, and Go's puck was absent | Nothing | BUILD-PLAN T rows |
| R10-10 | **The day flags' words** (the lead's ruling of 00:22Z, completed here). A flag states the times that conflict, each taken from the schedule, and never a cause the flag does not guarantee. `overDrivingLimit` "Over 8 h of driving"; `pastLatestArrival` "Arrives after 10:00 PM"; `beforeDayStart` "Leaves before 8:00 AM" (the exact leave-by stays on the Leave row, "Leave by 5:40 AM, before your 8:00 AM day start"); `noRest` "No rest" with one line: "Arrives 9:00 AM, after the 8:00 AM day start" (left when freed) or "Arrives 9:00 AM, after the 8:34 AM leave-by" (timed back), "Leaves" when the time is the previous stop's own departure. A Leave row that left when freed, after the day start, is captioned "No rest", the sibling of "Day start". `beforeDayStart` is a **warning**; the pane lists dangers first, then the warnings in the order of the day; where both hold it reads No rest with its line, then Leaves before 8:00 AM. A time on another date inside a day's pane or timeline carries the short weekday measured from the pane's day (6.1, new row "Time inside a day"). Worked examples: "Leaves 11:10 PM Sat, after the 10:18 PM Sat leave-by" (the other team's sunrise case placed on Montana's dates, flagged day Sun, Jun 13) and "Arrives 12:30 AM, after the 11:50 PM Sat leave-by" (constructed; no test pins it). Every time is read from `StopSchedule` and the caller's `DaySettings` (the trip-costs team's FLAG-TEXT-INPUTS.md); no new field | R9-7's flags by cause needed words that do not claim a cause the flag does not guarantee | "Words to settle" (replaced by the settled table); the lead's first order "`beforeDayStart` first", withdrawn because it would have put a warning before a danger; 4.4's Leave row "When the day differs from the row above, the day word follows the time" (a day word relative to now, now the short weekday relative to the pane's day) | 2.5 (Flags), 4.4 (Leave), 6.1 (Time inside a day), 1.6 (E25), the settled table under "Changes after the adapter was written"; BUILD-PLAN B2, J |
| R10-11 | **The Apple Maps mark in Go**: the margin follows the tray's measured height (216.4 in REVIEW-5's shot), not "196 in Go"; the reviewer measured a clear gap of 9.7 pt (29 pixels at 3x) on Home and in Go, 10.0 pt edge to edge, which passes a 10 pt rule judged to the device pixel | REVIEW-5 note 4 | 3.7's "196 in Go", CA7, O-a | 3.7, CA7, O-a |
| R10-12 | **Goblin Valley's window is "Golden hour"**, as the sample data has it (session golden evening; `LightText` names it Golden hour) and SAMPLE-DATA section 4 and the Mac sidebar say; section 1's "Sunset" was the intent. Tunnel View had the same slip | REVIEW-5 note 8 | SAMPLE-DATA section 1's "Sunset" for both | SAMPLE-DATA section 1 |

### Not to ship as built

1. **R5-M1 and R10-6:** a fit on its way is replaced by rule 5's pan after the session's first settle. Not yet built; worker Z (BUILD-PLAN phase 1, wave D) after the legs branch merges.
2. **R5-M2 and R10-6:** a size change of the map is taken for the user's move, so the framing ends and Go stops following. Not yet built; worker Z.
3. **R5-M3, M4, M5 and R10-1 to R10-5, R10-7:** the floating card stacks, trips stack, the Mac cannot close a trip, the iPad's toggle closes, the clear button over a card keeps the search, rule 1 re-runs. Worker V2.

### Frames redrawn

10 and 11 (R10-3: Close at the leading edge of the trip's root page in the inspector, where a pushed level shows Back). 17 is a pushed level (Summary) and keeps Back with no Close; frame 15's phone trip is a pushed level with Back. No other frame changes.

---

## Round 11: what merged, and the rulings on the cost screens

22 December 2026. The trip-costs team asked fourteen questions about the cost screens before building them (their A20, WP5-6-BRIEF.md section H); the lead answered at 02:19Z. Since round 10, `rebuild` has gained four of that team's branches and the legs branch (681f3dfb). Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R11-1 | **V6 gains two fields and loses one**: `Trip.fuelGradeRaw` (nil = the vehicle's) and `Trip.transferTimingDefaultRaw` (nil = Morning Of); no `VehicleRecord.isOverridden` ("EPA 32" and Reset derive from `epaID`; after a catalogue update a revised rating shows the stored figure with Reset offered, never changed silently). `drivingLimitMinutes`: nil = 480, 0 = no limit, turned into a type at one place | A20 H3, H4, H5, H6 | 1.7's `isOverridden` | 1.7 |
| R11-2 | **Trip Settings**: Fuel grade is the trip's setting, defaulting to the vehicle's, and never edits the Garage; a typed price's grade is compared with the trip's effective grade. Drive into a new area is a trip-wide default, a day's own choice kept whenever it differs (B2 builds the semantics in wave 2R). Driving limit offers "No limit". Shown in reads "Miles"/"Kilometers" and "12-hour"/"24-hour" | A row in one trip's settings must not change what other trips on that vehicle cost; driving in the evening before is how a sunrise is shot | 2.13's vehicle-grade default with no trip field | 2.13, 6.6 (grade) |
| R11-3 | **Every money figure on screen is exact in cents and adds up with its neighbours; two decimals always.** No rounded per-night figure: a total that does not divide evenly reads "$500.00 for 3 nights", and each Day pane shows its own night's exact share. The over-budget amount is stated for the whole stay (the total less the budget times the nights) | A20 H11; he checks the arithmetic | 2.4's "$189.00 per night" as the only form and "Over your $200 budget by $12 a night" | 6.1 (Money), 2.4 (Stay, acceptance 11), 2.5, 2.12 |
| R11-4 | **Words**: the Vehicle row's Custom basis "27.5 mpg custom"; an unpriced lodging row "… · 1 night · no price" with Add Price; the electric formula foot (the team's sentence to come with its READY entry; a marked placeholder until then); "Vehicle data could not be read" with Enter Manually still offered; the Lodging caption absent with no stay; the Garage foot's date in 6.1's Date form; the empty Garage's symbol `car` | One word per thing; never silent | 2.12's "Price not entered" | 2.12, 2.14, 2.5, 2.13 |
| R11-5 | **The Next Trip card's night line and Go's Tonight show the booking as typed**, with "· 3 nights" when more than one, by one builder | A20 H14 | 2.1's stay with "its price when it has one" | 2.1, 7.1 |
| R11-6 | **The Costs bar is the kit's FactPairs**: `FactPairs.Fact` gains an optional caption and a caption that is an action (Choose Vehicle); no second pair component | Two pair grids that look alike drift apart by a point | Nothing | 4.6 (FactPairs); BUILD-PLAN G9 |
| R11-7 | **Light here has one derivation**: the place card's module 3, extracted into one function that the module and LightHere call; no mapping copy | RP7: two readings of the light can disagree | 4.6's "from the conditions model the place card uses", made exact | 4.6 (LightHere), 7.1; BUILD-PLAN G10 |
| R11-8 | **Merged from the trip-costs team**: cost inputs, per-leg prices, nights and texts (81965a63); the EPA catalogue, bundled and registered (4094b81c); the state outlines and the state for a coordinate, registered (76b54825); the EIA weekly fuel-price source, registered and switchable (79e96333), wired into no container yet, its `maxBodyBytes` waiting for E1. Proved in the test process on iOS 27.2 and 26.5 (IterCostsTests 161); reading the bundles inside a packaged app is unproven until the app links IterCosts. **Known limits of the state lookup**, accepted: within 2 km of a state's outline a Canadian or Mexican point takes that state; open water beyond 2 km and omitted islands get none (order 4). **A connection lost mid-transfer and an unreachable host take the 60-second wait** (ruled 01:51Z) | Each is the team's READY entry and the lead's merge note | 6.6 (c)'s "offline" alone | 6.6; BUILD-PLAN wave 2R proofs |
| R11-9 | **A straight-line estimate is labelled an estimate wherever Go shows it**; "typical" is only a leg that came from a route. The tray's three words: `Drive · live`, `Drive · typical`, `Drive · estimated`. The sample-data app's Go reads "Drive · estimated" until a route answers | Found by worker Y: without signal after a relaunch, Go called a straight-line guess a "Planned drive" | 7.1's basis list with no rule | 7.1 (Facts), 6.3 |
| R11-10 | **Worker Y merged (681f3dfb)**: drive legs from Apple Maps in memory only, old `*.legs` files and abandoned run state swept at launch, the finished run's snapshot with no drive; fits leave 40 pt of the framing area and a pan keeps 8. Measured on the phone at the small sheet: Results 60.0 / 278.7 / 116.7 / 282.9 pt from the free map's left / top / right / bottom (the right including the 72 pt control column); the Mac not shot. A fit's closest zoom is 1,100 m (`CameraFit.defaultMinimumSpanMeters`), about 1,476 m across on that phone (computed) | As built | "Not to ship as built" item 1 of the road-trip section and item 1 of the camera section; 3.6's "being built" | 1.7, 3.6, O41 |
| R11-11 | **Open for the owner: other Apple Maps-derived values kept outside memory** (O43): a saved place's locality (stored and exported), place names in recent searches, drive minutes and leave-by in notification text, leave-by and arrival in the Live Activity, the last live ETA in the active run's state. Each needs a reading of the terms | Found by Y and not changed | Nothing | 1.7, O38, O43 |
| R11-12 | **Start Trip on the Mac**: DESIGN disagreed with itself (2.5 said "on iOS"; 1.5's Mac row puts Start Trip in the trip header, and L10 runs Go on the Mac's map). It shows on every platform when the first day is today or tomorrow, and Trip Settings then moves to the readiness row there too | Frame 10 drew none while frame 11 did | 2.5's "on iOS" | 2.5 (Header); frame 10 |

### Not to ship as built

1. A whole-bundle `IterScreensTests` run fails three old-screen references (`FindSnapshotTests.placeCard` light and dark, `placeCardOwnSpot` dark) on untouched trees and passes when they run alone. Being diagnosed on `redesign-snapflake`. No one records over them.
2. The electric vehicle's formula foot (2.12) waits for the trip-costs team's sentence.

### Frames redrawn

10 (R11-12: Start Trip on the Mac's trip header, the sample trip starting tomorrow; Trip Settings at the start of the readiness row). The Go frames (07, 08) draw `GoSample.leaveSoon`, a live leg, and keep "Drive · live": the estimate rule (R11-9) changes no printed word in any frame. No other frame changes.

---

## Round 12: the cost screens' rulings, three new settings, and what merged

22 December 2026. The trip-costs team asked six more questions while building the cost screens (their A21 to A26) and handed over two packages (READY entries of 03:44Z and 04:19Z); the lead answered each between 02:55Z and 04:48Z and accepted every choice they made where this spec was silent. Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R12-1 | **Three new trip settings** (their A22; the lead's scope decision, the owner's to veto, O44). **Avoid tolls, avoid highways**: `Trip.avoidTolls`, `Trip.avoidHighways` (`Bool`, false); Trip Settings' section Route under Each day, with its foot; the routing half is the lead's in wave 2R, and the rows are not placed in the live app before it is on `rebuild`. **Fuel range check**: `Trip.fuelReservePercent` (`Int?`, nil = no check), Off or 0 to 50% in steps of 5, 15% when first turned on; the arithmetic in 6.7; a warning on the Day pane after "Over 8 h of driving": "No fuel stop for 312.4 mi · range about 290 mi". **Travellers and a per-person line**: refused for now, no field. And `FactPairs` can be tapped (`onTap`, `Fact.isTappable`), with every label and every value of a mixed row on one line (their A21, A23) | The first two change the route he drives and so every figure; the range is the warning that matters on these roads; a per-person share cannot be shown exact to the cent | Nothing | 1.7, 2.13 (Route, Fuel range check), 6.7 (new), 2.5 (Flags), 4.6 (FactPairs), O44 |
| R12-2 | **The Costs bar's foot is one full-width row, "Summary" with a trailing chevron**, in every state: the marked way into Summary; the pairs and the header's Days are shortcuts (their A25) | "What control is hidden under which button": a tappable pair is not a visible control | Nothing | 2.5 (Costs bar); frames 06, 10, 11, 15, 20 |
| R12-3 | **Add Price on a drive's fuel line**: borderless, tinted, in the line's `footnote`, beside "no price", its target taken by padding; the line stays one line; it focuses the Costs bar's Your price field. A leg whose regional price is being fetched reads "5.5 gal · –" with no Add Price | Their A25 and READY 04:19Z | 4.4's "an **Add Price** button" | 4.4 (Drive) |
| R12-4 | **Typing a price over the averages is said where he types**: while the Your price field has focus and at least one leg is on a regional average, "Replaces the regional average on 4 legs" ("on 1 leg") | A typed price outranks the average (6.6 order 2), so Add Price for one leg reprices every leg the average was pricing | Nothing | 6.6, 2.5 (Costs bar) |
| R12-5 | **Choices of the trip-costs team where this spec was silent, accepted**: with no vehicle a day's Total is its Lodging; Go and Home describe the booking (the later one when two share a night); nothing gas-shaped for an electric vehicle; a stop's stored road role yields to its kind; no "drive estimated" after Go's fuel line; changing the trip's vehicle clears the trip's own grade in the same undo step; the grade row offers only grades valid for the vehicle's kind; number fields refuse extra decimals and ambiguous grouping ("189,50" in en_US) and read digits of any script; the vehicle bounds (mpg 1 to 200, kWh per 100 mi 1.0 to 200.0, range 1 to 1,000 mi, tank 1.0 to 200.0 gal); "30.0 mpg custom" with one decimal always; an emptied price field clears that price; a stored driving limit outside 60 to 960 in steps of 30 reads as not set; the undo names; the over-budget line for more than one night, "Over your $200.00 a night budget by $36.00 for 3 nights"; the electric formula foot | Each is the behaviour they built and proved | 2.12's placeholder for the electric foot; 2.4's over-budget line without "for 3 nights" | 2.5, 2.4, 2.12, 2.13, 2.14, 4.4, 4.6, 7.1, 1.7, section 8 (Edit) |
| R12-6 | **A form is a sheet unless it is opened from inside a sheet; then it is pushed on that sheet's stack** (iOS Settings ▸ Garage; Trip Settings' vehicle chooser on both platforms; from the Mac's Settings window, a window sheet). Leaving a form with unsaved figures asks "Discard Changes?" with "Discard Changes" and "Keep Editing": the app's one confirmation for unsaved figures. A tap on a Garage row edits it; in the chooser a tap chooses; a vehicle added from the chooser becomes the draft's; Add Vehicle opens the EPA picker first | Their A24 and A26; one body, two hosts | Nothing (no other place in this spec described leaving an edited form) | 2.8, 2.13, 2.14 |
| R12-7 | **Trip Settings' Start place**: the trip's and the library's places, in one order (grant G11: one static function in `BuildModel+Edits.swift` that both models call); "Current Location" and "Search…" when the host supplies them; a start made from the current location stores his coordinates and no geocoder name | Their A26; the Apple Maps data rule (1.7) | 2.13's "saved places, Current Location, Search…" as fixed rows | 2.13, 1.7 |
| R12-8 | **A gas price is spoken one way**: label "Gas price", value "3 dollars 9.8 cents per gallon"; an empty field "none entered, per gallon"; an unpriced leg "no price"; a dash "no data" | It was spoken three ways (section 9's Costs bar, 4.4's drive and 4.6's field) | Section 9's "3.098 dollars a gallon" and "3 dollars 9 point 8 cents", 4.4's "a gallon" | Section 9, 4.4, 4.6 |
| R12-9 | **The sample vehicle is the catalogue's real name, "2023 Toyota Camry LE/SE"** | It is what the EPA picker shows | "2023 Toyota Camry" | 2.12, 2.14, SAMPLE-DATA section 6; frames 16 to 19 |
| R12-10 | **Merged from the trip-costs team**: the cost foundation (TC3-0, 5f5e6c4f: `CostsStoring` with `InMemoryCostsStore`, whose `makeCostsStore()` is nil for every live container, so no live screen can show a cost before V6; the apps link IterCosts since this commit) and the trip cost model with Go's and Home's lines (TC3a, TC3d, 48f20bc0). No cost screen exists yet | As built | Nothing | 1.6; BUILD-PLAN TC3, B2, J, E2 |
| R12-11 | **Tests**: a reference never contains a live MapKit view. The three old place-card failures needed the whole bundle **and** a sleeping display (MapKit had not drawn its live satellite picture); fixed on `rebuild` (cb3c652a) by leaving MapKit's picture out of those two tests' comparison. Two Find references are stale yet pass under the 0.5% tolerance (17:09 where the app renders 18:09), so the tolerance is being measured | The snapshot diagnosis (branch `redesign-snapflake`) | BUILD-PLAN's known-failures note of round 11 | BUILD-PLAN (known failures, test rules) |

Ideas for the owner, not built and with no field: travellers and a per-person cost line (R12-1).

### Open, for the owner

| # | He chooses between |
|---|---|
| O44 | Keeping or vetoing the three new trip settings (avoid tolls, avoid highways, the fuel range check), and whether to ask for the refused per-person line |
| O45 | Stripping the "Co-Authored-By: Claude" trailer from the 98 unpushed commits on `rebuild` that carry it, in one pass with trees unchanged, before `main` is fast-forwarded, or leaving them as `main`'s pushed history already is |

### Frames redrawn

06, 10, 11, 15 and 20 (R12-2: the Costs bar's Summary row at its foot, between the bar and the readiness row; everything under it moves down 44 pt on a phone, 28 on the Mac, and frame 15's first screen still holds the header, the bar, the day strip, the Day pane and the day's first drive and stop). 16, 17, 18 and 19 (R12-9: "2023 Toyota Camry LE/SE"; on the phone's Summary the name sits over the basis, 2.12). 18 also gives the Garage foot's date in 6.1's Date form, "Fri, Nov 20, 2026" (R11-4). Frame 16 has no Costs bar.

### Frames to draw

Trip Settings' Route section and the Fuel range check row (frame 19 shows the Trip and Each day sections and the vehicle rows; the new rows go under them); a Day pane with the fuel range warning; the Your price field focused with its "Replaces the regional average on 5 legs" caption.

---

## Round 13

22 December 2026. The trip-costs team's asks A27 (how its views' interactive behaviour is proved; a duration over 48 hours) and A28 (running only named suites on the simulator; module 7's columns; a reading of 6.7) were answered at 05:00Z and 05:05Z, a terms reading of the Apple Maps data Iter keeps (TERMS-O43.md) landed at 05:08Z, and an independent read of the merged cost code ([REVIEW-6](REVIEW-6.md)) at 05:10Z, with the lead's rulings on it (R13-8 to R13-11). What merged since round 12: only round 12 itself (bc6a53b6). Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R13-1 | **A sum of driving time** (a day's, a trip's) stays in hours and minutes at any size, "52 h 10 min", spoken "52 hours 10 minutes", never days; a countdown to a start keeps its own form | A driving total is not elapsed time; "2 d 4 h" reads as if it were | 6.1's "days above 48 h" for driving sums | 6.1 (Duration; new row Driving total) |
| R13-2 | **The fuel range check compares a stretch with the range as shown**, the rounded-down whole mile: against 429.76 mi shown "about 429 mi", 429.0 raises nothing, 429.5 and 429.8 warn. The warning carries both figures, the stretch and the range, as 2.5's words already do ("No fuel stop for 312.4 mi · range about 290 mi"; no change) | It never under-warns, and no stretch longer than a range he has been shown passes in silence | Nothing (6.7 read either way) | 6.7 |
| R13-3 | **The caption under Your price** is drawn only while the field has focus, nothing reserved at rest; the growth uses the kit's standard animation and none under Reduce Motion; while focused the caption is the field's spoken hint | A reserved blank line is clutter at rest; a VoiceOver user gets the same sentence | Nothing | 2.5 (Costs bar), 4.6 (InlineValueField) |
| R13-4 | **Two grants to the trip-costs team**: G12 (module 7's next-four-hours columns into one `internal` function both module 7 and `LightHereView`'s Go form call) and G13 (`scripts/test-ios-package.sh` and its TESTING.md line: running only named Swift Testing suites on the simulator), with the conditions of the 05:05Z entry | One reading of the hours (RP7); no committed command ran only some suites on the simulator | Nothing | BUILD-PLAN (Two teams, grants) |
| R13-5 | **The iOS reference convention and the whole-target refusal**: an iOS reference is the Mac name with `-ios` before `.png`, in the Mac sibling's folder, recorded and compared on iOS 27.2 only; a missing reference is a failure, never a recording; a reference suite is never conditional on its reference existing; `IterScreensTests` is never run whole on the simulator, because the old helper records a missing reference with no variable set | Only 58 old-screen references have an `-ios` file, so a whole run would write new references into the repository | Nothing | BUILD-PLAN rule 12, known failures |
| R13-6 | **How interactive behaviour is proved**: each trip-costs view package says "Unproven until a run"; one HAND-CHECKS.md arrives with its last view package, each item one screen, one launch state, one action and one result with its exact words, marked S (a hosted test can assert it) or P (a person must); S items become hosted tests by B2, J and T at placement; P items go on the list for the owner's showing; T first proves with a sentinel test whether a hosted test can read a first responder and an accessibility label. The trip-costs team makes no test host of its own | A package test on this Mac cannot read an offscreen accessibility tree; the app hosts are the lead's | Nothing | BUILD-PLAN (wave 2R, TC4, B2, J, T) |
| R13-7 | **O43, widened** from the terms reading (below), with the lead's calls: item 6 ruled (at launch with no active run, write the idle snapshot over the widget file); items 1, 5, 7 and 8 wait for the owner; items 2, 3 and 4 need no change, with one forward rule for item 2 (a recent search records the words he typed, never a completion's title) | TERMS-O43.md | Nothing (1.7's rule is not rewritten) | 1.7 (pointer), 2.3 and E5 (item 2's rule), section 11 (O43), BUILD-PLAN row R (item 6) |
| R13-8 | **Summary's formula foot names the tenth-of-a-gallon step** (R6-M1, a must-fix on the spec). Gas: "Fuel = each leg's gallons × that leg's price, rounded to the cent. Gallons = the leg's distance ÷ 32 mpg, rounded to a tenth. Days and the trip add the rounded legs; a leg with no price makes its day's and the trip's fuel '–'." Electric: the same shape with kWh, "kWh = the leg's distance × 25.5 kWh/100 mi, rounded to a tenth" | Followed as written, the old foot gave $16.94 for Montana's first leg where the row shows $17.04; the figures were right, the words wrong | 2.12's foot (gas and electric) and 6.2's Fuel cost row: "each leg's distance ÷ 32 mpg × that leg's price, rounded to the cent per leg" | 2.12 (Foot), 6.2 (Fuel cost); SAMPLE-DATA section 6 (the leg vector); frames 16 and 17 |
| R13-9 | **The EIA fetch rules, corrected** (R6-S3, S2, S4, N1, N2): any timeout, before or after a connection, is the 60-second wait; a cancelled request leaves no wait; the 6-hour wait is for an answer that arrived and was unusable (an HTTP error status, a body over the cap, a body that does not parse); one log line per failure kind and file, with no location; an open trip re-asks a grade whose last answer was empty on its next recompute, a call that joined another grade's attempt not counted as answered; a newer week is due **at** Monday 00:00:00 UTC; the fetch-time recency check uses the use-time whole-UTC-day rule through the end of day 35 | The transport throws one timeout whether or not it connected; a trip opened without signal must recover without being closed and reopened | 6.6 (d)'s "timed out after connecting" (and its placement of such a timeout in the 6-hour wait) | 6.6 (Fetching (a), (c), (d), the paragraph after (e)) |
| R13-10 | **Three small rules from the review** (R6-N3, N7, N4): the Lodging caption's two numbers are one unit, nights, and a night is unpriced when any stay covering it has no price, so "unpriced" never exceeds "nights"; an emptied price field clears that price in the model, not in each view; the cost inputs order a trip's stops by day and position as the scheduler does | Each is where the code could drift from the screen | Nothing | 2.5 (Costs bar), 4.6 (InlineValueField), 1.6 (`IterCosts`) |
| R13-11 | **The EIA switch shows before it controls anything** (R6-N6): it is listed in Settings ▸ Sources & Credits since its registration, and controls nothing until E2 wires the source. E2 lands before any showing to the owner, or the row is hidden for that showing | A switch that changes nothing is a lie on screen (as for the Route rows, R12-1) | Nothing | BUILD-PLAN E2 |

### O43, widened (open for the owner)

From TERMS-O43.md (the scout's reading of Apple's agreements, quoted live on 22 December at about 04:55 UTC; the scout's words, not legal advice). **The finding, plainly:** a place he saves, or adds as a stop, from Apple search keeps Apple's name, coordinate, time zone and category for good, in the store, in `.iter` exports and in the widget file; Apple names coordinates and points of interest as Map Data, documents only a Place ID as storable, and gives "a user's favorite place list" as a list of Place IDs. The scout found no text that turns a value into the user's own data because he saved it; its confidence that the present behaviour is outside the text: **likely**.

| # | What is kept, and where | Verdict (the scout's confidence) | Smallest change that complies | The lead's call |
|---|---|---|---|---|
| 1 | A saved place's locality in the store, exports and AirDrop; for a dropped pin, the reverse geocoder's address, and its name too | The dropped pin's address does not comply (sure); its name likewise (likely); the other paths are fine | For a dropped pin, store the two-letter state from the bundled outlines (or nothing) as the locality and "Dropped Pin" as the name until he types one; show Apple's name and address live on the card only | Waits for the owner |
| 2 | Recent searches in UserDefaults (ten, device only) | Complies now (sure): only his typed text in the live app | When the MapKit completer lands, record his typed text, never a completion's title | No change now; the forward rule is in 2.3 and E5 |
| 3 | Drive minutes and leave-by in notification text | Display, not caching (likely); unclear under the paid agreement's 2.4 | Keep; remove a run's delivered notifications when it finishes | No change |
| 4 | Leave-by and arrival in the Live Activity | Display, bounded by the system (likely) | No change | No change |
| 5 | The last live ETA in `go-engine-<run>.json` | Defensible as temporary and limited; nothing caps its age on disk | Memory only (`lastETA` nil): a relaunch within about 15 minutes with no signal shows the offline estimate | Waits for the owner |
| 6 | The widget file `go-snapshot.json` in the App Group after an abandoned run | Not defensible once the run is gone | At launch with no active run, replace a stored snapshot whose phase is a run in progress with the idle one; leave an idle or finished snapshot (the widget's "Trip complete" card, which holds no drive), a missing file and an unreadable file alone (R14-1) | **Ruled by the lead** (reversible): BUILD-PLAN wave 2R, row R, beside the launch sweep (`GoController.swift`, `StoreRunPersistence.swift`), not in `GoEngine.swift` (corrected by R14-1) |
| 7 | Places from Apple Maps saved or used as stops: name, coordinate, time zone, category, citation, kept for good, exported, copied into the widget file | Outside the text (likely) | Below | Waits for the owner |
| 8 | `StopVisitRecord.plannedLeaveBy` and `plannedArrival` (derived from Apple travel times) | Unclear | Keep the leave-by as his record; consider clearing `plannedArrival` when the run finishes | Waits for the owner |

**Item 7, the scout's five options** (smallest first), with what he loses under each:

1. **Keep.** Not a reading of the terms; only a bet that a personal, undistributed app will not be checked. He loses nothing now.
2. **A time limit.** Does not fit a library: saved places would expire.
3. **Place ID plus a non-Apple coordinate and name where the app has one** (OpenStreetMap or GNIS, which discovery already cross-checks; for a place only Apple knows, he places or confirms the pin himself). He loses some names that differ from Apple's, and gets one extra step for Apple-only places.
4. **Place ID only, the rest fetched again when online.** He loses offline use of those places (no coordinate means no light, conditions or drive timing in remote areas), and exports carry only IDs.
5. **Ask Apple for written permission.** Outside the scout's remit.

The scout's **lean**, marked as a lean: option 3.

**Which agreement binds.** With a free account, installed only on his own devices, the Xcode and Apple SDKs Agreement governs MapKit, with the same storage rule as the paid agreement but without its rule that Map Data be surfaced only beside an Apple map. With a paid membership, the Developer Program License Agreement's Attachment 6 governs every install and prevails, and its section 2 survives a lapsed membership; the storage answer is the same under both.

**What the app says today.** `docs/DATA-PROVIDERS.md` lines 78 to 80 ("a place you save is your own data, not a cache") are the app's present justification for item 7. The terms reading found no text supporting it, and it contradicts 1.7 as written ("not … a search result, an address …"). Which one gives way is the owner's decision; until then 1.7 stands and new code follows it.

### In flight

- **Review 6** landed at 05:10Z ([REVIEW-6](REVIEW-6.md); verdict: sound, every figure on frames 15, 16 and 20 and in SAMPLE-DATA section 6 is what the code prints). Its findings are in this round: R13-8 to R13-11, and the owed work in BUILD-PLAN's trip-costs rows.
- **The review of the second shell pass** before it merges, read only, launched 05:01Z; writes `REVIEW-V2.md`.
- **The second shell pass (V2) is not merged**: at its tip 20a8112e a launch with a search query is not framed (the lead's finding, from its own screenshot); it was sent back to prove the cause with tests first.

### Frames

R13-1 and R13-2 change no frame: no frame shows a driving total over 48 h (the longest is "10 h 17 min") or the range warning. **Redrawn for R13-8**: 17 (Summary's foot in the ruled words, on three lines in the Mac inspector). Frame 16 (the phone's Summary) ends at the totals row and draws no foot, so it is byte-identical; the generator's phone foot is re-flowed for the day it is drawn (five lines). Frames 19 and 20 draw no foot. **Frames to draw**: the Your price field focused with its caption (already listed in round 12), now drawn grown by one line with nothing reserved at rest.

---

## Round 14

22 December 2026. Sources: the lead's nineteen rulings on wave 2R (briefs-2R/RULINGS.md, with ORDER.md's files table), the rulings W1 to W11 on the trip-costs team's stops-along-the-way, Draft Trip and Siri work (W-RULINGS.md, adopted 05:31Z), the review of the second shell pass ([REVIEW-V2](REVIEW-V2.md)), and COORDINATION.md section 9 from 05:15Z to 05:32Z (A29 to A33 and the two seams, `seam-flags/API.md` and `seam-undo/API.md`, read and accepted by the lead). What merged since round 13: 30f265c4 (round 13) and 2aca66b6 (the script guards). Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R14-1 | **Wave 2R as ruled**: the lead's 2R rows run before phase 2; rows K (the kit's timeline rows, split from J) and TL (the timeline mapping; `TripView.swift` then handed to TC8) added; every widening of ORDER.md's files table confirmed. **The idle widget snapshot** lives beside the launch sweep, in row R widened by `GoController.swift`, `StoreRunPersistence.swift` and one test: at launch with no active run, a stored snapshot whose phase is a run in progress is replaced by the idle one; an idle or finished snapshot ("Trip complete", no drive), a missing file and an unreadable file are left alone | The engine cannot know that no trip has an active run; the finished card holds no drive and is the widget's last word on a trip | R13-7's placement in `GoEngine.swift` and its wider "write the idle snapshot over it" | Round 13's O43 table (item 6); BUILD-PLAN wave 2R |
| R14-2 | **The seams with the trip-costs team**: a day's flags travel as values, worded in the Day pane with its one formatter, ordered by one function that takes every flag of the day (the fuel range warnings inside it); "Does not fit" once per day with no figure; "Drives estimated" a note; a setting's time printed as set with no zone, compared on the clock of the place where the leaving or arriving happens; two range warnings two lines in trip order. The transfer default written once in V6. `DriveFuelLines`: K's slot, TL's index, TC8 fills it. No live trip re-timed before Trip Settings exists. Montana: the frames are the authority. `eta` takes the route preferences | A32, RULINGS.md 5 to 11 and 17; the seams read and accepted | 2.5's flags as composed by whoever showed them | 2.5 (Flags), 2.13 (Latest arrival, Route), 1.7 (`transferTimingDefaultRaw`), 4.4 (Drive), 1.6 (E25) |
| R14-3 | **One costs store per container; undo belongs to the window**: an edit is undone in the window that made it, in the same stack as that window's trip edits; a Garage edit in the Mac's Settings window is undone there; an undo restores only the fields its write changed, the last undo winning on a field both windows changed | Two windows on one trip read the same costs | R11's "the costs store and the library share the window's `UndoManager`" (round 12's section 8 row), and the trip-costs team's tc4d "once per window" | Section 8 (Edit) |
| R14-4 | **Light here's next four hours** are the hours available from now, up to four; with fewer than one the strip is omitted, never drawn empty and never another day's as today's. Grant G18 gives the conditions model one read-only accessor of the rows from an instant onward, into the next day when the feed already holds it; then the columns function takes that list for module 7 and the Go strip alike | The model gives only the selected day's rows today | Nothing | 4.6 (LightHere), 7.1 (Medium); BUILD-PLAN G18; the showing list |
| R14-5 | **The fuel-price source's edges** (A33): a failure with no answer is a no-answer whatever it is called, so the shared layer's `.http(status: -1)` takes the 60-second wait, logged once per launch per distinct code; a status the server sent keeps 6 hours; a cancel by the system takes 60 seconds; only a caller cancelling its own attempt leaves no wait; every ending but success leaves a wait. The over-cap refusal stays a string nothing matches on. **A finding on the lead's side** (phase 5): `SourceError.wrap` dresses a transport failure as an HTTP status; a typed case later | A certificate failure must leave a trace and a captive portal must not write a line a minute | R13-9's "a cancelled request leaves no wait" | 6.6 (c), (d); BUILD-PLAN phase 5 |
| R14-6 | **Rulings W1 to W11** placed: no chip that searches nothing (W4); corridor Results: the detour alone on the figure line, routed miles in tenths, no distance beside an estimate, the order set once (W6); Draft Trip's one choice and one store action, overnight towns waiting on O43 (W8); only trips indexed, no phrase parameter of his data, one window request, `supportedModes` (W10, W11); grants G14 to G17, G1, G2, G4 and G5 widened | W-RULINGS.md | Nothing | 2.1 (chips), 2.3 (Results along a route), 2.8 (Draft Trip), 2.15 (new), O43, O46, O47; BUILD-PLAN grants, TC9, TC10, Q |
| R14-7 | **The second shell pass's rulings** (REVIEW-V2): Close on a trip's root page only in the inspector presentation, Back elsewhere (R10-3 restated); focusing search or submitting closes a floating card first, and when cards begin to float the sidebar's trailing run of place levels collapses to the last (R10-4 made complete); ready means idle with no query, or finished, and a failed or cancelled launch search fails the smoke run; a search made while Go runs is not framed when Go ends; rule 1 runs once per window; the New Trip button is wired to the sheet if it exists, else not drawn, in the kit's ink capsule on one line; a stop whose place has left the library shows the not-found state; the Mac's trip inspector draws no second Share | RV2-M1 to M3 and S1 to S8 | Nothing (each restates or completes an earlier rule) | 2.5 (Bar), 1.4 (Place card), 3.6 ("A framing holds"), 2.1 (Trips), 2.4 (States), 2.10 (Trailing 2); BUILD-PLAN V2, T |
| R14-8 | **6.1's "each leg is rounded once"** was wrong against 6.2 and the code: each leg is rounded in three steps (metres to tenths of a mile, to tenths of a gallon or kWh, then to cents), and days and the trip add the rounded legs. No figure changes | Round 13's report found it | 6.1's "Each leg is rounded once (half up)" | 6.1 (Figures worked from shown figures) |
| R14-9 | **Test scripts**: a test script exits 0 only when at least one test ran and no framework reported a failure; a pass is read from the log's summary line with its count, never from an exit status alone. Known: `scripts/test-ios-package.sh` line 46 exits 0 when Swift Testing tests fail; the fix is the trip-costs team's under G13 | A33 (3) | Nothing | BUILD-PLAN rules, known failures, G13 |
| R14-10 | **The vehicle chooser, "lodging only", hosted walks, undo across windows** (A34): Summary's Vehicle row and the Costs bar's Choose Vehicle open the trip's vehicle chooser (Trip Settings' own): a tap chooses and writes at once as one undo step, the chosen one marked, Add Vehicle under the rows, a visible Edit control on each row with its own target (44 pt, 28 on the Mac), spoken "Edit 2023 Toyota Camry LE/SE"; with an empty Garage, Add Vehicle alone and the first vehicle added chosen. The Garage is where vehicles are managed, and a tap on a Garage row still edits. With no vehicle, Total is the lodging alone, captioned "lodging only". The accessibility walk is a hosted test per screen. The "Two windows" undo rule in full | From Summary he could not pick the trip's vehicle where the row sent him; a control reachable only by a swipe or a Control-click is what the owner complained of; two dashes must be told apart | 2.12's "a row that pushes Garage", 2.5's "Choose Vehicle … pushes Garage", and the 04:27Z ruling that a tap on a Garage row edits, narrowed to the Garage itself; section 9's "accessibility walk in its package tests" | 2.12 (Vehicle), 2.5 (Costs bar), 2.14 (Garage), 6.2 (Total with no vehicle), section 9, section 8 (Edit) |

### For the owner's showing (the lead tells him)

- Existing trips' flexible days start at 8:00 AM from TC8's merge, when the live container gets its costs store (C5; R16-1) (R14-2).
- Light here's next four hours shorten after 8 PM until G18 is in (R14-4).

### Open, for the owner

| # | He chooses between |
|---|---|
| O46 | Whether photo spots along a planned route may send the search boxes along it to the open sources Find uses, or only use his saved places, Iter's catalogue and Apple Maps |
| O47 | Whether Siri phrases may carry his trip and place names, given Apple's statement that it may extract display representation values for model training, or Siri asks "Which trip?" |
| O43 | Unchanged, with two more surfaces waiting on item 7: adding a found place as a stop (W7) and Draft Trip's overnight towns (W8 (c)) |

### Open and unassigned (REVIEW-V2)

RV2-N1 (the inspector's `NavigationStack` binding is off by one, reverted), RV2-N2 (the search's identity is bumped by `cancel()` too; it wants its own counter), RV2-N6 (iPad: with the inspector hidden the sidebar stays stepped aside, and no test covers the iPad's Close, hide or show), RV2-N7 (a possible race between Go's selection and a closing stop card, inferred).

### Frames

None changes. Frames 06, 10 and 11 draw Thursday's flags, "No place to stay" (a warning) then "Drives estimated" (a note, secondary text with no symbol), already in the one ordering's order; no frame draws a next-four-hours strip after 8 PM or a corridor Results row. **Frames to draw**: a Day pane with two fuel range warnings; a corridor Results row, routed and estimated; the Draft Trip confirmation; the vehicle chooser, with its Edit controls. Frames 17 and 18 checked against R14-10: no caption or foot says "Garage" where the chooser is meant (17's Vehicle row has only a chevron; 18 is the Garage itself).

---

## Round 15

22 December 2026, 06:30 UTC. Sources: COORDINATION.md section 9 from 05:38Z to 06:31Z (the lead's answers A34 to A45), V6-RULINGS.md (decisions 1 to 16), SCRIPT-EXIT-AUDIT.md, and the trip-costs team's asks A31 to A45 where an answer refers to their wording. What merged since round 14: eb15d892 (round 14), b6af96c4 (the script exit fixes) and f3a319b6 (the trip-costs view kit: StatTable, InlineValueField, FactPairs with captions and taps, 30 references). Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R15-1 | **A routed corridor row reads "9 min more · 3.9 mi more"**, no "about"; the estimated row "about 7 min more" with no distance | A routed figure is measured; only an estimate says "about" (6.1). The figures are the trip-costs brief's worked vector (WP7-9-BRIEF.md: 121 − 112 min, 109.2 − 105.3 mi) | Round 14's "about 7 min more · 3.4 mi" (the writer's own wording) | 2.3 |
| R15-2 | **Trip Settings opens on Vehicle and fuel**, then Trip, Each day, Route, Lodging, Shown in; at 375 pt at the large detent Your price is on the first screen | The owner's first complaint: the gas price was hard to find once the trip was set up (A33 (5), and first as ruled 06:29Z) | 2.13's order Trip, Each day, Vehicle and fuel | 2.13; frame 19 |
| R15-3 | **The fuel range check with estimated drives** (A36, A37): judged on a lower bound, rounded down to the printed whole unit and compared by the same strict "greater than"; the warning prints the bound, "No fuel stop for at least 312 mi · range about 290 mi", never in tenths; otherwise the day's note reads "Drives estimated · fuel range not checked". The reserve is shown as stored ("17%") | An opt-in safety check that silently does not check is a trap; a bound printed in tenths reads as measured | 6.7's "Estimated legs still flag" | 6.7, 2.5 (Flags), 2.13 (Fuel range check) |
| R15-4 | **Two refill roles, Fuel and Charge** (A41, A43): Charge (`ev.charger`, 30 min, not locked) takes no typed price; a change from Fuel to Charge clears a typed price in the same undo step; the range check counts the role that refills the trip's vehicle; on an electric vehicle the warning reads "No charging stop for …"; a plug-in hybrid's Electricity price row is not shown while no cost reads it, its stored value kept | A check that goes quiet when he changes the trip's vehicle is a fault nobody finds until it matters | A35 (4)'s "No fuel stop" for an electric vehicle too; the Electricity price row "electric and plug-in hybrid" | 2.4 (Kind), 2.5 (Flags), 2.13, 1.7 (`roleRaw`), O34 |
| R15-5 | **V6 as ruled**: the `…Raw` column names with the `.iter` keys as the contract; an unknown raw value kept and written back, the Garage's two raw fields included, an unknown vehicle kind costed as unknown; a file with no `costs` key keeps this device's costs; two trip-file forms by caller, the shared one naming its withheld keys; the Garage off the file; no recovery for a store at V5 or later; no edit's undo writes a cost column; the transfer default a V6 column. Five questions open for the owner, each with its built default | V6-RULINGS.md decisions 1 to 16; A42, A45 | 1.7's column names `fuelBasis`, `gasPriceGrade`, `role`, `fuelPriceGrade` | 1.7 |
| R15-6 | **Draft Trip: each assumption has its own Change** (the start, the days, the pace, each night); the Make It N Days warning is the one choice about the spread of driving | A40 (2): round 14's row read as if it were the whole sheet | R14-6's (W8 (a)) "the one choice" read as the whole sheet | 2.8 (Draft Trip) |
| R15-7 | **Grants G18 (narrowed) and G19**, TC7's proof and G4's opening, C5 with TC8, the audit's open items in row T | A36 (3), A41, V6-RULINGS decisions 8 and 12, SCRIPT-EXIT-AUDIT.md | R14-4's second G18 commit for module 7 | BUILD-PLAN |
| R15-8 | **The vehicle chooser** as R14-10 has it (each row's own visible Edit pushes that vehicle's form); drawn as frame 21 | A34; confirmed 06:31Z | Nothing | 2.12; frame 21 |
| R15-9 | **Siri never speaks** a confirmation number, a booking link or a stay's notes; shown in the snippet only when unlocked; the same three keys as the shared file's withheld list, in one place in code; speaking the confirmation is the owner's (O47) | A44 | Nothing | 2.15, 1.7, O47 |
| R15-10 | **Small rulings carried**: the field's edge is the token `control/edge`, with `route/inactive`'s values (A40); "Tonight" is the calendar day's night (A42; a question for the showing). Already in the documents: "lodging only" (R14-10), the fetch waits (R14-5), a driving total in hours (R13-1), flags as values in one ordering (R14-2), the hand-check list into hosted tests (R13-6), the idle widget snapshot only for a run in progress (R14-1) | A40, A42 | Nothing | 4.6 (InlineValueField), 7.1 (Tonight) |

### Open, recorded and not ruled

- The snapshot comparison's 0.5% tolerance lets a changed digit pass ($48.64 to $48.84 is 0.119% of pixels, the trip-costs team's measurement); the lead's find-race worker is measuring a tighter rule.
- The library's whole-record undo across two Mac windows can revert another window's later edit to a different field, or delete a stop that window added (the lead's hardening list; V6 needs only that no edit's undo writes a cost column).
- `SourceError.wrap` turns an unlisted `URLError` into status −1 (the lead's hardening list; R14-5).

### Open, for the owner

O47 widened: whether Siri may say a booking's confirmation number aloud. V6's five questions are in 1.7 ("Open for the owner on V6").

### Frames

**Redrawn**: 19 (Trip Settings, Vehicle and fuel first, with the Fuel range check row). **Drawn**: 21 (the vehicle chooser over Summary, iPhone). **Frames to draw**: unchanged from round 14 less the chooser.

---

## Round 16

22 December 2026, 07:06 UTC. Sources: COORDINATION.md section 9 from 06:42Z to 07:01Z (A47 to A51; A49 withdraws A47's arithmetic, A51 withdraws A50's "Set as Default Vehicle"), briefs-2R/RULINGS.md rulings 1 to 20 (ruling 18 replaces ruling 1's merge order), the scout's list of contradicted lines (briefs-2R/REFRESH.md section 4, as the lead corrected it), and `g21/ALTERNATIVE.md`. What merged since round 15: 204f30fe (round 15) and e75b9619 (the trip-costs team's G11, G19 and G20). Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R16-1 | **The Garage is Settings', the chooser is the trip's**: `.garage` is a Settings section (iOS) and pane (Mac) in phase 2 and the switch `-IterPanel garage`, never a level of a trip's stack; a trip reaches its vehicles through `.tripVehicle(UUID)`, the chooser. Existing trips' flexible days start at 8:00 AM from TC8's merge (C5), not TC7's | Ruling 4; V6 decision 8 | 2.14's "a level in the trip's stack", E13's `.garage` in the trip's stack, the showing note's "from TC7's merge" | 2.14, 1.6 (E13), round 14's showing list |
| R16-2 | **The fuel range check is measured first, with two states**: a measured stretch past the range warns where it passes, whatever follows; a loading drive is an estimated one; "· fuel range not checked" appears exactly with the day's "Drives estimated"; a later day of an unvouched stretch whose drives are measured reads "Fuel range not checked · an earlier drive is estimated"; the bound comes from an estimated drive's two coordinates, never its stored metres; a reserve outside 0 to 50 reads as off, the figure kept; "Needs the vehicle's economy" pushes the vehicle form | A48: a loading drive that warns nothing hid a 600 mi day against a range of about 505 | A35's "a drive still loading warns nothing" (never written into DESIGN; withdrawn) | 6.7, 2.13 (Fuel range check) |
| R16-3 | **The vehicle form**: "Default vehicle" stays a toggle in every state, written on Save; the foot gains "Delete Vehicle" on a saved vehicle only, which does not ask first, closes the form and is one undo step restoring the vehicle with its default flag and place. No "Set as Default Vehicle" button | A51: a button acting at once inside a draft breaks Cancel | A50's "Set as Default Vehicle" (withdrawn) | 2.14 (the form) |
| R16-4 | **A vehicle of an unknown kind**: "Kind not known to this version" under Fuel; Save off until he picks a kind; it stays chosen on its trip; TC7 lands the kept-and-written-back half with this visible half | A49 (2) | Nothing | 1.7, 2.14 |
| R16-5 | **A stop dropped into a routed drive** is timed, until both its drives answer, as that drive split where the stop leaves the road plus exactly the find-stops row's detour (`DetourEstimate`, one rule); both halves estimates, never kept for Go; one figure in the row, the confirmation and the timeline. Worked on an invented drive. Open: what the day reads between the first and the second answer | A49 (1); A47's triangle arithmetic was wrong in shape and is withdrawn | Nothing written before | 6.1 (new row); BUILD-PLAN G21, B2-split |
| R16-6 | **Build plan as ruled**: G11, G19, G20 landed; G15 is `PolylineProjection`; G21 drawn; R part B widened by `GoTripInput.swift` and `GoTripInputBuilder.swift`; K first on `PanelScreenTests.swift`, then J and TL in either order; J's first commit (`Shell2Ready.swift`'s two lines, `.disabled(true)` for unwired commands, `library.undoManager`); the catalogue-in-app test only once the Garage model is on `rebuild`; E2's hosted tests through IterFeatures only; HT; the old helpers' record-on-missing fixed by the Find-race worker's last commit | Rulings 1 to 20; REFRESH.md section 4 | BUILD-PLAN's earlier rows | BUILD-PLAN |

### Open, recorded and not ruled

Carried from round 15, unchanged: the snapshot comparison's 0.5% tolerance; the library's whole-record undo across two Mac windows; `SourceError.wrap` turning an unlisted `URLError` into status −1. New: what a day reads between the first and second answer for a stop split into a routed drive (R16-5).

### Open, for the owner

Carried from round 15, unchanged (O43, O46, O47 with the confirmation number, V6's five questions in 1.7).

### Frames

None changes. Frame 21's note (each row's own Edit, Add Vehicle under the rows) is still true; the vehicle form with Delete Vehicle is not drawn (Frames to draw).

---

## Round 17

22 December 2026, 09:23 UTC. Sources: COORDINATION.md section 9 from 07:05Z to 09:05Z (A52 to A56, where A56 withdraws A55's exact class and its zero wrong readings; the 08:25Z entry on references and the 08:28Z entry on the builder lane), `slots/README.md` ("Fair turns" and "Two kinds of hold"), briefs-2R/RULINGS.md ruling 21, and the doc comment of `IterPlan/Live/Leg+Split.swift` (lines 4 to 28) with `DetourEstimate.swift` beside it, the wording authority for the split. What merged since round 16 (8c2bfb7b): b63d1763 (EIA's download capped at 131,072 bytes), 7122ceaa (the two refill roles' foundation), 4d1fdcf8 (a day's flags as values, `DayPaneFlag`), aa5c80d2 (the regional-price tests' wait fix and comments), f546cc69 (the lead's Find and snapshot-harness fixes), f56bbc8f (the regional price fetch's review items), a2bd190e (G15 `PolylineProjection` and G21 the split) and 0cf63dff (G13, `scripts/test-ios-package.sh` with an honest exit; COORDINATION 09:21Z). The lead's rulings of 09:18Z (COORDINATION.md, the electric trip's one price row) and 09:20Z (on this round's questions) are transcribed too. Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R17-1 | **A test waits on the thing it tests, never on a wall clock**: it awaits the model's own task, or a stub that holds its answer until the test releases it; a time limit only ends a test that would otherwise hang (Swift Testing's `.timeLimit(.minutes(5))` on a test that awaits the model's task, and up to sixty seconds of polling for a store wait that cannot await one). Three of the lead's Find tests that wait on a clock are known, and a failure of those three alone in a run made while a simulator is booted is the lead's and is re-run | A52; a main actor held while some 530 tests finish in one burst, or a booted simulator (a load of 136 measured at 08:28Z), outruns any clock's margin. Swift Testing starts the limit's clock before the main-actor queue, so a 12 to 13 s backlog counts against it (08:13Z; the lead, 09:20Z) | A52's one-minute backstop; the ten seconds for store waits agreed at 04:5xZ | BUILD-PLAN rule 16, known failures |
| R17-2 | **A stop of the other refill role** (Fuel on an electric trip, Charge on a trip whose vehicle takes fuel) reads "Does not count as a refill for this trip's vehicle" under Kind, as in the Add confirmation, with no Price here, from one string, `CostsText.notARefill` in `IterCosts`. A stop that becomes Charge holds no typed price from any earlier role, one Undo restoring role, dwell and price together; Fuel, Rest, Fuel keeps it. A typed price prices legs only while the stop's role is Fuel and Fuel refills the trip's vehicle: under another role it is kept, neither shown nor read, and back at Fuel it prices again with its "Entered …" date unchanged | A53: a price that is hidden and still moves a total is the one outcome the lead will not merge; the stop-price filter merged as 7122ceaa reads a typed price only where the stop's role refills the trip's vehicle and that is fuel | R15-4's "a change from Fuel to Charge clears a typed price" (now from any role) | 2.4 (Kind) |
| R17-3 | **Corrected by R18-1** (its row's minutes and when its figure is routed). **The split of a drive where an added stop lies has two modes**, decided by one fact, whether Iter knows where the road is. Known (routed, with a path of two or more points of some length): as R16-5. Not known (an estimate, or no path): the whole plus the straight-line excess, max(0, a + b − d), in seconds and metres, both halves the straight-line pair scaled by one ratio; a distance from the straight line between the stops is never read as a detour. Build hands the function whatever whole drive it holds, routed or estimated, and never tests the mode. **The row's figure is what the stop adds to the drive**, in every mode: the first drive plus the second less the whole, in shown minutes, the two drives being the split's halves until both have answered and the routed drives after; "On the way" for zero or less; routed (no "about", with its distance) only when both are routed | A54: a mountain road leaves the straight line between its stops by kilometres, so a detour measured from that line would read "about 20 min more" for a place he drives past; one definition keeps the row, the confirmation, the timeline and the Least Detour sort on one number. 09:05Z: both halves by one ratio, kept as built; Build's caller as stated | R16-5's "a stop dropped into a routed drive" as the whole rule; `g21/ALTERNATIVE.md`'s "no stored path: project onto the straight line"; A54's "my follow-on applies the split only while the neighbours' routed drive is held" (09:05Z) | 6.1 (the row, now "A stop added into a drive"), 2.3 (Results along a route); BUILD-PLAN G21, rule 4's table, B2-split, TC9 |
| R17-4 | **Draft Trip: every value row has its own Change and one origin line**, "From your words" or "Assumed", whatever its origin and part of its spoken label. One distinct candidate is used and reads "From your words"; two or more are a dispute (the default, "Assumed", the candidates offered by name as one-tap choices); none leaves the field to the on-device model, which fills only an empty field, only from his words, and never replaces or chooses; a field it fills reads "From your words", and a field nothing reads takes its default, "Assumed". A place that does not resolve is shown among the unread words. Every field the reader can set is a visible row, with a test. No reading is called exact and nothing claims zero wrong readings | A55: a draft is a proposal until Create, so no row is presented as settled and the wrong start is one tap. A56: a claim true only of the sentences already tried is not one to make; the wrong-and-certain outcome can no longer be represented. The lead, 09:20Z: a model-filled field reads "From your words" because the line says where a value came from, not who read it | R15-6's list read as the only rows with Change; A55's "its reading may replace an uncertain one" and its exact class with zero wrong, both withdrawn by A56, which wins where the two differ | 2.8 (Draft Trip); BUILD-PLAN TC9 |
| R17-5 | **References** (08:25Z): a missing reference fails and writes nothing in both old helpers (f546cc69); one reference is recorded with `ITER_SNAPSHOT_RECORD=1` and the narrowest filter that draws it (the switch overwrites every reference that test draws, light and dark); snapshot renders are pinned to overlay scroll bars; a whole `IterScreensTests` run on the simulator is still refused; a whole `IterUITests` run is allowed and fails today on one known test, `placeActions()` in "Controls snapshots" (the old controls' iOS reference, left failing until phase 2), so a proof of kit suites names its suites (09:21Z) | The old helpers recorded on a miss; a machine that prefers legacy scroll bars shifted renders by 17 pt | R13-5's reason "because the old helper records a missing reference with no variable set" | BUILD-PLAN rule 12, known failures, Find-race, T |
| R17-6 | **The builder lane** (08:28Z; `slots/README.md`): a hold is taken with `take.sh` and given back with `release.sh`, the oldest waiter first; up to two `pkg` holds side by side, a `sim` hold alone in the lead's lane, the trip-costs builder allowed beside it, and a proof run started while `sim.lock` exists at risk from clock waits; nobody makes the lock with `mkdir` or touches a file in `slots/waiting/` | A hold that boots a simulator drove the load to 136, a package-only hold costs about 3.5; the old rule was a lottery | BUILD-PLAN rule 9's `mkdir`, waiting file and 120 s, and its "at most two compiling workers, one per team" and "never a simulator run beside a full test run", which COORDINATION section 2 never had (the lead, 09:20Z) | BUILD-PLAN rule 9 |
| R17-7 | **New Trip on the iPhone** is wired by V2 and may arrive not proven; J proves it as its second item with a simulator shot, and fixes the presentation if the shot shows the panel alone, never by a `dismiss` that could close the panel | Ruling 21: the hosted harness does not show a sheet presented from a sheet's content | Nothing | BUILD-PLAN V2, J |
| R17-8 | **Build plan as merged**: G15 and G21 landed (a2bd190e); TC1 and TC3 gain the refill roles, the day flags and the tests' wait fix (7122ceaa, 4d1fdcf8, aa5c80d2); TC5's S1 (b63d1763); TC6's S3 and S4 (f56bbc8f), S3 now written as R14-5 rules it; Find-race merged (f546cc69); E1 merged (54ce161f); G13 merged (0cf63dff): `scripts/test-ios-package.sh` exits 0 only on a checked pass, its last line the verdict a report quotes, `--verdict` judges a log, named suites by `ITER_SWIFT_TESTING_SUITES` (`TESTING-iOS.md` section 2), and `TESTING-iOS.md` is claimed with it in the ownership check's TC-G13 row; B2 part A launched at 06:57Z on `redesign-build-days`, in progress, not waiting | The lead's merge entries from 07:10Z to 09:21Z; the lead's rulings of 09:20Z on three stale rows | BUILD-PLAN's earlier rows | BUILD-PLAN G13, G15, G21, TC1, TC3, TC5, TC6, E1 (wave D and 2R), K, 2R's Goal and Order, rule 15, Find-race, known failures, T; ownership-check.py's TC-G13 row |
| R17-9 | **An electric trip has one price row, Your price, per kilowatt-hour** (`electricityPriceMilli`, unit "per kWh", undo name "Change Electricity Price", "Use $0.160 (last used)" while it is empty), as the Costs bar and Summary already show it; Fuel grade is hidden and there are no Regional averages rows. A plug-in hybrid is costed on gas: its Your price is the gas price, and its stored electricity price stays stored and unread. No vehicle shows an "Electricity price" row | COORDINATION 09:18Z: A53's "an electric trip's price per kilowatt-hour stays in Your price" and 2.13's separate row could not both stand. Nothing stored changes | R15-4's and 2.13's "Electricity price" row, electric only | 2.13 (Your price, Regional averages; the Electricity price row removed) |
| R17-10 | **The Sort menu along a route** offers Least Detour (the default), Route Order and Best Light; the order is set once after the bounded wait, and a routed detour that arrives later sets Sort Now and moves no row | W-RULINGS.md W6 (lines 104 and 108), ruled then and missed by an earlier round | Nothing | 2.3 (Results along a route) |

### Open, recorded and not ruled

Carried from round 16: the library's whole-record undo across two Mac windows; `SourceError.wrap` turning an unlisted `URLError` into status −1; what a day reads between the first and second answer for a stop split into a drive (R16-5). Changed: the snapshot comparison's 0.5% tolerance now also lets 34 out-of-date Mac references pass; a stricter rule is measured on `redesign-test-truth` and is not adopted.

### Open, for the owner

Carried from round 16, unchanged (O43, O46, O47 with the confirmation number, V6's five questions in 1.7).

### Frames

None changes. No frame draws the Draft Trip sheet, a stop of the other refill role, an electric trip's price row or the Sort menu along a route; frame 20's "Libby, entered Jun 11" is a Fuel stop on a trip whose vehicle takes fuel, as R17-2 has it.

---

## Round 18

22 December 2026, 11:22 UTC. Sources: COORDINATION.md section 9 from 09:29Z to 10:59Z (A57; A58; A59; REVIEW-7's rulings of 10:16Z; A62; A63; A64; the 10:45Z merge entry; A66; REVIEW-8's rulings of 10:59Z), V6-RULINGS.md amendments 17 to 23, the "ROUND 18 LIST" lines of the lead's STATE.md, and the lead's answer to this round's question on frame 19. REVIEW-7.md and REVIEW-8.md were read for context only. Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R18-1 | **Corrected by R19-2** ("about" on the confirmation's other figures) **and widened by R19-3** (an evening-before transfer). **The find-stops row's minutes are the day's change**: the day's shown Driving with the stop added less without it, one computation with `Scheduler.shownMinutes` over the same drives, the stop's time spent the one the add would give it. **Its figure is routed only when three drives are routed**, the two new ones and the one they replace, and reads the same in the row and the Add confirmation; every other figure the confirmation states says "about" by its own day's drives. The miles are unaffected | A57 (1), (2): the Day pane is what he checks the row against; "first plus second less the whole" differs from it when a later drive's shown minutes tip with its departure; R17-3's "both" forgot the replaced drive | R17-3's "the first drive plus the second less the whole, in shown minutes" and "only when both are routed" (R17-3 is marked corrected) | 6.1 (A stop added into a drive) |
| R18-2 | **The corridor's three orders**: Least Detour by shown minutes, then the detour's own seconds, then position along the route, then name; Route Order by position, then shown minutes, then name; Best Light by score, highest first, no score last, ties in Least Detour's order; "On the way" rows by the minutes computed | A57 (3), the team's definitions accepted | Nothing | 2.3 (Results along a route) |
| R18-3 | **Only a value replaces a value** for `stayURL`, `stayConfirmation` and `stayNotes` on any merge, either form and the library file; no flag columns; the limit in his words: "Clearing a booking's link, confirmation or notes on one device does not clear it on the other." | Amendment 17 (A62 (1)): three flags to make a clearing travel is too high a price for a field he can clear twice | Decision 11's "a key not withheld takes the file's value, nil included", for those three fields | 1.7 (V6 as ruled) |
| R18-4 | **Per-day transfer timings are written against Morning Of** by every writer; a file with no readable `costs`: a listed day takes the file's timing, an unlisted day is Morning Of, this device's default kept and the days stored against it. Limit: a day chosen equal to the trip's default is sent as following it; the devices part only after the default is changed on the receiver, and the next file sent makes them agree | Amendment 18, A62 (2), A63 (the premise made true), A64 ((iii), the limit pinned by a test) | Amendment 18's fallback (an unlisted day keeps this device's effective timing) | 1.7 |
| R18-5 | **A `costs` value this build cannot read** (another JSON type, or none of the keys a V6 writer always writes) is read as none, this device's costs kept, and counted; the import's outcome ends "Costs in this file could not be read. Yours were kept.", the second sentence only where a trip or stop already here kept its costs. A withheld key is honoured for any key the file's `costs` stores | Amendments 19, 22; A58 (3) ("lenient, but never silent"), A59 (2), A62 (3), (4), (8) | Nothing | 1.7, 2.8 (Import) |
| R18-6 | **The kept rule for unknown raw values** also covers `dayStartOverridesRaw`, `transferTimingsRaw`, the store's older raw columns and the `category` and `bestLight` setters; the `.iter` file's older fields do not get it: a file holding a time-zone policy this build does not know is refused whole. Known limits: an unknown stored policy exports as "spot"; an unknown value in a place's or folder's older raw column is lost by an edit of that column and its undo | Amendment 20; A58 (4) (a rule with a hole where a new value was just added would not be a rule; read as "spot" the file would silently change every time he sees); A59 (4); A62 (5) | Nothing | 1.7 |
| R18-7 | **Corrected by R19-7** (no path rebuilds from a backup). **A V4 library is rehearsed too**: a failed rehearsal stops, writes no manifest, leaves the store as it was and never rebuilds from a backup; after a failed real open the catch recovers only below V5; scratch copies removed on every path and swept at launch; at most one `pre-v6-` backup while the store's bytes are unchanged. The owner's question 3 covers a V4 library | Amendments 21, 23; A62 (6), (11) | Decision 1 read as V5 and later only | 1.7 |
| R18-8 | **The library file stays complete**, and Share Library (phone), Export Library and Send Library (Mac) say "Includes booking links, confirmation numbers and stay notes." before he sends it; the owner's sixth question | Amendment 23; A62 (10): a backup without his bookings is worse than a file he must not forward | Nothing | 1.7 (forms; Open for the owner) |
| R18-9 | **A trip on a vehicle of an unknown kind**: the Costs bar's caption stays a statement; Summary's Vehicle row and Trip Settings' Vehicle row name the vehicle and open the chooser | Amendment 22; A62 (9) | Nothing | 2.14 |
| R18-10 | **The vehicle form's Save writes only the fields he changed**, onto the vehicle as it stands, and the default only if he changed the toggle | REVIEW-7's R7-S1, ruled 10:16Z: a Save in one window must not revert a rename made in another | Nothing | 2.14 |
| R18-11 | **A vehicle's grade is always one its kind takes**, kept so by the store on every write, undo and redo; an unknown kind keeps its grade string; Electric holds none; limit: figures that no longer fit read "–" and the form asks for them | A66 ((b), beside the Charge rule) | Nothing | 2.14 |
| R18-12 | **An electric trip's price is cleared by emptying the field**; its undo name stays "Change Electricity Price" (clearing a gas price is "Use Averages"); the field's spoken label on an electric trip is "Electricity price", never shown, as built | R7-N9 ruled 10:16Z; 10:45Z (a tenth name for one case is a word too many); 10:59Z (R8-N1, parallel to "Gas price") | Section 8's "clearing a price is 'Use Averages'" | 2.13, section 8 (Edit), section 9 |
| R18-13 | **Remove Booking keeps Nights**: it removes the total, the confirmation, the link and the notes | 10:59Z (R8-N4): a button named for the booking must not turn days into "No place to stay" | Nothing | 2.4 (2b Stay) |
| R18-14 | **With no vehicle, Price here is offered at a Fuel stop**, per gallon, no grade; a no-vehicle trip's Gas price line names a typed price, his or a Fuel stop's, as built | 10:45Z; 10:59Z (R8-N5), completing the 10:45Z ruling | Nothing | 2.4 (2a), 2.5 (Costs bar) |
| R18-15 | **Undo names follow the row's word**: "Change Kind" (one step, whichever store writes it), "Skip Stop", "Unskip Stop" | 10:59Z (R8-N2, N3) | Nothing | Section 8 (Edit) |
| R18-16 | **Corrected by R19-1** (its first half: who writes to whose manager). **Trip Settings' Done is one undo step named "Trip Settings"**: the models hold the library's undo manager for the step's duration; the library's manager follows the key window on the Mac, and the phone's host gives the models the library's manager | 10:59Z (R8-S1): today's shells would split one Done into two Undos in two places under two names | Nothing | 2.13 (Acceptance), section 8 (Edit) |
| R18-17 | **Frame 19 redrawn**: its foot "Regional averages: EIA Rocky Mountain, week of Jun 7" is now the label "Regional averages" over the read-only row "EIA Rocky Mountain average, week of Jun 7", 6.6's form. The new group pushes the Each day group down, so the frame now ends at "Different start on a day": the Latest arrival row and the Driving limit row, visible in the round-15 frame, are below its fold, and 2.13's text is their authority. Nothing else changed, the frame's height included | 10:59Z (R8-N11: the code follows 6.6, the frame was stale); the lead's grant, this round, of `generate.py` and frame 19's two files | Frame 19 as redrawn in round 15 | Frames |

### Open, recorded and not ruled

Carried from round 17. Added: the kWh value's spoken form (R8-N1 proposed "none entered, per kilowatt hour" for an empty field; only the label is ruled).

### Open, for the owner

Carried from round 17, with question 3 widened to a V4 library and a sixth question (R18-8): O43, O46, O47 with the confirmation number, V6's six questions in 1.7.

### Frames

**Redrawn**: 19 (R18-17); Latest arrival and Driving limit are now below its fold, and 2.13's text is their authority. No other frame changes; no frame draws the Stay module, Price here with no vehicle, the vehicle form's grade, an import's outcome or the corridor's Sort menu.

---

## Round 19

22 December 2026, 11:53 UTC. Sources: COORDINATION.md section 9 from 11:16Z to 11:48Z (the lead's answers to A68 to A74, with the 10:59Z entry for R8-S1), the trip-costs team's PLAN.md lines A71 to A75 for the text the lead agreed to, the "ROUND 19 LIST" lines of the lead's STATE.md, and the lead's answer to this round's question on the launch states. Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R19-1 | **Trip Settings' one undo step**: for the step's duration the library writes to the window's undo manager (the library's manager is set to the step's and put back on the way out), so one Undo in that window puts back the whole of it. R18-16's second half stands | R8-S1 as ruled at 10:59Z; R14-3, undo belongs to the window; A75 found R18-16's words the reverse of the ruling, which differs only when the library's manager and the window's are not one | R18-16's "the models hold the library's undo manager" (R18-16 is marked corrected) | 2.13 (Acceptance) |
| R19-2 | **"About" on the confirmation's other figures**: a figure says "about" when any drive it rests on is an estimate, an earlier day's included when a time is carried over ("Sunday starts about 19 min later" resting on Saturday's straight-line drive); the detour figure alone is judged on its three drives, which must also have known distances | A73 (2), (3): R18-1's "by its own day's drives" meant "not by the detour's three drives" and forgot a carried time | R18-1's "says 'about' by its own day's drives" (R18-1 is marked corrected) | 6.1 (A stop added into a drive) |
| R19-3 | **An evening-before transfer split in two**: the add changes two days, and the row's minutes are the sum of both days' changes in shown Driving; "On the way" when they cancel | A73 (1): the row answers "how much more driving"; the confirmation shows where it went | Nothing | 6.1 |
| R19-4 | **The corridor's rows, completed**: names compare after folding case, accents and punctuation, equal names falling to the row's id; a score that is not a finite number is no score; a row whose drive is gone, or a Viewpoints or Photo Spots row with no light window that day, keeps what the split adds and states no clock time; an unknown straight-line distance shows "–", spoken "no data, straight line from the route"; a whole distance is spoken grouped, "1,050 miles" | A73 (4) to (7) and its last paragraph, agreed at 11:48Z | Nothing | 2.3 (Results along a route) |
| R19-5 | **Price here wherever the trip is not electric**, in Go's Fuel module as in 2a: without a vehicle per gallon, no grade, beside Choose Vehicle | A71 (1): Go is where he stands at the pump | Nothing | 7.1 (Fuel), 2.4 (2a) |
| R19-6 | **Corrected by R20-u** (the sentence's exact words). **R18-3's limit sentence grows its second half**: "…does not clear it on the other, and the next trip file from the other device brings it back: clear it on both." | A74 (5): the files reviewer traced the reverse path; it follows from "only a value replaces a value" | R18-3's limit sentence | 1.7 |
| R19-7 | **No path rebuilds a library from its backup**: a V4 library whose real upgrade fails after its rehearsal passed stops like every other failed upgrade (`openFailed`, no manifest, the store's files as they were, its one `pre-v6-` backup kept); a library an earlier build rebuilt still opens through its manifest, its notice shown once if it never was. The owner's question 3 (1.7) already covers this path | A74 (1): after a passed rehearsal a failing real open is the disk, not the data, and a rebuilt library pinned by the manifest is a loss he cannot undo from inside the app; the lead's answer this round on the recovery notice | R18-7's "recovers only if it is still below V5" (R18-7 is marked corrected) | 1.7, 2.11 |
| R19-8 | **Every setter that writes a raw column from a typed value** writes only when the typed value differs from what the stored string reads as; changing one day's start or transfer timing never erases another day's entry this build cannot read, in both codecs and in `duplicate` | A74 (2), (5) | R18-6's list of two setters | 1.7 |
| R19-9 | **A damaged `withheld` marker**, a value that is neither a list of strings nor null, reads as the three booking names; the limit: booking values present in such a file are not taken | A72 (3): the careful side; a damaged marker never lets a file replace his booking text | Nothing | 1.7 |
| R19-10 | **A transfer into a day the trip does not have** is Morning Of, from the record as from the trip value | A72 (2): with a stored default the record alone would answer Evening Before past the trip's end | Nothing | 1.7 |
| R19-11 | **A drive's lines on the Mac are 13 pt each** (a drive with n lines is 26 + 13n; iOS stays 36 + 16n), and the lines under a drive are a row of their own after the drive row, not a slot inside it | The kit worker measured a footnote line on macOS 27.3; a leave and its drive are one spoken element, so a line inside it could not be reached by VoiceOver (the lead's ruling in this round's brief; the 13 pt recorded at 11:41Z) | 4.4's "16 [12]" and "the kit's drive row gives them a slot"; R14-2's "K's slot" | 4.4 (Drive) |
| R19-12 | **Launch**: the store is opened off the main thread at launch on both platforms, behind three states: Opening ("Opening Your Library", after 0.5 s), Updating ("Updating Your Library", "Iter backs up your library, then updates it for this version. Keep Iter open until it finishes.", from the moment the opener reports an older library) and Store failure ("Iter Couldn't Open Your Library", for every error, never the empty library); a full page on the paper ground, indeterminate progress, no Cancel. Until the opener's signal exists the host shows Opening for every open. No build containing the store upgrade is opened on the owner's own library before this exists | A74 (4): a long first open on the main thread could meet the launch watchdog, which is a kill in the middle of the upgrade; the lead's answer this round on the words (no promise the interruption experiment has not measured) | 2.11's "Store failure, recovery: unchanged views" | 1.7, 2.1 (kept views), 2.11 (states) |

**BUILD-PLAN**: G4 widened by A72 and A74 (every raw-column setter; `TripRecord.transferTiming(intoDay:)`'s rule; `StoreOpenerTests.swift`'s factory, its comment line and two recovery tests; `StoreOpener.swift`'s fallback call; the lead's seven pre-V6 tests rewritten, six byte-identical). New grant **G22**: `StoreActionNames.swift` line 27, "Change Kind" (A71 (2)); not under G4, because the file is the app's undo names, not the store. Rule 4's table carries both.

### Open, recorded and not ruled

Carried from round 18. Added: whether the Updating state's body may later say the library is safe if Iter is closed, once the interruption experiment has reported (R19-12). Whether VoiceOver's leave-and-drive element still speaks the fuel line now that the lines are their own row (4.4's VoiceOver sentence is unchanged; R19-11).

### Open, for the owner

Carried from round 18, unchanged; question 3 covers the V4 path of R19-7.

### Frames

None changes. No frame draws the launch states, the corridor's Sort menu, Go's Fuel module without a vehicle or a Mac drive with lines.

---

## Round 20

22 December 2026, 18:15 UTC. Sources: ROUND-20-LIST.md (R20-a to R20-s, from RULINGS-REVIEW-9.md with its addenda, REVIEW-9.md, REVIEW-10.md section 6 and `tc4r/BUILDER-TC4R.md` R1), the lead's brief for this round (R20-l confirmed, R20-o ruled as built), the "ROUND 20 LIST +=" lines of the lead's STATE.md (12:17Z to 13:10Z) with COORDINATION.md's answers to A78 to A88, `briefs-2R/B2.md` line 125 for "Does not fit", and STATE.md's 12:54Z ruling on the Trips header. Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R20-a | **System controls keep the system's size**: a segmented picker, a menu picker, a switch, a stepper and a compact date picker keep the system's own size, at the control size the design names, inside a row at least 44 [28] high; A1's minimum (28 [20]) bounds the control, G13 is the reason | RULINGS-REVIEW-9 R1 | Nothing | 2.13, 2.12 (Economy), section 12 row 37 |
| R20-b | **Summary's Economy** keeps its three segments at full width wherever they fit, a 375 pt phone at the standard text size included; else the labelled menu Trip Settings falls back to (`LabeledContent` with a menu picker) | R1: three choices hidden behind one button is the owner's complaint | 2.12's `Picker(.segmented)` | 2.12 (Vehicle and Price) |
| R20-c | **Summary's Day pane**: one button, "Day 2, Sunday, June 13", its hint "Shows Day 2 in the trip" | R5; A86 (13:00Z) | Section 9's "Selects the day." | Section 9 |
| R20-d | **The chevron on Summary's Day panes**: the house chevron trailing each pane's title line in Summary; the trip's own Day pane has none | R5; A86: a card drawn like the trip's own Day pane, which does nothing, is a control with no sign | Nothing | 2.12 (Days) |
| R20-e | **A row is spoken by the word it shows**: Summary's Days totals row shows and speaks "Trip", By Leg's "Total" | R5 (frames 16 and 17 show "Trip") | Section 9's "its totals row read as "Total"" | Section 9, 2.12 (Days) |
| R20-f | **A row that opens carries a hint that says where it goes** | R5; A88 | Nothing | Section 9 |
| R20-g | **The Costs bar's two ways to Summary**, its Summary row and the "Gas prices" line, each carry the hint "Opens Summary" | R5 | Nothing | 2.5 (Costs bar) |
| R20-h | **Trip Settings' drill-in hints**: Vehicle "Opens the vehicles to choose from"; Start place "Opens the places to start from"; Different start on a day "Opens each day's start" | R5 | Nothing | 2.13 |
| R20-i | **One destination, one hint**: Summary's Vehicle row takes "Opens the vehicles to choose from" | R5 | Nothing | 2.12 (Vehicle and Price) |
| R20-j | **The stay's Booking link** has an Open control, spoken "Open booking link" | R5 | Nothing | 2.4 (2b Stay) |
| R20-k | **"Edit Vehicle" in the chooser's context menu and swipe actions**, beside the visible Edit | R5. The chooser is one view, so the row is written once, in 2.12 | Nothing | 2.12 (Vehicle and Price) |
| R20-l | **The needs rows' hint**: "Needs the vehicle's tank size" and "Needs the vehicle's economy" carry the hint "Opens the vehicle", the Garage row's own word | `tc4r/BUILDER-TC4R.md` R1; RULINGS-REVIEW-9 addendum (14:06Z); confirmed by the lead this round | Nothing | 2.13 (Fuel range check) |
| R20-m | **Large text**: a row that puts a label and a value or control on one line stacks them, label first, from `accessibility1`; the four rows R6 names are measured first and a row whose measure shows no broken word is left as built | R6, matching section 9's FactPairs and StatTable rule | Nothing | Section 9 |
| R20-n | **An unpriced stay draws no dash**: its row is the one sentence with Add Price; By Leg's unpriced leg keeps "–" over "no price" | R4: a dash is no data, the confusion R11-4 removed | Nothing | 2.12 (Lodging) |
| R20-o | **The arrow keys in Summary**: ↑ and ↓ move between Summary's Day panes; every other row is reached as the system reaches any control, and the arrow keys inside a segmented control or a field keep the system's meaning | Ruled by the lead this round, as built: the other rows are controls, and arrows taken from a segmented control or a text field would break them | Section 9's "↑ and ↓ move through Summary's rows" | Section 9 |
| R20-p | **A day in his words is his**: its conflict with his count is the reader's problem line ("Day 5 is not in a 3-day trip"), whoever read the clause, never a value differing from his words | REVIEW-10 P1, ruled 14:02Z | Nothing | 2.8 (Draft Trip) |
| R20-q | **Offers change nothing he said**: an offer (Make It N Days, or a warning a stop or a limit the model added brings up) changes nothing he said, and he chooses; budget against nights and stops against days by the same rule: nothing the model supplies may remove, change or dispute what he said | REVIEW-10 P2 | Nothing | 2.8 (Draft Trip); BUILD-PLAN TC9 |
| R20-r | **The sentence's words**, every string from REVIEW-10 section 6 in one table, quoted as written | REVIEW-10 P3 and section 6 | Nothing | 2.8 (new table after the sheets) |
| R20-s | **When New Trip's line shows**: "Iter could not read all of that on this device. Fill in the rest below." whenever words remain unread or no destination was found, whoever read the sentence | REVIEW-10 P4; built in tc9d (`TripReading.couldNotReadAll`) | Nothing | 2.8 (New Trip); BUILD-PLAN TC9 |
| R20-t | **Go's Tonight shows that it opens**: the house chevron trailing when it opens the stay, the hint "Opens the stay"; none on a night with no stay or where there is nowhere to open | A80 (12:41Z), its chevron's form superseded by A88 (13:05Z) | Nothing | 7.1 (Tonight) |
| R20-u | **The booking limit's exact sentence**: "Clearing a booking's link, confirmation or notes on one device does not clear it on the other, and a later Send to iPhone or library file from the other device, once the trip has changed there, brings it back: clear it on both."; not shown at the clear control. The round-trip limit: an entry this build cannot read is kept in the store but not written to a file; a day start outside 0 to 1439 in a file is dropped on import | A83 (12:50Z): "the next trip file" is false of a shared trip file and of a copy that is not newer | R19-6's sentence (R19-6 is marked corrected) | 1.7 |
| R20-v | **Find Fuel Stops under the range warning**: "Find Fuel Stops" ("Find Charging Stops" on an electric vehicle; a plug-in hybrid takes Fuel) under both forms of the warning, not under the "not checked" note; opens Results along the stretch with only the Fuel (or EV Chargers) chip on, its area "Along the route from Libby to Spokane"; phase 3; stands or falls with the range check (O44) | A84 (12:53Z): the warning gave him nothing to do, in his own words; a button he presses is not the check moving anything | Nothing | 2.5 (Flags), 6.7, 2.3 (Results along a route) |
| R20-w | **The failure screens say "Nothing was deleted."** in place of "Nothing was changed or deleted." | A78 (1a), 12:17Z: true on every path | 2.11's "the existing view, unchanged" | 2.11 (Store failure) |
| R20-x | **"Does not fit" for an evening-before drive** shows on the pane of the day that makes the drive, where its Leave row is | `briefs-2R/B2.md` line 125: "RULED: a flag follows the drive it is about. For an evening-before drive, "Does not fit" shows on the pane of the day that MAKES the drive (D-1, where its Leave row is in the timeline), as pastLatestArrival already does" | Nothing | 2.5 (Flags) |
| R20-y | **An evening-before drive belongs to the day it is driven on**: its Leave row, that day's Arrive and route line end there; the next day's route line leaves from its destination | Ruling B, STATE.md 13:10Z: "an evening-before drive belongs to the day it is driven on (D-1 holds its Leave/Arrive/routeTo; D's routeFrom = its destination)" | Nothing | 2.5 (Day pane) |
| R20-z | **A price is never split**: a withheld name that belongs to a price's group keeps the whole group from this device | A78 (5) | Nothing | 1.7 |
| R20-aa | **The house's one chevron for a row that opens**: `chevron.right`, `IterFont.footnoteSemibold`, the tertiary text colour, hidden from VoiceOver; every row that opens draws it | A88 (13:05Z): the size and weight of the system's own disclosure indicator; the merged rows draw four forms | A80's "use Go's own, `GoStartView.swift:73`" | 4.6 |
| R20-ab | **The Trips header at the accessibility text sizes**: the New Trip capsule takes its own row under the title row | STATE.md 12:54Z: at accessibility size 3 the chip squeezed the header, "Trips" broke inside the word and "See All" wrapped | Nothing | 2.3 (Section: Trips) |
| R20-ac | **The drop line names the model**: "Kept … from your words; Apple Intelligence read …", in 2.8's table of the sentence's words, among the model's readings left out | R17-4's rule is that a line says where a value came from. The value kept came from his words and the value dropped came from the model's reading, so this line says where each came from; it is the one line that names the model beside a value, and it shows only when a model's reading was dropped. The origin line of a field stays "From your words" (R17-4, unchanged). | Nothing | 2.8 (the sentence's words) |

**BUILD-PLAN**: G4 corrected (`setSources` and `setVerification` are in `PlaceRepository.swift`, A78 (4)) and widened by A78 and A79 (`RecordMapping.swift`'s four writers; `RealStoreDryRunTests.swift`'s failure path; `StoreOpenTypes.swift`'s comment lines); rule 4's table carries them. TC9 carries R20-q and R20-s for TC9e.

### Open, recorded and not ruled

Carried from round 19. Added: whether an import's outcome says that it filled in booking details from the file (A83 (2)). The sentence core's budget and limit range strings and the line each of the other drop reasons follows: the builder of the sentence core lists those strings exactly, and the line each reason follows, in its READY entry, and round 21 gives them rows. Code follow-up (R20-e): the kit's default reading of a totals row with no spoken form, `StatTable.swift:177` ("Total" whatever its first cell), and its test `CostsAccessibilityTests.theTotalsRowIsReadAsTotal`.

### Held

R19-7's "the store's files as they were" and its backup prefix (`pre-v5-` for a V4 store, A78 (2)), and the owner's question 3 that says "leave it untouched": they wait until the two-stage middle state is established (A78 (1a)).

### Open, for the owner

Carried from round 19, unchanged.

### Frames

None is redrawn. **Frames 16 and 17 now disagree with R20-d**: they draw Summary's Day panes with no chevron on the title line; the text is their authority until they are redrawn (Frames to draw). They already show the Days totals row as "Trip" (R20-e). No frame draws Go's Tonight with its chevron, the Find Fuel Stops button, the stay's Open control, the Trips header at an accessibility size or the sentence's words.

---

## Round 22a

25 December 2026, 10:10 UTC. Source: the lead's rulings of 25 Dec for wave 1's trip editing, as written in `briefs-4/DOCS-22a.md`. Where an earlier ruling says otherwise, this section is the newer one and overrides it. Every section named is corrected in place.

### Decisions

| # | Decision | Reason | Overrides | Where |
|---|---|---|---|---|
| R22a-1 | **Add Stop opens one shared page**, a popover 400 by 440 pt on Mac and iPad and a pushed list on iPhone: a filter field, "Search Saved Places"; a row **Search…** that closes the page and starts the map search; "Saved Places" with "Nearest to <stop> first" (left out when there is nothing to measure from); a row per saved place, a check on those already on the day (VoiceOver "Added"), a row that adds read "Add <name>"; empty, "No Saved Places" over "Places you save appear here."; no match, the system's own search-unavailable view with Search… still reachable | The lead, 25 Dec | 2.5's "Opens a list of saved places and "Search…"" | 2.5 (Add Stop) |
| R22a-2 | **A stop row's context menu**, on every platform and the same as its VoiceOver actions: Move Up, Move Down (absent, not greyed: Move Up on the day's first stop, Move Down on the day's last; Move to Day crosses into another day), Move to Day with the other days by their day-strip titles, a divider, Remove from Trip last with the destructive role | The lead, 25 Dec | Section 9's custom actions "Move Up, Move Down, Remove" | 2.5 (Stop actions), 4.4 (Reorder), section 9 (Trip timeline) |
| R22a-3 | **Edit on the iPhone**: at compact width a trailing Edit / Done on its own caption-height line above the timeline, shown with two or more stops; Edit mode shows the system grab handle on stop rows; the line adds 18.3 pt | The lead, 25 Dec; 18.3 pt as measured on the trip-editing branch | Nothing | 2.5 (Edit), 4.4 (Reorder) |
| R22a-4 | **Undo**: Add Stop, Move Up, Move Down, Move to Day and Remove from Trip are each one step named by that word; a move between days is one step | The lead, 25 Dec | Nothing | Section 8 (Edit) |
| R22a-5 | **The road fetch**: a trip's roads are fetched when the trip is open, whatever level or sheet size shows | The lead, 25 Dec: until now only the trip panel at medium size or larger fetched them, so a trip opened at another level or a small sheet drew its drives dashed and straight | The built behaviour (DESIGN stated no condition) | 2.5 (States: Drive times loading) |

**BUILD-PLAN**: no row names these files. The ownership check gives `IterScreens/Panel/AddStopPage.swift` and `Support/TripEditActions.swift`, `Support/DayTimelineView.swift` and `Support/StopDetailsSection.swift` to B in phase 2 (round 22a's first commit).

### Open, recorded and not ruled

Carried from round 20.

### Open, for the owner

Carried from round 20, unchanged.

### Frames

None changes. No frame draws the Add Stop page, a stop's context menu or the iPhone's Edit line.
