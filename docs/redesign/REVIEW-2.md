# Review 2 of the Iter redesign spec: re-test after REVIEW-1

Reviewed 6 December 2026 on branch `rebuild`. In scope: the revised DESIGN.md (including "Changes after REVIEW-1"), the revised BUILD-PLAN.md, RIG.md, wireframes/SAMPLE-DATA.md with its dump (`sample-dump-output.txt`), and the 14 re-exported PNGs.

Checked against the engine source:
- `IterSky/LightEngine.swift`
- `IterPlan/Schedule/Scheduler.swift` and `SchedulerWindows.swift`
- `IterPlan/Live/LiveSchedule.swift`
- `IterGoActivity/GoSnapshotSamples.swift`

Nothing was edited apart from this file. Nothing was run or launched.

Where pixel positions are given, they are in the PNG's own pixels (twice the points). Positions read from the SVG source are marked "pt".

## Verdict

**Ready to start phase 1. Not ready for phase 2 until the six Should-fix items below are closed.** Phase 1 renders the screens on sample data and does not depend on most of them; S4 is the exception (see the counts line).
**B1 is fixed.** DESIGN.md 6.4 matches the engine line for line, and every time on every timeline and Go frame adds up from SAMPLE-DATA.md in the 12-hour format. Three holes remain in the definition: stops with no fixed time, Go's fit word, and walk-in time in Go's "Late".
**No Blocker remains.** What remains is three gaps in the definition, one ordering error in the plan, one double owner, and one clipped and contradictory frame.

Counts of what remains: **Blocker 0 · Should fix 6 · Minor 16 · Note 3.** One Should-fix item (S4) has to be settled before phase 1's worker N starts.

---

## 1. B1 re-test

### 1.1 Does 6.4 say what the code does?

| 6.4 claim | Code | Result |
|---|---|---|
| Golden morning runs from sunrise to the sun at +6°; golden evening from +6° on the way down to sunset; blue evening from sunset to civil dusk; blue morning from civil dawn to sunrise; night from astronomical dusk for 3 h, or to dawn if sooner | `LightEngine.geometry` (the `add(.goldenMorning, sun.sunrise, sun.goldenMorningEnd …)` calls, and the rest) | **Confirmed.** Polar fallbacks are omitted from the table; that is acceptable |
| A stop's window is `sessionWindow(for:kind:on:)` chosen by `Stop.session` | `Scheduler.sessionWindows(for:engine:)` | **Confirmed.** It uses the geometric span, not the terrain-shortened span |
| Ready is the window's start; set-up begins at start − set-up buffer; park at set-up − walk-in, or at the stop's fixed arrival | `Scheduler.timing(for:trip:window:)` | **Confirmed** |
| Leave by = park time − drive, with no margin | `run`: `leaveBy = constraint − leg.seconds` | **Confirmed** |
| Free to leave = window start + dwell, else the window's end; nil after an overnight lodging | `Scheduler.departAt` | **Confirmed** |
| Spare = leave-by − the previous stop's free-to-leave time; a negative value is `.driveDoesNotFit` | `run`: `driveDoesNotFit(shortBySeconds: freeAt − leaveBy)` | **Confirmed for light stops and fixed-time stops. Incomplete otherwise:** see S1 |
| Go's safety margin is 5 min + 10% of the drive, applied to every stop | `LiveSchedule.safetyMargin` = `300 + 0.1 × drive`; applied to planned legs too | **Confirmed** |
| Go's leave-by = park time − drive − margin | `LiveSchedule.make`: `lb = arriveBy − drive − margin` | **Confirmed** |
| Spare in Go = `StayCost.latestDeparture` − `plannedDeparture` | `stay`, which exists **only while you are at a stop** | **Confirmed, but only at a stop:** see S2 |
| "Late: leaving now you would reach the car after `setUpBy`" | `arrival > setUpBy`, where `arrival` is when you reach the **car park** | **Confirmed in the code, but the consequence is hidden:** the walk-in is not counted. See S3 |
| "The design adds nothing to [the scheduler]" | E8 edits `Scheduler.swift` | **Contradiction:** see M13 |

