# Minimal PNG reader (8-bit RGB/RGBA, non-interlaced) and the Apple Maps mark's ink: python3 -I png.py shot.png [scale]
import sys, zlib, struct
def read(path):
    d = open(path, 'rb').read()
    assert d[:8] == b'\x89PNG\r\n\x1a\n'
    i = 8; idat = b''; w = h = bd = ct = 0
    while i < len(d):
        n, t = struct.unpack('>I4s', d[i:i+8]); body = d[i+8:i+8+n]; i += 12 + n
        if t == b'IHDR': w, h, bd, ct, _, _, il = struct.unpack('>IIBBBBB', body); assert bd == 8 and il == 0
        elif t == b'IDAT': idat += body
    ch = {2: 3, 6: 4}[ct]; raw = zlib.decompress(idat); stride = w * ch
    rows = []; prev = bytearray(stride); p = 0
    for _ in range(h):
        f = raw[p]; line = bytearray(raw[p+1:p+1+stride]); p += 1 + stride
        for x in range(stride):
            a = line[x-ch] if x >= ch else 0; b = prev[x]; c = prev[x-ch] if x >= ch else 0
            if f == 1: line[x] = (line[x] + a) & 255
            elif f == 2: line[x] = (line[x] + b) & 255
            elif f == 3: line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + pr) & 255
        rows.append(line); prev = line
    return w, h, ch, rows
def lum(rows, ch, x, y):
    r = rows[y]; o = x * ch
    return 0.299 * r[o] + 0.587 * r[o+1] + 0.114 * r[o+2]
if __name__ == '__main__':
    w, h, ch, rows = read(sys.argv[1]); scale = float(sys.argv[2]) if len(sys.argv) > 2 else 3.0
    # the mark: dark ink in the bottom-leading corner, above the sheet. Rows 2000..h*0.92 in the leftmost 330 pt.
    x0, x1 = int(12 * scale), int(160 * scale)       # the Apple logo and "Maps" (the Legal link sits to its right)
    ink = [y for y in range(int(h * 0.80), int(h * 0.93)) if any(lum(rows, ch, x, y) < 120 for x in range(x0, x1, 1))]
    if ink:
        print(f"{w}x{h} px at {scale}x: ink rows {min(ink)}..{max(ink)} px -> {min(ink)/scale:.1f}..{max(ink)/scale:.1f} pt; bottom of ink {h/scale - (max(ink)+1)/scale:.1f} pt above the screen bottom")
    else:
        print("no ink found")
