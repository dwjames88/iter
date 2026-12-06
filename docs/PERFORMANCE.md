# Performance

How Iter's speed is measured today, with the numbers as they stand on the `rebuild` branch before any redesign work (6 December 2026, macOS 27.2.1, Xcode 27.2, one MacBook with a built-in display). Read the numbers as a before and after for the same Mac, not as a promise for any other. The commands are in `scripts/`; the render and timing rig that supports them is described in [redesign/RIG.md](redesign/RIG.md), which also has the screenshots.

An earlier version of this file described instrumentation (`IterPerf`, `-IterPerfScript`, `-IterResizeScript`, `TripPerfScript`) and three tuning passes on the app before the rebuild. None of that code is in the app now (a copy of `IterPerf` survives only in `Tools/LegacyFixtureGen`), so those scripts cannot be run and their numbers cannot be reproduced. The old text is in git: `git show b1296f6c:docs/PERFORMANCE.md`. The last section says what of it still applies.

## What there is

| Tool | Measures | Does not measure |
|---|---|---|
| `ITER_BENCH=1 swift test --filter EngineBenchmark` | Microseconds per call of the light engine: `nextEvent`, `dayLight`, the 8-day outlook, `LocalDay` arithmetic | Forecast parsing, MapKit, SwiftUI, anything with a clock or a network |
| `scripts/bench-launch.sh` | Launch to first frame and to content ready, Release, Mac, Find and a seeded trip | Cold start after a reboot, iOS, a large real library, the real app's own Release build |
| `scripts/bench-pins.sh [--ios]` | Frame pacing on the main thread while the map pans with 0, 40, 500 and 2,000 saved places | GPU time, a finger-driven pan, memory, energy |
| `BuildPerfTests` (`Tests/IterFeaturesTests/Build/BuildPerfTests.swift`, five tests, part of `swift test`) | Counters of the trip builder model: recomputes per load, light computed per stop, publishes, idle | Time. It fails when work is redone, not when it is slow |
| `os_signpost` intervals (`launch`, `pan`) | The same moments the scripts report, for Instruments | |

Everything the apps carry for the first three is in `Rig/`, each file inside `#if DEBUG || ITER_RIG`. `scripts/render.sh` builds the render copy with `ITER_RIG_FLAGS=ITER_RIG`, so the Release render copy has it. The real app's Release build (`scripts/release.sh`) does not: it was compiled once without the flag and its binary has none of the rig's strings (RIG.md, section 7). Every script uses Xcode 27.2 through `DEVELOPER_DIR` and the render copy only (bundle id `com.dwjames.iter.render`); none of them launches the real app or opens the real store.

## Engine benchmark

```
cd Packages/Iter
ITER_BENCH=1 swift test --filter EngineBenchmark              # Debug
ITER_BENCH=1 swift test -c release --filter EngineBenchmark   # Release (a full release build, about 2 minutes)
```

`EngineBenchmark.costPerCall` (`Tests/IterSkyTests/EngineBenchmarkTests.swift`) takes 64 generated places spread over 8 time zones, builds an 8-day forecast input for each, runs each call 4 rounds over all of them after one warm-up round, and divides the time (`ContinuousClock`) by the number of calls. It prints `BENCH ...: N us/call` and asserts nothing about speed, so it cannot fail on a slow machine. It is skipped unless `ITER_BENCH=1`. Run on 6 December 2026, one run each:

| Call (µs per call) | Debug | Release |
|---|---:|---:|
| `nextEvent`, no forecast | 453.5 | 164.5 |
| `nextEvent`, 8-day forecast | 537.2 | 163.0 |
| `dayLight`, 8-day forecast | 1958.4 | 344.6 |
| Outlook, 8 days (per day) | 1925.8 | 297.6 |
| `LocalDay` + `adding(days:)` | 1.3 | 1.0 |

The audit run earlier the same day gave 459.9 / 554.4 / 1933.4 / 1843.4 / 1.3 in Debug and 154.7 / 159.0 / 333.4 / 288.6 / 1.0 in Release (with the beta toolchain): the two runs differ by 2 % to 6 % on every row (one run each), so a change smaller than that is not a result. Each call is for one place: 100 places cost about 16 ms of `nextEvent` in Release.

## Launch: `scripts/bench-launch.sh`

