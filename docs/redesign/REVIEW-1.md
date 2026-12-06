# Review 1 of the Iter redesign spec

Reviewed 6 December 2026 on branch `rebuild`: DESIGN.md, BUILD-PLAN.md and the 13 wireframes, against AUDIT.md, MAPS-PARITY.md, DESIGN-STANDARDS.md, the 27.2 SDKs on this Mac (`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`, MacOSX27.2.sdk and iPhoneOS27.2.sdk) and the engine source in `Packages/Iter/Sources`. No source file or spec file was changed. Nothing was launched or built.

Positions are given in points (pt), as in the SVGs. In every PNG, pixels (px) are twice the points.

## Verdict

**Not ready to build as written, but close.** The structure, the platform choices and the map layer are sound. Every platform claim the design depends on holds in the 27.2 SDK.
**One Blocker:** "spare" time, the trip's central number, is defined three different ways, and the sample timelines do not add up.
**Fix the Blocker and the 15 Should-fix items before phase 1.** Most are a missing engine field, a missing rule or a wrong number in a wireframe, each a few lines to correct.

Counts: **Blocker 1 · Should fix 15 · Minor 16 · Note 6.**

---

## Findings

### Blocker

**B1. "Spare" has no single definition, and the sample timelines do not add up.**
- *Where:* DESIGN 1.6 E7, 4.4, 6.3, 7.1 phase table, 2.5 acceptance 2; wireframes 06, 07, 08, 10, 11.
- *Evidence:*
  - E7 defines `spareSeconds` as "time between ready-to-shoot and the window start". It does not say which instant "window start" is for each window kind (blue hour, golden hour, sunrise).
  - **Mesa Arch, wireframes 06, 10 and 11.** Leave 05:40 plus a 52 min drive gives 06:32, but the Park row reads **06:37** (06: pt 27–68, y 487; px 55–135, 960–990). Ready time 07:07 against sunrise 07:27 is 20 min, yet the status reads "Fits · **12 min** spare". No reading of the definition gives 12.
  - **Delicate Arch.** 13:30 + 1 h 28 + 50 + 20 gives ready at 16:08. Golden hour starts at 16:12, so 4 min spare is correct, and the spec's own arithmetic line says "Ready 16:08". But the stop row's time lane shows **16:12** (06: px 40–135, 1705–1740; 10: px 1705–1785, 1250; 11 at y 1607 displayed). Section 4.4 says the stop row shows the ready time, and Mesa Arch does show its ready time.
  - **Go, section 7.1.** "driving: 4 min spare **before set-up**". The 4 min is measured to the latest arrival at the trailhead (15:02), not to set-up, which starts at 15:48 after the walk.
  - **Go "late" row.** Leaving 6 min late (13:36) means arriving at 15:04, which is **2 min** past the latest arrival, not "6 min after set-up".
- *Correction:* State one definition in 4.4 and 6.3. For example: "spare = window start − (arrival + walk-in + set-up)", with the window-start event named for sunrise, sunset and night. Use the same quantity and the same words in Build, Go and notifications, then regenerate 06, 07, 08, 10 and 11 so every row adds up.
- *Not mine to decide:* which event counts as the start of a sunrise window (blue hour, golden hour or sunrise). This is the owner's call as a photographer.

### Should fix

**S1. Data the screens need that no E item adds, while rule 4 forbids other engine edits.**
- *Where:* DESIGN 1.6 ("Nothing else … changes"); BUILD-PLAN rule 4 and phase 2 worker C ("edits only if a field is missing").
- *Evidence:* four facts on the screens have no source.
  - **Week grid (module 4).** It needs three windows × seven days. `OutlookRow` carries only the best window per day (`IterFeatures/Conditions/ConditionsTypes.swift:111-125`; `ConditionsDerivation.outlookRow`, line 83, uses `bestWindow(report.daylight)`). Using `select(day:)` to fill 21 cells would move modules 3, 5 and 6 each time.
  - **"NOAA HRRR, run 17:00".** The view model only gets pre-formatted `ProvenanceLine` strings that say "run 12Z" in UTC (`IterConditions/ReportAssembler.swift:217`). `Provenance.issuedAt` exists (`IterModel/Provenance.swift:58`) but does not reach the view model.
  - **The trip sun line's "Moon 3 %".** `BuildDayHeader` has sunrise and sunset only (`IterFeatures/Build/BuildValues.swift:320-330`).
  - **Results row "39 min drive · 34 km".** `DriveTime` has minutes only, and its basis is only `.drive` or `.straightLine` (`IterFeatures/Find/FindTypes.swift:141-160`). It has no road distance and no traffic basis, so 6.1's "Drive: duration, distance, basis" cannot be met in Find.
