# The map layer's speed on the Mac: what was measured, what was changed

Written 6 and 7 December 2026 on `redesign-mapperf` (cut from `rebuild` at ef1a40c4), macOS 27.2.1, Xcode 27.2, the same MacBook
as [RIG.md](RIG.md) (built-in 120 Hz ProMotion display at scale 1.0, 16 GB, two other builders compiling beside these runs). The
gate is P6 of DESIGN.md section 10 as BUILD-PLAN "Gates" words it; the instruction was "make it accurate, fast".

## The gate, and the one command that runs it

```
scripts/bench-pins.sh --gate                 # Mac render copy, Release: every row below, 3 runs each, then the verdicts
scripts/bench-pins.sh --gate --ios           # the same on the iOS Simulator; ITER_IOS_RUNTIME="iOS 26.5" for the older runtime
```

Release render copy, the scripted pan of RIG.md section 6 through the map probe (`-IterMapProbe YES -IterSeedPins N
-IterPanBench 6`), median of three runs of the p95 frame interval:

- (a) the new map at 2,000 pins is no worse than the **current** app's map at 40 pins measured in the same session;
- (b) and no more than 1.5 times the new map's own figure at 40 pins.

Since 7 December the gate is read in **two configurations**, and both must pass: the probe as it was (its sample route, stops and
searched area, so the map carries overlays) and the probe with no route, no stops and no area (`-IterMapProbeRoute NO`, so no
overlay at all), because the second is what a Results map with 2,000 result pins is, and MapKit behaves very differently there
(lead 2 below). `--gate` also runs 10,000 pins in both, for information. `--probe` runs only the new map, `--no-overlays` the
second configuration, and `ITER_BENCH_EXTRA="..."` adds launch switches to every run.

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

## Baseline, reproduced in one session before any change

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

## Where the time went: Time Profiler at 2,000 pins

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

Pins, clusters, the route labels and the selected pin were checked in captures after change 1 (the logged leg-label positions
match the picture). With change 1 AppKit still runs `-[NSView layout]` → `NSViewUpdateFrameFromLayoutEngine` on the moved views
(about 20 ms/s), and leaves their frames alone.

## The three leads the previous worker left

1. **"View reuse looks broken: four views in five are created."** Our identifiers are one per family and views are dequeued with
   the registered class; `prepareForReuse` runs. In the profile every view request during the pan comes from one MapKit path:
   `_updateClusterableAnnotationViews` → `annotationContainer:requestAddingClusterForAnnotationViews:` → `viewFor`, that is, new
   `MKClusterAnnotation` objects MapKit makes as its clusters re-form while the map slides. (Concluded with the clusterer below.)
2. **"Without the route and area overlays, 2,000 pins got much slower."** Reproduced and narrowed with new probe switches
   (`-IterMapProbeRoute lines|stops|area`), after change 1, one run each at 2,000 pins:

   | Probe | Overlays | p95 ms | fps | view requests in the pan |
   |---|---|---:|---:|---:|
   | route + stops + area (default) | yes | 22.4 | 72 | 3,205 |
   | lines only (with their leg marks) | yes | 23.8 | 72 | 3,226 |
   | area only | yes | 18.3 | 87 | 2,577 |
   | stops only | **none** | 61.0 | 44 | 6,966 |
   | nothing (`NO`) | **none** | 62.4 | 44 | 6,973 |

   Any overlay, even the area polygon alone, halves MapKit's cluster churn; with none, MapKit's own clustering pass
   (`_updateClusterableAnnotationViews`) costs 132 ms/s against 22, from both the region-change and the draw path, and it hides and
   shows views with animation (9.3 ms/s against 0.6). Our callbacks cost the same per request in both. Why an overlay changes
   MapKit's clustering cadence is inside MapKit and not visible from its public API. At 500 pins with no overlay the pan is fine
   (16.7 ms, 99 fps), so it is MapKit's clustering at high density. Because a Results map with 2,000 results and no route is this
   case, the gate is now read in both configurations, and MapKit's clustering is replaced (below).
3. **"An empty new map is slower than the old one."** (Answered below.)
