# TESTING-INPUT.md: the real-input rig

Until this rig, nothing in the project ever sent a real tap, click or key to the app: every check was a model call or an offscreen render. The rig
drives the running app by real input and keeps the pictures a person then opens. A passing step is not proof until someone has looked at its picture.

## What runs where

| Platform | How | Where it runs | Needs |
|---|---|---|---|
| iPhone (and iPad later) | XCUITest, `scripts/test-input-ios.sh` | the rig's own simulator device ("Iter Rebuild", iOS 27.2), headless, nothing on the owner's screen | a `sim` hold of the lane |
| Mac | XCUITest: **not run yet** | a real window; it moves the real pointer and takes the keyboard | an unlocked, awake screen and either Automation Mode (a system setting, his password) or his click on a prompt: the owner's decision |
| Mac, without the pointer | `scripts/test-input-mac.sh flows`: the Accessibility API on the render copy's below-the-desktop window (`Tests/Input/Mac/ax.py`, `flows_mac.py`) | the render copy this worktree builds (bundle id `com.dwjames.iter.render`) | an UNLOCKED screen (the script exits 4 when it is locked) and Accessibility for the app that hosts our shells, which holds it |

## Safety

* The app under test is always the iPhone app on a simulator (`com.dwjames.iter.ios`) or the Mac render copy (`com.dwjames.iter.render`). One launch helper,
  `Tests/Input/Shared/InputApp.swift`, refuses anything else **before it launches**, and names the real Mac app (`com.dwjames.iter`) in its message.
  `InputGuardTests` pins that.
* Every launch carries `-IterShell new -IterInMemoryStore YES -IterSampleDataEnabled YES`, plus `-IterSeedTrip montana`, a fixed clock (`-IterNow`) and
  location, and never `-IterStorePath`. The helper refuses a launch without the in-memory switch or with a store path.
* The rig never opens `~/Library/Application Support/Iter`, never launches the real app, never changes a system or simulator setting, never kills a process by
  name (it stops only the pid it started, after checking the command line).
