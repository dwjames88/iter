#!/usr/bin/env python3
"""export_attachments.py RESULT.xcresult OUTDIR : exports every attachment of a result bundle into OUTDIR/pictures (PNG, JPEG), OUTDIR/text
(hierarchies and flow logs), named <test>__<attachment name>.<ext>, and prints one line per file. Uses `xcrun xcresulttool export attachments`."""
import json, os, re, shutil, subprocess, sys

result, out = sys.argv[1], sys.argv[2]
raw = os.path.join(out, "attachments-raw")
os.makedirs(raw, exist_ok=True)
subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", result, "--output-path", raw], check=True, stdout=subprocess.DEVNULL)
manifest = json.load(open(os.path.join(raw, "manifest.json")))
os.makedirs(os.path.join(out, "pictures"), exist_ok=True)
os.makedirs(os.path.join(out, "text"), exist_ok=True)
count = 0
for test in manifest:
    tid = re.sub(r"[^A-Za-z0-9_]+", "_", test.get("testIdentifier", "test")).strip("_")
    for a in test.get("attachments", []):
        # XCTest's own per-query attachments (one "Debug description" for every retry of a failed query, "Synthesized Event", "UI Snapshot") are noise here.
        if a["suggestedHumanReadableName"].startswith(("Debug description", "Synthesized Event", "UI Snapshot")):
            continue
        src = os.path.join(raw, a["exportedFileName"])
        if not os.path.exists(src):
            continue
        name = re.sub(r"[^A-Za-z0-9_.-]+", "_", a["suggestedHumanReadableName"]).strip("_")
        ext = os.path.splitext(a["exportedFileName"])[1] or ""
        # The name Xcode gives an attachment ends in the extension and often in _<n>_<UUID>: keep the readable part and add the extension once.
        name = re.sub(r"_\d+_[0-9A-F]{8}-[0-9A-F-]{27}", "", name)
        for e in (ext, ".png", ".txt", ".mp4", ".jpg", ".ios"):
            while e and name.lower().endswith(e.lower()):
                name = name[: -len(e)]
        low = ext.lower()
        folder = "pictures" if low in (".png", ".jpg", ".jpeg", ".heic") else "videos" if low in (".mp4", ".mov") else "text"
        if folder == "text" and not ext:
            ext = ".txt"
        os.makedirs(os.path.join(out, folder), exist_ok=True)
        dst = os.path.join(out, folder, f"{tid}__{name}{ext}")
        shutil.copyfile(src, dst)
        count += 1
        print(f"{'FAILURE ' if a.get('isAssociatedWithFailure') else ''}{os.path.relpath(dst, out)}")
print(f"exported {count} attachments to {out}")
