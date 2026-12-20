# Sample data behind the wireframes

Written 6 December 2026, revised the same day after REVIEW-2 and on 20 December after REVIEW-3 (visibility, terrain minutes, Friday, Go's Arrive; DESIGN.md "Changes after REVIEW-3"). Every number in the wireframes comes from this sheet. Every number in this sheet came out of the repository's own code, and where the spec changes the engine (items E8, E21 and E23 in DESIGN.md 1.6) the sheet shows the engine's figure today beside the figure the frames draw, with the arithmetic between them. Nothing was made up for the drawings.

## Where the numbers come from

| Frames | Source in the repository | Clock |
|---|---|---|
| 01 to 06, 09 to 11, 14 | The app's sample mode: `AppContainer.sample(options:now:seed:)` with `SampleLibrary.seed`, `SampleConditions`, `SampleDiscovery`, `SampleRouting`, run through the real `Scheduler`, `LightEngine`, `ConditionsService`, `BuildModel`, `FindModel` and `ConditionsModel` | **Mon 7 Dec 2026, 6:20 PM** in Moab (`2026-12-08T01:20:00Z`), location Moab `38.5733,-109.5498` |
| 07, 08, 12 | `GoSample.leaveSoon` in `IterGoActivity/GoSnapshotSamples.swift` (trip "Canyonlands Weekend"), with its windows corrected to the light engine's (E23) | **Sat 24 Oct 2026, 4:17 PM** MDT (today the fixture's own clock is 4:30 PM) |

**How it was produced.** A throwaway Swift tool in a scratch folder linked the `Iter` package by path, built the sample container with the fixed clock and printed what the models hold. The tool is kept here as `sample-dump.swift.txt` and its output (without the raw Go dumps) as `sample-dump-output.txt`. No file in the repository was changed to run it.

**Which frames assume which engine item.** A phase 1 screen matches its frame once the item is in; BUILD-PLAN puts all three in phase 1.

| Item | What it changes in the numbers | Frames |
|---|---|---|
| E21, the safety margin in the plan | Every leave-by on a trip is earlier by 5 min + 10% of the drive, and a "Park · margin" row appears. Section 4 | 06, 10, 11 |
| E8, a flexible stop that opens a day | Friday's fuel stop is driven on Friday, so Thursday's driving is two legs (1 h 35 min) and not three. Today the scheduler puts that 2 h 06 min leg on Thursday at 4:56 PM | 06, 10, 11 |
| E23, the Go sample's windows | Blue hour at Mesa Arch is 6:29 to 6:56 PM (the light engine's), not 6:42 to 7:12 PM; the fixture's clock moves to 4:17 PM so "leave in 11 min" stands. Section 5 | 07, 08, 12 |

**Why two sources and not one.** The repository has no single fixture that covers planning and Go.
- Sample mode is what the simulator and the render copy show with `-IterSampleDataEnabled YES -IterSeedTrip YES`, so phase 1 screens can be compared with these frames number for number. It needs a fixed clock (`-IterNow`, E20). Without it the trip starts "tomorrow" from the launch time and the sample scores move with the date.
- A Go sample run in sample mode can only show one state (heading for the first stop, a day early). `GoSample` has every Go phase, and the Live Activity and widget tests already render from it. Phase 1 gets a `-IterGoSample <case>` switch for the tray.
- The package's preview fixtures (`FindPreviewData`, `ConditionsPreviewData`, `BuildPreviewData`) were not used for the frames: they run on three different clocks and give Mesa Arch three different scores. They stay as the state fixtures for package snapshot tests.

**Sizes.** The frames are drawn with the UI kit's built chip sizes (DESIGN 4.1) and the first-build decisions on phone rows, the week grid and the stop line (DESIGN, "Changes after the first build").

**Formats.** US English, as the simulator shows by default: 12-hour clock, miles, Fahrenheit, mph, "35%". The engine's values are metric; conversions are below. A clock time is the engine's instant cut to the minute (7:25:47 shows as 7:25 AM). A duration between or beside two clock times is the difference of the two times as shown (DESIGN 6.1), never the engine's seconds rounded on their own.

## 1. Library (frames 01 to 04, 10)