* One simulator at a time, under `sim.lock` (the lane's rule): the script exits 2 if another device is up. It never opens Simulator.app.
* **A device is touched only under a `sim.lock` that names this lane** (RULES-W1 rule I, 25 Dec 12:39Z, after a `simctl shutdown all` ran under another worker's hold). `sim_lock_guard`, defined once in `scripts/rig-sim.sh`,
  exits 9 with one line unless `ITER_SIM_LANE` is set and `~/Developer/claude/iter-rebuild/sim.lock/owner` begins with it (a lane that is only the start of the owner's first word is refused). Every script under `scripts/` that makes a
  device call sources `rig-sim.sh` and calls it before that call: `shot-ios.sh` (once, before every mode, `--cleanup` and `--shutdown` included), `test-ios.sh` (before the `simctl create` and again before the boot; `--print-device`,
  `--verdict` and `--self-test-cap` need no lock), `test-ios-package.sh`, `test-input-ios.sh`, `test-input-launch-ios.sh`. A hold script exports `ITER_SIM_LANE=<lane>` and starts as
  `take.sh <lane> 540 sim && { nohup bash <script> > <log> 2>&1 & disown; }`, so a "still waiting" (status 3) starts nothing. `Tests/Input/Tools/sim_guard_selftest.py` walks every file under `scripts/` (a device call is any `simctl`
  verb but `list`, `help` and `bootstatus`) and fails for one with a device call and no guard before it; it has red fixtures, re-reads every real script with its guard deleted, and runs the function under bash and zsh with a made-up `HOME`
  (no lock, another lane's, no lane, the lane's own, a prefix of the lane: 9 9 9 0 9). It is a text check, not a flow analysis (it does not know blocks), so a script with modes puts one guard at top level before them all.

## iPhone: `scripts/test-input-ios.sh`

```
scripts/test-input-ios.sh build               # xcodegen, the probe dylib, xcodebuild build-for-testing (a hold by itself)
scripts/test-input-ios.sh test                # InputGuardTests + the flows; pictures and trees to build/input/ios/<run>/
scripts/test-input-ios.sh test InputFlowsiOS/testFlow3_AddToTripThenRemove
scripts/test-input-ios.sh perf 5              # the performance flow, five fresh launches, with the probe
scripts/test-input-ios.sh --verdict LOG       # judge an xcodebuild log
```

The tests are `Tests/Input/iOS/*.swift` (target `IterInputTestsiOS`, scheme "Iter iOS Input"). Controls are found by the words a person reads on them
(`XCUIApplication.anyElement(labelContaining:)`), never by position. Each flow keeps a picture of every step, the accessibility tree when a control is not found,
and a log of its steps, as XCTest attachments; the script exports them from the `.xcresult` into `build/input/ios/<run>/pictures` and `.../text`.

**A pass is the script's last line, read from the log**: `test-input-ios: PASS, N tests`, which needs the run's own "Executed N tests, with 0 failures", no
`** TEST FAILED **` and an `xcodebuild` status of 0. Never an exit status alone.

### The cap on a run is real (25 Dec 2026, wave 1)

`timeout 900 xcrun simctl spawn ... xctest` never ended a run: `timeout` sends TERM once, `simctl spawn` ignores it, and the agent it started inside the simulator is not its child (a
run seen at 16 minutes under a 15-minute cap). Every run the rig makes now goes through `Tests/Input/Tools/capped_run.py SECONDS [--grace N] [--also-match BUNDLE] -- COMMAND`: it
starts the command in a session of its own, and at the cap ends only what it can show is its own, by two rules, each checked when the process is found and again just before every signal
(`ps` read afresh for that pid): a member of that session whose command line shows this worktree's path or `simctl`; and the xctest agent a `simctl spawn` started in the simulator, found
only through `--also-match ABSOLUTE_PATH` (anything not an absolute path is refused, exit 2) and ended only while its command line still holds both `/Agents/xctest` and exactly that path as a
whole argument (the session rule's "or simctl" allowance does not apply to it). Never an ancestor of the wrapper, never itself: TERM, 15 s, KILL. Status 124 means "ended by the cap";
the verdicts read 124 as FAIL whatever the log says. `scripts/test-input-ios.sh` (build and test) and `scripts/test-ios-package.sh` use it (`ITER_INPUT_TIMEOUT`,
`ITER_INPUT_BUILD_TIMEOUT`; `ITER_IOS_PKG_TIMEOUT`, `ITER_IOS_PKG_GRACE`), and the hold scripts wrap the whole script once more. Self-tests, no simulator and no build:
`python3 -I Tests/Input/Tools/capped_run.py --selftest` (27 rows: decoys with a different, an extended or a no-agent path stay alive, an ancestor that spells both strings out is never signalled, relative paths are refused, and a table of command lines for the rule itself) and `scripts/test-ios-package.sh --self-test-cap` (a fake runner that ignores TERM, with a detached agent that does too,
overstays a 3 s cap: it must be ended with status 124 in about 5 s, nothing of it left, an unrelated process untouched, and the verdict FAIL although the log says "passed"; a runner
in time must be PASS). With the old timeout-only form the same self-test fails (the run only ended after 96 s, by hand).

### The iOS 27.2 device is an iPhone Duo, not a phone-shaped one

The rig's 27.2 device ("Iter Rebuild") is the only device type the iOS 27.2 runtime here offers: an **iPhone Duo, 466 x 678 pt (1398 x 2034 px), with no top safe-area inset** (no status
bar band, no notch or island above the app: the sheet at full height starts 8 pt from the screen's top edge, and its grabber is centred 16 pt from it). Anything that is true of the Duo's
geometry is not true of a phone: on the iPhone 17 Pro (iOS 26.5, 402 x 874 pt) the same full-height grabber is at y=69. So:

* a gesture that starts or ends within about 30 pt of the top edge is a system gesture on the Duo (the Cover Sheet pull: "The drag that opened the Cover Sheet", below) and is not one on the phone;
  the rig's drags never start inside that zone (`dragSheetFull` leaves a full-height sheet alone);
* a flow that passes on the Duo says nothing yet about the same flow on a phone, and the reverse: run both before trusting either (the iPhone 17 Pro device is "Iter Shots iPhone 26.5", UDID `FC769993-9B97-4CE7-8149-7F5456299127`
  in `xcrun simctl list devices`; pass it as `ITER_IOS_UDID`);
* pictures from the Duo are 466 x 678 pt: do not compare them with a phone's by eye.

### The flows (WAVE-2-PLAN section 4)

1. **Launch, Home, open the trip.** Home lists "Montana Loop"; open it; the trip shows "Day 1" and its first stop.
2. **Search.** Focus the field, type "Whitefish", Return: Results has a row. Cancel: the keyboard is gone and Home is back.
3. **Add to Trip, then Remove.** Place card, Add to Trip, Montana Loop, Day 2; open the trip's Day 2: the row is there; open its card and Remove: the row must go.

Flow 3's last step failed on candidate-4 (`80ad3af3`) because Remove did nothing (`ActionTile("Remove", ...)` had no action): the rig seeing what was dead. On `rebuild` 32c3cd89
(candidate 5) a stop's card ends with a bordered destructive **Remove from Trip** (`PlaceCardView.swift:260`), wired at `:272` to `BuildModel.removeStop` and `navigator.back`. The first
run on that tip failed at the old control (the card has no Remove tile any more: the picture `flow3r-04-missing-Remove...` shows Saved, Directions, More); the flow now scrolls the
lazy card to its end, presses Remove from Trip, and reads the day strip fall from "2 stops" to "1 stop" (run `20261225T074451Z-test`: `test-input-ios: PASS, 9 tests`). It is split in
two tests: `testFlow3_AddToTrip` (Add, Day 2 goes from 3 to 4 stops) and `testFlow3r_RemoveFromTrip` (Remove, on the seeded Logan Pass).

### Known gaps the iPhone flows mark as expected failures (25 Dec 2026; `Tests/Input/iOS/InputTripEditiOS.swift`, iPhone 17 Pro on iOS 26.5, Release)

Flows 4 and 5 (add, reorder, Move to Day, Remove from Trip, the Undo toast and the shake), 6a to 6c (the More menu) and 7a to 7k (the second trip-editing hand-in) are plain tests, except the one gap marked with `XCTExpectFailure` (three non-strict assertions: `testFlow5b`, `testFlow5g`, the Command-Z expectation of `testFlow7k`), so the suite's own line can be green and honest:
* **Command-Z after Delete Trip works on the candidate-8 tree (`374d3e58`)** (`testFlow7i` is plain again; its strict mark was removed on 25 Dec): the key brought the trip back after 1.3 s and 1.1 s with the toast on screen (`20261225T223257Z-test`, `20261225T225653Z-test`; host evidence `evidence-43`, `evidence-44` outside the repository), and the restored trip opens with its days. The earlier miss (`20261225T184111Z-test`, "changed nothing") was the "Trip not found" state that `8ce94318` fixed, not the key route. The Command-Z follow-up `e3df0362` is not needed for it.
* **The one remaining gap: the first Command-Z right after a long-press menu or Duplicate is lost at times; cause unknown** (`testFlow5b` after a long-press Move to Day, `testFlow5g` at its 0.3 s round, and the Command-Z expectation of `testFlow7k` after More, Duplicate, Back; all non-strict, since they pass some of the time). The working routes are the toast's Undo and a shake. Seen on this tree: 5b missed once in `20261225T214834Z-test` (nothing in 8 s, a second press 3 s later worked; the non-strict mark let the test pass, `evidence-31`); 5g's 0.3 s round was lost once, its 1.5 s and 3.0 s rounds worked (`20261225T220355Z-test`); 7k after Duplicate: nothing in 8 s once and worked after 1.6 s once, the toast not on screen at either press (`evidence-44`, `evidence-45`). Earlier trees: 5b passed 1 of 5 iterations (`20261225T202626Z-test`), 1 of 2 single runs (`20261225T181835Z-test` failed, `20261225T184111Z-test` passed). At each miss: no keyboard, alert, popover or sheet; a second press 3 s later worked. Evidence outside the repository: `~/Developer/claude/iter-rebuild/logs-input-rig/evidence-23/` and `evidence-31/` (pictures and trees of the misses) and `flowsN-23-a.out`.
* **Flow 4's reorder drag: settled on `043f58eb` (fix-reorder-drop), 3 of 3 in `20261226T013656Z-test`** ("Executed 3 tests, with 0 failures (0 unexpected) in 324.065 s"). The test is plain, with no mark. Before that commit, in Edit mode a press-and-hold on a stop row opened the row's menu (Move Up, Move to Day, Remove from Trip) instead of lifting it, because the row carried a `.contextMenu` over the `.draggable`: pressing the title for 0.6 s and dragging passed 2 of 6 runs and failed 4 on `374d3e58`; pressing the row's own `Drag` handle (the `line.3.horizontal` image, 17 x 8.7 pt) lifted the row and it never travelled (`20261226T001620Z-test`), and a 1.0 s hold, or 0.6 s at 150 px/s, ended in the menu (`20261226T002828Z-test`, `20261226T003920Z-test`; frames in their `pictures/` folders, outside the repository). The fix removes the menu from rows in Edit mode on the iPhone and splits a card's drop in halves. Flow 4 now makes two drags in Edit mode, each by Goblin Valley's handle (press 0.8 s, `.slow`, hold 0.5 s before the release): onto the UPPER half of Delicate Arch's card (order becomes Goblin Valley, Delicate Arch; toast `Move Up`), then onto the LOWER half (Delicate Arch, Goblin Valley; toast `Move Down`), and asserts that no menu with `Move Up` is on screen after either. The row travels under a synthesized finger; the recording shows the lift, the dragged preview over the card with the accent edge, and the drop (`pictures/flow4-drag-a-mid-gesture-iter1-102s.png`, `flow4-drag-b-mid-gesture-iter1-131s.png` in that run's folder). One trap in the test, not the app: a drop near the screen's bottom edge makes the list auto-scroll under the finger and the drop is refused (the first run of the two-drag flow, `20261226T012257Z-test`: drag a landed 3 of 3, drag b 0 of 3 with the drop at y 814 to 828 of 874, the dragged preview ending below the `Add Stop` row with the refusing green plus). So `dragRow` scrolls until the drop point is off the bottom edge (the end of the day's content limits it: the drop was at y 745). Drag b only runs when drag a landed, so it cannot pass on the order it started with.

### Flow 8: Start Trip traps the window, and the trip's sheet freezes the app when dragged to full (26 Dec 2026, `Tests/Input/iOS/InputStartTripiOS.swift`, `ba651568`, Release, iPhone 17 Pro on iOS 26.5)

Launch: `InputApp.Scenario.canyonToday` (the sample store, clock Dec 8 9:00 AM; the sample trip reads Dec 9 to 12). Both tests are red today and are not marked.

* **`testFlow8_StartTripThenBackToHome`** (run `20261226T022737Z-test`, 43 s). On the trip's page Start Trip is there (a blue 107 x 42 pt button beside the name, hittable, at the sheet's own height; no drag needed). One tap on it swaps the page for the Go tray: the words on screen are only "No trip running", the search field is gone (0 search fields) and the only control left besides the map's three is the Sheet Grabber (picture `flow8-03-after-start-trip`). The ways back, in order, each from what the screen then showed: the Back control (none on screen), a swipe down on the sheet (still the tray), a tap on the map (still the tray), the search field (none on screen), the left-edge swipe (it pans the map; still the tray), a swipe up on the tray (the tray fills the screen with the words "No trip running" and nothing else): none shows Home or the trip (`flow8-04` to `flow8-09`, and the per-way lines `way back "...": the screen now shows ...` in the log). The assertion is the behaviour we want (after tapping anything on a trip's page a person can get back to Home, or, with no Start Trip on the page, the Back control shows Home), so it fails with the six lines. When Start Trip is removed from the page the same test must pass by the Back control.
* **`testFlow8b_TripSheetDragToFullStaysAlive`** and its family (26 Dec, `ba651568`, runs `20261226T022737Z-test`, `20261226T024403Z-test`, `20261226T030024Z-test`; the table with every variant is `~/Developer/claude/iter-rebuild/logs-input-rig/freeze-8b/variants.txt`, outside the repository). Dragging the trip page's sheet up stops the app answering **on Canyon Country with Day 1 selected, and not on the other trips or days measured**: each variant is its own launch with the stall probe in the app and a 30 s budget on the drag (a watchdog SIGKILLs the app, by the pid the probe logged, when the drag call has not returned; the drag call blocks while the app does not answer). Frozen (killed at 30 s, probe: a stall that starts about 1 s into the call and never ends): Canyon Day 1, medium to the top (8b; also with the clock on Dec 7, 8f) and medium up 0.20 of the screen at 120 pt/s (8d). Fine: the Montana Loop to the top (2.4 s, longest block 0.15 s, 8c) and up 0.20 slowly (3.3 s, 8i); Canyon with **Day 4** selected, to the top (2.5 s, 8g); Canyon Day 1 up only 0.03 of the screen (2.2 s, 8h); Canyon Day 1 down to small (3.3 s) and from small up to medium (4.3 s, longest block 0.14 s, 8j). So it is not the drag, the clock, the Start Trip state or the sheet's size: it is Canyon's Day 1 content coming into the sheet when the sheet grows past medium. The growth steps pin it (`testFlow8l` to `8o`, run `20261226T033454Z-test`, Canyon Day 1, slow at 120 pt/s, each its own launch): 0.03 of the screen (26 pt) and 0.06 (52 pt) fine, 0.10 (87 pt), 0.14 (122 pt) and 0.17 (149 pt) frozen and killed at the 30 s budget. So the freeze starts between 52 and 87 pt of growth. In the pre-drag tree (`flow8l-02-trip-page-hierarchy`) the medium sheet ends at y 874 with the day strip (825 to 879) at its bottom edge, `Day 1, Wednesday, December 9` at 892 to 911, `Lodging in Page` at 913 to 931, and the first row of the Day pane (`Leave, 8:47 PM MST`, then Arrive 8:54 PM MST, Driving 7 min, Distance 5.1 mi) from 938 to 988: that row, 64 to 114 pt below the edge, is what enters the sheet between the 0.06 and the 0.10 step. A second way into the same freeze needs no drag of the grabber: scrolling Day 1 down from the top of the page at large shrinks the sheet to medium and the app stops answering as it arrives (run `20261226T031307Z-test`, 03:14:58.7Z; the way up by a scroll swipe did not freeze). Correction of an earlier sentence of this note: a page "built at full height from the start" was never tested on Day 1; the trip opens at medium whatever the Home sheet was, and flows 4 to 7 select Thursday (Day 3) before they move the sheet, so they never touched Day 1. The XCTest spindump of the first run (`freeze-8b/main-thread-stack-trimmed.txt`; 188 samples, 5 s, the main thread inside `-[_UISheetInteraction handlePan:]` > `layoutBelowIfNeeded` the whole time, two SwiftUI hosting views laid out one after the other, samples 1-130 and 132-188, so one pass that is slow and not many) shows 4 percent of the samples in our code, all of it `TimelineRowFrame.spineAndLane` (the `GeometryReader` in each row's background; `FontMeasure.lineHeight`, `IterColor.resolve`, the spine's `Path`), and the rest in SwiftUI: nested `LazyStack.measureEstimates` (four deep) and `_LazyLayout_Subviews.apply` under a `ScrollViewLayoutComputer` and `SizeFittingLayoutComputer`, `_PaddingLayout` and `_FlexFrameLayout.sizeThatFits` hundreds of levels deep (stack depth up to 343), `StyledTextLayoutEngine` text measuring; no `ViewThatFits`, no layout of ours. Footprint 1.5 GB; the main thread was on a CPU for 1.85 s of the 5 s. Not established: which row of Day 1. Flow 8c, 8g, 8h, 8i, 8j and 8m pass today and stay as guards; 8b, 8d, 8f, 8l, 8n and 8o are red on every tree before `fix-timeline-freeze` and are not marked (they pass on candidate 12, see below). The earlier variant that dragged small up by 0.20 of the screen stayed at small (the release snapped back) and is not kept; 8j drags 0.34.

**Freeze fix acceptance by real input (26 Dec 2026, `fix-timeline-freeze` 5484cd1a, inside `candidate-12` `1bd17934`; Release, iPhone 17 Pro on iOS 26.5; the test file of `rig-files-6` over the tree, nothing else).** Each launch has the stall probe at 100 ms and a 30 s budget per drag (the app is ended by the pid the probe logged). The unfixed tree, `rebuild` `848c9634`: `testFlow8d` killed at the budget (30.1 s, the probe's stall open from +1.4 s, run `20261226T082116Z-test`). On candidate 12 every drag returned in 1.1 to 3.6 s and the app answered after each in 1.0 to 1.6 s: 8b (Canyon Day 1, to the top) twice (2.7 and 2.6 s, longest block 0.12 and 0.14 s) and 8d (up 0.20 slowly) twice (3.5 s, no block over 100 ms) in `20261226T083049Z-test`; the growth steps 0.06, 0.10, 0.14 and 0.17 of the screen (2.5, 2.8, 3.1, 3.3 s), Day 4 (8g to the top 2.7 s, 8p slow 3.6 s) and the Montana trip (8c to the top 2.7 s, 8i slow 3.5 s) in `20261226T084944Z-test`, "Executed 8 tests, with 0 failures"; the scroll-and-shrink route `testFlow8q` (three swipes up on the page, four swipes down that take the sheet from large through medium, resting at medium or going on to small) twice in `20261226T090656Z-test` (every swipe 1.1 to 3.2 s and answered; one swipe at a host load average of 145 had a 0.95 s and a 1.20 s block, the repeat at 105 to 113 had 0.11 s at most). The host load average (1 minute) at the drags ran from 58 to 148, not quiet; the control ran at 101. Flow 4 on the same tree, three iterations: iteration 1 failed (the row lifted and did not travel, no menu, load 103), iterations 2 and 3 passed (load 98 and 62), `20261226T092339Z-test`. Not proven: iPad, a real device, any other day of either trip than Canyon Days 1 and 4 and the Montana trip's Day 1.

### Flow 9: which interface the iPhone app comes up in (26 Dec 2026, `Tests/Input/iOS/InputDefaultShelliOS.swift`, Release, iPhone 17 Pro on iOS 26.5)

The operator's word made the new interface the default (branch `flip-default`: `LaunchOptions` reads no `-IterShell` argument as new and `-IterShell old` as old). Every other flow passes `-IterShell new` itself, so none of them could tell. `InputApp.launch` now takes a `ShellSwitch` (`.new`, the default of every earlier flow; `.old`; `.omitted`, which leaves `-IterShell` out of the argument list altogether). The guard test `InputGuardTests.testAnOmittedShellSwitchIsReallyOmittedAndTheOldOneIsNamed` pins that an omitted switch is not in the list (no `-IterShell`, no `new` or `old`, the other switches unchanged) and that a launch which says it omits the switch is refused if `extra` carries one; and the hold's watcher (`scripts/holdCand.sh` outside the repository) records the running app's own command line from `ps` (the app is a host process on the simulator): `Iter.app/Iter -IterInMemoryStore YES -IterSampleDataEnabled YES -IterClock 12 ...` for 9a, `Iter.app/Iter -IterShell old -IterInMemoryStore YES ...` for 9b.

* **`testFlow9a_NoShellArgumentComesUpNew`**: launch with no shell argument; the new interface must be up.
* **`testFlow9b_ShellOldComesUpOld`**: launch with `-IterShell old`; the old interface must be up.

The markers, and why they cannot both be true. The app's root is one `if`/`else` (`IOSLaunchRoot` in `iOS/Sources/App/IterIOSApp.swift`): `Shell2Root` when `shell.container.options.shell == .new`, `IOSRoot` otherwise, two different view trees. New only: Home's search field with the prompt "Search or plan a trip" (`PanelChrome`) and Home's "More" button; the new interface has no tab bar. Old only: a tab bar with four buttons, "Find", "Trips", "Saved", "Go" (`PhoneSheetContent`'s `TabView`, `iOS/Sources/Shell/PhoneShell.swift`), built only by `IOSRoot`. A screen with the Panel's search field and the four-button tab bar would need both arms of the one `if`/`else`. The system's document picker draws a tab bar of its own (`DOC.browsingModeTabBar`) with other buttons and not on Home.

Red, then green. On the tree WITHOUT the flip (`ba651568`, candidate 10; run `20261226T055115Z-test`): 9a fails, "Executed 3 tests, with 3 failures": `with no -IterShell argument the NEW interface comes up: Home's search field "Search or plan a trip" and its More button are on screen (search field "Search or plan a trip": false; More button: false; tab bar: true; tab buttons present: Find, Trips, Saved, Go)`, and the app's command line carries no `-IterShell`: the old interface came up. 9b passes there (9.8 s) and so do the guard test (0.05 s): the old interface's markers are the ones above. On `candidate-11` (`310c81c2`; run `20261226T060558Z-test`): 9a passes (31.6 s: `search field "Search or plan a trip": true; More button: true; tab bar: false; tab buttons present: none`) and 9b passes (14.5 s: `tab bar: true; tab buttons present: Find, Trips, Saved, Go`).

Candidate 11 by real taps (`310c81c2`, the tree of `candidate-11` with the test files of `12d77d05` laid over it, Release, iPhone 17 Pro on iOS 26.5, 26 Dec; every line is the xcodebuild line of the named run folder under `build/input/ios/`, `xcodebuild.log`): 9a passed (31.6 s) and 9b passed (14.5 s) in `20261226T060558Z-test`; 3r passed (45.8 s), the guard test (0.1 s), 6a, 6b and 6c (36.7, 24.2 and 27.4 s) in `20261226T064754Z-test`; flow 8 passed (31.7 s: Start Trip is not on the trip's page and the Back control reaches Home) and 7i passed (35.4 s: Command-Z after Delete Trip worked after 0.9 s with the toast on screen) in `20261226T072750Z-test`; 5e (Remove from Trip, then the toast's Undo) passed (64.9 s, "test-input-ios: PASS, 1 tests") in `20261226T073610Z-test`, after a first launch of it failed in `20261226T072750Z-test` before it tapped anything (the app took 60 s to idle and its accessibility server was not found, `kAXErrorServerNotFound`, at a load average above 100; the next test in the same run launched and passed). Flow 4, three iterations a run: 2 of 3 in `20261226T071234Z-test` ("Executed 3 tests, with 1 failure": iteration 1 failed at drag a, the row lifted and did not travel, no menu, host load 28 to 60; iterations 2 and 3 passed, 110.0 and 118.7 s), then 3 of 3 in `20261226T073917Z-test` ("Executed 3 tests, with 0 failures", 105.0, 108.3 and 108.8 s). Its first try, `20261226T062410Z-test`, had the app not idle for 269 s after the first page scroll on Thursday (load average above 180) and was ended by the cap; the 8b freeze is in this tree and none of these runs separates it from load. The 8b family was not run on it.

### What the first runs found (24 Dec 2026, candidate-4 `80ad3af3`, iOS 27.2 simulator)

* **The sample's search answers only the sample's own words.** With the map in Montana "Whitefish" and a bare "viewpoints" both find "No Results" (in the Moab world too);
  "viewpoints near Canyonlands", the sample's own recent search, finds 2 Places. The flows type that.
* **The simulator device is an "iPhone Duo"** (466 x 678 pt, 1398 x 2034 px): the iOS 27.2 runtime on this Mac supports no other device type. A phone-shaped screen exists only on iOS 26.5.
* **A drag of the sheet's grabber sent the app "Home" in the first runs: the rig's own gesture, explained and cured below** ("The drag that opened the Cover Sheet").
* **The trip page's back button has no label** (accessibility identifier `BackButton` only): VoiceOver cannot name it.
* **Remove on a stop's card does nothing** (`testFlow3r_RemoveFromTrip` fails: the strip still says 2 stops, the card is unchanged).

### The drag that opened the Cover Sheet (24 Dec 2026; `Tests/Input/iOS/InputSheetDragiOS.swift`)

**What it was.** Five of the first holds ended with the app "sent to the background" about a second after a drag of the sheet (the app's log: `Deactivation reason added:
5 SystemAnimation`, then `1 NotificationCenter`, then `11 Suspension`; the recording shows the Lock Screen's wallpaper, then black; the process stays alive; XCUITest then
times out trying to open the app). It is not a crash, not the Home gesture and not the bottom edge. It is **SpringBoard's Cover Sheet pull** (Notification Center / Lock
Screen) answering a drag that starts 16 pt below the screen's top edge.

**Why that drag happened.** The flows' `dragSheetFull` drags from the middle of the sheet's grabber to 4% of the screen's height (27 pt on the 678 pt iPhone Duo). From the
half-height sheet the grabber is at y=288, so that is a long drag UP. But a tap on a day cell makes XCUITest "Scroll element to visible" first: at the half-height detent the
day strip lies below the screen's bottom edge (the "Sun 13" cell at y=713 on a 678 pt screen), and a scroll of a half-height system sheet's content takes the sheet to full
height ("Expanded": the grabber moves to y=4..28, centre y=16, the sheet's top edge to y=8; the Duo has no top safe-area inset). Then the same drag starts at y=16 and ends at
y=27: an 11 pt pull DOWN, entirely inside the top-edge zone. The system log of that second (`SpringBoard`, `systemlog.txt`):

    SBGrabberTongue gestureRecognizerShouldBegin: <SBCoverSheetPresentationGestureRecognizer> (CoverSheetGrabberTongue-edgePullGestureRecognizer-1)
    [CoverSheet] Present gesture: Began   position: 27.000000 velocity: 79.689055

The app does nothing in that second but receive the touches and then `applicationWillResignActive` (its log, `Tests/Input/Tools/lifecycle_events.py`).
Tapping a day cell by itself changes no detent (`testE8`: the cell tapped by its own coordinate with the strip already on screen: "Expanded" before and after; on the iPhone-shaped
26.5 device, where the strip is on screen at half height, the tap leaves the sheet at "Half screen"). The app sets a detent when a trip opens (`AppNavigator.showTrip`,
`AppNavigator.swift:203`: medium) and nowhere on a day's selection.

| Experiment (`InputSheetDragiOS`) | iPhone Duo, iOS 27.2 (466 x 678 pt) | iPhone 17 Pro, iOS 26.5 (402 x 874 pt) |
|---|---|---|
| geometry, half-height sheet | grabber centre y=288, sheet top y=280 | grabber centre y=422, sheet top y=415 |
| geometry, full height | grabber centre **y=16**, sheet top y=8 | grabber centre **y=69** (status bar and island above it; "Map Modes" at y=70) |
| geometry, lowest detent (`testE9`) | grabber centre y=588, **89 pt above the bottom edge** | y=787, **86 pt above the bottom edge** |
| day strip at half height | below the screen's bottom edge (the "Sun 13" cell at y=713), so a tap scrolls the sheet to full height | on screen: a tap leaves the sheet at half height |
| E2 trip open at half height, the flows' drag UP (288 to 27) | stayed | (the setup drags of every 26.5 run: stayed) |
| E1 day tap, then the flows' drag | **left the app** (2 runs, one with a recording) | stayed (the drag is from y=422 up) |
| E3 full-height sheet, no trip, no tap, the flows' drag (16 to 27; 69 to 34) | **left the app** | stayed |
| E4 the same drag slowly (0.5 s press, slow velocity, 0.5 s hold) | stayed | not run |
| E7 the grabber pulled down 390 pt (what a person does to collapse the sheet) | stayed; the sheet went to half height | not meaningful (the sheet was at half height) |
| E6 body drag down (no effect), then the 16-to-27 drag | the app was deactivated for 0.7 s and came back | not run |
| E8 a day cell tapped by its own coordinate, strip on screen | detent unchanged ("Expanded") | detent unchanged ("Expanded") |

So: the quick 11 pt flick from the full-height grabber opens the Cover Sheet on the Duo; a long pull or a slow one does not; on the iPhone-shaped device the full-height grabber is
69 pt down and the same code path cannot reach the top edge. **The cure is in the rig**: `dragSheetFull` reads the grabber's value and does nothing when it says "Expanded", and the
flows tap the day cell again (`testFlow3r` now taps Day 1's cell and passes through to its real failure, Remove). Nothing in the app was changed.

**Not shown by this:** what the owner saw. On a phone-shaped screen the full-height grabber is not in the top zone, so this gesture does not explain a crash to the Home Screen
there; no app-caused deactivation appears in any of the 26 runs kept before the Release one (`lifecycle_events.py` on each `applog.txt`: the only non-launch deactivations are the eight
Cover Sheet runs, five of them in the flow runs and three in these experiments, one 0.7 s blip, and the harness's own Home press between two experiments).

Run one experiment: `ITER_INPUT_RECORD=1 ITER_INPUT_RECORD_DISPLAY=1 ITER_INPUT_SYSLOG=1 scripts/test-input-ios.sh test InputSheetDragiOS/testE3_FullHeightThenDrag` (the Duo has
two displays; `RECORD_DISPLAY=1` is the one XCUITest shows). One experiment per `xcodebuild` and a freshly booted device between them: after a Cover Sheet the next launch cannot
get through.

### Performance

`perf` runs the flow N times (default 5), each from a freshly launched app, with `Tests/Input/Probe/InputProbe.c` injected into the app under test only
(`DYLD_INSERT_LIBRARIES` in that launch's environment; it changes nothing in the app and is never loaded elsewhere). The probe keeps the app's console in a
file, and a watchdog thread asks the main queue for an answer every 25 ms; when the answer is more than 250 ms late it records the main thread's stack
(suspend, read the frame-pointer chain, resume) every 100 ms until the answer comes. The script demangles the Swift names and prints the table
(`Tests/Input/Tools/summarize_perf.py`).

**It is a simulator on a Mac, not a phone.** Every time includes XCUITest's own cost (an accessibility snapshot before and after each step). A stall whose stack is
XCTest or AX frames is the test's, not the app's.

#### Debug against Release, same head, same device (24 Dec 2026, iPhone Duo on iOS 27.2, each five runs in an exclusive hold)

The Release build is `ITER_INPUT_CONFIG=Release ITER_INPUT_DERIVED=build/DerivedData-input-ios-release scripts/test-input-ios.sh build` (about 250 s cold): `xcodebuild -configuration
Release ITER_RIG_FLAGS=ITER_RIG` (what `scripts/render.sh` does for the Mac render copy), so the rig's launch switches, the Montana seeding and the first-frame line are compiled in;
the product is `-O -whole-module-optimization`, one 45 MB `Iter` binary and no `Iter.debug.dylib`. The probe loads in Release (10 of 10 launches). No change to the project files was needed.

| (ms; run 1 / median of five) | Debug, 21:10Z | Release, 23:50Z |
|---|---|---|
| first frame, Montana launch (the app's own line, from process start) | 21591 / 6147 | 7259 / 4743 |
| first frame, Canyon launch | 8191 / 6112 | 5233 / 5033 |
| Home row present (test clock, from the launch call) | 26832 / 8375 | 11106 / 6962 |
| tap the trip, Day 1's title present | 13611 / 3036 | 3870 / 2882 |
| main-thread stalls over 250 ms per launch, Montana (runs 1 to 5) | 7 4 5 5 5 | 6 3 3 4 4 |
| longest stall per launch, Montana | 9408 3272 2884 2161 2241 | 2819 2082 1852 1840 1870 |
| stalls that began after the first frame, Montana | 2 1 2 2 2 | 3 1 1 1 1 |

(`python3 -I Tests/Input/Tools/compare_perf.py LABEL DIR LABEL DIR` prints the whole table, with the Canyon launch and the other steps.) A Release build takes about 1.4 s (23%) off the median
first frame and removes the first launch's 9.4 s stall; it does not remove the launch's blocks: in every Release launch the main thread is blocked for about 1.9 s at 0.8 s (its first sample: dyld loading a bundle for
`-[UIApplication _accessibilityBundlePrincipalClass]`, present because the run is a UI test; the next: the Swift runtime's protocol-conformance and generic-metadata scans; how the
1.9 s splits between the two was not measured), for 1.1 to 1.4 s at about 3.0 s (the same place and
length as Debug's `MKMapView.init(frame:)`, `MapController.swift:142`; its app frames are not resolved in Release, see below) and for 0.4 to 0.5 s at about 7 s (SwiftUI building the
first Day view). Release app frames show as `?` in the probe's stacks (the app's local symbols are not in the binary's symbol table), so "the app's own code" is not attributed in
Release; the probe would need to log the image's load address and the script to run `atos` with the dSYM.

#### The app alone, without XCUITest (25 Dec 2026): most of the "4.7 s to a first frame" was the UI test's

`scripts/test-input-launch-ios.sh` launches the same Release app with plain `xcrun simctl launch` (the console in a file, the Montana switches, nothing injected, no test runner,
no UI-test accessibility): first-frame and content-ready are the app's own lines (`Rig/Shared/LaunchTimer.swift`, ms since the kernel started the process, dyld included).
Each device was shut down, booted, the app installed, 15 s settled, then five launches with a `terminate` and 3 s between them (run 1 is the first launch after a boot,
while the system's own start-up work is still running: load average 94 on the Duo, 45 on the phone).

| ms since process start (Release) | run 1 | runs 2-5 | median of five |
|---|---|---|---|
| iPhone Duo, iOS 27.2, **no XCUITest**: window appeared | 1551 | 875, 755, 718, 732 | 755 |
| iPhone Duo, iOS 27.2, **no XCUITest**: first frame (content ready is the same ms or 1 later) | **2359** | **1214, 1056, 1055, 1087** | **1087** |
| iPhone 17 Pro, iOS 26.5, **no XCUITest**: first frame | 1241 | 777, 802, 769, 771 | 777 |
| iPhone Duo, **with XCUITest** (the Release perf flow, 23:50Z): first frame, Montana launch | 7259 | 5015, 4730, 4670, 4743 | 4743 |
| iPhone Duo, **with XCUITest** (the same flow again, 00:21Z): first frame, Montana launch | 5529 | 5015, 4831, 4900, 4761 | 4900 |
| iPhone Duo, no XCUITest, the Montana trip open at launch (`-IterPanel trip -IterSheetDetent large`; probe injected; six launches, not five) | 1524 (first of the plain-probe set) | 1308, 1254, 1594, 1246, 1259 | 1283 (median of the six) |

With the probe injected (3 plain Montana launches: 1080, 1041, 1076) the numbers are the same as without it: the probe is not what is slow. With the trip open the first Day view
costs about 0.2 s more before the first frame.

**What a person sees** (`rec-*-sheet.png`, a recording of the launch, a frame every 0.15 s): the Home Screen, the system's zoom of a blank white card (about 0.4 s), then a blank cream
screen (about 0.4 s on the Duo; on the phone the map's buttons and the "Maps Legal" mark are already on it), then the map's grid with the Home sheet at once, and the terrain tiles about
0.15 s after that: about 1.1 s after the tap on the Duo, about 0.8 s on the iPhone 17 Pro. `UILaunchScreen` is an empty dictionary, so the system shows its plain background; there is no
launch image and never seconds of white.

**Where the 4.8 s under XCUITest went** (`scripts/test-input-ios.sh perf 5` with the probe's frame bases, symbolicated by `Tests/Input/Tools/symbolicate_stalls.py` with the Release dSYM;
ms after the process started; ten launches, five Montana and five Canyon, run `20261225T002148Z-perf`):

| block | began | length | what the main thread was doing (samples every ~50 ms) |
|---|---|---|---|
| A | 1.05 s (1.03 to 1.08) | 1.97 s (1.85 to 2.32) | **218 of 263 samples (83%) in `-[UIApplication(UIKitApplicationAccessibility) _accessibilityBundlePrincipalClass]` -> `-[NSBundle loadAndReturnError:]` -> dyld, called from `UIApplicationMain`**: UIKit loading its accessibility bundle. In all ten launches; in none of the eight plain launches that were sampled from the first moment (`20261225T001956Z-launch-duo-early`). Nothing of the app is on those stacks. |
| B | 3.7 s (3.3 to 4.3) | 0.92 s (0.77 to 1.13) | the first scene's own work, which also runs in a plain launch (about 0.5 s there, before the first frame): `MKMapView.init(frame:)` <- `MapController.init` (`MapController.swift:142`) <- `MapController.shared` (`:133`) <- `IterMapView.controller()` (`IterMapView.swift:35`) <- `makeUIView` (`:27`): 10 of 58 Montana samples (17%), in 3 of 5 launches; `PinBitmapCache.render` (`PinBitmapCache.swift:101`, SwiftUI `ImageRenderer.cgImage` on the main thread): 14%, in all 5; `HostedSearchBar.makeUIView` (`SheetSearchField.swift:77`): 3%; the rest SwiftUI's first evaluation of the sheet (`ObservableObject.objectWillChange` and `DynamicPropertyCache.fields(of:for:)`, both `swift_conformsToProtocol` lookups, once per type), `StopClusterLabel.measuredWidth` (`StopClusterLabel.swift:132`) |
| C | 7.5 s (7.2 to 7.7) | 0.44 s (0.32 to 0.55) | the first Day view after the tap: 40% of 20 Montana samples in `DynamicPropertyCache.fields(of:for:)` (SwiftUI reflecting on view types, first use); the same block without XCUITest (trip open at launch, `20261225T000822Z-launch-duo`, 320 to 590 ms) shows `TimelineRowFrame.lane` <- `TimelineMetrics.laneWidth` (`TimelineMetrics.swift:15`) <- `FontMeasure.widestTime` (`ScoreChipMetrics.swift:139`) <- `ScoreChipMetrics.localeKey` (`:127`), a string interpolation that does a protocol-conformance lookup; `TimeText.shortDurationText` (`TimeText+Formats.swift`) |

First frame under XCUITest: median 4.97 s over the ten launches (4.76 to 5.53 s). The probe starts 0.35 s (plain) or 0.50 s (XCUITest) after the process does, and ignores anything shorter than 250 ms
(100 ms in the `early` launches), so about 1.9 s of the 3.9 s difference to a plain launch is not attributed: B runs about twice as long as in a plain launch, and there are pieces below the threshold.

## Mac: the Accessibility route (`scripts/test-input-mac.sh`)

`build` builds the render copy; `flows` launches ONE render copy per flow (own pid, in memory, sample data, Montana Loop seeded, window below the desktop) and drives it
with `Tests/Input/Mac/flows_mac.py` over `ax.py`: `AXPress` on the real controls and key events posted to that pid. Flows 1 and 2 are written; each ends in a
summary line ("test-input-mac: flow2 PASS 7/7 checks") and keeps the accessibility tree and a window picture (`screencapture -l`) at its steps in `build/input/mac/<run>/`.

* **Where it lives, and why.** `ax.py` is the trip-costs builder's scratch driver (`~/Developer/claude/iter-trip-costs/tcsm/ax.py`), copied here with its origin in the file's
  header, because that folder is one worker's scratch and not a dependency. It is in `Tests/Input/Mac/` beside the flows rather than under `Rig/`, because `Rig/` is
  compiled into the app and this is test code; the Mac XCUITest bundle, when the owner allows it, goes in the same folder.
* **The typed-character path.** The first key sender posted an event whose character it had overridden, so the field received the override and not the key.
  `ax.type_text` now posts one key press and release per character (US-layout key codes, Shift for capitals and shifted punctuation) and raises on a character
  with no key; `flows_mac.py` reads the field back and fails the check if the typed text did not arrive.
* **What a pass does not prove:** a real pointer click (`AXPress` is not a mouse event, so a view that swallows clicks would not show), dragging, and on-screen
  hit-testing (the window is below the desktop). That is what the Mac XCUITest session is for.
* **Needs an unlocked screen**, and each key flow takes keyboard focus for its seconds (`AXFrontmost`; the previous front app is put back at the end). The script
  refuses to start (exit 4) while `CGSSessionScreenIsLocked` is set. **It has not been run on the Mac yet**: it was written in wave 0 while the screen was locked.
* Never the real app: the script reads the bundle id of the app it opens and refuses anything but `com.dwjames.iter.render`; it stops only the pid it started, after
  checking that pid's command line, and passes `-IterSmokeQuitAfter` so an abandoned copy quits on its own.

### Where the main thread stalls ("froze"), by flow (25 Dec 2026, rebuild 32c3cd89, Release, probe at 100 ms)

`scripts/test-input-ios.sh stalls [RUNS] [testStallsFlow1 ...]` runs the five flows of `Tests/Input/iOS/InputStallsiOS.swift`, RUNS (5) times each, every run from a fresh launch of the Release app with the
injected probe (`ITER_STALL_THRESHOLD_MS=100`; no app file and no Rig change: the probe is a dylib loaded into this one process by the test). Each step is stamped with the wall clock
(`steps-<flow>-run<N>.txt`); `Tests/Input/Tools/stall_report.py` puts each stall in its step (`stalls-...` times are the probe's t0-unix plus its own clock), says how long it was, classes it
(**app**: an app frame is on the sampled stack; **test traffic**: UIKit accessibility or XCUITest's own queries, which the test causes; **system**: no app frame on the stack) and
names the innermost app frames with file and line from the Release dSYM. The flows: `flow1` (launch, Home, open the trip, 4 s with no input), `days121` (open the trip, Day 2, Day 1),
`scrollday2` (Day 2, sheet to full height, swipe up through its timeline until two screens in a row are identical), `stopcard` (open the trip, Logan Pass's card, Back, and again) and `search`
(flow 2: focus, type, Search, Results, clear, Cancel). Raw files, per run: `build/input/ios/<run>/stalls/`; the reports: `iphone265-stalls-combined/stall-report.txt` (iPhone 17 Pro, iOS 26.5)
and `duo-stalls-combined/stall-report.txt` (iPhone Duo, iOS 27.2); each lists every stall over 100 ms.

After the first frame, app and system stalls over 100 ms, five runs of each flow (a "frozen" run is one with a stall over 500 ms, the lead's word for it):

| flow | iPhone 17 Pro (26.5): stalls, longest, runs over 500 ms | iPhone Duo (27.2): stalls, longest, runs over 500 ms | which step |
|---|---|---|---|
| flow1 | 9, 433 ms, **0** of 5 | 5, 651 ms, **5** of 5 | opening the trip |
| days121 | 7, 651 ms, **3** of 5 | 11, 875 ms, **5** of 5 | opening the trip (switching days: 115 ms at most on the phone, 254 ms on the Duo) |
| scrollday2 | 12, 604 ms, **1** of 5 | 9, 808 ms, **5** of 5 | opening the trip; the sheet to full height 123-238 ms; **no stall over 100 ms in any of the swipes** |
| stopcard | 37, 702 ms, **1** of 5 | 39, 797 ms, **5** of 5 | the first card (0.45-0.70 s phone, 0.49-0.80 s Duo, every run); opening the trip 0.40-0.43 s phone, 0.52-0.54 s Duo; the second card at most 240 ms |
| search | 14, 888 ms, **1** of 5 | 19, 1504 ms, **1** of 5 | the first focus of the field (phone 256-292 ms but 888 ms in run 1; Duo 397-429 ms, 1504 ms in run 1); typing, Search, Results, Cancel at most 285 ms |

Whole picture: the main thread is never blocked for 100 ms or more while the app is idle (4 s after opening a trip, 1 s after each step: no stall in any of them) or while a timeline is scrolled (up to 24 swipes
x 5 runs x 2 devices: none). What blocks it is **the first time in a process that a screen is built**: the trip page (one block per run, 0.40-0.65 s on the phone, median 422 ms; 0.51-0.88 s on the Duo, median 546 ms),
a stop's card (0.45-0.70 s, 0.49-0.80 s), the keyboard. The second trip open or card in the same process is cheap. Where it goes (innermost app frames, inclusive share of the samples of that step's stalls; no one
function holds more than about 20%: the block is the whole page being built in one piece):
* **opening the trip** (`TripView.body` / `content` / `readiness`, `TripView.swift:50-83, 335`): `InflectedCount.stops` (`IterUI/Text/InflectedCount.swift:44`) and `FactText.display` (`IterUI/Modules/FactText.swift:20`,
  `FactPairs.swift:147, 249`: localised string formatting, ICU), `CostsText.dollars` / `.day` (`IterCosts/Costs/CostsText.swift:321, 342`), `PanelModels.buildModel` and `attachCosts` (`PanelModels.swift:96, 118`),
  `AppContainer.makeTripCostsModel` (`IterFeatures/Costs/TripCostsModel.swift:670`) and `TripCostsModel.state(at:)` (`:389`), `BuildModel.recompute` (`BuildModel.swift:320, 469`), `TripTimeline.legItems`
  (`TripTimeline.swift:168`), `FontMeasure.widestTime` (`ScoreChipMetrics.swift:134, 269`), `InlineValueField`/`BesideOrUnder` (`IterScreens/Costs/Kit/InlineValueField.swift:115, 343, 356`). Leaf: SwiftUI's own first-use
  reflection of the view types (`DynamicPropertyCache.fields(of:)`, 13-32% of those samples).
* **the first stop card**: `ModulePaddingLayout.sizeThatFits` (`IterUI/Modules/ModuleCard.swift:76`, 20%), `WeekGrid` (`WeekGrid.swift:236, 256, 344`), `TitleLegendLayout` (`WeekGridModule.swift:84, 113`), `FontMeasure.symbolWidth` / `width`
  (`ScoreChipMetrics.swift:134, 193`), `ThisStopRoadSection.body` (`IterScreens/Costs/ThisStopRoadSection.swift:36`), `LightBar.drawLabels` (`IterUI/Light/LightBar.swift:201, 223`; the Duo's 797 ms), `ConditionsDerivation.freshness` /
  `PlaceMoment.init` (`ConditionsTypes.swift:310`).
* **the first focus of the search field**: `HostedSearchBar.updateUIView` (`iOS/Sources/Shell2/SheetSearchField.swift:91`) on the phone; on the Duo's slow run the system loading its text-input library (`_sl_dlopen` from
  `TextInputUILibrary`, UIKitCore), triggered by our field's first focus: not our code.
* **before the first frame** (known; the launch step): `MapController.init` (`IterMap/Core/MapController.swift:142`, 0.67-1.19 s on the phone), `GoLaunchHooks.install` (`iOS/Sources/Go/GoLaunchHooks.swift:22`), `IOSLaunch.gate`
  (`iOS/Sources/App/IterIOSApp.swift:90`), `PhoneShell2.lowest` (`PhoneShell2.swift:24`); and, only under XCUITest, UIKit loading its accessibility bundle (0.35 s on the phone, 2.0-2.3 s on the Duo).
* **test traffic** (not the app): `XCTAutomationSession attributesForElement` and `AXUIElementCopyMultipleAttributeValues`, 104-285 ms, mostly in the loops that poll for an element (the `stopcard` flow's `find-Logan-Pass` step: 36 test-traffic stalls over its five runs on the Duo, 27 on the phone).

Limits: a simulator on a Mac that was not quiet (other workers' builds and tests ran in the lane's package slots; the load average was not recorded in these runs), not a phone; the Duo is slower than the phone-shaped device, which is also the one the owner uses; samples are the stack 100 ms into a stall and every 50 ms
after, so a stall of 100-150 ms has one sample; "system" can hide an app frame beyond the frames the probe keeps (the 25 Dec tables above were taken with 96: 277 of 611 samples were cut at that depth and lost their outermost frames, so their app/system split and the inclusive shares are lower bounds; the probe now keeps 768); the first frame of each run is under XCUITest, whose accessibility bundle makes launch slower than a plain launch.
The existing flows 1, 2, 3, 3b and 3r also pass on the iPhone 17 Pro in a Release build (`test-input-ios: PASS, 9 tests`, 25 Dec 09:09Z); the first pass of the new `search` flow there failed at its own mistake (a Cancel
button before the field was cleared: the picture showed Results with the x in the field and no Cancel; flow 2's order, clear then Cancel, is what the new flow now does).

### The first open: what the kit's share is, what a cache moved, and the other owners' lines (25 Dec 2026, `perf-first-open`, Release, iPhone 17 Pro on iOS 26.5, probe at 100 ms)

**What was measured.** The `flow1` and `stopcard` stall flows five runs each, twice (ten runs of each, the two sets taken minutes apart, `build/logs/perf/before-10runs-report.txt`), plus the new
`reopen` flow (`testStallsReopen`: open the trip, Back, open it again). Totals are the stalled milliseconds over the block's steps (`stall_report.py` "first trip open", "first card").

* **A first open is a first use, not a recomputation.** `reopen`, five runs: the first trip open 553, 410, 391, 428, 432 ms; the **second** open in the same process 0 ms in four runs and 110 ms in one. The stop card's second
  open: 210-240 ms against 450-700 ms for the first. What costs is the first time a view type, a string, a font is used in the process; the same work done again is cheap. So a cache of results cannot take it away.
* **Where the first trip open's samples are** (about 100 samples, ten runs of each of two flows): **85% have no frame of ours but the program's entry point** (SwiftUI and UIKit only: view-graph construction, layout, and `DynamicPropertyCache.fields(of:)`, SwiftUI's own reflection of each
  view type the first time it is built, 16-40% of the samples as the innermost frame). Files of ours on the stack: `TripView.swift` 7% (the root of everything it builds, innermost 0%), **`InflectedCount.swift` 3%** (innermost; its line 44 is the
  `make` closure, which runs only on a miss: the function already caches by (format, count, locale), so this is the first miss of each count, not a recomputation), and 1% or less each: `FactText`, `FactPairs`, `ScoreChipMetrics`, `TimelineRowFrame`,
  `TimelineMetrics` (its `widestTime` and `FontMeasure.symbolWidth` are memoised already), `InlineValueField`, `BuildModel`. The kit's share of the first trip open is about 6-8% (25-35 ms of 420), all of it first use.
* **The first stop card** (75 samples): `ModuleCard.swift` 48% on the stack and 33% innermost (`ModulePaddingLayout.sizeThatFits`, `ModuleCard.swift:76`, a pass-through: its children being built are what the sample sits in), `WeekGridModule.swift` 13%
  (`TitleLegendLayout.measure` / `placeSubviews`, `:84`, `:113`), `WeekGrid.swift` 4%, `ScoreChipMetrics.swift` 2%.

**The one cache that was built, and taken out again: `FontMeasure.width` and `lineHeight`** (`IterUI/Score/ScoreChipMetrics.swift`, key = style, weight, monospaced digits, text size; an equality test swept 34 tokens x 12 sizes x 8 strings,
cached against uncached; commit `65b7ff14`, reverted in `60867977` on the lead's ruling that code with no measured benefit is not merged; `git revert 60867977` brings it back). **It moved neither the first trip open nor the first card.** Alternating runs of
before and after builds in one session (B1 A1 B2 A2, ten runs each; the Mac was not quiet: load average 14-46 in the after holds):

| flow / block | before: median, worst | after: median, worst |
|---|---|---|
| flow1 first trip open | 419 ms, 574 | 422 ms, 628 |
| stopcard first trip open | 420 ms, 440 | 418 ms, 574 (one run read 0: the probe saw no stall) |
| stopcard first card, total of its stalls | 628 ms, 819 | 670 ms, 940 |
| stopcard first card, longest single stall | 456 ms, 671 | 474 ms, 684 |
| stopcard **second** card, total of its stalls (app and system, test traffic left out) | 339 ms, 483 | 224 ms, 358 (one of the ten read 0) |
| stopcard **second** card, longest single stall | 214 ms, 227 | 213 ms, 238 |

The first card's longest single stall was over 250 ms in **ten of ten** runs before and ten of ten after. The medians' differences on the first card (+2, -2, +42, +18 ms) are inside the spread between runs: no change. On the second card
the cache took about 115 ms off the **total** (339 to 224, with overlapping ranges), none off the longest single stall: the recurring block's biggest piece stays at about 210 ms.

**The second card, the block that comes back every time a card opens** (`stopcard`, steps `tap-Logan-Pass-2` and `card-2`; the card is built again, so what is left is not first use): 205-227 ms for its longest stall in all ten before runs, with a second stall of
0-270 ms after it. What is in it (28 samples, app and system stalls only; the share of samples with the file anywhere on the stack / as the innermost frame of ours): `ModuleCard.swift` 32% / 7% (`ModulePaddingLayout.sizeThatFits` `:76`, the pass-through each of the
card's 19 modules goes through), `WeekGridModule.swift` 25% / 14% (`TitleLegendLayout.measure` `:84`: the title's and legend's text measured), `WeekGrid.swift` 10% / 3%, `ScoreChipMetrics.swift` 7% / 7% (`FontMeasure.font`: what the cache took out), `PlaceCardView` 3%; **70% of the samples have no
frame of ours below the program's entry point** (SwiftUI building and laying out the card's views). With the grid built as one form only (the experiment below) the longest single stall of the second card is 180 ms (median; 163-226, five runs) against 214: the rejected
form costs about 35 ms of the recurring block and about 50 ms of its total. **Neither the cache nor the single-form grid, nor both, takes the recurring block under 150 ms**: its remaining 180-210 ms is the card's modules being built and measured again.

**The ceiling of building the grid once.** `WeekGrid` is `ViewThatFits(in: .horizontal) { columnsLayout; stacked; scrolling }`. A test (`Tests/IterUITests/Modules/ViewThatFitsBuildsTests.swift`) pins how SwiftUI builds it: `ViewThatFits` evaluates the
bodies of the alternatives up to and including the first that fits and **not the ones after it** (three counted children: first fits at index 1 gives bodies `[1, 1, 0]`, at index 0 gives `[1, 0, 0]`); a custom `Layout` that measures and places
one child still has **every** child's body evaluated (`[1, 1, 1]`). On a phone the columns form needs 98 + 4 + 7 x 44 = 410 pt of iOS cells, more than a module has, so the grid builds `columnsLayout` (measured, rejected: 7 header cells, 3 labels, 21 cell
buttons) and then `stacked` (shown), plus the 21 buttons of its VoiceOver table. A temporary experiment (not committed) built only `stacked`: the first card's stalls in total fell from a median of 670 ms to **446 ms** (five runs; -224 ms, -33%;
without the VoiceOver table too, 416 ms, four runs); the first trip open did not move (407). That is the cost of building the rejected alternative. **The longest single stall did not fall below 250 ms in any of those nine runs** (602, 446, 446, 429, 431; 446, 417, 414, 402):
what the experiment removed is the card's second stall (the total minus the longest single stall: 0-363 ms before, medians 240 and 107 ms in the two sets; 0 ms in six of the nine experimental runs), not the 450 ms block (longest single stall: median 456 ms before, 431 ms in the experiment). So the rejected alternative is worth about a fifth of a second of total stall on the first card, and removing it does not by itself bring the first card under 250 ms.
Not building it needs the width before the first body, which only a `Layout` has, and a `Layout` builds all its children (probe): the exact choice of `ViewThatFits` cannot be kept and the rejected form skipped with the public API short of a single `Layout` that places
the same 21 cells three ways, with the scroll view always there for the third form: a rewrite of `WeekGrid`, not a cache. It was not done (the lead's condition: the first layout pass shows the final form, and the choice equals `ViewThatFits`' at every width).

**The launch path** (before the first frame; 15 launches under XCUITest, which reaches the first frame at a median of 2.0 s where a plain launch of the same build takes 0.78 s, so these blocks are smaller on a plain launch; the order and the
files are the information). `MapController.init` (`IterMap/Core/MapController.swift:142`, from `shared(for:)` `:133`, `IterMapView.makeUIView` `IterMapView.swift:27`/`:35`) **646-990 ms, median 688, in 14 of 15 launches**; the same block holds
`PinBitmapCache.render` (`PinBitmapCache.swift:101`) and `HostedSearchBar.makeUIView` (`SheetSearchField.swift:77`). `GoLaunchHooks.install` / `permittedIdentifiers` (`iOS/Sources/Go/GoLaunchHooks.swift:19/22/32`) **309-371 ms as the
sampled frame in 5 of 15** (the other stalls at the same time, ~0.8 s after exec, have no frame of ours: UIKit loading its accessibility bundle for XCUITest overlaps at 0.35 s, so some of this is the test's). `OneTimeNotices.init(defaults:)`
(`IterFeatures/Find/OneTimeNotices.swift:20`, the `defaults.bool(forKey:)` reads) **974 ms once**, the first launch after boot: a synchronous `xpc_connection_send_message_with_reply_sync` to the preferences daemon. `LibraryModel.refresh()` (`:108`) 688 ms once.

#### Ranked: the lines that are not the kit's (for routing; I change none of them)

Share = of the samples of the block named (inclusive, on the stack); "first trip open" has 103 samples over ten runs (a 400-575 ms block holds 6-10 samples, so a share under 3% is one or two samples: read the order, not the digit).

| # | block | file:line | share / size | what it does there | the smallest cure |
|---|---|---|---|---|---|
| 1 | launch | `IterMap/Core/MapController.swift:142` (`MapController.init`; `IterMapView.swift:27,35`) | 646-990 ms, 14 of 15 launches | makes the `MKMapView`, its pin cache, the environment, `startObserving`, `sync()` before the first frame (MapKit's first use) | make the first frame without the map and create the controller on the next main-actor turn after it (`shared(for:)` is already the single place); build `PinBitmapCache` lazily on the first pin |
| 2 | launch | `iOS/Sources/Go/GoLaunchHooks.swift:32` (`permittedIdentifiers`, from `install` `:19/22`) | 309-371 ms in 5 of 15 | reads the Info.plist's `BGTaskSchedulerPermittedIdentifiers` through `Bundle.main` on the launch path | the registration must happen before `didFinishLaunching` ends, so it cannot move later; first take a plain-launch sample to see how much is the test's own accessibility load before acting; if it is ours, `Bundle.main.infoDictionary` once instead of `object(forInfoDictionaryKey:)`, or the identifier as a constant |
| 3 | launch, first after boot | `IterFeatures/Find/OneTimeNotices.swift:20` (`init(defaults:)`) | 974 ms, once | `defaults.bool(forKey:)` for each notice: the first read of the process waits on the preferences daemon | read the flags after the first frame (treat every notice as seen until they are read, so nothing flashes) |
| 4 | first trip open | `IterScreens/Panel/TripView.swift:50,53,83,95,98,226,335,340,356,417` | 7% on the stack, 0% innermost | `body`, `content`, `readiness`, `timeline`: the root, not a cost of its own | none by itself: this is the page being built for the first time; the cost is SwiftUI's first use of each view type under it (the warm-up prototype, (B), is the lever) |
| 5 | first trip open | `IterScreens/Costs/Kit/InlineValueField.swift:115,343,356,383,394` (`BesideOrUnder`/`AtRowWidth.arrange`) | 1-5% | `arrange` asks its subviews for their sizes (up to three queries) and runs again for `placeSubviews` after `sizeThatFits` | compute the arrangement once per width into the layout's `cache` value, read by both |
| 6 | first trip open | `IterScreens/Panel/Support/PanelModels.swift:96,118` (`buildModel`, `attachCosts`), `IterFeatures/Costs/TripCostsModel.swift:670,389` (`makeTripCostsModel`, `state(at:)`), `IterFeatures/Build/BuildModel.swift:320,469` (`recompute`) | 1-4% each (larger in the 25 Dec data) | the trip's build model and cost model are made on their first call, which the first `body` makes; `recompute` reads the store's day settings and skipped stops and hands the costs model its basis | make them when the trip is chosen (before its sheet shows), so the first `body` only reads them |
| 7 | first trip open | `IterScreens/Panel/Support/TripTimeline.swift:164,168` (`legItems`), `IterCosts/Costs/CostsText.swift:321,342` (`dollars`, `day`) | 1-4% each | `legItems` builds each leg's rows and their localised titles; `CostsText.day` makes a `Calendar` and a `Date.FormatStyle` on every call, `dollars` a currency format | `day`/`dollars`: one style per (locale, zone, weekday) kept; `legItems`: none found in the samples (first use of the strings) |
| 8 | first trip open | `IterUI/Text/InflectedCount.swift:44`, `IterUI/Timeline/TimelineMetrics.swift:15`, `TimelineRowFrame.swift:136,164` | 3%, 1%, 1% | **kit, already memoised**: the first miss of each key | nothing to cache (the cache is there); only the warm-up reaches them |
| 9 | first keyboard focus | `iOS/Sources/Shell2/SheetSearchField.swift:91` (`HostedSearchBar.updateUIView`) | 256-292 ms (888 ms in run 1); Duo 397-429 ms (1504 ms once, `_sl_dlopen` of the text-input library) | first focus of the field makes the system load its text-input machinery | focus the field once, invisibly, after the first frame (the warm-up), or accept it: it is the system's |

Not proven: that any cure in rows 1-3 or 5-7 gets a block under 250 ms (none was tried; the table is where the samples are, not a forecast). Row 4's 85% of samples with no frame of ours say that most of the block is not in code a line change reaches.

### Another window of the render copy: `scripts/shot-mac.sh --window-title` (25 Dec 2026, wave 1)

`scripts/shot-mac.sh --window-title Garage out.png -- -IterShell new -IterPanel garage` pictures the Mac **Settings window on its Garage tab** (`-IterPanel garage` is the switch; no
new one was needed: the navigator asks, `MainWindow2` opens Settings on the tab). The Settings window is titled with its selected tab's name, so it is "Garage", not "Settings". The
script waits for the window server to list a window of the app with that title, refuses it unless it is below the desktop and neither key nor the app frontmost (the rig's rule for every
titled window: it is born at the minimum window level and placed with `orderFrontRegardless`), and never brings anything forward. `--probe` does all but the capture and runs only
while the screen is LOCKED; measured so on 25 Dec 07:54Z: the app's two windows ("Search" 1255 x 805 pt and "Garage" 628 x 676 pt) both at layer -2147483643 (the desktop picture is at
-2147483623), `key=false active=false` in the rig's lines, the app not frontmost 6 s later (loginwindow, because the screen was locked). **Not proven:** that with the screen
UNLOCKED opening Settings does not activate the app; the script's guards stop and say so if it does, but only after the fact. The Settings window keeps its own fixed size (628 x 676 pt), not the
rig's 1280 x 820.

A failed capture is tried again twice, 2 s apart; after the third failure the script prints the app's windows as the window server lists them (id, layer, on-screen flag, bounds,
title; the target marked), whether a full-screen Space is up, the lock, the frontmost app and the Screen Recording permission, then exits 1. `scripts/shot-mac.sh --self-test` runs that
code against another app's windows with a capture that fails the first 0, 2 and 3 times (read only, nothing captured).

## Files

`Tests/Input/Shared/` (launch helper, guard, evidence), `Tests/Input/iOS/` (flows, performance, guard tests, `InputSheetDragiOS.swift`: the sheet-drag experiments, `InputStallsiOS.swift`: the stall flows), `Tests/Input/Probe/InputProbe.c`,
`Tests/Input/Tools/` (exporter, summariser, `sim_guard_selftest.py`, `analyze_stalls.py`, `symbolicate_stalls.py`, `stall_report.py`, `launch_frames.py`, `lifecycle_events.py`, `compare_perf.py`), `Tests/Input/Mac/` (`ax.py`, `flows_mac.py`), `scripts/test-input-ios.sh`, `scripts/test-input-launch-ios.sh`, `scripts/test-input-mac.sh`. The two project files
(`project-ios.yml`: target `IterInputTestsiOS`, scheme "Iter iOS Input") are changed separately.