```
scripts/bench-launch.sh                  # Release, 10 launches of each screen after one warm-up each
scripts/bench-launch.sh -n 20 --no-build
```

How it works: it builds the Release render copy (unless `--no-build`) and launches it hidden (`open -g -j -n`) with an in-memory store, sample data, a fixed location and `-IterSmokeQuitAfter 3`, once for the Find screen and once for the seeded trip (`-IterSeedTrip YES -IterSection trip`). The app prints three lines of its own (`Rig/Shared/LaunchTimer.swift`), each with milliseconds since the kernel started the process and the Unix time:

* `window-appeared`: the first window's content ran `onAppear`. This is what the old `-IterSmokeQuitAfter` "ready" line waited for.
* `first-frame`: the first Core Animation commit after that.
* `content-ready`: Find, the window has appeared (never earlier than the first frame); the trip, its Build rows are loaded. Polled every 10 ms.

The script reads those lines and also notes its own clock before `open`, so it can give both "from process start" and "from open" (which adds LaunchServices and process creation). It prints median, minimum, maximum and quartiles, and the raw numbers. It stops only its own process.

Results, Release, median (minimum to maximum) of 10 launches after a warm-up. "RIG.md" is the first set, taken earlier on 6 December; "re-run" is the set taken while writing this file, on an idle machine:

| Milliseconds | Find, re-run | Find, RIG.md | Seeded trip, re-run | Seeded trip, RIG.md |
|---|---:|---:|---:|---:|
| window appeared, from open | 399 (375 to 423) | 386 (378 to 394) | 441 (418 to 451) | 426 (408 to 448) |
| **first frame = content ready, from open** | **531** (512 to 656) | **523** (507 to 596) | **1005** (961 to 1050) | **1013** (988 to 1054) |
| window appeared, from process start | 378 (354 to 397) | 362 (357 to 371) | 412 (395 to 422) | 404 (385 to 418) |
| first frame, from process start | 511 (491 to 633) | 500 (485 to 573) | 975 (938 to 1019) | 990 (967 to 1031) |

The two sets agree within 5 %; treat anything under about 5 % as noise and quote the re-run for Find (531 ms) and the seeded trip (1005 ms), or RIG.md's 523 and 1013 if you need the numbers the redesign baseline was written with. The first launch after a rebuild is slower (the warm-up launches took 1414 ms for Find and 1037 ms for the trip), and the very first Release launch after a build took 2.8 s in RIG.md's session; the script's warm-up launch keeps both out of the medians. The 48 s Release outlier the audit saw once did not occur in 40 launches.

What it does not measure: a cold start after a reboot or with cold disk caches; the iOS app (it prints the same lines, but no script times them); a library with many trips or a real store (the render copy always uses an in-memory store); what happens after content is ready (map tiles arriving, the Find pipeline, scores); and a displayed frame. "First frame" is the app's first commit, not the moment the pixels reached the screen; the window is hidden, so the window server never shows it. The Find "content ready" is the window appearing, so it does not include a search.

## Pin load: `scripts/bench-pins.sh`

```
scripts/bench-pins.sh              # Mac render copy, Release, 0 / 40 / 500 / 2000 pins, 3 runs each
scripts/bench-pins.sh --ios -n 3   # the iPhone app on the iOS 27.2 Simulator, Release
```

