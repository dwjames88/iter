# Sample data behind the wireframes

Written 6 December 2026, revised the same day after REVIEW-2, on 20 December after REVIEW-3 (visibility, terrain minutes, Friday, Go's Arrive; DESIGN.md "Changes after REVIEW-3"), and on 21 December for the road-trip premise (DESIGN.md "Changes for the road-trip premise": distances in tenths inside a trip, the Next Trip card's three lines, the trip's Days, Costs bar and Day pane, and the Montana sample of section 6). Every number in the wireframes comes from this sheet. Every number in this sheet came out of the repository's own code, and where the spec changes the engine (items E8, E21 and E23 in DESIGN.md 1.6) the sheet shows the engine's figure today beside the figure the frames draw, with the arithmetic between them. Nothing was made up for the drawings.

## Where the numbers come from

| Frames | Source in the repository | Clock |
|---|---|---|
| 01 to 06, 09 to 11, 14 | The app's sample mode: `AppContainer.sample(options:now:seed:)` with `SampleLibrary.seed`, `SampleConditions`, `SampleDiscovery`, `SampleRouting`, run through the real `Scheduler`, `LightEngine`, `ConditionsService`, `BuildModel`, `FindModel` and `ConditionsModel` | **Mon 7 Dec 2026, 6:20 PM** in Moab (`2026-12-08T01:20:00Z`), location Moab `38.5733,-109.5498` |
| 07, 08, 12 | `GoSample.leaveSoon` in `IterGoActivity/GoSnapshotSamples.swift` (trip "Canyonlands Weekend"), with its windows corrected to the light engine's (E23) | **Sat 24 Oct 2026, 4:17 PM** MDT (today the fixture's own clock is 4:30 PM) |
| 15 to 20 | The trip-costs team's Montana fixture (section 6), not the repository's code; 20 is its mixed-price state | **Sat 12 Jun 2027, 7:30 AM** MDT |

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

**The Next Trip card's three lines** (DESIGN 2.1; frames 02, 03). The trip starts tomorrow, so they show, and they are Tue 8's Day pane figures (section 4):

| Line | Reads | From |
|---|---|---|
| Tomorrow's drive | 7 min · 5.1 mi · leave 8:47 PM | Tue's one leg, Horseshoe Bend → Lodging in Page: shown 7 min, 8,143.8 m = 5.1 mi; the day's first Leave is that leg's, 8:47 PM (the trip has no start place, so Horseshoe Bend itself has no leave) |
| Tomorrow night | Lodging in Page | Tue's lodging stop; no price |
| Light here | Night 6:31 PM · in 11 min, compact chip 38 | Your location is Moab, exactly the coordinate of Lodging in Moab, whose dump line for Mon 7 Dec reads `night 18:31-21:31 score=38 conf=high`. 6:20 PM to 6:31 PM is 11 min |

Saved places, with the place's own window tomorrow (the day chip reads "Tomorrow" because every daylight window of 7 Dec has passed). Drive figures are `Leg.estimate` from Moab (straight line × 1.3 at 70 km/h), which is what `SampleRouting` returns. **Every sample drive is an estimate, so a row shows it as "about 38 min drive" with no distance** (DESIGN 6.1); the road-distance column is what the estimate holds and appears only on the trip's timeline rows, which are labelled "Estimated", in tenths of a mile (section 4).

| Place | Locality | Category | Window tomorrow | Starts | Score | Drive | Road distance |
|---|---|---|---|---|---:|---|---|
| Mesa Arch (pinned; folder Desert Favourites) | Canyonlands National Park, UT | desert | Sunrise (golden morning) | 7:24 AM | 58 | 38 min | 44.8 km = 28 mi |
| Delicate Arch (folder) | Arches National Park, UT | desert | Golden hour (golden evening) | 4:14 PM | 31 | 22 min | 25.3 km = 16 mi |
| Goblin Valley | Goblin Valley State Park, UT | desert | Golden hour (golden evening) | 4:20 PM | 46 | 1 h 52 min | 130.8 km = 81 mi |
| Horseshoe Bend (folder) | Page, AZ | landscape | Sunrise (golden morning) | 7:26 AM | 85 | 4 h 45 min | 332.0 km = 206 mi |
| Tunnel View | Yosemite National Park, CA | landscape | Golden hour (golden evening) | 3:59 PM PST | 58 | 16 h 32 min | 1,157 km = 719 mi |

