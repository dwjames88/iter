# Review 3: the six panel screens, K1 to K6

Reviewed 20 December 2026 on branch `redesign-screens` at a6f3f0c4. In scope: `Packages/Iter/Sources/IterScreens/Panel/**`, its tests, and the 115 references in `Design/snapshots/redesign/screens/`, against DESIGN.md (with "Changes after the first build"), DESIGN-STANDARDS.md section 6, BUILD-PLAN.md phase 1, wireframes 01 to 14 and wireframes/SAMPLE-DATA.md with its dump.

Nothing was edited apart from this file. Nothing was built, tested or launched. Measurements come from throwaway scripts that read the PNGs pixel by pixel.

Every reference is drawn at 2x, the `-ios` files included (804 px = 402 pt). Positions are given in points, with the PNG's own pixels in brackets where that helps.

## Verdict

| Screen | Verdict |
|---|---|
| K1 Home | Every number matches wireframe 03 and SAMPLE-DATA. Not ready: at 375 pt the Next Trip card wraps a name that fits (M10); the "loading" reference is the medium one byte for byte (M9); the Mac sidebar mixes two header styles (M12). |
| K2 Suggestions | Matches wireframe 04 word for word. The Ask Iter text sits 12 pt right of every row's text (M11). On the Mac, rows wrap a time away from its window name (S8). |
| K3 Results | Matches the sidebar of wireframe 09 number for number, with chips of equal width. Two states need words: the quick-forecast dash is not explained anywhere, and "0 Places" shows over a search that failed (S5, S6). |
| K4 Place card | Every figure is right, and 12 mi is the correct one (ruling c). Not ready: the selected week cell has no outline (M1); the terrain line sits 13 pt off the status line (M3); the provisional legend contradicts the screen (M2). The lower modules are plain runs of text where the wireframe has columns (S1 to S3). |
| K5 Trip | Thursday adds up to the minute in 12 and 24 hours and on the Mac. Not ready: the terrain line says 9 min where every source says 8 (M4); Friday's fuel stop does not add up (M5); AX3 overlaps and drops the sunset label (M13). |
| K6 Go | `leaveSoon` matches wireframes 07 and 08 exactly. Not ready: `atStopStayCost` is clipped at the small height (M6); `finished` offers Leave Now and Skip Stop (M7); `leaveNow` gives Arrive 5:47 where SAMPLE-DATA has 5:48 (M8). |

Counts: **Must fix 13 · Should fix 16 · Note 14.**

## Arithmetic reconciled

Every figure on the six key screens was recomputed from SAMPLE-DATA and the dump. All reconcile except the four marked ✗.

| Figure | Arithmetic | Shown |
|---|---|---|
| Next Trip countdown | 6:20 PM to 3:44:21 PM tomorrow = 21 h 24 min 21 s | 21 h 24 min ✓ |
| Place card countdown | 6:20 PM to 7:24:09 AM = 13 h 4 min 9 s | 13 h 04 min ✓; small line "in 13 h 04 min" ✓ |
| Thu leave Moab | 7:25:47 − 20 − 10 = 6:55:47; margin 300 + 230.2 s = 8 min 50 s; drive 38 min 22 s | 6:08 AM ✓, then 6:46 ✓, 6:55 ✓, 7:05 ✓, 7:25 ✓ |
| Thu leave Mesa Arch | 4:14:44 − 20 − 50 = 3:04:44; margin 300 + 339.6 s; drive 56 min 36 s | 1:57 PM ✓, then 2:54 ✓, 3:04 ✓, 3:54 ✓, 4:14 ✓ |
| Spare | 8:07 to 1:57 (as displayed) | 5 h 50 min, Fits ✓ |
| Drive totals | 7 + 133 + 188 + 22 + 38 + 57 + 126 + 24 = 595 min; Thu 38 + 57; Fri 126 + 24 | 9 h 55 min ✓; 1 h 35 min ✓; Fri 2 h 30 min ✓ |
| Tue last leg | 8:47 + 7 = 8:54; margin 5 min 42 s → 9:00 | ✓ |
| Fri fuel stop | 12:44 + 2 h 06 = 2:50 park; + 18 min margin = 3:08; + 20 min stop = 3:28 leave | Lane reads "about 2:50 PM" ✗ (M5) |
| Thu terrain, Mesa Arch | 493 s (8 min 13 s); 7:25 to 7:34 as displayed = 9 | "first 9 min"; wireframes and SAMPLE-DATA say 8 ✗ (M4) |
| Go `leaveSoon` | 6:29 − 20 − 8 = 6:01; margin 5 + 8 = 13; − 80 = 4:28; 4:17 to 4:28 = 11 | ✓; Arrive 4:28 + 1:20 = 5:48 ✓ |
| Go `leaveNow` | Leave-by 4:17, now 4:18, drive 1 h 30 min | Margin left 13 ✓; Arrive 5:47 = leave-by + drive; leaving now gives 5:48, as SAMPLE-DATA says ✗ (M8) |
| Go, other cases | armedEarly 6:23 + 30 = 6:53; drivingOnTime 5:01 → 5:22 = 21; drivingLate 5:46 vs set-up 5:31 = 15; drivingMissed 5:01 + 2 h = 7:01 > 6:28; atStopShooting 5:53 → 6:28 = 35, 7:43 + 55 = 8:38; atStopStayCost 5:58 → 6:28 = 30, free 6:28 vs leave 6:04 = short 24 | ✓ |
| Visibility | 7:00 hour 18.532 km = 11.515 mi | 12 mi ✓; SAMPLE-DATA's 11 mi is wrong (ruling c) |
| 24-hour variants | 06:08, 13:57, 07:24, 16:14, 15:44 tomorrow; light bar 00 / 12 / 24 | ✓ |

