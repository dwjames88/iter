# The map layer's speed: what was measured, what was changed

Written 6 and 7 December 2026 on `redesign-mapperf` (cut from `rebuild` at ef1a40c4) and finished on 20 December with `rebuild`
merged (b1aaa5fb): the same MacBook as [RIG.md](RIG.md) (built-in 120 Hz ProMotion display at scale 1.0, 16 GB, two other builders
compiling beside these runs). **The figures of 6 and 7 December were taken on macOS 27.2.1 with Xcode 27.2 and are marked so; every
figure under "The gate on macOS 27.3" was taken in one session on macOS 27.3 with Xcode 27.3.** The gate is P6 of DESIGN.md section
10 as BUILD-PLAN "Gates" words it; the instruction was "make it accurate, fast".

**Status on 20 December: the clusterer is finished, tested and in, and the gate has not been measured on a quiet machine.** Three
other workers were building and running simulators beside every set below; the 1-minute load average was 25.7 at the first Mac set, 9.4
at the second, and 70 to 120 for the last ones (83 and 122 read at 08:32 and 08:3x; the later sets ran before the bench recorded
the load, so theirs is not known). By the rule below none of them is a gate result: they are the best figures there are, and they
guide. The full gate (Mac with and without overlays, iOS 27.2 and 26.5, three runs each, current app at 40 pins in the same session)
is to be run when the machine is quiet.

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

## Open, and not done

- **The gate on a quiet machine.** Not measured (status at the top). Run `scripts/bench-pins.sh --gate`, `--ios --gate` and
  `ITER_IOS_RUNTIME="iOS 26.5" scripts/bench-pins.sh --ios --gate` with nothing else compiling or running a simulator; each prints
  its load and says DISTURBED if it was above 8.
- **Saved places can pack a phone's screen so that results cannot stand alone.** Results and saved places keep clear of each other,
  so where saved places fill the screen the results have nowhere to be a group, and a place that cannot start a group joins the
  nearest group of its family, wherever that is. Measured in a test with 2,000 mixed pins (about 330 saved places and own spots, one in
  six, far denser than a library) on a 466 x 678 pt view: at span 0.5 degrees the 1,680 results are 4 clusters beside 75 saved
  groups; at 0.37, 16 clusters; at 0.25, 38 groups holding 1,267 of them (the rest are in groups drawn off the screen). With results
  alone, or with a few dozen saved places, the groups are as many as the screen holds (the gate's runs, the Mac dumps above). MapKit's
  own clustering hid a result that collided with a saved pin; this keeps every result in a cluster that counts it. It is a design
  question (hide under the saved pin, collapse as now, or let them overlap), not decided here.
- **A place that would cover a label, a direction mark or the selected pin joins the nearest group of its family**, which is how
  3 of 848 places in view (0.25 degrees, mixed pins, Mac) were left in groups the window did not hand over before saved places were
  made to keep clear of labels too (0 of 848 after).
- **Leg direction marks** are `.high` and MapKit hides one that is within about 14 pt of a `.required` view, as it did before the
  clusterer (the label beside it). Results and saved places keep clear of a mark's box but not of that 14 pt, so one handed over
  close to a mark can hide it; not seen in the captures, not measured.
- **A tilted map** (the 3D control) is clustered at the scale of its farthest edge, so near the bottom pictures are further apart
  than they need to be; nothing overlaps. Where a far corner is above the horizon (no coordinate) the camera falls back to
  `visibleMapRect` and `bounds.width / rect.width`, which is the scale the iPhone showed to be 18 % off in the untilted case. Neither
  was looked at in a capture (the probe has no pitch switch) or tested.
- **DESIGN.md** still says MapKit makes the clusters (3.2 table, "made by MapKit"; 3.3 points 1 and 5) and names the fallback in
  `IterFeatures`; the layer is in `IterMap/Core`. It is not mine to edit; the wording to change is in this document.
- **Lead 3** below, an empty new map against the old one.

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
3. **"An empty new map is slower than the old one."** **Still unexplained.** On 27.3 the new map at 0 pins reads p95 16.7 ms, about
   100 fps (with the sample route and glass controls 16.7 to 20.3 ms, 98 fps; with no route, 16.7 ms, 100 to 107 fps) against the
   current app's 8.3 ms and 116 to 118 fps; the median interval is 8.3 ms in both, and the new map's hitch time is 100 to 130 ms
   a second where the old app's is 7 to 40. Ruled out: pins (the figure is the same at 0, 40, 500, 2,000
   and 10,000), overlays (same with none), the route and the controls (same with neither), MapKit's clustering (nothing is
   clustered at 0 pins), the pin bitmaps (none rendered). What is left is the cost of an `MKMapView` driven by `setCenter` on every
   display-link tick in an `NSViewRepresentable` host, against the old app's SwiftUI `Map`; not profiled, because it does not
   depend on pins and the gate's (a) and (b) are relative to it.