The window column names the window as the app does (`LightText`): a place whose session is golden evening reads **Golden hour**, whatever its intent ("Sunset" is the intent, and the sun event on the place card's Sun and moon module). Goblin Valley's and Tunnel View's rows read "Sunset" until 22 December (REVIEW-5 note 8); no frame printed it, since a row's chip shows the window's symbol, not its name.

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

Trip header: Days **4 · 3 nights** (every night before the last day; Friday's night, the last day's, has no stay and is not counted; two of the three have a stay: DESIGN 2.5, Nights); driving **9 h 55 min** (the eight legs as shown: 7 + 133 + 188 + 22 + 38 + 57 + 126 + 24 min; the engine's own sum is 35,807 s, 9 h 57 min); distance **432.7 mi**, the sum of the eight legs' tenths (5.1 + 96.6 + 136.5 + 16.3 + 27.8 + 41.0 + 91.5 + 17.9; the legs' 696,304 m converted on its own happens to give 432.7 too, but the rule is the sum of the legs as shown: DESIGN 6.1); all drives estimated. A leg's metres are `Leg.estimate`'s (straight line × 1.3 between the seed's coordinates, by `Coordinate.distance`); each one's seconds at 70 km/h equal the dump's to the second, so the tenths are exact. By day: Tue 5.1, Wed 249.4, Thu 68.8, Fri 109.4 mi. **Costs bar** (sample mode has no vehicle and no prices): Fuel "–" with Choose Vehicle, Lodging "–" with "2 nights · 2 unpriced", Total "–". Day strip: Tue 8 (2 stops, best 68), Wed 9 (3 stops, best 79), Thu 10 (2 stops, best 82), Fri 11 (2 stops, best 81). Moon on Thu: 4%.

Day 3 is two light stops after a night at Lodging in Moab (stop 5, fixed arrival 9:30 PM on Wed). "Engine today" is `Scheduler.schedule` as it stands. "Drawn" applies E21: leave-by = park-by − margin − drive, with margin = 300 s + 10% of the drive.

| # | Row | Engine today | With E21 | Drawn |
|---|---|---|---|---|
| | Leave Lodging in Moab (`leaveBy`) | 06:17:25 | 06:17:25 − 8 min 50 s = 06:08:35 | 6:08 AM, "Latest time to leave" |
| | Drive | 2,302 s (38 min 22 s), 44.8 km (44,764 m) | | 38 min · 27.8 mi (6:08 to 6:46) |
| | Park, leaving at leave-by | | 06:08:35 + 38:22 = 06:46:57 | 6:46 AM |
| | Margin | none | 300 + 230.2 = 530.2 s (8 min 50 s) | 9 min (6:46 to 6:55) |
| | Park by, walk in starts (`arriveBy`) | 06:55:47 | 06:55:47 | 6:55 AM, walk in 10 min |
| | Set up (`setUpBy`) | 07:05:47 | 07:05:47 | 7:05 AM, 20 min |
| 6 | Mesa Arch, sunrise window starts (`window.start`) | 07:25:47 | 07:25:47 | 7:25 AM; score 82 |
| | Free to leave (`departAt` = window end) | 08:07:06 | 08:07:06 | 8:07 AM |
| | **Spare** (`leaveBy` − previous `departAt`) | 21,661 s (6 h 01 min) | 13:57:28 − 08:07:06 = 21,022 s | 5 h 50 min (8:07 to 1:57), Fits |
| | Leave Mesa Arch (`leaveBy`) | 14:08:08 | 14:08:08 − 10 min 40 s = 13:57:28 | 1:57 PM |
| | Drive | 3,396 s (56 min 36 s), 66.0 km (66,039 m) | | 57 min · 41.0 mi (1:57 to 2:54) |
| | Park, leaving at leave-by | | 13:57:28 + 56:36 = 14:54:04 | 2:54 PM |
| | Margin | none | 300 + 339.6 = 639.6 s (10 min 40 s) | 10 min (2:54 to 3:04) |
| | Park by, walk in starts (`arriveBy`) | 15:04:44 | 15:04:44 | 3:04 PM, walk in 50 min |
| | Set up (`setUpBy`) | 15:54:44 | 15:54:44 | 3:54 PM, 20 min |
| 7 | Delicate Arch, golden hour starts (`window.start`, sun at +6°) | 16:14:44 | 16:14:44 | 4:14 PM; score 77 |
| | Window ends at sunset | 16:56:21 | 16:56:21 | 4:56 PM |
| | **Terrain** (`LightWindow.effectiveSpan`, from the stop's conditions report) | Mesa Arch: direct light from 07:34:01 (493 s after sunrise). Delicate Arch: direct light until 16:46:21 (600 s before sunset) | the same | Mesa Arch: "Sunrise · until 8:07 AM", "Ridge hides the first 9 min" (7:25 to 7:34 as displayed; the engine's 493 s is not rounded on its own), and the place card for that day reads "Sun clears the ridge at 7:34 AM, 9 min after sunrise". Delicate Arch: "Golden hour · until 4:46 PM", "Ridge hides the last 10 min" (4:46 to 4:56) (E24) |

- The leave from the lodging has no spare figure and no fit word: the engine does not check a departure after an overnight stay.
- Driving by day, each the sum of the durations shown: Tue 7 min, Wed 343 min (5 h 43 min), Thu 95 min, Fri 150 min (2 h 30 min); 595 min in all, which is the trip's 9 h 55 min. The engine now reports exactly these.
- **Thu's Day pane:** "Day 3 · Thu, Dec 10", "Lodging in Moab → Delicate Arch"; Leave 6:08 AM (the day's first Leave row), Arrive 2:54 PM (Delicate Arch's Park row), Driving 1 h 35 min, Distance 68.8 mi (27.8 + 41.0); Stops 2, Fuel, Lodging and Day total "–"; flags No place to stay (Thursday night has no lodging stop) and Drives estimated; "Moon 4%" under the light bar.
- Day driving on Thu: 38 + 57 = **1 h 35 min**. This assumes E8. Today the scheduler also drives Delicate Arch to the Friday fuel stop on Thursday (4:56 PM to 7:02 PM), which would make Thursday 3 h 41 min.
- With E21, Go's leave-by for these legs is the same instant as the plan's: 6:08 AM and 1:57 PM.
- **The sample trip has no tight leg.** "Fuel in Hanksville" is a waypoint with no fixed time. Today the scheduler chains it from Thursday (`leaveBy = freeAt`, a spare of 0: leave Delicate Arch 4:56 PM Thu, arrive 7:02 PM). Under E8 (a) and E21 it opens Friday and is timed backward from Goblin Valley with the margin, so it is drawn as a planned stop (DESIGN 4.4, 6.4): its time is its arrive-by with no "about", the Park row carries the margin, and the leave into it reads "Latest time to leave", the first leave of a day, with no fit word and no spare. Friday is the last table of this section. Tight and Does not fit are drawn in frame 13 and exist in `BuildPreviewData.canyonCountry(.driveDoesNotFit)`.

The day's light bar takes its morning from the first light stop and its evening from the last (E7):

| | Civil dawn | Sunrise | Sun at +6° | Sun at +6° | Sunset | Civil dusk |
|---|---|---|---|---|---|---|
| Mesa Arch, Thu 10 Dec (morning half) | 6:56 AM | **7:25 AM** | 8:07 AM | 4:17 PM | 4:58 PM | 5:28 PM |
| Delicate Arch, Thu 10 Dec (evening half) | 6:55 AM | 7:25 AM | 8:06 AM | 4:14 PM | **4:56 PM** | 5:26 PM |

The eight legs of the trip under E21 and E8 (leave-by, park time at leave-by, minutes shown):

| Leg | Drive | Leave by | Park | Shown | Metres | Tenths shown |
|---|---|---|---|---|---:|---:|
| Horseshoe Bend → Lodging in Page | 418 s | Tue 8:47 PM | 8:54 PM | 7 min | 8,144 | 5.1 |
| Lodging in Page → Monument Valley | 7,994 s | Wed 4:30 AM | 6:43 AM | 133 min | 155,440 | 96.6 |
| Monument Valley → Dead Horse Point | 11,294 s | Wed 12:22 PM | 3:30 PM | 188 min | 219,607 | 136.5 |
| Dead Horse Point → Lodging in Moab | 1,345 s | Wed 9:00 PM | 9:22 PM | 22 min | 26,166 | 16.3 |
| Lodging in Moab → Mesa Arch | 2,302 s | Thu 6:08 AM | 6:46 AM | 38 min | 44,764 | 27.8 |
| Mesa Arch → Delicate Arch | 3,396 s | Thu 1:57 PM | 2:54 PM | 57 min | 66,039 | 41.0 |
| Delicate Arch → Fuel in Hanksville | 7,573 s | Fri 12:44 PM | 2:50 PM | 126 min | 147,269 | 91.5 |
| Fuel in Hanksville → Goblin Valley | 1,485 s | Fri 3:28 PM | 3:52 PM | 24 min | 28,876 | 17.9 |

Fri 11 Dec under E8 (a) and E21, from Goblin Valley's set-up (16:00:17; no walk-in recorded) backward. No frame draws it; K5 renders it. **When wave 2R passes the day settings into the scheduler (E25), Friday is re-timed forward from the 8:00 AM day start, as the trip-costs test `SchedulerDayStartTests` pins it: leave Delicate Arch 8:00 AM ("Day start"), 2 h 6 min, Fuel in Hanksville 10:06 AM (8:00 + 126 min; shown "about 10:06 AM"), 20 min stop, free from 10:26 AM; Goblin Valley's leave-by stays 3:28 PM, so the spare is 5 h 2 min (10:26 AM to 3:28 PM). A second test pins today's backward day (12:44 PM, 3:08 PM, 3:28 PM) when no start is passed. This sheet is regenerated in that wave.**

| # | Row | With E8 (a) and E21 | Drawn |
|---|---|---|---|
| | Leave Delicate Arch (`leaveBy`) | 15:08:03 − 17 min 37 s − 2:06:13 = 12:44:13 | 12:44 PM, "Latest time to leave" |
| | Drive | 7,573 s (2 h 06 min 13 s), 147.3 km (147,269 m) | 2 h 6 min · 91.5 mi (12:44 to 2:50) |
| | Park, leaving at leave-by | 12:44:13 + 2:06:13 = 14:50:26 | 2:50 PM |
| | Margin | 300 + 757.3 = 1,057.3 s (17 min 37 s) | 18 min (2:50 to 3:08) |
| 8 | Fuel in Hanksville, arrive-by (its leave-by − its 20 min dwell) | 15:08:03 | 3:08 PM, no "about"; 20 min stop |
| | Leave Fuel in Hanksville (`leaveBy`) | 16:00:17 − 7 min 28.5 s − 24:45 = 15:28:03 | 3:28 PM |
| | Drive | 1,485 s (24 min 45 s), 28.9 km (28,876 m) | 24 min · 17.9 mi (3:28 to 3:52) |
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
| Drive | 4,800 s live, 82 km, as of 1 min 30 s ago | 1 h 20 min · 51.0 mi, live (82,000 m = 50.95 mi, in tenths inside a trip) |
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

## 6. Montana Loop, the road sample (frames 15 to 20)

**These figures are the trip-costs team's fixture (its PLAN.md 2.8.3 and 2.13.4, case A), not the repository's code; they are confirmed when that team's `IterCostsTests` and E25 tests are green.** Every sum below was re-checked by hand for this sheet and reconciles.

**Launch.** `-IterNow 2027-06-12T07:30:00-06:00 -IterSeedTrip montana` (the rig worker's switch, wave 2R): **Sat 12 Jun 2027, 7:30 AM MDT**, the trip's first day, before its 8:00 AM day start. The device is on Mountain time, as for Canyon Country, so a Pacific time carries "PDT".

**The trip.** "Montana Loop", Sat 12 – Sun 13 Jun 2027: Days "2 · 1 night" (the night of Jun 12; no stay covers the last day's night, Jun 13: Spokane is a rest stop). Start place Great Falls (47.50024, −111.30081, America/Denver). Vehicle 2023 Toyota Camry LE/SE, regular gasoline, 28 city · 39 highway · **32 combined** (the basis used). No typed price: every leg takes the regional average.

**The regional average is a seeded sample figure**, as every sample figure is (sample mode never fetches): regular gasoline, EIA Rocky Mountain (PADD 4), **$3.098, week of Mon, Jun 7, 2027**, published Tue, Jun 8, 5 days old at the sample's clock, so it reads "week of Jun 7" with no year. **It is not a value EIA published.** EIA's own figure for the week of 2026-12-14 ($3.098 regular, Rocky Mountain, fetched 2026-12-21) belongs to the parser's fixture test, not to this sample. (The trip-costs PLAN's case A dated the sample's average Dec 14, 2026, 180 days before the sample's clock and past the 35-day limit of DESIGN 6.6, so the lead gave the sample its own week.) With that week the figure is usable through the 35th UTC day after its week's date (day 35 used, day 36 not; DESIGN 6.6): week of Mon, Jun 7, 2027: used until Tue, Jul 13, 2027, 00:00 UTC (Mon, Jul 12, 6:00 PM MDT), Unix second 1,815,436,800; from that instant a leg would take order 4. Every leg starts in Montana or Idaho, both covered only by PADD 4. A typed price shown anywhere in this sample is dated inside its own time ("entered Jun 11").

**The stops.** Day 1: Logan Pass (Sight, 120 min), Lodge at Whitefish Lake (Lodging, 1 night, WF-2231, $189.00; the lodging stop's place is the lodge, since `stayName` is not stored). Day 2: Libby (Fuel, 15 min), Kootenai Falls (Sight, **skipped**), Sandpoint (Waypoint, Idaho, Pacific time), Spokane (Rest, 0). Numbers on the spine and the map: Logan Pass 1, the lodge 2 (a bed), Libby 3, Sandpoint 4 (the waypoint symbol), Spokane 5; Kootenai Falls none.

**The legs** (the fixture's metres and seconds; a leg's tenths are its metres converted once and rounded half up; gallons in tenths are the tenths of a mile ÷ 32, half up; a leg's cents are its gallons × 3,098 thousandths ÷ 100, half up):

| Leg | Day | Metres | Seconds | Shown | Tenths of a mile | Gallons | Fuel |
|---|---|---:|---:|---|---:|---|---:|
| Great Falls → Logan Pass | 1 | 281,635 | 13,500 | 3 h 45 min · 175.0 mi | 1,750 | 55 → 5.5 gal | 1,704 → $17.04 |
| Logan Pass → Lodge at Whitefish Lake | 1 | 93,986 | 5,340 | 1 h 29 min · 58.4 mi | 584 | 18 → 1.8 gal | 558 → $5.58 |
| Lodge at Whitefish Lake → Libby | 2 | 144,197 | 5,820 | 1 h 37 min · 89.6 mi | 896 | 28 → 2.8 gal | 867 → $8.67 |
| Libby → Sandpoint (bridging Kootenai Falls) | 2 | 169,464 | 7,260 | 2 h 1 min · 105.3 mi · Enters PDT (−1 h) | 1,053 | 33 → 3.3 gal | 1,022 → $10.22 |
| Sandpoint → Spokane | 2 | 117,321 | 5,100 | 1 h 25 min · 72.9 mi | 729 | 23 → 2.3 gal | 713 → $7.13 |

**One leg by Summary's foot** (DESIGN 2.12, R13-8; the vector the trip-costs tests pin): 175.0 mi, 32 mpg, $3.098 → 175.0 ÷ 32 = 5.46875, rounded to a tenth, **5.5 gal** → 5.5 × $3.098 = $17.039, rounded to the cent, **$17.04** (1,704 cents, not the 1,694 that multiplying the unrounded 5.46875 gal would give).

**The times** (E25: each day starts at 8:00 AM in the zone it starts from; every stop is a flexible stop timed forward, so its time is "about", it has no Arrive row, and its Leave rows read "Day start" or "No fixed arrival"; DESIGN 4.4, one instant, one row). Sandpoint has no stop length (`"dwellMin": 0` in the fixture), so it has no Leave row: the drive to Spokane follows its module. Libby is day 2's only stop with time spent at it (15 min).

| Day | Row | Time |
|---|---|---|
| Sat 12 | Leave Great Falls ("Day start") | 8:00 AM |
| | Logan Pass, about (225 min) | 11:45 AM; leave 1:45 PM (120 min) |
| | Lodge at Whitefish Lake, about (89 min) | 3:14 PM |
| Sun 13 | Leave Lodge at Whitefish Lake ("Day start") | 8:00 AM |
| | Libby, about (97 min) | 9:37 AM; leave 9:52 AM (15 min) |
| | Kootenai Falls | Skipped: no time |
| | Sandpoint, about (121 min; 11:53 AM MDT) | 10:53 AM PDT; no time spent, no Leave row |
| | Spokane, about (85 min: 10:53 AM + 85 min) | 12:18 PM PDT |

**The trip's figures, and how they reconcile.**

| | Day 1 | Day 2 | Trip |
|---|---|---|---|
| Driving | 225 + 89 = 314 min = 5 h 14 min | 97 + 121 + 85 = 303 min = 5 h 3 min | 617 min = **10 h 17 min** |
| Distance | 175.0 + 58.4 = **233.4 mi** | 89.6 + 105.3 + 72.9 = **267.8 mi** | **501.2 mi** |
| Gallons | 5.5 + 1.8 = 7.3 gal | 2.8 + 3.3 + 2.3 = 8.4 gal | **15.7 gal** |
| Fuel | 17.04 + 5.58 = **$22.62** | 8.67 + 10.22 + 7.13 = **$26.02** | **$48.64** |
| Lodging | $189.00 (the night of Jun 12) | – (no stay covers the night of Jun 13) | **$189.00** ("1 night") |
| Total | **$211.62** | **$26.02** | **$237.64** |

**What the screens read** (frames 15 to 19):
- Header: Dates "Jun 12 – 13"; Days "2 · 1 night"; Driving "10 h 17 min"; Distance "501.2 mi". Start Trip shows (the first day is today), so Trip Settings is at the start of the readiness row; readiness "Sample data · forecasts for all 5 stops" (sample conditions answer for any place; the skipped stop is not counted). The fixture's legs are routed, not estimates: no "drives estimated", and each drive row's basis reads "Sample".
- Costs bar: Fuel "$48.64" ("15.7 gal"), Lodging "$189.00" ("1 night"), Total "$237.64"; Gas price "EIA Rocky Mountain average, week of Jun 7"; Your price empty ("Add"). One source prices every leg, so the Costs bar is the only place on the trip screen that names it (DESIGN 6.6, R7-2): no Day pane and no drive row repeats it.
- Day 2's timeline (frame 15): 8:00 AM Leave Lodge at Whitefish Lake, "Day start"; drive "1 h 37 min · 89.6 mi" over "2.8 gal · $8.67 at $3.098"; Libby (3), about 9:37 AM, "no fixed time · 15 min stop"; 9:52 AM Leave Libby, "No fixed arrival"; Kootenai Falls, skipped; drive "2 h 1 min · 105.3 mi" over "3.3 gal · $10.22 at $3.098" and "Enters PDT (−1 h)"; Sandpoint (4), about 10:53 AM PDT, "no fixed time"; drive "1 h 25 min · 72.9 mi" over "2.3 gal · $7.13 at $3.098"; Spokane (5), about 12:18 PM PDT. Each instant appears once.
- Day 2's pane: "Day 2 · Sun, Jun 13", "Lodge at Whitefish Lake → Spokane"; Leave 8:00 AM; Arrive about 12:18 PM, "PDT" under it on a phone; Driving 5 h 3 min; Distance 267.8 mi; Stops 3 ("1 skipped"); Fuel $26.02 ("8.4 gal"); Lodging –; Day total $26.02; no gas line (one source for the trip); no flags. No light bar and no Moon caption: the day has no Photo stop.
- Day 1's pane (Summary): "Great Falls → Lodge at Whitefish Lake"; Leave 8:00 AM; Arrive about 3:14 PM; Driving 5 h 14 min; Distance 233.4 mi; Stops 2; Fuel $22.62 ("7.3 gal"); Lodging $189.00; Day total $211.62.
- Summary: Vehicle "2023 Toyota Camry LE/SE · 32 mpg combined"; Economy Combined 32, Highway 39, Custom; the source row "EIA Rocky Mountain average · $3.098" over "week of Jun 7 · legs 1–5"; the totals row 501.2 mi, 10 h 17 min, $48.64, $189.00, $237.64 (on a phone the Driving column goes first, by StatTable's narrow rule); Lodging "Lodge at Whitefish Lake · 1 night · $189.00"; the foot's EIA line "Source: U.S. Energy Information Administration, published Tue, Jun 8".
- Sandpoint's three distances: "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls" (105.3; 89.6 + 105.3; 175.0 + 58.4 + 89.6 + 105.3).
- Go's Fuel module on the leg from Logan Pass: "1.8 gal · $5.58 at $3.098", "EIA Rocky Mountain average, week of Jun 7".
- With a typed price of $3.199 (the trip's own, or Siri's "Set the gas price"), the fuel is $50.23, the sum of the five rounded legs (1,759 + 576 + 896 + 1,056 + 736 cents), though 15.7 gal × $3.199 is $50.22 (DESIGN 6.1).

**The mixed-price state (frame 20, drawn for the builder; not the default).** `-IterSeedTrip montana` seeds case A above. Frame 20 is case C's figures (the trip-costs PLAN 2.13.4) with case A's source for legs 1 to 3: **no trip price**; legs 1 to 3 on the seeded EIA week of Jun 7 at $3.098; Libby's own price, **$3.199, entered Jun 11** (typed on its card, Price here; dated inside the sample's time, the day before the trip), prices legs 4 and 5, the legs from Libby on (6.6 order 1). PLAN's case C has the trip price $3.098 typed instead of the average; the cents are the same.

| Leg | Gallons | Price and source | Cents |
|---|---|---|---:|
| 1 Great Falls → Logan Pass | 5.5 | $3.098 · EIA Rocky Mountain average, week of Jun 7 | 55 × 3,098 = 170,390 → 1,704 |
| 2 Logan Pass → Lodge at Whitefish Lake | 1.8 | $3.098 · EIA | 18 × 3,098 = 55,764 → 558 |
| 3 Lodge at Whitefish Lake → Libby | 2.8 | $3.098 · EIA (it starts before Libby) | 28 × 3,098 = 86,744 → 867 |
| 4 Libby → Sandpoint | 3.3 | $3.199 · Libby, entered Jun 11 | 33 × 3,199 = 105,567 → 1,056 |
| 5 Sandpoint → Spokane | 2.3 | $3.199 · Libby, entered Jun 11 | 23 × 3,199 = 73,577 → 736 |

Day 1: 1,704 + 558 = **$22.62**, Day total **$211.62** (one source: EIA). Day 2: 867 + 1,056 + 736 = **$26.59**, Day total **$26.59** (two sources). Fuel 2,262 + 2,659 = **$49.21** (15.7 gal); Lodging **$189.00**; Total **$238.21**. Every sum reconciles.

What frame 20 reads (day 2): the Costs bar Fuel "$49.21" ("15.7 gal"), Lodging "$189.00", Total "$238.21", "Gas prices  2 sources"; Day 2's pane Fuel "$26.59" ("8.4 gal"), Day total "$26.59", "Gas prices  2 sources"; the drive from the lodge "2.8 gal · $8.67 at $3.098" over "EIA Rocky Mountain average, week of Jun 7"; the drive from Libby "3.3 gal · $10.56 at $3.199" over "Libby, entered Jun 11" and "Enters PDT (−1 h)"; the drive from Sandpoint "2.3 gal · $7.36 at $3.199" over "Libby, entered Jun 11". Day 1's pane (Summary, not drawn in frame 20) reads "Gas price  EIA Rocky Mountain average, week of Jun 7", Fuel $22.62. Summary's block would list "EIA Rocky Mountain average · $3.098" over "week of Jun 7 · legs 1–3", and "Libby · $3.199" over "entered Jun 11 · legs 4–5".

**Nights, checked against the rule of DESIGN 2.5 (R8-1, R8-2).** Neither sample has a stay on its last day's night, so no figure moves: Canyon Country 3 nights (4 − 1 + 0), Lodging caption "2 nights · 2 unpriced", Thursday flagged "No place to stay" (a night before the last day); Montana 1 night (2 − 1 + 0), Lodging $189.00, day 2's Lodging "–" with no flag. The stay that runs past the trip (a 3-night Whitefish booking at $567.00) is DESIGN 2.12's worked example, not a sample state: Days "2 · 2 nights", Lodging $378.00 (18,900 + 18,900 cents; the night of Jun 14, 18,900 cents, in no total), Total $426.64, day totals $211.62 and $215.02.

