import CoreGraphics
import Foundation

/// Comparison of two images, with ONE rule for every reference. A pixel "differs" when any channel (R, G, B, A, straight 8-bit sRGB) is
/// more than `channelThreshold` away. The images match when at most `maxPixels` pixels differ, whatever the size of the image: a fraction
/// of the pixels let a changed digit through on a tall image (0.5% of a 1200x7000 render is 42,000 pixels; one digit is 186 to 793), and
/// measured Mac noise is 0 pixels (SNAPSHOT-TOLERANCE.md: 248 of 282 references differ in exactly 0). 32 is margin, not a measured need.
/// Two copies of this file exist (IterScreensTests and IterUITests: the targets cannot share test support) and a test in each pins the
/// same two numbers.
struct ImageDiff: Sendable {
    /// The rule's two numbers, the only place they are written in this copy.
    static let referenceChannelThreshold = 8
    static let referenceMaxPixels = 32

    /// Per-channel threshold, out of 255.
    var channelThreshold: Int = ImageDiff.referenceChannelThreshold
    /// Most pixels that may differ.
    var maxPixels: Int = ImageDiff.referenceMaxPixels
    /// An explicit fraction of all pixels, 0...1, that replaces the count above: only for a caller that sets one on purpose (the trip-cost
    /// references, `CostsSnapshot`: 0.01%). nil, the default, means the count decides.
    var maxFraction: Double? = nil

    struct Result {
        let sizeMismatch: Bool
        let differing: Int
        let total: Int
        let maxChannelDelta: Int
        let fraction: Double
        let passed: Bool
        /// What the rule allowed, for the message ("at most 32 px" or "0.010%").
        let allowed: String
        /// Red where pixels differ, faint grey copy of the reference elsewhere. nil on a size mismatch.
        let diffImage: CGImage?
        /// What the machine prefers for scroll bars when the comparison ran, so a drift names its cause (`Snapshot.machineNote`).
        let machine: String
        /// "600x1040 against 600x1520", set on a size mismatch.
        var sizes: String = ""

        var summary: String {
            if sizeMismatch { return "size mismatch: \(sizes) px; \(machine)" }
            return "\(differing)/\(total) pixels differ (\(String(format: "%.3f", fraction * 100))%; allowed \(allowed)), max channel delta \(maxChannelDelta); \(machine)"
        }
    }

    @MainActor func compare(_ a: CGImage, _ b: CGImage) -> Result {
        let allowed = maxFraction.map { String(format: "%.3f%%", $0 * 100) } ?? "at most \(maxPixels) px"
        let machine = Snapshot.machineNote
        guard a.width == b.width, a.height == b.height, let pa = Pixels(a), let pb = Pixels(b) else {
            // Images of different sizes differ everywhere: never zero pixels, which an assertion on `differing` alone would read as a match.
            let larger = max(a.width * a.height, b.width * b.height)
            return Result(sizeMismatch: true, differing: larger, total: larger, maxChannelDelta: 0, fraction: 1, passed: false, allowed: allowed, diffImage: nil,
                          machine: machine, sizes: "\(a.width)x\(a.height) against \(b.width)x\(b.height)")
        }
        let w = pa.width, h = pa.height
        var out = [UInt8](repeating: 0, count: w * h * 4)
        var differing = 0, maxDelta = 0
        for y in 0..<h {
            for x in 0..<w {
                let p = pa.rgba(x, y), q = pb.rgba(x, y)
                let d = max(abs(p.r - q.r), abs(p.g - q.g), abs(p.b - q.b), abs(p.a - q.a))
                maxDelta = max(maxDelta, d)
                let o = (y * w + x) * 4
                if d > channelThreshold {
                    differing += 1
                    out[o] = 255; out[o + 3] = 255
                } else {
                    let g = UInt8(60 + Int(pa.luma(x, y) * 120))
                    out[o] = g; out[o + 1] = g; out[o + 2] = g; out[o + 3] = 255
                }
            }
        }
        let total = w * h
        let fraction = total == 0 ? 0 : Double(differing) / Double(total)
        let passed = maxFraction.map { fraction <= $0 } ?? (differing <= maxPixels)
        var image: CGImage?
        out.withUnsafeMutableBytes { raw in
            image = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
        return Result(sizeMismatch: false, differing: differing, total: total, maxChannelDelta: maxDelta,
                      fraction: fraction, passed: passed, allowed: allowed, diffImage: image, machine: machine)
    }
}

extension ImageDiff.Result {
    /// With `ITER_SNAPSHOT_COUNTS=1` every comparison prints how many pixels differed, whether it passed or not (the measurement of
    /// SNAPSHOT-TOLERANCE.md, kept as a switch): `SNAPSHOT-COUNT <name> <pixels>`.
    func reportCount(_ name: String) {
        guard ProcessInfo.processInfo.environment["ITER_SNAPSHOT_COUNTS"] == "1" else { return }
        print("SNAPSHOT-COUNT \(name) \(sizeMismatch ? "size-mismatch" : String(differing))")
    }
}
