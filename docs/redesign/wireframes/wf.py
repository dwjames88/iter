"""Wireframe drawing kit for the Iter redesign.

Greyscale structure-and-density wireframes at exact point sizes. No attempt to draw glass.
Used by generate.py. Standard library only.
"""
from xml.sax.saxutils import escape

SANS = "-apple-system, 'SF Pro Text', 'Helvetica Neue', sans-serif"
SERIF = "'New York', 'Iowan Old Style', Georgia, serif"

# Greys. Darker ramp steps stand in for a higher score.
INK = "#111111"
SEC = "#5c5c5c"
TER = "#8e8e8e"
LINE = "#c9c9c9"
HAIR = "#dddddd"
FILL = "#ededed"      # fills that sit on a panel (buttons, fields, modules)
PANEL = "#fafafa"     # sheet, sidebar, inspector, card
MAP = "#e3e3e3"
MAP2 = "#d6d6d6"
MAP3 = "#cfcfcf"
WHITE = "#ffffff"
ACCENT = "#2b2b2b"    # stands in for the one accent fill


def ramp(score):
    """Grey that stands in for the light ramp: higher score is darker."""
    if score is None:
        return WHITE
    v = int(250 - (score / 100.0) * 150)
    return "#%02x%02x%02x" % (v, v, v)


