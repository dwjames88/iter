#!/usr/bin/env python3
"""Generates the Iter redesign wireframes (SVG at exact point sizes) and exports each to PNG at 2x.

Run:  python3 docs/redesign/wireframes/generate.py [name filter ...]
Needs only the standard library, plus /usr/bin/qlmanage and /usr/bin/sips for the PNG export.

Every number drawn here comes from SAMPLE-DATA.md in this folder:
  - Frames 01 to 06, 09 to 11 and 14: the app's sample mode (SampleLibrary, SampleConditions, SampleRouting) with the
    clock fixed at Mon 7 Dec 2026, 6:20 PM in Moab, run through the real scheduler and light engine, with the plan's
    safety margin applied as engine item E21 defines it.
  - Frames 07, 08 and 12: GoSample.leaveSoon as corrected by engine item E23 (its blue hour is the light engine's),
    Sat 24 Oct 2026, 4:17 PM.
Formats are US English, as the simulator shows them by default: 12-hour clock, miles, Fahrenheit.
"""
import math
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from wf import *  # noqa: E402,F401

HERE = os.path.dirname(os.path.abspath(__file__))

# Light at Mesa Arch (hours): civil dawn, sunrise, sun at +6 rising, +6 setting, sunset, civil dusk.
SUN_TUE = (6.91, 7.40, 8.09, 16.29, 16.98, 17.47)     # Tue 8 Dec: 6:54, 7:24, 8:05, 4:17, 4:58, 5:28
# Thu 10 Dec on the trip's day bar: morning at the first stop (Mesa Arch: 6:56, 7:25, 8:07), evening at the last
# (Delicate Arch: golden hour 4:14, sunset 4:56, civil dusk 5:26).
SUN_THU = (6.94, 7.43, 8.12, 16.245, 16.94, 17.435)
SUN_GO = (7.177, 7.627, 8.237, 17.876, 18.485, 18.935)  # Mesa Arch, Sat 24 Oct: 7:10, 7:37, 8:14, 5:52, 6:29, 6:56

WEEK = [("Tue", "8"), ("Wed", "9"), ("Thu", "10"), ("Fri", "11"), ("Sat", "12"), ("Sun", "13"), ("Mon", "14")]
WEEK_ROWS = [("Sunrise", "sunrise", [58, 81, 82, 75, 27, 82, 83], [0, 0, 0, 1, 1, 1, 1]),
             ("Golden hour", "sunset", [36, 78, 75, 74, 43, 71, 81], [0, 0, 0, 1, 1, 1, 1]),
             ("Night", "moon", [28, 34, 41, 33, 61, 36, 34], [0, 0, 1, 1, 1, 1, 1])]

# In sample mode every drive is an estimate (DriveTime.isEstimate), so the figure line reads "about ... drive" with no distance.
SAVED = [("Mesa Arch", "about 38 min drive", "Canyonlands National Park, UT", "sunrise", "7:24 AM", 58, "tomorrow", "butte"),
         ("Delicate Arch", "about 22 min drive", "Arches National Park, UT", "sunset", "4:14 PM", 31, "tomorrow", "butte"),
         ("Goblin Valley", "about 1 h 52 min drive", "Goblin Valley State Park, UT", "sunset", "4:20 PM", 46, "tomorrow", "butte"),
         ("Horseshoe Bend", "about 4 h 45 min drive", "Page, AZ", "sunrise", "7:26 AM", 85, "tomorrow", "mountain"),
         ("Tunnel View", "about 16 h 32 min drive", "Yosemite National Park, CA", "sunset", "3:59 PM", 58, "tomorrow · PST", "mountain")]


def halo_text(s, x, y, text, size=11, weight=600, anchor="middle"):
    s.add(f'<text x="{x:g}" y="{y:g}" font-family="{SANS}" font-size="{size:g}" font-weight="{weight}" fill="{INK}" '
          f'text-anchor="{anchor}" stroke="{WHITE}" stroke-width="3" paint-order="stroke">{text}</text>')


# ---------------------------------------------------------------------------------------------
# Shared panel content (the same views on iPhone sheet, iPad column and Mac sidebar or inspector)
# ---------------------------------------------------------------------------------------------

def search_row(s, x, y, w, text=None, focused=False):
    """iPhone search row: the system search field plus the More button (Cancel while typing)."""
    fw = w - (70 if focused else 52)
    s.rect(x, y, fw, 44, fill=FILL, r=22)
    s.icon("search", x + 20, y + 22, 17, SEC)
    if text:
        s.text(x + 38, y + 28, text, size=17)
        if focused:
            cx = x + 38 + len(text) * 9.0 + 3
            s.line(cx, y + 11, cx, y + 33, stroke=INK, sw=1.5)
        s.circle(x + fw - 20, y + 22, 9, fill=TER)
        s.icon("close", x + fw - 20, y + 22, 8, WHITE)
    else:
        s.text(x + 38, y + 28, "Search or plan a trip", size=17, fill=TER)   # one string at every detent, never shortened (DESIGN 2.1, R7-1)
        s.icon("mic", x + fw - 20, y + 22, 17, SEC)
    if focused:
        s.text(x + w, y + 28, "Cancel", size=17, anchor="end")
    else:
        s.circle(x + w - 22, y + 22, 22, fill=FILL)
        s.icon("ellipsis", x + w - 22, y + 22, 18)


def sample_row(s, x, y, mac=False):
    s.icon("flask", x + 7, y - (3 if mac else 4), 11 if mac else 13, SEC)
    s.text(x + (16 if mac else 20), y, "Sample data · scores are made up", size=10 if mac else 13, fill=SEC)


def chips_row(s, x, y, right, items, h=36, size=15):
    cx = x
    for label, icon in items:
        w = len(label) * size * 0.56 + (40 if icon else 24)
        if cx > right:
            break
        s.rect(cx, y, w, h, fill=FILL, r=h / 2)
        if icon:
            s.icon(icon, cx + 17, y + h / 2, size * 0.95, INK)
        s.text(cx + (30 if icon else 12), y + h / 2 + size * 0.35, label, size=size, weight=500)
        cx += w + 8


# Road categories first, then Photo Spots, a menu of the photo kinds (DESIGN 2.1, RP6). EV Chargers shows only with an electric vehicle.
CATEGORIES = [("Fuel", "fuel"), ("Food", "fork"), ("Lodging", "bed"), ("Sights", "ticket"), ("Viewpoints", "binoculars"), ("Parks", "leaf"),
              ("Rest Areas", "cup"), ("Photo Spots", "camera")]


def next_trip_card(s, x, y, w):
    """The trip first on Home (DESIGN 2.1). Canyon Country starts tomorrow, so the card carries its three lines: tomorrow's figures from
    that day's Day pane (the first Leave, the Driving and Distance totals), the night after it, and Light here at your location (Moab,
    the coordinate of Lodging in Moab: Night 6:31 PM, 38, from the sample dump)."""
    h = 210
    s.rect(x, y, w, h, fill=FILL, r=16)
    s.text(x + 16, y + 26, "Next Trip", size=13, weight=600, fill=SEC)
    s.text(x + w - 16, y + 26, "First stop in", size=13, weight=600, fill=SEC, anchor="end")
    s.text(x + 16, y + 54, "Canyon Country", size=22, weight=600, serif=True)
    s.text(x + w - 16, y + 55, "21 h 24 min", size=22, weight=700, anchor="end")
    s.line(x + 16, y + 68, x + w - 16, y + 68, stroke=LINE)
    cw = (w - 32)
    s.text(x + 16, y + 86, "Dates", size=12, fill=SEC)
    s.text(x + 16, y + 106, "Dec 8 – 11", size=15, weight=600)
    s.text(x + 16 + cw * 0.28, y + 86, "Stops", size=12, fill=SEC)
    s.text(x + 16 + cw * 0.28, y + 106, "9", size=15, weight=600)
    s.text(x + 16 + cw * 0.42, y + 86, "First stop · 3:44 PM tomorrow", size=12, fill=SEC)
    s.text(x + 16 + cw * 0.42, y + 106, "Horseshoe Bend", size=15, weight=600)
    s.line(x + 16, y + 122, x + w - 16, y + 122, stroke=LINE)
    for i, (lab, val) in enumerate((("Tomorrow's drive", "7 min · 5.1 mi · leave 8:47 PM"), ("Tomorrow night", "Lodging in Page"),
                                    ("Light here", "Night 6:31 PM · in 11 min"))):
        by = y + 142 + i * 20 + (4 if i == 2 else 0)
        s.text(x + 16, by, lab, size=13, weight=600, fill=SEC)
        s.text(x + 16 + len(lab) * 13 * 0.58 + 8, by, val, size=13)
    s.chip(x + w - 16 - 64, y + 166, "moon", "", 38, size="compact")
    return h


def section_header(s, x, y, w, title, action=None, size=17):
    s.text(x, y, title, size=size, weight=600)
    if action:
        s.text(x + w, y, action, size=size - 2, weight=500, fill=SEC, anchor="end")


FIG_W = {}     # a routed figure ("38 min drive · 28 mi") would be measured here; the sample has none


def place_row(s, x, y, w, name, figure, detail, kind, time, score, day=None, icon="pin", low=False):
    """PlaceRow on a phone, 76 pt: three text lines at most (DESIGN 4.3).
    Line 1 the name; line 2 the figure, always whole (the distance drops when both do not fit); line 3 one detail line
    that may shorten at the tail. The regular chip, with its day word under it, is centred on the row."""
    cw = 119
    tw = w - 48 - 10 - cw
    s.circle(x + 18, y + 38, 18, fill=FILL)
    s.icon(icon, x + 18, y + 38, 16)
    s.text(x + 48, y + 26, fit(name, tw, 17, 600), size=17, weight=600)
    if FIG_W.get(figure, 0) > tw:
        figure = figure.split(" · ")[0]
    s.text(x + 48, y + 46, figure, size=15, fill=SEC)
    s.text(x + 48, y + 65, fit(detail, tw + 6, 13), size=13, fill=SEC)
    s.chip(x + w - cw, y + 11, kind, time, score, low=low)
    if day:
        s.text(x + w, y + 65, day, size=11, fill=SEC, anchor="end")
    s.line(x + 48, y + 76, x + w, y + 76, stroke=HAIR)


def trip_row(s, x, y, w, name, sub, right, icon="trip"):
    s.circle(x + 18, y + 28, 18, fill=FILL)
    s.icon(icon, x + 18, y + 28, 16)
    s.text(x + 48, y + 24, name, size=17, weight=600)
    s.text(x + 48, y + 44, sub, size=15, fill=SEC)
    if right == ">":
        s.icon("chevron", x + w - 6, y + 28, 12, SEC)
    else:
        s.text(x + w, y + 24, right, size=15, fill=SEC, anchor="end")
    s.line(x + 48, y + 60, x + w, y + 60, stroke=HAIR)


def home_content(s, x, top, w, bottom):
    """Home below the search row. Clipped to the sheet."""
    s.clip_begin(x - 16, top, w + 32, bottom - top)
    y = top
    sample_row(s, x, y + 14)
    y += 26
    chips_row(s, x, y, x + w + 8, CATEGORIES)
    y += 48
    y += next_trip_card(s, x, y, w) + 28
    # Trips, with the labelled New Trip button by its header (RP4), then Saved Places, then Recents.
    section_header(s, x, y, w, "Trips", "See All")
    s.button(x + w - 66 - 8 - 102, y - 21, 102, 28, "New Trip", icon="plus", size=13, weight=600)
    y += 12
    trip_row(s, x, y, w, "Canyon Country", "Dec 8 – 11 · 9 stops", "tomorrow")
    y += 60
    trip_row(s, x, y, w, "Scouting", "Folder · 1 trip", ">", icon="folder")
    y += 60
    trip_row(s, x, y, w, "Eastern Sierra Autumn", "Jan 22 – 24, 2027 · 6 stops", "Jan 22, 2027")
    y += 60 + 34
    section_header(s, x, y, w, "Saved Places", "See All")
    y += 12
    for r in SAVED[:3]:
        if y + 76 > bottom:
            break
        place_row(s, x, y, w, r[0], r[1], r[2], r[3], r[4], r[5], r[6], icon=r[7])
        y += 76
    y += 34
    if y + 30 > bottom:
        s.clip_end()
        return
    section_header(s, x, y, w, "Recents", "Clear")
    y += 10
    for label, sub in (("viewpoints near Canyonlands", "2 places · today"), ("Dead Horse Point", "Dead Horse Point State Park, UT · today")):
        if y + 48 > bottom - 16:
            break
        s.icon("clock", x + 18, y + 22, 16, SEC)
        s.text(x + 48, y + 20, label, size=17)
        s.text(x + 48, y + 38, sub, size=13, fill=SEC)
        s.line(x + 48, y + 48, x + w, y + 48, stroke=HAIR)
        y += 48
    s.clip_end()


def home_map(s):
    """Map for Home. Saved places that are not search results are 28 pt circles with their category symbol (3.2)."""
    s.map_label(96, 262, "Canyonlands National Park")
    s.map_label(250, 108, "Arches National Park")
    s.saved_pin(150, 300, icon="butte")          # Mesa Arch
    halo_text(s, 150, 328, "Mesa Arch", size=10)
    s.saved_pin(278, 150, icon="butte")          # Delicate Arch
    halo_text(s, 278, 178, "Delicate Arch", size=10)
    s.saved_pin(290, 232, icon="pin")            # Lodging in Moab (own spot); the location dot is under it
    halo_text(s, 290, 260, "Lodging in Moab", size=10)
    s.control_stack(346, 62, ["map", "location", "3d"])


def day_strip(s, x, y, w, mac=False, selected=2):
    days = [("Tue 8", "2 stops", 68), ("Wed 9", "3 stops", 79), ("Thu 10", "2 stops", 82), ("Fri 11", "2 stops", 81)]
    h = 44 if mac else 56
    cw = (w - 3 * 8) / 4.0
    for i, (d, sub, best) in enumerate(days):
        cx = x + i * (cw + 8)
        sel = i == selected
        s.rect(cx, y, cw, h, fill=WHITE if sel else FILL, r=10 if mac else 12, stroke=INK if sel else None, sw=1.5)
        s.text(cx + 10, y + (17 if mac else 22), d, size=13 if mac else 15, weight=600)
        s.text(cx + 10, y + (33 if mac else 43), sub, size=10 if mac else 12, fill=SEC)
        r = 8 if mac else 10
        dy = y + h - r - (6 if mac else 8)
        s.circle(cx + cw - (7 if mac else 8) - r, dy, r, fill=ramp(best), stroke=SEC, sw=0.75)
        s.text(cx + cw - (7 if mac else 8) - r, dy + (3.5 if mac else 4), str(best), size=9 if mac else 11, weight=700,
               fill=WHITE if best >= 62 else INK, anchor="middle")