- *Correction:* Add E15 (per-window outlook rows), E16 (a structured `issuedAt` and source on the view model's freshness lines), E17 (moon illumination in `BuildDayHeader`) and E18 (Find drive distance and basis, or a sentence saying Find rows show straight-line distance). Give each an owner in BUILD-PLAN.

**S2. The owner's goal "use military sources as much as possible" is absent.**
- *Where:* the whole of DESIGN.md and BUILD-PLAN.md. The word "military" does not appear in either.
- *Evidence:* AUDIT section 1 rates this goal **Partial**. The engine already flags military origin (`StationObservation.isMilitary`, `IterModel/SourceOrigin.swift`, `IterSourcesLive/NOAA/AviationWeather/MilitaryStations.swift`). The repository holds probes for 557th Weather Wing, NAVGEM, NRL NAAPS, JTWC and USNO (`scripts/probes/military/`).
- *Correction:* Show military origin wherever it applies: module 8 "Now at … (military airfield)", the Sources popover, and Go's station line. Add an owner decision on adding NAVGEM or NAAPS. *Not mine to decide:* which military sources to add.

**S3. Layouts are sized for a 24-hour clock only.**
- *Where:* 6.1 (the clock format follows the system); 4.4 time lane 52 pt; the regular chip at 86 pt; every wireframe.
- *Evidence:* the sample place is in Utah, where the US locale defaults to 12-hour time. "10:40 AM" in `body` semibold is about 70 pt at the default size, which does not fit the 52 pt lane even before Dynamic Type. Chips would widen unevenly and break the trailing column alignment the spec promises (principle 5).
- *Correction:* Size the lane and the chip for the widest 12-hour string, or define how the time wraps. Render one key screen in 12-hour time in phase 1.

**S4. The Apple Maps mark is covered while Go runs.**
- *Where:* 3.7 (bottom margin = small-detent height + inset + 10, "Constant"); 7.1 (Go's small detent is 188); wireframe 07.
- *Evidence:* with a 104 pt small detent the mark sits at y≈752. The Go tray's top edge is at y 678, so the mark is permanently covered, which fails G36 and checklist 47. Wireframe 07 quietly moves the mark to y 665 (px 80–310, 1320–1340), which the spec does not describe.
- *Correction:* In 3.7, take the bottom inset from the lowest resting detent of the current panel root: 104 normally, 188 (up to 260) while Go is the root.

**S5. Go calls a Tight leg "On time".**
- *Where:* 6.3; wireframes 07 and 08 (status line px 50–590, 1625–1650 in 07; y≈1112 px in 08) against 06.
- *Evidence:* the same 13:30 leg is "Tight · 4 min spare" with a warning symbol in Build, and "On time · 4 min spare" with an ok check in Go. The status is also the lowest and smallest line in the tray (footnote, line 5), although it is the line that decides whether to leave now. The owner wants important things prominent and high.
- *Correction:* In Go, show Tight when spare is under 10 min, whatever the countdown says. Move the status up to sit with line 2 or the overline.

**S6. Text is clipped, and modules have fixed heights.**
- *Where:* module heights in 2.4 (172, 178, 132, 156, 96, 200), the Next Trip card at 104, the day strip at 56; wireframes 05 and 09.
- *Evidence:*
  - The week-grid legend "Dashed: low confidence (more than 5 days out)." has its baseline at y 666 in a module ending at 668. Its descenders sit on the edge with zero padding against the 16 pt module padding of 4.6 (05: px 64–566, 1312–1336).
  - On the Mac (09) the baseline is at 533 in a module ending at 532, so the text hangs outside the module (px 680–2140, 1046–1070).
  - The Mac Sun and Moon module has 16 pt above its content and about 28 pt below it (09: px 1232–2460, 1240–1296).
- *Correction:* Make every height in 2.4 a minimum ("at least"), keep the 16 [12] padding on all sides, and regenerate 05 and 09.

**S7. The tightest layouts at the largest Dynamic Type sizes are not specified.**
- *Where:* 2.4 acceptance 6 (AX5) and section 9 (accessibility1) for the action row; 4.6 ActionTile at 56 pt fixed; the day strip.
- *Evidence:* at AX5 `caption` semibold is about 40 pt, so "Add to Trip" is over 200 pt wide. Two-of-two tiles are about 181 pt wide and fixed at 56 pt high. The day strip's 20 pt dot holds a two-digit score. The Next Trip card is fixed at 104 pt. The week grid is handled (it scrolls, with a pinned label column), and so are the timeline (the time moves above the row from AX2) and the chip (capped at AX1 with a text alternative).
- *Correction:* From AX3, show the four actions as one column of full-width rows with the label beside the symbol. Let tiles and the Next Trip card grow. Replace the day-strip dot with chip text from AX1.

**S8. Category symbols reuse window and warning symbols.**
- *Where:* 2.1 (the chips are named but have no symbols); wireframes 02 and 03.
- *Evidence:* "Arches" uses the sunrise window symbol (03: px 312–360, 296–328), and so does Mesa Arch's leading circle. "Lakes" uses the blue-hour symbol. "Waterfalls" uses a chevron (02: px 700–790, 985–1050). "Peaks" uses the warning triangle (`generate.py:98`). Goblin Valley's category circle is the night moon. A warning triangle on a category chip reads as an alert.
- *Correction:* Name one SF Symbol per category in 2.1, none shared with `WindowSymbol` or `StatusLabel`, and redraw 02 and 03.

**S9. Sample numbers disagree across frames.**
- *Where:* wireframes 02, 03, 05, 06, 07, 08 and 09.
- *Evidence:*
  - Mesa Arch from Moab is "52 min drive" in 02 and 03 (and 52 min · 51 km in 06), but "39 min drive · 34 km" in 09 (px 56–339, 425–450).
  - Mesa Arch Wed 9 sunrise is **74** in 05 (px 290–354, 1120–1170) but **78** on the Wed 9 timeline in 06 (px 584–756, 1132–1212).
  - 09 says "6 Places", but the map shows 6 pins plus a result cluster of **3** (`generate.py:675`; px ≈2230–2350, 1010–1065).
  - 08 says "2 of 2 stops left" after stop 3 is done (px 565–755, 1495–1520).
  - In 07 the "You" dot is on the road (px 300, 998) 28 min before leaving stop 3 (px 236, 1080).
  - "Eastern Sierra Autumn" runs in April, and its dates have no year although they fall in 2027 (03: px 129–540, 1295–1370; 6.1 requires the year).
- *Correction:* Use one sample data sheet for every wireframe and regenerate them. The owner reads numbers.

**S10. "Show the working" and plain-language conditions have no design.**
- *Where:* 6.2 ("Why 78: factors, each with its source", one tap away); 2.4 modules 1 to 12; DESIGN-STANDARDS 4.3 patterns 11 and 12; checklist 50.
- *Evidence:* the tap target is named, but no screen, sheet or module lays it out. `FactorRow` is kept (4.7) and used nowhere. The data exists (`WindowDetail.contributors`, `notes`, `causes`). No module carries a sentence such as "Low cloud clears by 06:30". The owner asked for "full of details" and "accurate".
- *Correction:* Add a "Why 78" sheet or disclosure under module 3 (factors, source and age per factor, confidence causes). Add a one-line generated summary to module 6, labelled as generated.

**S11. Plain runs of " · "-joined facts, which the owner dislikes.**
- *Where:*
  - 06 trip header lines 2 and 3 (px 32–525, 330–400);
  - 06 sun line "Sunrise 07:27 · Sunset 16:57 · Moon 3 %" (px 32–532, 700–725);
  - 07 status "On time · 4 min spare · live sky 82, rising";
  - the Results foot (09: px 52–525, 1080–1130);
  - the Next Trip card's last two lines (02).
- *Evidence:* the owner's own words ("dislikes plain runs of text items"). Modules 5 and 6 already show the better pattern: labelled values in aligned columns.
- *Correction:* Turn these into labelled pairs on aligned tabular columns, or into the light bar's own labels. Keep a dot-joined line only for secondary second lines.

**S12. File-ownership gaps in BUILD-PLAN.**
- *Evidence:*
  - **Phase 1.** No worker owns `project.yml` or `project-ios.yml`. The app targets list package products one by one (`project.yml` lines 73–90), so the new `IterMap` product cannot be linked.
  - **Phase 1.** M must add `-IterPerfPins` and `-IterPerfScript`, but `LaunchOptions.swift` belongs to N.
  - **Phase 2.** `IterScreens/Panel/PanelRoot` and any shared `Panel/` helpers have no owner.
  - **Phase 2.** E8 changes `IterUI` text (`Text/TripText`), but no phase 2 worker owns `IterUI`.
- *Correction:* Give `project*.yml` to I or A in phase 1, the switches to N with M as the consumer, `PanelRoot` to X, and `Text/TripText` to B in phase 2.

**S13. Phase 1 worker M carries too much.**
- *Where:* BUILD-PLAN phase 1, wave A.
- *Evidence:* one worker builds the `MKMapView` host for two platforms, the annotation classes and bitmap cache, clustering, overlays, the control cluster, the insets and the perf harness. Two gates (the map gate and P6/P7) depend on all of it, and S and both shells wait on it.
- *Correction:* Split the work into M1 (iOS host, annotations, clustering, perf harness, P6/P7) and M2 (Mac host, overlays, controls, insets, the mark check).

**S14. P6 is a hard gate measured on the simulator.**
- *Where:* DESIGN section 10, P6; BUILD-PLAN phase 1 gates.
- *Evidence:* "p95 ≤ 16.7 ms … Run on the headless iOS simulator for every phase". Simulator frame times reflect the Mac's GPU, not an iPhone, and the spec itself calls them a "run-to-run comparison". An absolute gate on them can pass a phone that hitches, or fail a fine one.
- *Correction:* On the simulator, gate on regression against the phase 1 baseline. Keep the absolute 16.7 ms number for the real-device Instruments run before release.

**S15. Overrule 5's stated reason is incomplete.**
- *Where:* DESIGN 0.3 row 5; BUILD-PLAN risk 3.
- *Evidence:* "`.searchable` needs a navigation bar and puts a title row above the field". The iOS 27.2 SDK declares `SearchFieldPlacement.toolbarPrincipal`, available from iOS 15 (SwiftUI.swiftinterface:11782), which puts the field in the bar's principal slot instead of under a title. The sheet's content is already a `NavigationStack` (1.2), so the bar exists anyway. A hosted `UISearchBar` may still be the better choice, but this alternative was not considered.
- *Correction:* Record `.searchable(placement: .toolbarPrincipal)` as the first fallback in risk 3, ahead of the navigation-bar drawer, and try both in phase 1 K1 and K2.

### Minor

- **M1. Saved places on Home are drawn as score plates.** Wireframes 01 and 02 (px 88–192, 270–330; 248–352, 530–590; 412–516, 428–488) draw them with a bookmark badge, but 3.2 says a saved place that is not a result is a 28 pt circle with its category symbol. One of the two must change. *Not mine to decide:* whether saved places carry scores on the map.
- **M2. Day words are missing under chips.** The 04 saved row (px 668–772, 488–544) and the 10 sidebar Saved Places (px 464–560, 522–730) show sunrise-tomorrow chips with no day word, against 2.1 acceptance 4.
- **M3. A "now" tick is drawn on tomorrow's light bar.** 05 (px 578–582, 800–848) and 09 (px ≈1140–1146, 638–672) show it, but 4.5 draws the tick only on today.
- **M4. A moonrise line is drawn at 3 % illumination.** 09 (`generate.py:668`; px ≈1800–2060, 935–1100) draws it almost on top of the sunrise line, but 3.4 draws moon lines only above 10 %.
- **M5. The low-confidence pin is not dashed.** In 09 the "29" pin for Aztec Butte (px ≈2160–2270, 530–600) has a solid outline, while its row chip is dashed (3.2, C2).
- **M6. Two controls show in the wrong state in 09 and 10.** In 09, Search This Area shows while the searched area is fully on screen (px 40–575, 304–355), against 2.3. In 09 and 10 the compass shows (09: px ≈2470–2530, 1380–1445) although the map is not rotated, against 3.5.
- **M7. Timeline rows disagree with 4.4.** The readiness line of 2.5 is missing in 06 (between px 400 and 436) and in 11. In 10 and 11, a "Walk out 50 min" row followed by a drive with no leave row (10: px 1848–2018, 1320–1400) is a row type 4.4 does not define. Add a Walk-out row to 4.4 or remove it.
- **M8. The stop plate overlaps its module.** The 26 pt plate centred on the spine at x 84 (with a 2 pt stroke, it ends at x 98) overlaps the stop module, which starts at x 94, by 4 pt. Seen in 06 (px 142–196, 1144–1198), 10 and 11.
- **M9. Uneven spacing in the Go status line.** "On time" ends at x≈88 and the next "·" starts at x 100.5, a 12 pt gap where the other separators are about 4 pt (07: px 177–201, 1620–1650; 08 at y≈1112 px).
- **M10. Pixel defects.**
  - 04: the text caret is drawn through the "a" of "mesa" (px 181–185, 190–228).
  - 12: the caption "… rectangular 160 × 72" is clipped at the canvas edge (px 650–804, 980–1005).
  - 12: the Lock Screen strip is not proportional to time. 28 min spans 47 pt, 88 min spans 101 pt and 74 min spans 95 pt (marks at x 52, 100, 201, 296 pt).
  - 07: the route line runs through the "Delicate Arch" label (px 585–600, 400–440).
  - 10 and 11: the day's legs are drawn through the lodging pin as one line, so leg order is unreadable (10: px ≈1290–1300, 770–810).
- **M11. Format and vocabulary drift.**
  - 05 and 09 say "Sky at Sunrise · **Tue** 07:00" for tomorrow; 6.1 says "tomorrow".
  - 13 says "Stale **·** as of 06:29" and 6.1 says "Stale**,** as of".
  - 13 says "No forecast **yet**" and 6.3 says "No forecast".
  - 13 shows "Estimated" with the info symbol, but 6.3 gives it the warning role.
  - 13 draws the no-forecast "–" as a heavy bar (px 172–198, 236–248).
  - "in 19 weeks" (03) is not a duration form in 6.1.
  - "With traffic" means live traffic in 6.3, but 06 uses it for a leg two days ahead.
  - `DriveBasis.label` says "Typical" and the spec says "Typical traffic". The spec's words should win, and the plan should say so.
- **M12. The spec contradicts itself.**
  - 2.4 acceptance 4 ("exactly one display-size number on the card") fails against the spec's own large header chip plus the module 3 countdown. Checklist 23 admits this.
  - 2.4 acceptance 6 says the action row changes at AX5; section 9 says at accessibility1.
  - P1 is "≤ 430 ms" in DESIGN but "≤ 434 ms" in BUILD-PLAN phase 0.
  - Checklist 37 says week-grid cells are 44 pt targets, but three 44 pt rows cannot fit the 178 pt module, and the wireframe's row pitch is 32 pt.
- **M13. API details to correct** (see table 3): `MKMapView.showsTraffic` is deprecated, so set it on `MKStandardMapConfiguration`; Driving's "rest areas" is `.restArea`, which needs 27; `visibilityPriority` is macOS 26.1, not [27+]; `showsZoomControls` and `showsPitchControl` are macOS-only.
- **M14. BUILD-PLAN details.**
  - `--device "iPad Pro 11-inch"` matches no device type on this Mac (the types are "iPad Pro 11-inch (M4)" and "(M5)").
  - Deletions not listed: `IterScreens/Go/GoPermissionRow.swift` and `Sections/GoAlertsSection.swift`, `GoConditionsSection.swift`, `GoFreshnessNote.swift` ("ported", but neither kept nor deleted); `IterFeatures/Find/FindModel+QuickChoices.swift`. `Mac/Sources/App/SmokeSwitches.swift` still reads `-IterSection`, which phase 2 removes.
  - P15 ("a hosted test counts `GlassEffectContainer` hosts") has no method: SwiftUI containers cannot be enumerated. Use a debug counter in the two wrapper views.
- **M15. Missing states and frames.** No state is given for an imagery layer that fails or is out of date, or for Look Around or What's Here failing. There are no frames for the iPad Go tray, the Mac docked card, Mac at 761 × 600, or iPhone landscape.
- **M16. Some sample geography looks wrong.** The return leg from Delicate Arch to Moab is "12 min · 8 km" (10, 11); the real distance is roughly three times that. Check the sample against a real route.

### Note

- **N1.** G31 asks for the iPhone search field at the bottom. The spec puts it at the top of the sheet, which is at the bottom of the screen at the small detent. This is acceptable and matches Maps, but it is not listed as an overrule.
- **N2.** Two departures from MAPS-PARITY section 3 are deliberate but not listed in 0.3: item 11 (swiping the card down steps back; the spec says swiping never navigates) and item 9 (the card replaces the list "without pushing"; the spec pushes).
- **N3.** O14 (saved places group with each other) knowingly departs from parity item 22 ("never clustered away"). It is correctly left as an owner decision.
- **N4.** Decisions that are not the reviewer's: the window-start event for spare (B1), which military sources to add (S2), the 12- or 24-hour default for the samples (S3), and whether saved pins show scores (M1).
- **N5.** The 9 pt "Legal" text in the wireframes stands in for the system's drawing; it is not an Iter type size.
- **N6.** I did not recompute the contrast ratios in 5.5.

---

## Table 1. Coverage of the ask

### MAPS-PARITY section 3 (the parity set)

| # | Item | Status | DESIGN section and note |
|---|---|---|---|
| 1 | One live map | Met | 0.2-1, 3.1, 3.7 acceptance 1 |
| 2 | Selection survives the sheet | Met | 1.2 (pin tap keeps the detent), 2.4 small-detent line |
| 3 | Map frames around the sheet | Met | 3.6 rules 3–5, 3.7 framing area |
| 4 | Apple logo and Legal link | Partly | 3.7. Breaks while Go is the root (S4) |
| 5 | Suggests while typing | Met | 2.2, E2, E4, P4 |
| 6 | Results on map and list at once | Met | 2.3 |
| 7 | Natural features | Met | E3 |
| 8 | Nearby chips | Partly | 2.1 chips. What a tap does (fill the visible map, leave the field showing the chip's name) is only in BUILD-PLAN phase 3 |
| 9 | Place card in the same surface | Partly | 2.4. Pushes rather than replaces (N2) |
| 10 | Header actions | Met | 2.4 module 2 (fills, not glass, correctly per G5) |
| 11 | Back and close one level | Partly | 1.2, section 8. Swipe-down deliberately does not navigate (N2) |
| 12 | Touch and hold drops a pin | Met | 2.9 |
| 13 | Moving a pin | Met | 2.9 |
| 14 | Map controls in Maps' position | Met | 3.5 (Mac has 2D/3D, no tilt slider) |
| 15 | Map style chooser | Met | 2.7, section 8 (a system menu, not a glass chooser) |
| 16 | Look Around | Met | 2.4 module 10, 2.9 |
| 17 | Route preview | Partly | Lines and per-leg time; no alternates or steps (O9) |
| 18 | Leave-at and arrive-by first-class | Met | 2.5, 4.4 (arithmetic wrong, B1) |
| 19 | Avoid tolls and highways | Missing | O9, an owner decision |
| 20 | Navigate hands off the whole day | Partly | E9 waypoints; no avoid choices (O9) |
| 21 | Recents | Met | E5, 2.1 |
| 22 | Saved places never clustered away | Partly | 3.3-3, O14 groups them with each other |
| 23 | Clustering without flicker | Met | 3.3, P6, P7 (gate method, S14) |
| 24 | Mac keyboard parity | Met | Section 8 |
| 25 | Share opens the real place | Met | 2.4 ShareLink; BUILD-PLAN phase 3 K (`place-id`) |
| 26 | Location button before permission | Met | 2.11 |
| 27 | Offline honesty in Go | Met | 7.1, 2.11 |
| 28 | Dark and light together | Partly | Implied (pin cache keyed by colour scheme); no acceptance test |

### DESIGN-STANDARDS 4.3 (Flighty patterns that transfer)

| # | Pattern | Status | Where |
|---|---|---|---|
| 1 | Day as one timeline | Met | 4.4 |
| 2 | Tight leg flagged with arithmetic | Met | 4.4, 2.5 acceptance 2 (numbers wrong, B1) |
| 3 | Countdown to the next light window | Met | 2.4 module 3, 7.1 |
| 4 | Leave-by worked backward | Met | E7, 2.4 module 2a |
| 5 | Two-stage leave alert updated by traffic | Met | 7.3 |
| 6 | Deltas against the plan | Partly | 2.5 strikes old values for 4 s only; notifications say "(was …)" |
| 7 | Phase-based disclosure | Partly | 7.1; the Go tray at small is four lines (checklist 52) |
| 8 | Departure-board row | Met | 4.3, 4.4 |
| 9 | Live Activity per day | Met | 7.2 |
| 10 | Minimal presentation that survives offline | Met | 7.2 |
| 11 | Show the working ("Why 82") | Partly | Named in 6.2, never designed (S10) |
| 12 | Plain-language conditions | Missing | S10 |
| 13 | Freshness stamp on every number | Partly | Cards yes; timeline chips carry no age |
| 14 | Status as word, icon and colour | Met | 4.2, 6.3 (drift, M11) |
| 15 | Ambient context below the answer | Met | 2.4 modules 5 and 9 |
| 16 | Card snaps with a haptic | Met | 5.4 (deliberately not added; unverified whether the system gives one) |
| 17 | Shareable trip ETA | Missing | Not mentioned (DESIGN-STANDARDS says "later") |
| 18 | One flourish | Missing | The finished summary is text only |
| 19 | Widgets in tinted and clear | Met | 7.2, 7.4 |

### The owner's November goals

| Goal | Status | Where |
|---|---|---|
| Four stages (find, conditions, trip building, trip mode) | Met | Sections 2 and 7 |
| AI search | Met | 2.2 Ask Iter row, 2.4 module 11 citations |
| Google, Reddit and other sources | Partly | O15: off and "Not set up" until the owner gives credentials |
| Good free sources | Met | Sources popover, FreshnessLine, attributions; radar waits for a licence (O8) |
| Military sources as much as possible | **Missing** | S2 |
| Trip mode with ETA | Met | 7.1 |
| Leave times | Met | 7.1, 7.3 (the definition needs fixing, B1) |
| Current weather | Met | 7.1 large detent, 2.4 module 8 |
| Forecasting | Met | 2.4 modules 3, 4, 6, 7 |
| Live sky index | Met | 7.1 medium detent, 7.2, module 8 |

## Table 2. The checklist (DESIGN-STANDARDS section 6): my run against the designer's

"Agree" means my answer is the same as DESIGN.md section 12. Where I disagree, the reason is given.

| # | My answer | Agree? | Reason when not |
|---|---|---|---|
| 1 | Yes | Agree | |
| 2 | Yes | Agree | |
| 3 | Yes | Agree | |
| 4 | Yes | Agree | |
| 5 | Yes | Agree | |
| 6 | Yes | Agree | |
| 7 | Yes (render) | Agree | |
| 8 | Yes | Agree | |
| 9 | Yes | Agree | |
| 10 | Yes | Agree | |
| 11 | Partly | **Disagree** | Panel modules and tiles use fixed radii (16, 14, 12) inside a sheet whose corner is not 16 + inset. The spec calls them "fixed content shapes", which is defensible, but the honest answer is "Partly, by choice", not "Yes" |
| 12 | Yes | Agree | |
| 13 | Yes | Agree | |
| 14 | Partly | **Disagree** | G16 asks for a shortcut for every toolbar command; Share has none. "As in Maps" is a reason, not a yes |
| 15 | N/A | Agree | |
| 16 | Yes | Agree | |
| 17 | Yes | Agree | |
| 18 | Yes | Agree | |
| 19 | Yes by rule (render) | Agree | |
| 20 | Yes | Agree | |
| 21 | No as written | **Disagree** | Fixed heights for the action tiles, modules, day strip and Next Trip card; 12-hour time in the 52 pt lane (S3, S6, S7) |
| 22 | Yes | Agree | |
| 23 | Yes per module | Agree, with a note | It passes per module, but the spec's own 2.4 acceptance 4 says "per card" and fails (M12) |
| 24 | Yes | Agree | |
| 25 | Yes by rule | Agree | |
| 26 | Not recomputed | — | N6 |
| 27 | Mostly | **Disagree** (minor) | Wireframe 09's low-confidence pin has no dash (M5) |
| 28 | Yes | Agree | |
| 29 | Partly | **Disagree** (minor) | `map/*`, `route/*`, `sky/*` and the ramp have no HC pair listed; only accent, secondary text and status do. "Optional" pairs leave this open |
| 30 | Yes | Agree | |
| 31 | Yes | Agree | |
| 32 | Yes | Agree | |
| 33 | Yes | Agree | |
| 34 | Yes | Agree | |
| 35 | Yes | Agree | |
| 36 | Yes | Agree | |
| 37 | Partly | **Disagree** | "26 pt chips inside 44 pt cells" cannot fit three rows in the 178 pt module; the wireframe pitch is 32 pt (M12) |
| 38 | Yes | Agree | |
| 39 | Yes | Agree | |
| 40 | Yes | Agree | |
| 41 | Render | Agree | |
| 42 | Yes | Agree | |
| 43 | Yes | Agree | |
| 44 | Render | Agree | |
| 45 | Yes | Agree | |
| 46 | Yes | Agree | |
| 47 | No as written | **Disagree** | The mark is covered by the 188 pt Go tray (S4) |
| 48 | Yes by rule | Agree | |
| 49 | Yes | Agree | |
| 50 | Partly | **Disagree** | The "Why 78" destination is not designed (S10) |
| 51 | Partly | **Disagree** (minor) | Timeline deltas vanish after 4 s; only notifications keep "(was …)" |
| 52 | Partly | Agree | |
| 53 | Yes | Agree | The mechanism is right; the numbers are wrong (B1) |
| 54 | Yes | Agree | |
| 55 | Yes | Agree | |

## Table 3. Platform claims and APIs against the 27.2 SDK

Checked by reading the `.swiftinterface` files and MapKit headers in iPhoneOS27.2.sdk and MacOSX27.2.sdk. No code was run.

### The designer's overrules

| Claim | Result | Evidence |
|---|---|---|
| SwiftUI MapKit has no tile overlay, so the map must be `MKMapView` | **Confirmed** | No "tile" symbol in `_MapKit_SwiftUI` (iOS or macOS). Only `mapOverlayLevel` mentions overlays |
| SwiftUI MapKit has no clustering; MapKit's own clustering is the way | **Confirmed** | No "cluster" symbol in `_MapKit_SwiftUI`. `MKAnnotationView.clusteringIdentifier`, `displayPriority` and `collisionMode` exist from iOS 11 / macOS 10.13; `zPriority` and `selectedZPriority` from iOS 14 / macOS 11 |
| Hosted `UISearchBar` instead of `.searchable` | **Reason incomplete** (S15) | `SearchFieldPlacement.toolbarPrincipal` (iOS 15+) exists. Which looks right inside the sheet cannot be settled without running |
| No system floating panel on iPad at 26.0 | **Confirmed** | `presentationPlacement(_:)` and `PresentationPlacement` are `@available(anyAppleOS 27.0)`; `.leading` is macOS-unavailable |
| No base-map feature selection on Mac | **Confirmed** | `selectableMapFeatures` and `MKMapFeatureOptions` are `API_UNAVAILABLE(macos)`; `MKMapItemRequest(mapFeatureAnnotation:)` is macOS-unavailable; SwiftUI `Map(selection: Binding<MapFeature?>)` and `mapFeatureSelectionContent` are `@available(macOS, unavailable)` |

### Other APIs the spec names

| Claim | Result | Evidence |
|---|---|---|
| `MKStandardMapConfiguration(elevationStyle:emphasisStyle:)`, `MKHybridMapConfiguration(elevationStyle:)`, `MKImageryMapConfiguration` | Confirmed | Headers |
| `showsTraffic = true` (3.1, Driving) | **Wrong place** | The `MKMapView.showsTraffic` property is `API_DEPRECATED("Use showsTraffic on respective MKMapConfiguration")`. Set `MKStandardMapConfiguration.showsTraffic` |
| Explore POI filter categories | Confirmed | castle, fortress, hiking, landmark and nationalMonument are iOS 18 / macOS 15; scenicView, visitorCenter, rangerStation, restArea and picnicArea are 27.0, correctly marked [27+] |
| Driving POIs include "rest areas" | **Not marked [27+]** | `MKPointOfInterestCategoryRestArea` is `API_AVAILABLE(ios(27.0), macos(27.0))` |
| Built-in controls off (`showsCompass`, `showsUserTrackingButton`, `pitchButtonVisibility`, `showsZoomControls`, `showsPitchControl`) | Confirmed, with a caveat | `showsZoomControls` and `showsPitchControl` are `API_UNAVAILABLE(ios)` and need `#if os(macOS)`; the rest are iOS 17 / macOS 14 or older |
| Location Off → Follow → Heading on iOS; Off → Follow on Mac | Confirmed | `userTrackingMode` exists on macOS 11+; `FollowWithHeading` is macOS-unavailable |
| `setVisibleMapRect(_:edgePadding:animated:)`, `annotations(in:)`, `dequeueReusableAnnotationView(withIdentifier:for:)` | Confirmed | Both platforms |
| `MKTileOverlay` `canReplaceMapContent`, `minimumZ`, `maximumZ`; `.aboveRoads` / `.aboveLabels` | Confirmed | Headers |
| `resultTypes` `.physicalFeature`, `regionPriority` (E3); completer `titleHighlightRanges` | Confirmed | iOS 18 / macOS 15; highlight ranges long-standing |
| `mapItemDetailSheet(item:displaysMap:)`, `mapItemDetailPopover(item:…)` | Confirmed | iOS 18 / macOS 15, both platforms |
| `lookAroundViewer(isPresented:initialScene:)` on iOS; `MKLookAroundViewController` on Mac | Confirmed | `lookAroundViewer` is `@available(macOS, unavailable)`; the controller is macOS 13+ |
| `NSView.additionalSafeAreaInsets` (Mac mark placement) | Property confirmed (macOS 11) | Whether MapKit moves its mark by it **cannot be settled without running** (the spec says so) |
| iPhone mark via `directionalLayoutMargins` | **Cannot be settled without running** | Not stated in any header |
| Glass APIs: `glassEffect`, `GlassEffectContainer`, `glassEffectTransition(.materialize)`, `glassEffectID`, `.glassProminent`, `backgroundExtensionEffect` | Confirmed | iOS 26 / macOS 26 |
| `Button(role: .close)`, `ToolbarSpacer` | Confirmed | 26.0 |
| `ConcentricRectangle`, `.rect(corners: .concentric, isUniform:)` | Confirmed | 26.0 |
| `toolbarTitleDisplayMode`, `inspectorColumnWidth`, `presentationBackgroundInteraction`, `buttonBorderShape(.circle)` | Confirmed | iOS 16.4 to 17 |
| `matchedTransitionSource`, `.navigationTransition(.zoom(sourceID:in:))` on iOS only | Confirmed | Zoom is macOS-unavailable, consistent with the spec |
| `visibilityPriority` marked [27+] | **Imprecise** | `@available(iOS 27.0, macOS 26.1)`. On the Mac toolbar, where it is used, 26.1 is enough |
| `accessibilityPrefersCrossFadeTransitions` [26.4] | Confirmed | iOS and macOS 26.4 |
| `Text(.currentDate, format: .offset(to:allowedFields:maxFieldCount:))` (7.2, unverified item 4) | Partly settled | iOS 18. The declaration has a `sign:` parameter (`NumberFormatStyleConfiguration.SignDisplayStrategy`), so the sign concern can be handled with `.never`. The exact text output still needs a run |

### Claims that cannot be settled without running code

- `.medium` is unavailable in compact height.
- The background interaction of the sheet reaches a hosted `MKMapView`.
- Height and focus behaviour of a hosted `UISearchBar` in the sheet.
- How `mapItemDetailSheet` looks over the persistent sheet.
- MapKit clustering at 2,000 pins.
- Whether many `.required` annotations (stops, saved places, leg labels, the dropped pin) keep the P7 overlap under 2 pt. Required views never hide.
- Glass legibility over satellite imagery.

## Table 4. Data behind the figures on the screens

| Figure | Provided by (file and symbol) | Status |
|---|---|---|
| Cloud by level | `IterFeatures/Conditions/ConditionsTypes.swift` `HourRow.cloudLow/Mid/High`, `CloudHour` | Exists |
| Visibility | `HourRow.visibilityKm` | Exists |
| Wind speed, direction, gust | `HourRow.windMs`, `windDirDeg`, `gustMs` | Exists |
| Rain, temperature | `HourRow.precipChance`, `precipMm`, `tempC` | Exists |
| Station observation and its age | `StationObservation` (`stationID`, `stationName`, `distanceKm`, `ageSeconds`, `isMilitary`) | Exists (military flag unused, S2) |
| Live sky, rising | `IterSky/LiveSkyIndex.swift` `LiveSkyReading.score`, `forecastScore`, `trend`, `age`; Go: `IterGoActivity/GoSnapshot.swift` `GoSkyInfo.liveScore`, `forecastScore`, `trend`, `asOf` | Exists |
| Sun and moon azimuths | `CompassDay.sunrise/sunset/moonrise/moonset` (`EventPoint.azimuth`); `CompassReadout.sun` | Exists |
| Moon phase | `CompassDay.moonIllumination`, `moonPhaseName` | Exists |
| Milky Way best time and bearing | `MilkyWayInfo.bestWindow`, `peakAzimuth` | Exists |
| Horizon ("clears the ridge 12 min after") | `HorizonInfo.shortened[].lostSeconds` | Exists |
| Second-source comparison | `ComparisonInfo.maxCloudDifference`, `disagrees` | Exists |
| Confidence | `HeadlineScore.confidence`, `WindowDetail.confidence`, `causes` | Exists |
| Forecast run and age ("run 17:00 · 42 min ago") | `Provenance.issuedAt` exists (`IterModel/Provenance.swift:58`), but the view model only exposes strings formatted "run 12Z" (`IterConditions/ReportAssembler.swift:217`) plus `generatedAt` | **Partly. Not in E1–E14 (S1)** |
| A week of light scores (3 × 7) | `OutlookRow` gives the best window per day only (`ConditionsDerivation.outlookRow`) | **Missing. The spec says "extended" but no E item (S1)** |
| Traffic-aware and typical drive times (trip) | `IterFeatures/Build/BuildValues.swift` `DriveBasis.trafficAware(departing:)`, `.typical`, `.estimate`, `.sample` | Exists (label words differ, M11) |
| Drive time and distance in Find | `FindTypes.swift` `DriveTime` (minutes; `.drive` or `.straightLine`) | **Partly. No road distance, no traffic basis; not specified (S1)** |
| Park and walk-in times | `BuildStop.parkAt`, `walkInMinutes`, `setUpBufferMinutes`, `shootUntil` | Exists |
| Arrive time, spare, Tight | none today | Added by **E7** (definition unclear, B1) |
| Day light spans for the light bar | none today | Added by **E7** |
| Moon % in the trip's sun line | `BuildDayHeader` has sunrise and sunset only | **Missing; not in E7 (S1)** |
| Offline pack time | `BuildPackState.ready(builtAt:)` (`BuildModel+Conditions.swift:121-130`); `GoFreshness.packBuiltAt` | Exists |
| Score chip day, end, band, age, source | `FindScore` has kind, start, value, confidence | Added by **E6** |
| "5 sources searched in 2 s" | `FindTypes.swift` progress (`done`, `total`, `elapsed`) | Exists |
| "Confirmed · 2 sources" | `PlaceCard.verification`, `sourceNames` | Exists |
| Go ETA, its age, next-best option | `GoDriveInfo.arrival`, `asOf`; `GoFreshness.etaAsOf`; `GoAlternativeInfo` | Exists |
| Go weather here and at the stop, with station | `GoWeatherInfo` (temperature, cloud, visibility, rain chance, wind speed, `stationName`, `asOf`) | Exists (no wind direction or gust) |
| "Why 78" factors | `WindowDetail.contributors`, `notes`, `causes` | Exists; no screen designed (S10) |
| Imagery valid time and attribution | `IterSourcesLive/Imagery/*` | Added by **E10** |
| Recents | none today | Added by **E5** |

## What I could not check

- Nothing was run: no app launch, no build, no simulator.
- Every behaviour listed under "cannot be settled without running code" in table 3.
- The contrast ratios in DESIGN 5.5 (not recomputed).
- Real glass, motion, haptics and real-device performance.
- Whether the trip totals for days other than Wed 9 add up ("9 h 57 min driving · 698 km" needs data for the other three days, which no frame shows).
- The real-world accuracy of the sample sun and moon times beyond a plausibility check.