## Findings

### Must fix

**M1. K4: the selected week cell has no outline.**
- *Where:* `k4-place-library-402`, `-375`, `k4-place-card-360`.
- *Evidence:* at 3x, the Tue 8 Sunrise "58" tile shows its fill to the edge and no ink. Wireframe 05 outlines it. Modules 3, 5 and 6 describe that cell, and nothing in the grid says so.
- *Spec:* 2.4 module 4 ("Today's or the selected cell has an ink outline"); 4.1 (Selected, 1.5 pt).
- *Change:* `WeekModule.selection` (PlaceModules.swift:249) reads only `cells.isSelected`. Fall back to the cell for `conditions.selectedDay` and `selectedWindow ?? headline?.kind`, then re-record the references.

**M2. K4 provisional: the legend contradicts the screen.**
- *Where:* `k4-place-provisional`.
- *Evidence:* every cell is dashed, including Wed 81 and Thu 82, which SAMPLE-DATA lists as medium confidence. The header chip is dashed too, and the line beside it reads "58 Good · High confidence". Meanwhile the legend says "Dashed outline: low confidence".
- *Change:* see ruling h.

**M3. K4: the terrain line starts 13 pt right of the status line, and wraps.**
- *Where:* `k4-place-library-402`, also the 360 card.
- *Evidence:* "58 Good" text starts at 53 pt [106 px]; "Sun clears the ridge" starts at 66 pt [132 px]. On the Mac card the gap is 9 pt (88 vs 106 px). The 22 pt `mountain.2` symbol sits beside a 14 pt confidence glyph. At 402 the line wraps after "8 min"; wireframe 05 aligns both texts at 105 px and fits the terrain line on one line.
- *Change:* give both symbols one fixed slot, 20 pt wide (PlaceModules.swift:84 and :128). The line, about 307 pt, then fits the 312 pt left.

**M4. K5: "Ridge hides the first 9 min"; wireframes 06, 10, 11, SAMPLE-DATA section 4 and DESIGN 4.4 all say 8.**
- *Where:* every K5 Thursday reference.
- *Evidence:* the engine's figure is 493 s (8 min 13 s). The model takes the difference of the clock times as displayed, 7:25 to 7:34 = 9 (`BuildValues.swift:259–279`). The place card takes the rounded duration instead (`PlaceText.swift:45`, 493 s → 8). So Thursday's card would say "7:34 AM, 8 min after sunrise" under a sunrise shown as 7:25, while the trip says 9.
- *Change:* use one rule in both places. I recommend the displayed difference (6.1, "as displayed") in `PlaceText.terrainLine` too, with SAMPLE-DATA, frames 06, 10, 11 and the 4.4 example corrected to 9. Which rule wins is the lead's decision.

**M5. K5 Friday: the fuel stop's time does not add up.**
- *Where:* `k5-trip-day4-402`.
- *Evidence:* "2:50 PM Park · 18 min margin" is followed by "about 2:50 PM Fuel in Hanksville". 2:50 + 18 ≠ 2:50, which fails 2.5 acceptance 1. The true sequence is 2:50 + 18 = 3:08 park-by, + 20 min stop = 3:28, which is the next Leave row. The leg also reads "No fixed arrival" while carrying a margin.
- *Spec:* the spec contradicts itself. 4.4 and 6.4 give a flexible stop "about", no margin and no fit word; E21 and E8 (a) time a flexible stop that opens a day backward, with the margin.
- *Change:* for that case, show `arriveBy` (3:08 PM, no "about") in the lane (`TripView.placeTime`, TripView.swift:257). The lead decides the Leave row's word and amends 4.4.

