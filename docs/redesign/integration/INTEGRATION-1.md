# Integration 1: the merged tree against the whole test suite

20 December 2026. Worker: integration (branch `redesign-integration`, cut from `rebuild` at `f9b3b954`). Machine: macOS 27.3 (26C62), Xcode 27.3 (27C47)
through `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`; the scripts still resolve that path and the simulators (iOS 27.2 for the
default runs, iOS 26.5 for the floor; 27.0 is never used). All caches were cold (full rebuild). This page replaces the predecessor's start of 7 December,
which was stopped while its first run was still building and landed nothing.

## 1. Result in one table

| Bundle / suite | First run on the merged tree | After this work |
|---|---|---|
| Package, macOS (`swift test -j 3`), 16 bundles | IterUITests 10 image issues; IterScreensTests 25 issues; the other 14 bundles green | see section 9 |
| `scripts/test-mac.sh` | 43 passed, 0 failed, PASS | unchanged (43 passed) |
| `scripts/test-ios.sh`, hosted bundle, iOS 27.2 | 75 passed | unchanged |
| `scripts/test-ios.sh`, hosted bundle, iOS 26.5 (floor) | 75 passed | unchanged |
| IterUITests on the iOS 27.2 simulator (`scripts/test-ios-package.sh IterUITests`) | 35 issues of 192 tests | 7 issues, all listed as REAL BREAK |
| `scripts/render.sh` then `scripts/smoke-mac.sh` (Find, and `-IterSeedTrip YES -IterSection trip`) | SMOKE PASS, SMOKE PASS (`trips=3 stops=9 route=trip`) | |
| iOS app build (`Iter iOS` scheme, `build-for-testing` on 27.2 and on 26.5) | TEST BUILD SUCCEEDED both times | |

Counts per cause (images unless said otherwise). A = score chip, D = words, G = saved order; H = antialiasing only (script verdict H); H1 = the OS or
runtime lays out a system view differently (proved by a control, see 4); REAL BREAK = left failing.

| Bundle | A + D | D (words) | G | H | H1 | REAL BREAK | fails only under load |
|---|---:|---:|---:|---:|---:|---:|---:|
| IterScreensTests, Mac | 16 (builder-panel, 8 tests) | 7 expectations (GoSectionTests, 4 tests) | 4 (saved-places, saved-places-folder) | 0 | 0 | 2 (conditions-compass-0645) | builder-panel layout (section 7) |
| IterUITests, Mac | 0 | 0 | 0 | 0 | 10 (conditions-data-state-large-0 to 4) | 0 | 0 |
| IterUITests, iOS 27.2 simulator | 0 | 0 | 0 | 4 (controls-map-stack 2, builder-header-card 2) | 24 | 7 (controls-place-actions 2, category-symbols 5) | 0 |
| Hosted Mac, hosted iOS 27.2, hosted iOS 26.5 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| The 14 other package bundles | 0 | 0 | 0 | 0 | 0 | 0 | 0 |

No failing image or expectation was explained by B, C, E, F or H0: the earlier re-record commits on `rebuild` already carry them.

## 2. How much is H (the OS update from 27.2.1 to 27.3)

The new-design component references under `Design/snapshots/redesign/components/` were recorded on 27.2.1 on 6 and 7 December and nothing intended has changed in them since.
Their failures on 27.3 are the pure measure of H.

- **Mac: 0 of 81 component images fail.** Every component suite of IterUITests passes (action tiles, score chip, rows, timeline, light bar, modules, status label, controls, sidebar, go).
- **iOS 27.2 simulator: 5 of 104 fail**, all `category-symbols-*-ios` (light, dark, contrast, ax3, 24 h). They are not antialiasing: every symbol is one whole pixel lower
  than in the reference. The control (the tree `579c78b7` that recorded them, run on this Mac now) fails the same five with the same pixel counts (11716 of 328320, 31733 of 853632),
  so the cause is the toolchain or runtime, not the code. They are left failing because the iOS gallery also cuts off the last symbol of its second row at the canvas edge, in the reference too (REAL BREAK, section 6).
