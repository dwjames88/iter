#!/usr/bin/env python3
"""launch_frames.py DIR : for each rec-*-runN.mov that scripts/test-input-launch-ios.sh recorded, cuts the frames every STEP seconds (default 0.15) from half a second before the launch
call to a second after the app's first-frame line into one contact sheet (rec-*-sheet.png, 8 columns, 233 px wide) and prints which video time each tile is
and where the app's own lines (window-appeared, first-frame, content-ready) fall in the video.

The video's zero is when `simctl io recordVideo` was started; it needs a moment to begin, so a video time is good to about half a second. The app's `t=` values
are the unix time of each line (Rig/Shared/LaunchTimer.swift); the script printed the epoch of the recording start and of the launch call."""
import glob, os, re, subprocess, sys

d = sys.argv[1]
STEP = float(sys.argv[2]) if len(sys.argv) > 2 else 0.15
for mov in sorted(glob.glob(os.path.join(d, "rec-*-run*.mov"))):
    base = mov[:-4]
    times = dict(kv.split("=") for kv in open(base + ".times").read().split())
    rec, call = float(times["recording-started-epoch"]), float(times["launch-call-epoch"])
    out = open(base + ".out", errors="replace").read()
    lines = {m.group(1): float(m.group(2)) for m in re.finditer(r"iter-launch: (window-appeared|first-frame|content-ready) ms=\d+ t=([0-9.]+)", out)}
    start = max(0.0, call - rec - 0.5)
    ff = lines.get("first-frame", call + 6)
    stop = ff - rec + 1.0
    n = int((stop - start) / STEP) + 1
    tmp = base + "-frames"
    os.makedirs(tmp, exist_ok=True)
    for i in range(n):
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", f"{start + i * STEP:.2f}", "-i", mov, "-frames:v", "1", "-vf", "scale=233:-1", f"{tmp}/f{i:03d}.png"])
    sheet = base + "-sheet.png"
    cols = 8
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", "1", "-i", f"{tmp}/f%03d.png", "-vf", f"tile={cols}x{(n + cols - 1) // cols}", "-frames:v", "1", sheet])
    print(f"{os.path.basename(mov)}: {n} tiles, tile k is video time {start:.2f} + {STEP} k s; launch call at video {call - rec:.1f} s; "
          + "; ".join(f"{k} at video {t - rec:.1f} s (tile {(t - rec - start) / STEP:.1f})" for k, t in lines.items()) + f" -> {sheet}")