**M6. K6: the small tray is clipped.**
- *Where:* `k6-go-atStopStayCost-402-small`.
- *Evidence:* the facts' value line runs into the last pixel row (ink to 459 px of 460), so "55 min" and "6:59 PM" are cut. The status also wraps ("Does not fit · short / 24 min") and so does the leave-by line. In `drivingLate`, the next-best line "Or Mesa Arch for blue hour 6:29 PM · arrive 6:01 PM" is drawn on the Mac reference but falls below the 230 pt iPhone canvas.
- *Spec:* 7.1 acceptance 1; 1.2 (the Go detent grows with its content to 280).
- *Change:* size the small Go detent from the measured tray, capped at 280, and render the references at that height instead of the constant `PanelSize.goSmall = 230` (PanelSnapshot.swift:102). See ruling j.

**M7. K6: a finished trip offers Leave Now, Skip Stop and End Trip, and an empty "Today".**
- *Where:* `k6-go-finished-402-medium`.
- *Evidence:* `GoTrayView.medium` (GoTrayView.swift:109–119) draws the three buttons in every phase. `today()` draws its header but no light bar when there is no stop (lines 155–158). The Close button sits alone, with the left half of its row empty.
- *Change:* no button row and no Today section for `.finished` (and paused gets Resume only); let the summary line lead.

**M8. K6 `leaveNow`: Arrive reads 5:47 PM; SAMPLE-DATA section 5 says park 5:48 PM.**
- *Where:* `k6-go-leaveNow-402-small`.
- *Evidence:* at 4:18, with leave-by 4:17 already past, leave-by + 1 h 30 min = 5:47 is a time no one can reach. Leaving now gives 5:48.
- *Change:* arrival = max(leave-by, now) + drive (GoTrayText.swift:74 and :152). The 7.1 wording "leaving at leave-by" needs "or now, once that has passed".

**M9. K1: the "loading" references show nothing loading.**
- *Where:* `k1-home-loading-light-12h-ios.png` and `k1-home-loading-light-12h.png`.
- *Evidence:* `cmp` finds them byte-identical to `k1-home-402-medium` and `k1-home-300-medium`; 0 pixels differ. The chips read 58 and 31, not "–".
- *Spec:* 2.1 States, "Loading scores".
- *Change:* `k1HomeScoresLoading` (PanelReferenceTests.swift:50–56) needs a score source that never answers, as `k4-place-loading` has (line 276). Then re-record.

**M10. K1 at 375 pt: the Next Trip card wraps "Canyon / Country" when it fits, and stacks its pairs.**
- *Where:* `k1-home-375-large` and `-medium`. The card is 204 pt tall at 375 against 131 at 402.
- *Evidence:* the name is 170 pt, the countdown 118.5 pt, and the card's inner width 311 pt. `HomeParts.swift:84–86` spends 24 pt on gaps (spacing 8 twice plus a Spacer of at least 8), so 312.5 > 311. With one 8 pt gap it needs 296.5, which fits.
- *Second half:* "First stop · 3:44 PM tomorrow" is 166 pt, and 54% of 295 is 159, so the pair drops to its own row. Shares of 28 / 14 / 58 give 83 / 41 / 171 pt and keep one row at 375 and 402. That departs from the stated 30 / 16 / 54, so it is the lead's call.
- *Change:* `HStack(spacing: 0) { name; Spacer(minLength: 8); countdown }`.

**M11. K2: the Ask Iter text starts 12 pt right of every row's text.**
- *Where:* `k2-suggestions-402`, `-375`, dark, `-300`.
- *Evidence:* "Ask Iter…" starts at 77 pt [154 px] and "Mesa Arch" at 65.5 pt [131 px]; on the Mac, 73 vs 61 pt. Wireframe 04 aligns them at 129 px.
- *Cause:* SuggestionsView.swift:110–121 stacks 12 pt of module padding, a 36 pt icon and 12 pt of spacing inside a module that is already 16 pt in.
- *Change:* put the icon in a 48 pt slot with no leading padding, so the text starts at 64 [60] pt like the rows.

**M12. K1 Mac sidebar: the Recents header is drawn in the sheet's style.**
- *Where:* `k1-home-300-large`.
- *Evidence:* "Recents" is `headline` in the primary colour with "Clear". "Trips" and "Saved Places" in the same list are `footnote` semibold in the secondary colour. Wireframe 10 draws all three alike.
- *Change:* in the sidebar, use `sidebarHeader` with a small Clear (HomeView.swift:184–189, 233).

**M13. K5 at AX3: an overlapping glyph, a lost label, and numbers split from their units.**
- *Where:* `k5-trip-402-light-12h-ax3`.
- *Overlap:* the Share symbol is larger than its 44 pt circle and spills over it, because `PanelCircleStyle` (PanelChrome.swift:174–181) fixes the circle while the symbol scales.
- *Lost label:* the light bar keeps "12 AM" but drops the sunset label "4:56 PM". 4.5 keeps sunrise and sunset when room is short.
- *Split numbers:* "Park · 9 / min margin", "Park · 10 / min margin", "Ridge hides the last 10 / min".
- *Change:* scale the circle with `@ScaledMetric`, or cap the symbol's size. Drop the "12 AM" labels first in `LightBar` (kit). Use a no-break space between number and unit in `TimeText` durations (kit).