| Trip | Dates | Stops | Notes |
|---|---|---:|---|
| Canyon Country | Tue 8 – Fri 11 Dec 2026 (4 days) | 9 | Pinned. 6 light stops, 2 lodging stops, 1 fuel waypoint. The trip asks for an evening-before transfer into day 3, but day 2 ends at a lodging, so the scheduler uses the morning rule; its `transferTiming` field still says evening before (E8 corrects the field) |
| Moab Recon | Mon 28 – Tue 29 Dec 2026 | 0 | In the folder "Scouting" |
| Eastern Sierra Autumn | Fri 22 – Sun 24 Jan 2027 | 6 | |

First stop of Canyon Country: Horseshoe Bend, park by **3:44 PM** tomorrow (15:44:21). The trip has no start place, so there is no first leave-by and E21 changes nothing here. From 6:20 PM that is **21 h 24 min**.

Saved places, with the place's own window tomorrow (the day chip reads "Tomorrow" because every daylight window of 7 Dec has passed). Drive figures are `Leg.estimate` from Moab (straight line × 1.3 at 70 km/h), which is what `SampleRouting` returns. **Every sample drive is an estimate, so a row shows it as "about 38 min drive" with no distance** (DESIGN 6.1); the road-distance column is what the estimate holds and appears only on the trip's timeline rows, which are labelled "Estimated".

| Place | Locality | Category | Window tomorrow | Starts | Score | Drive | Road distance |
|---|---|---|---|---|---:|---|---|
| Mesa Arch (pinned; folder Desert Favourites) | Canyonlands National Park, UT | desert | Sunrise (golden morning) | 7:24 AM | 58 | 38 min | 44.8 km = 28 mi |
| Delicate Arch (folder) | Arches National Park, UT | desert | Golden hour (golden evening) | 4:14 PM | 31 | 22 min | 25.3 km = 16 mi |
| Goblin Valley | Goblin Valley State Park, UT | desert | Sunset | 4:20 PM | 46 | 1 h 52 min | 130.8 km = 81 mi |
| Horseshoe Bend (folder) | Page, AZ | landscape | Sunrise | 7:26 AM | 85 | 4 h 45 min | 332.0 km = 206 mi |
| Tunnel View | Yosemite National Park, CA | landscape | Sunset | 3:59 PM PST | 58 | 16 h 32 min | 1,157 km = 719 mi |

The library also holds three own spots made by the seed (Lodging in Page, Lodging in Moab, Fuel in Hanksville): eight rows in all ("Show All 8"). The location dot is at Moab, exactly under the Lodging in Moab pin.

Search, frame 04: typing "arch" matches the saved places Mesa Arch and Delicate Arch, and the catalogue places "Mobius Arch, Alabama Hills" (Lone Pine, CA) and "Keyhole Arch, Pfeiffer Beach" (Big Sur, CA).

## 2. Search results (frames 09, 14)

Query "viewpoints near Canyonlands" from Moab. The sample catalogue returns **two** places. Area "Canyonlands", drawn as a box ("Area box, no outline found"). Three sources asked, all answered in under a second; Apple Intelligence, Reddit and Google are "not set up".

| Place | Kind | Drive from Moab | Road distance | Verification | Sunrise tomorrow | Score |
|---|---|---|---|---|---|---:|
| Mesa Arch | Arch | 38 min | 28 mi | One source | 7:24 AM | 58 |
| Dead Horse Point | Viewpoint | 22 min | 26.2 km = 16 mi | One source | 7:23 AM | 55 |

The two rows read "about 38 min drive" and "about 22 min drive". Every row is scored on one shared window, the next sunrise or golden hour that has not ended at the search area: at this clock, sunrise tomorrow. The order is Best Light, 58 before 55.

## 3. Mesa Arch, the place card (frames 05, 09, 14)

Now is 6:20 PM on Mon 7 Dec. Elevation 1,860 m (6,102 ft). Walk in 10 min. Facing 100°.