- Of the 83 failing pairs in all (Mac and iOS, before re-recording) the script clears exactly four as H, all iOS, all old components: `controls-map-stack-light` and `-dark` (four of five icons antialiased differently, nothing moved) and `builder-header-card-light` and `-dark` (the bold title's edges, about half a pixel).
  Everything else moved or changed by more than edges.

So what 27.3 changed by itself is: the Mac `ContentUnavailableView` layout (10 images, H1) and nothing that is pure rasterisation on the new design.

## 3. The script: `docs/redesign/integration/snapdiff.swift`

```
swiftc -O docs/redesign/integration/snapdiff.swift -o $TMPDIR/snapdiff
$TMPDIR/snapdiff [-v] reference.png actual.png        # or:  snapdiff [-v] <folder holding reference.png and actual.png>
```
Exit 0 and `H` only when all four hold (constants at the top of the file):

1. Same size in pixels.
2. No flat area changed: a pixel whose 3x3 neighbourhood has a range of 6 or less on every channel in both images must not differ by more than 8 (the test's own tolerance). A changed fill or border shows here.
3. Ink is conserved to within one pixel of position: after a 3x3 box filter of both images no pixel differs by more than **64** of 255 on any channel, except for at most 100 pixels per million. A changed word or number, a moved or resized element, clipped or overlapping text fails here.
4. Nothing moved by a whole pixel: for each cluster of changed pixels (joined across gaps of 3 px), shifting the actual by one pixel in any of eight directions must not cut the cluster's summed difference below 50% of the unshifted one (clusters under 4000 summed difference are ignored).

Calibration, honestly: the blur tolerance started at 24, which rejected a real antialiasing-only pair (iOS `controls-map-stack`, blurMax 41 to 45, icons only) and a 0.35 px resample; I raised it to 48, which still rejected a second real one
(iOS `builder-header-card`, blurMax 58 to 60: only the bold title's edges differ, by about half a pixel, the cluster's one-pixel-shift ratio is 0.57), so it is **64**. What it must still reject sits well above or is caught by rule 4 or rule 2:
a changed word or number 133 to 148, a one-pixel move made on purpose 70 to 82 (and rule 4 reads 0.00 for it), a changed fill by rule 2. Those thresholds were therefore tuned on the same pairs I report; treat them as calibrated, not proved.

Validation by eye, before applying it to the rest. No real failure in this tree was antialiasing only apart from the two map-stack images, so the "clears" are **controlled variants of real references**, made by `perturb.swift`
(`subpixel`: whole picture moved 0.35 px right and 0.25 px down and resampled bilinearly; `edges`: edge contrast raised by 25 %), and the rejects are variants that really change something (`move1`: a band moved one whole pixel; `glyph`: a patch of text replaced; `fill`: a flat area changed by 14 on one channel).
`montage.swift` puts reference, actual and difference (red = more than 8 off) side by side; I opened one montage per group of cases. Every one of the 14 cleared pairs showed the same content with red only along glyph and icon edges;
every one of the 8 rejected pairs showed the planted change (a shifted band with moved tick labels, a pasted patch of letters, a flat rectangle). Real pairs I also looked at by eye and the script rejects: the 10 data-state images (content 9 pt lower),
the compass chips, the drive-segments rows, the place-actions tiles, the builder panel (reflow).

| id | bundle and platform | reference | variant | raw differing | flat-area px | blurMax | moved clusters | verdict |
|---|---|---|---|---|---:|---:|---:|---|
| c01 | IterUITests Mac (component) | `score-chip-light-12h.png` | subpixel | 2.719% | 0 | 41 | 0 | **H** |
| c02 | IterUITests Mac (component) | `timeline-thursday-light-12h.png` | edges | 1.669% | 0 | 12 | 0 | **H** |
| c03 | IterUITests Mac (component) | `modules-card-light-12h.png` | subpixel | 4.520% | 0 | 42 | 0 | **H** |
| c04 | IterUITests Mac (component) | `action-tiles-light-12h.png` | edges | 2.037% | 0 | 11 | 0 | **H** |
| c05 | IterUITests Mac (old component) | `sidebar-panel-light.png` | subpixel | 1.664% | 0 | 39 | 0 | **H** |
| c06 | IterUITests Mac (old component) | `conditions-factor-row-dark.png` | edges | 0.969% | 0 | 9 | 0 | **H** |
| c07 | IterScreensTests Mac (screen) | `saved-places-light.png` | subpixel | 1.850% | 0 | 37 | 0 | **H** |
| c08 | IterScreensTests Mac (screen) | `builder-panel-light.png` | edges | 0.998% | 0 | 12 | 0 | **H** |
| c09 | IterUITests iOS (component) | `rows-phone-light-12h-ios.png` | subpixel | 6.950% | 0 | 44 | 0 | **H** |
| c10 | IterUITests iOS (component) | `light-bar-light-12h-ios.png` | edges | 3.190% | 0 | 16 | 0 | **H** |
| c11 | IterUITests iOS (old component) | `sidebar-panel-ios-light.png` | subpixel | 2.296% | 0 | 44 | 0 | **H** |
| c12 | IterUITests iOS (old component) | `builder-stop-card-ios-dark.png` | edges | 1.059% | 0 | 13 | 0 | **H** |
| c13 | IterUITests iOS (component) | `status-label-light-12h-ios.png` | subpixel | 4.664% | 0 | 41 | 0 | **H** |
| c14 | IterScreensTests Mac (screen) | `find-basic-search-dark.png` | subpixel | 5.033% | 0 | 42 | 0 | **H** |
| r01 | IterUITests Mac (component) | `score-chip-light-12h.png` | move1 | 0.196% | 0 | 80 | 7 | **NOT-H** |
| r02 | IterUITests Mac (component) | `timeline-thursday-light-12h.png` | glyph | 0.044% | 152 | 140 | 0 | **NOT-H** |
| r03 | IterUITests Mac (old component) | `sidebar-panel-light.png` | fill | 1.224% | 9275 | 14 | 0 | **NOT-H** |
| r04 | IterScreensTests Mac (screen) | `saved-places-light.png` | glyph | 0.026% | 0 | 148 | 0 | **NOT-H** |
| r05 | IterScreensTests Mac (screen) | `builder-panel-light.png` | move1 | 0.612% | 0 | 70 | 36 | **NOT-H** |
| r06 | IterUITests iOS (component) | `rows-phone-light-12h-ios.png` | glyph | 0.062% | 332 | 133 | 0 | **NOT-H** |
| r07 | IterUITests iOS (old component) | `builder-stop-card-ios-dark.png` | fill | 0.446% | 9164 | 14 | 0 | **NOT-H** |
| r08 | IterUITests iOS (component) | `light-bar-light-12h-ios.png` | move1 | 0.718% | 0 | 82 | 12 | **NOT-H** |

Not covered, said plainly: the script has never seen a real macOS 27.2.1 to 27.3 rasterisation difference, because none occurred on the references that compare. If one turns up, the thresholds above are what to re-check first.
`snapdiff-results.txt` beside this file has the script's verdict on all 83 real failing pairs.

## 4. Controls: OS or code?

Each is a `git archive` of an older commit into a scratch folder, built and run on this Mac now (never in this worktree).

| Control tree | What it ran | Result | What it proves |
|---|---|---|---|
| `055f03fb` (where the builder-panel references were recorded) | BuilderPanelSnapshotTests, ConditionsSnapshotTests, macOS | builder-panel 8 of 8 pass; compass passes; data-state fails with **identical** pixel counts to HEAD (for example large-0-light 14815 of 374400) | data-state is the OS (27.3); the builder-panel and compass differences come from code |
| `6c246df3` and `a635c582` (before and after the kit merge) | BuilderPanelSnapshotTests | 6c246df3 passes 8 of 8; a635c582 fails 16 with the same pixels as HEAD run alone | the builder-panel change arrived with the kit merge (A, D), not later and not with the OS |
| `055f03fb` | IterUITests on the iOS 27.2 simulator | 34 issues; the same 30 images as HEAD with identical pixel counts (conditions-data-state-light 15581 of 249600, builder-drive-segments-light 296560 of 1263360) | those 30 iOS images were already stale against the 27.2 runtime before the redesign |
| `579c78b7` (recorded the category-symbols references) | IterUITests on the iOS 27.2 simulator | the same 5 category-symbols fail with the same pixel counts | the 1 px symbol shift is the environment, not the code |

## 5. Every failing image and expectation

`blurMax / moved` are the script's numbers (3x3 filtered maximum difference; clusters that moved a whole pixel). Mac rows are from the macOS 27.3 package runs; iOS rows from `test-ios-package.sh IterUITests` on iOS 27.2.
The builder-panel rows are from the run of those tests alone, which is what was recorded (the first whole-suite run drew them narrower, section 7).

| image | platform, bundle | pixels differing | blurMax / moved clusters | snapdiff | what differs | cause | action |
|---|---|---:|---|---|---|---|---|
| `conditions-compass-0645-dark` | Mac, IterScreensTests | 0.659% | 191 / 0 | NOT-H | 'Sunset' chip became 'Golden hour' and the row grew: the last chip 'Night' is cut off at the card's right edge | D + REAL BREAK (clip) | left failing |
| `conditions-compass-0645-light` | Mac, IterScreensTests | 0.652% | 175 / 0 | NOT-H | 'Sunset' chip became 'Golden hour' and the row grew: the last chip 'Night' is cut off at the card's right edge | D + REAL BREAK (clip) | left failing |
| `conditions-data-state-large-0-dark` | Mac, IterUITests | 4.300% | 150 / 0 | NOT-H | content 9 pt lower, text crisper (ContentUnavailableView centres on 27.3); same pixel counts on the 055f03fb tree | H1 | re-recorded `eb8ed33b` |
| `conditions-data-state-large-0-light` | Mac, IterUITests | 3.957% | 145 / 0 | NOT-H | content 9 pt lower, text crisper (ContentUnavailableView centres on 27.3); same pixel counts on the 055f03fb tree | H1 | re-recorded `eb8ed33b` |
| `conditions-data-state-large-1-dark` | Mac, IterUITests | 6.611% | 245 / 0 | NOT-H | content 9 pt lower, text crisper (ContentUnavailableView centres on 27.3); same pixel counts on the 055f03fb tree | H1 | re-recorded `eb8ed33b` |
| `conditions-data-state-large-1-light` | Mac, IterUITests | 6.017% | 186 / 0 | NOT-H | content 9 pt lower, text crisper (ContentUnavailableView centres on 27.3); same pixel counts on the 055f03fb tree | H1 | re-recorded `eb8ed33b` |
| `conditions-data-state-large-2-dark` | Mac, IterUITests | 4.492% | 150 / 0 | NOT-H | content 9 pt lower, text crisper (ContentUnavailableView centres on 27.3); same pixel counts on the 055f03fb tree | H1 | re-recorded `eb8ed33b` |
| `conditions-data-state-large-2-light` | Mac, IterUITests | 4.132% | 145 / 0 | NOT-H | content 9 pt lower, text crisper (ContentUnavailableView centres on 27.3); same pixel counts on the 055f03fb tree | H1 | re-recorded `eb8ed33b` |
| `conditions-data-state-large-3-dark` | Mac, IterUITests | 4.392% | 130 / 0 | NOT-H | content 9 pt lower, text crisper (ContentUnavailableView centres on 27.3); same pixel counts on the 055f03fb tree | H1 | re-recorded `eb8ed33b` |
| `conditions-data-state-large-3-light` | Mac, IterUITests | 3.975% | 117 / 0 | NOT-H | content 9 pt lower, text crisper (ContentUnavailableView centres on 27.3); same pixel counts on the 055f03fb tree | H1 | re-recorded `eb8ed33b` |
| `conditions-data-state-large-4-dark` | Mac, IterUITests | 4.453% | 245 / 0 | NOT-H | content 9 pt lower, text crisper (ContentUnavailableView centres on 27.3); same pixel counts on the 055f03fb tree | H1 | re-recorded `eb8ed33b` |
| `conditions-data-state-large-4-light` | Mac, IterUITests | 4.119% | 186 / 0 | NOT-H | content 9 pt lower, text crisper (ContentUnavailableView centres on 27.3); same pixel counts on the 055f03fb tree | H1 | re-recorded `eb8ed33b` |
| `saved-places-dark` | Mac, IterScreensTests | 2.753% | 223 / 0 | NOT-H | same five rows in another order: the old references held the random-id order; now name order | G | re-recorded `6bb86fb8` |
| `saved-places-folder-dark` | Mac, IterScreensTests | 1.833% | 221 / 0 | NOT-H | same five rows in another order: the old references held the random-id order; now name order | G | re-recorded `6bb86fb8` |
| `saved-places-folder-light` | Mac, IterScreensTests | 1.817% | 229 / 0 | NOT-H | same five rows in another order: the old references held the random-id order; now name order | G | re-recorded `6bb86fb8` |
| `saved-places-light` | Mac, IterScreensTests | 2.727% | 240 / 0 | NOT-H | same five rows in another order: the old references held the random-id order; now name order | G | re-recorded `6bb86fb8` |
| `builder-panel-all-days-dark` | Mac, IterScreensTests | 22.181% | 237 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-all-days-light` | Mac, IterScreensTests | 23.318% | 255 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-conflict-dark` | Mac, IterScreensTests | 23.358% | 237 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line (canvas 2800 pt now) | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-conflict-drive-dark` | Mac, IterScreensTests | 22.769% | 237 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line (canvas 2800 pt now) | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-conflict-drive-light` | Mac, IterScreensTests | 22.985% | 255 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line (canvas 2800 pt now) | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-conflict-light` | Mac, IterScreensTests | 23.558% | 255 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line (canvas 2800 pt now) | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-dark` | Mac, IterScreensTests | 9.691% | 237 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-drive-failed-dark` | Mac, IterScreensTests | 8.845% | 237 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-drive-failed-light` | Mac, IterScreensTests | 10.186% | 255 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-light` | Mac, IterScreensTests | 10.207% | 255 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-loading-drives-dark` | Mac, IterScreensTests | 22.227% | 237 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-loading-drives-light` | Mac, IterScreensTests | 20.061% | 255 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-scores-loading-dark` | Mac, IterScreensTests | 9.575% | 237 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-scores-loading-light` | Mac, IterScreensTests | 10.635% | 255 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-start-place-dark` | Mac, IterScreensTests | 22.147% | 237 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-panel-start-place-light` | Mac, IterScreensTests | 19.865% | 255 / 0 | NOT-H | score chip rebuilt (wider, new layout) and 'Sunset' reads 'Golden hour'; the wider chip wraps '20 min setup' onto its own line in some stop cards, content moves down 33 px per wrapped line | A + D (reflow) | re-recorded `806fd7f9` |
| `builder-drive-segments-dark` | iOS 27.2 sim, IterUITests | 23.420% | 255 / 0 | NOT-H | 'Add a note...' now sits on the line of the drive instead of dropping below it; rows 18 px shorter | H1 | re-recorded `7403cc8e` |
| `builder-drive-segments-light` | iOS 27.2 sim, IterUITests | 23.474% | 255 / 0 | NOT-H | 'Add a note...' now sits on the line of the drive instead of dropping below it; rows 18 px shorter | H1 | re-recorded `7403cc8e` |
| `builder-header-card-dark` | iOS 27.2 sim, IterUITests | 0.845% | 58 / 0 | H | the title's glyph edges differ by about half a pixel, nothing else (script says H) | H | re-recorded `7403cc8e` |
| `builder-header-card-light` | iOS 27.2 sim, IterUITests | 0.815% | 60 / 0 | H | the title's glyph edges differ by about half a pixel, nothing else (script says H) | H | re-recorded `7403cc8e` |
| `builder-note-placeholder-dark` | iOS 27.2 sim, IterUITests | 2.286% | 102 / 0 | NOT-H | note text 1 px and placeholder weight differ | H1 | re-recorded `7403cc8e` |
| `builder-note-placeholder-light` | iOS 27.2 sim, IterUITests | 2.290% | 96 / 0 | NOT-H | note text 1 px and placeholder weight differ | H1 | re-recorded `7403cc8e` |
| `category-symbols-ax3-12h` | iOS 27.2 sim, IterUITests | 3.717% | 233 / 1 | NOT-H | every symbol 1 px lower than the 6 Dec reference (same at the tree that recorded it, 579c78b7); the iOS gallery also cuts off the last symbol of row 2 at the canvas edge, in the reference too | OS/toolchain 1 px shift + gallery clip -> REAL BREAK | left failing |
| `category-symbols-contrast-12h` | iOS 27.2 sim, IterUITests | 3.568% | 126 / 32 | NOT-H | every symbol 1 px lower than the 6 Dec reference (same at the tree that recorded it, 579c78b7); the iOS gallery also cuts off the last symbol of row 2 at the canvas edge, in the reference too | OS/toolchain 1 px shift + gallery clip -> REAL BREAK | left failing |
| `category-symbols-dark-12h` | iOS 27.2 sim, IterUITests | 3.591% | 130 / 31 | NOT-H | every symbol 1 px lower than the 6 Dec reference (same at the tree that recorded it, 579c78b7); the iOS gallery also cuts off the last symbol of row 2 at the canvas edge, in the reference too | OS/toolchain 1 px shift + gallery clip -> REAL BREAK | left failing |
| `category-symbols-light-12h` | iOS 27.2 sim, IterUITests | 3.568% | 126 / 32 | NOT-H | every symbol 1 px lower than the 6 Dec reference (same at the tree that recorded it, 579c78b7); the iOS gallery also cuts off the last symbol of row 2 at the canvas edge, in the reference too | OS/toolchain 1 px shift + gallery clip -> REAL BREAK | left failing |
| `category-symbols-light-24h` | iOS 27.2 sim, IterUITests | 3.568% | 126 / 32 | NOT-H | every symbol 1 px lower than the 6 Dec reference (same at the tree that recorded it, 579c78b7); the iOS gallery also cuts off the last symbol of row 2 at the canvas edge, in the reference too | OS/toolchain 1 px shift + gallery clip -> REAL BREAK | left failing |
| `conditions-data-state-dark` | iOS 27.2 sim, IterUITests | 6.347% | 97 / 16 | NOT-H | inline rows: icon and text each shift 1 px | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-large-0-dark` | iOS 27.2 sim, IterUITests | 4.342% | 245 / 0 | NOT-H | ContentUnavailableView lays out and wraps differently on the 27.2 runtime than on the one the 22 Nov reference came from | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-large-0-light` | iOS 27.2 sim, IterUITests | 4.314% | 255 / 0 | NOT-H | ContentUnavailableView lays out and wraps differently on the 27.2 runtime than on the one the 22 Nov reference came from | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-large-1-dark` | iOS 27.2 sim, IterUITests | 6.803% | 245 / 0 | NOT-H | ContentUnavailableView lays out and wraps differently on the 27.2 runtime than on the one the 22 Nov reference came from | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-large-1-light` | iOS 27.2 sim, IterUITests | 6.706% | 255 / 0 | NOT-H | ContentUnavailableView lays out and wraps differently on the 27.2 runtime than on the one the 22 Nov reference came from | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-large-2-dark` | iOS 27.2 sim, IterUITests | 4.545% | 245 / 0 | NOT-H | ContentUnavailableView lays out and wraps differently on the 27.2 runtime than on the one the 22 Nov reference came from | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-large-2-light` | iOS 27.2 sim, IterUITests | 4.496% | 255 / 0 | NOT-H | ContentUnavailableView lays out and wraps differently on the 27.2 runtime than on the one the 22 Nov reference came from | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-large-3-dark` | iOS 27.2 sim, IterUITests | 3.729% | 245 / 0 | NOT-H | ContentUnavailableView lays out and wraps differently on the 27.2 runtime than on the one the 22 Nov reference came from | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-large-3-light` | iOS 27.2 sim, IterUITests | 3.676% | 255 / 0 | NOT-H | ContentUnavailableView lays out and wraps differently on the 27.2 runtime than on the one the 22 Nov reference came from | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-large-4-dark` | iOS 27.2 sim, IterUITests | 4.749% | 245 / 0 | NOT-H | ContentUnavailableView lays out and wraps differently on the 27.2 runtime than on the one the 22 Nov reference came from | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-large-4-light` | iOS 27.2 sim, IterUITests | 4.714% | 255 / 0 | NOT-H | ContentUnavailableView lays out and wraps differently on the 27.2 runtime than on the one the 22 Nov reference came from | H1 | re-recorded `7403cc8e` |
| `conditions-data-state-light` | iOS 27.2 sim, IterUITests | 6.242% | 96 / 16 | NOT-H | inline rows: icon and text each shift 1 px | H1 | re-recorded `7403cc8e` |
| `controls-map-stack-dark` | iOS 27.2 sim, IterUITests | 1.312% | 41 / 0 | H | glyph edges only: four of five icons antialiased differently, nothing moved | H | re-recorded `7403cc8e` |
| `controls-map-stack-light` | iOS 27.2 sim, IterUITests | 1.347% | 45 / 0 | H | glyph edges only: four of five icons antialiased differently, nothing moved | H | re-recorded `7403cc8e` |
| `controls-place-actions-dark` | iOS 27.2 sim, IterUITests | 3.963% | 149 / 0 | NOT-H | tile labels 'Add to T...', 'Open in...' truncated (the reference truncated harder: 'Add t...', 'Direc...') | stale reference + truncated labels -> REAL BREAK | left failing |
| `controls-place-actions-light` | iOS 27.2 sim, IterUITests | 4.055% | 210 / 0 | NOT-H | tile labels 'Add to T...', 'Open in...' truncated (the reference truncated harder: 'Add t...', 'Direc...') | stale reference + truncated labels -> REAL BREAK | left failing |
| `go-next-stop-card-dark` | iOS 27.2 sim, IterUITests | 3.029% | 69 / 13 | NOT-H | text rows 1 px different; the long fixture name still ends in an ellipsis on purpose | H1 | re-recorded `7403cc8e` |
| `go-next-stop-card-light` | iOS 27.2 sim, IterUITests | 3.038% | 71 / 15 | NOT-H | text rows 1 px different; the long fixture name still ends in an ellipsis on purpose | H1 | re-recorded `7403cc8e` |
| `harness-selftest-dark` | iOS 27.2 sim, IterUITests | 1.372% | 69 / 2 | NOT-H | label and glyph shift 1 px | H1 | re-recorded `7403cc8e` |
| `harness-selftest-light` | iOS 27.2 sim, IterUITests | 1.271% | 69 / 1 | NOT-H | label and glyph shift 1 px | H1 | re-recorded `7403cc8e` |
| `sidebar-panel-dark` | iOS 27.2 sim, IterUITests | 1.769% | 134 / 22 | NOT-H | rows 1 to 2 px different, text and icons the same | H1 | re-recorded `7403cc8e` |
| `sidebar-panel-light` | iOS 27.2 sim, IterUITests | 1.725% | 178 / 21 | NOT-H | rows 1 to 2 px different, text and icons the same | H1 | re-recorded `7403cc8e` |
| `sidebar-parts-dark` | iOS 27.2 sim, IterUITests | 3.350% | 240 / 18 | NOT-H | rows 1 to 2 px different, text and icons the same | H1 | re-recorded `7403cc8e` |
| `sidebar-parts-light` | iOS 27.2 sim, IterUITests | 3.239% | 175 / 15 | NOT-H | rows 1 to 2 px different, text and icons the same | H1 | re-recorded `7403cc8e` |

Failing non-image expectations (IterScreensTests, `GoSectionTests`, all D; the sentence shapes are unchanged, only the window names; DESIGN 6.4 and O28 say "Golden hour everywhere" and "Blue hour"):

| test and line | was | now | action |
|---|---|---|---|
| `driveAndArrivalAgainstLight` | `Arrive 17:53 · 27 min before sunset` | `... 27 min before golden hour` | updated `ee859e7d` |
| `driving` (2) | `38 min before sunset`; `Sunset over on arrival` | `38 min before golden hour`; `Golden hour over on arrival` | updated |
| `alternative` | `Evening Blue Hour 18:20 · arrive 18:05` | `Blue hour 18:20 · arrive 18:05` | updated |
| `windowLeftAndStay` (3) | `Sunset · 23 min left`; `Sunset · over`; `... to make evening blue hour at Dead Horse Point ...` | `Golden hour · 23 min left`; `Golden hour · over`; `... to make blue hour at Dead Horse Point ...` | updated |

## 6. REAL BREAKS (left failing, with reference, actual and diff)

Copies of the reference, actual and diff of each are under `docs/redesign/integration/real-breaks/<name>/` (the iOS ones are prefixed `ios-`).

1. **`conditions-compass-0645-light` and `-dark`** (IterScreensTests, `ConditionsSnapshotTests.compassAtTwoTimes`). Cause D ("Sunset" chip is now "Golden hour", wider). Defect: the chip row of the compass module no longer fits, and the last chip "Night" is cut off at the card's right edge.
   The row is `ScrubControls` in `Sources/IterScreens/Conditions/ConditionsSkyModules.swift` (lines 362 to 392; the chip is line 384, a bordered `Button` with `Label(LightText.shortName(kind))` inside a horizontal `ScrollView`). It is an old screen. The only shared piece is
   `LightText.shortName` (`Sources/IterUI/Text/LightText.swift:30`, "Blue AM", "Sunrise", "Golden hour", "Blue PM", "Night"), which nothing under `IterScreens/Panel/` calls (searched), so the new place card has no such row; the new week grid uses the full names in its 88 pt label column (DESIGN decision 5 of the first-build changes).
2. **`controls-place-actions-light` and `-dark`, iOS 27.2** (IterUITests, `ControlsSnapshotTests.placeActions`). The tile labels truncate: "Add to T...", "Open in..." (the reference truncated harder: "Add t...", "Direc...", "Open..."). Stale and truncated, before the redesign too (the old tree fails identically). Not re-recorded because the render has truncated text.
3. **`category-symbols-light-12h`, `-dark-12h`, `-contrast-12h`, `-ax3-12h`, `-light-24h`, iOS 27.2** (IterUITests, `RowSnapshotTests`, redesign component references). Every symbol is one pixel lower on 27.2 with Xcode 27.3 (the recording tree fails the same). The iOS gallery (432 x 190 pt) also cuts the last symbol of its second row ("museum") at the right edge, in the reference too; the Mac gallery fits.
   Fix is in the kit's gallery size or wrapping (`RowSnapshotTests.swift:179`), then a re-record on 27.2.

Not a break, but said so it is not missed: the iOS 26.5 simulator now fails 22 of the 28 iOS references re-recorded here (they were recorded on a 26.x runtime on 22 November, and fail on 27.2), plus the 2 place-actions. The package default for iOS is 27.2 (TESTING-iOS.md), so the references now match that; commit `7403cc8e` is separate if you would rather keep the 26.x ones.

## 7. Fails only under load, and flakes seen

- **builder-panel (8 tests, 16 images).** In the first whole-suite run (load average about 300 and each of the eight tests taking 27 to 212 s instead of about 8 s) the panel's List came out about 17 pt narrower than the reference (cards end at x = 1043 of 1120 px instead of 1078; the trailing white gutter is 66 px instead of 32), which wrapped more lines and shifted everything. Run alone, and inside an `IterScreensTests` bundle run at load about 150, the same renders are 17 pt wider and identical to a635c582's. I could not tie the narrowing to a commit: 6c246df3 and a635c582 and HEAD all give the wide layout when run quietly. It looks like layout that had not settled inside the 800 ms settle time on a starved main thread. Not reproduced since; the references are the settled layout.
- Conditions: `ConditionsSampleTests.mesaArchsWeekIsWireframe05CellForCell` passed in every run here (the Conditions fix).
- `SourceZoneRowTests`, `BuildDrivesTests.closingCancelsQueuedAndRunningLookups`, `FindResultsTargetTests...`: did not fail in any run.

## 8. Commits (branch `redesign-integration`, one per cause)

| commit | cause | what |
|---|---|---|
| `ee859e7d` | D | GoSectionTests: seven expectations say Golden hour and Blue hour |
| `6bb86fb8` | G | saved-places and saved-places-folder compare again; four references re-recorded; three comparing runs passed |
| `eb8ed33b` | H1 | IterUITests Mac: conditions-data-state-large-0 to 4 (10 images) |
| `806fd7f9` | A + D | the eight builder-panel tests (16 images); the two conflict tests render in a 2800 pt canvas instead of 2600 so the grown content does not scroll the header off the picture |
| `7403cc8e` | H, H1 | IterUITests on iOS 27.2: 28 old references (24 H1, 4 H: controls-map-stack, builder-header-card) |
| (this page and the three tools) | | `docs/redesign/integration/` |

## 9. Proof runs

All of these ran on the final tree (HEAD `7403cc8e` plus this page), macOS 27.3, Xcode 27.3, headless, render copy and simulators only.

| Run | Final line |
|---|---|
| `swift test -j 3` (whole package, 17 test runs; load average 36 at the start, 8 to 25 during) | IterUITests `Test run with 192 tests in 34 suites passed after 279.984 seconds`; Conditions, Discovery, Features, Go, GoActivity, Map, Model, Plan, Sky, Sources, SourcesLive, Store, Sync, AI, Astro: all `passed`; IterScreensTests `Test run with 148 tests in 17 suites failed after 480.961 seconds with 2 issues` (the two `conditions-compass-0645` images, REAL BREAK 1). `git status` clean afterwards. |
| `scripts/test-mac.sh` | `swift-testing: 43 passed, 0 failed ... snapshots rendered: 58, none written` / `PASS` (twice: after the first re-records and at the end) |
| `scripts/test-ios.sh`, iOS 27.2, hosted bundle (`ITER_IOS_SKIP_PACKAGE=1`: the macOS package step is the full run above) | `Test run with 75 tests in 12 suites passed after 71.147 seconds` |
| the same with `ITER_IOS_RUNTIME="iOS 26.5"` | `Test run with 75 tests in 12 suites passed after 78.827 seconds` |
| `scripts/test-ios-package.sh IterUITests` on iOS 27.2 | `Test run with 192 tests in 34 suites failed after 289.659 seconds with 7 issues`: the seven REAL BREAK images (place-actions 2, category-symbols 5) |
| the same on iOS 26.5 (information only) | 24 issues: 22 of the references re-recorded for 27.2 plus the 2 place-actions; category-symbols pass there |
| `scripts/render.sh && scripts/smoke-mac.sh`, Find, and `-IterSeedTrip YES -IterSection trip` | `SMOKE PASS` (`smoke: ready trips=0 stops=0 route=find`), `SMOKE PASS` (`trips=3 stops=9 route=trip`) |
| iOS app build | `** TEST BUILD SUCCEEDED **` on 27.2 and on 26.5 (the `Iter iOS` scheme, including the new navigation and launch-option code) |
| `saved-places`, `saved-places-folder` | compare again; three filtered runs in a row passed after the re-record, and both passed again inside the final whole-suite run |
| `BuilderPanelSnapshotTests` | passed in the final whole-suite run (suite time 435 s) as well as alone (62 to 66 s) |

Left failing, and only these: `conditions-compass-0645-light` and `-dark` (Mac), `controls-place-actions-light` and `-dark` and the five `category-symbols-*-ios` images (iOS 27.2).


## 10. Notes for the owners of other files

- `TESTING.md` (line 64) still says the saved-places screens "list places in an order that changes every run"; they compare again.
- The comments in `scripts/*.sh` say "Xcode 27.2"; the path they resolve is Xcode 27.3 now.
- `scripts/test-ios.sh` runs the **macOS** package suite first (not the package on the simulator); the package on the simulator is `scripts/test-ios-package.sh <target>`. IterScreensTests has no `-ios` references, so running it on a simulator would record new ones; it was not run there.
