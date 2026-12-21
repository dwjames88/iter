# Review 4: the six panel screens after the REVIEW-3 fixes, and the two shells

Reviewed 21 December 2026 on branch `redesign-spec4` at 7bcf88bd.

**What was reviewed:**
- The Panel's code: `Packages/Iter/Sources/IterScreens/Panel/**` and the kit changes under `IterUI/**`, diffed against a6f3f0c4.
- The 110 screen references (106 re-recorded in c04d9b84, 4 new) and the re-recorded kit references, each compared with its a6f3f0c4 version pixel by pixel.
- `iOS/Sources/Shell2/**` and `Mac/Sources/Shell2/**`.

**Checked against:** DESIGN.md as amended (with "Changes after REVIEW-3" and "Changes after the shells were built"), the regenerated wireframes, SAMPLE-DATA.md as corrected, and DESIGN-STANDARDS section 6.

**How:**
- Nothing was edited apart from this file. Nothing was built, tested or launched.
- Every figure comes from throwaway scripts that read the PNGs. Every reference is 2x. Positions are in points, with the PNG's pixels in brackets.

## Verdict

| Screen | Ready to show the owner? |
|---|---|
| K1 Home | **iPhone yes, Mac no.** In the Mac sidebar the trip rows' text starts at 41 pt and the Recents rows' at 37 pt (N-M4). |
| K2 Suggestions | **iPhone yes, Mac no.** The S8 fix moved the Mac rows' text to 37 pt but left the dividers at 60 pt (N-M3). |
| K3 Results | **Yes.** One should-fix: the quick row's third line is cut to "1 so…" at 402 (N-S6). |
| K4 Place card | **No.** At 402 and 375, "tomorrow" sits 3 pt above the locality's baseline; this was not asked for and came with S14 (N-M1). The ridge symbol stops 2 pt short of its words (N-M2). |
| K5 Trip | **Yes.** Every time reconciles: Thursday in 12 h and 24 h, at 375, on the Mac, at AX3, Friday and drives-loading. |
| K6 Go | **Nearly.** `atStopStayCost` loses its only sample mark when "Sample sky" yields (N-S10). `drivingMissed`'s line 4 takes two lines, against D14 (N-S11). |

New findings: **Must fix 4 · Should fix 14 · Note 13.**

## REVIEW-3 items, re-measured