### Should fix

**S1. K4: Sky at the window is one stacked column, not wireframe 09's two.** `minWidth: 200` on the cloud bars (PlaceModules.swift:284) forces the fallback, because 200 + 16 + 167 = 383 > 338 pt. Let the bars take what is left, at least 150 pt.

**S2. K4: Sun and Moon spends a whole row on "On Map" and does not align its times.** The times start at 232, 221 and 128 pt [465, 443, 256 px] and the Moon line is a run of five facts. Wireframe 09 puts On Map in the title row and name, time and bearing in columns. Use a three-column `Grid` (PlaceModules.swift:411–422) and put the toggle in the title row.

**S3. K4: Worth Knowing has broken phrases and wrong origin words.**
- "about 38 min · straight- / line estimate" breaks at the hyphen. "…until / 7:32 AM" and "…at / 4:45 PM" leave a time alone on a line. Notes is a five-line right-aligned paragraph. Put the value under its label when it does not fit beside it, and set Notes left-aligned at full width (PlaceModules.swift:487–498).
- The origin words read "World Magnetic Model 2025, Military-origin standard, computed on device", and the MGRS line has none. 2.4 module 9 and 6.5 say "World Magnetic Model (NGA and UK DGC) · computed on device" and "MGRS · military-origin standard, computed on device".

**S4. K4: the Now module lacks the live score beside the forecast score (2.4 module 8), and its wind has no direction.**

**S5. "Quick forecast" is never said.**
- K4 provisional: module 3's foot should read "Quick forecast from MET Norway. NOAA loading…" (2.4 States); the render adds a separate "Quick forecast" line and leaves the foot unchanged.
- K3 quick (`k3-results-quick`): Mesa Arch's chip is dashed, but neither its third line nor the foot says why.

**S6. K3 failed shows "0 Places" over "Search could not reach its sources".** The empty state shows "0 Places" as well, with Sort and Sources live. In both, show no count. When every source failed, Sources carries the warning symbol (2.3).

**S7. K3: the day chip's menu lacks "Pick a Date…"** (ResultsView.swift:217–228; 2.3).

**S8. K2 on the Mac: rows wrap a time away from its window name.** At 300 pt, "Golden hour / 4:14 PM tomorrow" breaks because `SuggestionLine` keeps the 36 pt iPhone circle and leaves a 156 pt text column. Sidebar rows have no circle (4.3); use the bare 16 pt symbol, as `RecentRow` does.

**S9. K1 Mac sidebar: the "Desert Favourites 3" folder row under Saved Places is missing** (wireframe 10).

**S10. K5: Add Stop is a capsule at the margin, not a row on the spine** (ruling g). Its label sits at 60 pt, against a content edge of 137 pt.

**S11. Dark: the light bar's night is invisible.**
- In `k5-trip-402-dark` the night segment, (7, 13, 31), sits on black at 1.09:1. On the dark card's module fill it is 1.15:1. The bar looks as if it runs from 6:55 AM to 5:26 PM.
- Give the capsule a hairline casing in dark (kit `LightBar`).

**S12. K6: the leave-by line breaks inside phrases.**
- Breaks seen: "golden hour / 5:51 PM" in drivingOnTime and drivingLate, "Dead / Horse Point" in drivingMissed, "for / Moab lodging" in both at-stop cases.
- Break only at " · " (no-break spaces inside each part), or drop the window part, which the facts' third column already states.

**S13. K6 paused looks half-drawn.** The status line is empty, so "Live sky 63" floats alone. The display row is empty, so Resume floats beside nothing. Show "Paused" as the status (info) and the trip name with Resume trailing.

**S14. K4 narrow cards.**
- iOS 280: when the chip drops under the name, "tomorrow" stays at the far end of the locality row, 150 pt from its chip.
- Mac docked 280: the week grid keeps word labels and the light bar keeps all five labels. 2.4's narrow panel and wireframe 14 use symbols alone and sunrise and sunset only.

**S15. K4: the confidence glyph is a ring with a dot.** Wireframes 05 and 09 and the 2.4 text ("confidence bars") have signal bars (kit `ConfidenceIndicator`).

**S16. K1 at AX3:**
- "Horse- / shoe / Bend" is hyphenated over three lines, because the value is squeezed trailing beside a three-line label. Stack label over value.
- "about 38 / min drive" wraps, which 4.3 forbids for the figure line.

### Notes

