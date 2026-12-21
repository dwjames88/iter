# usage: python3 -I ink.py shot.png scale sheet_top_pt_above_bottom (the sheet's or the Go tray's top; the strip read is the 120 pt above it, or the bottom fifth of the screen if that is higher) : the mark's ink (dark pixels, leftmost 330 pt, above the sheet) and the gap to the sheet
import sys; sys.path.insert(0, __file__.rsplit('/', 1)[0])
import png
path, scale, sheet = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
w, h, ch, rows = png.read(path)
sheet_row = int(h - sheet * scale)
x1 = int(330 * scale)
ys = [y for y in range(min(int(h * 0.80), sheet_row - int(120 * scale)), sheet_row - 2) if any(png.lum(rows, ch, x, y) < 120 for x in range(int(8 * scale), x1))]
groups = []; s = p = None
for y in ys:
    if s is None: s = p = y
    elif y <= p + 2: p = y
    else: groups.append((s, p)); s = p = y
if s is not None: groups.append((s, p))
print(f"{path}: {w}x{h} px, scale {scale}, sheet top row {sheet_row}; ink row groups {groups}")
if groups:
    last = groups[-1]; bottom = last[1] + 1
    print(f"lowest ink at {bottom/scale:.1f} pt from the top = {h/scale - bottom/scale:.1f} pt above the screen bottom; gap to the sheet {(sheet_row - bottom)/scale:.1f} pt")