| Fact | Value |
|---|---|
| Next daylight window | Sunrise (golden morning), tomorrow Tue 8 Dec, 7:24:09 AM to 8:05:21 AM |
| Countdown | 13 h 04 min |
| Score | 58, Good, high confidence |
| Terrain | The ridge **delays the start** of direct light by 485 s: the effective window is 7:32:15 to 8:05:21 AM. Shown as "Sun clears the ridge at 7:32 AM, 8 min after sunrise" (7:24 to 7:32 as displayed). The chip and the countdown keep 7:24 AM. (An earlier version of this sheet said the ridge ends the window early; that was wrong.) The same day's golden hour, 4:17:27 to 4:58:39 PM, loses its end: direct light until 4:45:27 PM |
| Sunrise, sunset | 7:24 AM at 119° ESE (118.8°); 4:58 PM at 241° WSW (241.1°) |
| Moon | 0% lit, new; rises 7:23 AM at 125° SE; sets 4:29 PM. No moon lines on the map (they draw above 10%) |
| Milky Way core | Not visible |
| Sky at 7:00 AM | High cloud 44%, mid 0%, low 49%; visibility 18.53 km = 12 mi (11.515 mi; the dump prints 18.5, and converting that would give 11); wind 5.0 m/s = 11 mph from 248° (WSW), gusts 8.6 m/s = 19 mph; rain 17%; −0.2 °C = 32°F |
| Contributors to 58 | Mid and high cloud +23; low cloud −20; terrain −6; rain −3; aerosol +2; visibility +2. Each is measured as a mean over the window, 7:24:09 to 8:05:21 AM, every forecast hour weighted by its overlap: high and mid cloud 45%, low cloud 49.69% = 50%, rain 17%, visibility 18.48 km = 11 mi. Why 58 heads them "Averages over the window, 7:24 AM to 8:05 AM"; "Sky at Sunrise · 7:00 AM" shows that hour (low cloud 49%, 12 mi) |
| Source | "Sample data", run 6:00 PM (01Z), fetched at the fixed clock ("just now") |
| Station | "Sample airfield (not a real station)", 23 km, 25 min old, not military |

Light this week at Mesa Arch (scores; L marks low confidence, M medium):

| Window | Tue 8 | Wed 9 | Thu 10 | Fri 11 | Sat 12 | Sun 13 | Mon 14 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Sunrise (golden morning) | 58 | 81 M | 82 M | 75 L | 27 L | 82 L | 83 L |
| Golden hour (golden evening) | 36 | 78 M | 75 M | 74 L | 43 L | 71 L | 81 L |
| Night | 28 | 34 M | 41 L | 33 L | 61 L | 36 L | 34 L |

Sun at Mesa Arch on Tue 8 Dec: civil dawn 6:54 AM, sunrise 7:24 AM, sun at +6° 8:05 AM, +6° again 4:17 PM, sunset 4:58 PM, civil dusk 5:28 PM.

## 4. Canyon Country, Thu 10 Dec (frames 06, 10, 11)

