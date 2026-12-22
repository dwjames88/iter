# REVIEW-V2: the second shell pass (`redesign-shell2`)

An independent, read-only review written on 22 December 2026, about 05:00Z.

- **Base:** 5f5e6c4f (`git merge-base bc6a53b6 20a8112e`). **Tip:** 20a8112e. There are 19 commits. The last two are a SCRATCH commit (dd83d2ef) and its revert, so the tip's `TripInspector` is the version from before the scratch.
- **Nothing was run.** There was no build, test, simulator or app. Every runtime consequence below is INFERRED unless it is a fact of the code's text or of a reference image's pixels. Such facts are marked PROVED BY READING.
- **Read fully at 20a8112e:** `AppNavigator.swift`, `PanelPathSplit.swift`, `MapSession.swift` (lines 40–330), `MapSession+Camera.swift` (the changed parts), `FindModel+SearchIdentity.swift`, and the search-generation paths of `FindModel.swift`, `FindModel+Lookup.swift`, `FindModel+Results.swift` (`open(_:)`) and `FindModel+Selection.swift`. Also `Shell2.swift`, `Shell2Map.swift` and `PanelStackPath.swift`. On the Mac: `MainWindow2.swift`, `SidebarPanel.swift`, `TripInspector.swift`, `PlaceCardHost.swift`, `Shell2Ready.swift` and `Window2Layout.swift`. On iOS: `PadShell2.swift`, `PhoneShell2.swift`, `PanelStack.swift` and `SheetSearchField.swift`. In the screens: `PanelRoot.swift`, `HomeView.swift` (the sheet and sidebar sections), `PanelModels.swift` and the changed parts of `PanelChrome.swift`, plus `TripView.swift` (the stop rows) and `PlaceStopRow`. Every new or changed test file, and the scratch commit dd83d2ef.
- **Read by diff only:** the rest of `PanelChrome.swift`, and `PanelReferenceTests.swift` (the K1 and K5 tests only).
- **Not read:** `ResultsView`, `SuggestionsView`, `PlaceCardView`, the IterMap host, and the hosted-test harnesses (`Window2Harness`, `PanelHarness`, `Shell2Harness`).
- **Specification:** DESIGN.md at bc6a53b6 (through "Round 12"), BUILD-PLAN.md at bc6a53b6 (V2's row, line 175), and REVIEW-5.md.

---

## Must fix before merge

### RV2-M1. Mac: searching while a card floats stacks the card under Suggestions, then a second Results over it

**Where:**
- `SidebarPanel.swift:60–61`: focusing the field (a click, or ⌘F via `searchFocusRequest`, :67) calls `navigator.beginSearch()`.
- `AppNavigator.swift:75–78`: `beginSearch` appends `.suggestions`. It never calls `closeFloatingCard()`, which only See All uses (:191–192).
- `AppNavigator.swift:81–85`: `showResults` removes Suggestions. It then appends `.results` because `sidebarTop` is now the card.

```swift
public func beginSearch() {
    if sidebarTop != .suggestions { path.append(.suggestions) }
```

**Path, PROVED BY READING:**
1. Results and a floating card M: `[.results, .place(M)]`.
2. Click the field: `[.results, .place(M), .suggestions]`. The sidebar's last level is no longer a place, so `Window2Layout.floatingCard` (:30–33) returns nil. M stops floating and becomes a docked page pushed under Suggestions (`PanelStackPath.pushed`, :15–20).
3. Type and Return: `[.results, .place(M), .results]`.

**Consequence (INFERRED):** the user types a new search with a card open and gets a new Results page pushed over an old docked card. Back shows M's card, and Back again shows the root "Results", which now holds the new results.

This is REVIEW-5 M3's failure through the most common push of all. R10-4 says "any other push of a place from the sidebar replaces it", and the author's own rule (AppNavigator:46–48) says "a list pushed over it closes it". R5-M5's step 4 survives the same way.

No test focuses the field with a card open.

**Direction:** `beginSearch` (and `showResults`) close a floating card first, as See All does. Add a navigator test and a hosted Mac test that focus the field over a floating card.

### RV2-M2. The Panel's trip bar draws Close on every presentation, so the K5 trip references are stale and were not re-recorded

**Where:**
- `PanelRoot.swift:161–163`: `barLeading` returns `.close` for every `.trip`, whatever `presentation` is.

  ```swift
  case .trip: .close
  ```

- `PanelRoot.swift:107–111`: the bar draws it whenever `showsBars`.
- `PanelReferenceTests.swift:241–320`: every K5 test but `k5TripLeaveByOpen` draws `PanelRoot(models:presentation:showsBars: true)` with the path `[.trip(id)]`.

**What the references show (PROVED BY READING and by pixels):**
- At the tip, 24 K5 references draw the trip through that bar: 11 Mac (`k5-trip-300` light, dark and 24h; day1-300; day4-300; drives-loading; empty; inspector-440 12h and 24h; notfound; opened-300) and 13 iOS (375; 402 light, dark, 24h and ax3; day1-402; day4-402; drives-loading; empty; inspector-400 12h and 24h; notfound; opened-402). None changed on this branch. The ones checked date from c04d9b84.
- Two of them, opened at the tip, still draw the **Back chevron** at top leading: `k5-trip-402-light-12h-ios.png` and `k5-trip-300-light-12h.png` (crops in `review-v2-scratch/k5-ios-top.png` and `k5-mac-top.png`).
- The code now draws the xmark Close there.

**Consequences:**
- The phone presentation draws a Close on a pushed trip. R10-3 says "iPhone unchanged (the trip is a pushed level with Back)", and frame 15 agrees. The live phone app hides this bar (`PanelStack.swift:37`, `showsBars: false`), so no user sees it today. The Panel and its references do.
- The 24 references depict a control the code no longer draws. Either the IterScreens Panel suite was not run on the tip (the author's reported runs list hosted Mac 67, hosted iOS 102 and features 726, with no screens count), or a glyph swap in a 44 pt circle passes the 0.5% tolerance. The tolerance is exactly what R12-11 says is under measurement.
- Merging would make 24 stale references the baseline.

**Direction:**
- Make Close depend on the inspector presentation (`.sidebar` on the Mac or iPad inspector), and keep Back elsewhere.
- Run the K5 tests and re-record the inspector ones.
- Add a K5 inspector reference that shows Close.

### RV2-M3. A launch with `-IterFindQuery` never frames the results (the lead's finding); nothing tests the shell's wiring that decides it

**Where:**
- `Shell2.swift:24–26`: the query is submitted in `init`, before the map exists.
- `Shell2Map.swift:47`: `firstLaunch` is asked from the map's task.
- `Shell2Map.swift:68–77`: the results branch.
- `MapSession.swift:231–245`: the framing is set and its settle starts.
- `MapSession.swift:310–327`: `releaseHeldCommands` sets `framed` from the released batch.

  ```swift
  framed = batch.last.flatMap { $0.isFit ? ($0.reason, $0.action) : nil }
  ```

**Likely mechanism (INFERRED; medium-low confidence, because the same race exists at the base):**
1. `firstLaunch` is held, since the map has no size or insets yet.
2. The sample results arrive fast. `askForResultsFraming` sets `framed` to the results fit and starts the 250 ms settle (:249–262), but issues nothing yet.
3. The phone's insets arrive inside those 250 ms (`PhoneShell2.swift:75–81`, 150 ms after the sheet rests). `releaseHeldCommands` sends only the held `.firstLaunch .setRegion`, and line 326 sets `framed = nil`, because a region is not a fit.
4. The settle fires. `reframe()` (:270–271) finds `framed == nil` and returns.
5. Every later call for the same search is deduplicated twice: in `Shell2Map` (:73, same identity and same set), and in the session (:241, `!another && superset`). The camera stays on rule 1's region, which is what the lead's shot shows.

The branch did not write lines 249–327. Its identity checks make the lost framing permanent, but it did not create the loss.

**Tests:**
- `ShellSearchIdentityTests` checks only `FindModel.searchIdentity`.
- `MapSessionSearchIdentityTests` drives `searchSubmitted(search:)` by hand on a session whose map is already ready.
- No test covers `Shell2Map`'s results branch, a search asked before the insets, or a held non-fit command released while a results framing is settling.

**Direction:**
- Prove the mechanism with a session test in that order: firstLaunch held, results asked, insets before the settle, then expect a `.searchSubmitted` fit.
- Fix it in the session. Releasing a non-fit must not clear a framing that is still settling.
- Cover the launch with a hosted phone test that waits for a `.searchSubmitted` command.

---

## Should fix

### RV2-S1. A search whose results first land in an emission that took another branch is framed later, when unrelated data arrives

**Where:** `Shell2Map.swift:58–77`. `framedSearch` is updated only in the last `else if`. An emission that runs the Go branch (:58–62, `continue` while Go runs), the Go-ended branch (:63–65) or the trip-opened branch (:66–67) skips it, even when its results are new.

```swift
} else if let trip = new.trip, trip.tripID != old.trip?.tripID {
    session.tripOpened()
} else if !new.results.isEmpty {
    let search = models.find.searchIdentity
    if search != framedSearch || ...
```

**Consequences (INFERRED):**
- A search made while Go runs is not framed. That is the same as at the base. What is new: the first layer change after End Trip (a score arriving, a rank) now finds `search != framedSearch`, calls `searchSubmitted`, and the session sees `another` and frames results the user searched minutes earlier.
- The same happens when a trip opens in the same emission as a search's first results: the results frame on the next score, over the trip's framing.

Both break 3.6 "What never moves the map: data arriving (scores, …)" and acceptance 5. At the base, a set that had not changed never called `searchSubmitted`. PROVED BY READING (control flow).

**Direction:** record `framedSearch` in every emission that carries results, and decide on purpose whether a search made during Go frames when Go ends.

### RV2-S2. The smoke run and the render copy now count a failed or cancelled search as ready

**Where:** `Shell2.swift:42–48`. The commit wanted Results with no query to be ready, but the test it chose is "not running", which also admits `.failed` and `.cancelled`. At the base it was `phase == .finished` (old `Shell2Ready.swift:12–19`).

```swift
case .results?: models.find.phase != .discovering && models.find.phase != .lookingUp
```

**Consequence (PROVED BY READING):** with `-IterSmokeQuitAfter`, a launch search that fails prints `smoke: ready` and passes (`Shell2Ready.swift:25–29`). At the base it timed out to `SmokeRun.fail`. The rig's `content-ready` also fires on an error screen. `ShellReadyTests` has no failed-search case.

**Direction:** ready means `.idle` with no query, or `.finished`; a failure fails the smoke run.

### RV2-S3. The re-recorded phone "loading" and "offline" references no longer contain what they exist to show

**Where:** `k1-home-loading-light-12h-ios.png` and `k1-home-offline-light-12h-ios.png`, 402 × 874 at medium (PROVED by pixels):
- Before the re-order, each showed Saved Places' score chips: "–" while loading, and the last values while offline.
- After it, Trips fills the canvas below the card, and **no score chip is visible**.
- `k1HomeScoresLoading` (PanelReferenceTests:54–59) still says it tests "every chip shows its window and '–'". It now cannot fail on a chip.

The Mac's sidebar references (the 300 pt list) still show the chips.

**Direction:** draw these two at a height that reaches Saved Places, as `k1-home-402-large` does.

### RV2-S4. The branch edited files outside its BUILD-PLAN row

BUILD-PLAN line 175 gives V2 `MapSession.swift` and `MapSessionTests.swift` only in the map folder, plus the shells, `AppNavigator*`, `PanelPathSplit`, `PanelRoot`, `HomeView`, `PanelChrome`, `HomeParts`, `HomeRows`, the Home and bar references and `Tests/Hosted/**`. PROVED BY READING. Outside it:

| File | Owner by BUILD-PLAN |
|---|---|
| `IterFeatures/Map/MapSession+Camera.swift` (the `firstLaunch` guard, the `searchSubmitted(search:)` signature) | Z (line 177), running now |
| `Tests/IterFeaturesTests/Map/MapSessionFirstLaunchTests.swift`, `MapSessionSearchIdentityTests.swift` (new) | Z ("`Tests/IterFeaturesTests/Map/**` except `MapSessionTests.swift`") |
| `IterFeatures/Find/FindModel+SearchIdentity.swift` (new) | Find-race (line 180), running now |
| `IterScreens/Panel/TripView.swift` (the stop-row button) | not V2's (B in phase 2, TC8 later) |
| `IterScreens/Panel/Support/PanelModels.swift` (`openStop`, `selectStop`, `barTitle`) | not V2's |
| `Tests/IterScreensTests/Panel/PanelBar*Tests`, `PanelHomeOrderTests`, `PanelPromptTests`, `PanelStopRowTests` (new) | not V2's (only references are) |
| `Tests/IterFeaturesTests/App/AppNavigatorSecondPassTests.swift` (new) | not named in any wave D row |

I found no textual conflict with `redesign-camera3` (9e49bd73 touches `MapLayers+Models.swift`) or `redesign-find-race` (ca5871e3) as of now.

**Direction:** the lead grants these, or they move to their owners before the merge. The ownership check should be run with this branch's file list.

### RV2-S5. Mac: two cards stacked while docked show the R5-M3 state again when the window widens

**Where:**
- `MainWindow2.swift:49`: `cardsFloat` follows `!docked`.
- `AppNavigator.swift:122–131`: while docked, cards stack (correctly): `[.results, .place(A), .place(B)]`.
- When the free map widens past 620 pt, `Window2Layout.stackLevels` (:36–38) floats only B, and leaves A as the top docked page of the sidebar.
- `PanelRoot.swift:69–70`: that page draws `find.card` (B), not A. PROVED BY READING.

**Consequence (INFERRED):** this is R5-M3's "two copies of B". If A's page re-appears, its `onAppear` switches the floating card to A.

**Direction:** when `cardsFloat` turns on, collapse the sidebar's trailing run of `.place` levels to the last one.

### RV2-S6. `firstLaunch`'s guard is "no command released yet", not "once per window" (R10-7)

**Where:** `MapSession+Camera.swift:24–25`.

```swift
guard command == nil else { return }
```

`command` stays nil while rule 1 is held, and stays nil if rule 1 issued nothing. Two holes (both INFERRED):
- (a) A map view re-made before the insets arrive re-issues rule 1 with a newer serial. At release, `lastWhole` (`MapSession.swift:322–323`) then drops a trip or results fit asked in between.
- (b) With no location at launch, rule 1 issues nothing. The user pans (no command). Location is then granted and the iPad crosses size classes: rule 1 runs and the camera jumps.

`MapSessionFirstLaunchTests` covers neither.

**Direction:** a session flag set on the first call, as REVIEW-5 S1 offered.

### RV2-S7. New Trip: a button that does nothing, in the system blue

**Where:** `HomeView.swift:131, 138, 168` and `PanelChrome.swift:330–333`.

```swift
.buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
```

- **It does nothing:** it sets `navigator.sheet`, and no shell presents it. This is known, on the board.
- **The colour:** on iOS it draws in the system accent blue (every re-recorded phone Home reference). The category chips beside it use the kit's control fill with an ink label (`PanelCapsuleStyle`, PanelChrome:234–247), and frame 02 draws New Trip in ink. On the Mac it draws ink.
- `PanelHomeOrderTests:26–31` asserts the dead request, which nothing presents.

**Direction:** use the kit's capsule (or an explicit ink tint). Wire the sheet or hide the button before the showing.

### RV2-S8. A stop whose place has left the library opens a stop page holding the previous card

**Where:** `PanelModels.swift:104–106` returns without touching `find.card`. "leaves the card as it was" is the doc's own wording.

```swift
guard let placeID = buildModel(for: trip).stops.first(where: { $0.id == stop })?.placeID else { return }
```

- `selectStop` (:111) still pushes `.stop`.
- `PanelRoot.swift:72–74` draws `find.card` as the stop.
- `barTitle` (:119–123) names it at small.

**Consequence (PROVED BY READING):** the stop page shows whatever place was last selected (a search result, say) under the stop's level.

**Direction:** deselect, or show the card's "No place selected" state, when the stop has no place.

---

## Notes

**RV2-N1. Item 6, the inspector's `NavigationStack` (dd83d2ef, reverted).**
- The scratch binding is off by one. `PanelPathSplit.inspector` already excludes the trip (`slots`, PanelPathSplit:41, "The trip is the inspector's root, not one of its levels"). The scratch then dropped one more:

  ```swift
  Binding(get: { Array(levels.wrappedValue.dropFirst()) }, set: { new in levels.wrappedValue = Array(levels.wrappedValue.prefix(1)) + new })
  ```

  With a stop open, the inspector part is `[.stop]`, so the stack's path was `[]` and **the stop was never pushed** (PROVED BY READING). The run that passed with nine "Cycle detected" lines therefore neither reproduced nor ruled out "a push inside `.inspector` takes the detail column down". The hosted stop test asserts the model (`split.inspector.last == .stop`), never what the stack drew, so it passed whatever the stack did.
- Since nothing was pushed, the cycle lines came from the stack's mere presence or from the window around it. My likely cause, at **low confidence**: a state write into the window's own body during the inspector's layout.
  - `MainWindow2.swift:79`'s `.inspector(isPresented:)` setter now writes the observable `navigator.inspectorHidden`, which `body` reads at :35. At the base it wrote `@State`.
  - `PanelRoot`'s `onAppear { models.openPlace / openStop }` writes `find.card`, which the window's toolbar reads (`MainWindow2.swift:78`).
  - A binding fed back into its own source is less likely: `set(get())` is the identity here, so the binding cannot loop by itself.
- **Direction:** if the stack is retried, fix the off-by-one first. Assert the pushed page (its title, or that `PanelRoot(.stop)` appeared), not the path.

**RV2-N2.** `FindModel.searchIdentity` is `runGeneration`, which `cancel()` also bumps (`FindModel.swift:298`). No new-shell control calls `cancel()` with results left on screen today; the old `FindResultsCard`'s Cancel does. Once a Stop control exists, any late score after Stop and a gesture re-frames the results (3.6 acceptance 5). Give the identity its own counter, bumped only when a query starts.

**RV2-N3.** `searchSubmitted(search: Int = 0, framing:)` (`MapSession+Camera.swift:38`): every old test call passes the default, so all of them run as one search. No caller passes `framing:`. A default identity is how the next caller forgets it. Make `search` required and drop `framing:`, or say who needs it.

**RV2-N4.** The Mac inspector's trip root now draws Share and More circles (`PanelRoot.swift:77`, through `TripInspector.swift:21`) beside the window toolbar's Share menu. Frame 10 draws Close alone at the top of the inspector. That makes two Shares on screen.

**RV2-N5.** The Mac has no detent, but `navigator.detent` becomes `.small` with Go (`startGo`, `apply(.go)`) and nothing on the Mac resets it except a non-pin `showPlace` or `showTrip`. `barTitle` (`PanelModels.swift:120`) then titles Mac bars (a stop, a docked card) after a Go session.

**RV2-N6. iPad.**
- With the inspector hidden, the sidebar stays stepped aside (`PadShell2.swift:44–46` reads `trip != nil`, not the inspector's visibility). Hiding it under 1180 pt leaves the map with neither column. This is consistent with 1.3, but unlike the Mac (1.4: "hiding the inspector … restores it").
- `cardsInInspector` stays true then (:43). Once map pins open cards (phase 2), a card would be pushed into the hidden inspector.
- No test covers the iPad's Close, hide or "Show Trip Inspector" (`PadShell2.swift:96–100, 112, 115`).

**RV2-N7. A race with Go (INFERRED).** `keepStopSelected` (`Shell2Map.swift:27–40`) clears "its" selection when `split.inspector.last` stops being a stop. `startGo` empties the path in the same turn in which the layers loop selects Go's next stop (:58–61). The two `Observations` tasks run in no fixed order. If Go's next stop is the stop whose card was open, its selection can be cleared.

**RV2-N8.** In `TripView.swift:260–264`, a non-light stop's whole row (time lane and spine included, `.contentShape(.rect)`) is now a plain `Button`, while a light stop's `StopRow` keeps its own action. That means two hit shapes on one timeline. VoiceOver reads the combined row (`PlaceStopRow`, `.accessibilityElement(children: .combine)`) as a button. That is fine, but no test checks it.

**RV2-N9. AX3** (`k1-home-402-large-light-12h-ax3-ios.png`).
- New Trip wraps to "+ New / Trip" in a two-line capsule between "Trips" and "See All".
- The prompt shortens to "Search or pl…", as the old one did. The spec asks for it whole only at the default size.

**RV2-N10.** The SCRATCH commit and its revert stay in the branch's history. If the lead wants a clean history, squash them away; the tree is unaffected.

**RV2-N11.** `Shell2Map` keeps its own `framedSearch` beside the session's (`MapSession.swift:79`). That is two copies of one fact, which RV2-S1 shows can disagree.

---

## Item 3: is a submitted search framed? (code at 20a8112e)

The chain:
- `Shell2Map.keepLayersCurrent` (:45–79). An emission with results reaches `searchSubmitted(search:)` only through the last `else if` (:68–77), and only when the identity or the place-ID set changed.
- `MapSession.askForResultsFraming` (:231–245) then frames another identity, or the same identity's changed set while the framing holds, or the same identity's narrower set after a gesture. It sets `framed` and settles for 250 ms (:249–262).
- `reframe` issues the fit (:270–277). `issue` sends it, or holds it until the map is ready (:294–305).

| Case | Framed? | Path |
|---|---|---|
| First search of a session, map ready | **Yes** | `framedSearch` nil ≠ g (Shell2Map:73) → session `another` (:239) → settle → `issue` |
| Submitted before the map reports ready, and the settle fires before the insets | **Yes** | fit held (:303), then released after rule 1's region; `lastWhole` is the fit (:322–326) |
| Submitted before the map reports ready, and the insets arrive during the settle | **No** (INFERRED) | the region alone is released and :326 sets `framed = nil`; the settle's `reframe` returns (:271); later calls are deduplicated (Shell2Map:73, MapSession:241). RV2-M3 |
| Launch with `-IterFindQuery` | **No** (the lead's shot; mechanism INFERRED) | `Shell2.init` submits before the map's task asks rule 1 (:24–26; Shell2Map:47); fast sample results put it in the row above |
| Same query submitted twice | **Yes** | `runDiscovery`/`lookUp` call `cancel()`, which bumps `runGeneration` → new identity; resetting the scores changes the pins, so an emission arrives. Still holding with identical results: no move, as the camera is already there (:241) |
| A query after the field was cleared | **Yes** | `clear()` empties the results (no call); the new query has a new identity |
| A new query while a place card is open | **Yes** for the camera | identity differs. The Mac panel then stacks the card (RV2-M1). On the phone and the iPad the field is on the root page only, so the card is closed first |
| While a trip is open | **Yes** | the trip branch runs only when the trip ID changes (:66). Exception: the trip opening in the same emission as the first results defers the framing to the next data change (RV2-S1) |
| While Go is active | **No** | every emission `continue`s in the Go branch (:58–59), as at the base. New: framed at the first data change after End Trip (RV2-S1) |
| After the user moved the map by hand, a new query | **Yes** | `another` frames whatever the results contain (:239–241); `aNewQueryWhoseResultsContain…` tests it on the session |
| After a gesture, the same query's late result | No move, by design | `!another && superset` (:241) |
| After a gesture, the same query narrowed (filter) | **Yes** | not a superset (:241) |
| After a gesture, Stop pressed, then a late score | **Yes**, but wrongly (latent) | `cancel()` bumps the identity (RV2-N2). Not reachable from the new shell today |

---

## Item 5: REVIEW-5's items

| Item | Verdict | Where at 20a8112e |
|---|---|---|
| R5-M3: a second result replaces the floating card | **PARTLY** | `showPlace` replaces the slot (AppNavigator:122–131) and See All closes it (:191–192). The search field's `beginSearch`/`showResults` still push over it (RV2-M1), and widening a docked window restores two cards (RV2-S5). The hosted test calls `showPlace` directly (Shell2TripAndCardTests:20–24) |
| R5-M4: one open trip; Close on the trip's root; hide is not close | **FIXED** in behaviour | `bringTrip` and `showTrip` (AppNavigator:152–168); `closeTrip` (:172–177); `openTrip` reads `split.trip` (Shell2.swift:52); Mac Close through the Panel bar (`TripInspector.swift:21` → PanelRoot:107–111); iPad Close (PadShell2:112); Mac hide (MainWindow2:35, 79, 124). But Close is drawn on every presentation, and the K5 references are stale (RV2-M2) |
| R5-M5: the field's clear over a card | **FIXED** | `clearSearchField` tests `split.sidebar.contains(.results)` (AppNavigator:112–114). The test drives the navigator, not the Mac field |
| R5-S1: rule 1 once | **PARTLY** | `guard command == nil` (MapSession+Camera:25) stops the reported jump after a framing, but it is not "once" (RV2-S6) |
| R5-S6: a trip from Suggestions; the blur rule | **FIXED** | `bringTrip` drops Suggestions (AppNavigator:160); the Mac blur rule reads `isSearching` (SidebarPanel:61) |
| R5-S7: the iPad's cancelled inset task | **FIXED** | `guard !Task.isCancelled` (PadShell2:52) |
| R5-S9: the iPad hides, never closes; Search with its word | **FIXED** by reading | the binding hides (PadShell2:26–28); "Hide Trip Inspector" (:115); "Show Trip Inspector" in the trailing controls while hidden (:96–100); the word drawn as `HStack(Image, Text)` (:88–90). No render or test shows the word or either toggle |

**The branch's own items:**
1. Prompt and Home order: done (PanelChrome:24–28; HomeView:142–176). New Trip does nothing (RV2-S7).
2. The bar's title at small: done (PanelModels:119–126; PanelStack:39; PanelRoot:69, 73, 77). Watch RV2-N5 on the Mac.
3. Search identity: see the table above, RV2-M3 and RV2-S1.
4. Stop row: done (TripView:255–270; PanelModels:111–114; Shell2Map:27–40), except RV2-S8 and N7. Results with no query: done, though too widely (RV2-S2).

---

## Item 7: the 20 re-recorded references

Every before/after pair was extracted to `review-v2-scratch/refs/` (`*-before.png`, `*-after.png`, `*-pair.png`) and opened. None contains a live map picture: each is a Panel canvas with no MapKit view (rule 12 holds).

The sample checks hold on every image. 6:20 PM plus 21 h 24 min is 3:44 PM the next day (15:44 on the 24-hour ones), Dec 8–11 and 9 stops (SAMPLE-DATA line 40). Mesa Arch reads 7:24 AM 58, Delicate Arch 4:14 PM 31 and Goblin Valley 4:20 PM 46, each "tomorrow" (2.1 acceptance 6). Eastern Sierra Autumn reads Jan 22–24, 2027 and 6 stops, and Scouting reads 1 trip. On the 24-hour pair, 15:44 and 07:24 / 16:14 / 16:20 are the 12-hour times.

| Reference | What changed | Intended? | Times and counts | Verdict |
|---|---|---|---|---|
| k1-home-300-medium-light-12h (Mac) | prompt only | yes | reconcile | pass |
| k1-home-300-medium-dark-12h (Mac) | prompt only | yes | reconcile | pass |
| k1-home-300-medium-light-24h (Mac) | prompt only | yes | reconcile (07:24, 16:14, 16:20) | pass |
| k1-home-300-small-light-12h (Mac) | prompt only; it fits | yes | n/a | pass |
| k1-home-375-small-light-12h-ios | prompt; whole in the pill | yes | n/a | pass |
| k1-home-402-small-light-12h-ios | prompt; whole in the pill | yes | n/a | pass |
| k1-home-375-medium-light-12h-ios | prompt; Trips with New Trip above Saved Places | yes | reconcile | pass; New Trip blue (S7) |
| k1-home-402-medium-light-12h-ios | same | yes | reconcile | pass; S7 |
| k1-home-402-medium-dark-12h-ios | same | yes | reconcile | pass; S7 |
| k1-home-402-medium-light-24h-ios | same | yes | reconcile (15:44) | pass; S7 |
| k1-home-375-large-light-12h-ios | same; Saved Places below the trips | yes | reconcile | pass; S7 |
| k1-home-402-large-light-12h-ios | same | yes | reconcile (acceptance 6 rows) | pass; S7 |
| k1-home-402-large-dark-12h-ios | same | yes | reconcile | pass; S7 |
| k1-home-402-large-light-12h-ax3-ios | same; New Trip wraps to two lines; prompt shortened as before | yes | reconcile | pass with N9 |
| k1-home-empty-light-12h-ios | new description; New Trip button | yes (2.1 States) | n/a | pass; S7 |
| k1-home-empty-light-12h (Mac) | same; button in ink | yes | n/a | pass |
| k1-home-loading-light-12h-ios | prompt; order. **No chip visible any more** | order yes, the loss no | card reconciles | **fails its purpose (S3)** |
| k1-home-loading-light-12h (Mac) | prompt only; chips still "–" | yes | reconcile | pass |
| k1-home-offline-light-12h-ios | prompt; order. **No chip visible any more** | order yes, the loss no | card reconciles | **fails its purpose (S3)** |
| k1-home-offline-light-12h (Mac) | prompt only | yes | reconcile | pass |

Not caused by this branch, but visible on every phone Home reference:
- The Next Trip card lacks the three lines that frame 02 and 2.1 acceptance 8 require. That is RP5, which is F's in wave 2R.
- The chips are the old photo kinds, not the road categories. That is RP6.

**Not re-recorded but now stale:** the 24 K5 trip references that draw the Panel's trip bar (RV2-M2); two were opened and show Back.

---

## Tests weakened or unable to fail

No assertion was deleted. The only changed old test, `IterShellTests/Shell2Tests.swift:35–50`, was strengthened (one trip; `path == [.trip(other)]`).

| Test | Problem |
|---|---|
| `k1HomeScoresLoading` (iOS) and the offline reference | Their chips are off the canvas, so they cannot fail on a chip (S3) |
| K5 trip references (24) | Draw Back where the code draws Close and still pass, or were not run (M2) |
| `Shell2StopRowTests` (Mac :24, iOS :35) | Call `models.selectStop` directly. Nothing ties the row's button to it except `TripView.swift:270`. The harness cannot synthesise a tap, which is stated |
| `Shell2TripAndCardTests.closeOnTheTripsPage…` (:44) | Calls `navigator.closeTrip()`, not the bar's Close. No test shows that the Mac inspector draws a Close at all; `PanelBarLeadingTests` checks the enum |
| `Shell2TripAndCardTests.aSecondResultReplaces…` (:20–24) | Calls `find.select` and `showPlace` by hand. It asserts the path and that some card floats, not that the floating card shows the second place |
| `Shell2TripAndCardTests.aCardDocksAsAStackLevelAndStacksWhereItCannotFloat` (:33–36) | Its name promises stacking. It asserts only `!cardsFloat` |
| `Shell2TripAndCardTests.hidingTheInspector…` (:53) | Sets `inspectorHidden` directly, not through the toolbar button. It does check the label afterwards |
| `PanelHomeOrderTests.theNewTripButtonAsks…` (:26–31) | Calls `HomeView.newTrip` and asserts a request no shell presents |
| `PanelPromptTests` | No localisation exists, so "every locale" asserts the English literal four times. It pins the literal only |
| `MapSessionSearchIdentityTests` | Sound for the session, but never with a held command or an unready map. Nothing tests `Shell2Map`'s results branch (M3, S1) |
| `ShellReadyTests` | No failed-search case. Once added, it would show that the loosened gate passes a failure (S2) |
| `Shell2SidebarTests.aDockedCard…` | States that offscreen pixels are not drawn. It asserts only the model |
| The scratch run (dd83d2ef) | Proved nothing about pushing (N1) |