| Item | Status | Measured (spec) |
|---|---|---|
| M1 selected week cell | FIXED | The Tue 8 sunrise cell is outlined in ink at 402, 375, 360, docked and provisional. The code selects by `cell.day == selectedDay` and passes `dayOffset`, which is the grid's `Column.id` (PlaceModules.swift:290–294; WeekGrid.swift:254). That is correct off the first column too, but untested: PanelScreenTests.swift:184 checks only `cells.first` |
| M2 legend contradicts screen | FIXED | "Dashed: low confidence or quick forecast"; "58 Good · Quick forecast" |
| M3 terrain line offset | PARTLY | "58" and "Sun" both start at 53.0 pt [106 px] (builder's claim holds) and on the Mac at 44 pt [88]. But the ridge symbol is 18 pt wide in a 20 pt slot [66–102 px], leaving 2 pt before "Sun" against 7.5 pt after the bars (N-M2) |
| M4 terrain minutes | FIXED | "first 9 min" on the trip at 402, 375, 24 h, Mac and AX3. The card's rule is now the displayed difference: Tue 7:24 to 7:32 = 8 ✓. No reference draws Thursday's card |
| M5 Friday | FIXED | 12:44 + 2 h 6 min = 2:50 park · 18 min margin; 3:08 Fuel (no "about"), 20 min stop; 3:28 leave; + 24 = 3:52; + 8 = 4:00 set up; + 20 = 4:20 Goblin Valley. The first leave reads "Latest time to leave" |
| M6 small tray clipped | PARTLY | Heights 181 / 181 / 205 / 227 pt [362 / 362 / 410 / 454] for leaveSoon / stayCost / drivingLate / drivingMissed, all ≤ 280 (claims hold). The status stays on one line. But `drivingMissed`'s line 4 wraps (N-S11), and the two tallest iOS trays end in a 1 px grey line (N-S12) |
| M7 finished | FIXED | No button row, no Today; Close beside the line, as the 7.1 table has it |
| M8 leaveNow Arrive | FIXED | 4:18 PM + 1 h 30 min = 5:48 PM; margin left 6:01 − 5:48 = 13 ✓ |
| M9 Home loading | FIXED | Chips draw "–" and differ from the medium reference |
| M10 Next Trip at 375 | FIXED | Name and countdown on one line; pairs on one row. The card runs from 134.0 to **265.5 pt** [268–531] at both 402 and 375. The builder's 260.5 does not match my measurement, but the heights are equal |
| M11 Ask Iter text | FIXED | 65.0 pt [130] against the rows' 65.5 [131] (claim holds). The Ask glyph is still 6 pt off the circles' column (N-S7) |
| M12 Mac Recents header | FIXED | `footnote` semibold, secondary, the same as Trips and Saved Places |
| M13 AX3 trip | FIXED | Share symbol inside its 44 pt circle; both sun labels ("7:25 AM", "4:56 PM") kept, the 12 AM labels dropped; "9 min margin" whole; "10 min / margin" breaks at a word |
| S1 Sky in two columns | FIXED | Two columns at 402 and on the Mac card; stacks at 375 (cloud bars need 150 + values), as the rule allows |
| S2 Sun and Moon | FIXED | Three aligned columns (times end at 242.5 pt, bearings at 332.5); On Map in the title row. The last column ends 36.5 pt short of the module's edge (N-S3) |
| S3 Worth Knowing | FIXED | "straight-line" whole; values under their labels; origin words as 6.5 |
| S4 Now module | PARTLY | Wind now "5 mph SSE". The live score is coded (PlaceModules.swift:506–509), but the sample has no live reading, so no reference shows it |
| S5 "Quick forecast" | FIXED | On the card's status line and the K3 row. The K3 line is cut (N-S6) |
| S6 "0 Places" | FIXED | No count in failed or empty; Sources carries the violet warning in failed |
| S7 Pick a Date | FIXED in code | ResultsView.swift:228 (a menu cannot be seen in a still) |
| S8 Mac Suggestions wrap | FIXED, then **REGRESSED** | "Golden hour 4:14 PM tomorrow" fits on one line with bare 16 pt symbols, but the dividers stay at 60 pt while the text moved to 37 (N-M3) |
| S9 Desert Favourites | FIXED | Folder row with count 3 |
| S10 Add Stop | FIXED | Dashed plus centred on the spine at 113.75 pt [206–249]; label at 136 pt [272], on the content edge (136.5) |
| S11 dark night | FIXED | 1 pt casing (187, 169, 157) on black, about 9:1; night segment (7, 13, 31) now bounded |
| S12 leave-by line | PARTLY | One line everywhere except `drivingMissed` (iOS and Mac) |
| S13 paused | FIXED | "Paused" (info), trip name, Resume; no empty rows |
| S14 narrow cards | PARTLY | iOS 280: "tomorrow" beside the chip. Mac docked: symbol-only week labels and sun-only light bar ✓, but each symbol sits on a row of its own (N-S5) |
| S15 confidence bars | FIXED | Bars. While quick they still draw the high level (N-S2) |
| S16 Home AX3 | FIXED | "Horseshoe Bend" and "about 38 min drive" whole. The dividers did not follow the text (N-S8) |
| D1 | FIXED | Same figures on trip and card, but computed in two places (code 1) |
| D2 | FIXED in code | 12 mi in Sky. The Why caption is in code (PlaceModules.swift:233; 7:24:09 → 7:24, 8:05:21 → 8:05 ✓), but no reference opens Why. PanelScreenTests.swift:188–190 still asserts "11 mi" (note 2) |
| D3, D4, D5 | FIXED | See M5, M8, M10 |
| D10 | FIXED | `k5-trip-drives-loading`: Leave and Park "–:––"; Walk in 6:55 / 3:04 and Set up 7:05 / 3:54 kept |
| D11 | PARTLY | Add Stop on the spine ✓. The iPhone disclosure is in code (TripView.swift:212) but drawn in no reference |
| D12 | FIXED | Legend under the grid on phones, in the title row on the Mac card. Foot: see ruling below |
| D14 | PARTLY | Detent measured and capped ✓; "Sample sky" ✓. Line 4 wraps in `drivingMissed`, and the sky word can vanish (N-S10, N-S11) |
| Spine and rings | holds | Centre 113.75 pt [227.5] on iOS, 91.75 [183.5] on the Mac. Rings 7.5 pt on iOS [221–235] and 7.0 on the Mac [178–191]. Plate 9 pt clear of the lane's ink |
| Navigate, rows | holds | Navigate 124 × 43.5 pt. Completion rows 52.5 pt apart [766 → 871 → 976]; Saved rows 56.5 |

## Arithmetic

Every time on every reference that shows times was redone, including the four new ones; all reconcile. Thursday (6:08 / 6:46 / 6:55 / 7:05 / 7:25 / 8:07 / 1:57 / 2:54 / 3:04 / 3:54 / 4:14; spare 8:07 to 1:57 = 5 h 50 min) and its 24-hour twin (06:08 … 13:57) are identical on the Mac inspector, at 375 and at AX3.

| Check | Arithmetic | Result |
|---|---|---|
| Drives | 38 + 57 = 1 h 35 min; 7 + 133 + 188 + 22 + 38 + 57 + 126 + 24 = 595 min = 9 h 55 min | ✓ |
| Terrain, Thursday | 7:25 to 7:34 = 9 | ✓ |
| Terrain, Tuesday card | 7:24 to 7:32 = 8 | ✓ |
| Terrain, Delicate Arch | 4:46 to 4:56 = 10 | ✓ |
| Terrain, Goblin Valley | 4:52 to sunset 5:01 = 9 | ✓ |
| Friday | see M5 | ✓ |
| Go, all cases | leaveSoon 6:29 − 20 − 8 − 13 − 80 = 4:28, 4:17 to 4:28 = 11, arrive 5:48; drivingLate 5:46 vs set-up 5:31 = 15; drivingMissed 5:01 + 2 h = 7:01 > 6:28; drivingOnTime 5:01 + 21 = 5:22; stayCost 6:04 + 55 = 6:59, 5:58 to 6:28 = 30 | ✓ |
| Sun and Moon | 7:24 AM 119° ESE; 4:58 PM 241° WSW; Moon 0%, new, rises 7:23 AM 125° SE (SAMPLE-DATA 3) | ✓ |

## New findings

### Must fix

**N-M1. K4: "tomorrow" sits 3 pt above the locality's baseline.**
- *Where:* `k4-place-library-402` and `-375` (also `k4-place-loading`, `-provisional`, `-results`).
- *Evidence:* the locality's baseline is at 122.0 pt [244]. "tomorrow" is now at 119.0 [238]; at a6f3f0c4 it was at 122.0. Wireframe 05 has the two on one baseline.
- *Cause:* PlaceHeaderLayout places the locality (`subheadline`) and the day word (smaller) top-aligned at the same y.
- *Change:* place subview 3 so that its `.firstTextBaseline` equals subview 2's (PlaceHeaderLayout.swift, the side branch).

**N-M2. K4: the ridge symbol all but touches its words.**
- *Where:* every K4 reference with a terrain line, and the Mac card.
- *Evidence:* `mountain.2` at `caption2` is 18 pt wide [66–102] in the 20 pt `iconSlot`, so "Sun" starts 2 pt after it. The bars on the line above end 7.5 pt before "58". On the Mac the gap is about 1.5 pt.
- *Change:* keep the words at 53 pt and draw the symbol at most 16 pt wide, so it ends at least 4 pt before the words. Either size it down inside the slot, or widen `PanelMetrics.iconSlot` to 24 and move both lines' words together.

**N-M3. K2 Mac: dividers start 23 pt right of the text.**
- *Where:* `k2-suggestions-300`, light and dark.
- *Evidence:* dividers run from 60 pt [120]; row text starts at 37 [74]. Before S8 the text was at 61, so this is a regression from that fix.
- *Also:* there is no divider under Delicate Arch or Keyhole Arch, only under the first row of each pair. Wireframe 10's sidebar draws no dividers.
- *Change:* draw no dividers in the sidebar presentation (SuggestionsView `RowDivider()` ×6 → sheet only). Otherwise inset them by `presentation.symbolSlot` and draw them under every row.

**N-M4. K1 Mac sidebar: two text edges in one list.**
- *Where:* `k1-home-300-large` and `-medium`.
- *Evidence:* trip rows' text starts at 41 pt [82]; Recents at 37 [74]. Their symbols are at 17 and 15 pt. Wireframe 10 aligns both at 54.5 [109].
- *History:* this was already in a6f3f0c4. REVIEW-3 missed it.
- *Change:* trip rows take the same 16 + 8 slot as `RecentRow` (HomeView `sidebarTripRow`, `PanelMetrics.sidebarSymbol` and `sidebarGap`).

### Should fix

**N-S1. K4 quick forecast: the Next light module shrinks when the full forecast lands.**
- *Evidence:* "Quick forecast from Sample data. More / sources loading…" takes two lines, so the module is 235.5 pt [470–941] against 219 when final [470–908]. Everything below jumps 16.5 pt.
- *Spec:* 2.4 States: nothing shifts when data lands.
- *Change:* a one-line foot (see the foot ruling below), or reserve the second line in both states.

**N-S2. K4 quick forecast: the bars still say high confidence.**
- *Evidence:* the bars draw all three levels beside "58 Good · Quick forecast". The glyph says what D12 removed from the words ("never High confidence beside a dashed chip").
- *Change:* while `isQuick`, draw no bars or the low level (PlaceModules.swift:157–163). The lead decides which.

**N-S3. K4 Sun and Moon: the columns stop short of the module's edge.**
- *Evidence:* bearings end at 332.5 pt [665]. Every other module's values end at 369 [738]: Sky's 12 mi, Worth Knowing's 6,102 ft. At 375 the gap is 10 pt [665 vs 685].
- *Change:* give the name column the flexible width, so the bearing column ends on the content edge (PlaceModules.swift:461–471).

**N-S4. K4 Hour by Hour opens with fragments of the 5:00 AM column.**
- *Evidence:* "M" and "h" fragments sit in the leading margin [x 30–45] at 402 and 375. At rest the strip should show only whole columns.
- *Ruling on the negative padding:* keep it (PlaceModules.swift:398–400). It is paired with `contentMargins`, which is the bleed idiom.
- *Change:* fix the opening position: anchor the first shown hour at the content margin, not the scroll view's edge.

**N-S5. K4 narrow cards: two departures from wireframe 14.**
- *iOS docked 280:* the source line breaks inside "run / 6:00 PM".
- *Mac docked 280:* each week row's symbol sits on a row of its own above the cells. That is three extra rows of about 12 pt each; wireframe 14 puts the symbol beside the row's cells.
- *Change:* break only at " · ", as D14's rule. Draw the symbol column beside the cells in the narrow form (R14: "a pinned symbol column beside cells").

**N-S6. K3 quick row: a word is cut at 402.**
- *Evidence:* `k3-results-quick`: "Quick forecast · Arch · 1 so…".
- *Change:* while quick, drop "· 1 source" (the sheet has it), so the line ends whole. The lead decides.

**N-S7. K2: the Ask glyph is 6 pt off the symbol column.**
- *Evidence:* `sparkle.magnifyingglass` is centred at 39.75 pt [64–95]; the circles and their glyphs below are centred at 33.75 [67.5].
- *Cause:* the glyph is centred in the whole 48 pt slot (circle plus gap), not in the 36 pt circle (SuggestionsView.swift:113–114).
- *Change:* `.frame(width: circle)` then `.padding(.trailing, PanelMetrics.symbolGap)`.

**N-S8. AX3: the dividers still start where the circle used to end.**
- *Evidence:* `rows-phone-ax3` dividers start at 64 pt [128], `k1-home-…-ax3` at 107 [214], while the text now starts at 17 [34].
- *Change:* divider inset = text's leading edge (kit `PlaceRowView` and HomeView `RowDivider`).

**N-S9. K5 AX3: the strip hides the selected day.**
- *Evidence:* the day strip shows Tue 8 and Wed 9; the selected Thu 10 is off screen. This was already in a6f3f0c4.
- *Change:* scroll the selected day into view, or wrap the strip to two rows at accessibility sizes.

**N-S10. K6 atStopStayCost: no sample mark.**
- *Evidence:* the sky word yields so the status fits, and with it goes the only sample mark: the tray shows a 72 chip with no "Sample".
- *Spec:* the 2.1 sample row's own exception and 7.1 States: the Go tray says "Sample sky" in its status row.
- *Change:* in a sample run let "sky" go first and keep "Sample" (GoTrayView.swift:59–63, 124–128).

**N-S11. K6 drivingMissed: line 4 wraps.**
- *Evidence:* "after golden hour ends at 6:28 PM · / Dead Horse Point" takes two lines on iOS and the Mac.
- *Spec:* D14: line 4 stays on one line.
- *Cause:* `GoTrayLine.window` is nil for this case, so nothing is dropped before the wrapping fallback (GoTrayView.swift:99–104).
- *Change:* treat "after golden hour ends at 6:28 PM" as the droppable window part; the facts already give the window.

**N-S12. K6: a grey line at the bottom of the two tallest trays.**
- *Where:* `k6-go-drivingLate-402-small`, `k6-go-drivingMissed-402-small`.
- *Evidence:* the last pixel row is (141, 141, 141) across the full width. It is absent from the other 21 small trays and from their Mac twins.
- *Likely cause:* the tray's content overflows its measured height by a fraction, and the `ScrollView` shows an edge. Cannot tell from a still.
- *Change:* check on device; round the published height up (`GoTrayHeightKey`).

**N-S13. Code: two terrain rules.**
- *Evidence:* `PlaceText.terrainMinutes` (PlaceText.swift:24–28, `TripText.shownSeconds`) and `BuildStop.terrainNote` (BuildValues.swift:266–280, `BuildClock.minutes`, :455) compute the same as-displayed difference.
- *Also:* TripView.swift:251 turns the minutes back into seconds for the kit.
- *Change:* one function (in `TripText`), called by both.

**N-S14. Code: "provisional" is still worked out four ways.**
- *The shared part:* `PanelMapping.isDashed` (PanelMapping.swift:16) is `a || b`. Two callers pass a constant (TripView.swift:261 `isLowConfidence: false`; GoTrayView.swift:139 `isProvisional: false`).
- *The four inputs:* `s.isQuick` (PanelMapping:28), `c.isProvisional` (:85), `s.scoreIsImproving` (TripView:261), and `headline.tier != .complete`, written twice (PlaceCardView.swift:96, PlaceModules.swift:135).
- *Change:* one `isProvisional` per value type, in one file. The rule is shared; its inputs are not.

### Notes

1. **Panel references and R3.** Every `k4-…-ios` reference draws Close beside Share, because they are the Panel's own bar. The iPhone never shows that bar (the shell passes `showsBars: false`), and frame 05 has Back and Share only. The references do not show what the phone shows.
2. **A stale test.** PanelScreenTests.swift:188–190 asserts `distance(18.5 km) == "11 mi"` with the messages "the Sky module's right column: 11 mi" and "18.5 km is 11.5 mi". It tests a literal, not the screen, and contradicts D2 (12 mi; 18.5 km is 11.495 mi).
3. **Stale comments.** BuildValues.swift:259 gives the example "first 8 min" (D1: 9). PhoneShell2.swift:16 says the tray "about 217" stands in; the code uses 205 (:25).
4. **N8 still open.** `k5-trip-loading` is byte-identical to a6f3f0c4: a random-UUID skeleton that never resolves.
5. **K1 small references.** They are still 104 pt tall; R2's pill is `.height(76)`.
6. **Go facts repeat the display.** drivingLate and drivingMissed show "Arrive 5:46 PM" / "7:01 PM" as the display and again in the facts. drivingOnTime shows "Arrive in 21 min" and "Drive · live 21 min". The 7.1 facts are the same in every phase; whether they change while driving is the lead's call.
7. **Drives loading.** The header still reads "Driving 9 h 55 min", and Thursday "1 h 35 min", while every drive row says "Working out the drive…". 2.5 States is silent on the totals.
8. **Kit gallery numbers.** `timeline-others` shows "12:44 PM … Arrive about 2:50 PM" then "about 5:19 PM Fuel", and "2 h 6 min · 75 mi" against the sample's 92 mi. That is harmless in a gallery, but the owner checks every number he is shown.
9. **Finished tray.** "Canyonlands Weekend is / finished" leaves one word on the second line.
10. **Sources module.** It is nine identical lines of "Sample data · run 6:00 PM · just now": a plain run of text in a sample run.
11. **Hit areas.** `PanelMetrics.hitSlop` still assumes a 20 pt line (PanelMetrics.swift:72). It now sizes only hit areas, so at large text sizes they come out a little smaller or larger than intended.
12. **Astronomy in the Panel.** `Astronomy().sunEvents` is still computed in the Panel (GoTrayText.swift:148), not read from the snapshot (REVIEW-3 code 8, partly).
13. **The Mac map in Go.** Mac `Shell2Map` passes no `go:` (Mac Shell2Map.swift:26), so R4's Go map is built on iOS only. Is that meant?

## Unexplained changes in the re-recorded references

Every changed region of every K1 to K6 main reference and state was accounted for. These are the changes that no REVIEW-3 item, D or R explains:

| Reference | Box (px) | Change | Verdict |
|---|---|---|---|
| all `k1-home-*-ios` | y 156–227, full width | Category chips 4 pt narrower each: padding 14 → 12 from the shared `PanelChipStyle`. Viewpoints chip 32–305 → 32–297 | Benign, closer to frame 03 |
| `k1-home-402-large`, `-medium` | y 648–757, x 129–500 | Saved rows 0.5 pt higher; locality line 2.5 pt narrower [130–499 → 130–494], tighter letter-spacing | Unexplained. Check that the row's text column has not narrowed |
| `k4-place-library-402`, `-375`, `-loading`, `-provisional` | y 223–244, x 664–769 | "tomorrow" 3 pt up, off the locality's baseline | **Regression (N-M1)** |
| `k3-results-402`, `-375`, `-24h`, `-searching`, `-failed` | y 35–65, x 418–555 | Field text now whole ("viewpoints near Canyonlands") at 402 | Benign |
| `k3-results-300`, `k2-suggestions-300` | y 24–49, x 452–489 | Mac field's clear button 6 pt further left [464 → 452] | Benign, unexplained |
| `k2-suggestions-300` | dividers y 444, 743, 953 | Unchanged at 60 pt while the text moved to 37 | **Regression (N-M3)** |
| `k6-go-drivingLate`, `-drivingMissed` `-402-small` | last row | 1 px grey line | N-S12 |
| `light-bar-*` (kit) | hour labels | Anti-aliasing only: max 35/255 at glyph edges, same extents | Benign |
| `rows-phone-ax3`, `rows-phone-375-ax3` | dividers at x 128 | Circle removed (R14) but the inset kept | N-S8 |

Everything else is one of the fixes:
- Rings and Add Stop on the trip.
- D5 pairs on Home.
- Row heights (N3) and Ask (M11) on K2.
- The modules on K4.
- Heights and lines on K6.

The 9 references not re-recorded are the small detents, the empty states and `k5-trip-loading`; each is byte-identical to a6f3f0c4.

## Rulings and judgements asked for

**Builder's three kept items.**
- *Hour strip's negative padding:* keep (N-S4 fixes the opening position, not the padding).
- *`PanelPresentation.inspector`:* the shells pass it (PadShell2.swift:94; TripInspector.swift:20, 25), but no Panel view branches on it; every check is `== .sheet`. It behaves exactly as `.sidebar`. Either delete it or give it a behaviour; which is the lead's decision.
- *Station id parsed from the name (GoTrayView.swift:167):* acceptable until phase 2 adds the field, but it takes the first word of any name. Guard it with a four-letter ICAO pattern, else show no id.

**Quick-forecast foot until phase 2.**
- *Live run:* "Quick forecast from MET Norway. More sources loading…" is acceptable: true, and it names only what it knows.
- *Sample run:* "Quick forecast from Sample data. More sources loading…" says more sources are loading where none exist, and its second line moves the page (N-S1).
- *Recommendation:* in a sample run, "Quick forecast · Sample data", on one line. The lead decides.

**AX3 row without circle or kind symbol (O-h).**
- The row is still legible as a place: name, figure line, locality, chip and its sentence.
- But on Home the kind is gone entirely: the third line is the locality, and D17 defers kinds.
- He would notice the stray divider (N-S8) before the missing symbol.
- *Recommendation:* keep no circle. Whether a 16 pt kind symbol should lead the name at AX3 is the lead's decision.

**Other provisional choices.**
- *Cloud bar at 0% as an empty track:* reads as zero with "0%" beside it. Keep.
- *Bars for confidence:* read as signal strength. Keep, with N-S2.
- *Dark casing:* the night is now a bounded shape at about 9:1. Keep.
- *Add Stop on the spine:* matches wireframe 10 to the point. Keep.
- *"Sample sky" in the status row:* keep, with N-S10.

**Go tray bottom padding.**
- *Built:* the Panel's reference puts 24 pt under the facts' ink [314 → 362 px]. With the sheet's 34 pt home-indicator area, that is **58 pt** from the facts to the screen's bottom.
- *Wireframe 07:* **44.5 pt** (facts' ink at 829.5 of 874; the indicator bar at 861–865.5).
- *Recommendation:* on a phone, where the sheet already keeps the home-indicator area clear, the tray's bottom padding should be **4 pt, not 16**, so `GoTrayHeightKey` = content + 4. That gives about 46 pt. Keep 16 on the Mac. The lead decides.

## DESIGN-STANDARDS section 6: what changed since REVIEW-3

| Item | Was | Now | Why |
|---|---|---|---|
| 21 | F | PARTLY | M13 and S16 fixed; N-S8, N-S9 |
| 26 | — | P | Dark casing about 9:1 |
| 28 | — | P, with a caveat | The quick word replaces the confidence word; the bars still contradict it (N-S2) |
| 37 | — | P | Navigate 124 × 43.5; Add Stop 22 pt mark in a 44 pt row |
| 49 | P | **F** | N-M1 to N-M4, N-S3, N-S7 |
| 50 | — | F for `atStopStayCost` | N-S10 |
| 52 | — | P | Small Go tray carries the facts at 181 to 227 pt |
| 53 | ? | ? | Tight and Does not fit are in words in the kit gallery, but no reference opens the arithmetic |

Acceptance changes:
- 2.1 #2: P, card bottom 265.5 pt at both widths.
- 2.5 #1: P, Friday now reconciles.
- 2.5 #4: P as reworded.
- 2.5 #9: P.
- 7.1 #1: P, with N-S11 and N-S12.

## The shells, for the consolidation brief

**Duplicated between iOS and Mac (file:line):**
- *`Shell2` class:* iOS Shell2.swift:8–43 and Mac Shell2.swift:9–43. `models`, `session`, `navigator`, `init` and `openTrip` are identical; `applyLaunch` differs only by `detent:`.
- *`Shell2Map`:* iOS Shell2Map.swift:10–51 and Mac Shell2Map.swift:10–41. Identical except iOS's Go branch (:28, :37–44). Both keep the 20 ms wait for size and insets (iOS :36, Mac :34) that R9 makes redundant; "Not to ship" 4 names only iOS.
- *`clockLocale`:* iOS Shell2.swift:73–79 and Mac MainWindow2.swift:131–137, identical.
- *`inPlace` / `rootLevel`:* iOS PanelStack.swift:16–17 and Mac Window2Layout.swift:44–45, identical.
- *The pushed-path binding:* PanelStack.swift:20–22 and SidebarPanel.swift:19–27 (the Mac adds the floating card).
- *The search actions, three times with different clear rules:* PanelRoot.swift:90–97, SheetSearchField.swift:27–37 and SidebarPanel.swift:56–69. The iOS field clears on any empty text; the Mac only from Results.
- *Trip trailing items (Share, More):* PanelStack.swift:52–55, PadShell2.swift:84–90 and PanelRoot.swift:76–77.
- *The More circle:* drawn again with literals 44 / 16 / 10 in SheetSearchField.swift:52–57, copying `PanelSearchRow.moreMenu`.
- *Sidebar-steps-aside rule:* the same shape twice, PadShell2.swift:30–32 (1180) and Window2Layout.swift:38–40 (1040).

**Dead or one-use:**
- `Shell2Root.old: IOSShell` (iOS Shell2.swift:47, 64, 68) exists for the rig line and the container only.
- `PanelPresentation.inspector` (see rulings).
- PhoneShell2's own tray measuring (:18–19, :34–38, :49–51: a 150 ms sleep and a 205 fallback) duplicates `GoTrayHeightKey`; "Not to ship" 3.
- `SheetSearchField.grabberHeight` (12) serves both as the inset of a field-less page and as the tray's chrome (PhoneShell2.swift:25).
- Magic numbers in the shells: PhoneShell2 104 / 148 / 28 / 205 / 280; PadShell2 1180 / 320–400 / 380–480; 150 ms in three places.

**R3 (no Close on a card in a stack):**
- PanelRoot.swift:67–73 draws `share; close` for `.place` and `.stop` whenever `showsBars` is true.
- Shells that pass `true`: Mac SidebarPanel.swift:33 (every pushed level, so the docked card; `k4-place-docked-280-light-12h.png` shows Back, Share and Close) and Mac TripInspector.swift:20 (a stop's card).
- iOS passes `false` (PanelStack.swift:26, 43) and is right.
- PlaceCardHost.swift:18–27 (the floating card, Close allowed) is right.

**R11 (split by kind):**
- PanelPathSplit.swift:14–20 splits at the first `.trip`, so a search or card after a trip falls into `inspector`.
- Readers: PadShell2.swift:21–27, :41, :81–82; MainWindow2.swift:37, :50, :60–62, :77; SidebarPanel.swift:16, :22–24; TripInspector.swift:19; PlaceCardHost.swift:45–47.
- TripInspector has no `NavigationStack` (:9–12), which is O-b.

**3.7 insets:**
- Mac MainWindow2.swift:87–92 takes them from the safe area plus the card's width: plausible.
- iPad PadShell2.swift:49 passes `mark: .zero` and inspector 0, relying on the system's safe area.
- iOS SheetResting falls back to `lowest + 8` (PhoneShell2.swift:106) for the system's gap.
- None of these can be checked from a still (O-a).

## What still images cannot settle

- On device:
  - Whether N-S12's line is an overflow.
  - The Go detent with the shell's grabber and the padding ruling.
  - The Maps mark's gap (O-a).
- Interactions with no reference:
  - The Why disclosure and its caption (D2).
  - The leave-by disclosure on iPhone (D11).
  - A week cell chosen off the first column driving modules 3, 5 and 6.
  - Pick a Date.
  - Thursday's place card ("7:34 AM, 9 min after sunrise").
- The live score in Now (S4), which needs a live reading.
- The shells:
  - That Back on a pushed card returns to the list at its scroll position.
  - R3 on the Mac docked card and inspector after the fix.
  - R11 with a search over an open trip.
- Settings: VoiceOver, Increase Contrast, Reduce Transparency, AX5, right-to-left, and the iPad layouts.
