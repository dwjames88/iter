# The render and timing rig

Written 6 December 2026 on `rebuild`, before any redesign work. It exists so that the redesign can be judged on pictures and on speed, **before and after**, with the same commands. Every command below was run on this Mac (macOS 27.2.1, Xcode 27.2, a built-in display) and the output shown is real.

| Command | What it gives you |
|---|---|
| `scripts/shot-mac.sh [--dark] out.png -- <switches>` | A PNG of the Mac render copy's window: Liquid Glass, map tiles and map annotations drawn. The window is never visible and never takes focus. |
| `scripts/shot-ios.sh [--text-size SIZE] [--increase-contrast] <iphone\|ipad> <light\|dark> out.png <switches>` | A PNG of the iPhone or iPad app on its own headless Simulator, optionally at another text size or with Increase Contrast. |
| `scripts/shot-set.sh <folder> [mac\|ios\|all]` | The whole screenshot set (the definition of "the screens we judge") into a folder. |
| `scripts/bench-launch.sh` | Median and spread of launch to first frame and to content ready, Release, Mac, Find and seeded trip. |
| `scripts/bench-pins.sh [--ios]` | Pan frame pacing with 0, 40, 500 and 2,000 pins on the map. |
| the Xcode pin | Every build script uses Xcode 27.2 through `DEVELOPER_DIR`. |

Everything the rig adds to the apps is in the new `Rig/` folder, each file wrapped in `#if DEBUG || ITER_RIG`. `scripts/render.sh` builds the render copy with `ITER_RIG_FLAGS=ITER_RIG`, so a Release render copy has it too. Nothing else sets that flag, so the real app's Release build (`scripts/release.sh`) contains none of it. The shells got one line each (`IterApp.init`, `MainWindow.appear`, `LaunchResult.launch`, `IterAppDelegate`, `IOSLaunch.launch`, `IOSRoot`). The window-placement part additionally refuses to run unless the bundle id is `com.dwjames.iter.render`.

---

## 1. The Xcode pin

`xcode-select` points at Xcode-beta 27.0 and is not changed. `scripts/render.sh`, `test.sh`, `test-mac.sh`, `smoke-mac.sh`, `run.sh`, `release.sh`, `tokens.sh` and `updater-e2e.sh` now start with the line `test-ios.sh` already had:

```
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
```

Override it from the environment (`DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer scripts/render.sh`). The new scripts have the same line.

How each was proved (a shim `xcodebuild` or `swift` on `PATH` that logs `$DEVELOPER_DIR` and runs the real tool, with `DEVELOPER_DIR` removed from the environment):

| Script | Proof |
|---|---|
| `render.sh` | shim saw `/Applications/Xcode.app/...`; the built app's `DTXcodeBuild` is `27B52` (beta is 27A5209h) |
| `test.sh --no-package --no-updater --no-ios` → `test-mac.sh` | both xcodebuild calls (build-for-testing, test-without-building) saw Xcode.app; `swift-testing: 43 passed, 0 failed`, `PASS` |
| `tokens.sh check` | shim saw Xcode.app; `ok: TokenValues.swift matches tokens.json` |
| `updater-e2e.sh` | three `swift build` calls saw Xcode.app; `updater-e2e: ALL PASSED` |
| `run.sh` | a stub `xcodebuild` saw Xcode.app (the stub fails on purpose, so the real app is not built or touched; `build/Iter.app` untouched) |
| `release.sh` | `bash -n` only. It cuts a release; it was never run |
| `smoke-mac.sh` | `SMOKE PASS` after the later changes (section 8) |

---

## 2. `scripts/shot-mac.sh`: a faithful PNG of the Mac window, never seen