class Svg:
    def __init__(self, w, h, title):
        self.w, self.h, self.title = w, h, title
        self.out = []
        self.defs = []
        self._clip = 0

    # --- primitives -------------------------------------------------------
    def add(self, s):
        self.out.append(s)

    def rect(self, x, y, w, h, fill=FILL, r=0, stroke=None, sw=1, dash=None, op=None):
        a = f'<rect x="{x:g}" y="{y:g}" width="{w:g}" height="{h:g}" rx="{r:g}" fill="{fill}"'
        if stroke:
            a += f' stroke="{stroke}" stroke-width="{sw:g}"'
        if dash:
            a += f' stroke-dasharray="{dash}"'
        if op is not None:
            a += f' opacity="{op:g}"'
        self.add(a + "/>")

    def toprect(self, x, y, w, h, r, fill=PANEL, stroke=LINE):
        """Rectangle with only the top corners rounded (a sheet at the large detent)."""
        d = (f"M{x:g},{y + h:g} L{x:g},{y + r:g} Q{x:g},{y:g} {x + r:g},{y:g} "
             f"L{x + w - r:g},{y:g} Q{x + w:g},{y:g} {x + w:g},{y + r:g} L{x + w:g},{y + h:g} Z")
        self.add(f'<path d="{d}" fill="{fill}" stroke="{stroke}" stroke-width="1"/>')

    def circle(self, cx, cy, r, fill=FILL, stroke=None, sw=1, dash=None):
        a = f'<circle cx="{cx:g}" cy="{cy:g}" r="{r:g}" fill="{fill}"'
        if stroke:
            a += f' stroke="{stroke}" stroke-width="{sw:g}"'
        if dash:
            a += f' stroke-dasharray="{dash}"'
        self.add(a + "/>")

    def line(self, x1, y1, x2, y2, stroke=LINE, sw=1, dash=None, cap="butt"):
        a = (f'<line x1="{x1:g}" y1="{y1:g}" x2="{x2:g}" y2="{y2:g}" stroke="{stroke}" '
             f'stroke-width="{sw:g}" stroke-linecap="{cap}"')
        if dash:
            a += f' stroke-dasharray="{dash}"'
        self.add(a + "/>")

    def path(self, d, stroke=INK, sw=1.5, fill="none", dash=None, cap="round", op=None):
        a = (f'<path d="{d}" fill="{fill}" stroke="{stroke}" stroke-width="{sw:g}" '
             f'stroke-linecap="{cap}" stroke-linejoin="round"')
        if dash:
            a += f' stroke-dasharray="{dash}"'
        if op is not None:
            a += f' opacity="{op:g}"'
        self.add(a + "/>")

    def text(self, x, y, s, size=13, weight=400, fill=INK, anchor="start", serif=False, tab=True, op=None):
        fam = SERIF if serif else SANS
        st = "font-variant-numeric: tabular-nums;" if tab else ""
        a = (f'<text x="{x:g}" y="{y:g}" font-family="{fam}" font-size="{size:g}" font-weight="{weight}" '
             f'fill="{fill}" text-anchor="{anchor}" style="{st}"')
        if op is not None:
            a += f' opacity="{op:g}"'
        self.add(a + f">{escape(s)}</text>")

    def rich(self, x, y, parts, size=13, fill=INK):
        """Text with bold runs: parts is [(string, weight)]."""
        spans = "".join(f'<tspan font-weight="{w}">{escape(s)}</tspan>' for s, w in parts)
        self.add(f'<text x="{x:g}" y="{y:g}" font-family="{SANS}" font-size="{size:g}" fill="{fill}" '
                 f'xml:space="preserve">{spans}</text>')

    def clip_begin(self, x, y, w, h, r=0):
        self._clip += 1
        cid = f"c{self._clip}"
        self.defs.append(f'<clipPath id="{cid}"><rect x="{x:g}" y="{y:g}" width="{w:g}" height="{h:g}" rx="{r:g}"/></clipPath>')
        self.add(f'<g clip-path="url(#{cid})">')

    def clip_end(self):
        self.add("</g>")

    def render(self):
        head = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{self.h}" '
                f'viewBox="0 0 {self.w} {self.h}">\n<title>{escape(self.title)}</title>\n')
        defs = "<defs>" + "".join(self.defs) + "</defs>\n" if self.defs else ""
        return head + defs + "\n".join(self.out) + "\n</svg>\n"

    # --- icons (stand-ins for SF Symbols; each is drawn in a box of side s centred on cx, cy) ---
    def icon(self, name, cx, cy, s=16, c=INK):
        h = s / 2.0
        sw = max(1.2, s / 11.0)
        P = lambda d, **k: self.path(d, stroke=c, sw=sw, **k)
        if name in ("sunrise", "sunset"):
            base = cy + h * 0.45
            P(f"M{cx - h},{base} L{cx + h},{base}")
            P(f"M{cx - h * 0.5},{base} A{h * 0.5},{h * 0.5} 0 0 1 {cx + h * 0.5},{base}")
            t = cy - h * 0.9
            if name == "sunrise":
                P(f"M{cx},{t + h * 0.55} L{cx},{t} M{cx - h * 0.25},{t + h * 0.25} L{cx},{t} L{cx + h * 0.25},{t + h * 0.25}")
            else:
                P(f"M{cx},{t} L{cx},{t + h * 0.55} M{cx - h * 0.25},{t + h * 0.3} L{cx},{t + h * 0.55} L{cx + h * 0.25},{t + h * 0.3}")
        elif name == "moon":
            self.add(f'<path d="M{cx + h * 0.35},{cy - h * 0.8} A{h * 0.85},{h * 0.85} 0 1 0 {cx + h * 0.8},{cy + h * 0.35} '
                     f'A{h * 0.65},{h * 0.65} 0 0 1 {cx + h * 0.35},{cy - h * 0.8} Z" fill="{c}"/>')
        elif name == "bluehour":
            base = cy + h * 0.2
            P(f"M{cx - h * 0.5},{base} A{h * 0.5},{h * 0.5} 0 0 1 {cx + h * 0.5},{base}")
            P(f"M{cx - h},{base} L{cx + h},{base} M{cx - h * 0.7},{base + h * 0.4} L{cx + h * 0.7},{base + h * 0.4} "
              f"M{cx - h * 0.4},{base + h * 0.8} L{cx + h * 0.4},{base + h * 0.8}")
        elif name == "search":
            r = h * 0.55
            self.circle(cx - h * 0.15, cy - h * 0.15, r, fill="none", stroke=c, sw=sw)
            P(f"M{cx + h * 0.28},{cy + h * 0.28} L{cx + h * 0.8},{cy + h * 0.8}")
        elif name == "close":
            P(f"M{cx - h * 0.55},{cy - h * 0.55} L{cx + h * 0.55},{cy + h * 0.55} M{cx + h * 0.55},{cy - h * 0.55} L{cx - h * 0.55},{cy + h * 0.55}")
        elif name == "plus":
            P(f"M{cx - h * 0.7},{cy} L{cx + h * 0.7},{cy} M{cx},{cy - h * 0.7} L{cx},{cy + h * 0.7}")
        elif name == "binoculars":
            self.circle(cx - h * 0.42, cy + h * 0.25, h * 0.38, fill="none", stroke=c, sw=sw)
            self.circle(cx + h * 0.42, cy + h * 0.25, h * 0.38, fill="none", stroke=c, sw=sw)
            P(f"M{cx - h * 0.6},{cy - h * 0.1} L{cx - h * 0.35},{cy - h * 0.8} M{cx + h * 0.6},{cy - h * 0.1} L{cx + h * 0.35},{cy - h * 0.8} M{cx - h * 0.1},{cy + h * 0.1} L{cx + h * 0.1},{cy + h * 0.1}")
        elif name == "arch":
            P(f"M{cx - h * 0.8},{cy + h * 0.7} L{cx - h * 0.8},{cy} A{h * 0.8},{h * 0.8} 0 0 1 {cx + h * 0.8},{cy} L{cx + h * 0.8},{cy + h * 0.7} "
              f"M{cx - h * 0.35},{cy + h * 0.7} L{cx - h * 0.35},{cy + h * 0.1} A{h * 0.35},{h * 0.35} 0 0 1 {cx + h * 0.35},{cy + h * 0.1} L{cx + h * 0.35},{cy + h * 0.7}")
        elif name == "waves":
            for dy in (-0.4, 0.1, 0.6):
                P(f"M{cx - h * 0.8},{cy + h * dy} Q{cx - h * 0.4},{cy + h * (dy - 0.35)} {cx},{cy + h * dy} T{cx + h * 0.8},{cy + h * dy}")
        elif name == "drop":
            P(f"M{cx},{cy - h * 0.85} C{cx + h * 0.9},{cy + h * 0.1} {cx + h * 0.55},{cy + h * 0.85} {cx},{cy + h * 0.85} C{cx - h * 0.55},{cy + h * 0.85} {cx - h * 0.9},{cy + h * 0.1} {cx},{cy - h * 0.85} Z")
        elif name == "mountain":
            P(f"M{cx - h * 0.9},{cy + h * 0.65} L{cx - h * 0.3},{cy - h * 0.45} L{cx + h * 0.05},{cy + h * 0.15} L{cx + h * 0.35},{cy - h * 0.2} L{cx + h * 0.9},{cy + h * 0.65}")
        elif name == "umbrella":
            P(f"M{cx - h * 0.8},{cy} A{h * 0.8},{h * 0.8} 0 0 1 {cx + h * 0.8},{cy} Z M{cx},{cy} L{cx},{cy + h * 0.8}")
        elif name == "butte":
            P(f"M{cx - h * 0.9},{cy + h * 0.65} L{cx - h * 0.55},{cy + h * 0.65} L{cx - h * 0.4},{cy - h * 0.5} L{cx + h * 0.4},{cy - h * 0.5} L{cx + h * 0.55},{cy + h * 0.65} L{cx + h * 0.9},{cy + h * 0.65}")
        elif name == "flask":
            P(f"M{cx - h * 0.3},{cy - h * 0.8} L{cx + h * 0.3},{cy - h * 0.8} M{cx - h * 0.2},{cy - h * 0.8} L{cx - h * 0.2},{cy - h * 0.15} L{cx - h * 0.7},{cy + h * 0.8} L{cx + h * 0.7},{cy + h * 0.8} L{cx + h * 0.2},{cy - h * 0.15} L{cx + h * 0.2},{cy - h * 0.8}")
        elif name == "shield":
            P(f"M{cx},{cy - h * 0.85} L{cx + h * 0.7},{cy - h * 0.55} L{cx + h * 0.7},{cy + h * 0.1} Q{cx + h * 0.6},{cy + h * 0.65} {cx},{cy + h * 0.9} Q{cx - h * 0.6},{cy + h * 0.65} {cx - h * 0.7},{cy + h * 0.1} L{cx - h * 0.7},{cy - h * 0.55} Z")
            P(f"M{cx},{cy - h * 0.85} L{cx},{cy + h * 0.9}")
        elif name == "octagon":
            import math as _m
            pts = [(cx + h * 0.85 * _m.cos(_m.radians(22.5 + 45 * i)), cy + h * 0.85 * _m.sin(_m.radians(22.5 + 45 * i))) for i in range(8)]
            P("M" + " L".join(f"{px:g},{py:g}" for px, py in pts) + " Z")
            P(f"M{cx - h * 0.3},{cy - h * 0.3} L{cx + h * 0.3},{cy + h * 0.3} M{cx + h * 0.3},{cy - h * 0.3} L{cx - h * 0.3},{cy + h * 0.3}")
        elif name == "chevrondir":
            self.add(f'<path d="M{cx - h * 0.5},{cy - h * 0.6} L{cx + h * 0.6},{cy} L{cx - h * 0.5},{cy + h * 0.6} Z" fill="{c}"/>')
        elif name == "minus":
            P(f"M{cx - h * 0.7},{cy} L{cx + h * 0.7},{cy}")
        elif name == "back":
            P(f"M{cx + h * 0.3},{cy - h * 0.7} L{cx - h * 0.4},{cy} L{cx + h * 0.3},{cy + h * 0.7}")
        elif name == "chevron":
            P(f"M{cx - h * 0.3},{cy - h * 0.6} L{cx + h * 0.3},{cy} L{cx - h * 0.3},{cy + h * 0.6}")
        elif name == "down":
            P(f"M{cx - h * 0.6},{cy - h * 0.3} L{cx},{cy + h * 0.3} L{cx + h * 0.6},{cy - h * 0.3}")
        elif name == "ellipsis":
            for dx in (-h * 0.6, 0, h * 0.6):
                self.circle(cx + dx, cy, s / 11.0, fill=c)
        elif name == "bookmark":
            P(f"M{cx - h * 0.5},{cy - h * 0.8} L{cx + h * 0.5},{cy - h * 0.8} L{cx + h * 0.5},{cy + h * 0.8} L{cx},{cy + h * 0.35} L{cx - h * 0.5},{cy + h * 0.8} Z")
        elif name == "share":
            P(f"M{cx - h * 0.6},{cy - h * 0.1} L{cx - h * 0.6},{cy + h * 0.8} L{cx + h * 0.6},{cy + h * 0.8} L{cx + h * 0.6},{cy - h * 0.1}")
            P(f"M{cx},{cy + h * 0.3} L{cx},{cy - h * 0.9} M{cx - h * 0.35},{cy - h * 0.55} L{cx},{cy - h * 0.9} L{cx + h * 0.35},{cy - h * 0.55}")
        elif name == "location":
            self.add(f'<path d="M{cx + h * 0.8},{cy - h * 0.8} L{cx - h * 0.8},{cy - h * 0.05} L{cx - h * 0.05},{cy + h * 0.05} L{cx + h * 0.05},{cy + h * 0.8} Z" '
                     f'fill="none" stroke="{c}" stroke-width="{sw:g}" stroke-linejoin="round"/>')
        elif name == "navigate":
            self.add(f'<path d="M{cx + h * 0.8},{cy - h * 0.8} L{cx - h * 0.8},{cy - h * 0.05} L{cx - h * 0.05},{cy + h * 0.05} L{cx + h * 0.05},{cy + h * 0.8} Z" fill="{c}"/>')
        elif name == "map":
            P(f"M{cx - h * 0.8},{cy - h * 0.55} L{cx - h * 0.28},{cy - h * 0.8} L{cx + h * 0.28},{cy - h * 0.55} L{cx + h * 0.8},{cy - h * 0.8} "
              f"L{cx + h * 0.8},{cy + h * 0.55} L{cx + h * 0.28},{cy + h * 0.8} L{cx - h * 0.28},{cy + h * 0.55} L{cx - h * 0.8},{cy + h * 0.8} Z "
              f"M{cx - h * 0.28},{cy - h * 0.8} L{cx - h * 0.28},{cy + h * 0.55} M{cx + h * 0.28},{cy - h * 0.55} L{cx + h * 0.28},{cy + h * 0.8}")
        elif name == "3d":
            self.text(cx, cy + s * 0.2, "3D", size=s * 0.62, weight=600, fill=c, anchor="middle")
        elif name == "car":
            P(f"M{cx - h * 0.8},{cy + h * 0.35} L{cx - h * 0.8},{cy} L{cx - h * 0.5},{cy - h * 0.5} L{cx + h * 0.5},{cy - h * 0.5} L{cx + h * 0.8},{cy} L{cx + h * 0.8},{cy + h * 0.35} Z")
            self.circle(cx - h * 0.45, cy + h * 0.45, s / 10.0, fill=c)
            self.circle(cx + h * 0.45, cy + h * 0.45, s / 10.0, fill=c)
        elif name == "walk":
            self.circle(cx, cy - h * 0.7, s / 9.0, fill=c)
            P(f"M{cx},{cy - h * 0.4} L{cx},{cy + h * 0.15} L{cx - h * 0.4},{cy + h * 0.85} M{cx},{cy + h * 0.15} L{cx + h * 0.4},{cy + h * 0.85} "
              f"M{cx - h * 0.45},{cy - h * 0.1} L{cx + h * 0.45},{cy - h * 0.1}")
        elif name == "tripod":
            self.rect(cx - h * 0.4, cy - h * 0.85, h * 0.8, h * 0.5, fill="none", r=1, stroke=c, sw=sw)
            P(f"M{cx},{cy - h * 0.35} L{cx},{cy + h * 0.2} M{cx},{cy - h * 0.1} L{cx - h * 0.6},{cy + h * 0.85} M{cx},{cy - h * 0.1} L{cx + h * 0.6},{cy + h * 0.85}")
        elif name == "check":
            self.circle(cx, cy, h * 0.85, fill="none", stroke=c, sw=sw)
            P(f"M{cx - h * 0.4},{cy} L{cx - h * 0.1},{cy + h * 0.32} L{cx + h * 0.42},{cy - h * 0.32}")
        elif name == "warn":
            P(f"M{cx},{cy - h * 0.8} L{cx + h * 0.85},{cy + h * 0.7} L{cx - h * 0.85},{cy + h * 0.7} Z")
            P(f"M{cx},{cy - h * 0.3} L{cx},{cy + h * 0.2}")
            self.circle(cx, cy + h * 0.45, s / 16.0, fill=c)
        elif name == "clock":
            self.circle(cx, cy, h * 0.85, fill="none", stroke=c, sw=sw)
            P(f"M{cx},{cy - h * 0.45} L{cx},{cy} L{cx + h * 0.35},{cy + h * 0.2}")
        elif name == "pin":
            self.circle(cx, cy - h * 0.3, h * 0.42, fill="none", stroke=c, sw=sw)
            P(f"M{cx},{cy + h * 0.12} L{cx},{cy + h * 0.85}")
        elif name == "bed":
            P(f"M{cx - h * 0.8},{cy - h * 0.5} L{cx - h * 0.8},{cy + h * 0.6} M{cx - h * 0.8},{cy + h * 0.2} L{cx + h * 0.8},{cy + h * 0.2} "
              f"L{cx + h * 0.8},{cy + h * 0.6} M{cx - h * 0.4},{cy + h * 0.2} L{cx - h * 0.4},{cy - h * 0.15} L{cx + h * 0.8},{cy - h * 0.15} L{cx + h * 0.8},{cy + h * 0.2}")
        elif name == "sidebar":
            self.rect(cx - h * 0.85, cy - h * 0.65, s * 0.85, s * 0.65, fill="none", r=2.5, stroke=c, sw=sw)
            P(f"M{cx - h * 0.3},{cy - h * 0.65} L{cx - h * 0.3},{cy + h * 0.65}")
        elif name == "inspector":
            self.rect(cx - h * 0.85, cy - h * 0.65, s * 0.85, s * 0.65, fill="none", r=2.5, stroke=c, sw=sw)
            P(f"M{cx + h * 0.3},{cy - h * 0.65} L{cx + h * 0.3},{cy + h * 0.65}")
        elif name == "trip":
            self.circle(cx - h * 0.5, cy + h * 0.55, s / 9.0, fill="none", stroke=c, sw=sw)
            self.circle(cx + h * 0.5, cy - h * 0.55, s / 9.0, fill="none", stroke=c, sw=sw)
            P(f"M{cx - h * 0.3},{cy + h * 0.5} C{cx + h * 0.6},{cy + h * 0.4} {cx - h * 0.6},{cy - h * 0.4} {cx + h * 0.3},{cy - h * 0.5}")
        elif name == "folder":
            P(f"M{cx - h * 0.8},{cy - h * 0.5} L{cx - h * 0.2},{cy - h * 0.5} L{cx},{cy - h * 0.25} L{cx + h * 0.8},{cy - h * 0.25} L{cx + h * 0.8},{cy + h * 0.6} L{cx - h * 0.8},{cy + h * 0.6} Z")
        elif name == "sparkle":
            P(f"M{cx},{cy - h * 0.8} L{cx + h * 0.2},{cy - h * 0.2} L{cx + h * 0.8},{cy} L{cx + h * 0.2},{cy + h * 0.2} L{cx},{cy + h * 0.8} "
              f"L{cx - h * 0.2},{cy + h * 0.2} L{cx - h * 0.8},{cy} L{cx - h * 0.2},{cy - h * 0.2} Z")
        elif name == "layers":
            P(f"M{cx},{cy - h * 0.7} L{cx + h * 0.8},{cy - h * 0.25} L{cx},{cy + h * 0.2} L{cx - h * 0.8},{cy - h * 0.25} Z")
            P(f"M{cx - h * 0.8},{cy + h * 0.25} L{cx},{cy + h * 0.7} L{cx + h * 0.8},{cy + h * 0.25}")
        elif name == "compass":
            self.circle(cx, cy, h * 0.85, fill="none", stroke=c, sw=sw)
            self.add(f'<path d="M{cx},{cy - h * 0.55} L{cx + h * 0.2},{cy} L{cx - h * 0.2},{cy} Z" fill="{c}"/>')
        elif name == "info":
            self.circle(cx, cy, h * 0.85, fill="none", stroke=c, sw=sw)
            P(f"M{cx},{cy - h * 0.1} L{cx},{cy + h * 0.45}")
            self.circle(cx, cy - h * 0.42, s / 16.0, fill=c)
        elif name == "flag":
            P(f"M{cx - h * 0.5},{cy + h * 0.85} L{cx - h * 0.5},{cy - h * 0.8} L{cx + h * 0.6},{cy - h * 0.8} L{cx + h * 0.6},{cy - h * 0.1} L{cx - h * 0.5},{cy - h * 0.1}")
        elif name == "bars":
            for i, hh in enumerate((0.4, 0.8, 1.2)):
                self.rect(cx - h * 0.7 + i * h * 0.55, cy + h * 0.6 - h * hh, h * 0.35, h * hh, fill=c)
        elif name == "mic":
            self.rect(cx - h * 0.25, cy - h * 0.8, h * 0.5, h * 0.95, fill="none", r=h * 0.25, stroke=c, sw=sw)
            P(f"M{cx - h * 0.55},{cy - h * 0.05} A{h * 0.55},{h * 0.55} 0 0 0 {cx + h * 0.55},{cy - h * 0.05} M{cx},{cy + h * 0.5} L{cx},{cy + h * 0.85}")
        elif name == "fuel":           # fuelpump
            self.rect(cx - h * 0.75, cy - h * 0.8, h * 0.95, h * 1.6, fill="none", r=h * 0.15, stroke=c, sw=sw)
            self.rect(cx - h * 0.55, cy - h * 0.55, h * 0.55, h * 0.45, fill=c)
            P(f"M{cx + h * 0.2},{cy - h * 0.2} L{cx + h * 0.55},{cy - h * 0.2} L{cx + h * 0.55},{cy + h * 0.45} "
              f"A{h * 0.15},{h * 0.15} 0 0 0 {cx + h * 0.85},{cy + h * 0.45} L{cx + h * 0.85},{cy - h * 0.35} L{cx + h * 0.6},{cy - h * 0.65}")
        elif name == "fork":           # fork.knife
            P(f"M{cx - h * 0.45},{cy - h * 0.85} L{cx - h * 0.45},{cy + h * 0.85} M{cx - h * 0.75},{cy - h * 0.85} L{cx - h * 0.75},{cy - h * 0.25} "
              f"A{h * 0.3},{h * 0.3} 0 0 0 {cx - h * 0.15},{cy - h * 0.25} L{cx - h * 0.15},{cy - h * 0.85}")
            P(f"M{cx + h * 0.5},{cy + h * 0.85} L{cx + h * 0.5},{cy - h * 0.85} A{h * 0.45},{h * 0.9} 0 0 1 {cx + h * 0.5},{cy + h * 0.1}")
        elif name == "ticket":
            P(f"M{cx - h * 0.9},{cy - h * 0.55} L{cx + h * 0.9},{cy - h * 0.55} L{cx + h * 0.9},{cy - h * 0.2} A{h * 0.2},{h * 0.2} 0 0 0 {cx + h * 0.9},{cy + h * 0.2} "
              f"L{cx + h * 0.9},{cy + h * 0.55} L{cx - h * 0.9},{cy + h * 0.55} L{cx - h * 0.9},{cy + h * 0.2} A{h * 0.2},{h * 0.2} 0 0 0 {cx - h * 0.9},{cy - h * 0.2} Z")
            P(f"M{cx + h * 0.3},{cy - h * 0.45} L{cx + h * 0.3},{cy + h * 0.45}", dash="1.5 1.5")
        elif name == "leaf":
            P(f"M{cx - h * 0.75},{cy + h * 0.75} C{cx - h * 0.85},{cy - h * 0.3} {cx - h * 0.1},{cy - h * 0.85} {cx + h * 0.8},{cy - h * 0.8} "
              f"C{cx + h * 0.8},{cy + h * 0.1} {cx + h * 0.2},{cy + h * 0.8} {cx - h * 0.75},{cy + h * 0.75} Z M{cx - h * 0.75},{cy + h * 0.75} L{cx + h * 0.3},{cy - h * 0.3}")
        elif name == "cup":            # cup.and.saucer
            P(f"M{cx - h * 0.7},{cy - h * 0.45} L{cx + h * 0.45},{cy - h * 0.45} L{cx + h * 0.35},{cy + h * 0.3} L{cx - h * 0.6},{cy + h * 0.3} Z "
              f"M{cx + h * 0.45},{cy - h * 0.3} A{h * 0.25},{h * 0.25} 0 0 1 {cx + h * 0.45},{cy + h * 0.15} M{cx - h * 0.95},{cy + h * 0.6} L{cx + h * 0.75},{cy + h * 0.6}")
        elif name == "camera":
            self.rect(cx - h * 0.9, cy - h * 0.45, h * 1.8, h * 1.2, fill="none", r=h * 0.2, stroke=c, sw=sw)
            self.circle(cx, cy + h * 0.15, h * 0.38, fill="none", stroke=c, sw=sw)
            P(f"M{cx - h * 0.35},{cy - h * 0.45} L{cx - h * 0.2},{cy - h * 0.7} L{cx + h * 0.2},{cy - h * 0.7} L{cx + h * 0.35},{cy - h * 0.45}")
        elif name == "sliders":        # slider.horizontal.3
            for i, (yy, kx) in enumerate(((-0.55, 0.35), (0.0, -0.3), (0.55, 0.15))):
                P(f"M{cx - h * 0.85},{cy + h * yy} L{cx + h * 0.85},{cy + h * yy}")
                self.circle(cx + h * kx, cy + h * yy, h * 0.2, fill="#ffffff", stroke=c, sw=sw)
        elif name == "waypoint":       # smallcircle.filled.circle
            self.circle(cx, cy, h * 0.75, fill="none", stroke=c, sw=sw)
            self.circle(cx, cy, h * 0.3, fill=c)
        elif name == "house":
            P(f"M{cx - h * 0.85},{cy - h * 0.05} L{cx},{cy - h * 0.8} L{cx + h * 0.85},{cy - h * 0.05} M{cx - h * 0.6},{cy - h * 0.25} L{cx - h * 0.6},{cy + h * 0.75} "
              f"L{cx + h * 0.6},{cy + h * 0.75} L{cx + h * 0.6},{cy - h * 0.25}")
        elif name == "gauge":          # a vehicle row's symbol
            P(f"M{cx - h * 0.85},{cy + h * 0.45} A{h * 0.85},{h * 0.85} 0 1 1 {cx + h * 0.85},{cy + h * 0.45} M{cx},{cy + h * 0.2} L{cx + h * 0.45},{cy - h * 0.35}")
        else:
            self.rect(cx - h, cy - h, s, s, fill="none", stroke=c)

    # --- shared pieces -------------------------------------------------------
    # Chip sizes (w, h, corner, symbol size, time size, score size, leading pad, trailing pad), as built by the UI kit.
    # The widths hold the widest 12-hour time ("10:40 AM") and a score column sized for "100", so scores share one right edge.
    # With a 24-hour clock the regular and large chips are 99 and 148 wide (Mac 82 and 119).
    CHIP = {
        ("compact", False): (64, 28, 9, 13, 0, 15, 9, 9),
        ("regular", False): (119, 40, 12, 13, 11, 20, 10, 11),
        ("large", False): (170, 56, 16, 18, 13, 34, 14, 13),
        ("compact", True): (56, 24, 8, 12, 0, 11, 8, 8),
        ("regular", True): (99, 34, 10, 12, 10, 15, 9, 9),
        ("large", True): (139, 44, 13, 15, 11, 26, 11, 11),
    }

    def chip(self, x, y, kind, time, score, size="regular", low=False, stale=False, mac=False):
        """Score chip, top-left at x, y. Returns (w, h). Sizes are the spec's (DESIGN.md 4.1)."""
        w, h, r, sym, ts, ss, lp, tp = self.CHIP[(size, mac)]
        f = ramp(score)
        self.rect(x, y, w, h, fill=f, r=r, stroke=INK if low else LINE, sw=1, dash="3 2" if low else None)
        tc = WHITE if (score or 0) >= 62 else INK
        label = "–" if score is None else str(score)
        if size == "compact":
            self.icon(kind, x + lp + sym / 2, y + h / 2, sym, tc)
            self.text(x + w - tp, y + h / 2 + ss * 0.35, label, size=ss, weight=700, fill=tc, anchor="end")
        else:
            tw = len(time) * ts * 0.56
            lx = x + lp + max(tw, sym) / 2
            self.icon(kind, lx, y + h * 0.32, sym, tc)
            self.text(lx, y + h - h * 0.17, time, size=ts, weight=600, fill=tc, anchor="middle")
            self.text(x + w - tp, y + h / 2 + ss * 0.35, label, size=ss, weight=700 if score is not None else 400, fill=tc, anchor="end")
        if stale:
            self.circle(x + w - 2, y + 2, 6, fill=WHITE, stroke=INK)
            self.icon("clock", x + w - 2, y + 2, 9, INK)
        return w, h

    def score_pin(self, cx, cy, kind, score, selected=False, time=None, name=None, saved=False, low=False, name_above=False):
        """Map pin for a scored place. The point is at cx, cy (tip of the tail)."""
        if selected:
            w, h = 128, 32
            x, y = cx - w / 2, cy - h - 7
            self.rect(x - 3, y - 3, w + 6, h + 6, fill=WHITE, r=13)
            self.rect(x - 1.5, y - 1.5, w + 3, h + 3, fill=INK, r=11.5)
            self.rect(x, y, w, h, fill=ramp(score), r=10)
            tc = WHITE if score >= 62 else INK
            self.icon(kind, x + 15, y + h / 2, 13, tc)
            self.text(x + 27, y + h / 2 + 4, time or "", size=11, weight=600, fill=tc)
            self.text(x + w - 10, y + h / 2 + 5.5, str(score), size=16, weight=700, fill=tc, anchor="end")
            self.add(f'<path d="M{cx - 6},{cy - 7.5} L{cx},{cy} L{cx + 6},{cy - 7.5} Z" fill="{INK}"/>')
            if name:
                ny = (y - 9) if name_above else (cy + 14)
                self.add(f'<text x="{cx:g}" y="{ny:g}" font-family="{SANS}" font-size="11" font-weight="600" fill="{INK}" '
                         f'text-anchor="middle" stroke="{WHITE}" stroke-width="3" paint-order="stroke">{escape(name)}</text>')
            return
        w, h = 64, 28
        x, y = cx - w / 2, cy - h - 6
        self.rect(x - 1, y - 1, w + 2, h + 2, fill=WHITE, r=10)
        self.rect(x, y, w, h, fill=ramp(score), r=9, stroke=INK if low else SEC, sw=1 if low else 0.75, dash="3 2" if low else None)
        tc = WHITE if (score or 0) >= 62 else INK
        self.icon(kind, x + 15, y + h / 2, 13, tc)
        self.text(x + w - 9, y + h / 2 + 5.2, "–" if score is None else str(score), size=15, weight=700, fill=tc, anchor="end")
        self.add(f'<path d="M{cx - 5},{cy - 6.5} L{cx},{cy} L{cx + 5},{cy - 6.5} Z" fill="{ramp(score)}" stroke="{SEC}" stroke-width="0.75"/>')
        if saved:
            self.circle(x + w - 1, y + 1, 6.5, fill=INK, stroke=WHITE, sw=1.5)
            self.icon("bookmark", x + w - 1, y + 1, 7, WHITE)

    def cluster(self, cx, cy, count, best):
        w, h = 58, 28
        x, y = cx - w / 2, cy - h / 2
        self.rect(x - 1, y - 1, w + 2, h + 2, fill=WHITE, r=15)
        self.rect(x, y, w, h, fill=WHITE, r=14, stroke=INK, sw=1.25)
        self.circle(x + 14, cy, 8, fill=ramp(best), stroke=SEC, sw=0.75)
        self.text(x + w - 11, cy + 5, str(count), size=15, weight=700, anchor="end")

    def stop_plate(self, cx, cy, label, selected=False, dim=False, icon=None):
        r = 18 if selected else 14
        if selected:
            self.circle(cx, cy, r + 3, fill=WHITE)
            self.circle(cx, cy, r + 1.5, fill=INK)
        self.circle(cx, cy, r, fill=TER if dim else ACCENT, stroke=WHITE, sw=1.5)
        if icon:
            self.icon(icon, cx, cy, 13, WHITE)
        else:
            self.text(cx, cy + (5.5 if selected else 4.5), label, size=15 if selected else 13, weight=700, fill=WHITE, anchor="middle")

    def saved_pin(self, cx, cy, icon="bookmark"):
        self.circle(cx, cy, 14, fill=SEC, stroke=WHITE, sw=1.5)
        self.icon(icon, cx, cy, 12, WHITE)

    def user_dot(self, cx, cy):
        self.circle(cx, cy, 11, fill=WHITE, stroke=LINE)
        self.circle(cx, cy, 7, fill=SEC)

    def map_bg(self, x, y, w, h, seed=0):
        """Flat map stand-in: land, a river, two roads, contour hints, place labels."""
        self.clip_begin(x, y, w, h)
        self.rect(x, y, w, h, fill=MAP)
        sx, sy = w / 400.0, h / 800.0
        P = lambda pts: " ".join(("M" if i == 0 else "L") + f"{x + px * sx:g},{y + py * sy:g}" for i, (px, py) in enumerate(pts))
        C = lambda a, b, c, d: (f"M{x + a[0] * sx:g},{y + a[1] * sy:g} C{x + b[0] * sx:g},{y + b[1] * sy:g} "
                                f"{x + c[0] * sx:g},{y + c[1] * sy:g} {x + d[0] * sx:g},{y + d[1] * sy:g}")
        # contours
        for i in range(7):
            oy = 60 + i * 115 + (seed * 37) % 50
            self.path(C((-20, oy), (120, oy - 70), (260, oy + 80), (420, oy - 10)), stroke=MAP2, sw=1)
        # river
        self.path(C((60, -10), (200, 180), (40, 380), (210, 520)) + " " +
                  f"S{x + 330 * sx:g},{y + 700 * sy:g} {x + 250 * sx:g},{y + 820 * sy:g}", stroke=MAP3, sw=5)
        # roads
        self.path(C((-10, 300), (140, 250), (250, 420), (410, 330)), stroke=WHITE, sw=3)
        self.path(C((300, -10), (260, 200), (340, 430), (280, 810)), stroke=WHITE, sw=2)
        self.clip_end()

    def map_label(self, x, y, s, size=10, anchor="middle"):
        self.add(f'<text x="{x:g}" y="{y:g}" font-family="{SANS}" font-size="{size:g}" font-weight="500" fill="{SEC}" '
                 f'text-anchor="{anchor}" stroke="{MAP}" stroke-width="2.5" paint-order="stroke">{escape(s)}</text>')

    def legal(self, x, y):
        """Apple Maps mark and Legal link stand-in, bottom-left corner at x, y."""
        self.text(x, y, "Maps", size=11, weight=600, fill=SEC)
        self.text(x + 34, y, "Legal", size=9, fill=SEC)
        self.line(x + 34, y + 1.5, x + 55, y + 1.5, stroke=SEC, sw=0.5)

    def control_stack(self, x, y, icons, side=44, gap=0):
        """Vertical capsule of map controls, top-left at x, y."""
        n = len(icons)
        self.rect(x, y, side, side * n, fill=PANEL, r=side / 2, stroke=LINE)
        for i, ic in enumerate(icons):
            self.icon(ic, x + side / 2, y + side * i + side / 2, 18 if side >= 44 else 15)
            if i:
                self.line(x + 10, y + side * i, x + side - 10, y + side * i, stroke=HAIR)

    def button(self, x, y, w, h, label, primary=False, icon=None, size=15, r=None, weight=600):
        r = h / 2 if r is None else r
        self.rect(x, y, w, h, fill=ACCENT if primary else FILL, r=r)
        c = WHITE if primary else INK
        if icon:
            tw = len(label) * size * 0.55
            ix = x + w / 2 - tw / 2 - 12
            self.icon(icon, ix, y + h / 2, size, c)
            self.text(x + w / 2 + 8, y + h / 2 + size * 0.35, label, size=size, weight=weight, fill=c, anchor="middle")
        else:
            self.text(x + w / 2, y + h / 2 + size * 0.35, label, size=size, weight=weight, fill=c, anchor="middle")

    def action_tile(self, x, y, w, h, label, icon, primary=False, mac=False):
        self.rect(x, y, w, h, fill=ACCENT if primary else FILL, r=12 if not mac else 8)
        c = WHITE if primary else INK
        self.icon(icon, x + w / 2, y + h / 2 - (8 if not mac else 6), 18 if not mac else 14, c)
        self.text(x + w / 2, y + h - (9 if not mac else 7), label, size=12 if not mac else 10, weight=600, fill=c, anchor="middle")

    def status(self, x, y, word, icon="check", strong=False, size=13):
        """Status as a symbol plus a word. Returns the width used."""
        self.icon(icon, x + size * 0.55, y - size * 0.32, size * 1.05, INK)
        self.text(x + size * 1.35, y, word, size=size, weight=600 if strong else 500)
        return size * 1.35 + len(word) * size * 0.56

    def light_bar(self, x, y, w, h=12, now=None, windows=(), sun=(6.9, 7.4, 8.09, 16.29, 16.97, 17.47), labels="hours",
                  rise="7:24 AM", sets="4:58 PM", mac=False):
        """Bar of one local day, midnight to midnight. sun = civil dawn, sunrise, +6 up, +6 down, sunset, civil dusk (hours).
        Night dark, blue hour mid, golden light, day pale. labels: "hours", "sun" (sunrise and sunset under the bar) or None."""
        cd, sr, ge, gs, ss, ck = sun
        segs = [(0, cd, "#3a3a3a"), (cd, sr, "#7d7d7d"), (sr, ge, "#c4c4c4"), (ge, gs, "#f1f1f1"), (gs, ss, "#c4c4c4"),
                (ss, ck, "#7d7d7d"), (ck, 24, "#3a3a3a")]
        self.clip_begin(x, y, w, h, r=h / 2)
        for a, b, f in segs:
            self.rect(x + w * a / 24.0, y, w * (b - a) / 24.0 + 0.5, h, fill=f)
        self.clip_end()
        self.rect(x, y, w, h, fill="none", r=h / 2, stroke=TER, sw=0.75)
        for a, b in windows:
            self.rect(x + w * a / 24.0 - 1, y - 4, max(4, w * (b - a) / 24.0) + 2, h + 8, fill="none", r=4, stroke=WHITE, sw=3.5)
            self.rect(x + w * a / 24.0 - 1, y - 4, max(4, w * (b - a) / 24.0) + 2, h + 8, fill="none", r=4, stroke=INK, sw=1.5)
        if now is not None:
            nx = x + w * now / 24.0
            self.line(nx, y - 5, nx, y + h + 5, stroke=WHITE, sw=4)
            self.line(nx, y - 5, nx, y + h + 5, stroke=INK, sw=2)
        fs = 10 if mac else 11
        ly = y + h + fs + 5
        if labels == "hours":
            for hr, lab in ((0, "12 AM"), (6, "6 AM"), (12, "12 PM"), (18, "6 PM"), (24, "12 AM")):
                anchor = "start" if hr == 0 else "end" if hr == 24 else "middle"
                self.text(x + w * hr / 24.0, ly, lab, size=fs, fill=SEC, anchor=anchor)
        elif labels in ("sun", "sun-narrow"):
            if labels == "sun":
                self.text(x, ly, "12 AM", size=fs, fill=SEC)
                self.text(x + w, ly, "12 AM", size=fs, fill=SEC, anchor="end")
                self.text(x + w / 2, ly, "12 PM", size=fs, fill=SEC, anchor="middle")
            for hr, lab, ic in ((sr, rise, "sunrise"), (ss, sets, "sunset")):
                cx = x + w * hr / 24.0
                tw = len(lab) * fs * 0.55
                self.icon(ic, cx - tw / 2 - 4, ly - fs * 0.35, fs, INK)
                self.text(cx + 8, ly, lab, size=fs, weight=600, anchor="middle")

    def pairs(self, x, y, w, items, mac=False, cols=None, fracs=None):
        """Labelled values on aligned columns: a small label over a tabular value. items = [(label, value)]. Returns the height used.
        fracs gives each column's share of the width when the columns are not equal."""
        n = cols or len(items)
        cw = w / float(n)
        ls, vs = (10, 11) if mac else (12, 15)
        starts = [cw * i for i in range(len(items))]
        if fracs:
            starts, acc = [], 0.0
            for f in fracs:
                starts.append(w * acc)
                acc += f
        for i, (lab, val) in enumerate(items):
            cx = x + starts[i]
            self.text(cx, y + ls, lab, size=ls, fill=SEC)
            self.text(cx, y + ls + vs + (3 if mac else 5), val, size=vs, weight=600)
        return ls + vs + (7 if mac else 10)