def trip_timeline(s, x, y, w, mac=False, bottom=10000):
    """Thu 10 Dec as a timeline. Every time is the previous time plus the duration shown between them (6.1)."""
    m = 12 if mac else 16
    fs_time = 13 if mac else 17
    fs_head = 13 if mac else 17
    fs_sub = 11 if mac else 15
    fs_foot = 10 if mac else 13
    lane = 62 if mac else 78                    # the measured advance width of "10:40 AM"
    spine = x + m + lane + (18 if mac else 20)        # 114 [92] from the edge: the plate about 8 [9] pt clear of the times' ink
    cx = spine + (16 if mac else 20)
    right = x + w - m
    k = 0.72 if mac else 1.0

    # Engine item E21: the plan's leave-by includes the safety margin (5 min + 10% of the drive), shown as its own row.
    rows = [
        ("leave", "6:08 AM", "Leave Lodging in Moab", None),
        ("drive", None, "38 min · 27.8 mi", "Estimated"),
        ("step", "6:46 AM", "Park · 9 min margin", None),
        ("step", "6:55 AM", "Walk in · 10 min", None),
        ("step", "7:05 AM", "Set up · 20 min", None),
        ("stop", "7:25 AM", ("6", "Mesa Arch", "Sunrise · until 8:07 AM", "sunrise", 82, "Ridge hides the first 9 min"), None),
        ("spare", "8:07 AM", "Spare 5 h 50 min", None),
        ("leave", "1:57 PM", "Leave Mesa Arch", ("check", "Fits")),
        ("drive", None, "57 min · 41.0 mi", "Estimated"),
        ("step", "2:54 PM", "Park · 10 min margin", None),
        ("step", "3:04 PM", "Walk in · 50 min", None),
        ("step", "3:54 PM", "Set up · 20 min", None),
        ("stop", "4:14 PM", ("7", "Delicate Arch", "Golden hour · until 4:46 PM", "sunset", 77, "Ridge hides the last 10 min"), None),
        ("add", None, "Add Stop", None),
    ]
    heights = {"leave": 52, "drive": 36, "step": 34, "stop": 80, "spare": 34, "add": 44}
    pr = 10 if mac else 13
    bx = spine + pr + 1 + (6 if mac else 7)        # the module starts 7 [6] pt clear of the plate's outer edge
    tx = bx + (10 if mac else 12)
    cw, ch = (56, 24) if mac else (64, 28)
    tw = right - (8 if mac else 10) - cw - 8 - tx

    def row_h(kind, a):
        extra = (14 if mac else 18) if kind == "stop" and a[5] else 0      # the terrain line
        return heights[kind] * k + extra

    y0 = y
    total = sum(row_h(r[0], r[2]) for r in rows)
    last_stop = row_h("stop", rows[-2][2]) / 2 + heights["add"] * k
    s.line(spine, y0 + 16 * k, spine, min(y0 + total - last_stop, bottom), stroke=LINE, sw=2)
    for kind, t, a, b in rows:
        h = row_h(kind, a)
        if y > bottom:
            break
        base = y + (20 if mac else 24)
        if kind == "leave":
            s.text(x + m + lane, base, t, size=fs_time, weight=600, anchor="end")
            s.circle(spine, base - fs_time * 0.3, 5, fill=INK)
            s.text(cx, base, a, size=fs_head, weight=600)
            if b:
                s.status(cx, base + (15 if mac else 20), b[1], icon=b[0], strong=(b[0] != "check"), size=fs_foot)
            else:
                s.text(cx, base + (15 if mac else 20), "Latest time to leave", size=fs_foot, fill=SEC)
        elif kind == "drive":
            s.line(spine, y, spine, y + h, stroke=PANEL, sw=4)
            s.line(spine, y + 2, spine, y + h - 2, stroke=SEC, sw=2, dash="2 4")
            s.circle(spine, y + h / 2, 9 if mac else 11, fill=PANEL, stroke=LINE)
            s.icon("car", spine, y + h / 2, 10 if mac else 12, SEC)
            s.text(cx, y + h / 2 + fs_foot * 0.35, a, size=fs_sub, weight=500, fill=SEC)
            s.text(right, y + h / 2 + fs_foot * 0.35, b, size=fs_foot, fill=SEC, anchor="end")
        elif kind in ("step", "spare"):
            s.text(x + m + lane, base - 2, t, size=fs_sub, fill=SEC, anchor="end")
            s.circle(spine, base - fs_sub * 0.4, 3.5, fill=PANEL, stroke=SEC, sw=1.5)
            s.text(cx, base - 2, a, size=fs_sub, fill=INK if kind == "step" else SEC)
        elif kind == "stop":
            # The chip sits on the name's line; the window line and the terrain line run the module's full width.
            num, name, sub, wk, sc, note = a
            step = 14 if mac else 18
            top = y + h / 2 - (step / 2 if note else 0)
            s.rect(bx, y + 4, right - bx, h - 8, fill=FILL, r=10 if mac else 14)
            s.text(x + m + lane, y + h / 2 + fs_time * 0.35, t, size=fs_time, weight=600, anchor="end")
            s.circle(spine, y + h / 2, pr, fill=ACCENT, stroke=PANEL, sw=2)
            s.text(spine, y + h / 2 + (3.8 if mac else 4.8), num, size=11 if mac else 14, weight=700, fill=WHITE, anchor="middle")
            s.text(tx, top - (2 if mac else 3), fit(name, tw, fs_head, 600), size=fs_head, weight=600)
            s.text(tx, top + (13 if mac else 18), sub, size=fs_sub if mac else 13, fill=SEC)
            if note:
                s.icon("mountain", tx + 6, top + (13 if mac else 18) + step - 4, 10 if mac else 12, SEC)
                s.text(tx + 16, top + (13 if mac else 18) + step, note, size=fs_sub if mac else 13, fill=SEC)
            s.chip(right - (8 if mac else 10) - cw, top - (2 if mac else 3) - ch * 0.68, wk, "", sc, size="compact", mac=mac)
        elif kind == "add":
            s.circle(spine, y + h / 2, 9 if mac else 11, fill=PANEL, stroke=SEC, sw=1.5, dash="3 2")
            s.icon("plus", spine, y + h / 2, 9 if mac else 11, SEC)
            s.text(cx, y + h / 2 + fs_sub * 0.35, a, size=fs_sub, weight=500)
        y += h
    return y


# The trip's figures for the header, the Costs bar and the Day pane (DESIGN 2.5). Canyon Country is the sample trip: sample mode has no
# vehicle and no prices, so its Costs bar shows that state (the lead's X2). Montana is SAMPLE-DATA section 6.
CANYON = dict(
    name="Canyon Country",
    pairs=[("Dates", "Dec 8 – 11"), ("Days", "4 · 3 nights"), ("Driving", "9 h 55 min"), ("Distance", "432.7 mi")],
    costs=[("Fuel", "–", None, "Choose Vehicle"), ("Lodging", "–", "2 nights · 2 unpriced", None), ("Total", "–", None, None)],
    gas=None,
    ready="Sample data · forecasts for all 9 stops · drives estimated",
    ready_lines=("Sample data · forecasts for", "all 9 stops · drives estimated"),
    day_title="Day 3 · Thu, Dec 10", route="Lodging in Moab → Delicate Arch",
    day_pairs=[("Leave", "6:08 AM"), ("Arrive", "2:54 PM"), ("Driving", "1 h 35 min"), ("Distance", "68.8 mi"),
               ("Stops", "2"), ("Fuel", "–"), ("Lodging", "–"), ("Day total", "–")],
    day_captions={}, day_gas=None,
    flags=[("warn", "No place to stay"), (None, "Drives estimated")],
    moon="Moon 4%",
)


def summary_row(s, x, y, w, mac=False):
    """The Costs bar's foot: one full-width row, one line, "Summary" with a trailing chevron (DESIGN 2.5, R12-2)."""
    h = 28 if mac else 44
    s.line(x, y, x + w, y, stroke=HAIR)
    s.text(x, y + h / 2 + (4 if mac else 5.5), "Summary", size=11 if mac else 15, weight=500)
    s.icon("chevron", x + w - 6, y + h / 2, 10 if mac else 12, SEC)
    return y + h


def trip_header(s, x, y, w, mac=False, start=True, t=CANYON):
    """Name, Trip Settings and Start Trip, the trip's pairs, the Costs bar, then the readiness line (DESIGN 2.5). On iOS while Start
    Trip shows, Trip Settings moves to the start of the readiness line's row, so the name is never shortened for a button."""
    m = 12 if mac else 16
    s.text(x + m, y + (22 if mac else 30), t["name"], size=22 if mac else 28, weight=600 if mac else 700, serif=True)
    if start and mac:
        # The Mac's large control size in the inspector (DESIGN 2.5, R11-12).
        s.button(x + w - m - 92, y + 4, 92, 28, "Start Trip", primary=True, size=12)
    elif start:
        s.button(x + w - m - 112, y + 2, 112, 44, "Start Trip", primary=True, size=15)
    elif mac:
        s.button(x + w - m - 118, y + 4, 118, 24, "Trip Settings", icon="sliders", size=11, weight=500)
    y += 36 if mac else 48
    y += s.pairs(x + m, y, w - 2 * m, t["pairs"], mac=mac) + (2 if mac else 4)
    # The Costs bar: a hairline, then Fuel, Lodging and Total on three equal columns, each with its caption.
    s.line(x + m, y, x + w - m, y, stroke=HAIR)
    y += 6 if mac else 8
    h = s.pairs(x + m, y, w - 2 * m, [(c[0], c[1]) for c in t["costs"]], mac=mac)
    cw = (w - 2 * m) / 3.0
    cap = 10 if mac else 13
    for i, (lab, val, caption, button) in enumerate(t["costs"]):
        cx = x + m + i * cw
        if button:
            bw = len(button) * cap * 0.5 + (12 if mac else 16)
            s.button(cx, y + h - (2 if mac else 3), bw, 20 if mac else 28, button, size=cap, weight=500)
        elif caption:
            s.text(cx, y + h + (8 if mac else 11), caption, size=cap, fill=SEC)
    y += h + (22 if mac else 30)
    if t["gas"]:
        lab, val = t["gas"]
        s.text(x + m, y, lab, size=10 if mac else 12, fill=SEC)
        s.text(x + m + (52 if mac else 66), y, val, size=cap, fill=SEC)
        fw = 70 if mac else 92
        s.text(x + w - m - fw - 8, y, "Your price", size=cap, weight=600, anchor="end")
        s.rect(x + w - m - fw, y - (15 if mac else 22), fw, 20 if mac else 30, fill=FILL, r=6 if mac else 8, stroke=LINE)
        s.text(x + w - m - fw + 10, y - (2 if mac else 3), "Add", size=cap, fill=TER)
        y += 14 if mac else 22
    bump = (8 if mac else 14) if any(c[3] for c in t["costs"]) else 0   # clear of a caption that is a button (Choose Vehicle)
    y = summary_row(s, x + m, y - (10 if mac else 14) + bump, w - 2 * m, mac=mac) + (8 if mac else 6)
    if start and not mac:
        # Trip Settings at the start of the readiness line's row (iOS while Start Trip shows), a 44 pt labelled button.
        s.button(x + m, y, 150, 44, "Trip Settings", icon="sliders", size=15, weight=500)
        tx = x + m + 162
        s.icon("flask", tx + 6, y + 15, 13, SEC)
        s.text(tx + 20, y + 19, t["ready_lines"][0], size=13, fill=SEC)
        s.text(tx + 20, y + 37, t["ready_lines"][1], size=13, fill=SEC)
        return y + 52
    if start and mac:
        # Trip Settings moves to the start of the readiness row while Start Trip shows (DESIGN 2.5).
        s.button(x + m, y - 2, 118, 24, "Trip Settings", icon="sliders", size=11, weight=500)
        tx = x + m + 128
        s.icon("flask", tx + 6, y + 9, 10, SEC)
        s.text(tx + 15, y + 6, t["ready_lines"][0], size=10, fill=SEC)
        s.text(tx + 15, y + 19, t["ready_lines"][1], size=10, fill=SEC)
        return y + 32
    s.icon("flask", x + m + 6, y + (7 if mac else 9), 10 if mac else 13, SEC)
    s.text(x + m + (15 if mac else 20), y + (10 if mac else 13), t["ready"], size=10 if mac else 13, fill=SEC)
    return y + (20 if mac else 26)


def day_pane(s, x, y, w, mac=False, t=CANYON):
    """The Day pane, in place of the day title (DESIGN 2.5): title, route line, two rows of four pairs, the gas line, the flags."""
    m = 12 if mac else 16
    s.text(x + m, y, t["day_title"], size=13 if mac else 17, weight=600)
    y += 16 if mac else 21
    s.text(x + m, y, t["route"], size=11 if mac else 15, fill=SEC)
    y += 6 if mac else 8
    y += s.pairs(x + m, y, w - 2 * m, t["day_pairs"][:4], mac=mac, cols=4)
    h = s.pairs(x + m, y, w - 2 * m, t["day_pairs"][4:], mac=mac, cols=4)
    cw = (w - 2 * m) / 4.0
    for i, caption in t["day_captions"].items():
        s.text(x + m + i * cw, y + h + (6 if mac else 8), caption, size=10 if mac else 13, fill=SEC)
    y += h + (14 if mac and t["day_captions"] else 18 if t["day_captions"] else 0)
    if t["day_gas"]:
        lab, val = t["day_gas"]
        y += 6 if mac else 8
        s.text(x + m, y, lab, size=10 if mac else 12, fill=SEC)
        s.text(x + m + (52 if mac else 66), y, val, size=10 if mac else 13, fill=SEC)
        y += 8
    for ic, word in t["flags"]:
        y += 16 if mac else 22
        if ic:
            s.status(x + m, y, word, icon=ic, strong=True, size=10 if mac else 13)
        else:
            s.text(x + m, y, word, size=10 if mac else 13, fill=SEC)
    return y + (12 if mac else 16)


def day_block(s, x, y, w, mac=False, bottom=10000):
    m = 12 if mac else 16
    day_strip(s, x + m, y, w - 2 * m, mac=mac)
    y += (44 if mac else 56) + (20 if mac else 26)
    y = day_pane(s, x, y, w, mac=mac)
    s.light_bar(x + m, y, w - 2 * m, h=10 if mac else 12, windows=((7.43, 8.12), (16.245, 16.94)), sun=SUN_THU, labels="sun",
                rise="7:25 AM", sets="4:56 PM", mac=mac)
    # The day's Moon, which was a pair of the day title, is a caption under the light bar's labels, trailing.
    y += (38 if mac else 42)
    s.text(x + w - m, y, CANYON["moon"], size=10 if mac else 12, fill=SEC, anchor="end")
    y += (8 if mac else 10)
    s.line(x + m, y, x + w - m, y, stroke=HAIR)
    y += 4 if mac else 6
    return trip_timeline(s, x, y, w, mac=mac, bottom=bottom)