```
scripts/shot-mac.sh build/shots/find.png -- -IterSeedTrip YES -IterFindQuery "waterfalls in Yosemite"
scripts/shot-mac.sh --dark build/shots/trip-dark.png -- -IterSeedTrip YES -IterSection trip
scripts/shot-mac.sh --release --settle 8 build/shots/x.png -- -IterSection places -IterSeedTrip YES
```
Output (real): `wrote .../find.png (1280 820  px, 1715532 bytes) window 9161 of pid 45679, light, content-ready ms=1427 ...`. About 8 s per shot (6 s of it launch and settle). Options: `--light|--dark`, `--size WxH` (window content size in points, default 1280x820), `--settle S` (wait after content ready, default 4), `--release`, `--no-build`.

**The route that works.** The render copy's window is created below the desktop picture and the window server composites it anyway.

1. `Rig/Mac/RenderWindow.swift` (debug switch `-IterRenderWindow behind`, render copy only) wraps `NSWindow`'s designated initialisers so every titled window is **born** at window level `CGWindowLevelForKey(.minimumWindow)` (-2147483643). The desktop picture is at -2147483626, so the wallpaper covers the window. No frame is ever at the normal level. It also sets the accessory activation policy (no Dock icon, never frontmost, never key), puts the window on every Space at a fixed size, and reports `iter-rig: window id=... pid=...` in the app's log.
2. The script launches with `open -g -n` (background, new instance; **not** `-j`, see below) with the render copy's usual switches, waits for the app's own `content-ready` line, waits the settle time, and runs `screencapture -x -o -l<window id>`. That captures one window from the window server, wherever it is.
3. It stops its own process only. It never touches another app, never launches `com.dwjames.iter`, and refuses unless the bundle id is `com.dwjames.iter.render`.

**Proved invisible.** A sampler read `CGWindowListCopyWindowInfo` every 4 ms through a launch. The render copy's only on-screen window was at layer -2147483643, below the Window Server desktop picture (-2147483626), the Finder desktop icons (-2147483603) and the Stage Manager layer (-2147483624). Its layer-0 phase was `onscreen=false`. The frontmost app (`lsappinfo front`) was the same before and after.

**Permission.** `screencapture -l` needs Screen Recording for the process that runs it (Terminal, or whatever app hosts your shell). The render copy itself needs none. The script asks `CGPreflightScreenCaptureAccess()` first (it never prompts) and stops with a message if it is false. It is true for the host process of this session; whether the owner's own Terminal has it is not known.

**Two things had to be found out the hard way**, and both are fixed in `RenderWindow.swift`:
- *A hidden launch (`open -g -j`) draws no map.* MapKit never loads tiles in a map view created while its app is hidden. An unhide afterwards, a re-order or a resize does not recover it. So the script does not use `-j`; the window-born-low trick makes that safe.
- *A window below the wallpaper is "occluded", and MapKit stops drawing new tiles in an occluded window.* Measured: a region never seen before stayed grey for 40 s, then drew fully in the next launch (geod had fetched and cached the tiles; nothing redrew). `-[NSWindow occlusionState]` is made to answer `.visible` for the windows at the low level. After that, Mount Hood (never loaded on this Mac) drew on the first launch.

