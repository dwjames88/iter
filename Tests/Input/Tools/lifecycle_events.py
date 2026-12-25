#!/usr/bin/env python3
"""What the app's own unified log (applog.txt, written by scripts/test-input-ios.sh) says about it leaving the foreground.

    python3 -I lifecycle_events.py APPLOG [SECONDS_BEFORE=1.5]

Prints, for the app process only:
  1. every "Deactivation reason added/removed" line with the reason's name (UIKit logs the number; the KeyboardArbiter line beside it logs the word),
     marked LAUNCH for the ones every launch makes (Launching, Suspension and SystemAnimation within the first two seconds of a process);
  2. for each deactivation that is NOT part of a launch, the lines of the SECONDS_BEFORE seconds before it, with the noise taken out (XCTest's own
     query chatter, bundle loads, defaults reads, accessibility, keyboard visual mode) and the touch events folded into one line;
  3. every warning-like line of the whole log (SwiftUI, UIKit, constraints, faults, "Modifying state during view update").
Nothing is guessed: a log with no such line says so.
"""
import re
import sys
from datetime import datetime, timedelta

LINE = re.compile(r"^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3}) (\w+)\s+(\S+?)\[(\d+):[0-9a-f]+\] (.*)$")
NOISE = ("xctest:Default", "CFBundle", "KeyboardVisualMode", "xpc.transaction", "defaults]", "Accessibility", "AXCommon", "AXLoading",
         "BaseBoard:Common", "VectorKit", "CFPrefs", "com.apple.siri", "GeoAnalytics", "locationd", "LocationSupport", "CoreLocation", "network:path",
         "BacklightServices", "RemoteTextInput", "RBDevice", "ScrollAway", "ScrollPocket", "renderbox")
WARN = re.compile(r"(?i)\b(warning|fault|unable to simultaneously|modifying state during view update|invalid|deprecated|ignoring|unexpected|failed)\b")
REASON = re.compile(r"Deactivation reason (added|removed): (\d+); deactivation reasons: (\d+) -> (\d+)")
NAMED = re.compile(r"application did (add|remove) deactivation reason: (\w+)")


def parse(path):
    out = []
    with open(path, errors="replace") as f:
        for raw in f:
            m = LINE.match(raw.rstrip("\n"))
            if m:
                out.append((datetime.strptime(m.group(1), "%Y-%m-%d %H:%M:%S.%f"), m.group(2), m.group(3), int(m.group(4)), m.group(5)))
    return out


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    secs = float(sys.argv[2]) if len(sys.argv) > 2 else 1.5
    lines = parse(sys.argv[1])
    print(f"{len(lines)} log lines of the app process(es) in {sys.argv[1]}")
    first_seen = {}
    for t, _, _, pid, _ in lines:
        first_seen.setdefault(pid, t)
    # 1. the deactivation reasons, in order, with their names
    events = []
    for i, (t, _, proc, pid, msg) in enumerate(lines):
        r = REASON.search(msg)
        if not r:
            continue
        name = ""
        for _, _, _, pid2, msg2 in lines[i + 1:i + 6]:
            n = NAMED.search(msg2)
            if n and pid2 == pid:
                name = n.group(2); break
        launch = (t - first_seen[pid]) < timedelta(seconds=6) and name in ("Launching", "Suspension", "SystemAnimation", "SuspendedEventsOnly", "")
        events.append((t, pid, r.group(1), int(r.group(2)), name, launch))
    print("\n== deactivation reasons (pid, time, added/removed, number, name)")
    for t, pid, what, num, name, launch in events:
        print(f"{t.strftime('%H:%M:%S.%f')[:-3]}  pid {pid}  {what:7s} {num:2d} {name or '?':22s}{'  (launch)' if launch else ''}")
    # 2. the window before each deactivation that is not a launch's
    starts = [e for e in events if e[2] == "added" and not e[5] and e[4] in ("SystemAnimation", "NotificationCenter", "ScreenSleep", "Suspension", "SuspendedEventsOnly", "")]
    seen = []
    for t, pid, what, num, name, launch in starts:
        if any(abs((t - s).total_seconds()) < 3 for s in seen):
            continue
        seen.append(t)
        print(f"\n== the {secs:g} s before the first non-launch deactivation at {t.strftime('%H:%M:%S.%f')[:-3]} (pid {pid}; reason {num} {name or '?'})")
        t0 = t - timedelta(seconds=secs)
        touches = []
        shown = 0
        for (tt, lvl, proc, p, msg) in lines:
            if p != pid or tt < t0 or tt > t + timedelta(milliseconds=150):
                continue
            if "EventDispatch" in msg or "send gesture actions" in msg or "send control actions" in msg:
                touches.append(tt)
                continue
            if any(n in msg for n in NOISE):
                continue
            if touches:
                print(f"{touches[0].strftime('%H:%M:%S.%f')[:-3]}  [UIKit:EventDispatch] {len(touches)} touch events/dispatch lines until {touches[-1].strftime('%H:%M:%S.%f')[:-3]}")
                touches = []
            print(f"{tt.strftime('%H:%M:%S.%f')[:-3]}  {msg[:200]}")
            shown += 1
        if touches:
            print(f"{touches[0].strftime('%H:%M:%S.%f')[:-3]}  [UIKit:EventDispatch] {len(touches)} touch events/dispatch lines until {touches[-1].strftime('%H:%M:%S.%f')[:-3]}")
        if shown == 0:
            print("(no other line in that window)")
    if not starts:
        print("\n== no deactivation outside a launch in this log")
    # 3. warnings
    print("\n== warning-like lines of the whole log (SwiftUI, UIKit, constraints, faults)")
    count = 0
    for (tt, lvl, proc, pid, msg) in lines:
        if any(n in msg for n in NOISE) or "xctest" in msg:
            continue
        if lvl in ("E", "F") or WARN.search(msg):
            if "Ignoring already applied deactivation reason" in msg or "PlatformModel" in msg:
                continue
            count += 1
            if count <= 25:
                print(f"{tt.strftime('%H:%M:%S.%f')[:-3]}  [{lvl}] {msg[:200]}")
    print(f"({count} such lines{'; the first 25 shown' if count > 25 else ''})")


if __name__ == "__main__":
    main()