How it works: `-IterSeedPins N` saves N synthetic places spread over a square (in-memory store only; the same sequence every run), each drawn on the Find map as one `Annotation` that never clusters, the worst case and what a library that large would put on the map. `-IterPanBench 6` then moves the `MKMapView` centre along a sine path (east and west, 40 % of the width each way, two cycles) as a function of the clock for 6 seconds and counts display-link frames (`Rig/Shared/PanBench.swift`). The line it prints has fps, the frame interval median, p95 and max, hitch count and "hitch ms per second" (Apple's hitch time ratio: under 5 good, over 10 bad). On the Mac the window sits below the desktop picture, as in `shot-mac.sh`, so the map is composited and the display link runs while nothing is visible. On iOS it uses `shot-ios.sh --no-shot` on its own simulator.

Mac render copy, Release, median of 3 runs, display refresh 120 Hz (nominal frame 8.3 ms):

| Pins | Seeding (harness cost) | fps during the pan | Frame interval median | p95 | max | Hitch ms per second |
|---:|---:|---:|---:|---:|---:|---:|
| 0 | | 116.5 | 8.3 ms | 8.3 | 21.2 | 29 |
| 40 | 32 ms | 60.4 | 16.7 | 18.8 | 40.8 | 497 |
| 500 | 1.6 s | **1.7** | 632 | 789 | 789 | 986 |
| 2,000 | 23 s | **0.3** | 6,768 | 6,768 | 6,768 | 998 |

iPhone app (Release) on the iOS 27.2 Simulator (iPhone Duo, 60 Hz), median of 3 runs, 10 s pan:

| Pins | Seeding (harness cost) | fps during the pan | Frame interval median | p95 | max | Hitch ms per second |
|---:|---:|---:|---:|---:|---:|---:|
| 0 | | 60.0 | 16.7 ms | 16.7 | 16.7 | 0 |
| 40 | 45 ms | 59.0 | 16.7 | 16.7 | 33.3 | 17 |
| 500 | 1.5 s | **2.8** | 369 | 398 | 398 | 953 |
| 2,000 | 22 s | **0.3** | 4,952 | 5,102 | 5,102 | 995 |

Read: one frame of a pan takes about 0.6 s with 500 pins on the Mac and 6.8 s with 2,000; the map is unusable well before a big library. At 40 pins the Mac rate halves to 60 fps (a pacing change a person would not yet see at that rate); the iOS figure at 40 is within noise of 0. The tick itself costs about 1 ms a second; the time goes into what SwiftUI and MapKit do for each camera change with that many annotation views. Launch suffers too: with 2,000 saved places the first frame arrived 30 s after launch, 23 s of it the harness's own seeding and about 5 s the app laying out the pins. The simulator draws with the host GPU, so its absolute figures say little about a phone; the shape matches the Mac. These tables are not re-run here: they are RIG.md's, taken from the same tree (the iOS run asked for a 6 s pan, which the simulator stretched to 10 s because frames were so slow).

What it does not measure: GPU time, a pan driven by a finger (the pan is `setCenter`, not a gesture), memory, energy, clustering (result pins go through `FindPinClusterer`; this path draws saved places, which never cluster), or zoom.

## Reading the signposts

The launch timer emits an `os_signpost` interval `launch` with events `first frame drawn` and `content ready`, and the pan bench an interval `pan`, under subsystem `com.dwjames.iter` (categories `launch` and `pan`). Watch them while an app runs with `log stream --signpost --predicate 'subsystem == "com.dwjames.iter"'`, or in Instruments' os_signpost template. The earlier passes profiled the running render copy with Time Profiler (`xctrace record --template 'Time Profiler' --attach <pid> --output run.trace`, reading main-thread samples only); that recipe was not re-run for this rewrite.

## What can and cannot be measured headlessly today

Measurable: launch times, main-thread frame pacing under a scripted map move, engine cost, model work counters, seeding cost. Not measurable with what exists: GPU time, touch-driven scrolling and panning, the Find pipeline end to end, trip builder interactions (select, nudge, drag, day switch), window resize, memory and energy. The old interaction scripts did the trip builder ones; they went with the rebuild. `XCTHitchMetric` and `XCTOSSignpostMetric` need XCUITest, and `xcodebuild test` hangs before reaching the UI test runner on this Mac (TESTING-iOS.md), so they were not tried.

## What survives from the earlier passes

The three passes measured the pre-rebuild app (a floating planner card, Explore as a list-and-map), so their figures say nothing about this tree. What the rebuild kept of what they changed, by name in the current source: `PathSimplifier` (the drawn route is thinned with Douglas-Peucker to about 25 m; the full path stays in the drive leg), `DriveRetryBackoff` (transient drive errors retry at 30 s, then 60, 120, 240 and 300 s), the trip builder model counters (`BuildPerfTests`: one recompute per load, light computed once per stop and again only for the stop that moved, an identical recompute publishes nothing, idle stays idle), and the conditions fetcher's coalescing window (`coalescingWindow`, 30 ms, in `IterConditions`). What was found, and is worth checking again on the redesign because the cause is general rather than app-specific: a day switch or selection that asks MapKit for a second camera move; SwiftUI state read by a whole screen when only one row needs it; a drag indicator or a window width kept in `@State` at the top of the tree; per-pin text measuring; and a route path with a vertex every few metres. The old text has the figures and the reasoning.
