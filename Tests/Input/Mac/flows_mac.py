"""Flows 1 and 2 of WAVE-2-PLAN section 4 on the Mac, through the Accessibility API, against ONE render-copy pid that scripts/test-input-mac.sh launched.

usage: python3 -I flows_mac.py PID FLOW OUTDIR      FLOW: flow1 | flow2        env WID = the window id (for the picture)

Flow 1: Home lists "Montana Loop"; open it; the trip shows "Day 1" and the day strip, and its first stop is in the tree.
Flow 2: focus the search field, type "viewpoints" (the sample answers it with the map at Moab), press Return: Results has a count of places; press Escape
        twice: the field has no focus and Home is back. (The plan's "click the map" is a pointer click, which the Accessibility route cannot send.)

Each flow keeps the accessibility tree at its steps (OUTDIR/<flow>-<step>.txt) and a window picture (OUTDIR/<flow>-<step>.png: `screencapture -l`, which
needs the screen unlocked), prints one line per check and ends with ONE summary line: "test-input-mac: flowN PASS 6/6 checks" or "... FAIL 4/6 checks: <names>".
It never raises out of a step: a missing control is a failed check with the tree kept, so the first real run teaches the selectors.
This file is written against the iPhone's tree and the shared SwiftUI labels, and has NOT been run on the Mac (the screen is locked); see TESTING-INPUT.md.
"""
import os, re, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ax

pid, flow, out = int(sys.argv[1]), sys.argv[2], sys.argv[3]
os.makedirs(out, exist_ok=True)
A = ax.app(pid)
T0 = time.time()
CHECKS = []

def say(*a):
    print(f"[{time.time() - T0:6.1f}s]", *a, flush=True)

def check(name, ok, detail=""):
    CHECKS.append((name, bool(ok)))
    say("CHECK", "ok  " if ok else "FAIL", name, detail)
    return bool(ok)

# ---- the tree
def windows(): return ax.attr(A, "AXWindows") or []
def nodes():
    result = []
    for w in windows(): result += ax.walk(w, 24, limit=4000)
    return result
def texts(n): return [t for t in (n.title, n.desc, n.value if isinstance(n.value, str) else None) if t]
def find(sub, roles=None, begins=False):
    sub = sub.lower()
    for n in nodes():
        if roles and n.role not in roles: continue
        for t in texts(n):
            low = t.lower()
            if (low.startswith(sub) if begins else sub in low): return n
    return None
def find_re(pattern, roles=None):
    rx = re.compile(pattern)
    for n in nodes():
        if roles and n.role not in roles: continue
        if any(rx.search(t) for t in texts(n)): return n
    return None
def wait_for(getter, budget=20.0, step=0.4):
    end = time.time() + budget
    while time.time() < end:
        r = getter()
        if r: return r
        time.sleep(step)
    return getter()

def press_node(n):
    """AXPress on the node, or on the nearest ancestor that has it (a SwiftUI row's label is often a child of its button)."""
    el = n.el
    for _ in range(5):
        if "AXPress" in ax.actions(el): return ax.press(el), el
        parent = ax.attr(el, "AXParent")
        if not (isinstance(parent, tuple) and parent[0] == "ref"): break
        el = parent[1]
    return None, None

def search_field():
    for n in nodes():
        if n.role in ("AXTextField", "AXSearchField", "AXComboBox") or n.get("AXSubrole") == "AXSearchField":
            if any("search or plan a trip" in t.lower() for t in texts(n) + [str(n.get("AXPlaceholderValue") or "")]): return n
    return None

# ---- evidence
def dump(step):
    path = os.path.join(out, f"{flow}-{step}.txt")
    try:
        text = "\n".join(ax.dump(w, 24) for w in windows())
    except Exception as e:   # a tree that cannot be read is itself a finding
        text = f"(tree not readable: {e})"
    open(path, "w").write(text)
    say("tree kept:", path, f"({len(text.splitlines())} lines)")

def shot(step):
    wid = os.environ.get("WID")
    path = os.path.join(out, f"{flow}-{step}.png")
    if not wid: say("no WID: no picture"); return
    r = subprocess.run(["/usr/sbin/screencapture", "-x", "-o", f"-l{wid}", path], capture_output=True, text=True, timeout=30)
    say("picture:", path if os.path.exists(path) else f"NOT TAKEN (rc {r.returncode} {r.stderr.strip()[:100]})")

