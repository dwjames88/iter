// perturb: makes a controlled variant of a reference PNG, to test snapdiff against a known answer.
//
//   swiftc -O docs/redesign/integration/perturb.swift -o $TMPDIR/perturb
//   $TMPDIR/perturb <mode> in.png out.png
//
// Modes that stand for what an OS update does to antialiasing (snapdiff must clear them, verdict H):
//   subpixel   the whole picture moved by (0.35, 0.25) px and resampled bilinearly: every glyph edge changes a little
//   edges      edge contrast raised by 25% (glyph stems come out a touch heavier): every edge pixel changes, flat areas do not
// Modes that stand for a real change (snapdiff must reject them, verdict NOT-H):
//   move1      a 120 px wide band through the middle of the picture moved right by one whole pixel
//   glyph      a 40 x 24 px patch from elsewhere pasted over a patch of text (a changed word or number)
//   fill       a 160 x 60 px patch of flat colour changed by 14 on one channel (a changed fill)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 4 else { FileHandle.standardError.write(Data("usage: perturb <mode> in.png out.png\n".utf8)); exit(2) }
let mode = CommandLine.arguments[1]
guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[2]) as CFURL, nil),
      let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { exit(2) }
let w = cg.width, h = cg.height
var px = [UInt8](repeating: 0, count: w * h * 4)
px.withUnsafeMutableBytes { raw in
    let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setBlendMode(.copy)
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
}
let orig = px
@inline(__always) func at(_ x: Int, _ y: Int, _ c: Int) -> Int { Int(orig[(min(max(y, 0), h - 1) * w + min(max(x, 0), w - 1)) * 4 + c]) }

switch mode {
case "subpixel":
    let dx = 0.35, dy = 0.25
    for y in 0..<h { for x in 0..<w { for c in 0..<4 {
        let v = Double(at(x, y, c)) * (1 - dx) * (1 - dy) + Double(at(x - 1, y, c)) * dx * (1 - dy)
              + Double(at(x, y - 1, c)) * (1 - dx) * dy + Double(at(x - 1, y - 1, c)) * dx * dy
        px[(y * w + x) * 4 + c] = UInt8(max(0, min(255, v.rounded())))
    } } }
case "edges":
    for y in 0..<h { for x in 0..<w { for c in 0..<3 {
        var sum = 0
        for dy in -1...1 { for dx in -1...1 { sum += at(x + dx, y + dy, c) } }
        let v = Double(at(x, y, c)) + 0.25 * (Double(at(x, y, c)) - Double(sum) / 9)
        px[(y * w + x) * 4 + c] = UInt8(max(0, min(255, v.rounded())))
    } } }
case "move1":
    let x0 = w / 2 - 60, x1 = w / 2 + 60
    for y in 0..<h { for x in x0..<x1 { for c in 0..<4 { px[(y * w + x) * 4 + c] = UInt8(at(x - 1, y, c)) } } }
case "glyph":
    // paste the patch at (w/6, h/6) over the patch at (w/2, h/3): any text there changes
    let sx = w / 6, sy = h / 6, tx = w / 2, ty = h / 3
    for y in 0..<24 { for x in 0..<40 { for c in 0..<4 { px[((ty + y) * w + tx + x) * 4 + c] = UInt8(at(sx + x, sy + y, c)) } } }
case "fill":
    // the flattest 160 x 60 area found on a coarse grid
    var best = (Int.max, 0, 0)
    for gy in stride(from: 0, to: h - 60, by: 20) { for gx in stride(from: 0, to: w - 160, by: 20) {
        var lo = 255, hi = 0
        for y in stride(from: gy, to: gy + 60, by: 6) { for x in stride(from: gx, to: gx + 160, by: 6) { let v = at(x, y, 1); lo = min(lo, v); hi = max(hi, v) } }
        if hi - lo < best.0 { best = (hi - lo, gx, gy) }
    } }
    for y in best.2..<(best.2 + 60) { for x in best.1..<(best.1 + 160) {
        let i = (y * w + x) * 4 + 2
        px[i] = UInt8(min(255, Int(px[i]) + 14))
    } }
default: FileHandle.standardError.write(Data("unknown mode \(mode)\n".utf8)); exit(2)
}
let out = px.withUnsafeMutableBytes { raw -> CGImage in
    CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
}
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[3]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, out, nil)
exit(CGImageDestinationFinalize(dest) ? 0 : 1)
