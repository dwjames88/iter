// montage: reference | actual | difference side by side, to look at pairs in one picture.
//
//   swiftc -O docs/redesign/integration/montage.swift -o $TMPDIR/montage
//   $TMPDIR/montage out.png [--crop X,Y,W,H] reference.png actual.png [reference.png actual.png ...]
//
// One row per pair, each panel scaled to at most 600 px wide. The third panel is a faded copy of the actual with every
// pixel that differs by more than 8 on some channel (the snapshot tests' own tolerance) painted red. --crop shows only a
// window of every picture (in pixels of the originals).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Pic { var w: Int; var h: Int; var px: [UInt8] }
func load(_ p: String) -> Pic? {
    guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
    var b = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
    b.withUnsafeMutableBytes { r in
        let c = CGContext(data: r.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setBlendMode(.copy); c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
    }
    return Pic(w: cg.width, h: cg.height, px: b)
}
func image(_ p: Pic) -> CGImage {
    var px = p.px
    return px.withUnsafeMutableBytes { r in
        CGContext(data: r.baseAddress, width: p.w, height: p.h, bitsPerComponent: 8, bytesPerRow: p.w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }
}
func crop(_ p: Pic, _ r: (Int, Int, Int, Int)?) -> Pic {
    guard let r else { return p }
    let x0 = min(r.0, p.w - 1), y0 = min(r.1, p.h - 1), w = min(r.2, p.w - x0), h = min(r.3, p.h - y0)
    var out = Pic(w: w, h: h, px: [UInt8](repeating: 0, count: w * h * 4))
    for y in 0..<h { for x in 0..<w { for c in 0..<4 { out.px[(y * w + x) * 4 + c] = p.px[((y0 + y) * p.w + x0 + x) * 4 + c] } } }
    return out
}
var args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 3 else { FileHandle.standardError.write(Data("usage: montage out.png [--crop X,Y,W,H] ref.png act.png ...\n".utf8)); exit(2) }
let outPath = args.removeFirst()
var window: (Int, Int, Int, Int)?
if args.first == "--crop" { args.removeFirst(); let v = args.removeFirst().split(separator: ",").map { Int($0)! }; window = (v[0], v[1], v[2], v[3]) }
guard args.count % 2 == 0 else { exit(2) }
var panels: [[CGImage]] = []
var rowHeights: [CGFloat] = []
for i in stride(from: 0, to: args.count, by: 2) {
    guard let r0 = load(args[i]), let t0 = load(args[i + 1]) else { print("cannot read \(args[i]) or \(args[i + 1])"); exit(2) }
    let r = crop(r0, window), t = crop(t0, window)
    var d = Pic(w: t.w, h: t.h, px: t.px)
    for p in 0..<(t.w * t.h) {
        for c in 0..<3 { d.px[p * 4 + c] = UInt8(150 + Int(t.px[p * 4 + c]) / 3) }
        if r.w == t.w && r.h == t.h {
            var m = 0; for c in 0..<3 { m = max(m, abs(Int(r.px[p * 4 + c]) - Int(t.px[p * 4 + c]))) }
            if m > 8 { d.px[p * 4] = 255; d.px[p * 4 + 1] = 0; d.px[p * 4 + 2] = 0 }
        }
    }
    panels.append([image(r), image(t), image(d)])
    rowHeights.append(CGFloat(t.h) * min(1, 600 / CGFloat(t.w)))
}
let pad: CGFloat = 8
let width = 3 * 600 + 4 * pad
let height = rowHeights.reduce(pad) { $0 + $1 + pad }
let ctx = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.55, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
var y = height - pad
for (row, imgs) in panels.enumerated() {
    y -= rowHeights[row]
    for (k, im) in imgs.enumerated() {
        let s = min(1, 600 / CGFloat(im.width))
        ctx.interpolationQuality = .high
        ctx.draw(im, in: CGRect(x: pad + CGFloat(k) * (600 + pad), y: y, width: CGFloat(im.width) * s, height: CGFloat(im.height) * s))
    }
    y -= pad
}
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
exit(CGImageDestinationFinalize(dest) ? 0 : 1)