def fit(text, max_w, size, weight=400):
    """Truncate with an ellipsis the way a one-line label would. Width is estimated (no font metrics here)."""
    per = size * (0.56 if weight >= 600 else 0.52)
    if len(text) * per <= max_w:
        return text
    n = max(1, int(max_w / per) - 1)
    return text[:n].rstrip(" ·,") + "…"


def phone(title, time="18:20"):
    """An iPhone 17 Pro canvas (402 x 874 pt) with the map and the status bar drawn."""
    s = Svg(402, 874, title)
    s.map_bg(0, 0, 402, 874)
    return s


def phone_chrome(s, time="18:20", dark_status=False):
    """Status bar, Dynamic Island and home indicator. Drawn last so they sit on top."""
    c = INK
    s.text(52, 33, time, size=16, weight=600, fill=c, anchor="middle")
    s.rect(138, 14, 126, 36, fill="#000000", r=18)
    # signal, wifi, battery stand-ins
    for i in range(4):
        s.rect(322 + i * 5, 30 - i * 2.5, 3.5, 4 + i * 2.5, fill=c, r=1)
    s.rect(350, 21.5, 26, 12.5, fill="none", r=4, stroke=c, sw=1)
    s.rect(352, 23.5, 20, 8.5, fill=c, r=2)
    s.rect(134, 861, 134, 5, fill=INK, r=2.5)


def sheet(s, top, large=False):
    """The persistent sheet. Small and medium float 8 pt inside the screen edges; large is edge to edge."""
    if large:
        s.toprect(0, top, 402, 874 - top + 2, 38)
        s.rect(183, top + 6, 36, 5, fill=LINE, r=2.5)
        return (0, top, 402, 874 - top)
    s.rect(8, top, 386, 866 - top, fill=PANEL, r=36, stroke=LINE)
    s.rect(183, top + 6, 36, 5, fill=LINE, r=2.5)
    return (8, top, 386, 866 - top)