**Fidelity limits of this route**
- **The window is inactive.** Traffic lights are grey and the sidebar's selected row is grey, not accent. An inactive window cannot be made key without activating the app, which would take focus. Compare before and after with this in mind; it is the same on both sides.
- **1x pixels.** This display reports `NSScreen.backingScaleFactor` 1.0 at 2336x1510 points, so a 1280x820-point window is a 1280x820-pixel PNG. There is no 2x option.
- No window shadow (`-o`); the corners are transparent. No menu bar, no Dock.
- Anything that opens a separate window (menus, popovers, open and save panels) is not moved below the desktop. No launch switch opens one.
- Map tiles need the network (Apple's tile service). With no network the map is grey.

**Angles tried, in order**
| Angle | Result |
|---|---|
| Window level below the desktop, captured by window id | **Works** (above). |
| `open -g -j` hidden launch, capture by id | No window is composited, and MapKit does not draw. Discarded. |
| `alpha = 0` window | Captured as transparent (a 14 KB PNG). Useless. |
| Window level `desktopWindow - 1` (-2147483624) | Composited, but it is **above** the wallpaper, so it is visible on the desktop. **I ran this in a throwaway test window twice (about 14 s each) before checking the layers.** If you saw a small window with a map and a glass capsule on the desktop for a few seconds, early in this session, that was it. It is not used by any script. |
| The app capturing its own window in process | Not built. ScreenCaptureKit needs Screen Recording for the app itself and would put a permission dialog on your screen; `CGWindowListCreateImage` is obsoleted in the macOS 15 SDK; `NSView.cacheDisplay` is what the package snapshot tests do and it does not draw glass or annotations. Untested for that reason, not ruled out. |
| A second, user-invisible Space | Not tried. It needs private CGS calls, and windows on a Space that is not showing are not composited, so the capture would probably be blank. Not needed. |

---

## 3. `scripts/shot-ios.sh`: iPhone and iPad screenshots on a headless Simulator

```
scripts/shot-ios.sh iphone light build/shots/find.png -IterTab find -IterSheetDetent half -IterFindQuery "waterfalls in Yosemite"
scripts/shot-ios.sh ipad dark build/shots/trip.png -IterSection trip -IterSeedTrip YES
scripts/shot-ios.sh --text-size accessibility-extra-extra-extra-large iphone light build/shots/ax5.png -IterTab find -IterSheetDetent half
scripts/shot-ios.sh --increase-contrast iphone dark build/shots/contrast.png -IterTab find -IterSheetDetent half
scripts/shot-ios.sh --cleanup          # shut down and delete the rig's own simulators
```
`--text-size` takes what `xcrun simctl ui <udid> content_size` takes (`extra-small` ... `extra-extra-extra-large`, `accessibility-medium` ... `accessibility-extra-extra-extra-large`; the default is `large`); `--increase-contrast` is `simctl ui <udid> increase_contrast enabled`. Every run sets appearance, text size and contrast itself before it launches, and **whatever happens, the script puts the simulator back to light, `large` and contrast off when it ends** (an `EXIT` trap: it also runs after a failure, after Ctrl-C and after `--no-shot`), so a later run, or a person using "Iter Shots *", never inherits a setting. At the largest text size the Find sheet at half detent shows little more than the search field and "Basic search: AI not set up"; with Increase Contrast in dark the sheet is no longer the green-tinted glass and its secondary lines (the "Yosemite" and "3 sources searched" lines that are almost invisible in the plain dark shot) are readable.
Output (real): `wrote .../find.png (1398 2034  px, 2577540 bytes) iphone light on Iter Shots iPhone 27.2; content-ready ms=1752 ...`. About 11.5 s per iPhone shot and 13 s per iPad shot once built and booted; the first run also creates, boots and builds (1 to 2 minutes).

What it does: pins Xcode 27.2; builds the Debug `Iter iOS` app for the simulator SDK only if a source is newer than the build (`--no-build` skips; `--release` builds Release in `build/DD-ios-release`); creates or reuses **its own** simulator by name, boots it with `simctl boot` (Simulator.app is never opened, so no window); sets light or dark with `simctl ui appearance`; installs the app; launches it with `-IterInMemoryStore YES -IterSampleDataEnabled YES -IterFirstRun NO -IterLocation 38.39,-109.87` plus your switches (a switch you pass replaces the default; **`-IterLocation` is always present**); waits for the app's `content-ready` line; settles (default 6 s, map tiles can be slow on a simulator, `--settle`); and runs `xcrun simctl io <udid> screenshot --display=1`. TESTING-iOS.md's screenshot command is fixed to match (it was missing `--display=1`).

**Devices.** The iOS 27.2 runtime offers only the two-display "iPhone Duo", so:
- `iphone` uses **iPhone Duo on iOS 27.2**, device name "Iter Shots iPhone 27.2". PNG 1398x2034. It is not a phone shape: the tab bar is a vertical capsule on the trailing edge, and the status bar is a capsule there too (time, Wi-Fi, a black circle for the island) that overlaps the map's location button. `ITER_SHOT_RUNTIME="iOS 26.5"` gives an iPhone 17 Pro instead.
- `ipad` uses **an iPad Pro 13-inch (M5) on iOS 26.5**, name "Iter Shots iPad 26.5", because the 27.2 runtime has no iPad device type. PNG 2064x2752. The iOS 27.0 runtime is never used.
- A third, "Iter Shots iPhone 26.5" (iPhone 17 Pro), is created when `ITER_SHOT_RUNTIME="iOS 26.5"` is set; `shot-set.sh` does that for the `iphone17pro-*` shots, so the set also has the real phone shape (bottom tab bar inside the sheet).
- All three simulators are left booted for the next run. I created them ("Iter Shots iPhone 27.2", "Iter Shots iPad 26.5", "Iter Shots iPhone 26.5"); `--cleanup` deletes any "Iter Shots *" device. The existing "Iter Rebuild" simulator was not touched by these scripts.

---

## 4. `scripts/shot-set.sh`: the set

```
scripts/shot-set.sh docs/redesign/baseline        # 8 Mac + 12 iPhone-Duo and iPad + 9 phone-shaped PNGs, about 7 minutes
scripts/shot-set.sh build/after mac               # only the Mac shots
scripts/shot-set.sh build/after ios find-results  # only names containing "find-results"
```
The list inside it is the definition of the set; run it again after the redesign into another folder and compare by name. It reports failures and goes on; the exit code is the number of failures. The shots use Find's location near Yosemite (`37.75,-119.59`) and the query "waterfalls in Yosemite", because the sample geocoder only knows the areas of the sample catalogue (a query for Moab says "Could not find Moab").

New launch switches (render copy and Debug builds only) so the Mac can reach the same screens as the iPhone: `-IterFindQuery <text>`, `-IterFindSelect first|saved`, `-IterOpenPlace first` (`Rig/Mac/MacRig.swift`). Also `-IterAppearance light|dark`, `-IterWindowSize WxH`, `-IterRenderWindow behind` (above), `-IterSeedPins N`, `-IterPanBench [seconds]` (section 6).

---

## 5. `scripts/bench-launch.sh`: a real launch timer

The app prints one line and emits one signpost at each moment (subsystem `com.dwjames.iter`, category `launch`; `log stream --signpost`):

```
iter-launch: window-appeared ms=362 t=1796594…   the first window's onAppear ran
iter-launch: first-frame ms=500 t=…              the first Core Animation commit after that
iter-launch: content-ready ms=500 t=… route=find trips=0 stops=0 results=0
```
`ms` counts from the kernel's start time for the process (so it includes dyld and everything before `main`); `t` is Unix time, so a script that noted its own clock before `open` can also report "from open". Content ready is what `-IterSmokeQuitAfter` calls ready (Find: the window has appeared; the seeded trip: its Build rows are loaded), polled every 10 ms instead of 100 ms, and never earlier than the first frame. iOS prints the same lines (`Rig/iOS/IOSRig.swift`: root appeared, then the open trip's rows or the Find results the switches asked for).

