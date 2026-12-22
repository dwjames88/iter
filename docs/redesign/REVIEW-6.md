# REVIEW-6: the road-trip cost code as merged (independent, read only)

**Tip reviewed:** `rebuild` bc6a53b6, diff range 12a1349d..bc6a53b6. Written 2026-12-22, from about 04:58Z.
**Nothing was built, run or tested.** Every finding comes from reading. A claim about runtime behaviour is marked INFERRED. PROVED BY READING means the code path or the arithmetic is fully determined by the source quoted.

**Read fully:**
- `IterCosts/Costs/*` (CostInputs, ThreeDistances, FuelRegions, TripCosts, TripCostSummary, TripCostInputs, FuelPriceResolver, CostsText), `IterCosts/Garage/*` (EPACatalog, Vehicle) and `IterCosts/Regions/StateOutlines.swift`.
- `IterFeatures/Costs/*`: AppContainer+Costs, CostsStoring, InMemoryCostsStore, RegionalPrices, TripCostBasis, CostFields, PriceInput, DayScheduleFacts, TripCostsModel (+Fetch, +Go, +Summary), the spoken half of CostsWords, and CostsPreviewData.
- `IterSources/Providers/FuelPriceProviding.swift` and `IterSourcesLive/EIA/*` (provider and mapping).
- The diffs of SourceCatalogue, Attribution, SourceDescriptor, SourceHTTP and Provenance, `SourceError.wrap`, and SourceCache's blob path.
- The E25 diff of Scheduler.swift and ScheduleTypes.swift.
- Tests read fully: RoundingTests, PropertyTests, FuelPriceAreaTests, the EIA provider half of EIATests, and the makeCostsStore tests. Test names and pinned values were read in FuelPriceTests, CostsStayNightsTests, CostsTripModelTests, CostsTripFetchTests, EPABundleTests, StateOutlinesTests and SchedulerDayStartTests.

**Data checked by sample:**
- `years.json`.
- The head of `MANIFEST.json`.
- `state-outlines.json`.
- One year file (2025): I decompressed it to my scratch directory with `compression_tool` and counted its kind and fuel strings. The field names match `RawRow`.

**Read by diff only:** SettingsModel. In the secondary folders (IterFeatures/Go, App, Build and IterScreens/Panel), every commit in the range is from the lead's own workers (legs, shell), not from the cost team, so nothing there is reviewed here.

**Not read:**
- CostsDisplayValues.swift (value structs only; grep showed no logic or traps).
- The first 240 lines of EIATests (the parser cases).
- The 3,000-point state fixture.
- The web-differential fixtures.
- The bodies of most IterFeaturesTests/Costs tests and SchedulerDayStartTests beyond their names and the lines cited.
- The other 43 EPA year files.

**A context fact the lead needs.** At bc6a53b6 none of this code is reachable from the app.
- Sources contains no caller of `makeTripCostsModel`, `makeCostsStore`, `EIAFuelPriceProvider(`, `EPACatalog(`, or of `schedule(…, days:)` with anything but `.none`.
- The only live effect is the three rows in Settings ▸ Sources & Credits (N6).
- So every rule below is verified in code and tests, not in the running app.

---

## Must fix

**R6-M1. Summary's formula foot does not describe the arithmetic. Followed as written, it gives different money than the screen shows.**
- **Where:** DESIGN.md:693 (2.12, Foot) and its word-for-word copy in `IterFeatures/Costs/TripCostsModel.swift:492-495`, shown by `TripCostsModel+Summary.swift:162`:
  ```swift
  "Fuel = each leg's distance \(electric ? "×" : "÷") \(economy) × that leg's price, rounded to the cent per leg; days and the trip add "
      + "the rounded legs; a leg with no price makes its day's and the trip's fuel '–'."
  ```
