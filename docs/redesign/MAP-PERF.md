# The map layer's speed: what was measured, what was changed

Written 6 and 7 December 2026 on `redesign-mapperf` (cut from `rebuild` at ef1a40c4) and finished on 20 December with `rebuild`
merged (b1aaa5fb): the same MacBook as [RIG.md](RIG.md) (built-in 120 Hz ProMotion display at scale 1.0, 16 GB, two other builders
compiling beside these runs). **The figures of 6 and 7 December were taken on macOS 27.2.1 with Xcode 27.2 and are marked so; every
figure under "The gate on macOS 27.3" was taken in one session on macOS 27.3 with Xcode 27.3.** The gate is P6 of DESIGN.md section
10 as BUILD-PLAN "Gates" words it; the instruction was "make it accurate, fast".

**Status on 20 December, evening: the clusterer is finished, tested on the Mac and on both Simulator runtimes (182 tests), and in;
leg labels keep clear of stops and the camera holds under tilt and rotation (below); the gate has not been measured on a quiet
machine, and lead 3 (an empty new map at 100 fps against the old app's 117) is narrowed and not solved.** Other workers were
building and running simulators beside every set below (1-minute load 25 to 530, and 6 to 8 only for the two short sets noted), and
from 09:16 the Mac session's screen was locked, which stops the render copy's display link, so no Mac figure could be taken after
that. By the rule below none of the sets is a gate result: they are the best figures there are, and they guide. The full gate (Mac
with and without overlays, iOS 27.2 and 26.5, three runs each, current app at 40 pins in the same session) is to be run on an idle
machine with the screen unlocked.

## The gate, and the one command that runs it

```
scripts/bench-pins.sh --gate                 # Mac render copy, Release: every row below, 3 runs each, then the verdicts
scripts/bench-pins.sh --gate --ios           # the same on the iOS Simulator; ITER_IOS_RUNTIME="iOS 26.5" for the older runtime
```

Release render copy, the scripted pan of RIG.md section 6 through the map probe (`-IterMapProbe YES -IterSeedPins N
-IterPanBench 6`), median of three runs of the p95 frame interval:

- (a) the new map at 2,000 pins is no worse than the **current** app's map at 40 pins measured in the same session;
- (b) and no more than 1.5 times the new map's own figure at 40 pins.

**Load rule.** `scripts/bench-pins.sh` reads the 1-minute load average (`sysctl -n vm.loadavg`) before every run, prints it with the
run (`load1=`), shows the highest of a row's runs in the `load1 max` column, and prints a verdict taken while any run of the rows it
compares was above 8 (`ITER_BENCH_MAX_LOAD`) as `DISTURBED … not a gate result`. A figure taken while other builders and simulators
run says nothing about the map in either direction, because the current app's 40-pin baseline is disturbed too: a pass under load is
as untrustworthy as a fail.

Since 7 December the gate is read in **two configurations**, and both must pass: the probe as it was (its sample route, stops and
searched area, so the map carries overlays) and the probe with no route, no stops and no area (`-IterMapProbeRoute NO`, so no
overlay at all), because the second is what a Results map with 2,000 result pins is, and MapKit behaves very differently there
(lead 2 below). `--gate` also runs 10,000 pins in both, for information. `--probe` runs only the new map, `--no-overlays` the
second configuration, and `ITER_BENCH_EXTRA="..."` adds launch switches to every run.

## The OS moved under the figures: 27.2.1 to 27.3

The machine went from macOS 27.2.1 (Xcode 27.2) to macOS 27.3 (Xcode 27.3) between 7 and 20 December; every build cache was made by
the old toolchain, so everything was built again, and the figures of 6 and 7 December below do not carry across. The one thing in the
gate that did not change is the **current app**, so it is the yardstick for what the OS did, and what can be said is limited by the
load (median of three, p95 ms with min to max, fps; load1 is the 1-minute load average read just before the set started, where it
was read):

| Current app | 27.2.1 (6 Dec, two builders beside it) | 27.3, set 1 (load1 25.7) | 27.3, set 2 (load1 9.4) | 27.3, set 3 (load not read) | 27.3, one run (load1 65 to 71) |
|---|---|---|---|---|---|
| 0 pins | 8.3 (8.3 to 16.7), 114.5 fps | 8.3 (8.3 to 8.3), 118.2 fps | 8.3 (8.3 to 8.3), 116.0 fps | 8.3 (8.3 to 8.3), 118.5 fps | 8.3, 117.4 fps |
| 40 pins | 23.1 (22.4 to 23.7), 60.1 fps | 24.4 (23.8 to 25.5), 52.7 fps | 22.9 (22.9 to 28.1), 58.8 fps | 24.3 (24.3 to 25.0), 56.1 fps | 24.5, 56.3 fps |

An empty map is the same everywhere. The 40-pin map reads 22.9 to 24.5 ms on 27.3 against 23.1 on 27.2.1, which is inside the spread
between the sets on one OS; the sets are too disturbed to say more than that the OS did not move it by much. The new map as it stood at
3bd614f4 (before the clusterer) was **not** measured again on 27.3: the clusterer replaces the path whose cost was being measured.

## What the instrument measures, and what it does not

The pan moves the map's centre with `setCenter(_:animated: false)` on every tick of a display link on the main thread and records
the interval between ticks. On this Mac MapKit draws on the main thread (`md::MapEngine::renderSceneSync`, fired by its own
display link on the main queue) and lays its annotation views out there too, so a long interval is a frame the app could not
produce in time. Checked:

- **The window is not shown, so its frames do not reach the glass.** An `xctrace` recording with the Hitches instrument during a
  2,000-pin pan found the WindowServer compositing the display 62 times a second (median interval 8.38 ms, other apps' changes)
  and only 6 "updates" from the app in 8 s. The figure is the app's frame production on the main thread, not frames on screen,
  and it carries no GPU time (neither the app's nor the WindowServer's).
- **120 Hz is available.** The current app at 0 pins reaches 113 to 117 fps with p95 8.3 ms (four sessions).
- **The display is variable-refresh.** The intervals fall in buckets at 8.3, 12.5, 16.7, 20.8 and 25 ms (whole multiples of 4.2 ms,
  not of 8.3), so a frame that misses is not always a whole frame late.
- **The p95 is not monotonic in the load.** A run at 84 fps with one frame in six at 20.8 ms has a p95 of 20.8; a run at 72 fps that
  is steadily at 16.7 has a p95 of 16.7. Measured before any change: the new map at 40 pins 21.1 ms p95 (83 fps), at 500 pins 16.7
  ms (72 fps). So (b), which divides by the 40-pin figure, can be passed or failed by the shape of the distribution as much as by
  the cost. The bench prints fps, median, hitch time and main-thread time beside it; read them together.
- The time inside the pan tick (`main-busy-ms-per-s`) is the `setCenter` call only; MapKit's own drawing and layout happen outside
  it, so it understates the main thread's load (95 ms/s in the tick against 779 ms/s in the profile at 2,000 pins).

## Baseline, reproduced in one session before any change (macOS 27.2.1, Xcode 27.2)

`scripts/bench-pins.sh --gate --no-build` on the merged build (ef1a40c4), three runs each, p95 median (min to max):

| Map | Pins | fps | p95 ms | p95 range | hitch ms/s |
|---|---:|---:|---:|---|---:|
| current app | 0 | 114.5 | 8.3 | 8.3 to 16.7 | 45.8 |
| current app | 40 | 60.1 | **23.1** | 22.4 to 23.7 | 499.7 |
| new map (route, area: 11 route annotations) | 0 | 86.3 | 20.9 | 20.7 to 21.5 | 280.8 |
| new map | 40 | 83.0 | 21.1 | 21.1 to 21.2 | 308.5 |
| new map | 500 | 71.8 | 16.7 | 16.7 to 17.0 | 401.4 |
| new map | 2,000 | 52.5 | **31.6** | 28.1 to 31.8 | 562.8 |

(a) FAIL, 31.6 against 23.1. (b) PASS, 1.50 times. The previous worker's table (23.8, 21.3, 30.2) is reproduced within its spread.

## Where the time went: Time Profiler at 2,000 pins (macOS 27.2.1)

`xcrun xctrace record --template 'Time Profiler' --instrument os_signpost --instrument Hitches --attach <pid>` on the Release render
copy, launched hidden by the rig, attached once the probe said content ready, 8 s pan; symbolicated with the build's dSYM
(`xctrace symbolicate`), exported (`xctrace export --xpath .../table[@schema="time-profile"]`) and summed per call path with a
script. Attaching headlessly works; nothing was shown. Main thread, during the pan, milliseconds per second (inclusive):

| What | ms/s | |
|---|---:|---|
| main thread busy | **779** | of 1,000 |
| MapKit drawing a frame (`renderSceneSync`) | 553 | includes the next row |
| MapKit placing annotation views after each draw (`mapLayerDidDraw` → `_updateAnnotationViews`) | 427 | |
| of which `-[NSView setFrameOrigin:]` on the annotation views | 373 | |
| of which Auto Layout: `NSViewUpdateConstraintsForFrameChange` → `_updateSimpleAutoresizingConstraintsInPlace` | **255** | |
| SwiftUI told about it: `constraintsDidChangeInEngine` → `AppKitPlatformViewHost._layoutMetricsInvalidatedForHostedView` → `ViewGraph` | **185** (graph 135) | |
| Core Animation commit and the display cycle (`stepTransactionFlush`) | 178 | |
| `setCenter` → MapKit's `_didChangeRegionMidstream` → `MKAnnotationManager updateVisibleAnnotations` | 92 | |
| **our code**: `mapView(_:viewFor:)` 5.0, `configure()` 4.6, pin bitmaps (`PinBitmapCache.pin`, `ImageRenderer`) 1.9, `sync()` 0.8 | **≈ 12** | |
| other threads, all together | ≈ 75 | MapKit's workers, the CVDisplayLink thread |

**The cause.** MapKit moves every annotation view on every frame with `setFrameOrigin`. The map lives inside SwiftUI's
`NSViewRepresentable` host (`AppKitPlatformViewHost`), which hosts an Auto Layout engine for its subtree. A view that translates its
autoresizing mask into constraints (AppKit's default for views made in code) turns each move into a constraint change in that
engine, and the host answers each change by invalidating SwiftUI's layout, so every frame paid for an Auto Layout update per
annotation view and a SwiftUI layout pass. Pin bitmaps, view creation and the controller's diff, the earlier suspects, are about
1.5 % of the main thread.

## Changes, one at a time

Each was measured against the build before it. "A/B" means saved copies of both builds run interleaved in one session
(`build/mapperf/ab.sh`), three rounds, so drift in the machine's load hits both alike.

| # | Change | Hypothesis | Before | After | Kept? |
|---|---|---|---|---|---|
| 0 | Rig only: the probe prints its frame intervals as a histogram; `-IterSeedPins` no longer seeds the store when the probe is on | instrumentation; the probe never reads the store (23 s at 2,000) | | seeding 23 s → 0.7 s (the probe's own hand-over) | kept |
| 1 | `IterAnnotationView` (Mac): `translatesAutoresizingMaskIntoConstraints = false` | the constraint and SwiftUI cost above is per moved view | A/B, 2,000 pins: p95 32.2 (32.0 to 33.0), 49.8 fps | p95 22.4 (21.8 to 25.5), 72.4 fps. Profile: Auto Layout 255 → 3.8 ms/s, SwiftUI graph 135 → 21, main thread per frame 15.4 → 9.8 ms | kept |
| 2 | `IterAnnotationView` (Mac): `postsFrameChangedNotifications` and `postsBoundsChangedNotifications = false` | AppKit posts a notification for every move (24 ms/s in the profile after change 1); nothing observes it | A/B: p95 22.4, 72.4 fps | p95 20.1 (19.8 to 21.4), 87.5 fps | kept |
| 3 | Replace MapKit's clustering with a model-side clusterer (`PinClusterer`, `ClusterEngine`; below) | MapKit's own clustering pass (`_updateClusterableAnnotationViews`) is the cost where there is no overlay (132 ms/s against 22) and it re-forms clusters during the pan (about 2,300 views created per pan) | 27.2.1, after change 2, 2,000 pins: with overlays p95 20.1 ms, 87.5 fps; **no overlays p95 61.0 to 62.4 ms, 44 fps**, 6,966 view requests per pan | 27.3, disturbed sets (below), 2,000 pins: **both p95 16.7 ms, 101 to 103 fps**; **84 to 90 views created per pan** (one request each), 11 or 12 hand-overs: views created are a count, not a timing, and do not depend on the load | kept |
| 4 | Every single place handed to MapKit is `.required` | MapKit hides a lower-priority view that comes within 1 to 14 pt of a `.required` one without touching it (`-IterMapProbeDump` lists the hidden views and every view near them), and a place MapKit hides is a place dropped | probe at 2,000 pins: 9 of 86 annotations in view had no view on screen (5 results, the grey stop 2 and the 3 leg direction marks) | 0 places hidden; the three left are leg direction marks, which yield to the leg label by design (3.2) | kept |
| 5 | Engine refinements, each with a test: the camera's bucket is the one shown, the neighbours worked out ahead off the main thread; the window is padded by a group's reach; levels kept when only a picture changes; coarsening bounded at 16 buckets; no size, hand over only what never clusters | correctness and robustness, no pan effect expected | gate sets before (inherited engine) and after, both disturbed: p95 16.7 ms in every row | same | kept |
| 6 | Leg labels placed after the ground and before the results, sliding along or beside the leg (section "Leg labels") | at the iPhone's first camera the stops at the ends of a short leg are 60 pt apart and a label sits on both | live iOS 27.2 probe, 2,000 mixed pins, five cameras: 3 overlaps (label over stop end, 3.3 to 6.0 pt) at camera 1, 0 elsewhere | live iOS 27.2: 0 at all five; package tests, 3 view sizes x 5 cameras, Mac and both Simulators: 0 | kept |
| 7 | The camera under tilt and rotation: the projection's smallest scale, pictures as circles of their corners, a level per (bucket, turned), `visibleMapRect` where MapKit answers the pole ("Tilted and turned maps") | measured: a tilted or turned map needs up to 3.6 times the ground the clusterer assumed | at 55 and 60 degrees pictures lay on each other (needing 2.1 and 2.7 times the vertical room); 0 pins drawn at 75 degrees | 0 overlapping pairs over 2 pt at every pitch to 70 degrees and four headings, at most 1 at 75; the assumed ground is within 1.02 of what is needed at 32 cameras | kept |
| 8 | Lead 3, the 0-pin gap: six MapKit settings off together (flat elevation, no scale bar, no user location, no rotate or pitch, no POI filter, default emphasis; a temporary switch, not committed) | the settings make MapKit draw more per frame | 0 pins, new map, no overlay: 102.8 fps, p95 16.7, 142 hitches (load 441) | 103.2 fps, p95 16.7, 140 hitches (load 428) | reverted (no effect) |

Pins, clusters, the route labels and the selected pin were checked in captures after change 1 (the logged leg-label positions
match the picture) and again after changes 3 to 5 (`build/mapperf/shots/c1-2000-default.png`, `-z0.12.png`, `-z0.03.png`, not in git):
the probe's dump at 2,000 pins and the default camera reads `visible views=83 clusters=70 singles=13 overlaps-over-2pt=0
places-in-view=2009 covered=2009`, at span 0.12 `visible views=75 … overlaps-over-2pt=0 places-in-view=210 covered=210`, at span
0.03 `visible views=9 … covered=11`. With change 1 AppKit still runs `-[NSView layout]` → `NSViewUpdateFrameFromLayoutEngine` on
the moved views (about 20 ms/s), and leaves their frames alone.

## The gate on 27.3 and on the Simulators, as far as it was measured (disturbed: not a gate result)

Release builds of the code at 3530a844 (the later commits change the bench, the tilted-map fallback of the camera, the tests and
these notes); `scripts/bench-pins.sh --gate --no-build` (Mac), `--ios --gate --no-build` with `ITER_IOS_RUNTIME` unset (iOS 27.2, the
iPhone Duo) and `"iOS 26.5"` (iPhone 17 Pro); three runs each, median and min to max. **Every set ran while other builders compiled
and ran simulators on this Mac, and the bench did not yet record the load, so these sets carry none** (the load average was over 100
for the quarter hour before 08:24, and read 83 and 122 afterwards). They are not gate results, in either direction; they are what
there is. The verdict lines are the bench's own, verbatim. They say PASS because the new map's p95 sits in the display's 16.7 ms
bucket at every pin count while the current app's 40-pin figure is 24 ms on the Mac and 16.7 and 35 ms on the Simulators; on a quiet
machine all of those could move. What the sets do show, and the load does not explain: the new map's figure does not change from 0 to
10,000 pins, with or without overlays, on the Mac and on both Simulators (the first Mac set, taken at load 25.7, and a one-run set
taken at load 15 to 71 with the load recorded, read the same), and hitch time on the Simulators at 2,000 pins is 0 to 6 ms a second
against 13.9 (iOS 27.2) and 28.5 (iOS 26.5) before the clusterer. One iOS 26.5 set failed to start a run once (`no pan line for 0
pins`: the app up, no pan line in 300 s) and passed when run again; the sets below are the runs that completed.

**Mac render copy, Release, macOS 27.3, Xcode 27.3**

| Map | Pins | fps | p95 ms | p95 min to max | hitch ms/s | main-thread ms/s in the tick |
|---|---:|---:|---:|---|---:|---:|
| current app | 0 | 118.5 | **8.3** | 8.3 to 8.3 | 12.5 | 23.9 |
| current app | 40 | 56.1 | **24.3** | 24.3 to 25.0 | 532.5 | 13.1 |
| new map, with the sample trip (route, stops, area) | 0 | 104.4 | **16.7** | 16.7 to 16.7 | 130.5 | 48.3 |
| new map, with the sample trip (route, stops, area) | 40 | 101.9 | **16.7** | 16.7 to 16.7 | 151.2 | 54.6 |
| new map, with the sample trip (route, stops, area) | 500 | 98.3 | **16.7** | 16.7 to 20.3 | 180.6 | 65.4 |
| new map, with the sample trip (route, stops, area) | 2,000 | 102.0 | **16.7** | 16.7 to 16.7 | 150.0 | 72.3 |
| new map, with the sample trip (route, stops, area) | 10,000 | 99.8 | **16.7** | 16.7 to 16.7 | 168.2 | 77.0 |
| new map, no overlay | 0 | 104.9 | **16.7** | 16.7 to 16.7 | 126.2 | 42.7 |
| new map, no overlay | 40 | 103.4 | **16.7** | 16.7 to 16.7 | 138.5 | 54.7 |
| new map, no overlay | 500 | 102.7 | **16.7** | 16.7 to 16.7 | 144.2 | 64.5 |
| new map, no overlay | 2,000 | 100.9 | **16.7** | 16.7 to 16.7 | 159.5 | 68.5 |
| new map, no overlay | 10,000 | 100.5 | **16.7** | 16.7 to 16.7 | 162.8 | 78.1 |

```
gate (a), with overlays: new map at 2,000 pins p95 16.7 ms vs current app at 40 pins 24.3 ms: PASS
gate (b), with overlays: new map at 2,000 pins p95 16.7 ms vs 1.5 x its own at 40 pins (16.7 x 1.5 = 25.0 ms): PASS (1.00 x)
gate (a), no overlays: new map at 2,000 pins p95 16.7 ms vs current app at 40 pins 24.3 ms: PASS
gate (b), no overlays: new map at 2,000 pins p95 16.7 ms vs 1.5 x its own at 40 pins (16.7 x 1.5 = 25.0 ms): PASS (1.00 x)
```

**iPhone app on the iOS 27.2 Simulator, Release**

| Map | Pins | fps | p95 ms | p95 min to max | hitch ms/s | main-thread ms/s in the tick |
|---|---:|---:|---:|---|---:|---:|
| current app | 0 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 22.3 |
| current app | 40 | 59.0 | **16.7** | 16.7 to 16.7 | 16.6 | 24.7 |
| new map, with the sample trip (route, stops, area) | 0 | 57.8 | **16.7** | 16.7 to 16.7 | 36.6 | 49.1 |
| new map, with the sample trip (route, stops, area) | 40 | 59.3 | **16.7** | 16.7 to 16.7 | 12.1 | 33.1 |
| new map, with the sample trip (route, stops, area) | 500 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 27.2 |
| new map, with the sample trip (route, stops, area) | 2,000 | 59.7 | **16.7** | 16.7 to 16.7 | 5.6 | 27.7 |
| new map, with the sample trip (route, stops, area) | 10,000 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 32.0 |
| new map, no overlay | 0 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 30.6 |
| new map, no overlay | 40 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 25.7 |
| new map, no overlay | 500 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 27.0 |
| new map, no overlay | 2,000 | 59.7 | **16.7** | 16.7 to 16.7 | 6.2 | 26.4 |
| new map, no overlay | 10,000 | 59.3 | **16.7** | 16.7 to 16.7 | 11.1 | 37.9 |

```
gate (a), with overlays: new map at 2,000 pins p95 16.7 ms vs current app at 40 pins 16.7 ms: PASS
gate (b), with overlays: new map at 2,000 pins p95 16.7 ms vs 1.5 x its own at 40 pins (16.7 x 1.5 = 25.0 ms): PASS (1.00 x)
gate (a), no overlays: new map at 2,000 pins p95 16.7 ms vs current app at 40 pins 16.7 ms: PASS
gate (b), no overlays: new map at 2,000 pins p95 16.7 ms vs 1.5 x its own at 40 pins (16.7 x 1.5 = 25.0 ms): PASS (1.00 x)
```

**iPhone app on the iOS 26.5 Simulator, Release**

| Map | Pins | fps | p95 ms | p95 min to max | hitch ms/s | main-thread ms/s in the tick |
|---|---:|---:|---:|---|---:|---:|
| current app | 0 | 59.8 | **16.7** | 16.7 to 16.7 | 2.8 | 18.2 |
| current app | 40 | 47.7 | **34.6** | 34.4 to 34.8 | 206.6 | 21.0 |
| new map, with the sample trip (route, stops, area) | 0 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 23.8 |
| new map, with the sample trip (route, stops, area) | 40 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 19.1 |
| new map, with the sample trip (route, stops, area) | 500 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 19.9 |
| new map, with the sample trip (route, stops, area) | 2,000 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 20.7 |
| new map, with the sample trip (route, stops, area) | 10,000 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 28.1 |
| new map, no overlay | 0 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 28.1 |
| new map, no overlay | 40 | 59.8 | **16.7** | 16.7 to 16.7 | 3.0 | 24.0 |
| new map, no overlay | 500 | 59.7 | **16.7** | 16.7 to 16.7 | 5.6 | 22.2 |
| new map, no overlay | 2,000 | 59.8 | **16.7** | 16.7 to 16.7 | 2.8 | 25.9 |
| new map, no overlay | 10,000 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 26.1 |

```
gate (a), with overlays: new map at 2,000 pins p95 16.7 ms vs current app at 40 pins 34.6 ms: PASS
gate (b), with overlays: new map at 2,000 pins p95 16.7 ms vs 1.5 x its own at 40 pins (16.7 x 1.5 = 25.0 ms): PASS (1.00 x)
gate (a), no overlays: new map at 2,000 pins p95 16.7 ms vs current app at 40 pins 34.6 ms: PASS
gate (b), no overlays: new map at 2,000 pins p95 16.7 ms vs 1.5 x its own at 40 pins (16.7 x 1.5 = 25.0 ms): PASS (1.00 x)
```

A one-run set with the load recorded (the bench now prints it), taken at load1 15 to 71 while other workers built: current app 0 pins
8.3 ms, 40 pins 24.5; new map with overlays 0 pins 20.3, 40 pins 16.7, 500 16.7, 2,000 16.7 (98.8 fps), 10,000 16.8; no overlays 16.7
at every count (2,000: 102.8 fps); the four verdicts PASS, each printed `[DISTURBED: 1-minute load up to 65.0, above 8; not a gate result]`.

**Later, the same evening (iOS 27.2 Simulator, the final clusterer, 3012d64a; load1 per run recorded by the bench, 20 to 270).** The
gate aborted at its last row ("the app was not ready after 300 s" for the no-overlay 10,000 pins, with other builds loading the
machine), so the verdict lines are computed from the 34 runs that completed by the same rule, and are marked as the bench marks them.
The iOS 26.5 gate aborted after ten runs the same way. Every p95 is the 60 Hz display's one frame, 16.7 ms, at every pin count, for
the current app as well:

| Map | Pins | runs | fps | p95 ms | p95 min to max | hitch ms/s | load1 max |
|---|---:|---:|---:|---:|---|---:|---:|
| current app | 0 | 3 | 59.7 | **16.7** | 16.7 to 16.7 | 5.6 | 20 |
| current app | 40 | 3 | 58.3 | **16.7** | 16.7 to 16.7 | 28.2 | 53 |
| new map, sample trip | 0 | 3 | 58.3 | **16.7** | 16.7 to 16.7 | 27.8 | 55 |
| new map, sample trip | 40 | 3 | 59.3 | **16.7** | 16.7 to 16.7 | 11.1 | 43 |
| new map, sample trip | 500 | 3 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 45 |
| new map, sample trip | 2,000 | 3 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 40 |
| new map, no overlay | 0 | 3 | 59.7 | **16.7** | 16.7 to 16.7 | 5.6 | 169 |
| new map, no overlay | 40 | 3 | 60.0 | **16.7** | 16.7 to 16.7 | 0.0 | 191 |
| new map, no overlay | 500 | 3 | 56.3 | **16.7** | 16.7 to 16.7 | 61.1 | 148 |
| new map, no overlay | 2,000 | 3 | 58.8 | **16.7** | 16.7 to 16.7 | 19.4 | 218 |
| new map, sample trip | 10,000 | 3 | 59.8 | **16.7** | 16.7 to 16.7 | 3.4 | 271 |
| new map, no overlay | 10,000 | 1 | 59.5 | **16.7** | 16.7 to 16.7 | 8.8 | 259 |

```
gate (a), with overlays: new map at 2,000 pins p95 16.7 ms vs current app at 40 pins 16.7 ms: PASS [DISTURBED: 1-minute load up to 53, above 8; not a gate result]
gate (b), with overlays: new map at 2,000 pins p95 16.7 ms vs 1.5 x its own at 40 pins (16.7 x 1.5 = 25.0 ms): PASS (1.00 x) [DISTURBED: 1-minute load up to 53; not a gate result]
gate (a), no overlays: new map at 2,000 pins p95 16.7 ms vs current app at 40 pins 16.7 ms: PASS [DISTURBED: 1-minute load up to 218, above 8; not a gate result]
gate (b), no overlays: new map at 2,000 pins p95 16.7 ms vs 1.5 x its own at 40 pins (16.7 x 1.5 = 25.0 ms): PASS (1.00 x) [DISTURBED: 1-minute load up to 218; not a gate result]
```

## The clusterer, and what it replaced

**What it does.** `PinClusterer` works out, for one zoom bucket (a quarter of a zoom level), which places of one family (result,
saved place or own spot, stop, other-day stop) would have their pictures collide, and groups them under the best-ranked of them;
no two groups of a family overlap anywhere in the bucket, different families never merge, a result group is never drawn over a stop,
a saved place, a label or the selected pin, and every place is in exactly one group. Groups depend only on the places and the
bucket, never on the viewport, so nothing regroups while the map slides, a cluster's id is its seed's, and zooming in and back out
returns the same clusters. `ClusterEngine` hands MapKit, as ordinary annotations, the groups near the camera (the visible rect
grown by half its size, at most 250, coarsening a bucket at a time if the visible rect alone holds more) and hands over again only
when the camera leaves that window or crosses a bucket; the cluster annotations carry the ids of their members for the tap that
zooms to them (3.3 point 4), and the two buckets next to the camera's are worked out beforehand off the main thread.

**Removed with it** (no second path is left): `clusteringIdentifier` on specs, views and the diff (specs carry a `clusterFamily` that
MapKit never sees; no view ever has a `clusteringIdentifier`), `MKClusterAnnotation` and the delegate's
`clusterAnnotationForMemberAnnotations`, the controller's table of clusters and `refreshClusters`, the cluster branch of
`IterAnnotationView.configure()`, the cluster members' cached fields on `IterAnnotation`, the remake of the selected pin as a fresh
annotation (it is now updated in place, so it stays selected).

**What it costs** (Release render copy, probe counters `longest-main-level-ms`, `views-created`): one level of 2,000 places, 0.6 ms
at the probe's camera (mostly clusters); of 10,000, 2.0 ms; of 20,000, 3.4 ms; a level where most places stand alone is slower, about
1.8 µs a place: 3.7 ms at 2,000 and 7.4 ms at 4,000 (camera span 0.01°), and 44 to 54 ms at 20,000. A level is worked out at once on
the main thread only when the camera is in a bucket that was not worked out ahead, normally the first one after the places change.
Handing the places to the map (the probe's `seed ms`, which the bench prints: flatten, cluster, diff, apply 0.4 ms) takes 4 ms at 2,000
with no overlay and 14 ms at 10,000, and 67 and 100 ms with the sample trip, whose route, labels and area are in that figure too;
P8's budget is 150. Unit tests (`PinClustererTests`, `ClusterEngineTests`, Debug test build): a level of 2,000 places in 30 to
150 ms and of 10,000 in 25 to 570 ms, asserted within 500 ms and 2.5 s; a hand-over at 10,000 places after the level is worked
out is under 5 ms.

**Where each rule of 3.3 is tested** (`IterMapTests`): rule 1, collide means cluster and different kinds never merge
(`placesWhosePicturesWouldCollide…`, `differentFamiliesNeverShareAGroup`, `noTwoGroupsOfAFamilyCollideAnywhereInTheBucket`); rule 2,
the selected pin is never absorbed and nothing is drawn over it (`theSelectedPinIsNeverInAClusterAndNothingIsDrawnOverIt`,
`aSelectedPinAndTheLabelsAreNeverCovered`); rule 3, saved places and stops cluster only with their own kind and a result never
hides one (`savedPlacesAndStopsClusterOnlyWithTheirOwnKind…`, `aResultClusterNeverCoversASavedPlaceOrAStop`); rule 4, a tap has its
members (`tappingAClusterHasItsMembersToZoomTo`); rule 5, no animation of its own (the swap is one `removeAnnotations` and one
`addAnnotations` in the same run-loop turn); stable identity across a pan
(`panningInsideTheWindowHandsOverNothingAndClustersKeepTheirIdentity…`, `aPanThatReturnsFindsTheSameClusters`: the diff of two
hand-overs has no updates, only annotations entering and leaving); the clusters split as you zoom in
(`clustersSplitIntoMoreGroupsAsYouZoomIn`, `crossingABucketSwapsTheLevel…`); at most 250 and every place in view covered, at 2,000
and 10,000 places (`atMostTwoHundredAndFifty…`, `aVeryDenseViewIsCoarsenedToFitNotDropped`); a cluster shows the count and the best
score (`aClusterShowsTheCount…`).

## Tilted and turned maps

The control cluster has a 3D button (55 degrees), the map takes two-finger rotation, and the clusterer had been written for a map
that is north up and flat. Measured on macOS 27.3 with an `MKMapView` of 1,280 x 820 and of 466 x 678 points (the test process, a
7 x 7 grid over the view, a 72 x 42 pt result chip), with the projection's own matrix at each point: how much more ground the
pictures need between two anchors, along each map axis, than the clusterer assumed (1.00 is enough):

| Camera | Ground needed, east-west | Ground needed, north-south |
|---|---:|---:|
| north up, flat | 1.00 | 1.00 |
| turned 45 degrees | 1.12 | **1.92** |
| turned 90 degrees | 0.58 | 1.71 |
| tilted 35 degrees (the most MapKit takes above about 3 km) | 1.14 | 1.42 |
| tilted 55 degrees (the 3D control; 800 m up) | 1.17 | **2.12** |
| tilted 60 degrees (2 km up; the phone's window) | 0.97 | **2.69** |
| tilted 65 degrees (200 m up) | 1.01 | 3.64 |
| tilted 55 degrees, turned 45 | 1.70 | **2.92** |

So with the 3D button pressed, pictures lay on each other by more than twice their own height, and `clusterCamera()` (the smallest
of the four view edges' scales) did not see it: it reads a scale, and a tilted map's scale is not one number. MapKit's limit is
60 degrees at 2 km, 75 at 200 m, and 35 above about 3 km whatever is asked (a request for 80 gets 75, a request for 90 gets 0).

**What was changed, and why this way.** The projection is asked at nine points of the view (its corners, edge middles and centre),
at each for how many map points one screen point moves along each screen axis; the larger singular value of that 2 x 2 matrix is the
most ground a point covers there, and its inverse the smallest scale. A map that is turned or tilted (more than half a degree of
either) is clustered at that smallest scale with `turned` set, and `PinClusterer.level(bucket:turned:)` then takes every picture as
the circle through its corners (`Box.reach`) instead of its box: a circle holds a picture however the map is turned and however
the pitch stretches it, so no assumption about the heading or the pitch is made at all. Two chips collide when their anchors are
within the diagonal of the footprint (83 pt, not 72 x 42) in both directions. That is the simplest thing that holds everywhere: a
box per heading and per pitch would be the tight answer, and would regroup the map at every few degrees of turn. Chosen against
the alternative of per-axis factors, `kx` and `ky` as above, quantised into the level key. Cost: a tilted or turned map clusters
more than it strictly needs to (a result chip needs 72 x 42, it is given 83 x 83); a north-up flat map is unchanged (the exact
boxes, `turned == false`).

- **Identity.** A level is `(bucket, turned)`. The smallest singular value does not depend on the heading, so turning the map does
  not change the level (`turningTheMapDoesNotRegroupAndTiltingRegroupsOnlyAsTheScaleSteps`: the same key at headings 10, 45, 90,
  180, 270 and 350 at 55 degrees); tilting changes it as the scale steps, a bucket (a quarter of a zoom level) at a time, as zooming
  does. Leaving north up or flat (the first half degree) changes the level once. A cluster's id is its seed's, so whatever
  cluster is on the map before and after a turn is the same cluster with the same members (`aClustersIdentityIsItsSeedsAndSurvivesTurningTheMap`).
- **A corner with no coordinate.** At 75 degrees the top of the view is above the horizon, and `convert(_:toCoordinateFrom:)`
  does not answer an invalid coordinate there: it answers **latitude 90**, the pole, which `CLLocationCoordinate2DIsValid` accepts.
  The first version of the camera took that for a place, made the visible rect the whole world and the scale 5e-8, and clustered
  everything into nothing (0 pins drawn at 75 degrees, found by the test, not by looking). A coordinate beyond Web Mercator's 85
  degrees is now no coordinate; the rect is `visibleMapRect` (MapKit keeps it to what it draws: 270 x 600 m at 250 m up) and the scale
  the smallest of the points that could be projected. Tested with a projection that has none above a line (`ClusterCameraTests`)
  and live in the test process at 75 degrees.
- **The limit.** At 75 degrees the ground near the horizon is squeezed to nothing and no scale keeps pictures apart there: the test
  allows two touching pairs per view at 75 degrees (measured: at most one at each of the eight cameras, none at two of them) and
  none at any lower pitch.
  At 65 and 70 degrees the whole visible ground collapses into one to three clusters, which is what a scale of a few hundredths
  says.

Tests (`ClusterPlacementTests.noTwoDrawnAnnotationsOverlapWhenTheMapIsTiltedOrTurned`, `ClusterCameraTests`), on the Mac and on both
Simulator runtimes: 2,000 mixed pins, a phone-sized and a Mac-sized view, pitch 0, 35 (what the phone's view takes at 2.5 km), 55,
60, 65, 70 and 75, headings 0, 45, 90 and 200: **0 overlapping pairs over 2 pt at every pitch up to 70; at most 1 at 75**; and
`theAssumedSeparationHoldsEverywhereOnScreenNorthUpTurnedAndTilted`: at 32 cameras the ground the pictures need, from the map's own
projection at 49 points, is never more than 1.02 times what the clusterer assumes.

## Leg labels

DESIGN.md 3.2 says where a leg label is shown (the selected leg, and any leg that is Tight or does not fit) and nothing about where
on the leg it sits; it sat at the middle, where the direction mark is. At the iPhone's default camera (0.5 degrees, 466 pt wide) the
stops at the ends of the first day's legs are about 60 pt apart, the label is 22 high and its picture (with the room the bitmap
keeps for strokes) 30, the stop's 36: no room, and the live probe on the iOS 27.2 Simulator counted three overlaps (a label over the
end of a stop, 36 x 3.3, 36 x 5.3 and 36 x 6.0 pt). The labels are made in `AnnotationFlattener` and placed in `PinClusterer`, not
in `IterMap/Overlays` (which draws lines and areas only), so the placement is in `Core`.

**The rule.** The label is placed after the stops, saved places and other-day stops of the bucket and before the results, and
keeps clear of everything placed before it and of the selected pin and the dropped pin: where it prefers (the middle of its leg) if
nothing is there, else the nearest point along the leg, every 6 pt either way from the middle; else the nearest point beside the
leg, up to 240 pt off it and 120 pt along it; else the place that covers least. Results then keep clear of the labels, as they kept
clear of the old ones. The direction mark and the light labels (`.high`) do not count: MapKit hides them under a label as before.
The spec says a label is **required** on those legs, so none is dropped when there is no clear point: it goes beside its leg (a
design extension; the spec says nothing against it) or, with no room anywhere near, over the place it covers least.

**Before and after, at the five cameras.** Live probe (`-IterMapProbeDump YES`, sample trip under 2,000 mixed pins) and the
package tests (`ClusterPlacementTests.theSampleTripsLabelsAndStopsDoNotOverlapAtFiveCameraPositions`: a 390 x 844 phone, a 466 x 678
phone and a 1,280 x 820 Mac window, the five cameras of the old P7 test):

| | camera 1 (0.5 deg) | 2 (0.25) | 3 (0.1) | 4 (0.3) | 5 (0.06) |
|---|---:|---:|---:|---:|---:|
| iOS 27.2, live probe, before | **3** | 0 | 0 | 0 | 0 |
| package tests, three view sizes, after (Mac, iOS 27.2, iOS 26.5) | 0, 0, 0 | 0, 0, 0 | 0, 0, 0 | 0, 0, 0 | 0, 0, 0 |
| Mac live probe, before | 0 | 0 | 0 | 0 | 0 |
| iOS 27.2, live probe, after (466 x 678, the app built at 3012d64a) | **0** | 0 | 0 | 0 | 0 |
| Mac live probe, after | not re-measured: the Mac session's screen was locked, and with it locked the render copy's display link does not fire | | | | |

A first version that searched 120 pt from the leg left one saved cluster under the Tight leg's label at the 390 x 844 phone's first
camera (14 x 18 pt, found on the iOS Simulator and not on the Mac: label widths differ), and widening to 240 pt fixed it; the
search is bounded (at most about 3,400 candidate places per label per level beside the leg and 800 along it, a few milliseconds even when none is clear).

## P7, and why the hosted layout test went

P7 ("no two visible annotation frames overlap by more than 2 pt, at five scripted camera positions, `.required` ones included") is
now checked three ways, all with 2,000 mixed pins (results, saved places and own spots; `-IterMapProbeMix mixed`):

- **Live, Mac render copy and Simulator app**: `-IterMapProbeDump YES` with `-IterMapProbeZoom` and `-IterMapProbeZoomCentre` at the
  five cameras of the old test, with the sample trip's route, stops and leg labels on the map. Lines under "P7 live" below.
- **From the coordinates and the bitmaps, on both platforms in the package tests**: `ClusterPlacementTests` puts every annotation the
  map holds where its coordinate and its bitmap's anchor put it and finds overlaps; 0 at the five cameras on the Mac and on the
  Simulator.
- The old hosted test (`MapViewLayoutTests`, real view frames on the Simulator) is gone. With the clusterer it failed at four of the
  five cameras (68, 98, 29 and 70 overlapping pairs), and the cause was the test host, not the clusterer: in a test process MapKit lays
  a view out when it is added and does not move it for a later camera, so after the first camera every one of the 52 views on screen
  stood where an earlier camera had put it (`map-measure: P7 … 52 of 52 views are not where their coordinate and bitmap put them`, and
  a forced layout and a second of run loop changed nothing; the window had a foreground-active scene). The test was written for
  MapKit's clustering, which decides from the state of the views it lays out; a clusterer that decides from the map's logical
  camera cannot be checked against views that have not followed it.

**P7 live** (probe dump, 2,000 mixed pins, five cameras; the overlaps are geometry, so the load does not touch them). Mac render copy
(1280 x 820, the sample trip on the map):

```
mac span 0.5 @ 38.5733,-109.5498
visible views=78 clusters=60 singles=18 overlaps-over-2pt=0 worst=0 places-in-view=2010 covered=2010 drawn-annotations=81 their-count=2010 selected=0
mac span 0.25 @ 38.5733,-109.5498
visible views=138 clusters=80 singles=58 overlaps-over-2pt=0 worst=0 places-in-view=847 covered=847 drawn-annotations=140 their-count=862 selected=0
mac span 0.1 @ 38.5733,-109.5498
visible views=64 clusters=32 singles=32 overlaps-over-2pt=0 worst=0 places-in-view=133 covered=133 drawn-annotations=64 their-count=135 selected=0
mac span 0.3 @ 38.6733,-109.6698
visible views=111 clusters=61 singles=50 overlaps-over-2pt=0 worst=0 places-in-view=952 covered=952 drawn-annotations=113 their-count=891 selected=0
mac span 0.06 @ 38.4533,-109.4498
visible views=38 clusters=10 singles=28 overlaps-over-2pt=0 worst=0 places-in-view=50 covered=50 drawn-annotations=38 their-count=52 selected=0
```

iPhone app on the iOS 27.2 Simulator (466 x 678 pt):

```
ios span 0.5 @ 38.5733,-109.5498
visible views=48 clusters=34 singles=14 overlaps-over-2pt=3 worst=36.0 places-in-view=1585 covered=1585 drawn-annotations=51 their-count=252 selected=0
overlap leg-label:d0-l2 stop:00000000-0000-4000-8000-000000009002 36.0 x 3.3
overlap leg-label:d0-l1 stop:00000000-0000-4000-8000-000000009002 36.0 x 5.3
overlap leg-label:d0-l1 stop:00000000-0000-4000-8000-000000009003 36.0 x 6.0
ios span 0.25 @ 38.5733,-109.5498
visible views=39 clusters=25 singles=14 overlaps-over-2pt=0 worst=0 places-in-view=501 covered=501 drawn-annotations=41 their-count=583 selected=0
ios span 0.1 @ 38.5733,-109.5498
visible views=19 clusters=7 singles=12 overlaps-over-2pt=0 worst=0 places-in-view=57 covered=57 drawn-annotations=19 their-count=47 selected=0
ios span 0.3 @ 38.6733,-109.6698
visible views=36 clusters=24 singles=12 overlaps-over-2pt=0 worst=0 places-in-view=600 covered=600 drawn-annotations=39 their-count=359 selected=0
ios span 0.06 @ 38.4533,-109.4498
visible views=12 clusters=7 singles=5 overlaps-over-2pt=0 worst=0 places-in-view=29 covered=29 drawn-annotations=12 their-count=27 selected=0
```

All three overlaps at the iPhone's first camera are a leg label over the end of a stop (36 x 3.3, 36 x 5.3 and 36 x 6.0 pt): the two
stops are about 40 pt apart on that screen, the label sits at the leg's middle, and neither is a clustered pin, so the clusterer does
not move them (stops are placed first and never kept clear of labels, so that no stop is absorbed into another's group). It is
trip geometry, an overlap P7 counts and this layer cannot fix. At the same camera 84 % of the results are in clusters whose seed is
off the visible rect (`their-count=252` against `covered=1585`): see "Open", saved places packing the phone's screen.

## The map in the running shell: F1 to F6 (20 December, evening)

The lead saw the map in the iPhone shell on the Simulator and found five faults that are the map's. Each is fixed in the package and
proved by package tests that ran on macOS; none of the Simulator proofs could be taken, because the Mac's console session ended at
11:17 (see "Not verified"). The camera rules still run in `MapSession`, which has no MapKit; the picture sizes are `MapPicture`.

| | Fault | What changed | Proof (package tests, macOS) |
|---|---|---|---|
| F1 | A cluster of trip stops looked like a stop: "7", "3", "2" were numbers and counts alike | A stop cluster, active day or other day, is a capsule 32 high in the stop's style naming its members' numbers, never a count: a range ("3–5"), a list ("2, 7"), at most three numbers, else the first two and "+N" ("2, 5 +2"); a lodging or start place adds its symbol once, and a cluster of only those is the symbol alone. Saved and result clusters keep their count. VoiceOver "Stops 3 to 5", "Stops 2 and 7". `StopClusterLabel`, `PinContent.Kind.stopCluster`, drawn by `StopClusterPin` | `StopClusterLabelTests` (ranges, lists, +N, symbols, symbols alone, spoken), `StopClusterTests.aClusterOfStopsNamesItsStopsAndNeverCountsThem`, `anOtherDaysClusterIsTheSameCapsuleInItsDimStyle`, `aStopClustersPictureIsACapsule32HighWithoutACount`, `theFootprintHoldsTheWidestLabelTheCapsuleMakes`, `MapPictureTests.aStopAndTheWidestStopClusterFitTheirFootprint` |
| F2 | Legs dangled: an absorbed stop's leg ended in empty map | **What I chose:** the cluster stays at its seed (the clusterer's guarantee that no two groups overlap is computed there, and a centroid would break it), and a leg's end at a stop that is in a cluster is re-ended at the cluster's coordinate: the cluster's coordinate is added to that end of the path and the picture, which is above the line, hides the join. A routed polyline keeps every point it has; only its ends are added to, so the rule holds for road paths in phase 2 unchanged. A leg whose two stops are in one cluster has no path, and its label and direction mark are dropped. The ends of a leg are its `fromStopID`/`toStopID` when it has them (`LegValue`, additive, default nil) else the stops nearest the ends of its path within 300 m (`TripLayer.endStops(of:)`) | `StopClusterTests.noDrawnLegEndsInEmptyMap` (the sample trip, seven cameras from 3° to 0.1°, a phone and a Mac window: every end of every route line that is in view lies under a stop's or a cluster's picture; it fails without the re-ending, checked), `aLegInsideOneClusterIsNotDrawnAndNeitherAreItsLabelAndMark`, `aLegFromAClusterEndsAtTheClustersPictureNotAtItsOwnStop`, `theEndsOfALegAreFoundByIdOrByTheNearestStop` |
| F3 | Results not framed: a coordinate on screen was taken for a pin on screen | In rules 2, 3, 4, 5 and 7 a pin is visible when the whole picture (`MapPicture` footprint around the coordinate) lies inside the framing area with 8 pt to spare. The session knows no clusters, and needs none: a cluster is drawn at its seed, a member, the framing area is convex, and every footprint is the widest the pin or its cluster can be, so a cluster clears the area when its members do. Every fit (6, 7, 8, 9, 13) now carries `CameraCommand.pictureMargin` (footprint plus 8) which the host adds to the framing insets as edge padding (it yields where it would leave under a third of the view), so the pictures end where the rules say they are visible | `MapSessionFramingTests` (a result 30 pt inside the edge is not visible, 45 is; under the sheet's inset; under the control cluster; the top and the tail differ; a selected pin needs the 8 pt; a stop picture cut at the edge refits), `CameraFramingHostTests.resultsAtTheEdgeAreFramedBecauseTheirPicturesAreCutNotOnlyTheirCoordinates` (a real `MKMapView`: the pictures cut by the edge before, inside the framing area with 8 pt after, and asked again it does not move), `MapPictureTests` (each footprint holds the drawn picture; found the selected footprint 4 pt short and without room for a name above) |
| F5 | The mark sat about 22 pt above the sheet, not 10 | **Measured, not applied** (below) | none: needs a Simulator |
| F6 | A command sent before the map had a size and its insets fitted the wrong region | `MapSession` holds a command until the map can run it (`isMapReady`: a size, and the shell's insets declared, `setInsets(.zero)` if nothing covers the map), then releases the latest of each reason in order (`releasedCommands`; a later region or fit drops the earlier relative commands). No shell has to wait: PhoneShell2's own wait for both is no longer needed. The host runs the batch | `MapSessionFramingTests.aFitSentBeforeTheFirstLayoutLandsAfterIt`, `theInsetsFirstAndThenTheSizeAlsoReleases`, `noInsetsAtAllIsDeclaredWithZeroInsets`, `aSecondCommandOfTheSameReasonSentMeanwhileReplacesTheFirst`, `zoomsSentMeanwhileCollapseToTheLatest`, `commandsOfDifferentReasonsAreReleasedInOrderAndAWholeCameraCommandUndoesTheEarlierOnes`; `CameraFramingHostTests.aTripFitSentBeforeTheFirstLayoutFramesEveryStopsPictureAfterIt` (a real map: nothing runs with no size, nothing with a size and no insets, one command after both), `aSecondCommandSentMeanwhileReplacesTheFirstAndRunsOnce` |
| Rule 6 | Does opening a trip frame every stop's picture? | Yes now, and tested: it did not before (the fit asked for the coordinates only) | `CameraFramingHostTests.aTripFitSentBeforeTheFirstLayoutFramesEveryStopsPictureAfterIt`: every drawn stop and stop cluster frame is inside the framing area with 8 pt to spare, and every stop is that far inside that its widest cluster fits; `MapSessionFramingTests.openingATripAsksTheHostForRoomForEveryStopsPicture` |

Rule 1 (first launch at 60 km) does not frame saved places, as the lead said, and is left.

**F5, measured on one runtime.** Probe `-IterMapProbeMark YES` (no pins, no route, the sheet stand-in 84 high and 10 in from the edge,
so its top is 94 above the bottom; iPhone 17 Pro, iOS 26.5, 402 x 874, `directionalLayoutMargins.bottom` read back 104): the mark's
ink (the lowest dark pixel of the logo and the Legal link; `docs/redesign/map-perf/ink.py` reads it from the screenshot, with `png.py` beside it, no libraries needed) ends **112.0 pt above the
screen's bottom edge, 8.0 pt above the margin**, so the gap to the sheet is **18.0 pt**, not 10 (the real shell's trip shot reads
18.7 by the sheet's luminance step; the lead's 22 was read off the picture). MapKit's views for it: `MKAppleLogoLabel`, frame
(10, 733.9, 50.2 x 39.1), whose bottom is 101 above the screen's bottom (3 pt inside the margin), and `MKAttributionLabel`, the Legal
link, frame (70.2, 749.3, 28.6 x 10.7), whose bottom is 114 above it (10 pt above the margin): neither frame is the ink, so a reading
of the frames would itself be a constant. **iOS 27.2: not measured. iPad: not measured.** With 8 pt the policy would give a margin of
96 on Home and 196 in Go (`markGapAboveSheet - 8`). It is not applied: the figure is from one runtime, and MapKit's public API does
not say where the mark's ink is, so a run-time reading would have to find the logo's and the link's views in the map's view tree.
The tree on 26.5 is two direct subviews of the map view; whether it is on 27.2 is what the other measurements decide. The code
(`MapInsetsPolicy.phone`) is as it was: margin 104 on Home, 204 in Go.

**Pictures.** All on the iPhone 17 Pro, iOS 26.5, light, the small sheet, `build/mapperf/shots2/`: the trip with `-IterShell new -IterPanel trip`
(before: `before-trip-small.png`) and Results with `-IterPanel results -IterFindQuery "viewpoints near Canyonlands"` (before:
`before-results-small.png`), the tree at ec0f0f88.
- *Trip, before:* five red circles "7", "3", "2", "3", "2" that are numbers and counts alike, a dotted stub standing in empty map
  above the west "2" and another beside the "3" by Moab, and the Apple Maps mark 18.7 pt above the sheet.
- *Trip, after* (`after-trip-small.png`, the tree at 44aaebe9, before the capsule-width fix): capsules "1 🛏" (lodging and stop 1) and "4, 6…" with
  a bed, and a plain stop "3"; every leg runs into a picture and none stands in empty map; the trip is framed wider than before, to
  keep each picture inside the area with 8 pt (the whole trip with Salt Lake City in view). The second capsule is cut to "4, 6…":
  the capsule was capped at 84 wide and truncated its text, found in this shot and fixed in 1fc5e71e (never truncates, up to 120),
  which the Simulator has not seen. The mark is where it was (F5 not applied).
- *Results, before:* the "2" cluster is cut in half by the left edge, and the camera did not move.
- *Results, after:* not taken (the session ended first).

## Not verified: needs a logged-in Mac

The Mac's console session ended at 11:17 PST on 20 December: `last console` shows it, `/dev/console` belongs to root, and
`xcrun simctl` answers "Unable to lookup com.apple.CoreSimulatorService in the bootstrap". Nothing below needs more than a login;
nothing needs the real app. In order, from `~/Developer/Active/Iter-wt-c1` on branch `redesign-mapperf`:

1. `ITER_IOS_RUNTIME="iOS 26.5" scripts/test-ios-package.sh IterMapTests` and `scripts/test-ios-package.sh IterMapTests` (iOS 27.2):
   the whole `IterMapTests` target on both runtimes (Swift Testing runs the whole target). The new tests are in it.
2. `ITER_IOS_RUNTIME="iOS 26.5" scripts/test-ios-package.sh IterFeaturesTests` and `scripts/test-ios-package.sh IterFeaturesTests`:
   the Map tests (`MapSessionTests`, `MapSessionFramingTests`, `ModelLayersTests`) on both runtimes; the whole target runs.
3. The mark on iOS 27.2 and on the iPad, one command each, then the ink and the gap from the screenshot (the figures are the
   `directionalLayoutMargins.bottom` the probe prints, the ink's height above the bottom, and the difference):
   `ITER_SHOT_RUNTIME="iOS 27.2" scripts/shot-ios.sh --wait-for "mark map bounds" --settle 6 iphone light /tmp/mark-272.png -IterMapProbe YES -IterMapProbeMark YES -IterMapProbeSample NO -IterMapProbeRoute NO -IterMapProbeControls NO -IterMapCamera 38.57,-109.55,0.5`
   and the same with `ipad dark` for the iPad (kind `ipad`, its own runtime, 26.5), then
   `python3 -I docs/redesign/map-perf/ink.py /tmp/mark-272.png 3 94` (the scale and the sheet stand-in's top, 94, as on the iPhone; on the
   iPad read the scale from the screenshot's width over the logged `bounds`). The iPhone 26.5 figures to compare are 104 and 112.0.
   If the three padding figures agree within 1 pt a constant is defensible; if they do not, the run-time reading is needed first.
4. The "after" shots, the final build (the trip, then Results), each opened and compared with the "before" pictures above:
   `ITER_SHOT_RUNTIME="iOS 26.5" scripts/shot-ios.sh iphone light build/mapperf/shots2/after-trip-small.png -IterNow 2026-12-07T18:20:00-07:00 -IterLocation 38.5733,-109.5498 -IterSeedTrip YES -IterShell new -IterPanel trip -IterSheetDetent small`
   `ITER_SHOT_RUNTIME="iOS 26.5" scripts/shot-ios.sh --no-build iphone light build/mapperf/shots2/after-results-small.png -IterNow 2026-12-07T18:20:00-07:00 -IterLocation 38.5733,-109.5498 -IterShell new -IterPanel results -IterFindQuery "viewpoints near Canyonlands" -IterSheetDetent small`
   (`scripts/shot-ios.sh` shares one simulator per runtime with the iOS shell worker; run it when that worker is not.) What to look
   for: capsules that name stops and are never cut; no leg ending in empty map; Results framed with the pair of results inside the
   area; the trip's stops' pictures 8 pt or more from the edges.
5. The Mac, once the screen is unlocked and the machine idle: the overlap counts and the gate that were already waiting
   (`scripts/bench-pins.sh --gate`, `scripts/bench-pins.sh --probe -n 3 0` with `-IterMapProbeBare mapkit|iter|swiftui`, the live Mac
   P7 dump: `build/mapperf/p7.sh mac` is in a worker's scratch, the five cameras are in "Leg labels") and
   `scripts/bench-pins.sh --ios --gate` on both runtimes.

**A separate finding: `IterMapTests` cannot run whole on this Mac now, and it is not this branch's change.** Since the console session
ended, a whole-target run of `IterMapTests` dies with SIGTRAP: `MKAnnotationManager dequeueReusableAnnotationRepresentationWithIdentifier:` makes
an `MKMarkerAnnotationView`, whose `-[NSView setFrameSize:]` fails AppKit's geometry validation (`_NSViewValidateGeometry`), on a map that a
finished test left behind, when a later test lets the run loop turn. **The untouched tree (`ec0f0f88`, checked in a scratch worktree) dies
the same way**, so it is the session, not the change. Run one process per suite, 20 of the 23 suites pass that way (summary lines in the
report; `MacHostTests` too), and three older suites (`MapControllerTests`, `MapDebugHandleTests`, `MapPerformanceTests`) still crash for
12 of their 33 tests even one test at a time: the tests that put annotations on a map and finish, which in a logged-in session are
fine (the whole target was 182 green on the Mac, iOS 27.2 and iOS 26.5 before). My own host tests end with `MapController.tearDown()`
(empty the map), which is enough for them. The command to confirm, on a logged-in Mac: `swift test -j 2 --filter IterMapTests`.

What each fix has and lacks: **F1, F2, F3, F6 and rule 6 have package tests on macOS (the real `MKMapView`, no window, the map's own
projection) and lack iOS runs of the same tests and the Simulator pictures; F5 has one measurement and no fix.** The macOS tests do not
show MapKit's own layout of the views (a test process does not move a view for a later camera), which is the picture's job.

## Open, and not done

- **The gate on a quiet machine.** Not measured (status at the top). Run `scripts/bench-pins.sh --gate`, `--ios --gate` and
  `ITER_IOS_RUNTIME="iOS 26.5" scripts/bench-pins.sh --ios --gate` with nothing else compiling or running a simulator and the Mac
  session unlocked; each prints its load and says DISTURBED if it was above 8. Two of the Simulator gates aborted on a row ("the
  app was not ready after 300 s", at load 200 to 300: a simulator that cannot start in time), and the sets that did complete are in
  "The gate on 27.3 and on the Simulators".
- **Lead 3**, below: the experiment that decides it (`-IterMapProbeBare`) is built and waits for an unlocked Mac.
- **Saved places can pack a phone's screen so that results cannot stand alone.** Results and saved places keep clear of each other,
  so where saved places fill the screen the results have nowhere to be a group, and a place that cannot start a group joins the
  nearest group of its family, wherever that is. Measured in a test with 2,000 mixed pins (about 330 saved places and own spots, one in
  six, far denser than a library) on a 466 x 678 pt view: at span 0.5 degrees the 1,680 results are 4 clusters beside 75 saved
  groups; at 0.37, 16 clusters; at 0.25, 38 groups holding 1,267 of them (the rest are in groups drawn off the screen). With results
  alone, or with a few dozen saved places, the groups are as many as the screen holds (the gate's runs, the Mac dumps above). MapKit's
  own clustering hid a result that collided with a saved pin; this keeps every result in a cluster that counts it. It is a design
  question (hide under the saved pin, collapse as now, or let them overlap), not decided here.
- **A result or saved place that would cover a direction mark or the selected pin joins the nearest group of its family**, wherever
  that is. A leg label no longer does that to anything: the label moves instead ("Leg labels").
- **Leg direction marks** are `.high` and MapKit hides one that is within about 14 pt of a `.required` view, as it did before the
  clusterer (the label beside it, and now a label that has slid along its leg leaves the mark showing). Results and saved places keep
  clear of a mark's box but not of that 14 pt, so one handed over close to a mark can hide it; not seen in the captures, not measured.
- **The horizon.** At 75 degrees of pitch the strip of ground near the horizon cannot be kept clear by any scale ("Tilted and turned
  maps"): at most one touching pair in view in the tests. Every pitch up to 70 holds.
- **A turned or tilted map clusters more than it needs to** (pictures as circles of their corners). A per-axis answer (`kx`, `ky`
  in the level key) would be tighter and would regroup the map every few degrees of turn; not built.
- **The tilted map was tested, not looked at**: the probe has no pitch switch, and the Mac screen was locked after the change.
- **What DESIGN.md should say** (the owner's spec, not mine to edit; the next correction):
  - 3.2, the cluster rows' last column: "made by MapKit" becomes "made by the model-side clusterer (3.3)".
  - 3.2, the Leg label row: add "sits at the middle of its leg; where that is covered, at the nearest clear point along the leg, else
    beside it. Never dropped".
  - 3.3 point 1: "The model-side clusterer (`PinClusterer`, `IterMap/Core`) groups the places of one family whose pictures would collide
    at the most zoomed-out scale of the zoom bucket (a quarter of a zoom level) and hands MapKit at most 250 finished annotations
    near the camera. MapKit clusters nothing: no view has a `clusteringIdentifier`. Different families never merge."
  - 3.3 point 2: "The selected annotation is never in a group, is `.required` with `zPriority = .max`, and no group or label is drawn over it."
  - 3.3 point 5: "Groups depend on the zoom bucket, and on whether the map is turned or tilted, never on the viewport: nothing regroups while
    the map slides, turns or stays in its bucket. Iter adds no animation of its own."
  - 3.3 point 6: "Proven at 2,000 result pins by budgets P6 to P8 (section 10)", the rest struck: the clusterer is the design, in the layer
    and not in `IterFeatures`.
  - Section 10, P7's test column: "a package test puts each annotation where the map's own projection puts its coordinate and
    finds overlaps (in a test process MapKit does not move a view for a later camera), and the probe's dump reads the live frames".
  - **F1**, 3.2, the table. Replace the row "Saved or stop cluster" by two: "**Saved cluster** | circle 32 | the saved place's style
    with the count | tap zooms | made by the model-side clusterer" and "**Stop cluster** (active day and other days) | capsule 32 high |
    the stop's style (the same fill, `footnote` bold white), naming the stops in it and never how many: consecutive numbers as a range
    ("3–5", en dash), otherwise listed ("2, 7"), at most three numbers, then the first two and "+N" ("2, 5 +2"); a member with no
    number (the lodging, the start place) adds its symbol once after the numbers, and a cluster of only such members is that symbol
    alone | tap zooms; VoiceOver "Stops 3 to 5", "Stops 2 and 7" | made by the model-side clusterer". The Result cluster row's
    last column: "made by the model-side clusterer". The reason, for 3.3: a count on a stop cluster reads as a stop's number.
  - **F2**, 3.3, a new point 7: "No drawn leg ends in empty map. At every zoom each end of a drawn leg lies under the picture of a
    stop or of a stop cluster. A leg whose end is a stop in a cluster runs to the cluster's coordinate (the cluster is drawn at its
    first member), and a leg whose two stops are in one cluster is not drawn, nor are its direction mark and its label."
  - **F3**, 3.6, after the table: "**Visible means the whole picture.** In rules 2, 3, 4, 5 and 7 a pin is visible when its whole
    picture, or the picture of the cluster that holds it, lies inside the framing area with at least 8 pt to spare: a coordinate on
    screen is not a pin on screen. Every fit (rules 6, 7, 8, 9 and 13) keeps the same room free at the edges, so the pictures end
    inside the framing area." And in 3.7 acceptance 2, "the selected pin and its name" stays as it is.
  - **F6**, 3.6, the first paragraph: "A command sent before the map has a size and the shell has said what covers it is held, and the
    latest command of each reason is sent when it has both. A shell with nothing over the map says so with zero insets."
  - **F5**, 3.7, the iPhone row, once the figures are in: "the mark's ink sits 10 pt above the sheet's lowest resting position;
    MapKit pads the mark inside its margin (8 pt on iOS 26.5, measured), so the margin is given less that padding, read from the map at
    run time". Not to be written before 27.2 and the iPad are measured and the run-time reading exists.

## The three leads the previous worker left

1. **"View reuse looks broken: four views in five are created."** Our identifiers are one per family and views are dequeued with
   the registered class; `prepareForReuse` runs. In the 27.2.1 profile every view request during the pan came from one MapKit path:
   `_updateClusterableAnnotationViews` → `annotationContainer:requestAddingClusterForAnnotationViews:` → `viewFor`, that is, new
   `MKClusterAnnotation` objects MapKit made as its clusters re-formed while the map slid. Answered by the clusterer: with MapKit's
   clustering gone a 6 s pan at 2,000 pins requests 84 to 90 views in all and creates the same number (the views on screen at the
   start, 11 hand-overs), against 2,300 created out of 2,600 to 3,100 requested before.
2. **"Without the route and area overlays, 2,000 pins got much slower."** Reproduced and narrowed with the probe switches
   (`-IterMapProbeRoute lines|stops|area`), after change 1, one run each at 2,000 pins (macOS 27.2.1):

   | Probe | Overlays | p95 ms | fps | view requests in the pan |
   |---|---|---:|---:|---:|
   | route + stops + area (default) | yes | 22.4 | 72 | 3,205 |
   | lines only (with their leg marks) | yes | 23.8 | 72 | 3,226 |
   | area only | yes | 18.3 | 87 | 2,577 |
   | stops only | **none** | 61.0 | 44 | 6,966 |
   | nothing (`NO`) | **none** | 62.4 | 44 | 6,973 |

   Any overlay, even the area polygon alone, halved MapKit's cluster churn; with none, MapKit's own clustering pass
   (`_updateClusterableAnnotationViews`) cost 132 ms/s against 22, from both the region-change and the draw path, and it hid and
   showed views with animation (9.3 ms/s against 0.6). Why an overlay changes MapKit's clustering cadence is inside MapKit and not
   visible from its public API, and it is **not explained**; what is established is that it is MapKit's clustering, because with the
   clusterer the two configurations are the same (16.7 ms, 101 and 103 fps at 2,000 pins on 27.3).
3. **"An empty new map is slower than the old one."** The owner's four words include "fast", and the new map reads p95 16.7 ms
   where the current app reads 8.3 at 0, 40, 500, 2,000 and 10,000 pins alike, on a 120 Hz display. **Not a cap. Narrowed to
   MapKit's own per-frame render work, not solved.**

   *(a) The instrument.* Both maps are panned by the same lines: `map.displayLink(target:selector:)` (`NSView.displayLink`, which
   runs at the display's rate, 120 Hz here: `NSScreen.maximumFramesPerSecond`), the interval is the difference of two
   `link.timestamp`s, the move is `setCenter(animated: false)` along the same sine (`PanBench.Driver` for the current app,
   `PanDriver` in `MapDebugHandle` for the new one; nothing is stepped or sampled by a 60 Hz source). A 60 Hz cap would read as a
   median of 16.7 ms and no frame at 8.3. Back to back in one session, 0 pins, Release, three rounds interleaved (load1 6.3 to 8.2,
   two of nine runs 0.2 over the limit of 8; the pan lines, verbatim):

   | Map | p95 ms | median ms | fps | hitches in the pan | hitch ms/s |
   |---|---:|---:|---:|---:|---:|
   | current app | 8.3, 8.3, 8.3 | 8.3 | 117.7, 117.3, 118.8 | 14, 16, 7 | 19.4, 22.2, 9.7 |
   | new map, sample trip | 16.7, 16.7, 16.7 | 8.3 | 100.9, 100.0, 101.1 | 110, 116, 111 | 159.8, 166.9, 157.6 |
   | new map, no overlay | 16.7, 16.7, 16.7 | 8.3 | 102.6, 101.0, 103.5 | 98, 110, 96 | 144.9, 158.4, 137.7 |

   The new map's 932 frame intervals in a 9 s pan (the probe's histogram, whole milliseconds): **8 ms: 792 (85 %)**, 13: 14, 16: 1, 17: 98
   (10.5 %), 19: 1, 20: 19, 21: 4, 22: 1, 25: 1, 30: 1. So 85 % of frames arrive at the display's own step; about 15 % arrive one
   step late, which puts the 95th percentile into the next 8.3 ms bucket: p95 reads 16.7 because the late share is above 5 %, a
   quantisation of the percentile, not a ceiling. It would read 8.3 below 5 % late (the old app: 1 to 2 %). The figure is
   `16.7` at every pin count because the late frames are there with no pins at all.

   *(b) The map.* Time Profiler of the new map at 0 pins (no overlay; load 6.0; 957 display frames of 8.33 ms): the main thread is
   busy 3.2 ms a frame on average, so the work is not too much for a frame, and **143 frames (14.9 %) have 6 ms or more of the
   8.33 busy**, the share that arrives late. In those frames, against the others, the extra time per frame is MapKit's: its own
   display-link callback (`ggl::DisplayLink::onTimerFired` into `md::MapEngine::renderSceneSync`) takes 4.4 ms against 1.6, the
   ECS flow (`ecs2::FlowExecutor`) 2.9 against 1.0, `runUpdatePhase` 1.5 against 0.6, the Metal encode (`EncodeRenderQueue`) 1.1
   against 0.3; our `PanDriver.tick` is 0.5 against 0.2 and our delegate callbacks are about 0.02 (`regionDidChange` 8 ms/s, the
   clusterer's camera 3 ms/s; `overlay-applies` reads 934 in a 9 s pan because the overlay input includes the region, so the
   overlays are re-applied every frame, an empty diff when there is nothing to draw and not visible in the profile). `renderSceneSync` over the whole pan is 239 ms/s against 103 for the current app, 2.3
   times, at the same camera and size. (A second profile of the same build at load 440 read 105 ms/s, so a profile under load
   does not carry this figure; the one at load 6 does.) MapKit's work is a function of what it is asked to draw, and nothing in
   our per-frame path is behind it. What it is asked is the same scene as the old app's, but the six settings tested differ
   from the old app's: with **all six off together** (explore's realistic elevation, the scale bar, the user location, rotate and
   pitch, the POI filter, the muted emphasis; a temporary launch switch, not committed) the result did not move: 102.8 fps, p95
   16.7, 142 hitches against 103.2 fps, p95 16.7, 140 hitches (load 441 and 428: not a figure to quote, but the same scene
   twice). On 27.2.1, with the controls off, 102.8 fps too. So it is not the configuration, not the controls, not the
   pins, not the overlays, not the clusterer.

   *The next experiment, built and not run:* `-IterMapProbeBare mapkit` is a bare `MKMapView` in an `NSViewRepresentable` and
   nothing of ours on it (`iter`: with the explore configuration; `swiftui`: SwiftUI's `Map`, which is what the current app
   draws), panned by `PanBench.Driver`, the driver the current app is panned by. `mapkit` at 117 fps would put the cost in what the
   layer adds (the delegate's per-frame callbacks are the first thing to switch off); `mapkit` at 100 fps would put it in hosting an
   `MKMapView` in a representable here, where the current app, a working reference at 117, shows a platform limit is not the answer.
   **It could not be run:** from 09:16 the Mac session's screen was locked (`CGSSessionScreenIsLocked`), and with it locked the
   render copy's display link does not fire (the current app, a build that worked at 09:00, then printed no pan line in 120 s). Run
   `ITER_BENCH_EXTRA="-IterMapProbeBare mapkit" scripts/bench-pins.sh --probe -n 3 0` (and `iter`, `swiftui`) beside
   `scripts/bench-pins.sh -n 3 0` on an unlocked, idle Mac.

   *(c) iPhone.* `iOS/Info.plist` (not `project-ios.yml`, which points at it) has no `CADisableMinimumFrameDurationOnPhone`, and
   nothing in the shipping map layer drives motion from a display link: the only `CADisplayLink`s are the rig's pan drivers
   (`MapDebugHandle.runPanBench`, `PanBench`). The key lets an iPhone Pro run Core Animation and SwiftUI animations the app starts
   at 120 Hz instead of 60; MapKit's own rendering and the system's gestures and sheets do not need it, and the current app does not
   have it either, so it is no part of the 8.3 against 16.7 here, and the Simulator (60 Hz) cannot show it. If the shell's
   animations are to run at 120 on a Pro, add to `iOS/Info.plist`:

   ```
   <key>CADisableMinimumFrameDurationOnPhone</key>
   <true/>
   ```

   *What was changed for lead 3:* nothing in the map layer (no cause was found; the one ablation changed nothing and was removed);
   the probe has the bare modes and `bench-pins.sh` runs a saved copy of the render copy (`ITER_BENCH_APP`). The 0-pin figures
   before and after are therefore the same: current app 8.3 ms and 117 to 119 fps, new map 16.7 ms and 100 to 103 fps, at load
   6 to 8 (above table).