```
scripts/bench-launch.sh                  # Release, 10 launches of each screen after one warm-up, hidden (open -g -j -n)
scripts/bench-launch.sh -n 20 --no-build
```

**Baseline (Release, Mac render copy, hidden, 10 runs each after a warm-up, this tree):**

| Milliseconds | Find: median (range) | Seeded trip: median (range) |
|---|---:|---:|
| window appeared, from open | **386** (378 to 394) | 426 (408 to 448) |
| first frame, from open | **523** (507 to 596) | **1013** (988 to 1054) |
| content ready, from open | 523 (507 to 596) | 1013 (988 to 1054) |
| window appeared, from process start | 362 (357 to 371) | 404 (385 to 418) |
| first frame, from process start | 500 (485 to 573) | 990 (967 to 1031) |

**How this compares with the audit** (about 410 to 434 ms Find, about 1.0 s trip, `open` to the smoke "ready" line): the audit's "ready" is the window-appeared moment plus up to 100 ms of polling, so it should read 386 plus about 25 to 75 = roughly 410 to 460: it agrees. For the trip the Build rows dominate and both methods give about 1.0 s. What the audit could not see: the first frame is committed **about 137 ms after the Find window appears** and about 590 ms after it for the trip, so "ready" in the audit was before anything was on screen. The spread is tight (about 40 ms) because this method has no polling jitter. One-off costs the audit also saw are real: the first launch after a rebuild took 1.0 to 1.2 s (the warm-up) and the very first Release launch after a build 2.8 s. The 48 s Release outlier the audit saw did not occur in these 20 launches.

