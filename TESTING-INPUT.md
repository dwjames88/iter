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

### The flows (WAVE-2-PLAN section 4)

1. **Launch, Home, open the trip.** Home lists "Montana Loop"; open it; the trip shows "Day 1" and its first stop.
2. **Search.** Focus the field, type "Whitefish", Return: Results has a row. Cancel: the keyboard is gone and Home is back.
3. **Add to Trip, then Remove.** Place card, Add to Trip, Montana Loop, Day 2; open the trip's Day 2: the row is there; open its card and Remove: the row must go.

Flow 3's last step fails on candidate-4 (`80ad3af3`) because Remove does nothing (`PlaceCardView.swift`: `ActionTile("Remove", ...)` has no action). That failure is
the rig seeing what is dead.

### What the first runs found (24 Dec 2026, candidate-4 `80ad3af3`, iOS 27.2 simulator)

* **The sample's search answers only the sample's own words.** With the map in Montana "Whitefish" and a bare "viewpoints" both find "No Results" (in the Moab world too);
  "viewpoints near Canyonlands", the sample's own recent search, finds 2 Places. The flows type that.
* **The simulator device is an "iPhone Duo"** (466 x 678 pt, 1398 x 2034 px): the iOS 27.2 runtime on this Mac supports no other device type. A phone-shaped screen exists only on iOS 26.5.
* **Tapping a day cell and then dragging the sheet to full height sent the app to the background every time** (the app's log: "Deactivation reason added: SystemAnimation", its scene
  snapshotted and backgrounded; the screen recording shows the wallpaper and then black; the process stays alive; XCUITest then times out trying to "Open" it). The same drag without the
  cell tap does not. Cause not established (app or device); the flows avoid it, so `testFlow3r` taps no day cell. `InputFlowsiOS.ensureForeground` records and recovers when it happens.
* **The trip page's back button has no label** (accessibility identifier `BackButton` only): VoiceOver cannot name it.
* **Remove on a stop's card does nothing** (`testFlow3r_RemoveFromTrip` fails: the strip still says 2 stops, the card is unchanged).

### Performance

`perf` runs the flow N times (default 5), each from a freshly launched app, with `Tests/Input/Probe/InputProbe.c` injected into the app under test only
(`DYLD_INSERT_LIBRARIES` in that launch's environment; it changes nothing in the app and is never loaded elsewhere). The probe keeps the app's console in a
file, and a watchdog thread asks the main queue for an answer every 25 ms; when the answer is more than 250 ms late it records the main thread's stack
(suspend, read the frame-pointer chain, resume) every 100 ms until the answer comes. The script demangles the Swift names and prints the table
(`Tests/Input/Tools/summarize_perf.py`).

**It is a simulator on a Mac, not a phone.** Every time includes XCUITest's own cost (an accessibility snapshot before and after each step). A stall whose stack is
XCTest or AX frames is the test's, not the app's.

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

## Files

`Tests/Input/Shared/` (launch helper, guard, evidence), `Tests/Input/iOS/` (flows, performance, guard tests), `Tests/Input/Probe/InputProbe.c`,
`Tests/Input/Tools/` (exporter, summariser), `Tests/Input/Mac/` (`ax.py`, `flows_mac.py`), `scripts/test-input-ios.sh`, `scripts/test-input-mac.sh`. The two project files
(`project-ios.yml`: target `IterInputTestsiOS`, scheme "Iter iOS Input") are changed separately.