- **What the code does:** it rounds the gallons to a tenth before multiplying (`IterCosts/Costs/TripCosts.swift:97`, `roundDiv(miles10 * 100, mpg100)`). That is RP21 and DESIGN 6.1:1224 ("gallons from the shown tenths of a mile and the mpg, a fuel cost from the shown gallons…"). The foot leaves the gallon rounding out.
- **For the user:** on the Montana sample, his own check of the foot gives:
  - leg 1: 175.0 ÷ 32 × $3.098 = $16.94, where the row shows $17.04;
  - day 1: $22.59, where the screen shows $22.62;
  - the trip: $48.51, where the screen shows $48.64.
  So Summary prints a rule that the figures directly above it break, by up to 10 cents a leg. It breaks principle 11 ("Parts add up") and 2.5 acceptance 13 ("the price it was worked at is shown beside it").
- **The frames and SAMPLE-DATA are right.** They follow 6.1 (55 → 5.5 gal → 1,704 cents). Only the foot's words are wrong.
- **Fixes on:** the spec side first: rewrite 2.12's foot so it names the tenth-of-a-gallon (or tenth-of-a-kWh) step. Then the code string follows. Add a test that checks the foot against the arithmetic on one leg.
- PROVED BY READING (the arithmetic is worked below).

## Should fix

**R6-S1. EIA's descriptor sets no body cap, so the download is unbounded. An over-size body is caught only after it has been read in full.**
- **Where:** `IterSources/Registry/SourceCatalogue.swift:318`:
  ```swift
  policy: RequestPolicy(spacing: .seconds(1), maxConcurrent: 1, timeout: .seconds(20), maxRetries: 0),
  ```
  It has no `maxBodyBytes`. The only check is `IterSourcesLive/EIA/EIAMapping.swift:34`, `guard data.count <= maxBodyBytes, …`, which runs after `SourceHTTP` has buffered the whole body.
- **What the plan says:**
  - DESIGN 6.6 (d) and E26 set a 128 KiB cap.
  - BUILD-PLAN TC5 says "EIA's `maxBodyBytes` line follows E1".
  - E1 is merged (54ce161f).
  - E2's brief pins `maxBodyBytes: 131_072`.
- **What works today:** the over-size outcome itself is right. The body yields no figures, which counts as a failure and starts the 6-hour wait; it is never truncated.
- **For the user:** none today. Once E2 wires the provider, a hostile or broken response could be buffered whole in memory on a phone.
- **Direction:** add the one line before E2, and pin it in `EIATests.registration` (which checks `maxRetries` but not the cap).
- PROVED BY READING.

**R6-S2. An open trip asks EIA once per opening and grade. After an offline or empty answer it never asks again while it stays open.**
- **Where:** `IterFeatures/Costs/TripCostsModel+Fetch.swift:26-28` and `:45-47`:
  ```swift
  guard isOpen, case .live(let provider) = regional, let vehicle, vehicle.kind != .electric, vehicle.fuelGrade != askedGrade, …
  askedGrade = vehicle.fuelGrade
  …
  answered.insert(grade)
  ```