---

## 6. Pin load: `-IterSeedPins N`, `-IterPanBench`, `scripts/bench-pins.sh`

`-IterSeedPins N` (render copy, Debug and `ITER_RIG` builds, **in-memory stores only**, both apps) saves N synthetic places spread over a square (side = the `-IterMapCamera` span or `-IterSeedPinsSpan`), by a fixed sequence, so every run draws the same map. They are saved places of origin Apple Maps: the Find map draws each as one `Annotation` that never clusters. That is the worst case, and what a library with that many saved places would put on the map. (Result pins are clustered by `FindPinClusterer`; that path is not exercised.)

`-IterPanBench [seconds]` finds the `MKMapView` under SwiftUI's `Map`, and for 6 s moves its centre along a sine path (east and west, 40 % of the width each way, 2 cycles) as a function of the clock, counting display-link frames. It prints `iter-pan: pins=N frames=F fps=.. interval-ms median=.. p95=.. max=.. hitches=.. hitch-ms-per-s=.. main-busy-ms-per-s=..` and writes an `os_signpost` interval `pan`. `hitch-ms-per-s` is Apple's hitch time ratio (under 5 good, over 10 bad): the sum of every frame's excess over the refresh interval per second.

```
scripts/bench-pins.sh              # Mac render copy, Release, sizes 0 40 500 2000, 3 runs each
scripts/bench-pins.sh --ios -n 3   # the iPhone app on the iOS 27.2 Simulator, Release
```

