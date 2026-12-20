// snapdiff: decides whether a failing snapshot differs from its reference by OS text rasterisation only ("H").
//
//   swiftc -O docs/redesign/integration/snapdiff.swift -o $TMPDIR/snapdiff
//   $TMPDIR/snapdiff reference.png actual.png        # one pair
//   $TMPDIR/snapdiff <failure folder>                # a folder holding reference.png and actual.png
//   $TMPDIR/snapdiff -v ...                          # also print the picture's numbers as a second line
//
// Exit status 0: H (rasterisation only). 1: NOT H. 2: usage or file error.
//
// A pair is H only when ALL of these hold (thresholds are constants below; INTEGRATION-1.md says what they were calibrated on):
//   1. Same size in pixels.
//   2. No flat area changed: a pixel whose 3x3 neighbourhood is flat in BOTH images (range <= flatRange on every channel)
//      must not differ by more than rawTolerance. A changed fill, background or border colour shows up here.
//   3. Ink is conserved to within a one-pixel positional tolerance: after a 3x3 box filter of both images, no pixel may
//      differ by more than blurTolerance on any channel, except for at most `blurAllowance` pixels per million. A changed
//      word or number, a moved or resized element, clipped or overlapping text fails here.
//   4. Nothing moved by a whole pixel: for each cluster of changed pixels, shifting the actual by one pixel in any of the
//      eight directions must not cut the cluster's summed difference to below `shiftRatio` of the unshifted one.
//
// "Changed pixel" is the test's own measure: some channel differs by more than rawTolerance (8 of 255).
import CoreGraphics
import Foundation
import ImageIO

let rawTolerance = 8            // the snapshot harness's own per-channel tolerance
let flatRange = 6               // a 3x3 neighbourhood with a range up to this is "flat"
let blurTolerance = 64          // per channel, of 255, after the 3x3 box filter
let blurAllowance = 100.0       // pixels per million that may exceed blurTolerance
let shiftRatio = 0.5            // a one-pixel shift that halves a cluster's difference means the cluster moved
let shiftMinSum = 4_000         // ignore clusters whose summed difference is smaller than this (a few edge pixels)

struct Img { var w = 0, h = 0; var px: [UInt8] = [] }

func load(_ path: String) -> Img? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    let w = cg.width, h = cg.height
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ok: Bool = buf.withUnsafeMutableBytes { raw in
        guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.setBlendMode(.copy)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return true
    }
    return ok ? Img(w: w, h: h, px: buf) : nil
}

@inline(__always) func maxDiff(_ a: [UInt8], _ ia: Int, _ b: [UInt8], _ ib: Int) -> Int {
    var m = 0
    for c in 0..<4 { let d = abs(Int(a[ia + c]) - Int(b[ib + c])); if d > m { m = d } }
    return m
}

/// 3x3 box mean and range per channel, edge-clamped.
func boxStats(_ img: Img) -> (mean: [UInt8], range: [UInt8]) {
    let w = img.w, h = img.h
    var mean = [UInt8](repeating: 0, count: w * h * 4)
    var range = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h {
        for x in 0..<w {
            for c in 0..<4 {
                var sum = 0, lo = 255, hi = 0
                for dy in -1...1 {
                    let yy = min(max(y + dy, 0), h - 1)
                    for dx in -1...1 {
                        let xx = min(max(x + dx, 0), w - 1)
                        let v = Int(img.px[(yy * w + xx) * 4 + c])
                        sum += v; if v < lo { lo = v }; if v > hi { hi = v }
                    }
                }
                mean[(y * w + x) * 4 + c] = UInt8((sum + 4) / 9)
                range[(y * w + x) * 4 + c] = UInt8(hi - lo)
            }
        }
    }
    return (mean, range)
}

struct Result {
    var sameSize = true
    var pixels = 0, raw = 0, flatChanged = 0, blurOver = 0, blurMax = 0, clusters = 0, movedClusters = 0
    var worstShiftRatio = 1.0
    var isH: Bool {
        sameSize && flatChanged == 0 && Double(blurOver) * 1_000_000 / Double(max(pixels, 1)) <= blurAllowance && movedClusters == 0
    }
    var reasons: [String] {
        var r: [String] = []
        if !sameSize { r.append("size differs") }
        if flatChanged > 0 { r.append("\(flatChanged) px of a flat area changed") }
        if Double(blurOver) * 1_000_000 / Double(max(pixels, 1)) > blurAllowance { r.append("ink not conserved at \(blurOver) px (max \(blurMax))") }
        if movedClusters > 0 { r.append("\(movedClusters) cluster(s) moved a whole pixel") }
        return r
    }
}