Trip header: 9 stops; driving **9 h 55 min** (the eight legs as shown: 7 + 133 + 188 + 22 + 38 + 57 + 126 + 24 min; the engine's own sum is 35,807 s, 9 h 57 min); 696.3 km = **433 mi**; all drives estimated. Day strip: Tue 8 (2 stops, best 68), Wed 9 (3 stops, best 79), Thu 10 (2 stops, best 82), Fri 11 (2 stops, best 81). Moon on Thu: 4%.

Day 3 is two light stops after a night at Lodging in Moab (stop 5, fixed arrival 9:30 PM on Wed). "Engine today" is `Scheduler.schedule` as it stands. "Drawn" applies E21: leave-by = park-by − margin − drive, with margin = 300 s + 10% of the drive.

| # | Row | Engine today | With E21 | Drawn |
|---|---|---|---|---|
| | Leave Lodging in Moab (`leaveBy`) | 06:17:25 | 06:17:25 − 8 min 50 s = 06:08:35 | 6:08 AM, "Latest time to leave" |
| | Drive | 2,302 s (38 min 22 s), 44.8 km | | 38 min · 28 mi (6:08 to 6:46) |
| | Park, leaving at leave-by | | 06:08:35 + 38:22 = 06:46:57 | 6:46 AM |
| | Margin | none | 300 + 230.2 = 530.2 s (8 min 50 s) | 9 min (6:46 to 6:55) |
| | Park by, walk in starts (`arriveBy`) | 06:55:47 | 06:55:47 | 6:55 AM, walk in 10 min |
| | Set up (`setUpBy`) | 07:05:47 | 07:05:47 | 7:05 AM, 20 min |
| 6 | Mesa Arch, sunrise window starts (`window.start`) | 07:25:47 | 07:25:47 | 7:25 AM; score 82 |
| | Free to leave (`departAt` = window end) | 08:07:06 | 08:07:06 | 8:07 AM |
| | **Spare** (`leaveBy` − previous `departAt`) | 21,661 s (6 h 01 min) | 13:57:28 − 08:07:06 = 21,022 s | 5 h 50 min (8:07 to 1:57), Fits |
| | Leave Mesa Arch (`leaveBy`) | 14:08:08 | 14:08:08 − 10 min 40 s = 13:57:28 | 1:57 PM |
| | Drive | 3,396 s (56 min 36 s), 66.0 km | | 57 min · 41 mi (1:57 to 2:54) |
| | Park, leaving at leave-by | | 13:57:28 + 56:36 = 14:54:04 | 2:54 PM |
| | Margin | none | 300 + 339.6 = 639.6 s (10 min 40 s) | 10 min (2:54 to 3:04) |
| | Park by, walk in starts (`arriveBy`) | 15:04:44 | 15:04:44 | 3:04 PM, walk in 50 min |
| | Set up (`setUpBy`) | 15:54:44 | 15:54:44 | 3:54 PM, 20 min |
| 7 | Delicate Arch, golden hour starts (`window.start`, sun at +6°) | 16:14:44 | 16:14:44 | 4:14 PM; score 77 |
| | Window ends at sunset | 16:56:21 | 16:56:21 | 4:56 PM |
| | **Terrain** (`LightWindow.effectiveSpan`, from the stop's conditions report) | Mesa Arch: direct light from 07:34:01 (493 s after sunrise). Delicate Arch: direct light until 16:46:21 (600 s before sunset) | the same | Mesa Arch: "Sunrise · until 8:07 AM", "Ridge hides the first 9 min" (7:25 to 7:34 as displayed; the engine's 493 s is not rounded on its own), and the place card for that day reads "Sun clears the ridge at 7:34 AM, 9 min after sunrise". Delicate Arch: "Golden hour · until 4:46 PM", "Ridge hides the last 10 min" (4:46 to 4:56) (E24) |

- The leave from the lodging has no spare figure and no fit word: the engine does not check a departure after an overnight stay.
- Driving by day, each the sum of the durations shown: Tue 7 min, Wed 343 min (5 h 43 min), Thu 95 min, Fri 150 min (2 h 30 min); 595 min in all, which is the trip's 9 h 55 min. The engine now reports exactly these.
- Day driving on Thu: 38 + 57 = **1 h 35 min**. This assumes E8. Today the scheduler also drives Delicate Arch to the Friday fuel stop on Thursday (4:56 PM to 7:02 PM), which would make Thursday 3 h 41 min.
- With E21, Go's leave-by for these legs is the same instant as the plan's: 6:08 AM and 1:57 PM.
- **The sample trip has no tight leg.** "Fuel in Hanksville" is a waypoint with no fixed time. Today the scheduler chains it from Thursday (`leaveBy = freeAt`, a spare of 0: leave Delicate Arch 4:56 PM Thu, arrive 7:02 PM). Under E8 (a) and E21 it opens Friday and is timed backward from Goblin Valley with the margin, so it is drawn as a planned stop (DESIGN 4.4, 6.4): its time is its arrive-by with no "about", the Park row carries the margin, and the leave into it reads "Latest time to leave", the first leave of a day, with no fit word and no spare. Friday is the last table of this section. Tight and Does not fit are drawn in frame 13 and exist in `BuildPreviewData.canyonCountry(.driveDoesNotFit)`.

The day's light bar takes its morning from the first light stop and its evening from the last (E7):

| | Civil dawn | Sunrise | Sun at +6° | Sun at +6° | Sunset | Civil dusk |
|---|---|---|---|---|---|---|
| Mesa Arch, Thu 10 Dec (morning half) | 6:56 AM | **7:25 AM** | 8:07 AM | 4:17 PM | 4:58 PM | 5:28 PM |
| Delicate Arch, Thu 10 Dec (evening half) | 6:55 AM | 7:25 AM | 8:06 AM | 4:14 PM | **4:56 PM** | 5:26 PM |

The eight legs of the trip under E21 and E8 (leave-by, park time at leave-by, minutes shown):

| Leg | Drive | Leave by | Park | Shown |
|---|---|---|---|---|
| Horseshoe Bend → Lodging in Page | 418 s | Tue 8:47 PM | 8:54 PM | 7 min |
| Lodging in Page → Monument Valley | 7,994 s | Wed 4:30 AM | 6:43 AM | 133 min |
| Monument Valley → Dead Horse Point | 11,294 s | Wed 12:22 PM | 3:30 PM | 188 min |
| Dead Horse Point → Lodging in Moab | 1,345 s | Wed 9:00 PM | 9:22 PM | 22 min |
| Lodging in Moab → Mesa Arch | 2,302 s | Thu 6:08 AM | 6:46 AM | 38 min |
| Mesa Arch → Delicate Arch | 3,396 s | Thu 1:57 PM | 2:54 PM | 57 min |
| Delicate Arch → Fuel in Hanksville | 7,573 s | Fri 12:44 PM | 2:50 PM | 126 min |
| Fuel in Hanksville → Goblin Valley | 1,485 s | Fri 3:28 PM | 3:52 PM | 24 min |

Fri 11 Dec under E8 (a) and E21, from Goblin Valley's set-up (16:00:17; no walk-in recorded) backward. No frame draws it; K5 renders it.

| # | Row | With E8 (a) and E21 | Drawn |
|---|---|---|---|
| | Leave Delicate Arch (`leaveBy`) | 15:08:03 − 17 min 37 s − 2:06:13 = 12:44:13 | 12:44 PM, "Latest time to leave" |
| | Drive | 7,573 s (2 h 06 min 13 s), 147.3 km | 2 h 6 min · 92 mi (12:44 to 2:50) |
| | Park, leaving at leave-by | 12:44:13 + 2:06:13 = 14:50:26 | 2:50 PM |
| | Margin | 300 + 757.3 = 1,057.3 s (17 min 37 s) | 18 min (2:50 to 3:08) |
| 8 | Fuel in Hanksville, arrive-by (its leave-by − its 20 min dwell) | 15:08:03 | 3:08 PM, no "about"; 20 min stop |
| | Leave Fuel in Hanksville (`leaveBy`) | 16:00:17 − 7 min 28.5 s − 24:45 = 15:28:03 | 3:28 PM |
| | Drive | 1,485 s (24 min 45 s), 28.9 km | 24 min · 18 mi (3:28 to 3:52) |
| | Park, leaving at leave-by | 15:28:03 + 24:45 = 15:52:48 | 3:52 PM |
| | Margin | 300 + 148.5 = 448.5 s (7 min 28.5 s) | 8 min (3:52 to 4:00) |
| | Park by and set up (`arriveBy` = `setUpBy`) | 16:00:17 | 4:00 PM, 20 min |
| 9 | Goblin Valley, golden hour starts (`window.start`) | 16:20:17 | 4:20 PM; score 81 |

## 5. Go: `GoSample.leaveSoon`, corrected by E23 (frames 07, 08, 12)

The plan worker is restructuring this fixture trip so that no sample case shows Late unless it is meant to; `leaveSoon` keeps every figure below, which are the figures frames 07, 08 and 12 draw.

Trip "Canyonlands Weekend". You are in Moab. Stop 1 (Dead Horse Point) is done. Next is stop 2, Mesa Arch, for the evening blue hour.

**What E23 changes.** The fixture lays Mesa Arch's blue evening 22 min after its sunset and 30 min long, at a clock of 4:30 PM with sunset at 6:20 PM. The light engine, for the fixture's own place and date (38.3873, −109.8695; Sat 24 Oct 2026), gives:

| Window | `LightEngine.windows` |
|---|---|
| Morning blue hour | 7:10:36 to 7:37:37 AM |
| Sunrise (golden morning) | 7:37:37 to 8:14:13 AM |
| Golden hour (golden evening) | 5:52:33 to 6:29:07 PM |
| Evening blue hour | **6:29:07 to 6:56:07 PM** |
| Night | 7:57:43 to 10:57:43 PM |

The corrected fixture uses those (cut to the minute), keeps every relative figure it had (leave in 11 min, drive 80 min, margin 13 min, walk in 8 min, set up 20 min), and so moves its clock to 4:17 PM.

| Fact | Fixture today | Corrected (drawn) |
|---|---|---|
| Clock | 4:30 PM | **4:17 PM** |
| Blue hour window | 6:42 to 7:12 PM | **6:29 to 6:56 PM** |
| Set up by (window − 20 min) | 6:22 PM | 6:09 PM |
| Park by (− walk in 8 min) | 6:14 PM | 6:01 PM |
| Drive | 4,800 s live, 82 km, as of 1 min 30 s ago | 1 h 20 min · 51 mi, live |
| Safety margin | 5 min + 10% of 80 min = 13 min | 13 min |
| Leave by (park by − margin − drive) | 4:41 PM | **4:28 PM**, in 11 min |
| Status | `leaveSoon` | Nearly time |
| Park, leaving at leave-by | 6:01 PM | **5:48 PM** |
| Live sky | 64, forecast 60, Good, medium confidence, steady, blended, 4 min old | Live 64 Good, steady; 4 min old |
| Weather here | KCNY (Canyonlands Field), 3 km, observed 6 min ago: 9.8 °C, cloud 30%, visibility 16 km, wind 2.6 m/s | Station KCNY, 6 min ago |
| After this stop | Leave by 7:34 PM for Moab lodging | Leave by 7:43 PM (sunset + 74 min 30 s, as the fixture computes it) |
| Stops left today | 2 (Mesa Arch, Moab lodging) | 2 stops left today |

Arithmetic drawn in the tray: blue hour 6:29 PM − set up 20 min − walk in 8 min − margin 13 min − drive 1 h 20 min = leave by 4:28 PM.

Lock Screen strip, to scale from now to the end of blue hour (4:17 to 6:56 PM, 159 min): leave at 11 min, park at 91 min, blue hour from 132 min.

### The other cases

`GoSample` is four feasible trips (`GoSamplePlan`), all on Sat 24 and Sun 25 Oct 2026 with the light engine's windows; a case's clock is the moment it is about. Figures from `GoSample.<case>.snapshot(now: renderNow)`.

| Case | Trip | Clock | Next stop and window | Leave by | Reads |
|---|---|---|---|---|---|
| `armedEarly` | `mesaEvening` | Sat 9:11 PM | Fisher Towers, sunrise 7:36 to 8:13 AM Sun | Sun 6:23 AM (30 min drive; park 6:53 AM) | On time · Leave 6:23 AM tomorrow |
| `leaveSoon` | `mesaEvening` | Sat 4:17 PM | Mesa Arch, blue hour 6:29 to 6:56 PM | 4:28 PM | above; unchanged |
| `leaveNow` | `mesaEvening` | Sat 4:18 PM | the same | 4:17 PM (1 h 30 min live drive, margin 14 min; park 5:48 PM, leaving now: Arrive is max(leave-by, now) + the drive, DESIGN 7.1) | Leave now · margin left 13 min |
| `betweenStops` | `mesaEvening` | Sat 4:17 PM | the same | 4:39 PM (1 h 10 min drive) | On time · leave in 22 min |
| `drivingOnTime` | `deadHorseEvening` | Sat 5:01 PM | Dead Horse Point, golden hour 5:51 to 6:28 PM | 4:52 PM; arrive 5:22 PM (park by 5:21 PM) | On time · arrive in 21 min. The engine's status is `leaveNow`; while driving that reads On time |
| `drivingLate` | `bothEvenings` | Sat 5:01 PM | the same | 4:26 PM; arrive 5:46 PM | Late · 15 min. Next best: Mesa Arch blue hour 6:29 PM, arrive 6:01 PM |
| `drivingMissed` | `bothEvenings` | Sat 5:01 PM | the same | 3:04 PM; arrive 7:01 PM | Missed. Next best: Mesa Arch, arrive 6:41 PM |
| `atStopShooting` | `deadHorseEvening` | Sat 5:53 PM | at Dead Horse Point, in the window | next leg: free 6:28 PM, leave by 7:43 PM for Moab lodging | Fits · light ends in 35 min |
| `atStopStayCost` | `deadHorseEvening` | Sat 5:58 PM | the same | next leg: leave by 6:04 PM, 1,410 s before the window ends | Does not fit · short 24 min · light ends in 30 min |
| `betweenOvernight` | `driveTonight` | Sat 7:05 PM | Fisher Towers, sunrise 7:36 AM Sun | Sun 4:55 AM (1 h 50 min drive); the engine suggests driving tonight | On time · Leave 4:55 AM tomorrow · "Or drive tonight" |
| `nextWindowForecast` | `mesaEvening` | Sun 9:00 AM | Delicate Arch, golden hour 5:49 to 6:25 PM | 3:54 PM (50 min drive) | On time · leave in 6 h 54 min · forecast 71 |
| `finished` | `mesaEvening` | Sun 7:00 PM | none | | finished |

Under E22 (Go counts the walk-in), in `leaveSoon`: "Leave now" runs from 4:28 PM for the 13 min margin, to 4:41 PM.
