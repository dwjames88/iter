#!/usr/bin/env python3
"""symbolicate_stalls.py DIR --dsym DWARF_FILE [--bundle-name Iter] : names what the main thread was doing in each stall of a probe run.

DIR holds stalls-<tag>.txt written by the probe (Tests/Input/Probe/InputProbe.c) and, beside each, console-<tag>.txt (the app's console, for its first-frame
line). A Release build of the app is stripped of local symbols, so its frames are written by the probe as `#n ADDR Iter base=0xBASE`; each such address is
resolved here with `atos -o <dSYM's DWARF file> -arch arm64 -l BASE -i` (inline frames included), which gives the function, file and line. Frames in system
libraries come with dladdr's symbol names and are demangled.

For each stall it prints when it began (ms after the process started: the probe's `since-exec-ms` plus its own clock), how long it lasted, how many 50 ms
samples the probe took, and the samples grouped by what they were doing: (1) UIKit's accessibility bundle or UI-test traffic, (2) the app's own code (the
innermost app frame, with file and line, and the system function it was calling), (3) a system library with no app frame on the stack. The largest group's
stack is printed in short form. Nothing is guessed: a sample with no app frame is not called "ours".

--only-stall N keeps only each launch's Nth stall (the blocks come in the same order in every launch).
--full prints the whole stack of the largest group's middle sample instead of the short form.
--selftest checks the atos path on a made-up frame list built from the dSYM itself (no simulator, no probe).
"""
import collections, glob, os, re, subprocess, sys, tempfile

BUNDLE_IMAGES = ("Iter", "Iter.debug.dylib", "__preview.dylib")
# UIKit's accessibility-bundle loading and the UI-test machinery. (SwiftUI's own `Accessibility...ViewModifier` frames are the app's views, not this.)
AX_PAT = re.compile(r"_accessibilityBundlePrincipalClass|UIKitApplicationAccessibility|_accessibilityInit|_updateApplicationAccessibility|AXRuntime|AXSAccessibility|_AXS|"
                    r"XCTAutomation|XCTest|XCUI|AXUIElement|AXPMIDI|libXCTestBundleInject|XCTestSupport")
PLUMBING = ("libswiftCore.dylib", "libobjc.A.dylib", "libsystem_kernel.dylib", "libsystem_malloc.dylib", "libsystem_c.dylib", "libsystem_platform.dylib",
            "libsystem_pthread.dylib", "libdyld.dylib", "dyld", "libc++.1.dylib", "libobjcMsgSend.dylib", "libswiftDispatch.dylib", "libdispatch.dylib")
FRAME = re.compile(r"^  #(\d+) (0x[0-9a-f]+) (.*)$")


def demangle(names):
    names = sorted(set(n for n in names if n))
    out = {}
    swift = [n for n in names if n.startswith(("$s", "_$s", "$S"))]
    cpp = [n for n in names if n.startswith("_Z")]
    if swift:
        p = subprocess.run(["xcrun", "swift-demangle", "--simplified"], input="\n".join(swift), capture_output=True, text=True)
        lines = p.stdout.splitlines()
        if len(lines) == len(swift):
            out.update(zip(swift, lines))
    if cpp:
        p = subprocess.run(["c++filt"], input="\n".join(cpp), capture_output=True, text=True)
        lines = p.stdout.splitlines()
        if len(lines) == len(cpp):
            out.update(zip(cpp, lines))
    return out


def atos(dwarf, base, addrs):
    """addr (int) -> [lines], innermost (inlined) first. One atos process; 0x0 between the addresses as a sentinel."""
    if not addrs:
        return {}
    addrs = sorted(set(addrs))
    inp = "".join(f"0x{a:x}\n0x0\n" for a in addrs)
    p = subprocess.run(["atos", "-o", dwarf, "-arch", "arm64", "-l", f"0x{base:x}", "-i"], input=inp, capture_output=True, text=True)
    res, cur, k = {}, [], 0
    for line in p.stdout.splitlines():
        if line.strip() == "":
            continue
        if line.strip() == "0x0":
            if k < len(addrs):
                res[addrs[k]] = cur
            cur, k = [], k + 1
        else:
            cur.append(line.strip())
    return res