func compare(_ ref: Img, _ act: Img) -> Result {
    var r = Result()
    guard ref.w == act.w, ref.h == act.h else { r.sameSize = false; return r }
    let w = ref.w, h = ref.h
    r.pixels = w * h
    let (mr, rr) = boxStats(ref)
    let (ma, ra) = boxStats(act)
    var changed = [Bool](repeating: false, count: w * h)
    for i in 0..<(w * h) {
        let p = i * 4
        let d = maxDiff(ref.px, p, act.px, p)
        if d > rawTolerance {
            changed[i] = true; r.raw += 1
            var flat = true
            for c in 0..<4 where Int(rr[p + c]) > flatRange || Int(ra[p + c]) > flatRange { flat = false }
            if flat { r.flatChanged += 1 }
        }
        let bd = maxDiff(mr, p, ma, p)
        if bd > r.blurMax { r.blurMax = bd }
        if bd > blurTolerance { r.blurOver += 1 }
    }
    // Clusters of changed pixels, joined across gaps of up to 3 pixels.
    guard r.raw > 0 else { return r }
    let grow = 3
    var mask = [Bool](repeating: false, count: w * h)
    for y in 0..<h { for x in 0..<w where changed[y * w + x] {
        for yy in max(0, y - grow)...min(h - 1, y + grow) { for xx in max(0, x - grow)...min(w - 1, x + grow) { mask[yy * w + xx] = true } }
    } }
    var label = [Int32](repeating: 0, count: w * h)
    var next: Int32 = 0
    var stack: [Int] = []
    for start in 0..<(w * h) where mask[start] && label[start] == 0 {
        next += 1; label[start] = next; stack.append(start)
        var x0 = w, x1 = 0, y0 = h, y1 = 0
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let xx = x + dx, yy = y + dy
                if xx >= 0, xx < w, yy >= 0, yy < h, mask[yy * w + xx], label[yy * w + xx] == 0 { label[yy * w + xx] = next; stack.append(yy * w + xx) }
            }
        }
        // Summed difference of this cluster's box, unshifted and shifted by one pixel in each direction.
        let bx0 = max(1, x0 - grow), bx1 = min(w - 2, x1 + grow), by0 = max(1, y0 - grow), by1 = min(h - 2, y1 + grow)
        guard bx0 <= bx1, by0 <= by1 else { continue }
        func sad(_ sx: Int, _ sy: Int) -> Int {
            var s = 0
            for y in by0...by1 { for x in bx0...bx1 {
                let pa = (y * w + x) * 4, pr = ((y + sy) * w + (x + sx)) * 4
                for c in 0..<3 { s += abs(Int(act.px[pa + c]) - Int(ref.px[pr + c])) }
            } }
            return s
        }
        let base = sad(0, 0)
        r.clusters += 1
        guard base >= shiftMinSum else { continue }
        var best = base
        for sy in -1...1 { for sx in -1...1 where sx != 0 || sy != 0 { best = min(best, sad(sx, sy)) } }
        let ratio = Double(best) / Double(base)
        r.worstShiftRatio = min(r.worstShiftRatio, ratio)
        if ratio < shiftRatio { r.movedClusters += 1 }
    }
    return r
}

var args = Array(CommandLine.arguments.dropFirst())
let verbose = args.first == "-v"
if verbose { args.removeFirst() }
var refPath = "", actPath = ""
if args.count == 1 { refPath = args[0] + "/reference.png"; actPath = args[0] + "/actual.png" }
else if args.count == 2 { refPath = args[0]; actPath = args[1] }
else { FileHandle.standardError.write(Data("usage: snapdiff [-v] reference.png actual.png | snapdiff [-v] <failure folder>\n".utf8)); exit(2) }
guard let ref = load(refPath), let act = load(actPath) else { FileHandle.standardError.write(Data("cannot read \(refPath) or \(actPath)\n".utf8)); exit(2) }
let res = compare(ref, act)
let name = args.count == 1 ? args[0].split(separator: "/").last.map(String.init) ?? args[0] : actPath
if res.isH { print("H      \(name)") } else { print("NOT-H  \(name): \(res.reasons.joined(separator: "; "))") }
if verbose {
    print(String(format: "       %dx%d vs %dx%d raw=%d (%.3f%%) flat=%d blurOver=%d (%.0f/M) blurMax=%d clusters=%d moved=%d worstShift=%.2f",
                 ref.w, ref.h, act.w, act.h, res.raw, 100 * Double(res.raw) / Double(max(res.pixels, 1)), res.flatChanged, res.blurOver,
                 Double(res.blurOver) * 1_000_000 / Double(max(res.pixels, 1)), res.blurMax, res.clusters, res.movedClusters, res.worstShiftRatio))
}
exit(res.isH ? 0 : 1)