**What can be measured headlessly today:** main-thread frame pacing while the map moves (this), launch times (section 5), and the seeding cost; signposts for Instruments (`log stream --signpost`, or Instruments' os_signpost template, which needs the app running but not a person). XCTest's `XCTHitchMetric` and `XCTOSSignpostMetric` need XCUITest, and `xcodebuild test` hangs before reaching the runner on this Mac (TESTING-iOS), so they were not tried. **Not measured:** GPU time, touch-driven pans (the pan here is `setCenter`, not a gesture), memory, energy.

**Baseline, Mac render copy, Release (median of 3 runs; display refresh 120 Hz, nominal frame 8.3 ms):**

| Pins | Seeding (harness cost) | fps during the pan | Frame interval median | p95 | max | Hitch ms per second |
|---:|---:|---:|---:|---:|---:|---:|
| 0 | | 116.5 | 8.3 | 8.3 | 21.2 | 29 |
| 40 | 32 ms | 60.4 | 16.7 | 18.8 | 40.8 | 497 |
| 500 | 1.6 s | **1.7** | 632 | 789 | 789 | 986 |
| 2,000 | 23 s | **0.3** | 6,768 | 6,768 | 6,768 | 998 |

With 500 pins one frame of a pan takes about 0.6 s, and with 2,000 pins one frame takes 6.8 s: the map is unusable. The tick itself costs 1 ms a second; the time goes in what SwiftUI and MapKit do for each camera change with that many annotation views. At 40 pins the rate halves to 60 fps (a pacing change, not yet a hitch a person would see at that rate). Launch also suffers: with 2,000 saved places the first frame arrived 30 s after launch, 23 s of it the harness's own seeding (the rest, about 5 s, is the app laying out 2,000 pins).

**Baseline, iPhone app (Release) on the iOS 27.2 Simulator, iPhone Duo, 60 Hz (median of 3 runs, 10 s pan):**

| Pins | Seeding (harness cost) | fps during the pan | Frame interval median | p95 | max | Hitch ms per second |
|---:|---:|---:|---:|---:|---:|---:|
| 0 | | 60.0 | 16.7 | 16.7 | 16.7 | 0 |
| 40 | 45 ms | 59.0 | 16.7 | 16.7 | 33.3 | 17 |
| 500 | 1.5 s | **2.8** | 369 | 398 | 398 | 953 |
| 2,000 | 22 s | **0.3** | 4,952 | 5,102 | 5,102 | 995 |

The simulator draws with the host GPU, so absolute figures say little about a phone; the shape matches the Mac. 40 pins cost nothing visible, 500 pins make a pan about 0.4 s per frame, 2,000 about 5 s per frame. (The iOS run uses a 6 s request, which the simulator stretched to 10 s because frames are so slow.)

---

## 7. Tests: counts and what still fails

Unchanged by the rig. The package has 2,025 tests in 16 bundles (audit). After the rig:

| Run (Xcode 27.2) | Result |
|---|---|
| `cd Packages/Iter && swift test` | **2,025 tests in 16 bundles, 15 pass.** IterUITests: "Test run with 119 tests in 24 suites failed after 125.9 seconds with 64 issues", the known macOS 27.2.1 snapshot failure, exactly as in the audit; not touched, not re-recorded. Per bundle: Store 202, Sources 66, SourcesLive 419, Sky 158, Screens 148, Plan 129, Model 54, Go 232, GoActivity 17, Features 259, Discovery 108, Conditions 55, Astro 38, AI 20, Sync 1, UI 119 (all as in the audit) |
| `scripts/test.sh --no-package --no-updater` (hosted Mac, then iOS) | Mac: `swift-testing: 43 passed, 0 failed`, `PASS` (295 s). iOS: `Test run with 75 tests in 12 suites passed after 78.753 seconds` on the existing "Iter Rebuild" simulator. `ALL PASSED` |
| `scripts/updater-e2e.sh` | `ALL PASSED` |
| `scripts/tokens.sh check` | `ok` |
| `scripts/smoke-mac.sh` (with and without `-IterSeedTrip YES -IterSection trip`) | `SMOKE PASS` |

The real app's Release build was compiled once with `scripts/render.sh`'s signing flags but **without** `ITER_RIG_FLAGS` (bundle id `com.dwjames.iter`, never launched, deleted afterwards): its binary contains none of the rig's strings (0 matches for `first frame drawn`, `iter-rig`, `IterSeedPins`, `IterRenderWindow`, `IterPanBench`; the Release render copy has 12).

`swift test` for IterScreensTests rewrites tracked PNGs under `Design/snapshots/`, and the hosted Mac tests rewrite `Design/snapshots/rebuild/mac/`. Both were run here and restored with `git checkout -- Design/snapshots`; nothing under `Design/` is in any rig commit.

---

## 8. The baseline images (`docs/redesign/baseline/`)

**The PNGs are not in git.** They are 29 files, about 64 MB, in `.gitignore`: they exist on this Mac only, in `docs/redesign/baseline/`. Make them again with `scripts/shot-set.sh docs/redesign/baseline` (about 7 minutes; map tiles and the date can make a new set differ in small ways).

All from the **Debug** builds (the Mac render copy and the iOS simulator app), sample data, in-memory store. Debug-only UI is therefore in them (the iPhone Settings shot shows a "Debug (Debug Builds Only)" section). Mac windows are 1280x820 pixels, inactive-window look (section 2). iPhone shots are the Duo shape (section 3), iPad shots are an iPad Pro 13-inch on iOS 26.5. Each file is `<platform>-<screen>-<light|dark>.png`.

**Mac**

| File | What it shows | What is wrong or worth knowing |
|---|---|---|
| `mac-find-results-light.png` | Find after "waterfalls in Yosemite": glass sidebar, a glass results card (3 Places, per-row score chips, source line), a hybrid satellite map with a score chip and a saved-place bookmark pin. | Only one of the three results shows as a map pin; a saved bookmark sits on top of where the other two cluster (the iPhone shot of the same search shows a "2" cluster badge). Footer lines ("Sample places (curated…", "Area: Area box, no outline found") are very faint and truncated. |
| `mac-find-results-dark.png` | The same, dark. | Same pin note. Sidebar and card are dark glass, chips keep the warm tone. |
| `mac-find-place-card-light.png` | Glacier Point's card: serif title, 62 chip, Add to Trip / Save / Open in Maps, "Sunset at 16:39", a satellite thumbnail with a pin, a Sources box. | Sources text is faint over glass. The chip says 15:58 while the headline says Sunset at 16:39 (two different windows, not explained on the card). |
| `mac-trip-light.png` | Canyon Country: route map with numbered plates (annotations draw), the Trip Builder inspector with the header card, day chips and Day 1 stop cards. | The plates for stop 1 and the Page lodging overlap exactly. The toolbar strip across the top is a flat pale band with only the inspector button. |
| `mac-trip-dark.png` | The same, dark. | The top strip is a dark band; otherwise as light. |
| `mac-all-trips-light.png` | Next Trip hero, the Scouting folder with Moab Recon (0 stops), and Eastern Sierra Autumn. No map. | Nothing wrong. A large empty area below, fine for three trips. |
| `mac-saved-places-light.png` | A glass list card (folder Desert Favourites, five places) over a satellite map of the western US with icon pins and labels. | Three pins in Utah overlap. A blurred haze runs across the top of the map and down the card's right edge (glass sampling the map under the title bar); it reads as an artefact. |
| `mac-place-page-light.png` | Mesa Arch: score chip, "Evening Blue Hour at 16:58", action buttons, "When to Go", a 10-day outlook with fading low-confidence rows. | No map on the place page. The page continues below the fold (it scrolls). |

**iPhone (Duo shape)**

| File | What it shows | What is wrong or worth knowing |
|---|---|---|
| `iphone-find-results-light.png`, `-dark.png` | Half sheet: search field with the query, "3 Places", Glacier Point and Valley View rows with chips, map with a chip and a "2" cluster. | The status-bar capsule overlaps the map's location control at top right (also in the audit). The third row is below the fold. **Dark: the sheet is green-tinted glass (it takes the map's colour) and every secondary line on it, "Yosemite", "Basic search: AI not set up", "3 sources searched", the distance and the kind lines, is nearly invisible.** Only titles, chips and the source name stay readable. |
| `iphone-place-card-light.png` | Find's card for Mesa Arch (`-IterFindSelect saved`): title, 83 chip, Add to Trip / Saved / Edit / Open in Maps. | The map behind is the whole western US, not framed on the selected place. The distance line wraps to three lines. The buttons' labels wrap to two lines. |
| `iphone-trip-builder-light.png`, `-dark.png` | Canyon Country in the sheet over the route map: header card, Start Trip, day cards. | The **Start Trip** button floats over the day cards and hides Monday and Tuesday. The tab capsule on the trailing edge covers "Wednesday". In dark the sheet's glass stays pale beige while the cards go black, so the sheet is not dark. |
| `iphone-go-running-light.png` | Go on the sample run: Next Stop Horseshoe Bend, "Leave by 11:07 in 19 hr, 49 min", drive time, Navigate and Leave Now, on a standard-style map with the route and the blue dot. | The card is cut by the sheet's edge (the buttons are the last thing visible; "Leave Now" wraps). The home indicator overlaps the Navigate button. |
| `iphone-settings-light.png` | Settings sheet: Map Style, Show Daylight, Search, Sources & Credits, About, Data. | The status capsule overlaps the sheet's top-right corner. A "Debug (Debug Builds Only)" section is at the bottom (Debug build). |
| `iphone-sheet-peek-light.png`, `-half-light.png`, `-full-light.png` | The Find sheet at its three detents (peek, half, full) over the map. | **Peek clips the tab capsule to one icon** (search). At full the sheet covers the map, the gear moves under the status capsule, and the capsule overlaps the sheet's right margin. In-between detents and drag physics cannot be shown. |