def parse_file(path):
    txt = open(path, errors="replace").read()
    head = re.search(r"probe-loaded pid=(\d+) threshold-ms=(\d+)(?: t0-unix=([0-9.]+) since-exec-ms=(-?\d+))?", txt)
    since = int(head.group(4)) if head and head.group(4) else 0
    stalls = []
    for b in re.split(r"(?m)^stall-start ", txt)[1:]:
        m = re.match(r"waited-ms=(\d+) at-ms=(\d+)", b)
        end = re.search(r"(?m)^stall-end ms=(\d+) at-ms=(\d+)", b)
        samples = []
        for smp in re.split(r"(?m)^sample ", b)[1:]:
            head_line = re.match(r"at-ms=(\d+) frames=(\d+)", smp)
            frames = []
            for line in smp.splitlines()[1:]:
                f = FRAME.match(line)
                if not f:
                    continue
                idx, addr, rest = int(f.group(1)), int(f.group(2), 16), f.group(3)
                if rest == "?":
                    frames.append({"i": idx, "addr": addr, "image": "?", "sym": None, "base": None})
                    continue
                bm = re.match(r"(\S+) base=(0x[0-9a-f]+)$", rest)
                if bm:
                    frames.append({"i": idx, "addr": addr, "image": bm.group(1), "sym": None, "base": int(bm.group(2), 16)})
                    continue
                sm = re.match(r"(\S+) (.+) \+ (\d+)$", rest)   # Objective-C method names contain spaces
                if sm:
                    frames.append({"i": idx, "addr": addr, "image": sm.group(1), "sym": sm.group(2), "base": None})
            samples.append({"at": int(head_line.group(1)) if head_line else 0, "frames": frames})
        waited = int(m.group(1)) if m else 0
        at = int(m.group(2)) if m else 0
        stalls.append({"began": since + at - waited, "ms": int(end.group(1)) if end else waited, "open": end is None, "samples": samples})
    return since, stalls


def first_frame_of(console):
    if not os.path.exists(console):
        return None, None
    t = open(console, errors="replace").read()
    ff = re.search(r"iter-launch: first-frame ms=(\d+)", t)
    cr = re.search(r"iter-launch: content-ready ms=(\d+)", t)
    return (int(ff.group(1)) if ff else None, int(cr.group(1)) if cr else None)