def week_grid(s, x, y, w, mac=False, narrow=False):
    """Light windows over the coming days: three windows by seven days. Returns the y below the grid.
    Mac: a label column and a 28 pt row pitch (symbols alone in a narrow panel).
    iPhone and iPad sidebar: each window's label on its own line, 4 pt above its seven tiles; every cell is a 44 x 44 target."""
    fs = 10 if mac else 11
    if not mac:
        cw = w / 7.0
        for i, (d, n) in enumerate(WEEK):
            s.text(x + cw * i + cw / 2, y + fs, d, size=fs, fill=SEC, anchor="middle")
            s.text(x + cw * i + cw / 2, y + 2 * fs + 4, n, size=13, fill=INK, anchor="middle", weight=700 if i == 0 else 500)
        y += 2 * fs + 12
        for r, (name, ic, vals, lows) in enumerate(WEEK_ROWS):
            s.icon(ic, x + 8, y + 8, 15, SEC)
            s.text(x + 22, y + 13, name, size=13, fill=SEC)
            y += 18 + 4
            for i, v in enumerate(vals):
                low = bool(lows[i])
                sel = i == 0 and name == "Sunrise"
                bx = x + cw * i + 2
                s.rect(bx, y, cw - 4, 28, fill=ramp(v), r=8, stroke=INK if (sel or low) else LINE, sw=1.5 if sel else 1,
                       dash=None if sel or not low else "3 2")
                s.text(bx + (cw - 4) / 2, y + 19, str(v), size=15, weight=700, fill=WHITE if v >= 62 else INK, anchor="middle")
            y += 28 + (12 if r < 2 else 0)
        return y
    label = 88 if not narrow else 26
    cw = (w - label) / 7.0
    for i, (d, n) in enumerate(WEEK):
        s.text(x + label + cw * i + cw / 2, y + fs, d, size=fs, fill=SEC, anchor="middle")
        s.text(x + label + cw * i + cw / 2, y + 2 * fs + 3, n, size=fs + 1, fill=INK, anchor="middle", weight=700 if i == 0 else 500)
    rh = 28
    y += 2 * fs + 11
    for name, ic, vals, lows in WEEK_ROWS:
        s.icon(ic, x + 8, y + rh / 2 - 4, 13, SEC)
        if not narrow:
            s.text(x + 22, y + rh / 2, name, size=11, fill=SEC)
        for i, v in enumerate(vals):
            low = bool(lows[i])
            sel = i == 0 and name == "Sunrise"
            bx = x + label + cw * i + 2
            s.rect(bx, y, cw - 4, rh - 6, fill=ramp(v), r=7, stroke=INK if (sel or low) else LINE, sw=1.5 if sel else 1,
                   dash=None if sel or not low else "3 2")
            s.text(bx + (cw - 4) / 2, y + (rh - 6) / 2 + 4, str(v), size=11, weight=700, fill=WHITE if v >= 62 else INK, anchor="middle")
        y += rh
    return y - 6


def place_modules(s, x, y, w, mac=False, bottom=10000, narrow=False):
    """Place card body under the action row: next light, the week, sky at the window, sun and moon (DESIGN 2.4 order).
    Module heights follow their content."""
    fo = 10 if mac else 13
    su = 11 if mac else 15
    pad = 12 if mac else 16
    r = 12 if mac else 16
    gap = 12 if mac else 16

    # Next light
    tl = 16 if mac else 22                                   # the terrain line (wraps to two lines in a narrow panel)
    tl2 = (12 if narrow else 0)
    h = (142 if mac else 184) + (16 if narrow else 0) + tl + tl2
    s.rect(x, y, w, h, fill=FILL, r=r)
    s.text(x + pad, y + pad + fo, "Sunrise in", size=fo, weight=600, fill=SEC)
    s.text(x + w - pad, y + pad + fo, "tomorrow, Tue, Dec 8", size=fo, weight=600, fill=SEC, anchor="end")
    s.text(x + pad, y + (54 if mac else 70), "13 h 04 min", size=26 if mac else 34, weight=700)
    s.text(x + w - pad, y + (54 if mac else 70), "7:24 AM", size=17 if mac else 22, weight=600, anchor="end")
    s.status(x + pad, y + (74 if mac else 94), "58 Good · High confidence", icon="bars", size=fo)
    if narrow:
        s.text(x + pad, y + 90, "golden until 8:05 AM", size=fo, fill=SEC)
    else:
        s.text(x + w - pad, y + (74 if mac else 94), "golden until 8:05 AM", size=fo, fill=SEC, anchor="end")
    ty = y + (74 if mac else 94) + (16 if narrow else 0) + (15 if mac else 20)
    s.icon("mountain", x + pad + 6, ty - 4, 10 if mac else 13, INK)
    if narrow:
        s.text(x + pad + 16, ty, "Sun clears the ridge at 7:32 AM,", size=fo)
        s.text(x + pad + 16, ty + 12, "8 min after sunrise", size=fo)
    else:
        s.text(x + pad + (16 if mac else 20), ty, "Sun clears the ridge at 7:32 AM, 8 min after sunrise", size=fo)
    s.light_bar(x + pad, y + (88 if mac else 112) + (16 if narrow else 0) + tl + tl2, w - 2 * pad, h=8 if mac else 10, windows=((7.40, 8.09),),
                sun=SUN_TUE, labels="sun-narrow" if narrow else "sun", rise="7:24 AM", sets="4:58 PM", mac=mac)
    s.text(x + pad, y + h - pad, "Sample data · run 6:00 PM · just now", size=fo, fill=SEC)
    s.text(x + w - pad - 10, y + h - pad, "Why 58", size=fo, weight=600, anchor="end")
    s.icon("chevron", x + w - pad - 3, y + h - pad - fo * 0.35, 8 if mac else 10, INK)
    y += h + gap
    if y > bottom:
        return y

    # The week. The legend sits under the grid on a phone and in a narrow panel, and in the title row on the Mac card.
    legend = "Dashed: low confidence or quick forecast"
    under = narrow or not mac
    grid_top = y + pad + fo + (12 if mac else 14)
    s_mark = len(s.out)
    end = week_grid(s, x + pad, grid_top, w - 2 * pad, mac=mac, narrow=narrow)
    h = end - y + pad + ((fo + 8) if under else 0)
    s.out.insert(s_mark, None)                       # the module's fill goes under the grid drawn above
    grid = s.out[s_mark + 1:]
    del s.out[s_mark:]
    s.rect(x, y, w, h, fill=FILL, r=r)
    s.out.extend(grid)
    s.text(x + pad, y + pad + fo, "Light This Week", size=fo, weight=600, fill=SEC)
    if under:
        s.text(x + pad, y + h - pad, legend, size=fo, fill=SEC)
    else:
        s.text(x + w - pad, y + pad + fo, legend, size=fo, fill=SEC, anchor="end")
    y += h + gap
    if y > bottom:
        return y

    # Sky at the window
    h = 154 if mac else 198
    s.rect(x, y, w, h, fill=FILL, r=r)
    s.text(x + pad, y + pad + fo, "Sky at Sunrise · 7:00 AM tomorrow", size=fo, weight=600, fill=SEC)
    s.text(x + pad, y + (40 if mac else 52), "High cloud should catch colour.", size=fo + 1)
    s.text(x + pad, y + (54 if mac else 70), "Low cloud may block the horizon.", size=fo + 1)
    yy = y + (74 if mac else 96)
    bx = x + pad + (62 if mac else 78)
    bw = w / 2 - pad - (62 if mac else 78) - (30 if mac else 34)
    for name, pct in (("High cloud", 44), ("Mid cloud", 0), ("Low cloud", 49)):
        s.text(x + pad, yy, name, size=fo, fill=SEC)
        s.rect(bx, yy - 8, bw, 8, fill=WHITE, r=4, stroke=LINE)
        if pct:
            s.rect(bx, yy - 8, bw * pct / 100.0, 8, fill=SEC, r=4)
        s.text(bx + bw + (28 if mac else 34), yy, f"{pct}%", size=fo, weight=600, anchor="end")
        yy += 18 if mac else 24
    fx = x + w / 2 + 12
    yy = y + (74 if mac else 96)
    for name, val in (("Visibility", "12 mi"), ("Wind", "11 mph WSW"), ("Rain", "17%"), ("Temperature", "32°F")):
        s.text(fx, yy, name, size=fo, fill=SEC)
        s.text(x + w - pad, yy, val, size=fo, weight=600, anchor="end")
        yy += 18 if mac else 24
    s.text(x + pad, y + h - pad, "Sample data · run 6:00 PM · just now", size=fo, fill=SEC)
    y += h + gap
    if y > bottom:
        return y

    # Sun and moon
    h = 104 if mac else 138
    s.rect(x, y, w, h, fill=FILL, r=r)
    s.text(x + pad, y + pad + fo, "Sun and Moon", size=fo, weight=600, fill=SEC)
    tw, th = (30, 18) if mac else (51, 31)
    s.rect(x + w - pad - tw, y + (8 if mac else 9), tw, th, fill=ACCENT, r=th / 2)
    s.circle(x + w - pad - th / 2, y + (8 if mac else 9) + th / 2, th / 2 - 2, fill=WHITE)
    s.text(x + w - pad - tw - 8, y + pad + fo, "On Map", size=fo, fill=SEC, anchor="end")
    rows = [("sunrise", "Sunrise", "7:24 AM", "119° ESE"), ("sunset", "Sunset", "4:58 PM", "241° WSW"),
            ("moon", "Moon 0%, new", "rises 7:23 AM", "125° SE")]
    yy = y + (44 if mac else 58)
    for ic, a, b, c in rows:
        s.icon(ic, x + pad + 8, yy - 4, 13 if mac else 16)
        s.text(x + pad + 24, yy, a, size=su)
        s.text(x + w - pad - (70 if mac else 86), yy, b, size=su, weight=600, anchor="end")
        s.text(x + w - pad, yy, c, size=su, fill=SEC, anchor="end")
        yy += 20 if mac else 26
    y += h + gap
    return y