**iPhone 17 Pro on iOS 26.5 (a real phone shape, 1206x2622)**: the same screens as the Duo set, as `iphone17pro-find-results-light|dark`, `-place-card-light`, `-trip-builder-light|dark`, `-go-running-light`, `-sheet-peek-light`, `-sheet-half-light`, `-sheet-full-light`. The bottom tab bar (Find, Trips, Saved, Go) sits inside the sheet, which is the layout decision D6 chose, and the status bar is the normal top one.

| File | What is wrong or worth knowing |
|---|---|
| `iphone17pro-find-results-light.png`, `-dark.png` | The tab bar floats over the list and cuts the third row; the results list scrolls under it. Dark: secondary lines ("Yosemite", "Basic search…", the distance line) are dim, and "Sample places (curated catal…" is nearly invisible. |
| `iphone17pro-sheet-peek-light.png` | **At peek the tab bar covers the quick-choice chips**: only the top of "Best light near you" shows above it, so the peek sheet is a title and a search field. |
| `iphone17pro-trip-builder-light.png`, `-dark.png` | Start Trip floats over the day cards and hides most of Monday and Tuesday. Text of the Day 1 header shows through the translucent tab bar at the bottom. |
| `iphone17pro-place-card-light.png`, `-go-running-light.png`, `-sheet-half-light.png`, `-sheet-full-light.png` | As the Duo versions apart from the shape. |