- **Why it never retries:** `askedGrade` is cleared only by `close()` or a change of grade.
- **The provider is built for the opposite.** It has a 60-second offline wait so that "re-costing on every keystroke offline makes no request each time" (6.6 (c)). With this model, no recompute ever reaches the provider again.
- **A second path to the same result:** a call that joins another grade's in-flight attempt is answered with that attempt's figures (`EIAFuelPriceProvider.swift:26-28`, documented as "its own grade is then tried on its next call"), and an open model makes no next call.
- **For the user:** he opens the trip without signal, or with a diesel truck while a regular fetch is in flight. The legs read "–" with Add Price and stay that way after coverage returns, until he leaves the trip and comes back. CostsTripFetchTests.askedOncePerGrade pins the current behaviour.
- **Direction:** let a recompute re-ask a grade whose last answer was empty. The provider already does the spacing.
- INFERRED (the model's behaviour over time; the code path is read).

**R6-S3. A connection that times out before reaching a server, or a cancelled request, starts the 6-hour wait instead of the 60-second one.**
- **Where:** `IterSourcesLive/EIA/EIAFuelPriceProvider.swift:72-77`:
  ```swift
  } catch {
      if SourceError.wrap(error) == .offline { … return kept }
  }
  ```
  `IterSources/Core/SourceError.swift:60-61` maps `.timedOut` to `.timedOut` and `.cancelled` to `.cancelled`, so neither is `.offline`. Both fall through to the "failed" marker (`:82-84`).
- **Why that is wrong:** `SourceHTTP`'s own race timer throws `URLError(.timedOut)` whether or not a connection was made. 6.6 (c) and (d) split the case: "never reached a server" waits 60 s, "timed out **after connecting**" waits 6 h. A weak or captive connection usually fails as a connect timeout.
- **For the user:** one bad moment of signal costs six hours of "–" on every average-priced leg.
- **Direction:** treat a timeout with no response (and a cancellation) as offline. EIATests.aTimeoutStartsTheSixHourWait currently pins the opposite.
- INFERRED (which errors a real weak connection produces).

**R6-S4. EIA failures are silent.**
- **Where:**
  - `EIAFuelPriceProvider.swift:69-77` drops every error that is not "offline" without a log line.
  - `EIAMapping.prices` (`EIAMapping.swift:33-40`) returns `[]` for an unparseable, non-UTF-8 or over-size body, also without a trace.
  - The only logger in the cost code is the state-outline one (`TripCostsModel.swift:58`, `:249-251`).
- **For the user:** if EIA changes its RSS or table layout (the parsers fail closed by design), every user's regional prices become "–" for good, retried every 6 hours. Neither the user nor a developer reading the logs can tell why.
- **Direction:** log once per failure kind and file (status, parse failure, cap), with no location (there is none in the request).
- PROVED BY READING.

**R6-S5. VoiceOver reads a price three ways, which Round 12's R12-8 forbids.**
- **What R12-8 requires:** one form, the value "3 dollars 9.8 cents per gallon", an empty field "none entered, per gallon". It overrides section 9's "3.098 dollars a gallon" and 4.4's "a gallon".
- **What `IterFeatures/Costs/CostsWords.swift` says:**
  - `:101-103` `spokenPrice` gives "3.098 dollars a gallon". It is used for the Costs bar and Day pane Fuel caption (`TripCostsModel.swift:330`) and for By Leg (`TripCostsModel+Summary.swift:115`).
  - `:112` gives "at 3 dollars 9.8 cents a gallon".
  - `:123` gives "no price, per gallon" for an empty field.
- **For the user:** a VoiceOver user hears one price in two numeric forms on the same screen.
- **Why it is behind:** the code predates round 12. Bring the three into line with R12-8.
- PROVED BY READING.

## Notes

**R6-N1.** The 7-day currency is inclusive at exactly 7 × 86,400 s.
- `EIAFuelPriceProvider.swift:89-91`: `now.timeIntervalSince($0) <= descriptor.cacheTTL.timeInterval`.
- EIATests:286 pins "no fetch at Monday 00:00:00".
- DESIGN 6.6 says a newer week is due "from Mon, Jun 14, 00:00 UTC".
- The two differ by one second. Harmless, but the spec and the test disagree. PROVED BY READING.

**R6-N2.** The fetch-time recency check is one day stricter than the use-time rule.
- `EIAMapping.swift:134-137` rejects a parsed week whose age exceeds 35 × 86,400 s, so a week fetched during day 35 is dropped.
- The resolver uses a figure through the end of day 35 (`FuelPriceResolver.swift:110`, `:163`).
- It only matters with no kept copy, when EIA has published nothing for five weeks. PROVED BY READING.

**R6-N3.** The Lodging caption can report more unpriced nights than nights.
- `nightsWithAStay` counts a shared night once (`TripCostInputs.swift:115-116`). `unpricedNights` counts it once per stay (`TripCosts.swift:29`).
- Two unpriced stays sharing a night in a 2-night span read "2 nights · 3 unpriced".
- The code documents this choice (`TripCostInputs.swift:33-34`). DESIGN 2.5 does not rule on it. PROVED BY READING.

**R6-N4.** The fuel-stop order assumes `trip.stops` is in trip order.
- `TripCostInputs.swift:82` passes `stopOrder: trip.stops.map(\.id)`.
- The scheduler re-sorts by day (`Scheduler.swift:73-77`). The resolver does not.
- This holds for every Trip that comes from the store (`RecordMapping.swift:167-171`, `:185`).
- A `Trip` value built elsewhere with a stop moved to an earlier day, but not to the front of the array, would let a later fuel stop price an earlier leg. PROVED BY READING (the risk is latent).

**R6-N5.** Much public surface has test callers only today: `EPACatalog`, `MoneyInput`, `DrivingLimit`, `CostsText.stayPrice` / `overBudget` / `stayDates` / `date` / `gradeName`, `FuelSettings.milli(fromDollars:)`, `TripCostInputs.legsPriced`, `FuelPriceResolver.sharedSource`, `tonight` / `nightLine` / `fuel(forDriveAt:)`, the vehicle writes, and `DaySettings` / `TripSchedule.dayFlags`. This is expected before wave 2R, but none of it has been exercised by a real host.

**R6-N6.** Settings ▸ Sources & Credits already lists the three new sources, though the app does not use them.
- The rows are "EIA weekly retail fuel prices" with a working switch ("Applies the next time Iter opens"), "EPA fuel economy data" and "Census state outlines 2025". `SettingsModel` builds its rows from `SourceCatalogue.all`, wired or not (`AppContainer+Live.swift:205`, `SettingsModel.swift:142-143`, `:166-169`).
- The app makes no EIA request and has no cost screen.
- 2.13's rule for the route rows ("a switch that changes nothing is not shown") would argue for hiding the EIA switch until E2. PROVED BY READING.

**R6-N7.** R12-5's "an emptied price field clears that price" is not in the model.
- `TripCostsModel.setYourPrice("")` reaches `PriceInput.parse`, whose empty input is unreadable (`PriceInput.swift:22`, `:72`). It returns `.invalid("Enter a price from $0.500 to $20.000")` and does not clear.
- The rule must live in the view (TC4, not merged), or the model should map empty to `clearYourPrice()`. PROVED BY READING.

**R6-N8.** `TripCostInputs.summary` is a computed property that reruns the whole arithmetic on each read (`TripCostInputs.swift:49`). `legsPriced(onDay:)` reads it on every call (`:62-65`). The model takes it once per recompute (`TripCostsModel.swift:220`), but `inputs` is public and a view that reads `inputs.summary` per row would redo it per row. PROVED BY READING.

**R6-N9.** The state-outline table is warmed by a detached task when the model is made (`TripCostsModel.swift:509`). A host that calls `update` at once makes the main actor wait on the same one-time initialiser (`StateOutlines.swift:31-39`). The cost is small: 732 KB copied, then 90,714 vertices checked. INFERRED.

**R6-N10.** The E25 scheduler change is well covered by 30 named tests and defaulted to `.none`. `DaySettings` is never passed by any caller, so nothing in the app moves (G3's condition holds by construction). Flags iterate dictionaries (`Scheduler.swift:265-267`, `:270-283`), but each day receives at most one `overDrivingLimit` and one `pastLatestArrival`, so each day's flag order is stable. PROVED BY READING.

**R6-N11.** FuelPriceAreaTests.everyStateOfEveryGradeLandsOnASeriesTheRealFilesCarry (`FuelPriceAreaTests.swift:63-90`) compares the chain to sets typed into the test (`:10-12`), not to the fixture files. The link to the real files is only EIATests' counts (19 regular, 11 diesel). That is a weaker check than A17's condition ("resolves to a series that exists in the saved fixture files").

**R6-N12.** No secret, API key, `nonisolated(unsafe)`, `@unchecked Sendable` (outside one test clock), `try!` or `fatalError` appears in the reviewed sources. The `preconditionFailure` calls in `CostsPreviewData.swift:120`, `:123` are on an in-memory preview store, not on bundled or network data. No SQL or predicate is built from strings. The EPA year cache (`EPACatalog.swift:62`) can grow to all 44 years, about 8 MB of JSON decoded into structs. It is bounded by the dataset.

---

## Rules verified

1. **Fuel price order, region from the bundled outlines, source named once: YES.**
   - Order 1 → 2 → 3 → 4: `FuelPriceResolver.swift:164-188`. A fuel stop of another grade is passed over to order 2, not reached back past (`:167-173`).
   - Chain state → sub-region → PADD → U.S., per grade from what EIA publishes: `FuelRegions.swift:41-72`. I checked the PADD and sub-region membership of all 51 against EIA's table.
   - "–" when none: `:187`. A leg's state comes from `StateOutlines.stateCode` (`TripCostsModel.swift:242-256`, `StateOutlines.swift:21-23`, `:31-39`): a bundled table, with no network and no geocoder.
   - Source named once: the Costs bar always (`TripCostsModel.swift:303`); Day panes only when the trip has several sources (`:404`, `:411`); drive rows only when their day has several (`:433`). Wording: `CostsText.swift:80-87`.
2. **Money exact in cents: YES.** All money is `Int`: cents, or thousandths of a dollar for a price. Rounding is half up on integers (`TripCosts.swift:40-42`). It happens **per leg only**, in three steps (`TripCosts.swift:96-101`):
   - metres → tenths of a mile;
   - tenths of a mile → tenths of a gallon (or kWh);
   - tenths of a gallon × price → cents.
   Days sum their legs' rounded cents (`:16-24`) and the trip sums the days (`:25-31`), so a day's and the trip's fuel always equal the sum of the figures shown above them. Lodging splits a stay's total into whole-cent shares, the remainder one cent each to the earliest nights (`TripCostInputs.swift:103`). The shares of a stay wholly inside the trip sum to its total. Day total = day fuel + day lodging (`TripCostSummary.swift:46`). Trip total = trip fuel + priced lodging (`TripCosts.swift:30`), so the day totals sum to the trip total. Doubles appear only for mpg and kWh per 100 mi, turned into integer hundredths before any arithmetic (`TripCosts.swift:50-53`). Display goes through `Decimal` (`CostsText.swift:241-247`). One exception sits outside the code: the printed formula (R6-M1).
3. **35 whole UTC days, boundary 1,815,436,800, "latest available" from day 10: YES.** `FuelPriceResolver.swift:108-110` (`10 * 86_400`, `36 * 86_400`), `:163` (`< unusedFrom`), `:184` (`>= lateFrom`). Seconds since a midnight-UTC Monday are whole UTC days. Weeks are midnight UTC by construction (`EIAMapping.swift:118-121`, `:174-181`). I checked the dates with `date -u`:
   - 1,812,326,400 = Mon 2027-06-07 00:00Z;
   - 1,815,436,800 = Tue 2027-07-13 00:00Z, exactly 36 days later;
   - 1,813,190,400 = Thu 2027-06-17 00:00Z, day 10.
   Both edges are pinned (FuelPriceTests:151-152).
4. **EIA switchable, on by default; 60 s after offline or a lost connection, otherwise 6 h; over-cap is an error: PARTLY.**
   - Switch: `.fuelPrice` is in the switchable kinds (`SettingsModel.swift:142-143`). It is on by default because `enabledByDefault` defaults to true (`SourceDescriptor.swift:102`) and the descriptor does not override it. The model honours `.off` (`TripCostsModel+Fetch.swift:14`). Nothing yet maps the switch to `.off`, because E2 is not built.
   - Waits: 60 s and 6 h (`EIAFuelPriceProvider.swift:18-20`, `:95-99`). A lost connection counts as offline (`SourceError.swift:62-64`, `.networkConnectionLost`). A connect timeout and a cancellation get 6 h (R6-S3).
   - Over-cap: an error, never truncated, but only after a full download, because the descriptor has no `maxBodyBytes` (R6-S1).
5. **Nights, the last day's night counting when a stay covers it: YES.** `TripCostInputs.swift:104-105` puts every in-trip night on its day. `:117` gives `calendarNights = max(dayCount - 1, 0) + (slept.contains(dayCount - 1) ? 1 : 0)`. `:118` gives "No place to stay" only before the last day. Go's Tonight and Home's line drop the last day's night with no stay (`TripCostsModel+Go.swift:14`, `:25`).
6. **Nothing from Apple Maps persisted: YES (today).**
   - What the cost code keeps, all in memory:
     - his typed fields, in `InMemoryCostsStore` (`InMemoryCostsStore.swift:13-20`);
     - leg states keyed by coordinate (`TripCostsModel.swift:50`, `:254`);
     - stop names in `StopPrice` (`:198`);
     - `TripCostBasis`, which holds the distances (`TripCostBasis.swift:7`).
   - `TripCostInputs` is not `Codable` (`TripCostInputs.swift:8`).
   - The only thing written to disk is EIA's public-domain figures and the provider's wait markers, through `BlobCaching` (`EIAFuelPriceProvider.swift:74`, `:80`, `:83`; `mayStore: true` at `SourceCatalogue.swift:319`). Those writes are unwired today.
   - The one Apple field among the cost fields is `stayMapItemID`, a Place ID (`CostFields.swift:207`).
   - Provenance of each value:
     - distances and drive minutes: MapKit routes via `TripCostBasis`, memory only;
     - stop names: the trip's places;
     - prices, nights, cents and vehicles: his own;
     - regional figures: EIA;
     - states: Census, bundled;
     - vehicle ratings: EPA, bundled.
7. **Everything free: YES.**
   - Three fixed keyless HTTPS URLs on www.eia.gov (`EIAFuelPriceProvider.swift:40-46`): the RSS for regular and diesel, two `dnav` tables for midgrade and premium.
   - Plain GET, no query string, no key and no account. The descriptor's `key` defaults to `.none` (`SourceDescriptor.swift:100`).
   - The User-Agent is "Iter/<version>" only (EIATests.requestsCarryOnlyTheAppNameAndVersion).
   - No key, token or secret appears in source.
8. **`makeCostsStore()` nil for live containers: YES.** `AppContainer+Costs.swift:9` returns a store only when `dataMode == .sample && options.inMemoryStore`. CostsStoreTests:263-271 proves nil for live data and for sample data without the in-memory switch. No production code calls it, so nothing writes cost data to his real store.

## Arithmetic

**Legs.** The Montana fixture's metres are `CostsPreviewData.swift:67`: 281,635; 93,986; 144,197; 169,464; 117,321. The code's formulas (`TripCosts.swift:96-101`), all integer and rounded half up:
- tenths of a mile = round(m × 10,000 / 1,609,344);
- gallon tenths = round(tenths × 100 / 3,200), which is tenths ÷ 32;
- cents = round(gallon tenths × price in thousandths / 100).

| Leg | metres | tenths of a mile | gallon tenths | cents at 3,098 |
|---|---|---|---|---|
| 1 Great Falls → Logan Pass | 281,635 | 2,816,350,000 / 1,609,344 = 1,749.999 → **1,750** (175.0 mi) | 1,750 / 32 = 54.69 → **55** | 55 × 3,098 = 170,390 / 100 = 1,703.90 → **1,704** |
| 2 → Lodge at Whitefish Lake | 93,986 | 584.002 → **584** (58.4) | 18.25 → **18** | 55,764 → 557.64 → **558** |
| 3 → Libby | 144,197 | 895.999 → **896** (89.6) | 28.00 → **28** | 86,744 → 867.44 → **867** |
| 4 → Sandpoint | 169,464 | 1,053.0005 → **1,053** (105.3) | 32.91 → **33** | 102,234 → 1,022.34 → **1,022** |
| 5 → Spokane | 117,321 | 728.999 → **729** (72.9) | 22.78 → **23** | 71,254 → 712.54 → **713** |

**Days and trip at $3.098:**
- Day 1: 233.4 mi, 7.3 gal, 1,704 + 558 = **$22.62**.
- Day 2: 267.8 mi, 8.4 gal, 867 + 1,022 + 713 = **$26.02**.
- Trip: 501.2 mi, 15.7 gal, fuel **$48.64**, lodging **$189.00**, total **$237.64**.

**Mixed case (Libby's $3.199 prices legs 4 and 5):**
- Leg 4: 33 × 3,199 = 105,567 → **1,056**.
- Leg 5: 23 × 3,199 = 73,577 → **736**.
- Day 2: 867 + 1,056 + 736 = **$26.59**. Trip fuel: 2,262 + 2,659 = **$49.21**. Total: **$238.21**.
- The resolver gives Libby's price to legs 4 and 5 only. Libby is the third stop. `priced.first(where: { $0.position < position })` (`FuelPriceResolver.swift:167`) is true for the legs arriving at Sandpoint (stop 4) and Spokane (stop 5), and false for the leg into Libby.

**The lead's $22.60.** That is the day worked as one piece: 233.4 ÷ 32 × 3.098 = 22.596. The code does not do that. It rounds each leg twice, to a tenth of a gallon and then to the cent, and adds the legs.

**Verdict.** Every figure on frames 15, 16 and 20 and in SAMPLE-DATA section 6 is what the code prints. The code and the frames agree, and the trip-costs tests pin them (CostsTripModelTests.montanaCostsBar, mixedPricesFrame20; WorkedExampleTests). The one mismatch is the printed formula foot (R6-M1). Read literally, it gives a third set of figures:
- leg 1: 175.0 / 32 × 3.098 = 16.942 → $16.94;
- leg 2: 58.4 / 32 × 3.098 = 5.654 → $5.65;
- day 1: $22.59; day 2: 8.67 + 10.19 + 7.06 = $25.92; trip $48.51.

The must-fix is on the spec side (DESIGN 2.12's foot), and the code string follows it.

**The worked example of 2.12 also holds in code:**
- A 3-night stay at $567.00 gives shares of 18,900 × 3 (`TripCostInputs.swift:103`).
- inside = min(3, 2 − 0) = 2.
- Lodging $378.00; day totals $211.62 and $215.02, which sum to $426.64.
- Days "2 · 2 nights" (`:117`).
- The $50.23 case (a trip price of $3.199): 1,759 + 576 + 896 + 1,056 + 736 = 5,023. It matches SAMPLE-DATA line 289.

## Tests

| Rule | A test that would catch a regression | Gap |
|---|---|---|
| 1 Price order, region, named once | FuelPriceTests cases A to J and the source-naming tests (:303-397); FuelPriceAreaTests (chain, names); StateOutlinesTests (3,000 points against the JS reference, borders, offshore); CostsTripModelTests.mixedPricesFrame20 | The chain is checked against sets in the test, not the fixtures (R6-N11) |
| 2 Cents, rounding, parts add up | RoundingTests (half-up edges); PropertyTests (600 seeded trips against an independent `Decimal` oracle, days against legs, trip against days); WorkedExampleTests; WebDifferentialTests; CostsTripModelTests.summaryByLegSumsToTotals and twoStaysShareANight | No test ties the formula foot to the arithmetic (R6-M1) |
| 3 35 days, day 10 | FuelPriceTests:151-152 (both edges, to the second); CostsTripModelTests:260-266; CostsTripFetchTests:153-160 | None |
| 4 Switch, waits, cap | CostsTripFetchTests.offMakesNoRequest; EIATests: theFetchRuleAtItsBoundaries, offlineWaitsAMinuteAndAServerFailureThenSixHours, aTimeoutStartsTheSixHourWait, the 6-hour tests; the EIA oversize fixture through `EIAMapping` | Nothing pins EIA's `maxBodyBytes` (R6-S1); nothing tests that the Settings switch reaches the provider (E2 not built); no provider-level test with a real `URLError.networkConnectionLost` (only the mapping, SourceHTTPTests:166); the timeout test pins the behaviour R6-S3 questions |
| 5 Nights | CostsStayNightsTests (past the trip, uneven total, shared night, evening-before first night); CostsTripModelTests.stayPastTheTrip, spokaneStay, twoStaysShareANight | None |
| 6 No Apple Maps data kept | CostsTripModelTests.nothingStoredFromApple (store contents after every action) | No test that nothing reaches disk. Nothing can today; it becomes due with V6 (TC7) |
| 7 Free, keyless | EIATests.requestsCarryOnlyTheAppNameAndVersion (no query, User-Agent only, no contact) | None |
| 8 No store for live containers | CostsStoreTests:263-271 | None |

**Tests that cannot fail, or prove little:**
- RoundingTests:23 asserts floating-point facts (`33 / 4.4 < 7.5`). It documents why integer rounding is used and tests nothing of ours.
- FuelPriceAreaTests:63-90 is partly tautological (R6-N11).

Nothing else I read re-implements the formula under test. PropertyTests' oracle is independent `Decimal` arithmetic, not the code's `roundDiv`.
