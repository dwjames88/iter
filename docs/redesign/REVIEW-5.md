# Review 5: the map camera, the shell consolidation and MapSession's first layout

Reviewed 21–22 December 2026 at **a706319e** (read in `Iter-wt-c1`, detached at that commit; nothing in `Iter-rebuild` was touched).

**What was reviewed:** `git diff afbde8bf a706319e` without `docs/redesign` and `IterCosts`:
- (a) the camera merges 7e04c840 and 12a1349d;
- (b) the shell consolidation (864826bf): `IterShell`, `PanelPathSplit`, `AppNavigator`'s search moves and `back(from:)`, the hosted search bar's focus, `GoTrayHeightKey`, the iPad inspector's overlap, Go on the Mac;
- (c) `MapSession.swift` at 059e725a and 3e1ab1bd, with `MapSessionBeforeReadyTests`.

**Checked against:** DESIGN.md at a706319e: 1.3, 1.4, 3.2, 3.3, 3.6, 3.7, the R and L rows, and "Changes after the camera was fixed".

**How:**
- Read only. Nothing was built, tested or launched.
- Figures from the PNGs come from a throwaway pure-Python PNG reader. Positions are in points, with the PNG's pixels in brackets: iPhone 3x, iPad 2x.
- The two camera traces read are `Iter-wt-m1/build/shared/go-launch-trace.log` (today's Go shot) and `Iter-wt-land/build/camera2/k6-go-small.log`.

New findings: **Must fix 5 · Should fix 9 · Notes 8.**

---

## Must fix

### R5-M1. A fit on its way is still replaced by rule 5's pan, except for the first fit of a session

**Where:**
- `MapSession.swift:82`: `hasSettledSinceReady` is set at :148 and never reset.
- `:214–219`: `framingIsComing` treats the latest fit as "on its way" only while that flag is false.
- `:203–204`: otherwise `framingAreaChanged` runs `reveal`.
- `:289–296`: `issue` of the resulting `setCenter` replaces `releasedCommands` and sets `framed = nil`.

**Why it is wrong:** after the map's first settle following readiness, which happens within a second of every launch, a fit is never "on its way" again. 3e1ab1bd fixed the defect for the launch case only. The pan is worked out on the camera the fit is about to leave (`projection` is built from `visibleRegion`, the last settled region), and it runs in the fit's place:
- If the host has not yet run the fit, it never runs, because `releasedCommands` is now `[setCenter]`.
- If the fit is animating, the pan interrupts it at a zoom part-way through.
- Either way `framed` is nil, so nothing re-applies the fit. This contradicts 3.6: "a new fit replaces it". Rule 5 should act on the camera the fit leaves, not on the one before.

**Scenario 1 (Mac, inferred but likely every time; a session test can pin it):**
1. Launch Home. Click a saved pin on the right-hand third of the map. This runs `select(.map)`, with no move.
2. Click "Canyon Country" in the sidebar. `Shell2Map` runs `tripOpened()`, and the trip fit is released.
3. The inspector opens, and MainWindow2:78 runs `setInsets`.
4. `framingAreaChanged` finds the selected pin. `framingIsComing` is false (the flag is true, and the pin is not in the trip fit), so `reveal` pans, on the pre-trip camera, to uncover the pin from the inspector.
5. Expected: the trip is framed. Built: the trip fit is dropped or interrupted, and the camera sits beside the old pin.

**Scenario 2 (Go):**
1. Open a trip, zoom into day 3 (a gesture), then press Start Trip. The next stop is day 1's.
2. `Shell2Map:39–41` selects the stop and issues the Go fit.
3. The detent drops to small (iPhone), or the inspector closes (Mac). The resulting `setInsets` reveals the stop on the day-3 camera and replaces the Go fit.
4. This is the North-America class of failure that 059e725a and 3e1ab1bd fixed, for the second and later Go of a session.

**Smallest fix:**
- Track the serial the map last settled on (`CameraChange.commandSerial`, already sent by MapController+Delegate:82). Treat the latest fit as on its way while `lastSettledSerial < command.serial`, in place of `hasSettledSinceReady`.
- While any fit is on its way, `framingAreaChanged` re-applies the fit (`settleThenReframe`) and defers rule 5 to the fit's own settle, whether or not the fit shows the selected pin. In `cameraSettled`, for that serial, run the deferred reveal once.
- A fit the host skips (`fitTarget` returns nil for `onlyIfNeeded` or no room) never settles. The host should then report a settle with that serial, or the reveal waits for the next settle.

**Tests to add (MapSessionBeforeReadyTests, or a sibling suite):**
- A session that has settled once, then a selected pin, then `tripOpened()`, then insets that cover the pin. Expect `command?.reason == .tripOpened`, with no `.panelChanged` until a settle with the trip fit's serial.
- The same for Go after a settle.

### R5-M2. A window resize or rotation is reported as the user's move, so the framing ends instead of being applied again (inferred from the trace)

**Where:**
- `MapController+Delegate.swift:63–66, 80`: a region change with no command pending in `ProgrammaticMoveTracker` is `byUser` (`MoveTracker.swift:24–28`).
- `MapSession.swift:149–153`: a `byUser` settle after readiness sets `isFollowingGo = false`, sets `framed = nil` and cancels the settle.

**Evidence:**
- In `go-launch-trace.log`, the map's size change from zero (`t=979.198 size (402.0, 874.0)`) is followed 13 ms later by `settled … byUser true serial -`.
- The first-layout settle is a bounds change, and the host classes it as a gesture. That is why 059e725a had to exempt "the first settle ever".
- A later bounds change takes the same path. It is no longer the first settle, so it counts as a gesture.
- This is inferred from the trace and the code. It was not run.

**Scenario:**
- iPad with a trip framed: rotate, or resize the window in Stage Manager or Split View.
- Mac with a trip framed: drag the window's edge.
- Expected, per 3.6 "A framing holds" ("the window resized" is in the list): the framing is applied again after 250 ms.
- Built, inferred: the size-induced settle drops `framed`, so nothing is re-applied. On iPad, Go stops following on a rotation, which is not "a gesture".

**Why the tests pass:** `MapSessionFramingTests.theMapBeingResizedAppliesTheFramingAgainToo` (:479–486) calls only `viewportChanged`, never the `byUser` settle that the host sends with it. No `CameraFramingHostTests` test resizes a framed map.

**Smallest fix:**
- In the host, a region change that begins while `mapView.bounds.size` differs from the size at the last settle is not the user's. Keep `lastSettledSize`, compare in `regionWillChange`, and mark it programmatic with no serial.
- Add a host test: frame the app's trip, change `mapView.frame`, call `sizeChanged()`, spin. Expect `commandsRun == before + 1` and the trip framed in the new size.

### R5-M3. Mac: a second result opened while a card floats pushes the first card into the sidebar, and both show the second place

**Where:**
- `AppNavigator.swift:111–116`: `showPlace` appends unless the same id is already last.
- `Window2Layout.swift:30–38`: only the sidebar's last level floats; every other `.place` is a stack level.
- `SidebarPanel.swift:17–24`.
- `PanelRoot.swift:68–71`: every place page draws the one `find.card`.

**Scenario:**
1. Mac at 1280 × 820. Search "viewpoints near Canyonlands", then click Mesa Arch. Path `[.results, .place(M)]`; the card floats.
2. Click Dead Horse Point in the still-visible Results list. `ResultsView.swift:283–284` makes the path `[.results, .place(M), .place(D)]`.
3. D floats. `stackLevels` is `[.results, .place(M)]`, so the sidebar's `NavigationStack` pushes a docked card for M over the Results list.
4. That page draws `find.card`, which is D, so two copies of D are on screen. If M's page re-appears, `onAppear { models.openPlace(M) }` switches the floating card to M.
5. Close on the floating card pops D, and M floats again instead of the list coming back.

**Why it is wrong:**
- 1.4: the card floats, and docks only when the free map is under 620 pt.
- 2.4: Close steps back to the list the card was opened from.
- This was already present at afbde8bf, but the consolidation moved these files and no test opens a second card.

**Smallest fix:** while cards float, a floating card is a single slot. `showPlace` (and the sidebar's own pushes, such as See All) replaces a trailing `.place` in the sidebar part instead of appending. That could be a navigator flag set by the Mac shell, as `cardsInInspector` is. Add a hosted Mac test: two result rows in turn give `split.sidebar == [.results, .place(D)]`.

### R5-M4. More than one trip on the path; the Mac cannot close a trip; title, map and inspector disagree

**Where:**
- `AppNavigator.swift:119–122`: `showTrip` always appends.
- `PanelPathSplit.swift:21–24`: `trip` is the **first** `.trip` on the path.
- `Shell2.swift:39–47`: `openTrip`, which the map draws, is the **last**. `IterShellTests/Shell2Tests.swift:35` pins "last".
- `MainWindow2.swift:65–66, 79`: the title is `split.trip`.
- `TripInspector.swift:21–25`.
- `HomeView.swift:278`: `isOpenTrip = path.contains`, so every trip on the path shows as selected.

**Scenario (Mac):**
1. Open Canyon Country (A), then click Eastern Sierra Autumn (B) in the sidebar. The path is `[.trip(A), .trip(B)]`.
2. The inspector shows B as a level over A, with Back. The map shows B. The window title and the toolbar's Share subject are A. Both rows are highlighted.
3. Clicking A again appends a third level: `[.trip(A), .trip(B), .trip(A)]`. The path grows by one with every click.
4. The Mac has no way to close a trip:
   - `TripView` at the inspector's root has no bar.
   - The toolbar's inspector button only hides the inspector (`MainWindow2.swift:81, 126`). The trip stays on the path, on the map and in the title. Section 8's ⌥⌘I is not wired in the new shell, and it too would only hide.
   - So stacking is the only way to change trips.
5. iPad in landscape (sidebar shown) stacks the same way (`PadShell2.swift:94–103`).

**Why it is wrong:** 1.4 says "the open trip selected", and R11 makes the trip the inspector's root. One trip is open at a time.

**Smallest fix:**
- `showTrip(id)`: if another trip is open, `closeTrip()` first (its stops go with it, and the sidebar's levels stay). If the same trip is open, pop the inspector to its root.
- Make `openTrip` read `split.trip`, so there is one rule.
- How a trip is closed on the Mac is the lead's decision (question 1).

### R5-M5. Mac: the field's clear button (or Esc) over a card leaves the search, its results and the card

**Where:**
- `AppNavigator.swift:105–107`: `clearSearchField` ends the search only when `sidebarTop == .results`.
- `SidebarPanel.swift:63–65`: the Mac calls it after the binding has already emptied `find.text`.
- `AppNavigator.swift:61`: `sidebarTop` is the sidebar part's last level, which includes a floating or docked card.

**Scenario:**
1. Mac: search, then open Mesa Arch. Path `[.results, .place(M)]`; the card floats and the field is visible over Results.
2. Click the field's ⓧ. The text empties. `clearSearchField` sees `sidebarTop == .place(M)` and takes the `else` branch, where the text is already empty, so nothing happens.
3. Result: an empty field over the old results. The card and the map's result pins stay.
4. Return in the empty field then makes the path `[.results, .place(M), .results]` (`showResults`, :74–78), and M drops into the sidebar stack.

**Why it is wrong:**
- SidebarSearch's own comment says "The clear button (and Esc in the field) on Results ends the search."
- `clearSearch()` already removes everything from the first Results up, so the test should match that.

**Smallest fix:** `clearSearchField`: `if split.sidebar.contains(.results) { clearSearch(find) } else if !find.text.isEmpty { find.text = "" }`. Add a navigator test with a card over Results.

---

## Should fix

### R5-S1. Rule 1 runs again whenever the map view is re-mounted

**Where:**
- `Shell2Map.swift:19, 27`: `.task` calls `session.firstLaunch(…)` every time the view appears.
- `Shell2Root.swift:17–20`: switches between `PhoneShell2` and `PadShell2` on the size class. Each has its own `Shell2Map` (PhoneShell2:30, PadShell2:76).

**Scenario:** iPad, with a trip framed or the map dragged anywhere. Narrow the app in Split View or Stage Manager across the compact/regular boundary. The new `Shell2Map`'s task issues `.firstLaunch .setRegion` (the sample's or the live location at 60 km), and the camera jumps away.

**Why it is wrong:** 3.6 rule 1 is the *first launch of a window*.

**Fix:** make `firstLaunch` a no-op after the session's first camera (`lastCameraChange != nil`, or a flag). Alternatively, call it from `Shell2.init`, not the view.

### R5-S2. A pending results framing is lost to a rule 5 pan

**Where:** `MapSession.swift:292, 296`. `issue` cancels `settleTask` and, for a non-fit command, sets `framed = nil`. Rule 2's framing waits in `framed` and `settleTask` for 250 ms (`askForResultsFraming`, :229–240).

**Scenario (iPhone):**
1. Sheet at small. Tap a pin in the lower half; it is selected.
2. Tap the field (large), type, press Return. The sheet goes to medium.
3. The results arrive and the framing waits 250 ms.
4. The medium inset lands within that window (PhoneShell2's 150 ms task). `framingAreaChanged` reveals the covered pin with a `setCenter`, which cancels the wait and clears `framed`.
5. The search is never framed. Rule 2 says "always".

**Fix:** a rule 5 pan should not end a framing that has not been sent. Re-arm `settleThenReframe()` after the pan when `framed` was a pending `.searchSubmitted`, or keep `framed` and the task for a `.panelChanged` pan.

### R5-S3. The hosted Go tests were loosened past the fix and one assertion is vacuous

The assertions removed, and where their coverage went:

| Removed | Commit | Replacement |
|---|---|---|
| iOS `#expect(session.isFollowingGo)` (Shell2GoMapTests) | 0ab85946 | `MapSessionBeforeReadyTests.swift:57, 63, 74, 89`: session-level, with the shell's order written into the test, not the shell's real order |
| iOS `#expect(command.reason == .goFollowing)` | 0ab85946 | `MapSessionBeforeReadyTests.swift:60, 74, 86`. The hosted test now asserts only `command != nil` (Shell2Tests.swift:262) |
| iOS `.fit(region)` holds `you` and the stop | 0ab85946 | **None in the session's tests.** No test asserts the Go fit is `points == [you]`, `pictures == [nextStop]`. `CameraFramingHostTests.swift:265–284` checks both on screen, but builds the layers itself, not through `Shell2Map` |
| Mac `#expect(session.isFollowingGo)` and `command?.reason == .goFollowing` | 0b1cb8c7 | `command != nil` (Mac Shell2Tests.swift:158). That commit's message says the last command was then rule 5's pan, so the test was loosened to pass with the defect that 3e1ab1bd then fixed. It was not tightened back |

Two further gaps:
- **Vacuous:** iOS Shell2Tests.swift:265–267, "no second command" after `detent = .medium`. `MapHarness` hosts `Shell2Map` alone (:78, :249), so nothing turns a detent into insets and the assertion cannot fail. In the real phone shell a second, identical Go fit does run, 270 ms after the first (trace `run #4`, see S8).
- **Fix:** restore `reason == .goFollowing` and `isFollowingGo` in both hosted tests, which hold at a706319e. Assert the fit's `points` and `pictures` in `MapSessionBeforeReadyTests`. Delete or re-host the detent assertion in `Shell2PhoneTests` (which hosts the sheet).

### R5-S4. Fits centre transparent bitmap, so Go's content sits 29 pt right of centre

**Where:**
- `MapController+Camera.swift:154–169`: fit items are each picture's whole bitmap.
- `PinContent.swift:81, 98`: a selected pin's bitmap reserves the full name block, `nameMaxWidth` 160 pt (`PinMetrics.swift:41`), whatever the name's width.

**Evidence (`iphone-go-small.png` and its trace):**
- The fit's pictures run from 24 to 322 pt (`room (24, 86, 298 x 547.5) pictures (24, 253.4, 298 x 212.7)`).
- "Mesa Arch"'s ink starts at 82.0 pt [246 px] and the plate's ring at 90.3 [271]. You are at 322.
- The framing area is 16–330, so the visible content spans 82–322: 66 pt clear on the left and 8 on the right. Its centre is 202 against the area's 173.
- You sit 25 pt from the control column (347).
- Vertically the union is centred exactly (359.75 both).

**Why it matters:** 3.6 says "the union is centred in the framing area". The owner sees the ink. CA8's 40 pt room will not remove the asymmetry.

**Fix:** measure a selected pin's name block at the name's own laid-out width for fits (`FitItem` left and right), keeping 160 as the cap.

### R5-S5. A result that is the same place as a trip stop, under another id, is drawn on the stop

**Evidence:**
- In `ipad-search-over-trip-sidebar.png`, Dead Horse Point's "55" plate sits on stop 4's circle.
- At x 516 pt [1032 px] the circle's casing starts at 672.5 pt [1345] and covers the plate's lower edge and all of its tail.
- At x 507.5 [1015] the two abut. Their frames overlap about 8 pt.

**Cause:**
- `AnnotationFlattener.swift:56` drops a result only when its `placeID` is a stop's.
- `ModelLayers.results` (`MapLayers+Models.swift:32`) maps a row to a library id only for *saved* places. Dead Horse Point is a stop but not saved, so the result gets the catalogue's id.
- The clusterer's fallback (`PinClusterer.swift:312–318`) then places a lone blocked result on the stop anyway.

**Spec:** 3.2, "A place that is a stop of the open trip draws only as the stop". 3.3 point 1, "results … keep clear of stops".

**Fix:** match a row to an open trip's stop by name and coordinate, as `savedPlace(matching:at:)` does for saved places.

### R5-S6. A trip opened from Suggestions leaves Suggestions on the path

**Where:**
- `SuggestionsView.swift:78`: `navigator.showTrip(t.id)`. `showPlace` and `showResults` drop `.suggestions`; `showTrip` does not.
- `AppNavigator.swift:63`: `isSearching` stays true under the open trip.

**Effects:**
- On iPad and the Mac the sidebar keeps Suggestions beside the trip.
- On the phone, Back from the trip lands on Suggestions at medium, with Cancel showing and the keyboard down.
- On iPad, a sidebar search bar that is re-made while Suggestions are still up asks for focus at once (`SheetSearchField.swift:84`) and raises the keyboard beside the trip. Inferred: whether UIKit re-makes the bar when the sidebar is shown again was not run.
- Related: the Mac's blur rule (`SidebarPanel.swift:60`) tests `navigator.top == .suggestions` where R11 needs the sidebar's top (`isSearching`).

**Fix:** `showTrip` drops a trailing `.suggestions` as `showPlace` does. Use `isSearching` at SidebarPanel:60.

### R5-S7. iPad: a cancelled inset task still sets insets, so the 150 ms settle does not debounce

**Where:** `PadShell2.swift:45–52`. `try? await Task.sleep` swallows the cancellation that `.task(id:)` sends when `MapCover` changes, and there is no `guard !Task.isCancelled` (PhoneShell2:77 has one).

**Effect:** every intermediate sidebar or inspector width calls `setInsets` at once. With a pin selected, each runs rule 5 immediately, so a drag of the sidebar's edge makes several pans. 3.6 says "a drag through any number of intermediate insets makes one move".

**Fix:** add `guard !Task.isCancelled else { return }` after the sleep.

### R5-S8. Two timers in series, and a duplicate Go fit at every launch

**Two timers:**
- The phone and the iPad wait 150 ms before `setInsets` (`Shell2Layout.settle`; PhoneShell2:76, PadShell2:49).
- The session then waits its own 250 ms before re-applying a framing.
- A drag therefore re-frames 400 ms after it stops, against 3.6's 250.

**Duplicate fit:**
- In `go-launch-trace.log`, the Go fit runs twice, as `#3` at t=979.477 and `#4` at t=979.762, with an identical room and pictures.
- The insets released `#3`. The host's free area changed a millisecond later, after `#3` was released but before it ran, and `#3` already used that area (its room is 547.5 high = framing bottom 232.5, the free value).
- `framingIsComing` still scheduled a re-apply, so `#4` is redundant.

**Fix:**
- One timer: drop the shells' sleep and let the session's settle debounce.
- Do not re-arm the settle when the area change lands before the host has run the command.

### R5-S9. iPad's "Hide Inspector" closes the trip, and the Search button has no word

**Hide Inspector:**
- `PadShell2.swift:24–26, 100`: "Hide Inspector" sets `inspectorShows` to false, which runs `closeTrip()`. The trip leaves the map and the path, and nothing shows it again.
- On the Mac the same symbol hides only (`MainWindow2.swift:81, 126`).
- One button, two rules. The label should say what it does, or both platforms should do the same (question 2).

**Search button:**
- PadShell2:84 asks for `.titleAndIcon`, but `ipad-trip.png` draws the leading group as two bare glyphs [x 32–380, y 104–150].
- 1.3 and frame 11 show the word: "Search" in a capsule beside the sidebar button.

---

## Notes

1. **The missing puck in `iphone-go-small.png` comes from the launch, not from code.**
   - The shot with the puck is `Iter-wt-land/build/camera2/k6-go-small.png` (13:42). Its status bar carries the location arrow, and MAP-PERF C9 records `simctl privacy grant location` and `simctl location set 38.5742,-109.5486`.
   - `shots-2026-12-21/camera-after/k6-go-small.png` (13:04) has **no** puck, the same as today's shot (15:21). Neither has the status-bar arrow.
   - In code, nothing in IterMap draws `GoLayer.you`: `RouteOverlayProvider.swift:81` draws only the leg. The puck is MapKit's user location (`MapController.swift:149`, on by default through `MapController.shared`), and both shells pass the same `IterMapView(session:extensions:)`. `git diff 12a1349d a706319e -- IterMap` is empty, as stated.
   - The "small grey dot" at Moab is MapKit's own town marker beside its "Moab" label. It is in the 13:04 shot too. It coincides with the sample's `you` (Moab's centre), which is why it reads as a position.
   - Consequence for R4 ("the map shows your position"): in a sample Go run the leg starts at the sample's `here` and the puck is wherever the simulator is. A render shows R4 only with the location set as C9 did.
2. **The status bars show the host's clock**, 15:21 and 15:24–15:25 Mon Dec 21. The tray says "Leave in 11 min · by 16:28" (sample clock 4:17 PM), and the iPad says "tomorrow, Tue, Dec 8" (sample Mon Dec 7). The owner checks arithmetic, so the shot script should override the status-bar time to the sample's.
3. **"tomorrow · MST" on the iPad's Results rows** because the simulator's zone is Pacific: `PanelModels.deviceZone` is `.autoupdatingCurrent`, with no switch. SAMPLE-DATA puts the device on Mountain time. Run the shots with the zone set.
4. **3.7's Go figure is stale.**
   - Measured: the mark's ink bottom is at 649.3 pt [1948] and the tray's top edge at 659.3 [1978], a gap of 9.7 pt ✓.
   - The margin MapKit was given is 216.4 (`layoutMargins.bottom`; mark inset 182.4 + 34), not 3.7's "196 in Go", because the tray is now its measured height.
   - Home small: ink bottom 770.3 [2311], pill top 780.3 [2341], 9.7 pt ✓.
5. **The session's selection survives a cleared search.** `clearSearch(find)` clears Find's selection, but `Shell2Map` never calls `session.clearSelection()`, so a pin tapped before Cancel stays selected (saved layer: ring and name). This is phase 2's "selection both ways"; it is listed so the brief carries it.
6. **Duplicates the consolidation left:**
   - The sidebar-steps-aside rule in two shapes (PadShell2:29–31 at 1180; Window2Layout:40–42 at 1040).
   - The Mac's own blur-clear rule (SidebarPanel:60) beside `AppNavigator`'s.
   - Trip closing that differs by platform (S9).
   - `openTrip` (last) against `split.trip` (first) (M4).
7. **The other cameras are taken by one size-induced first settle.** Order 10 in the table below, a second non-command settle before readiness, would be taken for a gesture. The 26.5 trace shows one first settle. iPad launches in rotation were not traced.
8. **SAMPLE-DATA names Goblin Valley's window two ways:** "Sunset" in section 1's table, "golden hour" in section 4. The Mac sidebar (`camera-after/mac-trip.png`) says "Golden hour 4:20 PM". This is a document fix.

---

## MapSession: every order walked (section 1 of the brief)

The Go group is `select(.panel)`, `goStarted()`, `goPositionChanged()`, issued together in that order by `Shell2Map.swift:39–41`. S is the size, F the map's first settle (`byUser`), I the shell's first insets, U a real gesture, I2 a later inset change.

| # | Order | Outcome at a706319e | Test |
|---|---|---|---|
| 1 | Go, S, F, I | Fit released alone; the held `rowChosen` pan is dropped as undone; following kept | BeforeReady :52 |
| 2 | Go, I, S, F | Same; F after readiness is ignored as the first settle | BeforeReady :68 |
| 3 | Go, S, I, F | Same by reading (paths of 1 and 2) | none |
| 4 | S, F, Go, I | `reveal` on the default camera finds the stop inside, so no pan; fit held, then released | none (sound by reading) |
| 5 | S, F, I, Go, I2 before the fit settles | No settle yet since readiness, so on its way: re-applied, no pan | BeforeReady :77 (Go before S) |
| 6 | S, F, I, **any settle**, Go, I2 | **Pan on the old camera replaces the Go fit (M1)** | **none** |
| 7 | Go, S, F, I, U | Following ends, framing ends | BeforeReady :108 |
| 8 | Go, S, F, I, fit settles, I2 | Rule 5 pans on the framed camera (correct) | BeforeReady :92 |
| 9 | Trip or results before S, F, I, then I2 | Fit runs, then is re-applied to the new area | BeforeReady :120, :134 |
| 10 | A second non-command settle before or around readiness | Taken for a gesture: following and framing end | none (Note 7) |
| 11 | Resize after framing | Taken for a gesture (M2) | session test passes without the host's settle |
| 12 | Selected pin, `tripOpened`, inspector opens | **Pan replaces the trip fit (M1)** | **none** |
| 13 | Pending results framing, I2 with a selected pin | **Results framing lost (S2)** | none |

---

## Pictures

**Checked, all reconciled:**

| Shot | Check | Arithmetic | Result |
|---|---|---|---|
| `iphone-go-small` | Leave by, drive, arrive | 16:28 + 1 h 20 min = 17:48 | ✓ |
| | Leave in 11 min | Implies 16:17, SAMPLE-DATA E23's 4:17 PM | ✓ |
| | Blue hour | 18:29, the window's start | ✓ |
| | Arrive to blue hour | 17:48 to 18:29 = 41 = 20 + 8 + 13 | ✓ |
| `camera2/k6-go-small` (12 h) | The same figures | 4:28 / 5:48 / 6:29 PM | ✓ |
| `iphone-trip-large` | Day 1 timeline | 16:43 + 26 = 17:09 (sunset on the bar); + 3 h 38 = 20:47; + 7 = 20:54; + 6 = 21:00, "by 21:00" | ✓ |
| | Day header | Driving 7 min = the one leg; Stops 2; chips 2 + 3 + 2 + 2 = 9 = Stops 9 | ✓ |
| | Date | Tue 8 Dec 2026 is a Tuesday | ✓ |
| | Light bar | Sunrise and sunset labels centred on 07:26 and 17:09 to within one pixel of the display | ✓ |
| `ipad-trip` | Day 1 timeline | Same as `iphone-trip-large` | ✓ |
| `ipad-search-over-trip-sidebar` | Day 1 timeline | Same | ✓ |
| | Results | Mesa Arch 07:24 · 58 · about 38 min; Dead Horse Point 07:23 · 55 · about 22 min, as SAMPLE-DATA 2 | ✓ |
| `camera-after/mac-trip` | Timeline | 4:29 PM; 4:43 + 26 = 5:09; 8:47; 8:54; 9:00 | ✓ |
| | Saved places | Saved rows as SAMPLE-DATA (see Note 8) | ✓ |

**Alignment:**
- **Timeline lanes:** in `iphone-trip-large` and `ipad-trip` the times' right edges are on one line, the spine's marks are on one centre, and "Estimated" ends on the card's edge.
- **Mark gap:** see Note 4.
- **Fit asymmetry:** see S4.
- **Overlap:** see S5.

---

## Questions for the lead

1. How is a trip closed on the Mac? There is no control at a706319e (M4). Does Back belong on the trip's root page in the inspector, or does the toolbar button close the trip as on the iPad?
2. iPad "Hide Inspector": should it hide, keeping the trip open as the Mac does, or close, renamed (S9)?
3. Is one open trip at a time the rule on every platform, so that `showTrip` replaces it (M4)? Or may iPad stack trips?
4. On the Mac, does a second result replace the floating card (M3)? I recommend replace, as in Maps.
5. Should the shot script set the status-bar time, the time zone and (for Go) the simulator's location to the sample's (Notes 1 to 3)?

---

## What I checked and found sound

**MapSession:**
- Holding and release: the latest of each reason, the whole-camera undo, fits held while the area is under 120.
- `framingInsets` as the edge-by-edge maximum (CA3).
- `askForResultsFraming`'s holds and superset rules against 3.6 rule 2.
- `reframe` dropping what is no longer shown.
- The settle task: main-actor, `[weak self]`, cancelled by every command and gesture.
- The first-settle exemption, which counts only the first settle ever.

**The host fit (`fitTarget`):** bucket search, bisection, centring, and the trace's centring to the 0.01 pt.

**`PanelPathSplit`:**
- A part's write-back never loses or duplicates a level of either stack.
- It reorders only across stacks, by appending what a part added, which is the "order opened" that `top` reads.
- `pop(from:)` from every kind.
- `closeTrip` keeps the sidebar's levels.
- Classification flips with `cardsInInspector` move a card between stacks without loss.

**Back on every platform:**
- iPhone: the system's Back writes through `PanelStackPath.pushed`.
- iPad: each stack's system Back; inspector dismissal runs `closeTrip`.
- Mac: the docked card's and the inspector's Panel Back call `back(from:)`; the floating card's Close does the same.
- Sidebar hidden or shown: covered by the split tests and the hosted Mac test, except M3 and M4.

**The focus fix (`SheetSearchField.swift:103–108`):**
- The request now runs one turn after the update.
- A bar that has left its window refuses first responder harmlessly (the closure holds the bar).
- A dismissal in the same run-loop turn is not reachable by touch.
- The delegate writes nothing when nothing changes (`Shell2SearchTests.swift:66`).
- Sound, apart from S6's re-made bar.

**`GoTrayHeightKey`:** published as `ceil(height + padding)`, capped, 0 until measured. `PhoneShell2.lowest` falls back to Home's height until then. L4's 4 pt is applied through `goTrayBottom`.

**The iPad inspector's overlap:** measured from the inspector's global frame against the window's width, and zeroed when it closes.

**Go on the Mac:** one `Shell2Map` serves both shells; the hosted test covers it.

**REVIEW-4's duplicates list:** one `Shell2`, `Shell2Map` (the 20 ms wait is gone), `clockLocale`, `inPlace` and `rootLevel`, the pushed binding, the clear rule, `PageBarItems`, and the More circle are each now in one place. `PanelPresentation.inspector` is deleted.

**No secrets, SQL or unbounded growth in the diff:**
- `SheetResting.smallTops` grows by one per distinct small height.
- `CameraTrace` is off unless the user default is set, and `traceBoxes` runs only when it is on.

**Could not check, and why:**
- Anything at run time (read-only brief): M2's resize settle on both platforms, M1's exact visual outcome (which depends on whether the host ran the fit first), and S6's re-made bar.
- No Mac or iPad landscape shot from today exists to measure.
- The hosted suites' pass state at a706319e was taken from the board, not re-run.
