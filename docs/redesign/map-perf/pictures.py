# The box round the map's pins in a screenshot, against the free map: python3 -I pictures.py shot.png scale "r,g,b[;r,g,b]" "x0,y0,x1,y1" [minimum size in points]
#   scale            pixels per point of the screenshot (3 for the iPhone, 2 for the iPad, 1 for the Mac render copy)
#   "r,g,b;r,g,b"    the fill colours of the pins to measure (a stop's accent, a result's ramp colour): a pixel within 40 of one is "pin"
#   "x0,y0,x1,y1"    the free map in points: the part of the map nothing covers (its edges, not the framing area's: that is 16 and the controls inside)
# Only the free map is looked at (the panel, the sheet and the inspector have red and orange of their own). Pins are the colour blobs at least `minimum` points (default 18) across both ways: the route's dots and the text are smaller.
# Prints each blob, the union, and the four margins (left, top, right, bottom) from the union to the free map's edges, in points, and
# how far the union's middle is from the free map's middle.
import sys, os
sys.dont_write_bytecode = True
sys.path.insert(0, __file__.rsplit('/', 1)[0])
import png

path, scale = sys.argv[1], float(sys.argv[2])
fills = [tuple(int(v) for v in c.split(',')) for c in sys.argv[3].split(';')]
free = [float(v) for v in sys.argv[4].split(',')]
minimum = float(sys.argv[5]) if len(sys.argv) > 5 else 18.0
w, h, ch, rows = png.read(path)
mask = set()
fx0, fy0, fx1, fy1 = int(free[0] * scale), int(free[1] * scale), min(w, int(free[2] * scale)), min(h, int(free[3] * scale))
for y in range(fy0, fy1):
    r = rows[y]
    for x in range(fx0, fx1):
        o = x * ch
        for f in fills:
            if abs(r[o] - f[0]) + abs(r[o + 1] - f[1]) + abs(r[o + 2] - f[2]) <= 40:
                mask.add((x, y)); break
seen = set(); blobs = []
for start in mask:
    if start in seen: continue
    stack = [start]; seen.add(start)
    x0 = x1 = start[0]; y0 = y1 = start[1]; n = 0
    while stack:
        x, y = stack.pop(); n += 1
        x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
        for q in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if q in mask and q not in seen:
                seen.add(q); stack.append(q)
    bw, bh = (x1 - x0 + 1) / scale, (y1 - y0 + 1) / scale
    # A pin is a solid blob: big in both ways, and mostly filled (a route's dots are thin, a label's letters are small).
    if max(bw, bh) >= minimum and min(bw, bh) >= minimum * 0.6 and n >= 0.35 * (x1 - x0 + 1) * (y1 - y0 + 1):
        blobs.append((x0 / scale, y0 / scale, (x1 + 1) / scale, (y1 + 1) / scale))
if not blobs:
    print(f"{path}: no pins found"); sys.exit(1)
for b in sorted(blobs): print(f"  pin {b[0]:.1f}, {b[1]:.1f} to {b[2]:.1f}, {b[3]:.1f}  ({b[2]-b[0]:.1f} x {b[3]-b[1]:.1f})")
u = (min(b[0] for b in blobs), min(b[1] for b in blobs), max(b[2] for b in blobs), max(b[3] for b in blobs))
print(f"{os.path.basename(path)}: pins {len(blobs)}, union {u[0]:.1f}, {u[1]:.1f} to {u[2]:.1f}, {u[3]:.1f} ({u[2]-u[0]:.1f} x {u[3]-u[1]:.1f}) in the free map {free}")
print(f"  margins to the free map: left {u[0]-free[0]:.1f}  top {u[1]-free[1]:.1f}  right {free[2]-u[2]:.1f}  bottom {free[3]-u[3]:.1f}   centre off by ({(u[0]+u[2])/2-(free[0]+free[2])/2:.1f}, {(u[1]+u[3])/2-(free[1]+free[3])/2:.1f})")