def place_header(s, x, y, w, mac=False, narrow=False, facts="Desert · about 38 min drive · Saved"):
    """Name beside the large chip; locality and facts on their own full-width lines. Returns the y below the action row."""
    cw, ch = (139, 44) if mac else (170, 56)
    s.chip(x + w - cw, y, "sunrise", "7:24 AM", 58, size="large", mac=mac)
    s.text(x, y + ch / 2 + (8 if mac else 10), "Mesa Arch", size=22 if mac else 28, weight=600 if mac else 700, serif=True)
    y += ch
    s.text(x + w, y + (14 if mac else 17), "tomorrow", size=10 if mac else 12, fill=SEC, anchor="end")
    s.text(x, y + (14 if mac else 18), "Canyonlands National Park, UT", size=11 if mac else 15, fill=SEC)
    s.text(x, y + (29 if mac else 38), facts, size=10 if mac else 13, fill=SEC)
    y += 40 if mac else 52
    th = 44 if mac else 56
    tiles = (("Add to Trip", "plus"), ("Saved", "bookmark"), ("Directions", "navigate"), ("More", "ellipsis"))
    if narrow:                                  # tiles under 72 pt wide: two rows of two
        tw = (w - 8) / 2.0
        for i, (lab, ic) in enumerate(tiles):
            s.action_tile(x + (i % 2) * (tw + 8), y + (i // 2) * (th + 8), tw, th, lab, ic, primary=(i == 0), mac=mac)
        return y + 2 * th + 8 + (12 if mac else 16)
    tw = (w - 3 * 8) / 4.0
    for i, (lab, ic) in enumerate(tiles):
        s.action_tile(x + i * (tw + 8), y, tw, th, lab, ic, primary=(i == 0), mac=mac)
    return y + th + (12 if mac else 16)


# ---------------------------------------------------------------------------------------------
# iPhone
# ---------------------------------------------------------------------------------------------

def iphone_home(detent):
    s = phone(f"iPhone · Home · {detent} detent")
    top = {"small": 780, "medium": 415, "large": 62}[detent]
    home_map(s)
    if detent == "small":
        # Small is the system's inset pill (DESIGN 1.2): a capsule inside the screen's edges holding the search row and nothing under it.
        s.legal(36, top - 10)              # 10 pt above the pill; covered only while the sheet is raised
        s.rect(28, top, 346, 66, fill=PANEL, r=33, stroke=LINE)
        s.rect(183, top + 5, 36, 5, fill=LINE, r=2.5)
        search_row(s, 40, top + 15, 322)
        phone_chrome(s, time="6:20")
        return s
    if detent != "large":
        s.legal(20, 752)                   # where it sat over the first small sheet; covered while the sheet is raised
    sheet(s, top, large=(detent == "large"))
    x = 24 if detent != "large" else 16
    w = 402 - 2 * x
    search_row(s, x, top + 20, w)
    if detent != "small":
        home_content(s, x, top + 72, w, 874 if detent == "large" else 858)
    phone_chrome(s, time="6:20")
    return s


def iphone_search():
    s = phone("iPhone · Search · suggestions while typing")
    home_map(s)
    sheet(s, 62, large=True)
    x, w = 16, 370
    search_row(s, x, 82, w, text="arch", focused=True)
    y = 138
    s.rect(x, y, w, 60, fill=FILL, r=14)
    s.icon("sparkle", x + 24, y + 30, 20)
    s.rich(x + 48, y + 26, [("Ask Iter for ", 400), ("arch", 700), (" photo spots", 400)], size=17)
    s.text(x + 48, y + 46, "Sample places", size=13, fill=SEC)
    y += 60 + 26
    s.text(x, y, "Saved", size=13, weight=600, fill=SEC)
    y += 8
    for parts, sub, kind, sc in (([("Mesa ", 400), ("Arch", 700)], "Sunrise 7:24 AM tomorrow", "sunrise", 58),
                                 ([("Delicate ", 400), ("Arch", 700)], "Golden hour 4:14 PM tomorrow", "sunset", 31)):
        s.circle(x + 18, y + 28, 18, fill=FILL)
        s.icon("bookmark", x + 18, y + 28, 15)
        s.rich(x + 48, y + 24, parts, size=17)
        s.text(x + 48, y + 44, sub, size=15, fill=SEC)
        s.chip(x + w - 64, y + 14, kind, "", sc, size="compact")
        s.line(x + 48, y + 56, x + w, y + 56, stroke=HAIR)
        y += 56
    y += 22
    s.text(x, y, "Sample Places", size=13, weight=600, fill=SEC)
    y += 8
    rows = [([("Mobius ", 400), ("Arch", 700), (", Alabama Hills", 400)], "Lone Pine, CA", "pin"),
            ([("Keyhole ", 400), ("Arch", 700), (", Pfeiffer Beach", 400)], "Big Sur, CA", "pin"),
            ([("arch", 700), ("es", 400)], "Search Nearby", "search")]
    for parts, sub, ic in rows:
        s.circle(x + 18, y + 26, 18, fill=FILL)
        s.icon(ic, x + 18, y + 26, 15, SEC)
        s.rich(x + 48, y + 22, parts, size=17)
        s.text(x + 48, y + 42, sub, size=15, fill=SEC)
        s.line(x + 48, y + 52, x + w, y + 52, stroke=HAIR)
        y += 52
    # keyboard stand-in
    s.rect(0, 538, 402, 336, fill="#d9d9d9")
    kw = 33.5
    for r, n in enumerate((10, 9, 7)):
        ox = (402 - (n * kw + (n - 1) * 6)) / 2.0
        for i in range(n):
            s.rect(ox + i * (kw + 6), 550 + r * 54, kw, 42, fill=WHITE, r=6)
    s.rect(4, 712, 88, 42, fill="#bdbdbd", r=6)
    s.rect(98, 712, 206, 42, fill=WHITE, r=6)
    s.rect(310, 712, 88, 42, fill=ACCENT, r=6)
    s.text(354, 739, "search", size=16, fill=WHITE, anchor="middle")
    s.text(201, 739, "space", size=16, anchor="middle")
    phone_chrome(s, time="6:20")
    return s


def sheet_nav(s, top, title=None, trailing=("share",)):
    """Navigation bar of a pushed screen inside the sheet: back, optional inline title, trailing items (no Close in a stack: DESIGN 2.4)."""
    s.circle(38, top + 42, 22, fill=FILL)
    s.icon("back", 37, top + 42, 18)
    if title:
        s.text(201, top + 48, title, size=17, weight=600, anchor="middle")
    x = 402 - 16 - 22
    for ic in reversed(trailing):
        s.circle(x, top + 42, 22, fill=FILL)
        s.icon(ic, x, top + 42, 18)
        x -= 52


def iphone_place():
    s = phone("iPhone · Place card · large detent")
    home_map(s)
    sheet(s, 62, large=True)
    sheet_nav(s, 62)
    x, w = 16, 370
    y = place_header(s, x, 134, w)
    s.clip_begin(0, y - 4, 402, 836 - y + 4)        # the scroll content stops above the home indicator
    place_modules(s, x, y, w, bottom=874)
    s.clip_end()
    phone_chrome(s, time="6:20")
    return s


def iphone_trip():
    s = phone("iPhone · Trip · day timeline · large detent")
    home_map(s)
    sheet(s, 62, large=True)
    sheet_nav(s, 62, trailing=("share", "ellipsis"))
    y = trip_header(s, 0, 124, 402)
    s.clip_begin(0, y - 4, 402, 852 - y + 4)        # the scroll content stops above the home indicator
    day_block(s, 0, y + 6, 402, bottom=874)
    s.clip_end()
    phone_chrome(s, time="6:20")
    return s


def go_route(s, pts):
    d = " ".join(("M" if i == 0 else "L") + f"{px:g},{py:g}" for i, (px, py) in enumerate(pts))
    s.path(d, stroke=WHITE, sw=8)
    s.path(d, stroke=ACCENT, sw=4.5)


def direction_mark(s, x1, y1, x2, y2):
    """A small arrowhead at the middle of a leg, pointing the way it is driven."""
    mx, my = (x1 + x2) / 2.0, (y1 + y2) / 2.0
    d = math.hypot(x2 - x1, y2 - y1) or 1.0
    ux, uy = (x2 - x1) / d, (y2 - y1) / d            # along the leg
    vx, vy = -uy, ux                                  # across it
    tip = (mx + ux * 6.5, my + uy * 6.5)
    b1 = (mx - ux * 5.5 + vx * 5, my - uy * 5.5 + vy * 5)
    b2 = (mx - ux * 5.5 - vx * 5, my - uy * 5.5 - vy * 5)
    notch = (mx - ux * 1.5, my - uy * 1.5)
    s.circle(mx, my, 10, fill=WHITE, stroke=INK, sw=1)
    s.add(f'<path d="M{tip[0]:g},{tip[1]:g} L{b1[0]:g},{b1[1]:g} L{notch[0]:g},{notch[1]:g} L{b2[0]:g},{b2[1]:g} Z" fill="{INK}"/>')


GO_TRAY_H = 204       # what this frame's tray content measures at its own spacing; the built tray is measured the same way (DESIGN 1.2)


def go_head(s, top):
    """The Go tray. Status first, then the countdown, the leave-by line and three labelled facts on equal columns."""
    x, w = 24, 354
    s.status(x, top + 38, "Nearly time", icon="warn", strong=True, size=17)
    s.text(402 - 24 - 72, top + 38, "Live sky", size=13, fill=SEC, anchor="end")
    s.chip(402 - 24 - 64, top + 19, "bluehour", "", 64, size="compact")
    s.text(x, top + 64, "Leave in", size=13, weight=600, fill=SEC)
    s.text(x, top + 100, "11 min", size=34, weight=700)
    s.button(402 - 24 - 124, top + 62, 124, 44, "Navigate", primary=True, icon="navigate", size=15)
    s.text(x, top + 126, "by 4:28 PM today · Mesa Arch", size=17, weight=600)
    s.pairs(x, top + 136, w, [("Drive · live", "1 h 20 min"), ("Arrive", "5:48 PM"), ("Blue hour", "6:29 PM")])


def go_map(s, top):
    """Moab to Mesa Arch on the road (phase 2's routed leg; phase 1 draws it straight). The driver has not left yet, so the location dot
    is at the start. Go draws only you, the leg and the next stop, selected (DESIGN 7.1): no other stop of the trip."""
    pts = [(292, 250), (254, 262), (230, 300), (224, 352), (192, 392), (164, 440), (124, 470)]
    if top < 600:
        pts = [(x - 20, 110 + (y - 250) * 0.95) for x, y in pts]
    go_route(s, pts)
    sx, sy = pts[0]
    ex, ey = pts[-1]
    s.user_dot(sx, sy)
    s.stop_plate(ex, ey, "2", selected=True)
    halo_text(s, ex, ey + 36, "Mesa Arch")
    s.map_label(sx + 6, sy + 26, "Moab")
    s.control_stack(346, 62, ["map", "location", "3d"])


def iphone_go():
    s = phone("iPhone · Go · trip tray (the small detent while a trip runs)")
    top = 866 - GO_TRAY_H
    go_map(s, top)
    s.legal(20, top - 10)                  # the map's bottom inset follows the tray: 3.7
    sheet(s, top)
    go_head(s, top)
    phone_chrome(s, time="4:17")
    return s


def iphone_go_medium():
    s = phone("iPhone · Go · medium detent")
    top = 415
    go_map(s, top)
    sheet(s, top)
    x, w = 24, 354
    go_head(s, top)
    y = top + 186
    bw = (w - 16) / 3.0
    for i, lab in enumerate(("Leave Now", "Skip Stop", "End Trip")):
        s.button(x + i * (bw + 8), y, bw, 44, lab, size=15, weight=500)
    y += 60
    s.rect(x, y, w, 124, fill=FILL, r=16)
    s.text(x + 16, y + 29, "Sky at Mesa Arch", size=13, weight=600, fill=SEC)
    s.text(x + 16, y + 56, "Live 64 Good, steady", size=17, weight=600)
    s.chip(x + w - 16 - 119, y + 16, "bluehour", "6:29 PM", 64)
    s.pairs(x + 16, y + 70, w - 32, [("Forecast", "60"), ("Station KCNY", "6 min ago"), ("Confidence", "Medium")])
    y += 146
    s.text(x, y + 6, "Today", size=17, weight=600)
    s.text(x + w, y + 6, "2 stops left today", size=13, fill=SEC, anchor="end")
    y += 22
    s.light_bar(x, y, w, h=12, now=16.283, windows=((18.485, 18.935),), sun=SUN_GO, labels=None)
    phone_chrome(s, time="4:17")
    return s


# ---------------------------------------------------------------------------------------------
# Mac
# ---------------------------------------------------------------------------------------------

def mac_window(title, w=1280, h=820):
    s = Svg(w, h, title)
    s.map_bg(0, 0, w, h, seed=1)
    return s


def mac_sidebar_frame(s, text=None, h=804, w=292):
    s.rect(8, 8, w, h, fill=PANEL, r=18, stroke=LINE)
    for i, f in enumerate(("#bdbdbd", "#cfcfcf", "#dcdcdc")):
        s.circle(28 + i * 20, 30, 6, fill=f)
    s.icon("sidebar", w - 16, 30, 16, SEC)
    s.rect(20, 52, w - 24, 28, fill=FILL, r=14)
    s.icon("search", 34, 66, 12, SEC)
    if text:
        s.text(46, 70.5, text, size=13)
        s.circle(w - 18, 66, 7, fill=TER)
        s.icon("close", w - 18, 66, 6, WHITE)
    else:
        s.text(46, 70.5, "Search or plan a trip", size=13, fill=TER)


def mac_toolbar(s, title, right_edge=1272, inspector_on=False, x0=324, win_right=1272):
    s.text(x0, 35, title, size=15, weight=700)
    x = right_edge
    s.rect(x - 36, 12, 36, 36, fill=PANEL, r=18, stroke=LINE)
    s.icon("inspector", x - 18, 30, 16, INK if inspector_on else TER)
    x -= 46
    s.rect(x - 36, 12, 36, 36, fill=PANEL, r=18, stroke=LINE)
    s.icon("share", x - 18, 30, 15)
    x -= 46
    s.rect(x - 52, 12, 52, 36, fill=PANEL, r=18, stroke=LINE)
    s.icon("plus", x - 34, 30, 14)
    s.icon("down", x - 14, 30, 8, SEC)


def mac_controls(s, right, bottom=820):
    """Map modes, location and 2D/3D at the top; zoom at the bottom. No compass: the map is not rotated."""
    s.control_stack(right - 36, 64, ["map", "location", "3d"], side=36)
    s.control_stack(right - 36, bottom - 12 - 72, ["plus", "minus"], side=36)


def mac_result_row(s, y, name, figure, detail, kind, time, score, selected=False, low=False, day="tomorrow", saved=False):
    """Result row in the Mac sidebar: the same three lines as on a phone (DESIGN 4.3), with the Mac regular chip (99 wide)."""
    if selected:
        s.rect(16, y, 276, 64, fill="#e4e4e4", r=10)
    tw = 292 - 12 - 99 - 8 - 28
    s.text(28, y + 20, fit(name, tw, 13, 600), size=13, weight=600)
    s.text(28, y + 36, figure, size=11, fill=SEC)
    dx = 28
    if saved:
        s.icon("bookmark", 32, y + 47.5, 9, SEC)
        dx = 40
    s.text(dx, y + 51, fit(detail, tw - (dx - 28), 10), size=10, fill=SEC)
    s.chip(292 - 12 - 99, y + 8, kind, time, score, mac=True, low=low)
    s.text(292 - 12, y + 55, day, size=10, fill=SEC, anchor="end")


def results_sidebar(s, selected=0):
    """Search results in the sidebar: 'viewpoints near Canyonlands' in the sample catalogue returns two places."""
    sample_row(s, 28, 100, mac=True)
    s.text(28, 124, "2 Places", size=13, weight=700)
    s.text(88, 124, "Canyonlands", size=11, fill=SEC)
    s.text(280, 124, "Sources", size=11, weight=500, anchor="end")
    s.clip_begin(8, 130, 286, 36)
    chips_row(s, 20, 136, 280, [("Sunrise", "sunrise"), ("Tomorrow", None), ("Arch 1", None), ("Viewpoint 1", None)], h=24, size=11)
    s.clip_end()
    y = 172
    rows = [("Mesa Arch", "about 38 min drive", "Arch · 1 source", "7:24 AM", 58, True),
            ("Dead Horse Point", "about 22 min drive", "Viewpoint · 1 source", "7:23 AM", 55, False)]
    for i, (name, sub, src, t, sc, saved) in enumerate(rows):
        mac_result_row(s, y, name, sub, src, "sunrise", t, sc, selected=(i == selected), saved=saved)
        y += 68
    s.line(28, y + 4, 280, y + 4, stroke=HAIR)
    y += 14
    for lab, val in (("Scores for", "Sunrise tomorrow, Tue, Dec 8"), ("Forecast", "Sample data · just now"), ("Searched", "3 sources in under 1 s")):
        s.text(28, y + 10, lab, size=10, fill=SEC)
        s.text(96, y + 10, val, size=10, weight=600)
        y += 16
    return y


def mac_place_card(s, cx, cy, cw, ch, docked=False):
    if not docked:
        s.rect(cx, cy, cw, ch, fill=PANEL, r=18, stroke=LINE)
        s.circle(cx + cw - 26, cy + 26, 14, fill=FILL)
        s.icon("close", cx + cw - 26, cy + 26, 11)
        s.circle(cx + cw - 60, cy + 26, 14, fill=FILL)
        s.icon("share", cx + cw - 60, cy + 26, 11)
        y0 = cy + 48
    else:
        s.icon("back", cx + 20, cy + 14, 12)
        s.text(cx + 32, cy + 18, "2 Places", size=13)
        s.icon("share", cx + cw - 22, cy + 14, 12)
        y0 = cy + 34
    y = place_header(s, cx + 16, y0, cw - 32, mac=True, narrow=docked, facts="Arch · about 38 min drive · Single source")
    s.clip_begin(cx, y - 2, cw, cy + ch - y)
    place_modules(s, cx + 16, y, cw - 32, mac=True, bottom=cy + ch, narrow=docked)
    s.clip_end()


def canyon_map(s, ox, oy, k, labels=True):
    """Moab, Mesa Arch, Dead Horse Point and Delicate Arch in their real relative positions (k points per km)."""
    P = lambda dx, dy: (ox + dx * k, oy + dy * k)        # km east and km south of Moab
    return {"moab": P(0, 0), "mesa": P(-27.7, 20.5), "dead": P(-16.6, 11.4), "delicate": P(4.4, -18.9)}


def mac_main():
    s = mac_window("Mac · Main window · results in the sidebar, place card over the map, light direction")
    pos = canyon_map(s, 1130, 330, 9.0)
    s.map_label(1150, 368, "Moab", size=11)
    s.map_label(930, 690, "Canyonlands National Park", size=11)
    s.map_label(1090, 120, "Arches National Park", size=11)
    # the searched area: a box, because the sample lookup has no outline for it
    s.rect(696, 380, 474, 284, fill="none", r=6, stroke=WHITE, sw=4)
    s.rect(696, 380, 474, 284, fill="none", r=6, stroke=INK, sw=1.5, dash="6 4")
    px, py = pos["mesa"]

    def ray(az, ln, label, icon, lx, ly):
        a = math.radians(az)
        ex, ey = px + ln * math.sin(a), py - ln * math.cos(a)
        s.line(px, py, ex, ey, stroke=WHITE, sw=5.5, cap="round")
        s.line(px, py, ex, ey, stroke=INK, sw=2.5, cap="round")
        s.rect(ex + lx, ey + ly, 132, 22, fill=WHITE, r=11, stroke=LINE)
        s.icon(icon, ex + lx + 14, ey + ly + 11, 12)
        s.text(ex + lx + 26, ey + ly + 15, label, size=11, weight=600)

    ray(119, 210, "7:24 AM · 119° ESE", "sunrise", -40, 10)
    ray(241, 120, "4:58 PM · 241° WSW", "sunset", -66, 10)
    # no moon lines: the moon is 0% lit (they draw above 10%)
    dx, dy = pos["dead"]
    s.score_pin(dx, dy, "sunrise", 55)
    ax, ay = pos["delicate"]
    s.saved_pin(ax, ay, icon="butte")
    halo_text(s, ax, ay + 28, "Delicate Arch", size=10)
    mx, my = pos["moab"]
    s.saved_pin(mx, my, icon="pin")
    s.score_pin(px, py, "sunrise", 58, selected=True, time="7:24 AM", name="Mesa Arch", name_above=True)
    s.circle(px + 64, py - 39, 6.5, fill=INK, stroke=WHITE, sw=1.5)
    s.icon("bookmark", px + 64, py - 39, 7, WHITE)
    # scale and the Apple Maps mark sit right of the card: the card adds to the map's leading safe area
    s.legal(684, 806)
    s.line(760, 803, 832, 803, stroke=INK, sw=1.5)
    s.text(838, 806, "5 mi", size=10, fill=SEC)
    mac_controls(s, 1268)
    mac_sidebar_frame(s, text="viewpoints near Canyonlands")
    results_sidebar(s)
    mac_place_card(s, 312, 64, 360, 744)
    mac_toolbar(s, "Find")
    return s


def mac_library_sidebar(s):
    y = 108
    s.text(28, y, "Trips", size=11, weight=600, fill=SEC)
    y += 10
    s.rect(16, y, 276, 44, fill="#e4e4e4", r=10)
    s.icon("trip", 36, y + 22, 15)
    s.text(54, y + 19, "Canyon Country", size=13, weight=600)
    s.text(54, y + 34, "Dec 8 – 11 · starts tomorrow", size=11, fill=SEC)
    y += 48
    s.icon("chevron", 26, y + 14, 9, SEC)
    s.icon("folder", 44, y + 14, 14, SEC)
    s.text(60, y + 18, "Scouting", size=13)
    s.text(280, y + 18, "1", size=11, fill=SEC, anchor="end")
    y += 28
    s.icon("trip", 36, y + 14, 14, SEC)
    s.text(54, y + 18, "Eastern Sierra Autumn", size=13)
    s.text(280, y + 18, "Jan 22, 2027", size=11, fill=SEC, anchor="end")
    y += 28 + 22
    s.text(28, y, "Saved Places", size=11, weight=600, fill=SEC)
    y += 8
    for name, sub, k, sc in (("Mesa Arch", "Sunrise 7:24 AM tomorrow", "sunrise", 58), ("Delicate Arch", "Golden hour 4:14 PM tomorrow", "sunset", 31),
                             ("Goblin Valley", "Golden hour 4:20 PM tomorrow", "sunset", 46)):
        s.text(28, y + 17, name, size=13)
        s.text(28, y + 31, sub, size=11, fill=SEC)
        s.chip(292 - 12 - 56, y + 8, k, "", sc, size="compact", mac=True)
        y += 40
    s.icon("chevron", 26, y + 14, 9, SEC)
    s.icon("folder", 44, y + 14, 14, SEC)
    s.text(60, y + 18, "Desert Favourites", size=13)
    s.text(280, y + 18, "3", size=11, fill=SEC, anchor="end")
    y += 28
    s.text(28, y + 18, "Show All 8", size=13, fill=SEC)
    y += 28 + 22
    s.text(28, y, "Recents", size=11, weight=600, fill=SEC)
    y += 8
    for lab in ("viewpoints near Canyonlands", "Dead Horse Point"):
        s.icon("clock", 36, y + 14, 13, SEC)
        s.text(54, y + 18, lab, size=13)
        y += 28


def trip_map(s, pos, label_side=1):
    """Thu 10 Dec on the map: two legs, each with a direction mark, clear of the lodging plate."""
    mx, my = pos["moab"]
    px, py = pos["mesa"]
    ax, ay = pos["delicate"]
    dx, dy = pos["dead"]
    # Wed's legs, dimmed: Dead Horse Point to the lodging
    s.path(f"M{dx},{dy} L{(dx + mx) / 2},{dy - 30} L{mx - 8},{my + 6}", stroke=TER, sw=3)
    # Thu leg 1: lodging to Mesa Arch (south side); leg 2: Mesa Arch to Delicate Arch (north side, past Moab)
    leg1 = [(mx - 6, my + 12), (mx - 60, my + 70), (px + 90, py - 40), (px + 14, py - 6)]
    leg2 = [(px + 4, py - 16), (px + 70, py - 120), (mx - 46, my - 30), (mx - 20, my - 90), (ax - 6, ay + 14)]
    go_route(s, leg1)
    go_route(s, leg2)
    direction_mark(s, leg1[1][0], leg1[1][1], leg1[2][0], leg1[2][1])
    direction_mark(s, leg2[1][0], leg2[1][1], leg2[2][0], leg2[2][1])
    s.stop_plate(dx, dy, "4", dim=True)
    s.stop_plate(mx, my, "", icon="bed")
    s.stop_plate(px, py, "6", selected=True)
    halo_text(s, px, py + 36, "Mesa Arch")
    s.stop_plate(ax, ay, "7")
    s.map_label(mx + 44, my + 4, "Moab", size=11)


def mac_trip():
    s = mac_window("Mac · Trip · day timeline in the inspector, route on the map")
    insp = 840
    pos = canyon_map(s, 700, 380, 8.0)
    s.map_label(690, 150, "Arches National Park", size=11)
    s.map_label(470, 690, "Canyonlands National Park", size=11)
    trip_map(s, pos)
    s.legal(312, 806)
    s.line(388, 803, 468, 803, stroke=INK, sw=1.5)
    s.text(474, 806, "5 mi", size=10, fill=SEC)
    mac_controls(s, insp - 12)
    mac_sidebar_frame(s)
    mac_library_sidebar(s)
    s.rect(insp, 0, 440, 820, fill=PANEL, stroke=LINE)
    # The trip's root page in the inspector: Close where a pushed level shows Back (DESIGN 2.5, R10-3), the floating card's
    # 28 pt plain circle and xmark.
    s.circle(insp + 26, 74, 14, fill=FILL)
    s.icon("close", insp + 26, 74, 11)
    y = trip_header(s, insp, 96, 440, mac=True, start=True)
    s.clip_begin(insp, y, 440, 820 - y)
    day_block(s, insp, y + 8, 440, mac=True, bottom=820)
    s.clip_end()
    mac_toolbar(s, "Canyon Country", right_edge=1272, inspector_on=True)
    return s


def mac_small():
    """The minimum window, 761 x 600: under 620 pt of free map, so the place card docks into the sidebar."""
    s = mac_window("Mac · Minimum window 761 × 600 · the place card docked in the sidebar", 761, 600)
    pos = canyon_map(s, 690, 170, 9.0)
    px, py = pos["mesa"]
    s.rect(322, 236, 332, 240, fill="none", r=6, stroke=WHITE, sw=4)
    s.rect(322, 236, 332, 240, fill="none", r=6, stroke=INK, sw=1.5, dash="6 4")
    dx, dy = pos["dead"]
    s.score_pin(dx, dy, "sunrise", 55)
    mx, my = pos["moab"]
    s.saved_pin(mx, my, icon="pin")

    def ray(az, ln, label, icon, lx, ly):
        a = math.radians(az)
        ex, ey = px + ln * math.sin(a), py - ln * math.cos(a)
        s.line(px, py, ex, ey, stroke=WHITE, sw=5.5, cap="round")
        s.line(px, py, ex, ey, stroke=INK, sw=2.5, cap="round")
        s.rect(ex + lx, ey + ly, 132, 22, fill=WHITE, r=11, stroke=LINE)
        s.icon(icon, ex + lx + 14, ey + ly + 11, 12)
        s.text(ex + lx + 26, ey + ly + 15, label, size=11, weight=600)

    ray(119, 150, "7:24 AM · 119° ESE", "sunrise", -60, 10)
    ray(241, 70, "4:58 PM · 241° WSW", "sunset", -50, 10)
    s.score_pin(px, py, "sunrise", 58, selected=True, time="7:24 AM", name="Mesa Arch", name_above=True)
    s.legal(320, 586)
    s.control_stack(761 - 12 - 36, 64, ["map", "location", "3d"], side=36)
    s.control_stack(761 - 12 - 36, 600 - 12 - 72, ["plus", "minus"], side=36)
    mac_sidebar_frame(s, text="viewpoints near Canyonlands", h=584, w=300)
    s.clip_begin(8, 86, 300, 506)
    mac_place_card(s, 12, 90, 292, 502, docked=True)
    s.clip_end()
    mac_toolbar(s, "Find", right_edge=761 - 8, x0=332)
    return s


# ---------------------------------------------------------------------------------------------
# iPad
# ---------------------------------------------------------------------------------------------

def ipad_trip():
    """iPad Pro 13-inch in portrait (1032 x 1376 pt), the device the rig renders."""
    W, H = 1032, 1376
    s = Svg(W, H, "iPad Pro 13-inch · Trip · portrait, sidebar hidden, timeline in the inspector")
    s.map_bg(0, 0, W, H, seed=2)
    iw = 400
    ix = W - iw - 10
    pos = canyon_map(s, 430, 640, 9.0)
    s.map_label(360, 300, "Arches National Park", size=11)
    s.map_label(210, 1010, "Canyonlands National Park", size=11)
    trip_map(s, pos)
    s.legal(20, H - 20)
    s.control_stack(ix - 12 - 44, 96, ["map", "location", "3d"])
    s.text(24, 17, "6:20 PM  Mon Dec 7", size=12, weight=600)
    s.rect(W - 44, 7, 24, 11, fill="none", r=3.5, stroke=INK)
    s.rect(W - 42, 9, 18, 7, fill=INK, r=1.5)
    s.rect(16, 36, 44, 44, fill=PANEL, r=22, stroke=LINE)
    s.icon("sidebar", 38, 58, 18)
    s.rect(68, 36, 96, 44, fill=PANEL, r=22, stroke=LINE)
    s.icon("search", 90, 58, 16)
    s.text(104, 63, "Search", size=15)
    s.rect(ix, 30, iw, H - 40, fill=PANEL, r=28, stroke=LINE)
    for i, ic in enumerate(("inspector", "ellipsis", "share")):
        s.circle(ix + iw - 38 - 52 * i, 66, 22, fill=FILL)
        s.icon(ic, ix + iw - 38 - 52 * i, 66, 18)
    # The trip's root page in the inspector: Close at the leading edge, where a pushed level shows Back (DESIGN 2.5, R10-3).
    s.circle(ix + 38, 66, 22, fill=FILL)
    s.icon("close", ix + 38, 66, 14)
    y = trip_header(s, ix, 104, iw)
    s.clip_begin(ix, y - 4, iw, H - 10 - y)
    day_block(s, ix, y + 6, iw, bottom=H - 20)
    s.clip_end()
    return s


# ---------------------------------------------------------------------------------------------
# Live Activity, Dynamic Island, widget (GoSample.leaveSoon)
# ---------------------------------------------------------------------------------------------

def live_activity():
    s = Svg(402, 700, "Go · Live Activity on the Lock Screen, Dynamic Island, and the Next Stop widget")
    s.rect(0, 0, 402, 700, fill="#d9d9d9")
    s.text(16, 22, "Lock Screen · 370 × 168", size=11, fill=SEC)
    x, y, w, h = 16, 30, 370, 168
    s.rect(x, y, w, h, fill=PANEL, r=28)
    s.status(x + 16, y + 30, "Nearly time", icon="warn", strong=True, size=15)
    s.text(x + 16, y + 52, "Leave in", size=13, weight=600, fill=SEC)
    s.text(x + 16, y + 88, "11 min", size=34, weight=700)
    s.text(x + 16, y + 110, "by 4:28 PM today · Mesa Arch", size=15)
    s.chip(x + w - 16 - 170, y + 16, "bluehour", "6:29 PM", 64, size="large")
    s.text(x + w - 16, y + 90, "Live, steady · 4 min old", size=12, fill=SEC, anchor="end")
    # strip: now 4:17 PM to the end of blue hour 6:56 PM (159 min), drawn to scale
    bx, bw, by = x + 16, w - 32, y + 130
    f = lambda minutes: bx + bw * minutes / 159.0
    s.line(bx, by, bx + bw, by, stroke=LINE, sw=4, cap="round")
    s.rect(f(132), by - 5, f(159) - f(132), 10, fill=ramp(64), r=5, stroke=SEC, sw=0.75)
    for m in (11, 91, 132):
        s.circle(f(m), by, 4.5, fill=WHITE, stroke=INK, sw=1.5)
    s.text(f(11) - 5, by + 22, "4:28 PM leave", size=12, fill=SEC)
    s.text(f(91) + 5, by + 22, "5:48 PM arrive", size=12, fill=SEC, anchor="end")
    s.text(bx + bw, by + 22, "6:29 PM blue hour", size=12, fill=SEC, anchor="end")
    s.circle(f(0) + 3, by, 6, fill=INK, stroke=WHITE, sw=2)

    s.text(16, 230, "Dynamic Island · compact leading and trailing, and minimal", size=11, fill=SEC)
    s.rect(16, 240, 250, 37, fill="#000000", r=18.5)
    s.icon("bluehour", 34, 258.5, 14, WHITE)
    s.text(46, 264, "64", size=15, weight=700, fill=WHITE)
    s.text(256, 264, "11 min", size=15, weight=600, fill=WHITE, anchor="end")
    s.rect(78, 246, 116, 25, fill="#1c1c1c", r=12.5)
    s.rect(290, 240, 37, 37, fill="#000000", r=18.5)
    s.circle(308.5, 258.5, 13, fill="none", stroke="#555555", sw=3)
    s.path("M308.5,245.5 A13,13 0 1 1 296.1,254.5", stroke=WHITE, sw=3)
    s.text(308.5, 262.5, "11", size=11, weight=700, fill=WHITE, anchor="middle")

    s.text(16, 308, "Dynamic Island · expanded · 370 × 160", size=11, fill=SEC)
    x, y = 16, 316
    s.rect(x, y, 370, 160, fill="#000000", r=42)
    s.text(x + 24, y + 38, "Mesa Arch", size=17, weight=600, fill=WHITE)
    s.icon("bluehour", x + 32, y + 56, 14, "#c9c9c9")
    s.text(x + 46, y + 61, "Blue hour 6:29 PM", size=13, fill="#c9c9c9")
    s.text(x + 370 - 24, y + 38, "Live 64", size=17, weight=700, fill=WHITE, anchor="end")
    s.text(x + 370 - 24, y + 61, "forecast 60 · steady", size=13, fill="#c9c9c9", anchor="end")
    s.text(x + 24, y + 96, "Nearly time · leave by 4:28 PM today", size=13, fill="#c9c9c9")
    s.text(x + 24, y + 132, "11 min", size=34, weight=700, fill=WHITE)
    s.rect(x + 370 - 24 - 108, y + 100, 108, 40, fill=WHITE, r=20)
    s.icon("navigate", x + 370 - 24 - 88, y + 120, 14)
    s.text(x + 370 - 24 - 44, y + 125, "Navigate", size=15, weight=600, anchor="middle")

    s.text(16, 508, "Next Stop widget, small", size=11, fill=SEC)
    s.text(196, 508, "Lock Screen, rectangular", size=11, fill=SEC)
    x, y = 16, 518
    s.rect(x, y, 158, 158, fill=PANEL, r=24)
    s.text(x + 14, y + 28, "Leave in", size=12, weight=600, fill=SEC)
    s.text(x + 14, y + 62, "11 min", size=28, weight=700)
    s.text(x + 14, y + 84, "by 4:28 PM today", size=13)
    s.text(x + 14, y + 118, "Mesa Arch", size=13, weight=600)
    s.text(x + 14, y + 136, "Blue hour 6:29 PM", size=12, fill=SEC)
    s.chip(x + 158 - 14 - 64, y + 12, "bluehour", "", 64, size="compact")
    x = 196
    s.rect(x, y, 160, 72, fill="none", r=12, stroke=SEC, dash="4 3")
    s.text(x + 10, y + 22, "Leave in 11 min", size=15, weight=700)
    s.text(x + 10, y + 42, "by 4:28 PM today", size=12)
    s.text(x + 10, y + 60, "Mesa Arch · live 64", size=12, fill=SEC)
    return s


def components():
    s = Svg(900, 700, "Components · score chip sizes and states, map pins, statuses, source lines, the light bar")
    s.rect(0, 0, 900, 700, fill=WHITE)
    s.text(24, 28, "Score chip, as built. The score column holds \"100\" at every size, so scores share one right edge.", size=13, weight=600)
    s.text(24, 46, "iOS, 12-hour: compact 64 × 28 · regular 119 × 40 · large 170 × 56 (24-hour: 99 and 148).  "
               "Mac: 56 × 24 · 99 × 34 · 139 × 44 (24-hour: 82 and 119).", size=11, fill=SEC)
    s.chip(24, 68, "sunrise", "7:24 AM", 58, size="compact")
    s.chip(100, 62, "sunrise", "7:24 AM", 58)
    s.chip(231, 54, "sunrise", "10:40 AM", 100, size="large")
    s.text(440, 82, "Mac", size=11, fill=SEC)
    s.chip(472, 70, "sunrise", "7:24 AM", 58, size="compact", mac=True)
    s.chip(540, 65, "sunrise", "10:40 AM", 58, mac=True)
    s.chip(651, 60, "sunrise", "10:40 AM", 100, size="large", mac=True)
    y = 126
    s.text(24, y, "States", size=11, fill=SEC)
    for i, (k, t_, sc, low, stale, lab) in enumerate((("sunset", "4:14 PM", 31, False, False, "score 31"), ("sunrise", "7:24 AM", 58, False, False, "score 58"),
                                                     ("sunrise", "7:26 AM", 85, False, False, "score 85"), ("sunrise", "7:26 AM", 75, True, False, "low confidence or quick forecast"),
                                                     ("sunset", "4:17 PM", 71, False, True, "stale: as of 6:29 AM"), ("sunrise", "7:24 AM", None, False, False, "no forecast"))):
        cx = 24 + i * 142
        s.chip(cx, y + 8, k, t_, sc, low=low, stale=stale)
        for j, part in enumerate(lab.replace(" or ", "\nor ").split("\n")):     # "low confidence / or quick forecast"
            s.text(cx + 59, y + 64 + 13 * j, part, size=10, fill=SEC, anchor="middle")
    s.line(24, 212, 876, 212, stroke=HAIR)

    s.text(24, 230, "Map pins (touch target 44 × 44 on iOS; the point is the tail tip or the circle centre)", size=13, weight=600)
    s.rect(24, 242, 852, 196, fill=MAP, r=12)
    plates = [("result 64 × 28", lambda cx, cy: s.score_pin(cx, cy, "sunrise", 55)),
              ("low confidence or quick forecast", lambda cx, cy: s.score_pin(cx, cy, "sunrise", 29, low=True)),
              ("result, saved", lambda cx, cy: s.score_pin(cx, cy, "sunset", 41, saved=True)),
              ("selected 128 × 32", lambda cx, cy: s.score_pin(cx, cy, "sunrise", 58, selected=True, time="7:24 AM")),
              ("cluster 58 × 28", lambda cx, cy: s.cluster(cx, cy - 20, 12, 80))]
    pitch = 852 / float(len(plates))
    for i, (lab, draw) in enumerate(plates):
        cx = 24 + pitch * (i + 0.5)
        draw(cx, 300)
        s.text(cx, 322, lab, size=10, fill=SEC, anchor="middle")
    circles = [("saved 28", lambda cx, cy: s.saved_pin(cx, cy, icon="butte")), ("own spot 28", lambda cx, cy: s.saved_pin(cx, cy, icon="pin")),
               ("stop 28", lambda cx, cy: s.stop_plate(cx, cy, "6")), ("selected 36", lambda cx, cy: s.stop_plate(cx, cy, "7", selected=True)),
               ("other day", lambda cx, cy: s.stop_plate(cx, cy, "4", dim=True)), ("lodging", lambda cx, cy: s.stop_plate(cx, cy, "", icon="bed")),
               ("leg direction 20", lambda cx, cy: direction_mark(s, cx - 10, cy, cx + 10, cy))]
    pitch = 852 / float(len(circles))
    for i, (lab, draw) in enumerate(circles):
        cx = 24 + pitch * (i + 0.5)
        draw(cx, 376)
        s.text(cx, 414, lab, size=10, fill=SEC, anchor="middle")

    s.text(24, 470, "Status: a symbol, a word and a role colour. The same fit words in the plan and in Go.", size=13, weight=600)
    grid = [[("check", "Fits"), ("warn", "Tight · 4 min spare"), ("octagon", "Does not fit · short 9 min"), ("check", "On time")],
            [("warn", "Nearly time"), ("warn", "Leave now"), ("octagon", "Late · 6 min"), ("octagon", "Missed")],
            [("warn", "Stale, as of 6:29 AM"), ("info", "No forecast"), ("warn", "Estimated · no road route"), ("info", "Offline · last update 12:41 PM")]]
    for r, row in enumerate(grid):
        for c, (ic, word) in enumerate(row):
            s.status(24 + 213 * c, 496 + 24 * r, word, icon=ic, strong=True, size=13)

    s.text(24, 580, "Source line: source, run time, age. A shield marks a military source.", size=13, weight=600)
    s.text(24, 604, "NOAA HRRR · run 5:00 PM · 42 min ago", size=13, fill=SEC)
    s.icon("shield", 300, 600, 13, INK)
    s.text(312, 604, "Hill AFB (KHIF) · military airfield, via NOAA · 18 min ago", size=13, fill=SEC)
    s.icon("flask", 700, 600, 13, SEC)
    s.text(712, 604, "Sample data · just now", size=13, fill=SEC)

    s.text(24, 640, "Light bar: one local day. Night, blue hour, golden hour, day. Outlined spans are windows; the tick is now (today only).", size=11, fill=SEC)
    s.light_bar(24, 656, 852, h=12, now=13.03, windows=((7.43, 8.12), (16.245, 16.94)), sun=SUN_THU, labels="sun", rise="7:25 AM", sets="4:56 PM")
    return s


# ---------------------------------------------------------------------------------------------
# The road-trip premise: the Montana sample (SAMPLE-DATA section 6), frames 15 to 19. Every figure is the trip-costs fixture's.
# ---------------------------------------------------------------------------------------------

EIA = "EIA Rocky Mountain average, week of Jun 7"     # the seeded sample week (SAMPLE-DATA section 6), not a value EIA published

MONTANA = dict(
    name="Montana Loop",
    pairs=[("Dates", "Jun 12 – 13"), ("Days", "2 · 1 night"), ("Driving", "10 h 17 min"), ("Distance", "501.2 mi")],
    costs=[("Fuel", "$48.64", "15.7 gal", None), ("Lodging", "$189.00", "1 night", None), ("Total", "$237.64", None, None)],
    gas=("Gas price", EIA),
    ready="Sample data · forecasts for all 5 stops",
    ready_lines=("Sample data · forecasts", "for all 5 stops"),
    day_title="Day 2 · Sun, Jun 13", route="Lodge at Whitefish Lake → Spokane",
    day_pairs=[("Leave", "8:00 AM"), ("Arrive about", "12:18 PM"), ("Driving", "5 h 3 min"), ("Distance", "267.8 mi"),
               ("Stops", "3"), ("Fuel", "$26.02"), ("Lodging", "–"), ("Day total", "$26.02")],
    day_captions={0: "1 skipped", 1: "8.4 gal"}, day_captions1={1: "PDT"},
    day_gas=None,                  # one source prices every leg: only the Costs bar names it (DESIGN 6.6, R7-2)
    flags=[],
)

# The mixed-price state (SAMPLE-DATA section 6; frame 20): no trip price, legs 1 to 3 on the seeded EIA week, Libby's $3.199 entered
# Jun 11 prices legs 4 and 5. Sources differ between days and inside day 2.
MONTANA_MIXED = dict(
    MONTANA,
    costs=[("Fuel", "$49.21", "15.7 gal", None), ("Lodging", "$189.00", "1 night", None), ("Total", "$238.21", None, None)],
    gas=("Gas prices", "2 sources"),
    day_pairs=[("Leave", "8:00 AM"), ("Arrive about", "12:18 PM"), ("Driving", "5 h 3 min"), ("Distance", "267.8 mi"),
               ("Stops", "3"), ("Fuel", "$26.59"), ("Lodging", "–"), ("Day total", "$26.59")],
    day_gas=("Gas prices", "2 sources"),
)


def mt_header(s, x, y, w, t=MONTANA):
    """The Montana trip's header on a phone: the gas price line wraps, its Your price field under the sources (DESIGN 2.5)."""
    m = 16
    s.text(x + m, y + 30, t["name"], size=28, weight=700, serif=True)
    s.button(x + w - m - 112, y + 2, 112, 44, "Start Trip", primary=True, size=15)
    y += 48
    y += s.pairs(x + m, y, w - 2 * m, t["pairs"]) + 4
    s.line(x + m, y, x + w - m, y, stroke=HAIR)
    y += 8
    h = s.pairs(x + m, y, w - 2 * m, [(c[0], c[1]) for c in t["costs"]])
    cw = (w - 2 * m) / 3.0
    for i, (lab, val, caption, button) in enumerate(t["costs"]):
        if caption:
            s.text(x + m + i * cw, y + h + 11, caption, size=13, fill=SEC)
    y += h + 34
    lab, val = t["gas"]
    s.text(x + m, y, lab, size=12, fill=SEC)
    s.text(x + m + 66, y, val, size=13, fill=SEC)
    if val.endswith("sources"):                 # the count opens Summary
        s.icon("chevron", x + m + 66 + len(val) * 13 * 0.55 + 8, y - 4, 11, SEC)
    y += 28
    s.text(x + m + 66, y, "Your price", size=13, weight=600)
    s.rect(x + m + 66 + 76, y - 22, 92, 30, fill=FILL, r=8, stroke=LINE)
    s.text(x + m + 66 + 86, y - 3, "Add", size=13, fill=TER)
    y += 14
    y = summary_row(s, x + m, y, w - 2 * m) + 8
    s.button(x + m, y, 150, 44, "Trip Settings", icon="sliders", size=15, weight=500)
    s.icon("flask", x + m + 168, y + 15, 13, SEC)
    s.text(x + m + 182, y + 19, t["ready_lines"][0], size=13, fill=SEC)
    s.text(x + m + 182, y + 37, t["ready_lines"][1], size=13, fill=SEC)
    return y + 52


def mt_strip(s, x, y, w, selected=1):
    """Two days, no score dots: the Montana trip has no Photo stop."""
    cw = (w - 8) / 2.0
    for i, (d, sub) in enumerate((("Sat 12", "2 stops"), ("Sun 13", "3 stops"))):
        cx = x + i * (cw + 8)
        sel = i == selected
        s.rect(cx, y, cw, 56, fill=WHITE if sel else FILL, r=12, stroke=INK if sel else None, sw=1.5)
        s.text(cx + 10, y + 22, d, size=15, weight=600)
        s.text(cx + 10, y + 43, sub, size=12, fill=SEC)
    return y + 56


def mt_day_pane(s, x, y, w, t=MONTANA, mac=False):
    m = 12 if mac else 16
    fs = 10 if mac else 13
    s.text(x + m, y, t["day_title"], size=13 if mac else 17, weight=600)
    y += 16 if mac else 21
    s.text(x + m, y, t["route"], size=11 if mac else 15, fill=SEC)
    y += 6 if mac else 8
    cw = (w - 2 * m) / 4.0
    h = s.pairs(x + m, y, w - 2 * m, t["day_pairs"][:4], mac=mac, cols=4)
    for i, cap in t.get("day_captions1", {}).items():
        s.text(x + m + i * cw, y + h + (7 if mac else 10), cap, size=fs, fill=SEC)
    y += h + ((14 if mac else 19) if t.get("day_captions1") else 0)
    h = s.pairs(x + m, y, w - 2 * m, t["day_pairs"][4:], mac=mac, cols=4)
    for i, cap in t["day_captions"].items():
        s.text(x + m + i * cw, y + h + (7 if mac else 10), cap, size=fs, fill=SEC)
    y += h + (16 if mac else 21)
    if t["day_gas"]:
        y += 6 if mac else 8
        s.text(x + m, y, t["day_gas"][0], size=10 if mac else 12, fill=SEC)
        s.text(x + m + (52 if mac else 66), y, t["day_gas"][1], size=fs, fill=SEC)
        y += 4
    for ic, word in t["flags"]:
        y += 16 if mac else 22
        s.status(x + m, y, word, icon=ic, strong=True, size=fs)
    return y + (12 if mac else 16)


def road_timeline(s, x, y, w, rows, bottom=10000):
    """Sun, Jun 13 on the Montana trip: every stop timed forward from the day start (E25), a skipped stop bridged, and each drive row's
    fuel lines: the fuel, the price's source and date, and the clock offset crossed (DESIGN 4.4)."""
    m, lane = 16, 78
    spine = x + m + lane + 20
    cx = spine + 20
    right = x + w - m
    pr = 13
    bx = spine + pr + 1 + 7
    tx = bx + 12
    top = y
    hts = {"leave": 52, "step": 34, "stop": 80, "skip": 44}
    def rh(r):
        return 36 + 16 * len(r[3]) if r[0] == "drive" else hts[r[0]]
    total = sum(rh(r) for r in rows)
    s.line(spine, top + 16, spine, min(top + total - 40, bottom), stroke=LINE, sw=2)
    for r in rows:
        kind = r[0]
        h = rh(r)
        if y > bottom:
            break
        base = y + 24
        if kind == "leave":
            _, t, title, cap = r
            s.text(x + m + lane, base, t, size=17, weight=600, anchor="end")
            s.circle(spine, base - 5, 5, fill=INK)
            s.text(cx, base, title, size=17, weight=600)
            s.text(cx, base + 20, cap, size=13, fill=SEC)
        elif kind == "drive":
            _, label, basis, lines = r
            s.line(spine, y, spine, y + h, stroke=PANEL, sw=4)
            s.line(spine, y + 2, spine, y + h - 2, stroke=SEC, sw=2, dash="2 4")
            s.circle(spine, y + 18, 11, fill=PANEL, stroke=LINE)
            s.icon("car", spine, y + 18, 12, SEC)
            s.text(cx, y + 23, label, size=15, weight=500, fill=SEC)
            s.text(right, y + 23, basis, size=13, fill=SEC, anchor="end")
            for i, ln in enumerate(lines):
                s.text(cx, y + 23 + 16 * (i + 1), ln, size=13, fill=SEC)
        elif kind == "step":
            _, t, zone, label = r
            s.text(x + m + lane, base - 2, t, size=15, fill=SEC, anchor="end")
            if zone:
                s.text(x + m + lane, base + 13, zone, size=11, fill=SEC, anchor="end")
            s.circle(spine, base - 6, 3.5, fill=PANEL, stroke=SEC, sw=1.5)
            s.text(cx, base - 2, label, size=15)
        elif kind == "stop":
            _, t, zone, num, icon, name, sub = r
            s.rect(bx, y + 4, right - bx, h - 8, fill=FILL, r=14)
            s.text(x + m + lane, y + h / 2 - 6, "about", size=11, fill=SEC, anchor="end")
            s.text(x + m + lane, y + h / 2 + 12, t, size=17, weight=600, anchor="end")
            if zone:
                s.text(x + m + lane, y + h / 2 + 27, zone, size=11, fill=SEC, anchor="end")
            s.circle(spine, y + h / 2, pr, fill=ACCENT, stroke=PANEL, sw=2)
            if num:
                s.text(spine, y + h / 2 + 4.8, num, size=14, weight=700, fill=WHITE, anchor="middle")
            else:
                s.icon("waypoint", spine, y + h / 2, 13, WHITE)
            s.icon(icon, tx + 8, y + h / 2 - 15, 15)
            s.text(tx + 22, y + h / 2 - 9, name, size=17, weight=600)
            s.text(tx, y + h / 2 + 14, sub, size=13, fill=SEC)
        elif kind == "skip":
            _, name = r
            s.circle(spine, y + h / 2, 11, fill=PANEL, stroke=TER, sw=1.5)
            s.text(cx, y + h / 2 - 2, name, size=15, fill=SEC)
            s.text(cx, y + h / 2 + 15, "Skipped", size=13, fill=SEC)
        y += h
    return y


EIA2 = ["EIA Rocky Mountain average,", "week of Jun 7"]     # a source line, wrapped at its comma on a phone's timeline

# Sun, Jun 13. One instant, one row (DESIGN 4.4, R7-3): a flexible stop has no Arrive row (its "about" time is the arrival), and
# Sandpoint, with no time spent at it, has no Leave row. Every plate shows its number (R7-4). One source for the trip: the drive rows
# show the price only (R7-2).
MT_ROWS = [
    ("leave", "8:00 AM", "Leave Lodge at Whitefish Lake", "Day start"),
    ("drive", "1 h 37 min · 89.6 mi", "Sample", ["2.8 gal · $8.67 at $3.098"]),
    ("stop", "9:37 AM", None, "3", "fuel", "Libby", "no fixed time · 15 min stop"),
    ("leave", "9:52 AM", "Leave Libby", "No fixed arrival"),
    ("skip", "Kootenai Falls"),
    ("drive", "2 h 1 min · 105.3 mi", "Sample", ["3.3 gal · $10.22 at $3.098", "Enters PDT (−1 h)"]),
    ("stop", "10:53 AM", "PDT", "4", "waypoint", "Sandpoint", "no fixed time"),
    ("drive", "1 h 25 min · 72.9 mi", "Sample", ["2.3 gal · $7.13 at $3.098"]),
    ("stop", "12:18 PM", "PDT", "5", "cup", "Spokane", "no fixed time · rest"),
]

# The mixed-price state: the day's sources differ, so each drive row names its own on the line under its fuel line (R7-2).
MT_ROWS_MIXED = [
    ("leave", "8:00 AM", "Leave Lodge at Whitefish Lake", "Day start"),
    ("drive", "1 h 37 min · 89.6 mi", "Sample", ["2.8 gal · $8.67 at $3.098"] + EIA2),
    ("stop", "9:37 AM", None, "3", "fuel", "Libby", "no fixed time · 15 min stop"),
    ("leave", "9:52 AM", "Leave Libby", "No fixed arrival"),
    ("skip", "Kootenai Falls"),
    ("drive", "2 h 1 min · 105.3 mi", "Sample", ["3.3 gal · $10.56 at $3.199", "Libby, entered Jun 11", "Enters PDT (−1 h)"]),
    ("stop", "10:53 AM", "PDT", "4", "waypoint", "Sandpoint", "no fixed time"),
    ("drive", "1 h 25 min · 72.9 mi", "Sample", ["2.3 gal · $7.36 at $3.199", "Libby, entered Jun 11"]),
    ("stop", "12:18 PM", "PDT", "5", "cup", "Spokane", "no fixed time · rest"),
]


def phone_at(s, ox, title_map=True):
    """A phone's map and sheet drawn at a horizontal offset, for frames that set two screens side by side."""
    s.map_bg(ox, 0, 402, 874, seed=3)


def iphone_trip_road(t=MONTANA, rows=None, title="iPhone · Trip · a road day with costs (Montana sample, Sun Jun 13): the top, and scrolled to the timeline"):
    """Frame 15: the Montana trip, Sun Jun 13, on two screens of one phone: the top of the trip, then the same sheet scrolled to the
    day's timeline. Frame 20 is the same day in the mixed-price state."""
    rows = rows or MT_ROWS
    W = 402 * 2 + 24
    s = Svg(W, 874, title)
    s.rect(0, 0, W, 874, fill="#ffffff")
    for ox in (0, 426):
        s.map_bg(ox, 0, 402, 874, seed=4)
        s.clip_begin(ox, 0, 402, 874)
        s.toprect(ox, 62, 402, 874 - 62 + 2, 38)
        s.rect(ox + 183, 68, 36, 5, fill=LINE, r=2.5)
        s.clip_end()
    # Left: the top of the trip.
    s.circle(38, 104, 22, fill=FILL)
    s.icon("back", 37, 104, 18)
    for i, ic in enumerate(("ellipsis", "share")):
        s.circle(402 - 38 - 52 * i, 104, 22, fill=FILL)
        s.icon(ic, 402 - 38 - 52 * i, 104, 18)
    y = mt_header(s, 0, 124, 402, t=t)
    y = mt_strip(s, 16, y + 6, 370) + 26
    y = mt_day_pane(s, 0, y, 402, t=t)
    # No light bar and no Moon caption: the day has no Photo stop (DESIGN 2.5). The timeline follows the pane.
    s.clip_begin(0, y - 4, 402, 852 - y + 4)
    s.line(16, y, 386, y, stroke=HAIR)
    road_timeline(s, 0, y + 6, 402, rows, bottom=852)
    s.clip_end()
    # Right: scrolled; the inline title shows in the bar.
    s.circle(426 + 38, 104, 22, fill=FILL)
    s.icon("back", 426 + 37, 104, 18)
    s.text(426 + 201, 110, "Montana Loop", size=17, weight=600, anchor="middle")
    s.clip_begin(426, 132, 402, 852 - 132)
    s.line(426 + 16, 140, 426 + 386, 140, stroke=HAIR)
    road_timeline(s, 426, 146, 402, rows, bottom=852)
    s.clip_end()
    for ox in (0, 426):
        s.add(f'<g transform="translate({ox},0)">')
        phone_chrome(s, time="7:30")
        s.add('</g>')
    return s


def iphone_trip_road_mixed():
    return iphone_trip_road(MONTANA_MIXED, MT_ROWS_MIXED,
                            "iPhone · Trip · the mixed-price state, drawn for the builder (Montana, Sun Jun 13: Libby priced at $3.199, "
                            "the rest on the EIA week; not the default sample state)")


def summary_content(s, x, y, w, mac=False, bottom=10000):
    """Summary (DESIGN 2.12), the Montana sample: Vehicle and Price, Days (the Day panes stacked, then a totals row), By Leg (closed),
    Lodging, and the foot."""
    m = 12 if mac else 16
    fs, fh, fl = (11, 13, 10) if mac else (15, 17, 13)
    rowh = 28 if mac else 44
    def section(t, yy):
        s.text(x + m, yy, t, size=fl, weight=600, fill=SEC)
        return yy + (8 if mac else 10)
    y = section("Vehicle and Price", y)
    s.rect(x + m, y, w - 2 * m, rowh * 4 + (16 if mac else 18), fill=FILL, r=10 if mac else 14)
    iy = y + rowh / 2 + fs * 0.35
    s.text(x + m + 12, iy, "Vehicle", size=fs, fill=SEC)
    if mac:
        s.text(x + w - m - 26, iy, "2023 Toyota Camry LE/SE · 32 mpg combined", size=fs, anchor="end")
    else:
        # The whole value does not fit one line beside its label on a phone: name over basis, both trailing (DESIGN 2.12).
        s.text(x + w - m - 26, y + 19, "2023 Toyota Camry LE/SE", size=fs, anchor="end")
        s.text(x + w - m - 26, y + 36, "32 mpg combined", size=fl, fill=SEC, anchor="end")
    s.icon("chevron", x + w - m - 12, iy - fs * 0.35, 10 if mac else 12, SEC)
    s.line(x + m + 12, y + rowh, x + w - m, y + rowh, stroke=HAIR)
    sy = y + rowh + (4 if mac else 7)
    segw = (w - 2 * m - 24) / 3.0
    s.rect(x + m + 12, sy, w - 2 * m - 24, rowh - (8 if mac else 14), fill="#e2e2e2", r=7 if mac else 9)
    s.rect(x + m + 14, sy + 2, segw - 4, rowh - (12 if mac else 18), fill=WHITE, r=6 if mac else 8)
    for i, lab in enumerate(("Combined 32", "Highway 39", "Custom")):
        s.text(x + m + 12 + segw * i + segw / 2, sy + (rowh - (8 if mac else 14)) / 2 + fs * 0.35, lab, size=fs - 1 if mac else 13,
               weight=600 if i == 0 else 400, anchor="middle")
    y2 = y + 2 * rowh
    s.line(x + m + 12, y2, x + w - m, y2, stroke=HAIR)
    iy = y2 + rowh / 2 + fs * 0.35
    s.text(x + m + 12, iy, "Your price", size=fs, weight=600)
    fw = 64 if mac else 88
    s.rect(x + m + 12 + (66 if mac else 92), iy - (14 if mac else 21), fw, 20 if mac else 30, fill=WHITE, r=6, stroke=LINE)
    s.text(x + m + 12 + (66 if mac else 92) + 8, iy - (1 if mac else 2), "Add", size=fs, fill=TER)
    y3 = y + 3 * rowh
    s.line(x + m + 12, y3, x + w - m, y3, stroke=HAIR)
    iy = y3 + rowh / 2 + fs * 0.35
    # One two-line form on every platform: the source and its price, then its date and the legs it prices (DESIGN 2.12, R8-4).
    if mac:
        s.text(x + m + 12, iy - 1, "EIA Rocky Mountain average · $3.098", size=fl)
        s.text(x + m + 12, iy + 13, "week of Jun 7 · legs 1–5", size=fl, fill=SEC)
    else:
        s.text(x + m + 12, iy - 6, "EIA Rocky Mountain average · $3.098", size=fl)
        s.text(x + m + 12, iy + 12, "week of Jun 7 · legs 1–5", size=fl, fill=SEC)
    y = y + rowh * 4 + (16 if mac else 18) + (22 if mac else 30)
    y = section("Days", y)
    D1 = dict(MONTANA, day_title="Day 1 · Sat, Jun 12", route="Great Falls → Lodge at Whitefish Lake",
              day_pairs=[("Leave", "8:00 AM"), ("Arrive about", "3:14 PM"), ("Driving", "5 h 14 min"), ("Distance", "233.4 mi"),
                         ("Stops", "2"), ("Fuel", "$22.62"), ("Lodging", "$189.00"), ("Day total", "$211.62")],
              day_captions={1: "7.3 gal"}, day_captions1={})
    D2 = dict(MONTANA, route="Lodge at Whitefish Lake → Spokane",
              day_pairs=MONTANA["day_pairs"][:1] + [("Arrive about", "12:18 PM PDT" if mac else "12:18 PM")] + MONTANA["day_pairs"][2:],
              day_captions1={} if mac else {1: "PDT"})
    for d in (D1, D2):
        if y > bottom:
            return y
        scratch = Svg(10, 10, "")
        ph = mt_day_pane(scratch, x + (4 if mac else 6), y + (18 if mac else 24), w - (8 if mac else 12), t=d, mac=mac) - y - (6 if mac else 8)
        s.rect(x + m, y, w - 2 * m, ph, fill=FILL, r=10 if mac else 14)
        mt_day_pane(s, x + (4 if mac else 6), y + (18 if mac else 24), w - (8 if mac else 12), t=d, mac=mac)
        y += ph + (8 if mac else 10)
    # The totals row, a StatTable of one row; on a phone the Driving column goes first in a narrow width (DESIGN 4.6).
    cols = ([("", "Trip"), ("Distance", "501.2 mi"), ("Driving", "10 h 17 min"), ("Fuel", "$48.64"), ("Lodging", "$189.00"), ("Total", "$237.64")]
            if mac else [("", "Trip"), ("Distance", "501.2 mi"), ("Fuel", "$48.64"), ("Lodging", "$189.00"), ("Total", "$237.64")])
    y += 6
    lw = 40 if mac else 50                       # the label column; the figures share the rest, right-aligned
    cw = (w - 2 * m - lw) / float(len(cols) - 1)
    for i, (h, v) in enumerate(cols):
        ex = x + m + lw + cw * i if i else x + m
        anc = "end" if i else "start"
        s.text(ex, y + fl, h, size=fl, fill=SEC, anchor=anc)
    s.line(x + m, y + fl + 6, x + w - m, y + fl + 6, stroke=LINE)
    for i, (h, v) in enumerate(cols):
        ex = x + m + lw + cw * i if i else x + m
        s.text(ex, y + fl + 6 + (16 if mac else 22), v, size=fs, weight=600, anchor="end" if i else "start")
    y += fl + 6 + (16 if mac else 22) + (24 if mac else 32)
    if y > bottom - 20:
        return y
    if y < bottom:
        s.text(x + m, y, "By Leg", size=fh, weight=600)
        s.text(x + w - m - (16 if mac else 20), y, "5 legs", size=fs, fill=SEC, anchor="end")
        s.icon("chevron", x + w - m - 6, y - fs * 0.35, 10 if mac else 12, SEC)
        y += (24 if mac else 34)
    if y > bottom - 40:
        return y
    if y < bottom:
        y = section("Lodging", y)
        s.rect(x + m, y, w - 2 * m, rowh, fill=FILL, r=10 if mac else 14)
        s.text(x + m + 12, y + rowh / 2 + fs * 0.35, "Lodge at Whitefish Lake · 1 night", size=fs)
        s.text(x + w - m - 12, y + rowh / 2 + fs * 0.35, "$189.00", size=fs, weight=600, anchor="end")
        y += rowh + (16 if mac else 24)
    # The foot in the ruled words (DESIGN 2.12, R13-8): the gallons are rounded to a tenth before the price is applied.
    foot = (("Fuel = each leg's gallons × that leg's price, rounded to the cent. Gallons =",
             "the leg's distance ÷ 32 mpg, rounded to a tenth. Days and the trip add the",
             "rounded legs; a leg with no price makes its day's and the trip's fuel '–'.",
             "Source: U.S. Energy Information Administration, published Tue, Jun 8", "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy.")
            if mac else
            ("Fuel = each leg's gallons × that leg's price,", "rounded to the cent. Gallons = the leg's distance",
             "÷ 32 mpg, rounded to a tenth. Days and the trip add", "the rounded legs; a leg with no price makes its",
             "day's and the trip's fuel '–'.",
             "Source: U.S. Energy Information Administration,", "published Tue, Jun 8", "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy."))
    for line in foot:
        if y > bottom:
            break
        s.text(x + m, y, line, size=fl, fill=SEC)
        y += 14 if mac else 18
    return y


def iphone_summary():
    s = phone("iPhone · Summary · the Montana sample")
    s.map_bg(0, 0, 402, 874, seed=4)
    sheet(s, 62, large=True)
    sheet_nav(s, 62, title="Summary", trailing=())
    s.clip_begin(0, 132, 402, 852 - 132)
    summary_content(s, 0, 156, 402, bottom=846)
    s.clip_end()
    phone_chrome(s, time="7:30")
    return s


def mac_summary():
    s = mac_window("Mac · Summary in the trip's inspector · the Montana sample")
    insp = 840
    s.map_label(520, 300, "Glacier National Park", size=11)
    s.map_label(470, 600, "Kootenai National Forest", size=11)
    s.map_label(700, 420, "Whitefish", size=11)
    mac_controls(s, insp - 12)
    s.legal(312, 806)
    mac_sidebar_frame(s)
    s.text(28, 108, "Trips", size=11, weight=600, fill=SEC)
    s.rect(16, 118, 276, 44, fill="#e4e4e4", r=10)
    s.icon("trip", 36, 140, 15)
    s.text(54, 137, "Montana Loop", size=13, weight=600)
    s.text(54, 152, "Jun 12 – 13 · today", size=11, fill=SEC)
    s.rect(insp, 0, 440, 820, fill=PANEL, stroke=LINE)
    s.circle(insp + 26, 74, 14, fill=FILL)
    s.icon("back", insp + 25, 74, 12)
    s.text(insp + 220, 79, "Summary", size=13, weight=700, anchor="middle")
    s.clip_begin(insp, 96, 440, 820 - 96)
    summary_content(s, insp, 116, 440, mac=True, bottom=812)
    s.clip_end()
    mac_toolbar(s, "Montana Loop", right_edge=1272, inspector_on=True)
    return s


def form_rows(s, x, y, w, rows, title=None, foot=None):
    """A grouped Form section: rows of (label, value, accessory). accessory: "chevron", "toggle-on", "toggle-off", "field", "check" or None."""
    if title:
        s.text(x + 16, y, title, size=13, weight=600, fill=SEC)
        y += 8
    s.rect(x, y, w, 44 * len(rows), fill=WHITE, r=12)
    for i, (lab, val, acc) in enumerate(rows):
        ry = y + 44 * i
        if i:
            s.line(x + 16, ry, x + w, ry, stroke=HAIR)
        s.text(x + 16, ry + 27, lab, size=17)
        vx = x + w - 16
        if acc == "chevron":
            s.icon("chevron", vx - 4, ry + 22, 12, TER)
            vx -= 20
        elif acc in ("toggle-on", "toggle-off"):
            on = acc == "toggle-on"
            s.rect(vx - 51, ry + 7, 51, 31, fill=ACCENT if on else "#e2e2e2", r=15.5)
            s.circle(vx - 15.5 if on else vx - 35.5, ry + 22.5, 13.5, fill=WHITE)
            vx -= 60
        elif acc == "check":
            s.icon("check", vx - 8, ry + 22, 14, INK)
            vx -= 24
        if acc == "field":
            s.rect(vx - 92, ry + 7, 92, 30, fill=FILL, r=8, stroke=LINE)
            s.text(vx - 82, ry + 27, val, size=17, fill=TER)
        elif val:
            s.text(vx, ry + 27, val, size=17, fill=SEC, anchor="end")
    y += 44 * len(rows)
    if foot:
        y += 18
        s.text(x + 16, y, foot, size=13, fill=SEC)
    return y + 30


def modal_sheet(s, ox, title, cancel="Cancel", confirm="Done"):
    """A second sheet over the panel (DESIGN 1.2, 2.8): Cancel leading, the confirming action trailing, a grouped form."""
    s.rect(ox, 0, 402, 874, fill="#000000", op=0.18)
    s.toprect(ox, 58, 402, 874 - 58 + 2, 38, fill="#f2f2f2", stroke=LINE)
    s.rect(ox + 183, 64, 36, 5, fill=LINE, r=2.5)
    s.text(ox + 24, 108, cancel, size=17)
    s.text(ox + 201, 108, title, size=17, weight=600, anchor="middle")
    s.text(ox + 378, 108, confirm, size=17, weight=600, anchor="end")


def iphone_garage_vehicle():
    """Frame 18: the Garage (a level in the trip's stack), and the vehicle sheet's form."""
    W = 402 * 2 + 24
    s = Svg(W, 874, "iPhone · Garage, and the vehicle form")
    s.rect(0, 0, W, 874, fill="#ffffff")
    s.map_bg(0, 0, 402, 874, seed=5)
    sheet(s, 62, large=True)
    sheet_nav(s, 62, title="Garage", trailing=())
    y = 160
    s.rect(16, y, 370, 72, fill=FILL, r=14)
    s.circle(46, y + 36, 16, fill=WHITE)
    s.icon("gauge", 46, y + 36, 14)
    s.text(72, y + 30, "2023 Toyota Camry LE/SE", size=17, weight=600)
    s.text(72, y + 52, "32 mpg combined · 28 city · 39 highway · Regular", size=13, fill=SEC)
    s.icon("check", 364, y + 25, 14, INK)          # the default vehicle
    y += 92
    s.button(16, y, 150, 44, "Add Vehicle", icon="plus", size=15, weight=600)
    y += 72
    s.text(16, y, "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy.", size=13, fill=SEC)
    s.text(16, y + 18, "EPA file of Fri, Nov 20, 2026.", size=13, fill=SEC)
    phone_chrome(s, time="7:30")
    ox = 426
    s.map_bg(ox, 0, 402, 874, seed=5)
    modal_sheet(s, ox, "Vehicle", confirm="Save")
    y = form_rows(s, ox + 16, 142, 370, [("Name", "2023 Toyota Camry LE/SE", None), ("Kind", "Gas", "chevron"), ("Fuel grade", "Regular", "chevron")])
    y = form_rows(s, ox + 16, y, 370, [("City", "28 mpg", None), ("Highway", "39 mpg", None), ("Combined", "32 mpg", None)],
                  title="FUEL ECONOMY".title().replace("Economy", "economy"), foot="From the EPA data. A figure you change shows Reset.")
    y = form_rows(s, ox + 16, y, 370, [("Tank", "Optional", "field"), ("Default vehicle", "", "toggle-on")])
    s.add(f'<g transform="translate({ox},0)">')
    phone_chrome(s, time="7:30")
    s.add('</g>')
    return s


def iphone_trip_settings():
    s = phone("iPhone · Trip Settings · the Montana sample")
    s.map_bg(0, 0, 402, 874, seed=4)
    modal_sheet(s, 0, "Trip Settings")
    s.clip_begin(0, 124, 402, 850 - 124)
    # Vehicle and fuel first, so Your price is on the first screen (DESIGN 2.13, R15-2); then Trip, Each day (Route, Lodging and
    # Shown in follow below the first screen).
    y = form_rows(s, 16, 150, 370, [("Vehicle", "2023 Toyota Camry LE/SE", "chevron"), ("Economy", "Combined", "chevron"),
                                    ("Fuel range check", "", "toggle-off"), ("Fuel grade", "Regular", "chevron"),
                                    ("Your price", "Add", "field")], title="Vehicle and fuel")
    # Regional averages: the label over one read-only row per area and week in use, in 6.6's form (R8-N11).
    y = form_rows(s, 16, y, 370, [(EIA, "", None)], title="Regional averages")
    y = form_rows(s, 16, y, 370, [("Name", "Montana Loop", None), ("Start date", "Sat, Jun 12", None), ("Days", "2", None),
                                  ("Start place", "Great Falls", "chevron"), ("Folder", "None", "chevron")], title="Trip")
    y = form_rows(s, 16, y, 370, [("Day start", "8:00 AM", None), ("Different start on a day", "", "chevron"),
                                  ("Latest arrival", "", "toggle-off"), ("Driving limit", "8 h", None),
                                  ("Drive into a new area", "Morning Of", "chevron")], title="Each day")
    s.clip_end()
    phone_chrome(s, time="7:30")
    return s


def iphone_vehicle_chooser():
    """Frame 21: the trip's vehicle chooser, pushed from Summary's Vehicle row or the Costs bar's Choose Vehicle (DESIGN 2.12, R14-10,
    R15-8): a tap on a row chooses this trip's vehicle, the chosen one marked; each row has its own visible Edit, which pushes that
    vehicle's form; Add Vehicle under the rows. The Montana sample's Garage holds one vehicle."""
    s = phone("iPhone · the trip's vehicle chooser, from Summary · the Montana sample")
    s.map_bg(0, 0, 402, 874, seed=4)
    sheet(s, 62, large=True)
    sheet_nav(s, 62, title="Vehicle", trailing=())
    y = 150
    s.rect(16, y, 370, 72, fill=FILL, r=14)
    s.icon("check", 40, y + 36, 14, ACCENT)                      # the chosen vehicle, marked
    s.text(64, y + 30, "2023 Toyota Camry LE/SE", size=17, weight=600)
    s.text(64, y + 52, "32 mpg combined · Regular", size=13, fill=SEC)
    s.line(294, y + 14, 294, y + 58, stroke=HAIR)                  # the row's target ends here; Edit is its own
    s.button(306, y + 14, 68, 44, "Edit", size=15, weight=500)
    y += 92
    s.button(16, y, 150, 44, "Add Vehicle", icon="plus", size=15, weight=600)
    phone_chrome(s, time="7:30")
    return s


SCREENS = [
    ("01-iphone-home-small", lambda: iphone_home("small")),
    ("02-iphone-home-medium", lambda: iphone_home("medium")),
    ("03-iphone-home-large", lambda: iphone_home("large")),
    ("04-iphone-search-completions", iphone_search),
    ("05-iphone-place-card", iphone_place),
    ("06-iphone-trip-day-timeline", iphone_trip),
    ("07-iphone-go-tray", iphone_go),
    ("08-iphone-go-medium", iphone_go_medium),
    ("09-mac-main-place-card", mac_main),
    ("10-mac-trip-inspector", mac_trip),
    ("11-ipad-trip", ipad_trip),
    ("12-go-live-activity", live_activity),
    ("13-components", components),
    ("14-mac-minimum-window-docked-card", mac_small),
    ("15-iphone-trip-road-day", iphone_trip_road),
    ("16-iphone-trip-summary", iphone_summary),
    ("17-mac-summary-inspector", mac_summary),
    ("18-iphone-garage-vehicle", iphone_garage_vehicle),
    ("19-iphone-trip-settings", iphone_trip_settings),
    ("20-iphone-trip-mixed-prices", iphone_trip_road_mixed),
    ("21-iphone-vehicle-chooser", iphone_vehicle_chooser),
]


def export_png(svg_text, svg_path, w, h):
    """qlmanage fills a square thumbnail, so render a square copy with the frame centred at 2x, then crop the centre."""
    side = max(w, h)
    dx, dy = (side - w) / 2.0, (side - h) / 2.0
    square = svg_text.replace(f'width="{w}" height="{h}" viewBox="0 0 {w} {h}"',
                              f'width="{side}" height="{side}" viewBox="{-dx:g} {-dy:g} {side} {side}"', 1)
    with tempfile.TemporaryDirectory() as tmp:
        tmp_svg = os.path.join(tmp, "frame.svg")
        with open(tmp_svg, "w") as f:
            f.write(square)
        subprocess.run(["/usr/bin/qlmanage", "-t", "-s", str(2 * side), "-o", tmp, tmp_svg],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        out = svg_path[:-4] + ".png"
        subprocess.run(["/usr/bin/sips", "-c", str(2 * h), str(2 * w), os.path.join(tmp, "frame.svg.png"), "--out", out],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)


def main():
    only = sys.argv[1:]
    for name, make in SCREENS:
        if only and not any(o in name for o in only):
            continue
        s = make()
        path = os.path.join(HERE, name + ".svg")
        text = s.render()
        with open(path, "w") as f:
            f.write(text)
        export_png(text, path, s.w, s.h)
        print(name, s.w, "x", s.h)


if __name__ == "__main__":
    main()