- **N1.** The rows are equal down every column (chip right edges at 385 pt; 12 h chips 118 to 119 pt wide, 24 h 98 to 99, Mac 99). The timeline lane holds "12:44 PM" (71.5 pt) inside its 76 pt, with every time right-aligned to 92 pt. Tiles measure 87 pt at 402 and 80 at 375, 56 high. Week columns are 48.3 pt. Day-strip cells are 56 high, text 8 pt in.
- **N2.** The timeline spine centre is at 115.75 pt (spec 114), so the plate clears the times by 11 pt (spec 8). Rings are 9.5 pt (spec 7). The 24-hour lane is 48.5 pt (spec 52, "measured", which is acceptable).
- **N3.** Suggestion completion rows are 55 pt high (spec 52); Saved rows are 56.5. Navigate is 131.5 × 43.5 pt (spec 124 × 44).
- **N4.** Hour by Hour cuts its last column at the module's inner padding ("11:", "4", "1:") rather than under the module's edge.
- **N5.** Mid cloud 0% draws a dot at the start of an empty bar, which reads as a small value.
- **N6.** The K4 Sources values are right-aligned, so their left edges stagger (150, 216, 234 pt). The groups carry no counts (6.5).
- **N7.** K3 searching shows "Searching…" without "3 of 5 sources" (progress total 0 in the fixture). Its placeholder rows have no chip.
- **N8.** The K5 "loading" reference opens a random UUID, so it is a header skeleton that never resolves and says nothing. The real 2.5 state, drives loading, is not rendered.
- **N9.** At the end of Thursday there is no Find Hotels link, although 4.4 asks for one "when the day ends with no lodging stop". Wireframe 10 omits it as well. The lead decides.
- **N10.** The Mac card reference (`k4-place-card-360`) has no Share and Close at its top-trailing corner (2.4 chrome; wireframe 09). Presumably the host adds them; cannot tell.
- **N11.** Mesa Arch shows the butte symbol on Home (its category) and the arch symbol in Results (its kind). The library's `PlaceRow` has no kinds, so 2.1's symbol rule cannot be met on Home.
- **N12.** The offline Home chips have no clock badge. The data is "just now", inside the engine's 3 h limit, so 2.1's "with the stale mark" is ambiguous.
- **N13.** K6 idle says "No trip running" with no next step. 7.1 says Go is not in the panel then.
- **N14.** At `leaveSoon` medium, "Today" and its light bar fall below the 437 pt canvas; wireframe 08 has them inside the sheet. This is the sample row's 42 pt (ruling j).

## Rulings on the builder's list

**a. "433 mi" or "about 433 mi".**
- *Spec:* 2.5 header: Distance "433 mi" (with "about" when a leg is estimated). Wireframes 06 and 10 draw "433 mi". The Driving cell beside it carries no "about", though it rests on the same estimated legs.
- *Screen:* "433 mi" (696.3 km = 432.66 mi ✓).
- *Recommendation:* keep "433 mi". The readiness line already ends "· drives estimated", which is 6.1's mark for an estimated trip. Putting "about" on one of the two estimated figures, and wrapping it in an 86.5 pt column, says less. Amend 2.5's parenthesis to "the readiness line carries the estimate". The spec contradicts itself here (2.5 text vs wireframes 06 and 10); the lead decides.

**b. "Leave Lodging in Moab · Latest time to leave" or "Leave by 6:08 AM · Thu, Dec 10".**
- *Spec:* 4.4's Leave row and 6.4 ("Latest time to leave" after an overnight stay), wireframe 06 and SAMPLE-DATA use the first. 4.4's Transfer row, E8 (c) and 2.5 acceptance 4 use the second.
- *Screen:* the first, with 6:08 AM in the lane under "Day 3 · Thu, Dec 10".
- *Recommendation:* keep. The sentence would repeat the lane's time and the day title above it. Acceptance 4's intent, that the transfer is dated on the shoot day and never the evening before, is met. Reword acceptance 4 to that intent, and keep E8 (c)'s sentence for the one-line forms (VoiceOver, notifications).

**c. Visibility 12 mi or 11 mi.**
- *Data:* the stored value is computed, not typed: `SampleConditions.hour` gives `visibilityKm = clamp(24 − 18 × chance − 5 × low, 2, 24)`. At Mesa Arch (38.389, −109.8677) at 7:00 AM on Tue 8 Dec, chance = 0.16642 and low = 0.49454, so 18.5318 km = **11.515 mi**.
- *Formatter:* `TimeText.distance` formats whole miles with `.number.precision(.fractionLength(0))`, road usage. 11.515 rounds to **12 under any rule**.
- *Verdict:* **12 mi is right** for "Sky at Sunrise · 7:00 AM".
- *Why SAMPLE-DATA says 11:* it converted the dump's one-decimal print, "vis 18.5" (sample-dump-output.txt:248). That is a double rounding.
- *Why the builder's reason is wrong:* 18.5 km is 11.495 mi, which gives 11 under any rule. The formatter is not "half up", and that was never the cause.
- *To change:* correct SAMPLE-DATA section 3 to "18.53 km = 12 mi".
- *For the lead:* Why 58's Visibility row uses the window's mean, 18.479 km = 11.48 mi, so it shows "11 mi" (dump line 220). The same card will therefore say 11 mi in Why and 12 mi in Sky. Low cloud behaves the same way: 50% in Why (mean 0.4969) and 49% in Sky (0.4945). Both are right for what they measure. Whether Why's values should say "window average" is the lead's call.