### 1.2 Every time recomputed from SAMPLE-DATA.md under 6.4

Mesa Arch and Delicate Arch on Thursday 10 December (frames 06, 10, 11). The engine values are from the dump. A displayed time is the engine's instant cut to the minute.

| Row | Arithmetic | Engine | Frames |
|---|---|---|---|
| Leave the lodging | Mesa Arch park time − drive (2,302 s) | 06:17:25 | 6:17 AM ✓ |
| Park | 06:17:25 + 38:22 | 06:55:47 | 6:55 AM; 6:17 to 6:55 is the 38 min shown ✓ |
| Set up | + walk-in 10 min | 07:05:47 | 7:05 AM ✓ |
| Window starts | + set-up 20 min | 07:25:47 | 7:25 AM ✓ (sunrise on Thursday is 7:25) |
| Free to leave | the window's end | 08:07:06 | 8:07 AM ✓ |
| Spare | 14:08:08 − 08:07:06 = 6 h 01 min 02 s | 21,661 s | "Spare 6 h 01 min" ✓; Fits (10 min or more) ✓ |
| Leave Mesa Arch | Delicate Arch park time − drive (3,396 s) | 14:08:08 | 2:08 PM ✓ |
| Park | 14:08:08 + 56:36 | 15:04:44 | 3:04 PM; 2:08 to 3:04 is the 56 min shown ✓ (the leg alone would round to 57; the 6.1 rule covers this) |
| Set up | + walk-in 50 min | 15:54:44 | 3:54 PM ✓ |
| Window starts (sun at +6°) | + set-up 20 min | 16:14:44 | 4:14 PM ✓ |
| Sunset (the window's end) | | 16:56:21 | "sunset 4:56 PM" on the card ✓. The light bar above says **4:58 PM** (S6) |
| Day's driving | 38 + 56 | | 1 h 34 min ✓, **but only once E8 is in** (M13) |
| Go's leave-by, first leg | 06:17:25 − (300 + 230.2 s = 8 min 50 s) | 06:08:35 | 6:08 AM ✓ |
| Go's leave-by, second leg | 14:08:08 − (300 + 339.6 s = 10 min 40 s) | 13:57:28 | 1:57 PM ✓ |
| Trip total | the eight legs' shown durations: 7 + 134 + 188 + 23 + 38 + 56 + 126 + 25 = 597 min; the engine's sum is 35,807 s | | 9 h 57 min ✓ both ways; 433 mi = 696.3 km ✓ |

Go: the `GoSample.leaveSoon` fixture (frames 07, 08, 12). "Now" is 4:30 PM.

| Figure | Arithmetic | Frames |
|---|---|---|
| Set up by, park by | 18:42 − 20 = 18:22; − walk-in 8 = 18:14 | Used in the 7.1 arithmetic line ✓ |
| Margin | 5 + 0.1 × 80 = 13 min | ✓ |
| Leave by | 18:14 − 80 − 13 = 16:41 | "by 4:41 PM today" ✓; "11 min" from 4:30 ✓; Nearly time, since it is within 15 min ✓ |
| Arrive | 16:41 + 80 = 18:01 | 6:01 PM ✓ |
| Lock Screen strip | 162 min from now; leave at 11, arrive at 91, blue hour at 132 | Marks at x 110, 443, 614 px against 115, 447, 617 px expected (within 5 px) ✓ |
| Ages | sky as of 16:26 is 4 min old; the KCNY observation at 16:24 is 6 min old | ✓ |
| 7.1 driving row | 18:14 − 18:01 = "13 min before you need to park" | ✓ |
| 7.1 late row | parks 6:28 PM, which is 6 min after set-up (6:22) | The figure is right for the engine, but you reach the spot at 6:36 PM, **14 min late**. The sentence "6 min after set-up should begin" is wrong (S3) |
| 7.1 leave-now row | You become late when you leave after set-up − drive = 17:02. At the start of "Leave now" (16:41) that is **21 min** away | The frame shows "9 min" (S3) |
| Blue hour 6:42 PM | The fixture sets sunset at 18:20 and blue hour 22 min later. `LightEngine` starts blue evening **at sunset** | M1 |

Library, results and place card (frames 01 to 05, 09, 14):
- Countdowns: 21 h 24 min to 3:44:21 PM tomorrow ✓; 13 h 04 min to 7:24:09 AM ✓.
- Drive times are `Leg.estimate` (straight line × 1.3 at 70 km/h): 44.8 km gives 38 min ✓, 25.3 km gives 22 min ✓, 130.8 km gives 1 h 52 min ✓.
- Unit conversions: 11 mi, 11 mph, 19 mph, 32°F and 6,102 ft ✓.
- Bearings: 119° ESE, 241° WSW, 125° SE and wind from 248° WSW ✓.
- The week grid in 05, 09 and 14 matches the sheet cell for cell, including which cells are dashed ✓.

**Result: no displayed time is off under 6.4.** The two figures that are wrong are the words in the late and leave-now rows (S3) and the sunset label on the trip light bar (S6).

---

## 2. Findings

### Should fix

**S1. Spare for a stop with no fixed time is always 0, so every such leg reads "Tight · 0 min spare". The sample trip has one.**
- *Where:* DESIGN 6.4 (Spare row); E7 (`spareSeconds`); 6.3; SAMPLE-DATA section 4 ("The sample trip has no tight leg").
- *Evidence:*
  - For a lodging or waypoint with no fixed arrival, `Scheduler.run` sets `leaveBy = freeAt`.
  - For an `.eveningBefore` transfer, it also sets `leaveBy = freeAt`.
  - So leave-by − free-to-leave is 0 by construction. The designer's own dump shows it for stop 8, "Fuel in Hanksville" (`sample-dump-output.txt` line 135: `SPARE (leaveBy - prev departAt): 0 min (0 s)`).
  - Under 6.3, under 10 min reads Tight. E7 makes spare nil only for the trip's first stop and after an overnight lodging.
- *Correction:*
  - In E7 and 6.4: `spareSeconds` is nil when the stop has no constraint (`Scheduler.StopTiming.constraint == nil`).
  - For `.eveningBefore`, spare is park time − (free-to-leave + drive), which is the quantity the engine actually checks.
  - Correct SAMPLE-DATA's "no tight leg" line, or show the Friday leg after E8.

**S2. "The same fit word in the plan and in Go" is not what the engine gives.**
- *Where:* DESIGN 6.3 ("A leg has the same fit word in the plan and in Go, because both read the same quantity"); 7.1 phase table (the fit word for "armed, early" and "between stops"); 7.1 acceptance 2; frame 13's caption; BUILD-PLAN phase 2 worker G ("the fit word from `GoStayInfo`").
- *Evidence:*
  - 6.4 itself defines spare in Go with Go's leave-by, which is earlier by the margin. For the same leg, Go's spare is the plan's spare minus the margin:
    - On the 56 min Mesa Arch to Delicate Arch leg the margin is 10 min 40 s.
    - So a leg that the plan shows as Fits with 12 min spare is Tight in Go (1 min 20 s).
    - A leg that is Tight with 4 min spare in the plan is "Does not fit · short 7 min" in Go.
  - `StayCost` and `GoStayInfo` exist only while you are at a stop (`LiveSchedule.make`, `if let currentLive`). So there is no Go fit word for "armed, early" or "between stops, waiting".
  - "Between stops, waiting" in 7.1 is also a leave after an overnight stay, for which 6.3 says no status is shown (M17).
- *Correction:* state which quantity Go's status line shows, and where it comes from when you are not at a stop. Either carry the plan's `spareSeconds` (E7) into `GoSnapshot`, or let the word differ and say so. Then rewrite acceptance 7.1-2.
- *Not mine to decide:* this is the same choice as owner decision O21 (whether the margin applies to the plan as well).

**S3. Go's Late and Missed ignore the walk-in, and the spec's words hide it.**
- *Where:* DESIGN 6.3 ("Leaving now you arrive after set-up should begin"); 6.4 Late row; 7.1 rows `late` and `leaveNow`; 7.3 Late notification.
- *Evidence:*
  - `LiveSchedule.make` compares the **car-park** arrival with `setUpBy` (late) and with the window's end (missed). `arriveBy` is `setUpBy − walkIn`, so the walk-in is free.
  - In the sample, parking at 6:28 PM means reaching the spot at 6:36 PM, which is 14 min after set-up should begin, not "6 min".
  - At Delicate Arch (50 min walk-in) Go shows "Leave now" from 1:57 PM until 2:58 PM. Leaving at 2:58 PM you reach the arch at 4:44 PM, 30 min into a 42-minute window, and Go has not yet said "Late".
  - The leave-now row's "9 min left to spare" is 21 min for the sample (8 min walk-in + 13 min margin).
- *Correction:*
  - Either add an E item: `LiveSchedule` compares arrival + walk-in with `setUpBy`, and with the window's end for Missed. This is an edit to `IterPlan`, which rule 4 must then allow.
  - Or make the words say what is measured ("You would park 6 min after set-up should begin; walk in 8 min").
  - In both cases, correct the 7.1 figures.
- *Not mine to decide:* whether this is the owner's engine change to make.

**S4. Phase 1 builds a sample completer for a protocol that arrives in phase 3.**
- *Where:* DESIGN E20 ("A `SearchCompleting` for sample mode"); E2 (the protocol `SearchCompleting`); BUILD-PLAN phase 1 worker N (E20) and phase 3 worker Q (E2).
- *Evidence:* `protocol SearchCompleting` does not exist in the repository (grep: no match). E2 creates it in phase 3, but N must conform `SampleCompleter.swift` to it in phase 1, and F binds Suggestions to it in phase 2.
- *Correction:* move E2's protocol half (`IterSources/Providers/`) to N in phase 1. Q keeps the `MKLocalSearchCompleter` adapter in phase 3.

**S5. Files with two owners, or none (S12 re-checked).**
- *Phase 2, two owners:*
  - X owns `Tests/Hosted/**`, which includes `Tests/Hosted/iOS/Go/**`.
  - G owns `iOS/Sources/Go/**` "and their tests". Go's hosted tests live under `Tests/Hosted/iOS/Go/`.
- *Phase 1, overlapping with phase 0:*
  - U owns `Packages/Iter/Tests/IterUITests/**`.
  - Phase 0's worker T still owns `Packages/Iter/Tests/*/Support/**`, with open to-dos (compare instead of rewrite; the reference sidecar).
  - Unless phase 0 closes first, `IterUITests/Support/**` has two owners.
- *Phase 2, no owner:*
  - The score-legend sheet: X deletes `ScoreLegendView.swift` "(the legend becomes a sheet in `IterScreens/Sheets/`)", but `Sheets/**` is B's, and nobody is told to build it.
  - `IterScreens/Library/`: F deletes four files and B moves `Sheets.swift` out, but the folder itself has no owner.
- *Otherwise clean:*
  - Phase 1 (M1, M2, U, N, T, S, I, A) has no other overlap. `project.yml` belongs to A, `project-ios.yml` to I, `Package.swift` to M1, and the switches to N.
  - `-IterSeedPins` and `-IterPanBench` are read in `Rig/Shared/PinLoad.swift` and `PanBench.swift` (T), and in `AppShell.swift` and `IterIOSApp.swift` (A and I). T's re-pointing can stay inside `Rig/`.
  - S13 is fixed: M1 and M2 own separate folders.
- *Correction:* give `Tests/Hosted/iOS/Go/**` to G in phase 2 (X keeps the rest of `Tests/Hosted/**`). Close phase 0's test-support to-dos before phase 1 wave A, or hand `IterUITests/Support/**` to U. Name the owner of the legend sheet (B) and of `IterScreens/Library/` (F).

**S6. Frames 10 and 11 show two different sunsets in one column, and frame 11 clips a time.**
- *Where:* frame 11, the Delicate Arch stop row (px 1129–1447, 1771–1797; pt 564–724, 886–899): "Golden hour · sunset 4:5…". Light bar labels in 06, 10 (px ≈2240–2350, 551–573) and 11 (px ≈1335–1462, 770–795).
- *Evidence:*
  - DESIGN 4.1 and 6.1 say a time is never shortened, and 2.5 says nothing clips at the default size. Here the sunset time is cut on the iPad at the default size.
  - The bar's "4:58 PM" is Mesa Arch's sunset, because E7 takes `DayLightSpans` "at the day's first stop". The card beneath it says Delicate Arch's sunset is 4:56 PM.
  - In frame 10 both are visible together. The owner will read it as an error.
- *Correction:* let the stop's second line wrap (rows have no fixed height). Draw each stop's sunrise or sunset mark from that stop's own sun, or label the bar with the place it describes.

### Minor (only those still wrong, plus new ones)

- **M1. The Go fixture's blue hour contradicts 6.4.** `GoSampleFactory.Frame.window` puts Mesa Arch's blue evening 22 min after sunset. `LightEngine` starts it at sunset. Frames 07, 08 and 12, and acceptance 7.1-7, pin "Blue hour 6:42 PM". Frame 08's light bar shows a gap after sunset that the engine never draws (px ≈590–597, 1660–1680). Fixing it means editing `IterGoActivity`, which rule 4 makes read-only, so either allow that one fixture edit or note it in SAMPLE-DATA ("hand-laid; not from `LightEngine`").
- **M2. FactPairs columns are uneven, though 4.6 says "equal columns unless shares are given".**
  - Go tray labels (07, 08) sit at x 24, 126.7, 201, 289.5 pt, so the columns are 102.7, 74.3, 88.5 pt wide.
  - Go sky module (08): x 40, 110.8, 265.4 pt.
  - Next Trip card (02): x 40, 136.6, 188.1 pt.
  - The trip header in 06 is even (16, 108.5, 201, 293.5 pt).
  - Either give shares in 7.1 and 2.1, or draw equal columns.
- **M3. The day word comes before the time.** Frame 09 reads "Sky at Sunrise · tomorrow, 7:00 AM" (px ≈679–1035, 1414–1436), but 6.1 says the day word follows the time ("7:00 AM tomorrow").
- **M4. "Curated" is not in the 6.3 vocabulary.** It appears on the place card in 05 (px 33–494, 437–457), 09 and 14. Results call the same place "Single source".
- **M5. The sample-data label breaks the copy rules.** Frames 01 to 04 and 09 read "Sample Data. Scores are made up.": a capital D and full stops in a label. Frames 06, 10 and 11 read "Sample data · …". Pick one.
- **M6. A map label touches the control stack.** In 01 and 02 the "Delicate Arch" label ends at x 688 px and the stack starts at 692 px.
- **M7. A sun ray is cut off.** In 14 the sunset ray runs off the map's leading edge under the sidebar (px 657–785, 765–835), and neither ray carries its time label, unlike 09.
- **M8. Leave-by times lack day words and AM/PM.**
  - 6.1 says Go's leave-by **always** carries its day word.
  - 7.2, 7.4 and frame 12 print "by 4:41 PM · Mesa Arch" without "today": the Lock Screen (px 65–390, 255–285), the expanded island and the rectangular widget.
  - The Lock Screen strip's labels "4:41 leave" and "6:01 arrive" have no AM/PM.
- **M9. Uneven spacing in frame 13.**
  - Pin centres sit at 140, 330, 520, 764, 983, 1139, 1259, 1379, 1499, 1611, 1703 px, so the gaps shrink from 190 to 92.
  - The labels "selected 36", "other day" and "lodging" are 10 to 12 px apart (px 1443–1739, 675–695).
  - The status samples' two rows do not share columns.
- **M10. The en dash is too heavy.** The no-forecast dash in 13 is drawn at weight 500 (SVG `x="817" y="155"`), but 4.1 says regular weight.
- **M11. The stop module is 1 pt too close to its plate (residual of REVIEW-1 M8).** The plate's edge is at 122 pt (cx 108, r 13, 1 pt half-stroke) and the stop module starts at 128 pt: 6 pt clear, against 4.4's 7 pt on iOS.
- **M12. A trip's trailing date lacks its year.** In 03, "Eastern Sierra Autumn" shows "Jan 22" (px 680–772, 1490–1520), while the line under it says 2027 and 6.1 asks for the year when it is not the current year.
- **M13. Thursday's driving total relies on E8.**
  - 6.4 says the design adds nothing to the scheduler, but E8 edits `Scheduler.swift`.
  - Today's scheduler drives Delicate Arch to the Friday fuel stop from 4:56 PM to 7:02 PM on **Thursday** (dump line 134).
  - With E7's "every leg driven that day", Thursday would read 3 h 40 min, not 1 h 34 min.
  - Say in SAMPLE-DATA that frames 06, 10 and 11 assume E8.
- **M14. The engine's transfer field misreports Thursday's transfer.** `StopSchedule.transferTiming` says `.eveningBefore` for Mesa Arch (dump line 118), but because the previous stop is an overnight lodging the scheduler used the morning rule. SAMPLE-DATA section 1 repeats "evening-before transfer into day 3". E8's transfer sentence must read the effective rule, not the raw field.
- **M15. The iPad frame and the iPad render are different sizes.** Frame 11 is drawn at 834 × 1210 pt (11-inch), but the rig renders the iPad Pro 13-inch (1032 × 1376 pt). K5 on the iPad cannot be laid beside frame 11 at the same geometry. Redraw at 13-inch, or add an 11-inch device to the rig.
- **M16. The lodging-after-overnight case is drawn two ways.** The 7.1 row "between stops, waiting | the fit word | … by 6:08 AM tomorrow" is a leave after an overnight lodging, for which 6.3 shows no status and says "Latest time to leave". This overlaps S2 and is listed here so it is not missed.

All other Minor items from REVIEW-1 (M1–M7, M9, M10, M12–M14, M16) are fixed. The residual of M15 (iPad Go tray and iPhone landscape not drawn) is acknowledged in the changes table and is not repeated here.

### Note

- **N1.** BUILD-PLAN rule 7 says Mac shots are 1x. `scripts/shot-mac.sh` says in its usage that the PNG is 2x the window size on a Retina display, while RIG.md section 2 shows a 1280 × 820 px example. This cannot be settled without running it, and it matters only for comparing pixel positions.
- **N2.** The switches BUILD-PLAN lists as existing all exist:
  - The RIG.md list, plus `-IterGoSampleRun` (`iOS/Sources/Go/GoController.swift`) and `-IterFindQuick` (`iOS/Sources/Shell/IOSShell.swift`, `Rig/iOS/IOSRig.swift`).
  - The script options it uses exist: `shot-mac.sh --size`, `shot-set.sh <folder> <mac|ios|all> <filter>`, `bench-pins.sh --ios`, `smoke-mac.sh --no-build -- …`, `test-mac.sh --only`.
  - The added switches are all assigned to N, except `-IterMapMode` and `-IterLayer`, which phase 3 owns.
  - The phase 1 iPad command matches RIG (iPad Pro 13-inch on 26.5).
- **N3.** The `-IterNow` clock is handed over in `AppContainer+Live.swift` (`SampleServices.make(now:)`, line 77), which N owns. E20's text names `AppContainer.sample(options:now:)` (in `IterFeatures/Sample/SampleServices.swift`), which the app does not call. Only the wording is off; the ownership is right.

---

## 3. REVIEW-1 Should-fix items, re-checked

| Id | Status | Where | Note |
|---|---|---|---|
| S1 | **Fixed** | 1.6 E15–E18 (plus E19, E20); BUILD-PLAN phase 2 C, B, F | Each item names its files and an owner (table 4) |
| S2 | **Fixed** | 0.4, 6.5, O23; frame 13 | The shield and the origin label everywhere a military figure shows; Military listed first. The sample has no military station, so only frame 13 shows the mark |
| S3 | **Fixed** | 4.1, 4.4, 5.3, 6.1; all frames | Chip 104 and lane 76 wide for a 12-hour clock; K5 rendered with both clocks. One time still clips in frame 11 (S6) |
| S4 | **Fixed** | 3.7, 7.1; frame 07 | The logo and Legal link sit at y 648 pt, above the tray at 662 pt |
| S5 | **Partly** | 6.3, 7.1, 7.2 | The status is the first line, in `headline` ✓. "The same word in the plan and in Go" is not true of the engine (S2) |
| S6 | **Fixed** | 2.4, 4.6, 5.3; frames 05, 09 | Heights are minimums; legends sit inside the padding |
| S7 | **Fixed** | 2.4 module 2, 2.5, section 9 | |
| S8 | **Fixed** | 2.1; frames 02, 03 | No category shares a window or status symbol |
| S9 | **Partly** | SAMPLE-DATA.md; all frames | Planning numbers agree everywhere. The Go fixture's blue hour contradicts the light engine (M1), and two sunsets show in one column (S6) |
| S10 | **Fixed** | 2.4 module 3a, acceptance 7; Sky summary in 09 | Module 3a is specified but not drawn (only the "Why 58 ›" link is) |
| S11 | **Fixed, with a residual** | 4.6 FactPairs; frames 02, 06, 07, 08, 09, 10, 11 | The columns are not equal as 4.6 says (M2) |
| S12 | **Partly** | BUILD-PLAN phases 1, 2 | See S5 above |
| S13 | **Fixed** | BUILD-PLAN phase 1 (M1, M2) | |
| S14 | **Fixed** | 10 P6; BUILD-PLAN phase 1 gates | Relative on the simulator; absolute on a real iPhone |
| S15 | **Fixed** | 0.3 overrule 5; BUILD-PLAN phase 1 "decided by trying both"; risk 3 | |

## 4. New engine items E15–E20: file, owner and read-only check

Rule 4 of BUILD-PLAN makes `IterModel`, `IterAstro`, `IterSky`, `IterStore`, `IterAI`, `IterDiscovery`, `IterGoActivity` and `IterUpdater` read-only for everyone.

| Item | Files named | Owner | Touches a read-only target? |
|---|---|---|---|
| E15 week rows | `IterFeatures/Conditions/ConditionsModel.swift`, `ConditionsDerivation.swift`, `ConditionsTypes.swift` | C, phase 2 | No |
| E16 structured freshness | `IterConditions/ReportAssembler.swift`, `IterFeatures/Conditions/ConditionsTypes.swift` | C, phase 2 | No. `IterConditions` is opened for this one file by rule 4 |
| E17 the day's moon | `IterFeatures/Build/BuildValues.swift`, `BuildRowFactory.swift` | B, phase 2 | No |
| E18 Find road distance and traffic basis | `IterFeatures/Find/FindTypes.swift`, `FindModel+Results.swift` | F, phase 2 | No. It reads `Route.isTrafficAware`, which exists (`IterModel/Driving.swift:36`) |
| E19 library rows | `IterFeatures/Library/LibraryRows.swift`, `LibraryModel.swift` | F, phase 2 | No |
| E20 sample completer, clock, Go sample | `IterFeatures/Sample/SampleCompleter.swift`, `IterFeatures/App/LaunchOptions.swift`, `AppContainer+Live.swift` | N, phase 1 | No, but it depends on E2's protocol, which arrives in phase 3 (S4). It reads `GoSample` only |
| Military marks (6.5) | none | | No. `GoSourceInfo.tier`, `SourceTier.military`, `StationObservation.isMilitary` and `SourceRow.isMilitaryOrigin` exist |
| Fix for M1, if taken | `IterGoActivity/GoSnapshotSamples.swift` | none | **Yes**. Read-only; needs an exception or a note |
| Fix for S3, if taken | `IterPlan/Live/LiveSchedule.swift` | none | **Yes**. `IterPlan` is read-only apart from E8's `Scheduler.swift` |

## What I could not check

- Nothing was run. In particular I could not check:
  - whether the Mac PNGs are 1x or 2x (N1);
  - `-IterNow` and `-IterGoSample` (they do not exist yet);
  - the two search-field routes;
  - anything that needs the simulator or the render copy.
- The rounding of "9 h 57 min" was checked from the dump's leg seconds only; the dump has no per-day header figures for Tuesday, Wednesday or Friday.
- The colour-contrast figures in 5.5 (not recomputed).
- Real-world sun times beyond agreement with the engine's own output.