**iPad (Pro 13-inch, iOS 26.5)**

| File | What it shows | What is wrong or worth knowing |
|---|---|---|
| `ipad-trip-light.png` | Split view: glass sidebar (Canyon Country selected), the route map, and the Trip Builder inspector on the right. | Start Trip floats over the Day 2 card at the bottom. The sidebar is a large glass panel, mostly empty below Settings. (The first capture ever taken on a fresh iPad Simulator had a grey map: 3 s of settle was not enough for tiles. The default is now 6 s and the set uses 8.) |
| `ipad-find-light.png` | Find: glass sidebar, a glass results card in the middle, the map with a chip and a "2" cluster, the search field at top right. | The query is truncated in the search field ("waterfalls in Yosemit"). The results list is a flat white block inside the glass card. The sidebar and card are large, mostly empty glass over the map. |

---

## 9. Limits, in one place

- Mac PNGs are 1x, inactive-window look, window only. Glass is drawn but its backdrop is the map inside the window, not the wallpaper.
- The iPhone Duo is not a phone shape; the `iphone17pro-*` shots (iOS 26.5) are. iPad shots come from the 26.5 runtime. Nothing here ran on iOS 27.2 with a phone or an iPad shape because that runtime has neither.
- Nothing taps, scrolls or drags; every state needs a launch switch. Menus, popovers, hover, drag and drop, the Live Activity and the Dynamic Island running, notifications and Apple Intelligence cannot be shown.
- Map tiles come from Apple over the network and may take longer than the settle time on a simulator; look at every PNG.
- Pan figures are main-thread pacing for a programmatic camera move; they say how much worse a load is, not what a finger feels.
- Run the shot scripts one at a time; they share a log file and a process search.
- The window-placement hook is for the render copy only; a launch of the real app with `-IterRenderWindow` does nothing.