**d. Close: back one level, or to the root.**
- *Spec:* the 2.4 chrome text says "returns to the root". 2.4 acceptance 5 says "returns to the list at the scroll position it had". 1.2 says "Back steps exactly one level". These contradict each other.
- *Screen:* PanelRoot.swift:102–107 deselects and steps back one level.
- *Recommendation:* keep the behaviour, which meets acceptance 5 from Results and from Home, and correct the chrome line to "returns to the list it was opened from".
- *Consequence:* Back and Close then do the same thing on a card opened from a list. Apple Maps shows only Close there. Whether to drop Back on such cards is a structure decision for the lead.

**e. "Does not fit" ahead of "Nearly time" at a stop.**
- *Spec:* the 7.1 table row `atStopStayCost` (5:58 PM, leave-by 6:04, inside 15 min) reads "Does not fit · short 24 min". The prose above the table says the clock word replaces the fit word from "Nearly time" on. Table and prose disagree.
- *Screen:* the table's form.
- *Recommendation:* keep. It is the danger role, and it says something "Nearly time" hides: leaving on time cuts the shoot 24 min short. The leave-by line already gives the clock ("next: leave by 6:04 PM"). Amend the prose: "from Nearly time on, the clock word replaces Fits and Tight; Does not fit stays".

**f. Drives loading: the estimated leave time, or "–:––".**
- *Spec:* 2.5 States: leave-by times show "–:––".
- *Screen:* not in any reference (see N8). The code shows the scheduler's leave-by with "Working out the drive…" (TripTimeline.swift:100).
- *Recommendation:* change to the spec. A leave-by on an unrouted drive is a guess shown as a fact, with no "about", which 6.1 forbids. Leave and Park show "–:––"; Walk in and Set up keep their times, which come from the window. The kit already has `TimelineTime("–:––")` (TripView.swift:260 uses it for a stop), so `LeaveRow` and `ParkRow` should take a `TimelineTime`. That is a kit change, so the lead routes it.

**g. The arithmetic as a popover on the iPhone; Add Stop as a button.**
- *Spec:* 4.4 says a popover on Mac and iPad and a disclosure under the row on iPhone. 2.5 says a 44 [32] pt row at the day's end. Wireframe 10 draws it on the spine: a dashed plus on the spine centre and the label on the content edge.
- *Recommendation:* change both to the spec.
  - On a phone, a compact popover (TripView.swift:214–216) floats over the rows the owner is checking the sum against. The disclosure keeps them side by side.
  - Add Stop (TripView.swift:64–65) breaks the one content edge of 4.4.

**h. The legend "Dashed outline: low confidence".**
- *Verdict:* no longer true. Since the conditions fix, a dash also means a provisional score (2.4 "Quick forecast"; `PanelMapping.weekCell` ORs `isProvisional` into the dash). `k4-place-provisional` dashes cells SAMPLE-DATA marks as medium confidence, under "High confidence".
- *Proposed words:* **"Dashed: low confidence or quick forecast"**, the two words of 6.3.
- *Width:* about 251 pt in `footnote`, measured against the current 30-character legend (188.5 pt). The phone's title row has 230.5 pt at 402 and 203.5 at 375 after "Light This Week" (99.5 pt), so on phones the legend sits under the grid, as 2.4 module 4 and 4.6 already allow. On the Mac card it fits the title row (about 201 of 224.5 pt).
- *Alternative:* if the lead wants it in the phone's title row, "Dashed: not final or low confidence" (about 220 pt) fits at 402 only.

**i. `status/warning` is purple.**
- *Spec:* violet is specified. tokens.json `status/warning` #7A3EB8 says "Violet, always with a warning icon. Never amber, coral or green". TOKENS.md lines 14, 37 and 153 explain that amber is the score ramp. DESIGN 5.1 adds only its Increase Contrast pair (#5B2A94 / #DDBFFF), and 5.5 lists its contrast.
- *Measured:* light (122, 62, 183) on white is 6.56:1; dark (213, 165, 255) on black is 10.66:1. Danger (raspberry) is 7.57:1. Warning reads apart from danger by hue and by symbol (triangle vs octagon), and from On time (ink, check).
- *Recommendation:* keep. Whether violet reads as "warning" to the owner is a taste question the token's description already settled.