def main():
    args = sys.argv[1:]
    if "--selftest" in args:
        return selftest(args)
    if not args or "--dsym" not in args:
        sys.exit(__doc__)
    d = args[0]
    dwarf = args[args.index("--dsym") + 1]
    only = int(args[args.index("--only-stall") + 1]) if "--only-stall" in args else 0   # 1 = each launch's first stall, 2 = its second, ...
    files = sorted(glob.glob(os.path.join(d, "stalls-run*.txt")), key=lambda f: (re.sub(r"run\d+", "", f), int(re.search(r"run(\d+)", f).group(1))))
    parsed = {}
    need = collections.defaultdict(set)   # base -> addresses to resolve
    names = []
    for f in files:
        since, stalls = parse_file(f)
        parsed[f] = (since, stalls)
        for s in stalls:
            for smp in s["samples"]:
                for fr in smp["frames"]:
                    if fr["base"] is not None and fr["image"] in BUNDLE_IMAGES:
                        need[fr["base"]].add(fr["addr"] if fr["i"] == 0 else fr["addr"] - 1)
                    elif fr["sym"]:
                        names.append(fr["sym"])
    resolved = {}
    for base, addrs in need.items():
        resolved[base] = atos(dwarf, base, list(addrs))
    dm = demangle(names)

    def label(fr):
        if fr["base"] is not None and fr["image"] in BUNDLE_IMAGES:
            a = fr["addr"] if fr["i"] == 0 else fr["addr"] - 1
            lines = resolved.get(fr["base"], {}).get(a) or []
            return [re.sub(r" \(in [^)]*\)", "", l) for l in lines] or [f"{fr['image']} {hex(fr['addr'])} (not resolved)"]
        if fr["sym"]:
            return [f"{dm.get(fr['sym'], fr['sym'])} [{fr['image']}]"]
        if fr["image"] != "?":
            return [f"{fr['image']} {hex(fr['addr'])} (no symbol)"]
        return [f"{hex(fr['addr'])} (no image)"]

    def is_app(fr):
        return fr["image"] in BUNDLE_IMAGES

    def classify(frames):
        """-> (class, key, stack lines leaf first). The key says what was running."""
        stack = []
        for fr in frames:
            for ln in label(fr):
                stack.append((fr, ln))
        for fr, ln in stack:
            if not is_app(fr) and fr["sym"] and AX_PAT.search(dm.get(fr["sym"], fr["sym"])):
                return "accessibility bundle / UI-test traffic", dm.get(fr["sym"], fr["sym"])[:110], stack
        app = [(fr, ln) for fr, ln in stack if is_app(fr)]
        # The program's entry point is on every stack: it does not make a stall ours.
        app = [(fr, ln) for fr, ln in app if not re.search(r"\$main|IterIOSApp\.main|^main\b|static IterIOSApp", ln)]
        if app:
            fr, ln = app[0]
            idx = stack.index((fr, ln))
            callee = stack[idx - 1][1] if idx > 0 else "(it is the leaf)"
            return "the app's own code", f"{ln[:120]}  -> calling {callee[:90]}", stack
        leaf = stack[0][1] if stack else "(empty stack)"
        return "system code, no app frame on the stack", leaf[:120], stack

    def bucket(key, cls, stack):
        if cls == "the app's own code":
            return key.split("  -> calling")[0][:110] + "  -> " + key.split("-> calling ")[-1][:40]
        if cls == "system code, no app frame on the stack":
            for fr, ln in stack:
                if fr["image"] not in PLUMBING:
                    return f"first non-runtime frame: {ln[:110]}"
        return key[:130]

    print(f"== {d}")
    entries = []
    for f in files:
        tag = os.path.basename(f)[len("stalls-"):-4]
        since, stalls = parsed[f]
        ff, cr = first_frame_of(os.path.join(d, f"console-{tag}.txt"))
        print(f"\n### {tag}: {len(stalls)} stalls over the threshold; first frame at {ff} ms, content ready at {cr} ms (ms since process start; the probe loaded {since} ms after the process started)")
        for n, s in enumerate(stalls, 1):
            if only and n != only:
                continue
            samples = [sm for sm in s["samples"] if sm["frames"]]
            groups = collections.OrderedDict()
            for sm in samples:
                cls, key, stack = classify(sm["frames"])
                groups.setdefault((cls, key), []).append(stack)
            print(f"\n  stall {n}: {s['ms']} ms, began about {s['began']} ms after the process started{' (never ended in the log)' if s['open'] else ''}; {len(samples)} samples (50 ms apart)")
            share = collections.Counter()
            for (cls, key), v in groups.items():
                share[cls] += len(v)
                entries.append((tag, cls, bucket(key, cls, v[0]), len(v)))
            print("    by kind: " + "; ".join(f"{c}: {n_} samples (~{n_ * 50} ms)" for c, n_ in share.most_common()))
            ranked = sorted(groups.items(), key=lambda kv: -len(kv[1]))
            for gi, ((cls, key), stacks) in enumerate(ranked[:4]):
                print(f"    {len(stacks):>3d} x [{cls}] {key}")
                if gi == 0:
                    st = stacks[len(stacks) // 2]
                    shown, last = 0, None
                    out = []
                    for fr, ln in st:
                        if ln == last:
                            continue
                        last = ln
                        out.append((is_app(fr), ln))
                    # leaf-most 4, every app frame, outermost 2
                    keep = set(range(min(4, len(out)))) | {i for i, (a, _) in enumerate(out) if a} | set(range(max(0, len(out) - 2), len(out)))
                    if "--full" in args:
                        keep = set(range(len(out)))
                    prev = -1
                    for i in sorted(keep):
                        if i - prev > 1:
                            print("          ...")
                        print(f"        {'APP ' if out[i][0] else '    '}{out[i][1][:170]}")
                        prev = i
    if entries:
        aggregate(entries)


def aggregate(entries):
    """entries: [(tag, kind, key, n_samples)] -> prints the buckets over all runs, by samples."""
    tot = collections.Counter(); runs = collections.defaultdict(set)
    for tag, cls, key, n in entries:
        tot[(cls, key)] += n; runs[(cls, key)].add(tag)
    allsamples = sum(tot.values()) or 1
    print("\n== all samples of all runs in this directory, by what was on the stack (50 ms each; the first interesting caller of the leaf when no app frame is there)")
    for (cls, key), n in tot.most_common(14):
        print(f"  {n:>4d} samples (~{n * 50:>5d} ms, {100 * n // allsamples:>2d}%) in {len(runs[(cls, key)])} of {len(set(t for t, *_ in entries))} launches: [{cls}] {key[:150]}")


def selftest(args):
    """Resolve a made-up Release frame list through the same code path: a real function address from the dSYM, slid by an arbitrary base."""
    dwarf = args[args.index("--dsym") + 1]
    nm = subprocess.run(["nm", "-arch", "arm64", dwarf], capture_output=True, text=True).stdout.splitlines()
    cand = [l.split() for l in nm if " t " in l and "SavedPlacesMap" in l]
    if not cand:
        cand = [l.split() for l in nm if " t " in l][5000:5001]
    static = int(cand[0][0], 16)
    base = 0x104000000
    slid = static - 0x100000000 + base
    got = atos(dwarf, base, [slid])
    ok = bool(got.get(slid)) and "Iter" not in got[slid][0][:0] and "(" in got[slid][0]
    print(f"selftest: static 0x{static:x} slid to 0x{slid:x} with base 0x{base:x} -> {got.get(slid)}")
    print("symbolicate_stalls selftest: " + ("PASS" if ok else "FAIL"))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
