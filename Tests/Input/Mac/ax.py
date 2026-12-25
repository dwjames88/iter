"""A tiny Accessibility driver (ctypes, standard library only) for ONE process, named by pid. Reads the AX tree, presses, sets values,
posts key events to that pid. Nothing here touches another process: every call is made on an element created from the given pid.

ORIGIN: copied on 24 Dec 2026 from ~/Developer/claude/iter-trip-costs/tcsm/ax.py, the trip-costs builder's scratch driver for its Trip Settings reproduction
(the folder is that worker's scratch and not a dependency of this repository). Changes here: `key` takes modifier flags; `type_text` is one real key
event pair per character (US-layout key codes, Shift for capitals and shifted punctuation) and RAISES on a character it has no key for, instead of posting an
event whose character it overrode (the first sender's fault: the field received the override, not the key); `type_into` types and then reads the field back.
What the route does NOT prove: a pointer click (AXPress is not a mouse event), dragging, and on-screen hit-testing (the render copy's window is below the
desktop). It needs the screen unlocked, and activating the app takes keyboard focus from whoever is at the Mac.
"""
import ctypes, time, sys, os, json
AS = ctypes.CDLL("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
CF = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
CG = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
V = ctypes.c_void_p
AS.AXUIElementCreateApplication.restype = V; AS.AXUIElementCreateApplication.argtypes = [ctypes.c_int]
AS.AXUIElementCopyAttributeValue.restype = ctypes.c_int; AS.AXUIElementCopyAttributeValue.argtypes = [V, V, ctypes.POINTER(V)]
AS.AXUIElementCopyAttributeNames.restype = ctypes.c_int; AS.AXUIElementCopyAttributeNames.argtypes = [V, ctypes.POINTER(V)]
AS.AXUIElementCopyActionNames.restype = ctypes.c_int; AS.AXUIElementCopyActionNames.argtypes = [V, ctypes.POINTER(V)]
AS.AXUIElementPerformAction.restype = ctypes.c_int; AS.AXUIElementPerformAction.argtypes = [V, V]
AS.AXUIElementSetAttributeValue.restype = ctypes.c_int; AS.AXUIElementSetAttributeValue.argtypes = [V, V, V]
AS.AXUIElementSetMessagingTimeout.restype = ctypes.c_int; AS.AXUIElementSetMessagingTimeout.argtypes = [V, ctypes.c_float]
AS.AXUIElementGetTypeID.restype = ctypes.c_ulong
AS.AXValueGetType.restype = ctypes.c_int; AS.AXValueGetType.argtypes = [V]
AS.AXValueGetValue.restype = ctypes.c_bool; AS.AXValueGetValue.argtypes = [V, ctypes.c_int, V]
AS.AXValueGetTypeID.restype = ctypes.c_ulong
CF.CFStringCreateWithCString.restype = V; CF.CFStringCreateWithCString.argtypes = [V, ctypes.c_char_p, ctypes.c_uint32]
CF.CFStringGetCString.restype = ctypes.c_bool; CF.CFStringGetCString.argtypes = [V, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
CF.CFStringGetLength.restype = ctypes.c_long; CF.CFStringGetLength.argtypes = [V]
CF.CFGetTypeID.restype = ctypes.c_ulong; CF.CFGetTypeID.argtypes = [V]
CF.CFArrayGetCount.restype = ctypes.c_long; CF.CFArrayGetCount.argtypes = [V]
CF.CFArrayGetValueAtIndex.restype = V; CF.CFArrayGetValueAtIndex.argtypes = [V, ctypes.c_long]
CF.CFBooleanGetValue.restype = ctypes.c_bool; CF.CFBooleanGetValue.argtypes = [V]
CF.CFNumberGetValue.restype = ctypes.c_bool; CF.CFNumberGetValue.argtypes = [V, ctypes.c_int, V]
CF.CFRelease.argtypes = [V]; CF.CFRetain.restype = V; CF.CFRetain.argtypes = [V]
for name in ("CFStringGetTypeID", "CFArrayGetTypeID", "CFNumberGetTypeID", "CFBooleanGetTypeID"):
    getattr(CF, name).restype = ctypes.c_ulong
TRUE = V.in_dll(CF, "kCFBooleanTrue"); FALSE = V.in_dll(CF, "kCFBooleanFalse")
UTF8 = 0x08000100
T_STR, T_ARR, T_NUM, T_BOOL, T_AX, T_AXV = (CF.CFStringGetTypeID(), CF.CFArrayGetTypeID(), CF.CFNumberGetTypeID(), CF.CFBooleanGetTypeID(),
                                            AS.AXUIElementGetTypeID(), AS.AXValueGetTypeID())

def cfs(text):
    return CF.CFStringCreateWithCString(None, text.encode(), UTF8)

class Point(ctypes.Structure): _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]
class Size(ctypes.Structure): _fields_ = [("w", ctypes.c_double), ("h", ctypes.c_double)]

def to_py(ref):
    if not ref: return None
    t = CF.CFGetTypeID(ref)
    if t == T_STR:
        buf = ctypes.create_string_buffer(CF.CFStringGetLength(ref) * 4 + 8)
        return buf.value.decode("utf8", "replace") if CF.CFStringGetCString(ref, buf, len(buf), UTF8) else None
    if t == T_BOOL: return CF.CFBooleanGetValue(ref)
    if t == T_NUM:
        d = ctypes.c_double(); CF.CFNumberGetValue(ref, 13, ctypes.byref(d)); return d.value
    if t == T_ARR: return [CF.CFRetain(CF.CFArrayGetValueAtIndex(ref, i)) for i in range(CF.CFArrayGetCount(ref))]
    if t == T_AXV:
        kind = AS.AXValueGetType(ref)
        if kind == 1: p = Point(); AS.AXValueGetValue(ref, 1, ctypes.byref(p)); return (p.x, p.y)
        if kind == 2: s = Size(); AS.AXValueGetValue(ref, 2, ctypes.byref(s)); return (s.w, s.h)
        return None
    return ("ref", ref)

def attr(el, name):
    out = V(); k = cfs(name)
    err = AS.AXUIElementCopyAttributeValue(el, k, ctypes.byref(out)); CF.CFRelease(k)
    return to_py(out.value) if err == 0 and out.value else None

def names(el, fn):
    out = V()
    if fn(el, ctypes.byref(out)) != 0 or not out.value: return []
    return [to_py(CF.CFArrayGetValueAtIndex(out.value, i)) for i in range(CF.CFArrayGetCount(out.value))]

def attrs(el): return names(el, AS.AXUIElementCopyAttributeNames)
def actions(el): return names(el, AS.AXUIElementCopyActionNames)

def children(el):
    kids = attr(el, "AXChildren")
    return kids if isinstance(kids, list) else []

def press(el, action="AXPress"):
    a = cfs(action); r = AS.AXUIElementPerformAction(el, a); CF.CFRelease(a); return r

def set_attr(el, name, value):
    k = cfs(name)
    v = TRUE if value is True else FALSE if value is False else cfs(value)
    r = AS.AXUIElementSetAttributeValue(el, k, v); CF.CFRelease(k); return r

class Node:
    def __init__(self, el, depth, path): self.el, self.depth, self.path = el, depth, path
    def get(self, name): return attr(self.el, name)
    @property
    def role(self): return self.get("AXRole")
    @property
    def title(self): return self.get("AXTitle")
    @property
    def desc(self): return self.get("AXDescription")
    @property
    def ident(self): return self.get("AXIdentifier")
    @property
    def value(self): return self.get("AXValue")
    @property
    def enabled(self): return self.get("AXEnabled")
    @property
    def focused(self): return self.get("AXFocused")
    def label(self):
        return " ".join(str(x) for x in (self.role, self.get("AXSubrole"), repr(self.title) if self.title else None, f"desc={self.desc!r}" if self.desc else None,
                        f"id={self.ident}" if self.ident else None, f"value={self.value!r}" if self.value not in (None, "") else None,
                        "DISABLED" if self.enabled is False else None, "FOCUSED" if self.focused else None) if x)

def walk(root, max_depth=14, limit=1500):
    out, stack, n = [], [(root, 0, "")], 0
    while stack and n < limit:
        el, d, path = stack.pop()
        node = Node(el, d, path); out.append(node); n += 1
        if d < max_depth:
            for i, kid in reversed(list(enumerate(children(el)))): stack.append((kid, d + 1, f"{path}/{i}"))
    return out

def dump(root, max_depth=14, only=None):
    lines = []
    for n in walk(root, max_depth):
        if only and not only(n): continue
        lines.append("  " * n.depth + n.label() + f"  [{', '.join(a for a in actions(n.el) if a != 'AXShowMenu')}]")
    return "\n".join(lines)

def find(root, pred, max_depth=14):
    return [n for n in walk(root, max_depth) if pred(n)]

# ---- keys, to one pid only
CG.CGEventCreateKeyboardEvent.restype = V; CG.CGEventCreateKeyboardEvent.argtypes = [V, ctypes.c_uint16, ctypes.c_bool]
CG.CGEventPostToPid.argtypes = [ctypes.c_int, V]
CG.CGEventSetFlags.argtypes = [V, ctypes.c_uint64]
SHIFT = 0x00020000   # kCGEventFlagMaskShift
COMMAND = 0x00100000  # kCGEventFlagMaskCommand
KEY = {"escape": 53, "return": 36, "tab": 48, "delete": 51, "space": 49, "down": 125, "up": 126, "left": 123, "right": 124}

def key(pid, name, flags=0):
    """One key (by name in KEY, or a single character in KEYS) pressed and released, with modifier `flags`."""
    code = KEY.get(name)
    if code is None:
        code, shifted = KEYS[name]; flags |= SHIFT if shifted else 0
    for down in (True, False):
        ev = CG.CGEventCreateKeyboardEvent(None, code, down)
        if flags: CG.CGEventSetFlags(ev, flags)
        CG.CGEventPostToPid(pid, ev); CF.CFRelease(ev)
        time.sleep(0.03)

# US-layout key codes: character -> (code, needs Shift).
_ROWS = {"a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
         "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33,
         "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, " ": 49, "`": 50}
_SHIFTED = {"!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0", "_": "-", "+": "=", "{": "[", "}": "]",
            "|": "\\", ":": ";", '"': "'", "<": ",", ">": ".", "?": "/", "~": "`"}
KEYS = {c: (code, False) for c, code in _ROWS.items()}
KEYS.update({c.upper(): (code, True) for c, code in _ROWS.items() if c.isalpha()})
KEYS.update({s: (_ROWS[base], True) for s, base in _SHIFTED.items()})

def type_text(pid, text, gap=0.05):
    """Each character as its own key press and release. Raises ValueError for a character with no key (never posts a substitute)."""
    missing = sorted({c for c in text if c not in KEYS})
    if missing: raise ValueError(f"no key code for {missing!r}")
    for ch in text:
        key(pid, ch)
        time.sleep(gap)

def type_into(pid, field_node_getter, text, settle=0.4):
    """Types `text` and reads the field's AXValue back; returns (ok, value). `field_node_getter` is called again after typing (the tree may have changed)."""
    type_text(pid, text)
    time.sleep(settle)
    node = field_node_getter()
    value = node.value if node else None
    return (value is not None and str(value).endswith(text)), value

def app(pid):
    el = AS.AXUIElementCreateApplication(pid); AS.AXUIElementSetMessagingTimeout(el, 3.0); return el