**j. The small Go tray at 230 pt.**
- *Verdict:* 230 does not hold as one figure.
- *Wireframe 07:* status top to facts bottom is 143 pt, with 24 pt of chrome above and 35.5 pt below, 202.5 pt in all.
- *Render:* the same span is 157 pt (`leaveSoon`, 42 to 199 pt), because of the overline on its own line and 4 pt gaps. So a live run needs 24 + 157 + 35.5 = **216.5 pt**, 12.5 over 1.2's 204 EST.
- *Sample row:* it adds 26 pt plus 16 of spacing, 42 in all, not 26. A sample run needs about **258.5 pt**.
- *Over the cap:* `atStopStayCost` (two-line status and line 4) needs about 294, and `drivingLate` with its alternative about 302. Both are over the 280 cap at the default text size, so 7.1's own rule would push their facts to the medium detent and fail acceptance 1.
- *Recommendation:* measure the detent instead of fixing it (M6). Keep line 4 to one line (S12). Fold the sample mark into the status row ("Sample sky" in place of "Live sky") rather than a 42 pt row. That last point overrides 7.1's States row ("the sample row above the status") and wireframe 07, which has no sample row, so it is the lead's decision.

**k. Where the place card's countdown fix belongs.**
- *Model:* `ConditionsModel.init` defaults `selectedDay` to today (ConditionsModel.swift:152–154). Its headline is that day's intent window, so a model opened at 6:20 PM names a window that has already ended.
- *Panel:* `PanelModels.follow` (PanelModels.swift:75–79) selects the chip's day and window.
- *Recommendation:* both, split by responsibility.
  - **The default belongs in the model.** With no day given it should open on the first day whose intent window has not ended, which is E15's rule for the week and E6's "next" for the chip. Then every consumer (Mac card from a pin, widgets, intents) is right without the Panel.
  - **The override belongs in the Panel.** Only the Panel knows the context: the Results' shared target, a stop's day. Keep `follow` for that.
  - The model change is the conditions worker's (IterFeatures/Conditions, now idle); the lead routes it.

## DESIGN-STANDARDS section 6, item by item

P pass · F fail · ? cannot tell from these stills (the references hold panel content only: no map, no glass, no system sheet).

| # | | # | | # | | # | |
|---|---|---|---|---|---|---|---|
| 1 | P (no glass in Panel: grep) | 15 | P (no tab bar) | 29 | ? (no Increase Contrast render) | 43 | ? |
| 2 | ? | 16 | ? | 30 | P (coral: Add to Trip, Start Trip, Navigate, plates) | 44 | ? |
| 3 | P (Panel draws no background) | 17 | ? | 31 | n/a | 45 | ? |
| 4 | P (grep: no private API) | 18 | ? | 32 | ? | 46 | ? |
| 5 | P | 19 | ? (Mac docked 280 renders; window not drawn) | 33 | ? | 47 | ? |
| 6 | ? | 20 | P (text styles only; 0 fixed sizes; smallest 11 [10]) | 34 | ? | 48 | ? |
| 7 | ? | 21 | F at AX3 (M13, S16); AX5 ? | 35 | ? | 49 | P (N1) |
| 8 | ? | 22 | P | 36 | ? | 50 | P |
| 9 | ? | 23 | P | 37 | P (circles 44, chips in 44 rows, tiles 56, cells 56) | 51 | ? |
| 10 | ? | 24 | P | 38 | ? | 52 | P (K1, K4 small) |
| 11 | ? | 25 | ? | 39 | P in code (10 header traits); ? at runtime | 53 | ? (no Tight leg in sample; arithmetic not rendered) |
| 12 | n/a (shell) | 26 | P (measured, light and dark; see i) | 40 | ? | 54 | P |
| 13 | P | 27 | P for status and dash; ? greyscale | 41 | ? | 55 | P |
| 14 | n/a | 28 | P, but see M2 | 42 | P in code (light bar summaries); ? spoken | | |

Measured dark text contrast on black: secondary 10.3 to 11.6:1; chips 5.6:1 (58), 10.7:1 (31).

## Acceptance tests