# ---- keyboard focus: the app must be frontmost and key for key events to reach its field. The previous front app is put back at the end.
def front_app():
    try:
        asn = subprocess.run(["/usr/bin/lsappinfo", "front"], capture_output=True, text=True, timeout=5).stdout.strip()
        info = subprocess.run(["/usr/bin/lsappinfo", "info", "-only", "bundleid", asn], capture_output=True, text=True, timeout=5).stdout
        return info.split('"')[-2] if '"' in info else None
    except Exception: return None
BEFORE = front_app()
def restore():
    if BEFORE and BEFORE != "com.dwjames.iter.render":
        subprocess.run(["/usr/bin/open", "-b", BEFORE], timeout=10)
def activate():
    r = ax.set_attr(A, "AXFrontmost", True); time.sleep(0.4)
    for w in windows():
        ax.set_attr(w, "AXMain", True); ax.set_attr(w, "AXFocused", True)
    say("activate:", r, "frontmost now:", ax.attr(A, "AXFrontmost"))

# ---- flows
def flow1():
    say("flow 1: launch, Home, open the trip")
    montana = wait_for(lambda: find("Montana Loop"))
    check("Home lists Montana Loop", montana, f"({montana.label()})" if montana else "")
    dump("01-home"); shot("01-home")
    if not montana: return
    r, el = press_node(montana)
    check("Montana Loop can be pressed (AXPress on it or a parent)", r == 0, f"(result {r})")
    day1 = wait_for(lambda: find("Day 1", begins=True), 15)
    check("the trip shows Day 1", day1, f"({day1.label()})" if day1 else "")
    check("the day strip shows both days", find("Sat 12", begins=True) and find("Sun 13", begins=True),
          "(Sat 12 / Sun 13)")
    stop = wait_for(lambda: find("Logan Pass", roles=("AXStaticText",)), 10) or find("Logan Pass")
    check("the first stop, Logan Pass, is in the tree", stop, f"({stop.role})" if stop else "")
    dump("02-trip"); shot("02-trip")

def flow2():
    say("flow 2: search, results, Escape")
    field = wait_for(search_field)
    check("the search field is there", field, f"({field.label()})" if field else "")
    dump("01-home"); shot("01-home")
    if not field: return
    activate()
    r = ax.set_attr(field.el, "AXFocused", True); time.sleep(0.4)
    say("focus the field:", r)
    ok, value = ax.type_into(pid, search_field, "viewpoints")
    check("typed text arrives in the field (read back)", ok, f"(value {value!r})")
    shot("02-typed")
    ax.key(pid, "return"); time.sleep(1.0)
    places = wait_for(lambda: find_re(r"^[0-9]+ Places?$"), 25)
    check("Results shows a count of places", places, f"({places.label()})" if places else "")
    check("Results does not say No Results", not find("No Results"))
    dump("03-results"); shot("03-results")
    ax.key(pid, "escape"); time.sleep(0.5); ax.key(pid, "escape"); time.sleep(1.0)
    f2 = search_field()
    check("after Escape the field has no focus", f2 is not None and not f2.focused, f"(focused={f2.focused if f2 else None})")
    check("after Escape Home is back (Montana Loop is listed, Results are gone)", find("Montana Loop") and not find_re(r"^[0-9]+ Places?$"))
    dump("04-after-escape"); shot("04-after-escape")

try:
    say("flow", flow, "pid", pid, "front before:", BEFORE, "windows:", len(windows()))
    if not windows(): check("the app has a window the Accessibility API can see", False)
    elif flow == "flow1": flow1()
    elif flow == "flow2": flow2()
    else: say("unknown flow", flow); sys.exit(2)
except Exception as e:
    import traceback; traceback.print_exc()
    check("the flow ran without an exception", False, repr(e))
finally:
    restore()
bad = [n for n, ok in CHECKS if not ok]
good = len(CHECKS) - len(bad)
print(f"test-input-mac: {flow} {'PASS' if not bad and CHECKS else 'FAIL'} {good}/{len(CHECKS)} checks" + (": " + "; ".join(bad) if bad else ""), flush=True)
sys.exit(0 if not bad and CHECKS else 1)
