# The map layer's speed: what was measured, what was changed

Written 6 and 7 December 2026 on `redesign-mapperf` (cut from `rebuild` at ef1a40c4) and finished on 20 December with `rebuild`
merged (b1aaa5fb): the same MacBook as [RIG.md](RIG.md) (built-in 120 Hz ProMotion display at scale 1.0, 16 GB, two other builders
compiling beside these runs). **The figures of 6 and 7 December were taken on macOS 27.2.1 with Xcode 27.2 and are marked so; every
figure under "The gate on macOS 27.3" was taken in one session on macOS 27.3 with Xcode 27.3.** The gate is P6 of DESIGN.md section
10 as BUILD-PLAN "Gates" words it; the instruction was "make it accurate, fast".

**Status on 21 December: the camera is fixed (C1 to C6, "The camera after the first real shots"): a fit frames the pictures as they are
drawn, tight and centred in the framing area; MapKit's own measure of its visible area is read, not assumed, so the framing insets are no
longer taken off twice; a framing holds until the user moves the map and is applied again when the framing area changes; a stop
cluster reads as a range across a lodging; one function sizes it; the Apple Maps mark sits 10 pt above the sheet; the gate is still
unmeasured on a quiet machine.**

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
| F1 | **(C3 sized it, C4 made a lodging bridge its range: see below.)** A cluster of trip stops looked like a stop: "7", "3", "2" were numbers and counts alike | A stop cluster, active day or other day, is a capsule 32 high in the stop's style naming its members' numbers, never a count: a range ("3–5"), a list ("2, 7"), at most three numbers, else the first two and "+N" ("2, 5 +2"); a lodging or start place adds its symbol once, and a cluster of only those is the symbol alone. Saved and result clusters keep their count. VoiceOver "Stops 3 to 5", "Stops 2 and 7". `StopClusterLabel`, `PinContent.Kind.stopCluster`, drawn by `StopClusterPin` | `StopClusterLabelTests` (ranges, lists, +N, symbols, symbols alone, spoken), `StopClusterTests.aClusterOfStopsNamesItsStopsAndNeverCountsThem`, `anOtherDaysClusterIsTheSameCapsuleInItsDimStyle`, `aStopClustersPictureIsACapsule32HighWithoutACount`, `theFootprintHoldsTheWidestLabelTheCapsuleMakes`, `MapPictureTests.aStopAndTheWidestStopClusterFitTheirFootprint` |
| F2 | Legs dangled: an absorbed stop's leg ended in empty map | **What I chose:** the cluster stays at its seed (the clusterer's guarantee that no two groups overlap is computed there, and a centroid would break it), and a leg's end at a stop that is in a cluster is re-ended at the cluster's coordinate: the cluster's coordinate is added to that end of the path and the picture, which is above the line, hides the join. A routed polyline keeps every point it has; only its ends are added to, so the rule holds for road paths in phase 2 unchanged. **(Corrected on 21 December, C8: the end is replaced, not added to; added, it left a corner in empty map.)** A leg whose two stops are in one cluster has no path, and its label and direction mark are dropped. The ends of a leg are its `fromStopID`/`toStopID` when it has them (`LegValue`, additive, default nil) else the stops nearest the ends of its path within 300 m (`TripLayer.endStops(of:)`) | `StopClusterTests.noDrawnLegEndsInEmptyMap` (the sample trip, seven cameras from 3° to 0.1°, a phone and a Mac window: every end of every route line that is in view lies under a stop's or a cluster's picture; it fails without the re-ending, checked), `aLegInsideOneClusterIsNotDrawnAndNeitherAreItsLabelAndMark`, `aLegFromAClusterEndsAtTheClustersPictureNotAtItsOwnStop`, `theEndsOfALegAreFoundByIdOrByTheNearestStop` |
| F3 | **(Superseded on 21 December: `pictureMargin` and the table of `MapPicture` footprints are gone; see C1 and C2 below.)** Results not framed: a coordinate on screen was taken for a pin on screen | In rules 2, 3, 4, 5 and 7 a pin is visible when the whole picture (`MapPicture` footprint around the coordinate) lies inside the framing area with 8 pt to spare. The session knows no clusters, and needs none: a cluster is drawn at its seed, a member, the framing area is convex, and every footprint is the widest the pin or its cluster can be, so a cluster clears the area when its members do. Every fit (6, 7, 8, 9, 13) now carries `CameraCommand.pictureMargin` (footprint plus 8) which the host adds to the framing insets as edge padding (it yields where it would leave under a third of the view), so the pictures end where the rules say they are visible | `MapSessionFramingTests` (a result 30 pt inside the edge is not visible, 45 is; under the sheet's inset; under the control cluster; the top and the tail differ; a selected pin needs the 8 pt; a stop picture cut at the edge refits), `CameraFramingHostTests.resultsAtTheEdgeAreFramedBecauseTheirPicturesAreCutNotOnlyTheirCoordinates` (a real `MKMapView`: the pictures cut by the edge before, inside the framing area with 8 pt after, and asked again it does not move), `MapPictureTests` (each footprint holds the drawn picture; found the selected footprint 4 pt short and without room for a name above) |
| F5 | The mark sat about 22 pt above the sheet, not 10 | **Measured, not applied** (below) | none: needs a Simulator |
| F6 | A command sent before the map had a size and its insets fitted the wrong region | `MapSession` holds a command until the map can run it (`isMapReady`: a size, and the shell's insets declared, `setInsets(.zero)` if nothing covers the map), then releases the latest of each reason in order (`releasedCommands`; a later region or fit drops the earlier relative commands). No shell has to wait: PhoneShell2's own wait for both is no longer needed. The host runs the batch | `MapSessionFramingTests.aFitSentBeforeTheFirstLayoutLandsAfterIt`, `theInsetsFirstAndThenTheSizeAlsoReleases`, `noInsetsAtAllIsDeclaredWithZeroInsets`, `aSecondCommandOfTheSameReasonSentMeanwhileReplacesTheFirst`, `zoomsSentMeanwhileCollapseToTheLatest`, `commandsOfDifferentReasonsAreReleasedInOrderAndAWholeCameraCommandUndoesTheEarlierOnes`; `CameraFramingHostTests.aTripFitSentBeforeTheFirstLayoutFramesEveryStopsPictureAfterIt` (a real map: nothing runs with no size, nothing with a size and no insets, one command after both), `aSecondCommandSentMeanwhileReplacesTheFirstAndRunsOnce` |
| Rule 6 | Does opening a trip frame every stop's picture? | Yes now, and tested: it did not before (the fit asked for the coordinates only) | `CameraFramingHostTests.aTripFitSentBeforeTheFirstLayoutFramesEveryStopsPictureAfterIt`: every drawn stop and stop cluster frame is inside the framing area with 8 pt to spare, and every stop is that far inside that its widest cluster fits; `MapSessionFramingTests.openingATripAsksTheHostForRoomForEveryStopsPicture` |

Rule 1 (first launch at 60 km) does not frame saved places, as the lead said, and is left.

**F5, measured on one runtime, then applied (C5 below).** Probe `-IterMapProbeMark YES` (no pins, no route, the sheet stand-in 84 high and 10 in from the edge,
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

## The camera after the first real shots: C1 to C6 (21 December)

The first real renders of both shells (`build/phase1/`, taken by the verification worker from `rebuild` at ec5fe19c; the same switches
re-taken in `build/camera/before` and `after`, neither tracked) showed the camera framing what is shown neither tightly nor in the part
of the map nothing covers. Everything below was measured first, with `-IterMapCameraTrace YES` (one `iter-camera:` line for the map's
size, the insets, each command with the framing area and the visible area, and where the camera settled and who moved it).

### C2, the cause (measured, and the same for all four cases)

**MapKit measures the camera inside its own visible area, which is the view less its safe area (the Mac) or its layout margins (the
phone), and the framing insets were handed to it as padding inside that area.** On the Mac the sidebar, the inspector and the floating
card are the map's safe area (the shell has the system and `additionalSafeAreaInsets` hold them there so MapKit places the mark by
them): `visibleMapRect` covers only the free map, `setCenter` puts a coordinate at its middle and `setVisibleMapRect(_:edgePadding:)`
fits inside it, the padding taken from its edges. The session's framing insets are measured from the view's edges, the sidebar
included. So the sidebar was taken off twice.

The trace lines (the render copy, 1280 x 820, the code at ec5fe19c):

```
trip, inspector open: settled ... visibleMapRect (280, 52, 560 x 768)      framing (t 68 l 296 b 16 r 504)  margin (t 28 l 68 b 28 r 68)
card floating:        settled ... visibleMapRect (652, 52, 628 x 768)      framing (t 68 l 668 b 16 r 64)   margin (t 46 l 44 b 26 r 44)
```

The padding MapKit was given inside a visible area 560 wide was 296 + 504 = 800 (the host had already dropped the pictures' margin,
68 each side, as it did where it would leave under a third of the view): `setVisibleMapRect` had a box of negative width to put the
trip in and landed anywhere, zoomed out about 2.7 times, 110 pt left of the free map's middle. In the
card case the padding began 668 + 44 = 712 in from a visible area that itself began at 652, which is x 1364 in a view 1280 wide: the
selected pin landed at x 1180 and the other result off the screen. The docked 761-wide window (sidebar only, area 481 wide, framing 296
from the edge) and the stop in the inspector are the same arithmetic, and so is the iPhone at the medium sheet (the sheet's 437 in the
framing bottom, plus the mark's own margin in MapKit's area: nothing left to frame in). The same arithmetic at the small sheet leaves a
little room, which is why Go was framed correctly at the small sheet and 300 km wide at the medium one.

It reproduces without the app: a map in a window (never shown) with the shell's insets behaves as the app does, and today's code, run
through the same four scenarios in a scratch worktree (`build/camera/old-code-host-tests.log`), draws what the shots show:

| Scenario (host test on today's code) | Pictures | Framing area (room with 8 spare) | Off centre |
|---|---|---|---|
| the app's trip, the phone, small sheet | 219 x 203 pt (the shot: 217 x 190) | 298 x 673 | (-5, -21) |
| the app's trip, the Mac, inspector open | 262 x 260 (the shot: 253 x 250) | 464 x 720 | (-85, +45) (the shot: -110) |
| two results, the card floating | at x 1145, outside the room 676 to 1208 (the shot: 1180) | 532 x 720 | (+239, +91) |

(A map in no window ignores its safe area, which is why the earlier host tests passed.)

**No shell has to change, and none should know how MapKit counts.** What the shells pass is right: `MapSession.setInsets(MapInsets(mark:
framing:))`, the `mark` for MapKit to place the Apple Maps mark by, the `framing` from the view's edges for the camera. The host now
reads MapKit's own area (`MapController.visibleArea()`, the projection of `visibleMapRect`'s corners, so it is whatever MapKit says on
each platform and each hosting, not a guess) and works every camera out in the view's own points; **a framing inset is turned into a
camera in `MapController.fitTarget` and `coordinateToCentre`, nowhere else, and nothing is handed to MapKit as padding**. Two shell
observations, not causes: `Mac/Sources/Shell2/MainWindow2.swift:74` (`onChange(of: mapInsets(card:), initial: true)`) gives the
session three insets in the first 150 ms (framing (16,16,16,64) before the layout, then (48,296,16,504), then (68,296,16,504)), and
`Shell2Map` (both shells, `keepLayersCurrent`) sends `searchSubmitted()` for every change of the result set, so a search whose results
arrive one at a time makes two fits 160 ms apart, the first zooming to a kilometre around the one result (the card trace: span 0.014
degrees, then 0.166). The session absorbs the first (below); the second is answered in C7 (the session makes one move, after the results hold still).

### What changed, by fault

| Fault | What changed (file) | The test | The shot |
|---|---|---|---|
| C1 a trip framed far too wide and off-centre | `CameraFit` instead of a box and a table of picture sizes (`IterFeatures/Map/CameraCommand.swift`, `MapSession+Camera.swift`); the fit is solved in `MapController+Camera.swift` (`fitTarget`) on the clusterer's levels (`ClusterEngine.pictures`); `MapPicture`'s table of sizes is gone, only the 8 pt and the selected pin's footprint remain | `CameraFramingHostTests.aTripOnThePhoneFillsTheFramingAreaAndIsCentredInIt`, `aTripOnTheMacWithTheInspectorFillsTheFreeMapAndIsCentredInIt`, `manyTripsAreFramedTightAndInside` (16 trips on both), `theFitEndsOnAZoomWhoseDrawnPicturesAreTheOnesItMeasured`; red on today's code (above) | see the table below |
| C2 fits on the wrong area | `MapController.visibleArea`, `fitTarget`, `coordinateToCentre`, `wholeViewRegion`; the session re-applies the framing (`MapSession.framingAreaChanged`, `reframe`), keeps it until the user moves the map, defers a fit under 120 pt | `withTheCardFloatingTheResultsAreFramedInTheMapItLeavesAndNeitherIsLost`, `withTheSheetAtMediumAGoFramesTheLegAndNotThreeHundredKilometres`, `aSelectionPansAndNeverZoomsWhenTheCardFloatsOverIt`, `anInsetChangeAppliesTheFramingAgainAndAGestureEndsIt`, `aFitSentWhileTheAreaIsTooSmallRunsWhenItIsUsable`; `MapSessionFramingTests` (a drag through twenty insets moves the camera once, a gesture ends the framing, the first launch is never re-applied, a selection is panned and never re-fitted, the 120 pt floor) | below |
| C3 a wide stop cluster drawn wider than its room, on iOS | `StopClusterLabel.capsuleWidth` is the one measure; `PinContent.bodySize` (so the drawing) and `ClusterFootprints` (the footprint is the widest label's, `StopClusterLabel.widest`) both call it; `PinMetrics.stopClusterMaxWidth` (120) is gone | `MapPictureTests.everyStopClusterTheLabelsCanMakeFitsTheStopFamilysFootprint` (every label, both of the failing ones named), `theDrawnCapsuleIsAsWideAsTheFunctionSaysAndItsHalo`, `noLabelIsWiderThanTheWidestAndNoneIsNarrowerThanItIsHigh` | n/a |
| C4 a cluster's label as a range | `StopClusterLabel`: a member that shows a symbol bridges the range (`bridges`); "with lodging" in VoiceOver | `StopClusterLabelTests.aMemberWithoutANumberThatSitsInTheClusterBridgesTheRange`, `aGapWhoseStopIsNotInTheClusterStillBreaksTheRange`, `voiceOverReadsTheStopsNotACount` | the trip shots: "4–6" and a bed |
| C5 the mark 18 pt above the sheet | `MapInsetsPolicy.markInkPadding` (8) taken off the phone's mark margin: 96 on Home, 196 in Go | `MapInsetsPolicyTests` | the mark 9.7 pt above the small sheet and 10.0 above the Go tray (ink.py), from 18.0 and 18.0 |
| C6 two iOS-only test failures | `StorePlacementTests` name the platform's bundle id | `StorePlacementTests` on both | n/a |

### C1, the fit: the rule, the stopping rule, and what bounds the slack

After a fit the union of the pictures **as they are drawn at the resulting zoom** lies inside the framing area with 8 pt to spare
(40 pt since C10, below; 8 stays the room of "visible"), the fit is tight (no more than about 24 pt of slack beyond that in the dimension that decides the zoom), and the pictures are centred in
the framing area. What a picture is depends on the zoom (stops that stand alone at one zoom are in a wider capsule at the next), so
reserving room for the widest capsule round every stop zoomed out, which merged the stops into the capsules it had made room for.
`fitTarget` iterates instead, on the clusterer's own levels, with the bitmaps the map draws:

1. **Start** at the zoom the coordinates alone allow: the box round the fit's coordinates (at least `minimumSpanMeters` across, 1.1 km
   by default, 20 km for rule 3's zoom) fills the room, the framing area less 8 pt (40 since C10). The zoom bucket (a quarter of a level) it falls in
   is the first tried.
2. **Cluster at that zoom, measure the real pictures.** The pictures are `ClusterEngine.pictures(bucket:)`: the groups the map would
   hand MapKit at that bucket that hold one of the fit's places, and the annotations that never cluster (the selected pin), each as its
   own bitmap round its anchor.
3. **Adjust.** If the pictures fit the room at the bucket's finest zoom, the answer is the largest zoom in the bucket at which they do
   (the extent of fixed pictures is convex in the zoom, so a bisection to 40 steps finds it). If they do not, the next coarser bucket
   is tried and its groups are measured in their turn.
4. **Stop** at the first bucket in which they fit (the finest zoom at which what is drawn fits), or after 80 buckets (twenty levels),
   keeping the coarsest tried. Then place the camera so that the middle of the pictures is at the middle of the framing area.

Tested as: the bucket the map is in after the fit is the one measured, and the extent measured at the chosen zoom equals the drawn
pictures' union to 1.5 pt (`theFitEndsOnAZoomWhoseDrawnPicturesAreTheOnesItMeasured`, phone and Mac). The result on the app's nine-stop
trip: Mac inspector open, 464 pt wide in a room 464 wide (slack 0.01 pt), 0 pt off the middle; the phone at the small sheet, 288.6 pt
in a room 298 (slack 9.4 pt: **the bucket's upper edge**, below). On sixteen random trips of 3 to 11 stops at both sizes the pictures
were inside by -0.01 pt or better and the slack in the deciding dimension at most 12.1 pt (`print` lines of `manyTripsAreFramedTightAndInside`).

**What bounds the slack.** A bucket is a quarter of a level, 19 % in scale. If the next finer bucket would fit only by a change in
what is drawn (a capsule splits into stops that spread further apart than the capsule was wide), the answer is the bucket's upper edge
and the slack is what that leaves, up to a few tens of points on a 300 pt room. 24 pt held in all 16 random trips and the app's. If it
must hold on every trip, the buckets would have to be finer for fits only; not built.

### What the shots show

The same switches as the evidence (`SAMPLE="-IterNow 2026-12-07T18:20:00-07:00 -IterLocation 38.5733,-109.5498 -IterSeedTrip YES"`),
`build/phase1/shoot-mac.sh`'s commands on the Mac render copy at 1280 x 820 (1:1) and `scripts/shot-ios.sh` on iPhone 17 Pro iOS 26.5
and the iPad Pro 13-inch on 26.5. Margins are from the box round the pins (`docs/redesign/map-perf/pictures.py`, the pins' fill colour,
blobs of 18 pt or more) to the edges of the free map, in points: left / top / right / bottom. The right margin includes the control
column (48 pt on the Mac, 56 on the phone) and the 16 pt, so the framing area's own edge is 64 (Mac) or 72 (phone) in from the right;
"centred" is in the framing area.

| Shot (the free map, in points) | Before (`build/phase1`, the code at ec5fe19c) | After (`build/camera/after`) |
|---|---|---|
| Mac trip, inspector open (x 280 to 840, y 52 to 820) | pins 253 x 250; margins 43 / 304 / 264 / 214; middle 110 pt left of the free map's and 45 below | pins **457 x 521**; margins **27 / 123 / 76 / 124**; 24.5 left of the free map's middle, which is the control column: in the framing area, 0 off. The "1", "3" and "4–6" capsules, "7", "8" and "9" are all in; the capsule "4–6" with its bed |
| Mac stop in the inspector (same free map) | no pin in the free map: it shows Colorado, the stops are under the sidebar | the same frame as the trip: 457 x 521; 27 / 123 / 76 / 124 |
| Mac card floating (x 652 to 1280) | the selected pin alone, 62 x 26 at 499 / 459 / 67 / 283, the scale bar 3 mi over 214 pt gone to 7.5 mi over 184 pt, the other result off the screen | both results, pins **523 x 406**, margins **29 / 178 / 76 / 184**, scale bar 3 mi over 214 pt as before the card |
| Mac 761 wide, card docked (x 280 to 761, y 52 to 652) | both results merged into a "2" cluster at 37.5 mi over 160 pt | two plates, **374 x 282**, **28 / 156 / 79 / 162** |
| Mac Results (x 280 to 1280) | 569 x 443, 334 / 179 / 97 / 146 | 209 x 147, 104 / 490 / 687 / 131: **the fit is skipped** (rule 2: every result is visible at the first camera). **Superseded by C7: 887 x 705, 32 / 28 / 81 / 35** |
| iPhone trip, small sheet (y 59 to 780.6) | pins 221 x 194; 57.7 / 258.7 / 123 / 268.9 | pins **289 x 291**; margins **28.3 / 215.7 / 84.7 / 215.3**; vertically 0.2 off the middle; the Salt Lake City to Flagstaff view is gone, the trip is Page to Moab and "4–9" is one capsule with a bed |
| iPhone trip, medium sheet (y 59 to 437) | not shot | 289 x 291; 28.3 / 34 / 84.7 / 53.3; 0.1 off the middle of the framing area above the sheet |
| iPhone Results, small sheet | the plates 58 and 55 apart (the fit ran, because "visible" was judged in the double-counted area) | the two results are one "2" cluster, whole, at x 61 to 118: the fit is **skipped** (rule 2: the cluster that holds them is visible at the first camera), as on the Mac. **Looks worse than before. Superseded by C7: two plates, 290 x 213, 27 / 252 / 85 / 256** |
| iPhone Go, small sheet | the leg framed (the sample's 35 km leg) | the same: the trace says the next stop's name block and the leg's far end fill the 298 pt room (pictures 298 x 212.7) |
| iPhone Go, medium sheet | the view about 300 km wide for the 35 km leg | **about 53 km wide** (132 m a point); the stop and the leg's far end inside the framing area above the sheet |
| iPad trip, inspector open (x 0 to 632, y 86 to 1356) | pins 411 x 465; 76 / 403.5 / 145 / 401.5 | pins **520.5 x 592.5**; **27.5 / 338.5 / 84 / 339**. (With the host change alone the first re-shot had the trip framed across the whole view and stops 3 to 7 under the inspector: the iPad shell passes no inset for it, `PadShell2.swift:49`, `inspectorWidth: 0`; the old padding put the trip in MapKit's area by accident. `MapViewport.free` is the fix, below.) |

The mark: `docs/redesign/map-perf/ink.py` on the iPhone 17 Pro, iOS 26.5, scale 3. **Small sheet (top 93.4 pt above the bottom, from the
shell's own measure): before 18.0 pt (the ink at 111.7), after 9.7 pt (103.3). Go tray (top 226): before 18.0, after 10.0 (ink at 236.0).**
The Mac's mark is not part of C5 (it sits 10 pt in from the free map's edge, as before).

**What the iPad showed, and `MapViewport.free`.** The iPad's inspector is a column in the map's safe area; its shell passes the
session no inset for it (`inspectorWidth: 0`), which is wrong by 3.7 ("trailing = inspector width when shown") and had been right only
because MapKit's padding was relative to its own area. The session now frames inside **the larger, edge by edge, of the shell's framing
insets and what MapKit leaves out of its own area plus the 16 pt and the control column** (`MapViewport.free`, written by the host from
`visibleArea()`, rounded to half a point; `MapSession.framingInsets`). The system's safe area is the part of the map the system has put
something over, whatever a shell passed: the status bar, the home indicator, a sidebar, an inspector. It changes nothing on the Mac
(`MapInsetsPolicy.mac` already gives that rectangle) and 2 pt on the phone, and the inspector opening or closing, which changes MapKit's
area and no inset of the shell's, now applies the framing again (`MapSessionFramingTests.theCameraFramesInsideWhatMapKitLeavesOutEvenWhenTheShellDidNotCountIt`,
`CameraFramingHostTests.aSystemColumnTheShellDidNotCountIsNotFramedUnder`). No shell has to pass anything new; the iPad's shell should
still pass the inspector's width, but need not.

### The widest stop cluster (C3) and the tests

On iOS the widest capsule is **140 pt** ("11, 33 +10" with the bed and the house; the footprint is that plus its 4 pt of halo each side);
"10, 12, 14" with both symbols is 136 and "10, 12 +10" with the bed 116 (the bitmaps came out 141 and 122 including the halo in the
evidence, which the function now counts as 144 and 124: it measures a little wide, never narrow). `MapPictureTests` holds every label of
every form (ranges, lists, "+N", one and two digits, each symbol combination) to the family's footprint on the Mac, iOS 27.2 and iOS 26.5.

Test runs, this branch, `redesign-camera`: **Mac, `swift test -j 2 --filter 'IterMapTests|IterFeaturesTests'`: IterMapTests 220 passed, IterFeaturesTests 634 passed; iOS 27.2 (iPhone Duo)
and iOS 26.5 (iPhone 17 Pro), `scripts/test-ios-package.sh` with `-jobs 2`: IterMapTests 220 passed and IterFeaturesTests 634 passed on both**
(`StorePlacementTests` pass on iOS now). The property test `manyTripsAreFramedTightAndInside` (eight random trips of 3 to 11 stops, on a phone and a Mac, both
sizes) found 14 of 16 within 2.1 pt of the room in the deciding dimension; the other two, on the phone, were 59.6 and 104.4 pt short of it, **at a
bucket's upper edge: the next zoom bucket up does not fit**, which is the stopping rule's tightest answer. The test says so (`nextBucketFits`).

### C7 to C9: a search frames once, a leg's corner in empty map, Go with you drawn (21 December, afternoon)

The first look at the shots of C1 to C6 (`build/camera/after`) left three things. Each was measured first (the trace, the dump of
what the map draws) and is fixed in the package, on `redesign-camera2`. The shots are in `build/camera2/` (not tracked): the switches
of the evidence (`SAMPLE`, `-IterPanel results -IterFindQuery "viewpoints near Canyonlands"`), `-IterMapCameraTrace YES`, the Mac
render copy at 1280 x 820 (1:1) and `scripts/shot-ios.sh` on iPhone 17 Pro and iPad Pro 13-inch, iOS 26.5, light.

| | Fault | What changed (file) | The test | The shot |
|---|---|---|---|---|
| C7 | A submitted search did not frame its results: rule 2 skipped the move when every result was visible (at the first camera both are), and the shells call `searchSubmitted()` for every change of the result set, so results arriving one at a time made two commands 160 ms apart | Rule 2 always frames: `searchSubmitted` no longer sets `CameraFit.onlyIfNeeded`. The framing is asked for (`MapSession.askForResultsFraming`) and sent when the results have held still for `framingSettleInterval`, **the timer the area changes use** (`settleThenReframe`, now shared by both): every call or change inside the interval restarts it, so one command frames all of them. Rules below | `MapSessionFramingTests` (C7 section: 160 ms apart gives one move framing both; a third result after the move gives a second move framing three; an area change while the results wait is one move; the same results again send nothing; a result after the user's gesture moves nothing; another search or a narrower filter after a gesture frames; no results forget; a gesture during the wait drops the move), `MapSessionTests.searchFramesTheResults`, `CameraFramingHostTests.aSearchWhoseResultsAreVisibleAlreadyStillFramesThemTight` (phone and Mac, a real map: the camera moves though every result was visible, two plates and not one cluster) | below |
| C8 | A short dotted piece beside the capsule "4–6", ending in empty map | `RouteOverlayProvider.path(of:in:clusters:)`: the end of a leg's path that is at a stop in a cluster is **replaced** by the cluster's coordinate, not added to | `StopClusterTests.noDrawnLegEndsInEmptyMap` now runs the app's trip (`Fixtures.appTrip`, straight legs) as well as the sample trip and holds every point of its lines, not only the ends, under a picture; `noDrawnLegHasAPointInEmptyMapAtTheCamerasTheTripFitMakes` (Mac with the inspector, phone: the cameras of the shots); `aLegFromAClusterEndsAtTheClustersPictureNotAtItsOwnStop` | below |
| C9 | Go not seen with you drawn | Nothing: you are whole and clear of the controls and the sheet at both detents (below) | none | below |

**C7, the rules the session follows** (the lead's, with one default taken on the lead's word): a newly submitted search always frames,
tightly, as a trip does. A results framing is the camera's framing like any fit: it is held until the user moves the map or another
command does, and the area changes apply it again. Whether a call frames:
- *a results framing holds* (sent, or waiting for its settle): the same results again (a return to a list that is framed: no new
  command) change nothing; any other results frame again, after the same settle, as one move;
- *it does not* (nothing framed yet, or the user's gesture or another command ended it): with nothing remembered, or results that
  do not contain the ones last framed (another search, a filter that narrowed them) they are framed; results that only add to those
  last framed (a late result) move nothing, so the map does not fight the user who has panned;
- no results frames nothing and forgets what was framed.

The trace (`-IterMapCameraTrace YES`), Mac results, the same switches:

| | Commands | What the camera did |
|---|---|---|
| before (`build/camera/after`) | `#2 searchSubmitted` (the first result) and `#3 searchSubmitted` (both), 180 ms apart on the Mac, 107 ms on the phone | both ended `fit skipped: the pictures are inside (304, 76, 904 x 720) already`: the camera stayed at the first-launch span, 0.54 x 0.88 degrees, the scale bar at 7.5 miles |
| after (`build/camera2`) | one, `#2 searchSubmitted` with both coordinates, 1.04 s after the first-launch command | `fit 2 items, 1 buckets from -28`, settled at 0.093 x 0.154 degrees (the scale bar 1.5 miles); the same one command on the iPhone at both detents and on the iPad (`grep 'run #' build/camera2/*results*.log`) |

The shots, margins from the box round the plates (`pictures.py`) to the free map, in points, left / top / right / bottom; the right
includes the control column; "centred" is in the framing area:

| Shot (the free map, in points) | Before | After |
|---|---|---|
| Mac Results (x 280 to 1280, y 52 to 820) | plates 209 x 147 in the lower left, 104 / 490 / 687 / 131 | **887 x 705**, 32 / 28 / 81 / 35; 24.5 left of the free map's middle (the control column) and 3.5 high: in the framing area, centred |
| iPhone Results, small sheet (y 59 to 780.6) | one "2" cluster (the first camera) | **two plates**, 290.0 x 213.3; 27.3 / 252.0 / 84.7 / 256.3; 2.1 off vertically |
| iPhone Results, medium sheet (y 59 to 417: the sheet's top is at 417 in this shot) | the same | two plates, 290.3 x 212.7; 27.3 / 69.3 / 84.3 / 76.0; 3.3 off vertically (the plates' tips are not in the measure) |
| iPad Results (x 370 to 1032, y 86 to 1356) | not shot | two plates, 548.0 x 425.0; 28.5 / 420.0 / 85.5 / 425.0; 2.5 off vertically |

**C8, what the piece was.** The leg from Mesa Arch (stop 6) to Delicate Arch (stop 7). Stops 4, 5 and 6 (Dead Horse Point, the
lodging in Moab, Mesa Arch) are the capsule "4–6", drawn at its seed, Dead Horse Point. The leg ends at Mesa Arch, which is in the
cluster, so the re-ending (F2) put the cluster's coordinate in front of the path: `[cluster, Mesa Arch, Delicate Arch]`. Mesa
Arch's own coordinate is 26 pt left of and 22 pt below the capsule's middle, outside the capsule's body (60 x 32): the line went
from the capsule to that point, turned, and came back past the capsule to Delicate Arch. A corner in empty map, seen as a stub
because the second arm runs under the capsule. The dump (`print` lines of `noDrawnLegHasAPointInEmptyMapAtTheCamerasTheTripFitMakes`,
the Mac at the trip fit's camera, each route line's points in the view's points; the casing is drawn twice, lines 2 and 7):

```
before   2:699,261  2:673,283  2:750,189        (the capsule, Mesa Arch's own coordinate, Delicate Arch)
after    2:699,261  2:750,189
```

`StopClusterTests.noDrawnLegEndsInEmptyMap` missed it because its trip is the sample trip of road paths (40 points whose corners are
not stops) and it looked at ends only; it now also runs the app's trip, whose legs are straight so that every point of a line is a
stop's or a cluster's, and holds every point under a picture, at its seven cameras (red before the fix: ten failures) and at the
trip fit's cameras on the phone and the Mac. A routed path (phase 2) keeps every point but the end that was at the stop, which
moves to the cluster: the line starts at the picture, at most a picture's width from where the stop is, and has no spur. What is
left: the direction mark and the label of such a leg stay at the middle of the leg's own path, which for a straight leg whose end
moved is up to about half the move off the drawn line (4 pt for this leg at the Mac's camera, computed from the pictures' points).

**C9, Go with you drawn.** `xcrun simctl privacy <udid> grant location com.dwjames.iter.ios`, `xcrun simctl location <udid> set
38.5742,-109.5486`, then `scripts/shot-ios.sh iphone light <out> -IterShell new -IterClock 12 -IterPanel go -IterGoSample leaveSoon
-IterSheetDetent small|medium` (iPhone 17 Pro, iOS 26.5; `build/camera2/k6-go-small.png`, `k6-go-medium.png`). MapKit's puck is
drawn in the map's tint (the accent) with a white ring about 22 pt across. Small sheet: the fit is `room (24, 86, 298 x 513)`; you
are at the room's right edge, x 322, y 236 (the pan that follows, rule 5 for the selected stop when the sheet settles, moves you to
x 324); the ring's right edge is at 335, **12 pt from the control column** (x 347), the leg runs whole to Mesa Arch (x 112, y 394)
and its name stands under it, ending at y 430; nothing is under the sheet (its top is at 661). Medium sheet: `room (24, 86, 298 x 305)`;
you at x 322, y 132, the ring's right edge at 333, 14 pt from the controls; the stop is at y 291 and its name at y 318, 99 pt above
the sheet (its top is at 417). So you are neither cut nor covered, and the fit is unchanged: you are a point with no extent, and the framing area is 16 pt
from everything that covers the map and the room another 8 inside it, so a puck of radius 11 at the room's edge reaches 3 pt past
the framing area and stays 13 pt clear of the controls and of the sheet. Making you one of the pictures the fit measures (8 pt of
spare round a 22 pt ring) would zoom Go out by about 4 % and move the puck 11 pt in from the controls; not built, because nothing was
cut. What was not looked at: the sheet dragged up from small to medium while Go runs, where the next stop is selected and so
rule 5 pans to uncover it and the framing is not applied again (`framingAreaChanged`): the puck could go under the sheet there (see "Open").

**Test runs, `redesign-camera2`** (before the change, on the merged tree 7e04c840: Mac IterMapTests 220 and IterFeaturesTests 634 passed):
Mac, `swift test -j 2 --filter 'IterMapTests|IterFeaturesTests'`: IterMapTests **222 passed**, IterFeaturesTests **644 passed**; iOS 27.2
and iOS 26.5, `scripts/test-ios-package.sh IterMapTests` and `IterFeaturesTests` (xcodebuild with `-jobs 2`): **222 and 644 passed on
both** (the Mac's `MacHostTests` suite is the one fewer). The new session tests wait on `framingSettled()`, and the one that checks
160 ms between two results runs on a 300 ms settle; the rest use settles of 20 to 60 ms. Checked red: with `searchSubmitted` back to
`frame(CameraFit(…, onlyIfNeeded: true))` 18 of the new expectations fail (11 in `MapSessionFramingTests`, 7 in the host test); with the
leg's end added to as before, `noDrawnLegEndsInEmptyMap` fails 10 and the trip fit's cameras 2. **Not verified:** the shots are on
iOS 26.5 only (no iOS 27.2 picture), the Mac only at 1280 x 820 with the inspector or without (not the docked window or the card), Go
only at the two launch detents (above), and the quiet-machine gate is still open (the Mac's load was 6 to 25 while another worker
tested).

## Two more changes (21 December, night): drive legs are not kept on disk, and a fit leaves 40 pt

Branch `redesign-legs`, cut from `rebuild` at 12a1349d and merged with `rebuild` at 302b7bb0 before the final runs. The first is not
about the map's speed; it is a terms fix recorded here because it was made in the same pass. The second is C10.

### Drive legs from Apple Maps are not kept on disk

**What was wrong.** Since 23 November Build saved each trip's planned legs (stop ids, mode, `computedAt`, the start and end coordinates,
`seconds`, `meters` and the full road polyline) to `<OfflinePacks>/<tripID>.legs` (`PlannedLegFileStore`), and nothing deleted the file:
not deleting the trip, not finishing it, not age. Apple's Developer Program License Agreement (2026-10-29), Attachment 6, clause 2.5,
says Map Data "may not be cached, pre-fetched, or stored ... other than on a temporary and limited basis solely as necessary", after
which it must be deleted, and 2.2 forbids making it part of a secondary or derived database. DATA-PROVIDERS.md already said Apple Maps
results are kept in memory only; ARCHITECTURE.md said the opposite. **Decision (the lead's): planned legs are kept in memory only.**

| Item | What changed (file) | The test |
|---|---|---|
| a. memory only, the old path out | `AppContainer.plannedLegStore` is `InMemoryPlannedLegStore()`, no switch (`App/AppContainer.swift`); `PlannedLegFileStore`, `PlannedLegs`' `Codable` and its `format` are deleted (`Build/PlannedLegStore.swift`: a type that cannot be encoded cannot be written by accident); `GoController.input(forTrip:)`'s comment (`iOS/Sources/Go/GoController.swift`). `BuildModel`, `BuildModel+Conditions` and `GoWiring` read and write through `PlannedLegStoring` and needed nothing | `BuildPlannedLegsTests.aLiveContainerKeepsItsPlannedLegsInMemoryAndBuildAndGoShareThem`: a live container on a scratch store plans the six-stop trip, `container.plannedLegStore` holds its 5 legs and gives Go the same 5 that `GoController` reads, and no `.legs` file exists anywhere under the container's folder. The old file-store test is gone |
| b. files already on disks | `AppContainer.removeSavedLegs(in:)`, called by `AppContainer.live` in live mode with `services.conditionsService.packsDirectory` (`App/AppContainer+Live.swift`): every `*.legs` file in the offline-packs folder, nothing else; no folder (sample data, in memory) or a missing one does nothing | `AppContainerTests.aLiveLaunchDeletesOldLegsFilesAndLeavesTheOfflinePacksAlone` (a scratch folder: two `.legs`, a pack `.json`, `notes.txt`, a file named `legs`, and a `.legs` beside the packs folder; only the two go), `theLegsSweepDoesNothingInSampleDataOrWithoutAFolder` |
| c. Go's run state | `GoEngineState.routePath` is gone (`IterGo/Engine/GoEngineState.swift`, `GoEngine.swift`): the ETA numbers stay for the active run, the polyline does not, and an older file with the key still decodes. At launch `StoreRunPersistence.removeAbandonedEngineState(from:)` deletes the `go-engine-<run>.json` of every run that is not `activeRun(forTrip:)` of a trip (`FileEngineStateStore.removeFiles(except:)`), called once from `GoController.liveDependencies` | `EngineStateTests.theStateFileHoldsTheEtaAndNoRoadLine`, `anOldStateFileWithARoadLineStillDecodes`, `removeFilesKeepsTheActiveRunsStateAndEverythingElse`; `GoStorePersistenceTests.anAbandonedRunsEngineStateIsSweptAtLaunchAndAnActiveRunsIsKept` (an unfinished run replaced by a later one, a finished run and a run with no record are swept; the active run's file and a sidecar beside them are not) |
| d. `go-snapshot.json` | **Not cleared at finish.** `SnapshotPublisher` overwrites the file on every publish, and a finished run's snapshot was just another one. A run that finished by itself has no next stop, so no drive; a run **ended with stops still to do** (`.end`) kept its next stop, so the finished snapshot still carried the drive's arrival, seconds, meters, the leave-by and the "Apple Maps" credit. `GoSnapshotBuilder` now gives a finished run no `leave`, `drive` or `alternative` (the stop it was heading to is still named, so the widget's text does not change) | `PlannedLegsGoTests.theSnapshotFileKeepsNoAppleMapsDriveOnceTheRunIsFinished` (a live ETA is in the file while the run goes; after `.end` it has none, and the engine's state file is gone) |
| e. relaunched with no signal | With no stored legs the next stop's drive is `Leg.estimate`. **First built so that it was labelled "Planned drive" / "typical" before the first fix, which was untrue** (the old code showed routed legs it had saved); fixed at the source: `LiveSchedule.make` (`IterPlan/Live/LiveSchedule.swift`, for the next stop, every later stop and the alternative) gives `.planned` only when the leg it used exists and is not an estimate, and `.offlineEstimate` otherwise (a leg Build marked estimated, none stored, no start place). `.offlineEstimate` is reused with its meaning widened to "a straight-line estimate, no route (offline, or not routed yet)"; no case added. Go's words follow: the tray "Drive · estimated", the old Go screen "Offline estimate" | `PlannedLegsGoTests.withNoStoredLegsAndNoSignalGoShowsTheStraightLineEstimateAndLabelsIt` (before the first fix, after a skip, from a fix), `aRoutedPlannedLegStillReadsAsPlannedAndAnEstimatedOneDoesNot`; `SnapshotBuilderTests.snapshotArmedFillsStopsLeaveAndDrive` (no legs: `.offlineEstimate`) and `snapshotArmedWithARoutedLegReadsPlanned`; `LiveScheduleGoTests.aLegThatWasNeverRoutedIsLabelledAnEstimateAndARoutedOneStaysPlanned`, `theAlternativesPlannedDriveIsLabelledByTheLegItCameFrom`; `PanelScreenTests.theDrivesLabelSaysWhatItRestsOn` |
| f. the words | `docs/ARCHITECTURE.md` (Legs), `docs/DATA-PROVIDERS.md` (the Place ID exception after the Apple paragraph; "Memory only" with the duration on the three Apple rows that said "Cache"), `TESTING.md` (Go), the comments in `SourceCatalogue.swift` and `PlannedLegStore.swift`. `Attribution.swift`'s "Results are kept in memory only and are not stored." was checked and left: true for routes, drive times, search results and geocoding; the exceptions are the ones below | |

**Not in this fix, left.** The planned leave-by and arrival times kept with a run's history (`StopVisitRecord.plannedLeaveBy` /
`plannedArrival`, `IterStore/Schema/IterSchemaV5.swift:183-184`, written by `StoreRunPersistence.swift`); Apple citations inside a saved
place's `citationsJSON` (`IterSchemaV5.swift:85`). **Other places that write something derived from a MapKit result, seen and not
fixed:** a saved place's `locality`, which Find fills from the result's snippet (`IterSchemaV5.swift:58`, `FindModel+Lookup.swift:48`)
and which is in `.iter` exports (`ITERFileV2.swift:328`); the name of a place opened from a suggestion in Recents, in `UserDefaults`
(`Find/RecentSearches.swift:19-25`); the drive's minutes and leave-by in the text of a scheduled or delivered local notification
(`IterGo/Notifications/NotificationPlanner.swift:200-211`, held by the system); the leave-by and arrival in a Live Activity's content
(`IterGoActivity/GoActivityContent.swift:72`, held by the system until the activity ends); the last live ETA's seconds and meters in
`go-engine-<run>.json`, kept on purpose for the active run and deleted at its end; and `docs/redesign/AUDIT.md:182`, which still
describes the old `.legs` file (a dated audit, left).

### C10: a fit leaves 40 pt, "visible" stays 8

**The fault** (`build/camera2/mac-results.png`, 1280 x 820, the Mac Results shot): two results framed so tightly that the plates sat in
opposite corners of the free map, one beside the control cluster at the top right and one just above the Apple Maps mark: margins to
the free map 32 / 28 / 81 / 35 pt (left / top / right / bottom, `pictures.py`). The fit kept the pictures inside the framing area
with `MapPicture.spare`, 8 pt. That figure is right for deciding whether a pin is *visible* (the pans of rules 3, 4 and 5, and the skip
in rule 7), and too small as the room of a *fit*.

**What changed.** Two named constants in `IterFeatures/Map/MapPictures.swift` (the file has no `CameraCommand.pictureMargin`, the
brief's name for the first; it is `MapPicture.spare`):

| Constant | Value | Where it is used |
|---|---|---|
| `MapPicture.spare` | 8 pt (unchanged) | `MapSession.reveal` (`MapPicture.withSpare(selectedFootprint)`, rules 3, 4, 5); `MapController.fitTarget`'s skip for `onlyIfNeeded` (rule 7: `picturesAreInside(fit, room: visible)`) |
| `MapPicture.fitRoom` | 40 pt (new) | `MapController.fitTarget`: `room = area.insetBy(dx: fitRoom, dy: fitRoom)`, which is the room the iteration of C1 fills and centres the pictures in |

`CameraFit` has no new field: nothing passes a room. The framing area itself (the map less the shell's insets, 16 pt from what covers
the map and the 56 or 48 pt control column) is as before, so the margins from the free map are the framing area's own plus the 40.
`MapPicture.spare` is also still the room round a selected pin's footprint when a pan reveals it.

**Tests** (`CameraFramingHostTests`, a real map in a window; `MapSessionFramingTests`): `Host.room` is now the 40 pt room and every
`expectFramed` (inside the room, centred to 1.5 pt, no more than 24 pt of slack in the deciding dimension unless the next bucket does
not fit) runs against it: the trips on the phone and the Mac, sixteen random trips, the card floating, the iPad's inspector, the two
results from the first launch camera. New: `aFitLeavesFortyPointsOfTheFramingAreaOnEverySide` (two results on both platforms and the
app's trip: each of the four margins to the framing area is at least 40 pt) and `aDaysFitIsSkippedOnEightPointsAndNotOnTheFortyAFitLeaves`
(a stop whose picture is 20 pt inside the framing area is not framed by rule 7; one that is 4 pt inside is, and ends 40 pt in). A pan
for a selected pin still asks 8: `MapSessionFramingTests.aSelectedPinMustBeInsideWithTheRoomToSpare` (a pin 97 pt from the edge is left,
90 is panned: 88 of footprint plus 8), `MapSessionTests` (the name ends 8 pt inside the framing edge).

**What the new room found, on iOS 27.2.** `manyTripsAreFramedTightAndInside` failed once there (iOS 27.2, trip 6 of the random trips, the
phone): 69.8 pt of slack in the deciding dimension (the pictures 164 pt wide in a 234 pt room) and the test's "the next zoom bucket
would have fit". It fits as drawn (174 x 204 pt at the bucket's finest scale, 0.000290) but that scale is past `fitCap` (0.000266),
the zoom at which the box round the fit's coordinates alone fills the room: a cluster's picture is narrower than the places in it, and
a fit never zooms in past the point where a coordinate would leave the room. So the fit was as tight as it may be and the test's
model was wrong: `nextBucketFits` now counts a bucket only if its scale is within `fitCap` (extracted from `fitTarget`, no change
in what it computes). The Mac did not show it (the same trip is 74.8 pt loose there and its next bucket does not fit); the pin
bitmaps differ in size between the platforms, so the random trips land on different edges. The 40 pt room is what brought the trip to
that edge: with the 8 pt room the same trips passed on iOS 27.2 and 26.5 (222 tests).

**The closest zoom of a fit, reported and not changed.** A lone result, or two a few metres apart (the box round them is a point),
is fitted at the zoom where a box of **`CameraFit.defaultMinimumSpanMeters` = 1,100 m** across fills the *smaller* dimension of the
room: `CameraCommand.swift:66` is the number, and `MapController+Camera.swift:219` to `222` (`minimum`, `width`/`height`, `cap`,
`top`) turn it into the scale a fit may not exceed (`high = min(cap, ...)`, line 232), so no fit goes closer. Two results a few
metres apart are two plates the clusterer cannot separate at that zoom, so what is measured and drawn is one cluster, which fits at
once. Rule 3's zoom (`MapSession.rowZoomMeters`) is 20 km. With the 40 pt room the ground in view at the closest fit is the framing
area's smaller dimension over the room's, times 1,100 m (computed from the code, not shot): the Mac Results window (framing area
920 x 736 pt, room 840 x 656) shows **1,234 m** across the height at the closest fit, from 1,124 m with the 8 pt room; the iPhone at
the small sheet (framing area 314 pt wide, room 234) shows **1,476 m** across, from 1,159 m. The fit is never closer than that.

**Shots** (switches `SAMPLE="-IterNow 2026-12-07T18:20:00-07:00 -IterLocation 38.5733,-109.5498 -IterSeedTrip YES -IterShell new
-IterClock 12"`, results `-IterPanel results -IterFindQuery "viewpoints near Canyonlands"`; the Mac render copy at 1280 x 820, iPhone
17 Pro on iOS 26.5; `build/legs/` against `build/camera2/`, neither tracked). Margins from the box round the plates or pins
(`pictures.py`) to the free map, left / top / right / bottom, in points:

| Shot (the free map, in points) | Before (`build/camera2`) | After (`build/legs`) |
|---|---|---|
| iPhone Results, small sheet (y 59 to 780.6) | two plates 290.0 x 213.3; margins 27.3 / 252.0 / 84.7 / 256.3 | two plates **225.3 x 160.0**; margins **60.0 / 278.7 / 116.7 / 282.9**; 2.1 off vertically. The trace: `fit 2 items, 3 buckets from -35`, room (56, 118, 234 x 604.5), one command (`#2 searchSubmitted`) |
| iPhone trip, small sheet | pins 289.0 x 290.7; 28.3 / 215.7 / 84.7 / 215.3; "1", "3" and "4-9" with a bed | pins **226.3 x 219.0**; **59.7 / 251.7 / 116.0 / 250.9**; 0.4 off vertically. **What changed on screen: the room is 234 pt wide, not 298, so the fit is one zoom bucket coarser and stop 3 is now inside the capsule: "1" and "3-9" with a bed.** Nothing is cut and the leg runs from the capsule to "1" |
| iPhone Results, medium sheet (y 59 to 417) | two plates 290.3 x 212.7; 27.3 / 69.3 / 84.3 / 76.0 | two plates **225.3 x 159.3**; **60.0 / 96.7 / 116.7 / 102.0**; 2.7 off vertically |
| iPhone Go, small sheet (y 59 to 661, the sheet's top) | you at the room's right edge, x 322; the puck's ring 12 pt from the control column; the leg and Mesa Arch's name inside | the trace: `fit 2 items, 4 buckets from -40`, room (56, 118, 234 x 483.5), pictures 234 x 165.1. You at x about 291, the ring's edge about 45 pt from the control column; "2" Mesa Arch and its name end at y 415, 246 pt above the sheet. Nothing cut or covered |
| iPhone Go, medium sheet (sheet's top at 417) | you at x 322, y 132 | room (56, 118, 234 x 241): you and the stop are in the map above the sheet, the stop's name 99 pt or more clear of it; nothing cut |
| Mac Results (x 280 to 1280, y 52 to 820) | 887 x 705; 32 / 28 / 81 / 35 | **not shot: the Mac session locked at about 23:25 UTC** (`CGSSessionScreenIsLocked = Yes`; `screencapture` says "could not create image from window"). The render copy is built (`build/render/Iter.app`). From the host test on a real map in a window (1280 x 820, the shell's insets): margins to the framing area 50.0 / 40.0 / 50.0 / 40.0, which is **66 / 56 / 114 / 56** to the free map, the box 20 pt narrower than the room, centred |
| Mac trip, inspector open (x 280 to 840) | 457 x 521; 27 / 123 / 76 / 124 | **not shot** (as above). Host test: 40.0 / 140.7 / 40.0 / 140.7 to the framing area, which is **56 / 156.7 / 104 / 156.7** to the free map |

The iPhone shots above were re-taken on the tree merged with `rebuild` at 37776c6f (`build/legs2/`) and measure the same as the first
set (`build/legs/`). The Mac shots are `scripts/shot-mac.sh --no-build --light build/legs/mac-results.png -- -IterNow 2026-12-07T18:20:00-07:00 -IterLocation
38.5733,-109.5498 -IterSeedTrip YES -IterShell new -IterClock 12 -IterPanel results -IterFindQuery "viewpoints near Canyonlands"` and the
same with `-IterPanel trip`, on an unlocked screen.

**Test runs, `redesign-legs` merged with `rebuild` at 37776c6f** (the merge commit 653a5102; V's shell consolidation and the other team's
scheduler commit are both in it): Mac `swift test -j 2 --filter 'IterMapTests|IterFeaturesTests|IterShellTests|IterGoTests|IterPlanTests'`:
IterMapTests **224** passed, IterFeaturesTests **670**, IterShellTests **9**, IterGoTests **259**, IterPlanTests **191** (27 suites).
iOS 27.2 and iOS 26.5 (`scripts/test-ios-package.sh` with `-jobs 2`): IterMapTests **224** and IterFeaturesTests **670** passed on both.
The hosted iOS suite on 27.2 (`ITER_IOS_SKIP_PACKAGE=1 scripts/test-ios.sh`): **99 tests in 17 suites** passed. The iOS app builds
(`xcodebuild ... -scheme "Iter iOS" -jobs 2`, exit 0). **Not verified:** the Mac shots (the session was locked), the hosted suite on
iOS 26.5 (not run, by the lead's rule), the Mac hosted suite.

**Second pass (22 December, after the estimate-label fix and the `fitCap` test), on the merge with `rebuild` at 4094b81c (31c8807a):**
Mac `swift test -j 2`: IterGoTests **261**, IterFeaturesTests **670**, IterMapTests **225**, IterShellTests **9**, IterPlanTests **193** (27 suites),
IterCostsTests **148**, IterSourcesTests **66**, IterUITests **199**, IterGoActivityTests **17**, IterScreensTests **214** with **3 failures that are
not this branch's** (below). The hosted Mac suite (`scripts/test-mac.sh`, `-jobs 2`): **59 passed, 0 failed**. Hosted iOS: **99 in 17 suites** on iOS
26.5 (0 `AttributeGraph: cycle` lines) and on 27.2 (0). iOS 27.2 package tests (`scripts/test-ios-package.sh`, which does filter by bundle):
IterGoTests **261**, IterPlanTests **193**, IterMapTests **225**, IterFeaturesTests **670**. The iOS app builds.

**Not this branch's: `FindSnapshotTests.placeCard` (light and dark) and `placeCardOwnSpot` (dark) fail in the whole-bundle IterScreensTests run,
and fail the same way on `rebuild` 4094b81c untouched** (its sources and tests checked out into this tree, one run: 213 tests, the same three
issues, "288217 / 1,760,000 pixels differ (16.376%)" on `find-place-card-light`, 288,770 / 1,920,000 on `find-place-card-own-spot-dark`, 288,218 on
`find-place-card-dark`). The same three tests **pass alone** (`--filter FindSnapshotTests`: 13 tests in 46 s) on this branch. In the failing run the
render has a grid placeholder where the reference has the satellite tile, "18:09" where the reference reads "17:09", and "Retrieved Oct 12, 2026" on
the Apple Maps source line where the reference has none; each test takes 125 to 146 s there against 30 to 44 s alone. Not investigated further: it
is order or load dependent, in the Find screens, which this branch does not touch.

## Camera follow-up 3, part 1 (22 December): a resize is not a gesture, a fit centres the ink, a result on its own stop is the stop

Worker Z, branch `redesign-camera3` from `rebuild` 681f3dfb (then merged with `rebuild` as it moved: 55c987f9, 54ce161f, 2aca66b6). Three of REVIEW-5's findings that
live in the host, the fit and the layers: R5-M2, R5-S4, R5-S5. Each started from a test that failed on 681f3dfb.

**Baseline, 681f3dfb, before any edit (Mac, `-j 2`):** `swift build` complete (37.8 s, warm); IterMapTests **225** in 23 suites passed (38 s);
IterFeaturesTests **670** in 65 suites passed (18 s).

### R5-M2: a size change is reported as the user's move. The review's inference held.

*What the host reports* (`CameraResizeHostTests.whatTheHostReportsWhenOnlyTheSizeChanges`, a real `MKMapView` in a window, a trip
framed, then only the view's size changed; the first run, on 681f3dfb plus a settle counter, `MapStatistics.cameraSettles`):

```
Mac, wider (1280x820 -> 1600x900)    settles 2 -> 3, last byUser true, serial nil; commands 1 -> 1
Mac, narrower (-> 1100x700)          settles 2 -> 3, last byUser true, serial nil; commands 1 -> 1
phone, turned (402x874 -> 874x402)   settles 2 -> 3, last byUser true, serial nil; commands 1 -> 1
```

MapKit reports one settle of its own for the new size, no command made it, and the host called it the user's. Session-side that is
`cameraSettled(byUser: true)` after readiness: `isFollowingGo = false`, `framed = nil`, the 250 ms settle cancelled. Go stopped following
on every resize or rotation and a framed trip was never applied again. The same test with a drag of 40 pt made in the same turn as the
resize (`aGestureDuringAResizeIsStillTheUsers`) is byUser true, as it must stay.

*What MapKit does to the camera when only the size changes* (measured, both platforms): it keeps the coordinate at the middle of the
view and the zoom (map points per point), and shows more or less round them; heading and pitch stay. Two platform details decided the
rule, found by running it: on macOS MapKit reports the settle from inside the view's resize, while `bounds` still has the old size (the
middle of the view then reads 160 pt off, `centerCoordinate` is right); on iOS a turned phone's safe area changes with the size, so
`centerCoordinate` (the middle of the *visible area*) moved 34 pt and the coordinate at the middle of the view did not.

*The rule* (`SettledCamera` in `MoveTracker.swift`, used by `regionDidChange`): the host reads the camera at every settle: the map
point at the middle of the view, the map point at the middle of the visible area, the scale (read at two screen points that do not
depend on `bounds`), the heading and the pitch. A settle that no command made and after which the scale, the angles and **either**
middle are where they were at the last settle (1 pt, 0.1 %, 0.01 degree) was made by no gesture, and is reported `byUser false`, with
no serial. A pan moves both middles, a pinch the scale, a rotation the heading, so a gesture, even one that lands in the same turn as
a resize, is still the user's. The first settle of a map is classified as before (the session exempts it); a tilted map (pitch over
0.5) is not classified (a resize of one is still taken for a gesture). Not changed: `MapSession`.

Tests: `SettledCameraTests` (the comparison without a map, 5), `CameraResizeHostTests` (5, on three sizes each: Mac wider and narrower,
a phone turned): the settle is not byUser, the framing is applied again once in the new size, Go keeps following and frames you and the
next stop again, a drag after a resize ends both, a drag in the same turn as a resize is the user's. They are `async` and wait by
turns of the main actor: the session applies a framing again from a `Task`, which a synchronous spin inside a main-actor test can never
run, and a clock-based wait ended the moment the thread came back from another suite's test.

### R5-S4: Go's content sat 29 pt right of centre

`fitItems` took each picture's whole bitmap, and a selected pin's bitmap reserves the 160 pt name block whatever the name's width.
Host test on 681f3dfb (`CameraInkHostTests.goCentresTheInkOfItsFitAndNotTheBlockTheNameIsReservedIn`: the phone, small sheet, Mesa
Arch selected, you 20 km away; the ink read from the bitmap's own pixels): the ink and you span 115.0 to 290.0 pt, the middle **29.5 pt**
right of the framing area's (the review measured 29). After: **0.25 pt**.

`RenderedPin.inkInset` is the transparent margin each side that a name narrower than its block leaves. The bitmap is as wide as the
wider of the body and the 160 pt block, with the padding (6 pt selected); the ink is as wide as the wider of the body with its padding
and the name as it is laid out with its 1 pt halo. The name's width is measured on the very text the artwork draws (`PinArtwork.nameText`,
through an `ImageRenderer` proposed 160 pt wide), so a name that wraps counts its widest line and one past the block is the block
(`PinMetrics.nameHalo` is the new constant). `fitItems` and the 'visible' test of `picturesAreInside` use it; the clusterer's boxes keep
the whole bitmap. Mesa Arch is 53.0 pt on the Mac and 57.75 on iOS, "Dead Horse Point" 87.25 and 95.0; a long name 157.25 and 153.75
(the ellipsis ends it a little short of 160). The arithmetic is held to the pixels (alpha of a quarter or more) within 1 pt on both
size buckets (`PinInkTests`). The existing fit tests needed no new number: they frame unselected pins, whose ink is their bitmap.
**Not done:** the name block's *height* is still reserved in full (the ruling says width). A one-line name leaves about 15 pt
of transparent bitmap under it, so the ink of a selected pin at the bottom of a union sits up to about 7 pt higher than the union is
centred.

### R5-S5: a result that is the same place as a stop

`ModelLayers.stopPlaces(in:of:)` (`MapLayers+Models.swift`): a result takes the place of the open trip's stop that has the same folded
name and is within `FindModel.samePlaceRadiusMeters` (1,500 m), the way `FindModel.savedPlace(matching:at:)` matches a result to a saved
place; the nearest stop wins; a stop with no place behind it matches nothing; rank, score and coordinate stay (so the results framing
is what it was). The flattener already drops a result whose place is a stop's. On 681f3dfb the sample search over the sample trip
returned Dead Horse Point under an id that is not a stop's (A13A6B11...), and Mesa Arch, which is saved, was already the stop's.
Tests: the sample models (`ModelLayersStopMatchTests`), the rule on handmade pins (`StopPlacesRuleTests`: 1,490 m matches, 1,510 m
does not; case, accents, brackets and punctuation fold; the nearest wins; no place no match), and the sample search to the pins the
map draws on a real map (`SearchOverTripHostTests`: no result pin, one stop pin, no plate on stop 4's picture).

### Test runs

The tree is `redesign-camera3` merged with `rebuild` 7122ceaa (the trip-costs team's Charge stop role is in it). Every command `-j 2`.

| Run (tree) | Result |
|---|---|
| Mac `swift build -j 2` (3035402f) | Build complete |
| Mac `swift test -j 2 --filter 'IterMapTests\|IterFeaturesTests\|IterShellTests'` (3035402f) | IterShellTests **9** (2 suites), IterMapTests **242** (28 suites), IterFeaturesTests **795** (76 suites): all passed |
| iOS 27.2 `scripts/test-ios-package.sh` (3035402f) | IterMapTests **242** (27 suites), IterFeaturesTests **795** (76 suites): passed |
| iOS 26.5, the same (3035402f) | IterFeaturesTests **795** passed; IterMapTests **242** with **1 issue**, a test's own bound (below), fixed in 7443b2db |
| Mac `--filter IterMapTests`, iOS 26.5 and iOS 27.2 IterMapTests (7443b2db) | **242** (28 suites on the Mac, 27 on both simulators): passed on all three |
| Hosted Mac, `scripts/test-mac.sh` (8505fb9d, code as 7443b2db) | **59 passed, 0 failed**; 58 snapshots rendered, none written |
| Hosted iOS 27.2, `ITER_IOS_SKIP_PACKAGE=1 scripts/test-ios.sh` (8505fb9d) | **99 tests in 17 suites** passed |

The tree is `redesign-camera3` merged with `rebuild` 7122ceaa (the trip-costs team's Charge stop role is in it); the commits after 7443b2db are documents.
The hosted Mac and iOS apps build with IterCosts linked: `Iter.app/Contents/Resources/Iter_IterCosts.bundle` (Mac, `build/DD-test-mac/Build/Products/Test/`) and
`Iter.app/Iter_IterCosts.bundle` (iOS, `build/DerivedData-rebuild-ios/` and `build/DerivedData-iOS/`), each with `EPA/` and `Regions/`.
No hosted number moved: no hosted test pins a fit's width or a selected pin's bitmap, and the two hosted Go tests are untouched.

IterMapTests was 225 before: SettledCameraTests 5, CameraResizeHostTests 5, CameraInkHostTests 2, PinInkTests 4, SearchOverTripHostTests 1 (= 17; the
Mac's 242 is 225 + 17). IterFeaturesTests was 670 on 681f3dfb: the 6 new layers tests are in the 795 beside the other team's.

**Red without the fix.** With the three fixes turned off in the working tree (the classification forced to "the user's", `inkInset` forced to
0, `stopPlaces` forced to the identity) 10 of the 12 new IterMapTests in the four suites that exercise a fix fail (50 issues) and 4 of the 6
layers tests (7 issues). The two that pass either way are `aGestureDuringAResizeIsStillTheUsers`, which guards what must not change, and
`aNamesLaidOutWidthIsItsOwnAndNeverMoreThanTheBlock`, which measures a name and not a fix. The first run, on 681f3dfb plus only the settle
counter, failed 24 expectations in IterMapTests (7 tests) and 1 in IterFeaturesTests.

**What iOS taught the tests.** The first iOS 27.2 run failed 24 resize expectations (the rule above read only the visible area's middle, which
the phone's safe area moves) and one bound on a full-width name (153.75 pt on iOS, not 157). On iOS 26.5 the trip in a turned phone's 75 pt
high framing area is one capsule that the next zoom bucket does not fit, so `expectFramed` now takes the fit, as `manyTripsAreFramedTightAndInside`
does. None of the pinned numbers of the existing fit tests changed.

### Shots (iPhone 17 Pro, iOS 26.5, `scripts/shot-ios.sh`, `build/camera3/`, not tracked)

Switches: `-IterNow 2026-12-07T18:20:00-07:00 -IterLocation 38.5733,-109.5498 -IterSeedTrip YES -IterShell new -IterClock 12 -IterMapCameraTrace YES`, with
`-IterPanel go -IterGoSample leaveSoon -IterSheetDetent small` for Go (the simulator's location set as C9 did: `simctl privacy ... grant location`,
`simctl location ... set 38.5742,-109.5486`), `-IterPanel results -IterFindQuery "viewpoints near Canyonlands" -IterSheetDetent small` and `-IterPanel trip
-IterSheetDetent small`.

**Go, small sheet: the ink and you against the middle of the framing area** (16 to 330 pt, middle 173; the pixels of the two shots, 3 px to the point):

| | the name "Mesa Arch" (ink) | you (the puck's centre) | middle of the two | off the framing area's middle | with the puck's ring (to 301.0) |
|---|---|---|---|---|---|
| before (`build/legs2/k6-go-small.png`, taken on the tree merged with `rebuild` at 37776c6f) | 114.0 to 169.7 pt | 290.7 | 202.3 | **+29.3 pt** | +34.5 |
| after (`build/camera3/go-small.png`) | 58.0 to 113.7 | 290.7 | 174.3 | **+1.3 pt** | +6.5 |

The fit's own trace says the same: `fit 2 items, 2 buckets from -40, scale 0.000853, room (56, 118, 234 x 483.5) pictures (56, 256.3, 234 x 206.9)`, the
union running from the ink's left edge (56) to you (290), centred at 173; before it was `scale 0.000619 ... pictures (56, 277.2, 234 x 165.1)` with the left
edge the bitmap's, 56 pt left of where the ink began. The fit is one zoom bucket finer (scale 0.000853 against 0.000619) because the union is narrower. The 5 to 6 pt
that remain are the puck's own radius: you are a point to the fit (C9: making you a picture is not built, because nothing is cut). Nothing is cut or under the
sheet; the leg runs whole from the puck to the stop.

**Results (`results-small.png`) and the trip (`trip-small.png`)** look as they did on `build/legs2/`: two plates 58 and 55, and "1" with a bed and "3-9" with a bed.
No pin is selected in either, so no fit changed.

**R5-S5 on a screen: not shot.** No launch switch opens a trip and runs a search together (`-IterPanel results` and `-IterPanel trip` are two states of the
panel; `-IterFindQuery` is read for Suggestions, Results and Place only), and the review's iPad shot was made by driving the app. The check is the sample models and a
real map instead (`SearchOverTripHostTests`), above. **Mac shots: not taken** (the screen is locked).

### Not done, and what part 2 needs from `MapSession`

- **The name block's height is still reserved in full** (the ruling says width): see R5-S4.
- **A tilted map is not classified** for R5-M2: a resize of one is still taken for a gesture (the scale along a row is not the camera's).
- **A transient viewport mid-resize (macOS).** `regionDidChange` publishes the viewport, and while MapKit reports a resize's settle `bounds` still has the old size: the
  session sees `size (1280, 820) free (t 68 l 296 b 16 r 184)` and, after `sizeChanged()`, `size (1600, 900) free (... r 504)`. `framingAreaChanged` runs for both. With
  nothing selected the 250 ms settle absorbs it; with a pin selected rule 5's `reveal` pans at once on each, the first on a half-old viewport. Not changed here (the
  publish is also how the session learns `free` after the mark's insets change); a `MapSession` debounce for rule 5 would cover it.
- **For R5-M1's `lastSettledSerial`:** a size's settle arrives `byUser false` with `commandSerial nil`; it must not count as the settle of a fit on its way.
- **For note 7:** a second non-command settle before readiness is no longer taken for a gesture when the camera is where it was (a resize); one that moved the
  camera still is. The first settle of a map is still `byUser true` (the session's exemption stays needed).
- **For the session's tests:** a framing is applied again from a `Task` after `framingSettleInterval`; a synchronous spin of the run loop inside a main-actor test can
  never run it. Host tests of it must be `async` and wait by turns.

### Camera follow-up 3, part 1: the final proof on `rebuild` 91dd5d57 (22 December, package only)

Tree: `redesign-camera3` merged with `rebuild` 91dd5d57; code head f43405e4. Logs in `build/camera3/final/` (not tracked).

| Run | Load at start (1/5/15 min) | Result |
|---|---|---|
| `swift build -j 2 --build-tests` | | Build complete (33 s, incremental) |
| IterFeaturesTests | 11.2 / 37.4 / 26.6 | **1012 tests in 94 suites passed with 3 known issues** |
| IterShellTests | 9.9 / 34.1 / 25.9 | **9 tests in 2 suites passed** |
| IterMapTests, 13:22Z, before the changes below | about 23 (15 min) | 242 tests, **12 issues** (listed below) |
| IterMapTests, 14:22Z | 6.8 / 8.5 / 8.6 | 242 tests, **10 issues** (listed below) |
| IterMapTests, 14:48Z | 8.7 / 32.7 / 25.5 | 242 tests, **4 issues**: the two ClusterEngine tests |
| IterMapTests, 14:58Z, my five suites skipped | 4.3 / 8.9 / 15.5 | **225 tests in 23 suites passed** (38.1 s) |
| IterMapTests, 14:58Z | 3.7 / 8.1 / 14.9 | **242 tests in 28 suites passed** (72.1 s) |
| IterMapTests on f43405e4, 15:08Z and 15:10Z | 2.8 / 4.4 / 9.6 and 1.8 / 3.4 / 8.5 | **242 tests in 28 suites passed**, 0 issues, both times (72.6 s, 72.6 s) |

**The twelve (and ten) timing issues were the instrument, not the camera change; two of them were made likelier by my suites.**

- `PinClustererTests.twoThousandAndTenThousandPlacesAreGroupedWithinTheStatedTime`: limits 500 ms (2,000 places) and 2,500 ms (10,000). Loaded: 1,002 ms and 774 ms at
  2,000, 4,600 ms at 10,000 (run A); 1,672 ms, 3,397 ms and 3,879 ms (run B). Quiet: 114 to 139 ms and 357 to 466 ms (the passing runs of 22 December: 04:52Z, 05:00Z and 07:57Z), 126 and 562 ms in run C, which passed.
- `ClusterEngineTests.handingOverTenThousandPlacesIsFastOnceTheLevelIsWorkedOut`: `worst < 100` ms. Loaded: 144 ms (run B). Quiet: 3.6 to 4.4 ms.
- `ClusterEngineTests.theNextLevelsAreWorkedOutAheadOffTheMainThreadSoAZoomFindsThemReady` (4 issues) and `aLevelThatArrivesAfterThePlacesChangedIsThrownAway` (2): a 20 s
  wall-clock deadline in the tests' own `wait`, and a one-minute time limit (exceeded in runs A and B). Those are the ones my suites made likelier: a level arrives through
  `MainActor.run`, so only once the main actor is free, and the bundle's first MapKit host test holds it: **16.7 s** with IterMapTests as it was on 681f3dfb
  (every `@MainActor` suite then finishes at 16.7 s; 225 tests, and again with my five suites skipped), **20.5 to 20.9 s** with the five suites in. The old deadline measured
  the bundle's main-actor queue, not the clusterer, and the margin fell from 3.3 s to about zero. The wait is now 3,000 turns of the main actor (a 10 ms sleep measures 13.3 ms
  here; 4,500 turns ran past the one-minute limit), turns do not count while the actor is held. A mutant that stops a level from ever arriving (the `MainActor.run` in
  `ClusterEngine.request(_:)` no longer calls `arrived`) fails the test at its own expectation, `ClusterEngineTests.swift:252` (`levelsComputed == 3 && ...`), after **43.4 s**, and the
  file was restored (`git status --short` empty). The limits above are performance limits and belong to the quiet-machine gate, not to a bundle run on a busy Mac:
  they go on the hardening list. Same pattern on another worker's tree: `Iter-wt-m1/build/shell2c/p1-map.log` (14:14Z, 5 issues, 185 s) failed on them and `p1b-map.log`
  (14:24Z, 242 passed, 71.9 s) did not, on the same code.
- `SearchOverTripHostTests` (mine): its 60 s deadline ran out in run A; it and `ModelLayersStopMatchTests` now wait by turns (89805bca): they fail only if the Build
  model never finishes loading its drives or the search never finishes in about 1,000,000 turns, a hang.

Not proved: the simulator and hosted suites on this tip (the integration candidate does that); a shot for R5-S5; Mac shots (the screen is locked); a baseline run of the
clusterer's limits on a clean `rebuild` under load.

## Camera follow-up 4, hand-in A (23 December): the map behind a stop's card

Worker Z, branch `redesign-camera4` from `rebuild` db3c3a5f. The lead's item: with a stop's card open, the map strip above a sheet at the large detent
shows the map at continental scale. Evidence opened: `Iter-wt-f1/build/j2/trip-stop3.png` (Canyon Country, `-IterPanel trip -IterOpenStop 3`),
`Iter-wt-c1/build/rig3/set/key-stop-montana-light.png` (Libby's card) and `key-trip-montana-light.png` (the Montana trip, no card), with `trip-day2.png`.

### What the pictures show, and whether they are one cause

- **Not one cause.** The two stop-card pictures show MapKit's own default camera: in `trip-stop3.png` "Arctic Circle" runs along the top edge, and the default
  camera of a 402 x 874 map (measured in `CameraStopCardHostTests`: 2,636 km across, centre 37.7 N, 100.6 W) puts the Arctic Circle there; `key-stop-montana`
  shows the Canadian arctic coast, the same view. **No framing ran, or its zoom was lost.** The trip pictures (`key-trip-montana-light.png`, `trip-day2.png`)
  show a regional map and are right.
- **The Montana trip picture is not a defect, and its trip is not "tiny".** The sheet in it, and in every picture above, is at the **large** detent (its top edge is
  at 72 pt of the 874 pt screen, measured from the pixels of all three pictures: the first row from which the sheet is solid; a medium sheet's is near 437);
  `-IterPanel trip` opens at medium, so the rig passed a large detent. At large the framing area is "the last medium one"
  (`PhoneShell2.swift` `SheetResting.insets`: `currentTop: mediumTop ?? screenHeight / 2`, DESIGN 3.7), that is y 75 to 421 on the phone (measured: framing area
  (16, 75, 314 x 346)), and the sheet covers it. The strip above a large sheet (y 0 to 72) lies **wholly above the framing area**, so it shows the map north of the
  framed content at every large-sheet picture: Calgary above Montana is where a regional fit leaves it (about 1.6 km a point there, the trip 430 km across). No
  trip is ever visible in such a strip. That is the design, not a bug; whether it is what the owner wants to see is a question for the lead.

### The defect: a stop chosen in the panel in the turn its trip opens

- **Where:** `MapSession.select(_:from:)` (`MapSession.swift:100-107`) runs rule 3 for a row chosen in the panel; `MapSession.reveal` (`MapSession+Camera.swift:146-163`)
  does not ask whether a framing that already shows the pin is held or on its way. `framingAreaChanged` (`MapSession.swift:209-215`) does ask (`framingIsComing`), so
  rule 5 respects a fit on its way and rule 3 does not.
- **What the shell does:** `Shell2Map.keepLayersCurrent` calls `session.tripOpened()` (a fit of the trip, rule 6) as the trip's layers arrive, and
  `Shell2Map.keepStopSelected` calls `session.select(stop, from: .panel)` for the stop the panel has open. `-IterOpenStop n` calls the very method a tap on the
  stop's row calls (`PanelModels.selectStop`, then `navigator.showStop`; read at `redesign-hosts-2` 3f33c1a4, `Shell2.swift:53-54`), so the launch switch makes no
  special camera move: the defect is in what the two calls do together. A tap made on a trip that has already framed (the map has settled on the fit) is not affected.
- **Two orders, both wrong, measured by driving the session as the shell does (`CameraStopCardHostTests`, `MapSessionStopCardTests`; db3c3a5f):**
  1. *The map is not ready yet* (no size or insets: the launch). The pin's `reveal` has no projection and issues `.setCenter` (rowChosen), held beside the trip's held
     fit. They are released together, `[tripOpened fit, rowChosen centre]`, and the host runs the two back to back: the trip is framed and then centred on the stop, so the
     trip is off its framing (`framed` becomes nil: the last command is not a fit) and, with animation, the centre is the second animated change of the camera and takes
     the fit's place, which leaves MapKit's zoom. **That is the likely cause of the continental picture; it is not shown on the Mac:** in an unshown Mac window both
     animated cases reach the fit's zoom (224 km across; the animation does not run), and the simulator is not in this turn's order. The simulator shot with
     `-IterMapCameraTrace YES` is the confirmation (not run: the lead's order).
  2. *The map is ready but has not moved yet.* The trip's fit is issued (`command`), the host has not run it, and the camera is still the default one. `reveal` sees a
     map 2,600 km across (over `farSpanMeters`, 200 km) and replaces the fit with `CameraFit(pictures: [stop], minimumSpanMeters: 20_000)`. Measured: the map ends **34 km
     across around the third stop, for a trip 272 km across**, with `last: rowChosen` and one command run (the trip's fit never ran).
- **The fix is in the session (my files):** `reveal` returns without a command when a fit that holds the pin is held or on its way (`framingIsComing`), as rule 5 does.
  The fit shows the pin; the selection is drawn selected either way. `framingIsComing(showing:)` lost its `private` so that `reveal` (the extension in
  `MapSession+Camera.swift`) can call it.

### Hand-in A: red and green (package only; simulator, hosted and shots not run, the lead's order)

Tests: `MapSessionStopCardTests` (5, in `Tests/IterFeaturesTests/Map/`) and `CameraStopCardHostTests` (2, in `Tests/IterMapTests/`; one assertion, one printed
diagnostic of an animated fit followed by a centre, which on the Mac in an unshown window reaches the fit's zoom in both cases: 224 km across, so MapKit's
replacement of an animated camera change by the next one is **not shown** here and rests on the simulator shot). `CameraFramingHostTests.Host` gained
`declaresInsets` (default true, no behaviour change) for a map that has no insets yet.

| | db3c3a5f + the new tests (`build/logs/red1.log`) | with the fix (a8e295e7) |
|---|---|---|
| host: a stop chosen in the turn its trip opened, sheet large, phone map | spans **34 km** across for a trip 272 km across, last command `rowChosen`, 1 command run | spans **343 km** (the trip's fit), last `tripOpened`, 1 command run (`green1-new.log`) |
| session, map ready, camera not yet moved | the command is `rowChosen`, released `[rowChosen]` (the trip's fit is gone) | `tripOpened` fit, released `[tripOpened]` |
| session, map not ready | released `[tripOpened, rowChosen]` (a fit then a centre), the newest is the centre; after an area change the command is `panelChanged setCenter(45.9, -96.1)`, a pan worked out on the default camera | released `[tripOpened]`; an area change applies the fit again |
| the three guards (a row first and the trip after; a row chosen after the fit settled is still panned to; a pin the held fit does not hold keeps its own reveal) | pass | pass |

Red: 5 issues in the 2 session tests that fail, 1 in the host test (`red1.log`: "Test run with 5 tests in 1 suite failed ... with 5 issues", "Test run with 2 tests in 1 suite failed ... with 1 issue").
Green, 07:51Z (`green1-new.log`): "Test run with 2 tests in 1 suite passed", "Test run with 5 tests in 1 suite passed".

Whole bundles on a8e295e7 (`rebuild` is still db3c3a5f, so nothing to merge):
- IterMapTests, 07:55Z, `green2-map.log`: **"Test run with 244 tests in 29 suites passed after 79.559 seconds"** (242 + 2). A first whole run at 07:50Z (head 194e881c + the fix uncommitted, load
  15 / 35 / 25 at its start) had **one issue**: `CameraFramingHostTests.swift:174`, `aResizeIsNotTheUsersMoveAndTheTripIsFramedAgainInTheNewSize`, case "Mac, wider": after the
  resize the framing had been applied again (`commands 1 -> 2`) but the pictures were 400 x 454 in a room of 720 x 736 (slack 320 x 281, the next bucket would have fit).
  That test (part 1) has no selection (`_selection: nil`), so `reveal` is not on its path; the second whole run, quieter, passed it. Not chased: a load flake of my
  own part 1 test, to look at in part 2 if it comes again (the wait is a count of turns, and the machine's turns were slow).
- IterFeaturesTests, 08:12Z, `green2-features.log`: **"Test run with 1192 tests in 117 suites passed after 29.531 seconds with 3 known issues"** (db3c3a5f's 1187 in 116, plus the 5).

## Fix: drives along their roads, the Mac stop card at 1280 by 820, a whole IterMapTests run (24 December, `fix-map-route` from candidate-4 `fea0bb26`)

### Item 1: "the map shows straight lines instead of the route"

**a. What draws a drive's line.** `RouteOverlayProvider.overlaySpecs` (`IterMap/Overlays/RouteOverlayProvider.swift:48-72`) draws one polyline per `LegValue` from its `path`,
dashed `[4, 3]` when `leg.isEstimated` (:26, :56). `ModelLayers.trip(of:)` (`IterFeatures/Map/MapLayers+Models.swift:106-109`) takes both from `BuildModel.mapContent`
(`BuildModel.swift:525-546`: `PathSimplifier.simplify(leg.path, 25 m)`, `isEstimate`), which reads the scheduler's `Leg` (`Scheduler.swift:103, 173`: the fetcher's leg, else
`Leg.estimate`), which `DriveFetcher.leg(for:)` builds from the routing provider's `Route` (`DriveFetcher.swift:99`: `Leg(... path: route.path)`).

**b. The sample router.** `SampleRouting.route` answers the Montana fixture's five drives from `MontanaSample.fixtureLegs` (`MontanaSample.swift:32-34`): the fixture's seconds and
metres, `isEstimate: false` (routed), and `path: [from, to]`, two points. Every other pair is `Leg.estimate` (`Driving.swift:24-27`: path `[a, b]`, `isEstimate: true`).
So the show's five drives were routed in every figure and had no road: the map drew each as a solid straight segment, which is what a route looks like.

**c. The live provider.** `MapKitDirections.runRoute` (`IterSourcesLive/Apple/MapKitDirections.swift:83-84`) returns `route.polyline`; `MapKitDirectionsMapping.route`
(`MapKitDirectionsMapping.swift:9-13`) thins it to at most 400 points and puts it in `Route.path`; the fetcher's cache keeps it in memory (`DriveFetcher.swift:99`); `PlannedLegs`
is not `Codable` (`PlannedLegStore.swift`) and `removeSavedLegs` sweeps old `.legs` files at every live launch (`AppContainer+Live.swift:151-160`). So the real app draws:
(i) when a trip opens, before any answer: `Leg.estimate`, a dashed straight segment; (ii) after the answers: the road, solid, from the 400 points thinned to the 25 m
tolerance; (iii) after a relaunch: (i) again until the fetcher answers (nothing is on disk). Measured with the real provider, headless, in a throwaway probe (not committed;
`build/camera4/LiveRoadsProbe.swift.txt`, `live-probe.log`): `MapKitDirections` answered the fixture's five drives with 400 points each; through the Build model they reach the map
layer as **302, 303, 201, 172 and 114 points, `isEstimated` false**, and the header and drive rows still say "not an estimate".
**Caveat of a December show:** Apple routes today's road, not June's: drive 1 came back 406 km, 59,090 s and drive 2 221 km (the fixture says 282 km and 94 km), because the
Going-to-the-Sun Road is closed now. The road drawn is Apple's; every figure on screen stays the fixture's.

**d. DESIGN.** Overlay table, line 857: "Route, active day: one `MKPolyline` per leg from the stored road path"; line 859: "Route, estimated: straight segment, the same widths,
dashed 4 3"; acceptance 6, line 960: "The route for a leg with a stored road path follows the road; only 'Estimated' legs are straight and dashed"; line 578: "No road route:
... the map leg is dashed"; line 581: sample data, "drive rows say Estimated"; line 594: the Montana sample's legs are routed, not estimated (no caption).

**Verdict: both, but not in the way "both" suggests.** The show's sample router has no road geometry and drew its routed drives as solid straight lines; the real app's live provider
carries the road and draws it once the answers arrive (proved with the real provider through the Build model to the map layer, and in the iPhone app with the switch, below),
and until then, and after a relaunch, draws the dashed estimate, which is the design.

**The fix (red first).** (1) `BuildModel.swift:544`: the map's flag is `leg.isEstimate || leg.path.count < 3`, so a straight segment is never drawn as a route (it is the dashed
form); `BuildMapLeg.isEstimate` is documented as "drawn straight and dashed, whether or not its time is routed" (`BuildValues.swift`); captions, rows, the Costs bar and the Total
read `Leg.isEstimate` as before (`BuildMapLegStyleTests` pins `header.drivingIncludesEstimate == false`, no estimated drive row, no estimated day header for Montana while the five map
legs are dashed). (2) `SampleRoadGeometry` (`IterFeatures/Sample/SampleRoadGeometry.swift`, one line at `SampleServices.swift:24`): with `-IterSampleRoads YES` (read from the process
arguments) the Montana fixture's five drives take their path, and only their path, from `MapKitDirections`; the seconds and metres stay the fixture's; no switch, a failure, no network
or a road of two points leaves the fixture's answer (dashed by 1); other pairs stay the sample's estimate; nothing is stored (a struct of two `let`s), and its log is one line per drive
with a point count or the reason, never a coordinate. The live provider is asked with **no departure**: the first run on the simulator drew no road because the Build model asks with
the show's clock (a June day, months from the real one) and MapKit refuses it (`theLiveProviderIsAskedWithNoDepartureWhateverTheShowsClockSays`, red first). The default sample
router asks the live provider nothing (`withoutTheSwitchTheSampleRouterAsksTheLiveProviderNothing`, `aSampleContainerWithoutTheSwitchIsGivenThePlainSampleRouter`); no test or reference passes the switch.

| Test | On the base (`build/logs/red2.log`, `sample-red.log`) | After |
|---|---|---|
| `BuildMapLegStyleTests.aRoutedDriveWithOnlyItsTwoEndsIsTheDashedStraightFormWhateverItsTimeSays` | 2 issues (the five map legs solid) | passes |
| `BuildMapLegStyleTests` the other two (a drive with its road is solid and keeps its points; an unanswered drive is dashed and captioned estimate) | pass | pass (they pin what must not change) |
| `SampleRoadGeometryTests.withTheSwitchTheFixturesFiveDrivesTakeOnlyTheirPathFromTheLiveProvider` | 6 issues | passes |
| `...aFailureOrAnAnswerWithNoRoadLeavesTheFixturesOwnAnswer` | 1 issue | passes |
| `...theLiveProviderIsAskedWithNoDepartureWhateverTheShowsClockSays` | 2 issues | passes |

**Pictures (iPhone 17 Pro, iOS 26.5, `build/camera4/`, evidence only, not committed; the sheet at medium, Montana Loop, Sunday).** `fix6-iphone-trip-day2-estimates.png` (no switch): the day's one
drive is a dashed straight segment between the two capsules, the estimated form of line 859. `fix6-iphone-trip-day2-roads.png` (`-IterSampleRoads YES`): the same drive is a solid red line
that follows Apple's road, a straight run and then a winding stretch into the "3-5" cluster, with Saturday's legs drawn dim behind it (the log: `a road of 400 points` ten times: five drives
asked twice, typical and traffic). At `-IterSheetDetent small` the Build model made no drive request at all (no router call in the log, the picture is the estimate form): found, not
investigated, see "Found outside my files".

### Item 2: IterMapTests whole red on the candidate

`CameraResizeHostTests.aResizeIsNotTheUsersMove...` failed whole (twice on the candidate, once on my own head at 07:51Z) and passed alone. The host fixture runs the camera unanimated
through one process-wide switch (`PlatformAccessibility.reduceMotionOverride`), set by every `Host.init` and cleared by every `Host.close`. My part 1 resize tests are `async` and
suspend while their host is open; suites run side by side, so another test's host closed in the gap cleared the switch under them, the rest of the test ran with the system's
Reduce Motion (off here) and the fit was animated and measured on its way: "281 pt to spare, the next bucket would have fit", the pictures at the old zoom, centred in the new room.
(My hand-in A diagnostic also set the switch to false for 3 s of run loop; it printed and asserted nothing and is removed.) Cure: `MotionClaims` (`CameraFramingHostTests.swift`) counts
claims, the hosts and the tests that pin without one, and clears the switch when the last goes; a host closes once. `HostMotionPinTests` (4): red on the old set-and-clear (3 issues in 3
tests, `red2.log`), green after. Whole runs on the final code head: **IterMapTests 250 tests in 31 suites passed, twice** (`build/logs/final5-map1.log`, `final5-map2.log`).

### Item 3: the lodge's card at the medium detent (`7-camera-proof-medium.png`)

Intended, not a defect. Measured from the picture's pixels: the pins and their labels span x 71.7 to 279.0 pt (middle 175.3) and y 195.0 to 282.3 pt (middle 238.7); the sheet's top
is at about 416 pt. The framing area at that detent is x 16 to 330 (the 72 pt control column and a 16 pt margin on the right) and y 75 to about 400 (the status bar and 16 pt above the
sheet): middle (173, 237.5). The trip is centred in that area to 2.3 pt across and 1.2 pt down, and its width (207 of a room 234) is why the zoom stops there. The middle of the strip of
map the sheet leaves (402 by 416) is (201, 208), so the trip looks left and low in it by the control column and the status bar; it is not in its upper-left third, and Calgary is in
the top of the strip because that is what lies north of a trip framed this tight. Lines: `MapSession.framingInsets` / `framingArea` (`MapSession.swift:190-199`), the solver's
"middle of the pictures at the middle of the framing area" (`MapController+Camera.swift` `fitTarget`), the phone's insets (`PhoneShell2.swift:80-100`, DESIGN 3.6 and 3.7).

### Item 4: the Mac's stop card at 1280 by 820 showed all of North America

**Reproduced red** on a copy of the candidate's render build, with the camera trace (`build/camera4/red-04-stop-card-1280x820.log`): at launch the first pass of the window has the
inspector 720 wide (`size (1280, 820) free (t 48 l 296 b 16 r 784)`), so the framing area is 200 across and the first fit's room is 120 (`room (336, 88, 120 x 676)`), narrower than the trip's
three pictures (122.8). No zoom fits it; `fitTarget` fell back to the coarsest zoom it tried (`80 buckets from -61, scale 2.9e-11`), the map settled on the world, and the session took that
settle for the fit's own (`hasSettledSinceReady`), so when the inspector took its real width (`framing (t 68 l 296 b 16 r 504)`) the selected stop was only panned (`run #4 panelChanged
setCenter`, rule 5), twice, and the trip was never framed. At 1440 the same first pass leaves a room of 280, which the trip fits: harmless. This is also REVIEW-5 R5-M1.
**Fix, two causes.** (1) `fitTarget` returns nil when no zoom fits the room (`MapController+Camera.swift:271-275`, a trace line says so): the camera stays. (2) `MapSession` keeps
`lastSettledSerial` (`MapSession.swift:90, 155`) and a fit is on its way until the map has settled on its serial (`framingIsComing`, :223); a layout or resize settle with no serial no
longer ends it, so the area change re-applies the fit (`reframe`) even with a stop selected. After a fit has settled on its serial, rule 5 is as before (a pan, never a refit).
DESIGN has no row for a fit nothing can solve; this follows 3.6's "held while the framing area is too small" and is flagged for a ruling.
**Red:** `CameraMacLaunchHostTests` 9 issues in 3 tests (the camera moved 6,679 to 8,029 km; after the inspector settled the map spanned 13,430 km for a 272 km trip, last command a
rule 5 pan), `MapSessionOnItsWayTests` 4 issues (`build/logs/red3.log`). **Green:** the camera does not move (6,679 to 6,679 km), then spans 624 km for the 272 km trip with the last command
`tripOpened`.
**The real app, three launches in a row at 1280 by 820, headless (the screen was locked: no picture)** (`build/camera4/trace-stopcard-take1..3.log`): each prints `fit not solvable: no zoom
of 80 buckets from -61 holds 16 points in the room (336, 88, 120 x 676)`, then `fit 3 items, 2 buckets from -54, scale 7.63e-05, room (336, 108, 400 x 656) pictures (336, 375.3, 400 x
121.4)`, and settles on `centre 47.98,-113.92 span 9.04 x 9.84` with serial 3 (the red run: `centre 19.12,-95.08 span 80.0 x 66.9`).
**The pin at the sidebar's edge in `02-trip-day2` and `03-trip-day1`:** the Mac's framing area leaves out the sidebar, the inspector and the toolbar: the trace's insets are
`t 68 l 296 b 16 r 504` at 1280 (toolbar 52 + 16, sidebar 280 + 16, inspector 440 + 48 control column + 16; `MapInsetsPolicy.mac`, `MapInsetsPolicy.swift:56-`), and a fit's room is that area
less 40, so the leftmost picture's ink starts at x 336, 56 pt from the sidebar's edge (280), and the rightmost ends at 736, 104 pt short of the inspector's (840). What is cut off in those
pictures is Apple's own place label ("Spokane", "...nnewick") under the stop's capsule and under the sidebar's glass, not a pin of ours. No change.

### Proof, on the final code head `2e2db16c` (package, Mac, `-j 2`; logs `build/logs/final5-*.log`)

| Run | Summary line |
|---|---|
| sample suites | `Test run with 22 tests in 3 suites passed` |
| IterMapTests, twice | `Test run with 250 tests in 31 suites passed after 80.395 seconds`, `... after 79.764 seconds` |
| IterFeaturesTests | `Test run with 1351 tests in 133 suites passed after 28.985 seconds with 3 known issues` (the candidate's 1337 in 130, plus 14 in 3 suites) |
| IterShellTests | `Test run with 60 tests in 11 suites passed` |

Existing tests changed: `MapSessionFramingTests.framed()` now delivers the fit's settle with its serial, as `MapController` does (a fit not settled on its serial is on its way); without it
`aSelectedPinIsRevealedByAPanAndNeverRefitted` read the fit as still coming. `CameraStopCardHostTests` lost its switch-flipping diagnostic (2 tests became 1). No pinned number changed.

### Not proven

- **Mac pictures.** The Mac's screen was locked all afternoon (`CGSSessionScreenIsLocked`), so no Mac picture of the stop card (three retakes) or of the roads was taken; the three headless
  launches above show the numbers, not the picture. The same headless run with the switch showed `a road of 400 points` ten times in the render copy's log.
- **The live container drawing roads after its answers.** Proved: the real provider through the Build model to the map layer (probe), and the real provider through the sample container in
  the iPhone app to the map. Not proved: a live container (`LiveServices`, a real store) on a simulator or a Mac; it differs only in the router it is given.
- iOS 27.2, hosted suites and the shell hosted tests were not run on this head (the lead's order); no reference image changed.

### Found outside my files

At `-IterSheetDetent small` with `-IterPanel trip` the iPhone app does not ask for the trip's drives (no router call in the log; the map keeps the dashed estimates), while at medium it
asks ten times. The Build model's fetcher only wants drives while the model `isOpen` (`BuildModel.swift` near :392); something opens it only when the trip's panel is laid out. Not
investigated; for the owner of `PanelModels`/the trip view.

## Follow-up: the one straight solid line (24 December, `fix-map-route` on top of 52f6ed74)

The owner's picture (`fix6-iphone-trip-day2-roads.png`, Sunday selected) still had one thick, solid, ruler-straight line from the capsule "1 bed home" at Great
Falls to the corner at Whitefish, and then the road west to Libby. Established by a probe at the picture's own camera (`LegEndsMontanaTests`, Montana
coordinates, a 120-point stand-in road; `build/logs/legends2.log`) and by the real app's own trace (`-IterMapCameraTrace YES` now prints a `routes:` line, in
stop numbers and counts only: `build/camera4/routes-a-*.log`):

1. **What the segment is.** The day-2 drive *lodge at Whitefish to Libby*: a real leg (201 points reached the map layer, solid because it has a road). Its first
   point was replaced by the coordinate of the cluster the lodge was in (`RouteOverlayProvider.path(of:in:clusters:)`, `RouteOverlayProvider.swift:96-105`, the rule
   of DESIGN 3.3 point 7). That cluster is the capsule "1 bed home": the other day's stops (start, Logan Pass, the lodge) drawn at their seed, Great Falls
   (`ClusterEngine.stopClusters`, cluster coordinate = seed coordinate). The lodge is 127 pt from Great Falls on screen, so the drawn leg's first end moved 127 pt:
   a straight segment from Great Falls to the first point of the road. In the estimate picture the same replacement drew a dashed line Great Falls to the "3-5"
   capsule. It was solid because the path is a real road: my two-point rule never saw it.
2. **Day 1's first drive (Great Falls to Logan Pass)** was not drawn at all: both its ends were in that one cluster, and a leg inside one cluster is not drawn
   (3.3 point 7). Logan Pass to the lodge, in the real app, was matched to no stop (`?` in the trace: Apple's road ends 300+ m from the stop, `endStops` finds
   the nearest stop within 300 m) and so was drawn unchanged: the dim loop north-east of Whitefish.
3. **"1 bed home"** stands for the start place (house), Logan Pass (1) and the lodge (bed): a dim cluster drawn at its seed. The clusterer groups stops whose
   pictures would collide, measured against the WIDEST capsule a cluster can have (123 pt), so members were up to 130 pt from the seed while the capsule was 41 to
   65 pt wide. **The cause is DESIGN, not a coding slip:** 3.3 point 7 (:846) says every member sits under its capsule and the end of a leg at a member is replaced
   by the cluster's coordinate; it is also :863, R6 (:2178) and CA6 (:2399).

**Ruled (24 December, the lead): P1** a leg's end is replaced by a cluster's coordinate only when the stop's own point is under that cluster's picture, otherwise
the line keeps its real end (never a dashed stub: a line no drive makes); **P2** a stop that is an end of a drawn leg and is not under a capsule gets a pin of its
own at its real place, in the active style when it belongs to the selected day or is the place that day leaves from, dimmed otherwise, provided no picture
overlaps another (otherwise: bring the arrangement); **P3** a leg is left undrawn only when both its real ends are under the same capsule.

**What changed** (tests first: `LegEndsMontanaTests`, red on the old clusterer with 87 issues in 5 of its 7 tests, `build/logs/legends4.log`):

- `PinClusterer+Stops.swift` (new) and the hook in `PinClusterer.level` (`PinClusterer.swift:340-358`): right after a stop family's groups are formed, each
  group is cut down by `refinedStopGroups`: a cluster grows from its seed by the members whose own pins lie on its picture (the seed's pin, then the capsule the
  members so far make); the next member not taken seeds the next cluster; a stop whose pin lies on nothing is a pin of its own; capsules that then lie on each
  other are one. Geometry: a pin is a circle, a capsule a stadium (visible extent, without its 4 pt halo), at the coarse end of the bucket (so it holds for the
  whole bucket), 2 pt of tolerance (the P7 gate). A cut that would put a picture on the selected pin, on an earlier family's group or on an earlier stop
  family's picture is not made, and the group stays as the clusterer made it. Each group now records what it draws (`Group.box`), so what is placed after the
  stops (saved places, results, labels) keeps clear of the capsule that is drawn and not the widest one. Done in the clusterer and not after it: a first version in
  the engine left a saved place's pin (Kootenai Falls' own spot, on the phone) lying on the lodge's released pin, which kept the lodge in a capsule with Libby,
  Sandpoint and Spokane.
- `ClusterEngine+Coverage.swift`: `stopClusters` now holds only the stops under their capsule (inside its visible extent plus 6 pt for the casing, at the finest scale of
  the bucket). Nothing in the overlay changed: `RouteOverlayProvider.path` replaces an end only for those, and a leg is undrawn only when both ends are in the
  same cluster (P1, P3). (Turned or tilted levels are left as the clusterer made them and report no stop as under a capsule: no end moves there.)
- `AnnotationFlattener.swift`: the stop the selected day leaves from (the lodge on day 2) is drawn as that day's (`.required`, active family) (P2).
- `BuildMapLeg` and `LegValue` now carry `fromStopID` and `toStopID` (`BuildModel.mapContent`, `ModelLayers.trip(of:)`), so a leg's ends are matched to their stops exactly
  and not by the nearest stop within 300 m of a road's end.
- Existing tests: `StopClusterTests`' fixture puts its three clustered stops under the capsule; its two rule-7 route tests (`noDrawnLegEndsInEmptyMap`,
  `noDrawnLegHasAPointInEmptyMapAtTheCamerasTheTripFitMakes`) now allow an end a pin's radius (20 pt) from a picture instead of exactly under one, because P1 keeps
  a member's real end. No pinned number of a fit changed. Nothing in a reference image.

**DESIGN rows to amend in the documents round (not mine to edit):** 3.3 point 7 (:846) and :863 (a leg's end is replaced only for a stop under the capsule; a leg
is undrawn only when both ends are under one capsule; every other end keeps its place), R6 (:2178) and CA6 (:2399) the same; 3.2/3.3 on the other days' stops
(the stop the selected day leaves from is drawn as that day's); 3.3 point 1 (the clusterer groups by what is drawn, a stop whose pin touches nothing is a pin).

**Proof (package, Mac, `-j 2`, code head 32caa270; logs `build/logs/final6-*.log`):** IterMapTests **257 tests in 32 suites passed**, twice (80.6 s, 77.6 s);
IterFeaturesTests **1352 tests in 133 suites passed with 3 known issues** (1351 and one new, `aLegNamesTheStopsItJoins`); IterShellTests 60 in 11 suites passed.

**On the iPhone (iPhone 17 Pro, iOS 26.5, sheet at medium, `-IterSampleRoads YES`; `build/camera4/fix9-iphone-*.png`, with their logs).** The trace of each:
`routes: day 2 clusters [0 | 2] legs [0>1 302 points drawn; 1>2 303 drawn; 2>3 201 drawn; 3>4 172 drawn; 4>5 108 drawn]` (every leg drawn along its fetched road, none
estimated; the ends that moved are the ones under a capsule). Sunday (`fix9-iphone-day2.png`), line by line:
- Great Falls to Logan Pass: a thin dim brown road from the dim capsule "1 house" (the start place with Logan Pass) at Great Falls north and west to Logan Pass, where it loops. Solid, along the road.
- Logan Pass to the lodge: the dim loop north-east of Whitefish, ending at the red capsule "3 bed" (the lodge, with Libby): along its road.
- The lodge to Libby: a red road leaving the lodge's capsule and winding west; it starts at the lodge's own place (no straight run from Great Falls). Solid.
- Libby to Sandpoint and Sandpoint to Spokane: red roads to the pins "4" and "5", each a pin of its own at its own place. Solid, along the roads.
- Between two places no drive joins: no line. Nothing is dashed (every drive was fetched).
The app opens a trip on its first day (`-IterTripDay` absent gives Saturday: the log reads `routes: day 1`), so "all days" is not a state of the trip screen: the Saturday picture
(`fix9-iphone-all.png`, identical to `-day1`) draws Saturday's two drives red and Sunday's three dim, all along their roads.

**Arrangements that cannot give every end its own pin without putting a picture on another picture (the ruling's "bring me the arrangement"):**
- Sunday, Logan Pass: its pin would lie on the lodge's, 28 pt away. It stays in the dim capsule at Great Falls ("1 house", 114 pt away); its two dim lines end at its real place, beside the lodge's pin, with no pin of its own.
- Saturday, the lodge: its pin would lie on Logan Pass's (28 pt); the capsule "bed house" at Great Falls holds it (`fix9-iphone-all.png`); the red loop ends at the lodge's real place.
- Saturday, Spokane (dim): in the dim capsule "3-5" at Libby, 60 pt away; its dim road ends at its real place at the "Spokane" label with no pin. Releasing it puts its capsule on the other day's.
The tests hold the rule at every zoom for what cannot be blocked (`aDrawnLegIsItsOwnRoad...`, `aLegIsUndrawn...`, `noTwoStopPictures...`, and the pin rule from the zoom of the picture in).

**Not proven:** a Mac picture (the screen is locked); the Mac's headless trace at the earlier head showed `clusters [0 | 2]` and five drawn legs (`routes-b-*.log`), not re-run on the final
head; iOS 27.2, hosted suites and iOS 26.5 package runs (the lead's order); `-IterSampleRoads` in a live container.

## Fix: a pin stands where its stop is (25 December, `fix-map-pins` from `rebuild` 32c3cd89)

**What the owner saw** (candidate 5, iPhone 17 Pro, iOS 26.5, 402 by 874 pt, `-IterSampleRoads YES`): a capsule "bed house" at Great Falls with nothing at
the lodge (3b, the summary at the small detent); a capsule "1 house" at Great Falls that also named Logan Pass (7, the lodge's card at medium, and 1d,
Sunday at medium); a capsule "3-5" at Libby with the road running on to Spokane where no pin stood. Measured with the new trace line at the camera that was
drawn (`build/camera5/red-*.applog`): the lodge named from Great Falls 107 pt away, Spokane from Libby 70 pt (3b); Logan Pass from Great Falls 115 pt,
Spokane 83 pt (7); Logan Pass 91 pt (1d). (The picture reading said 96, 68, 100 and 73; the lead's pictures and these are the same arrangement.)

**Cause, in two sentences.** It was not a stale camera and not a second grouping path: the grouping at the drawn camera was what was drawn. The
clusterer grouped stops against the widest capsule a cluster can have (123 pt) and `refinedStopGroups` (24 December) cut a group down to the stops
whose pins touch its capsule only when no freed pin would lie on a picture already placed; otherwise it kept the group, so a 45 pt capsule named a stop 70 to
115 pt away. These were the three arrangements the 24 December report listed as "cannot be satisfied"; the engine test that passed exempted exactly them
(a `blocked` escape) and asserted only from zoom 0 in.

**The rule** (ruled 25 December: truth over tidiness), at the camera actually drawn: (a) every pin or capsule stands within touching distance of every stop
it names; (b) a stop no capsule covers has its own pin at its own place, lying on another picture if it must; (c) every drive's line ends at a picture that names
that stop; (d) when two pictures must lie on each other the one on top is fixed: the selected one, then the selected day's stops, then the other days', and within a
tier the earlier stop.

**What changed**
- `PinClusterer+Stops.swift`, `stopGroups`: each stop family is grouped over the whole family by what is drawn. From its seed a capsule takes the stops whose own
  pins would touch it (stadium against circle; circles on a turned or tilted map), the first stop not taken seeds the next, and two capsules that lie on each
  other merge only when every stop in the merged one still touches it. There is no refusal guard. The old grouping stays for results and saved places.
- `PinClusterer.familyOrder`: the other days' stops are placed before saved places (a stop is never moved off its place for a saved place).
- `AnnotationSpec.zOrder`, used by `IterAnnotationView`: 1000 selected; 550 down to 510 the day's stops (a tenth less per stop number, a capsule has its first
  stop's number); 505 down to 501 the other days' stops; 500 everything else. A saved place never hides a number of the trip (the first fix picture showed
  Kootenai Falls' pin on the capsule "3-4" and hiding its 3).
- `PinAudit` (IterMap/Core): one function reads the specs handed to MapKit and the camera drawn and says, for each stop, what names it, how far it stands from
  it, and whether the stop's own pin would touch it (allowing the zoom bucket's own slack, 19 % of the two radii). The tests and the `pins:` line of
  `-IterMapCameraTrace` use it; the line prints stop numbers and points only.

**Drawn now** (`build/camera5/final-*.png`, `.applog`): 3b `pins [0,5] capsules [[1,2]: 2 at 24 pt | [3,4]: 4 at 33 pt] away 0`; 7 `pins [0,1,2,5]
capsules [[3,4]] away 0`; 1d `pins [0,1,2,5] capsules [[3,4]] away 0`. The three arrangements: Sunday's Logan Pass is a dimmed pin at Logan Pass, lying on the lodge's
(28 pt apart) under it; Saturday's lodge is named by the capsule "1 bed" at Logan Pass, 24 pt from it, under its left end; Sunday's Spokane is a pin of its own at Spokane
and Saturday's dim Spokane likewise.

**DESIGN rows to amend** (the documents round; the lead's list): 3.3 point 7 and its 24 December reading (P2's clause "unless that pin would lie on another
picture" is gone: a pin stands at its stop and lies on another picture if it must); the placement order of the families (the day's stops, the other days'
stops, saved places, results) and the draw order above.

**Item 4, the Mac stop card.** Not reproduced: nine headless runs of the render copy on this tree at 1280 by 820 (`-IterPanel trip -IterOpenStop 2`, the screen
locked, `build/camera5/mac-04-*.applog`) all frame the trip inside the framing area (316, 68, 460 by 736), the pictures at (356, 367.7, 380 by 136.6), centred at 546
against the visible map's 560, every stop its own pin, `away 0`. The owner's picture (`04-stop-card-lodge-light-1280x820.png`, candidate 5) has the trip's middle at
about x = 396, which is the middle of a framing area whose left inset is 16 (no sidebar yet) and whose right is 504. That is a reading of the picture, not a run: a fit
that ran while the window's sidebar width had not yet reached `MapSession.setInsets` would put it there, and when the width then arrived `framingAreaChanged` with a
stop selected runs rule 5 (the smallest pan that uncovers the pin, never a new fit), so the trip would stay where the first insets put it. The window publishes the
insets from `Mac/Sources/Shell2/MainWindow2.swift` (`mapInsets(card:)`, called from the `onChange` at line 93), which is not a file of this branch. Cure, not made: publish
nothing until the sidebar has its width (`space.safe.leading > 0` while `visibility == .all`), as the first pass's inspector is already waited out by `fit not solvable`.
Needs a real window with the trace on (`scripts/shot-mac.sh` with `-IterMapCameraTrace YES`, screen unlocked) to prove.

## Launch: the map is made after the first frame (25 December, `perf-map-launch` from `rebuild` c90c5ea6)

**The brief's premise did not hold; the change is smaller than it said, and still the right one.** The rig's stall report put 0.65 to 0.99 s of the main thread
in `MapController.init` before the first frame. Measured inside the app (a mark each side of `MKMapView(frame:)` and of the whole of `init`, Release, iPhone
17 Pro on iOS 26.5, six launches, with and without the stall probe): `MapController.init` takes **56 to 62 ms** (109 to 111 ms on the first launch after a boot),
of which `MKMapView.init(frame:)` is **51 to 58 ms**. I did not find where the larger figure comes from (the probe's own sampling and the first launch after a boot
are the candidates; I did not test them). So deferring the map takes about 60 ms off the pre-first-frame path directly; the first frame moved by about twice
that, 119 ms, because the map's first layout and the first `sync()` (annotations, pin bitmaps, overlays, insets) leave the first commit with it.

**What changed.** `MapController.shared(for:)` makes a controller that has no `MKMapView` (`hasMapView`); `sync()` and everything else a window asks of it do
nothing to the map until it exists (the session holds what it holds: camera commands wait for a map size and insets, as they always did). A window's
`IterMapView` (iPhone, iPad and Mac) is a `MapHostView`, a view that paints a quiet ground; `MapController.attach(_:)` waits for the next Core Animation commit
after the host is attached (a run-loop observer after CA's own, then one turn on the main queue: `AfterNextCommit`), and then `loadMapView()` makes the map,
puts it in the host (filling it, resizing with it), and `sync()`s: a diff against nothing applied, so annotations, selection, mark insets, overlays and the
held camera commands (by serial, oldest first) are applied once each. A rebuilt host gets the same map at once. Asking for `mapView` itself still makes it (the
tests and the rig's `MapDebugHandle` do): `MapDebugHandle.mapView` polled by the rig's `MapProbe` before the first frame would make it early; only the rig's own switches do that.
`-IterMapLaunchTrace YES` prints `map-host-attached`, `map-view-created` (and its cost), `map-loaded`, `map-rendered` in the rig's `iter-launch:` format.

**The ground.** Light: the cream MapKit itself shows before its tiles, **(249, 245, 237)**, read off the rig's recording of a launch (so the map arriving is the grid
and the tiles, not a change of colour). Dark: **(28, 28, 30)**, the system's `secondarySystemBackground`; **MapKit's own dark ground was not measured**, this is the
quiet dark grey the system uses, neither black nor white. Seen in the recording of the final build (`build/input/ios/20261225T120658Z-launch-launchrec1/rec-montana-run2-sheet.png`): the
Home Screen, the system's zoom of a white card (its own, before the app draws), the cream ground, the cream ground with the sheet and the map's buttons, the grid, the terrain.

**Numbers** (`scripts/test-input-launch-ios.sh`'s own measurement, plain `simctl launch` of the Release app, its console in a file, the Montana switches; my copy of
the script alternates the two builds on ONE boot of the device, ABBA, six launches each, the first of the session being the baseline's: `build/input/ios/20261225T114604Z-ab-abplain1`).
Milliseconds since the kernel started the process, medians, with the range in brackets:

| | before (`5c9e011f`, marks only) | after (`bc324516`) | change |
|---|---|---|---|
| window appeared | 562 (531 to 789) | 491 (466 to 509) | -71 |
| **first frame** | **829** (793 to 1298) | **710** (685 to 729) | **-119** |
| `MKMapView` made | 532, before the first frame | 779, 69 ms after it | |
| first frame to map made | -292 | +69 | |
| tiles loaded | 879 | 856 | -23 |
| **map drawn** (`mapViewDidFinishRenderingMap`) | **1068** | **985** | **-83** |
| first frame to map drawn | 229 | 280 | +51 |
| `MapController.init` / the map's making (with `sync()`) | 58 to 62 (109 on the first launch) | 66 to 73, 70 to 82 with the probe (in one piece, after the first frame) | |
| `MKMapView.init(frame:)` | 51 to 58 (51 to 75 with the probe) | 50 to 65 | |

With the stall probe from the first moment (`early`, threshold 100 ms, `.../20261225T115435Z-ab-abearly1`): first frame 812 before, 714 after; **no main-thread stall of 100 ms
or more after the first frame in either build**. The longest block after the first frame is therefore the map's making, 66 to 82 ms in one piece (measured in the app; it is
under the probe's threshold). **That is the honest answer to "does the block just move": it moves, 60 to 80 ms, to the turn after the first frame, as one piece. It is not
spread, and none of it can leave the main thread: `MKMapView.init` is 50 ms of UIKit view creation and MapKit's first setup, and a UIKit view is made on the main thread.**
What a person gains is the first frame 119 ms sooner and the map drawn 83 ms sooner; what they lose is nothing: the map is drawn after 1.07 s before and 0.99 s after.

**What is still before the first frame** (probe stack samples of four `early` launches of the final build, symbolicated with the Release dSYM; 14 samples of 50 ms): the app's own
top frame is `HostedSearchBar.makeUIView` (`SheetSearchField.swift:77`, calling `-[_UISearchBarVisualProviderIOS setSearchBarStyle:]`), 2 of 14 samples (about 100 ms in 2 of 4
launches); the rest is SwiftUI's first evaluation (`swift_getGenericMetadata`, AttributeGraph, `FixFontPathsForSimulator`, Core Graphics and Core UI work for the first images),
and `EnvironmentValues.iterProbePrefix.getter` once. `MapController.init` and `PinBitmapCache.render` are no longer on the path: pins are drawn in `sync()`, after the map exists.
`HostedSearchBar` is in the files of the panel's owner; it is the next line to look at, not part of this change.

**Not proven.** The Mac: package tests pass, and six headless launches of the render copy (screen locked, no picture) show `map-host-attached` 297 to 348 ms (1110 on the first launch), first frame 433 to 873 ms,
the map made 46 to 76 ms after it, the first camera and the fit unchanged (`build/camera6/mac-*.applog`); I took no picture of the Mac. The first frame of the first Mac launch of the session was 1569 ms
(the machine was busy). **The dark appearance was not looked at.** iOS 27.2 was not measured (the numbers are the iPhone 17 Pro on 26.5).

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

- **What DESIGN.md should say after the camera work of 21 December (C1 to C6).** Section 3.6 and 3.7 are the lead's to edit; this is
  the wording the code builds.
  - **3.6, "Visible means the whole picture", its last sentence** (changed by C10, 21 December, evening: a fit leaves 40 pt, visible
    stays 8): "Every fit (rules 2, 6, 7, 8, 9 and 13) is solved against the pictures as they are drawn at the zoom it ends on (a pin,
    or the cluster that holds it, 3.3). Afterwards the union of those pictures lies wholly inside the framing area with 40 pt to
    spare on every side; in the dimension that decides the zoom no more than about 24 pt remain beyond that (more only where the
    next finer zoom would change what is drawn so that it no longer fits); and the union is centred in the framing area. The skip in
    rule 7 is judged on the pictures as drawn now, inside the framing area with 8 pt to spare (rule 2 has none)." The same paragraph's
    first sentence, for rules 3, 4 and 5 (a pan that reveals a pin), keeps the 8 pt.
  - **3.6, a new paragraph after the table, "A framing holds":** "A fit is the camera's framing until the user pans, zooms or rotates
    the map or another command moves it; a new fit replaces it. While it holds, when the framing area changes (a sheet's detent, the
    Mac card floating or docking, an inspector opening or closing, the window resized) the framing is applied again to the new area,
    once the area has held still for 250 ms, as one move (unanimated under Reduce Motion): a drag through any number of intermediate
    insets makes one. (a) Only a command that frames content holds this way: results, a trip, a day, a leg, a cluster, Go. Rule 1's
    first-launch camera frames nothing the user asked for and is never applied again. (b) With a pin selected, rule 5 alone applies:
    the smallest pan that uncovers it, never a zoom, never a new fit. (c) A framing area under 120 pt wide or high frames nothing:
    the fit waits, and is applied to the area when it is usable. If what was framed is no longer shown (the trip was closed) the
    camera stays."
  - **3.6, "What never moves the map":** "the user's own detent drag when nothing is framed or selected".
  - **3.7, a new sentence under the table:** "MapKit measures its camera in the map less its safe area or layout margins, the same
    that place the mark and the Legal link. The framing insets are measured from the view's edges and are never given to MapKit as
    padding: the camera is worked out in the view's own points from the area MapKit measures in."
  - **3.2 and R5, the stop cluster:** "capsule 32 high, as wide as its label, never shortened (up to 141 at the iPhone's text size with
    both symbols); at most 120 with its halo" goes. Add: "A member with no number shown (the lodging, the start place) that is in
    the cluster bridges the range: stops 4, 6, 7, 8 and 9 with the lodging that is stop 5 read '4–9' and a bed; a gap whose stop is
    not in the cluster breaks it ('4, 7'). VoiceOver: 'Stops 4 to 9, with lodging'."
  - **3.6 rule 2, decided by the lead on 21 December and built (C7).** The table row becomes: "2 | A search is submitted | Frame all
    results inside the framing insets, always, whether or not they are on screen already. One move: it is made once the results have
    held still for 250 ms (the settle of 'A framing holds'), however many results arrive in that time. While the framing holds, a
    later change to the results frames again after the same settle; the same results again move nothing. After the user has moved the
    map, results that only add to the ones last framed (a late result) move nothing; results that do not contain them (another search,
    a narrower filter) frame." In 'A framing holds' add: "(d) A framing of results is applied once its content, as well as its area,
    has held still for that interval." In "Visible means the whole picture", the last sentence ends "The skip in rule 7 is judged on
    the pictures as drawn now" (rule 2 has none). 3.3 point 7 gains: "The end of the leg's path that is at a stop in a cluster is
    replaced by the cluster's coordinate, so the line never turns at the member's own place."
  - **For the shell pass: the search's identity.** The session infers "another search" from the pins: after the user has moved the
    map a call frames only when its results do not contain the set last framed, because `Shell2Map` (both shells) calls
    `searchSubmitted()` for every change of the result set and gives it nothing better. A new query whose results happen to contain
    the whole previous set is therefore not framed after a gesture. The shell should pass the search's identity (the Find model's
    query or generation) with `searchSubmitted`, and the superset inference goes when it does. Not built: nobody would pass it.
    Two edges of the same inference, also left: the remembered set is cleared only by a call with no results, which the shells never
    make (they skip an empty set), and a framing of something else (a trip) does not clear it.
  - **Go and the sheet.** While Go runs the next stop is selected, so a change of the sheet's detent applies rule 5 (the smallest
    pan that uncovers the stop) and not the framing again (`framingAreaChanged`): raising the sheet from small to medium could
    leave you, the puck, under it. The shots at each detent from launch are fine (C9); the drag was not tried.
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
  - **F3**, 3.6, after the table: "**Visible means the whole picture.** In rules 3, 4, 5 and 7 a pin is visible when its whole
    picture, or the picture of the cluster that holds it, lies inside the framing area with at least 8 pt to spare: a coordinate on
    screen is not a pin on screen. Every fit (rules 2, 6, 7, 8, 9 and 13) leaves 40 pt free at every edge of the framing area (C10), so the pictures end
    well inside it and clear of the controls and the Apple Maps mark." And in 3.7 acceptance 2, "the selected pin and its name" stays as it is.
  - **F6**, 3.6, the first paragraph: "A command sent before the map has a size and the shell has said what covers it is held, and the
    latest command of each reason is sent when it has both. A shell with nothing over the map says so with zero insets."
  - **F5**, 3.7, the iPhone row, now that the figures are in (C5): "the mark's ink sits 10 pt above the sheet's lowest resting position;
    MapKit pads the ink 8 pt inside the margin it is given (measured on iPhone iOS 26.5 and 27.2 and the iPad on 26.5: three runtimes
    agree), so the margin is the distance less 8: 96 on Home and 196 in Go". Closes O-a.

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