- **2.1:** 1 P (top row only at small; mark ?) · 2 P (card bottom at 265 pt of 437) · 3 P · 4 P · 5 ? · 6 P.
- **2.2:** 1 ? · 2 P for "arch" ("mesa" not rendered) · 3 P for the unavailable line · 4 ?.
- **2.3:** 1 ? · 2 ? · 3 ? · 4 ? · 5 ? (no low-confidence result rendered) · 6 P ("about", per the value workers' change; the acceptance text is stale) · 7 P · 8 ? · 9 ? · 10 P · 11 ?.
- **2.4:** 1 P (loading keeps sun, moon and bar) · 2 P · 3 ? · 4 P · 5 see d · 6 P at the default size (87 / 80 pt tiles, four across), larger sizes ? · 7 ? · 8 P · 9 P (grid ends at 753.5 pt, EST).
- **2.5:** 1 P Thursday, **F Friday (M5)** · 2 ? · 3 P · 4 F as worded (ruling b) · 5 ? · 6 ? · 7 P · 8 P by arithmetic.
- **7.1:** 1 P `leaveSoon`, **F `atStopStayCost` (M6)** · 2 P · 3 P (`armedEarly`) · 4 ? · 5 ? · 6 ? · 7 P · 8 ?.

## The Panel source, read cold

The data flow is visible: `PanelModels` holds the models, screens read them, and taps go to `AppNavigator`. What is not right:

1. **Chip-state mapping in five places:** PanelMapping.swift:15–26 and :59–61, PlaceCardView.swift:96 (tier), TripView.swift:241–246 (with its own `LightBand(score:)` band, duplicating `PanelMapping.band`), and GoTrayView.swift:99–104. "Provisional or quick means dashed" should live in one function.
2. **The window-detail lookup `conditions.headline.flatMap { … windows.first { $0.kind == h.kind } }` three times:** PlaceModules.swift:191, :271, :335, plus a fourth variant at :50–54. Make it one accessor.
3. **Negative padding hacks:**
   - `.padding(.horizontal, -PanelMetrics.margin)` at TripView.swift:35, PlaceCardView.swift:67 and GoTrayView.swift:31: the row adds its own margin and the screen undoes it.
   - `.padding(.vertical, -(PanelMetrics.target - 20) / 2)` at PanelChrome.swift:284 and PlaceModules.swift:155 assumes a 20 pt line height, which is wrong at every other text size.
4. **Magic numbers outside PanelMetrics:**
   - SuggestionsView.swift:121–123: 60 and 14.
   - SuggestionsView.swift:184 and HomeView.swift:238: 28, in duplicated header builders.
   - PlaceModules.swift:157 (340), :284 (200, the cause of S1), :338 (96), :349–350 (6, 8).
   - ResultsView.swift:90: `44 : 28` instead of `PanelMetrics.target`.
   - PanelChrome.swift:83 (−12) and :140 (+4).
5. **Duplicated builders:**
   - The same "Dec 8 – 11 · 9 stops": HomeView.tripDetail (:177–180) and SuggestionsView.tripLine (:166–169).
   - The same section header: HomeView.sidebarHeader (:236–241) and SuggestionsView.listHeader (:182–187).
   - SampleRow and OfflineRow (PanelChrome.swift:231–262) differ only in words and symbol.
6. **Options nobody passes:**
   - `RowDivider.inset` (PanelChrome.swift:313–322) is never passed and is compared against a sentinel 48.
   - `ChipCaptionText` (PanelMapping.swift:103–109) is a one-function enum, called once (:92) with `device: nil`, a parameter it ignores.
   - `PanelMapping.symbol(kinds:category:)` is called once (ResultsView.swift:258), always with `category: nil`.
   - `PanelPresentation.inspector` (PanelMetrics.swift:10–11): no view branches on it.
7. **Wrappers that only forward:** `ResultsView.rowStyle` (:35) is a constant, and `countText` (:93–98) is a VStack around one Text.
8. **Data made in views:**
   - GoTrayView.swift:153–176 computes `Astronomy().sunEvents` and filters the schedule in the body, so the tray's light bar is not the snapshot's, and for a finished trip it draws nothing (M7).
   - GoTrayView.swift:127 parses the station ID by splitting `stationName` at its first space.
9. **`GoBandOrder` (GoTrayView.swift:181–193) maps enums by declaration index.** If either enum is reordered, it mismaps silently. Switch explicitly.
10. **Silent device-zone fallbacks:** GoTrayText.swift:27 and TripView.swift:123 fall back to `.current`, so a time can be drawn in the device's zone without saying so.

## What still images cannot check

Check these in the running app:
- The map behind the panel.
- Glass, and the Apple Maps mark and Legal link above the small sheet and the Go tray.
- The Dynamic Island.
- Real detent heights on device.
- The system search field (the references draw a text stand-in, which is why the query shows "Canyonlan…").
- Motion and Reduce Motion.
- VoiceOver sentences.
- Increase Contrast, Reduce Transparency, AX5, Double-Length and right-to-left.
- iPad layouts, and the Mac window at its four test sizes.
- Every interaction:
  - Why 58's disclosure (where 11 mi will show, ruling c).
  - The leave-by arithmetic.
  - Sort Now's size and fade.
  - Week-cell selection driving modules 3, 5 and 6.
  - Drag to reorder and Undo.
  - Swipe to delete a recent.
  - The completer's timing.
- The drives-loading, stale, Tight and Does-not-fit trip states, none of which has a reference.
