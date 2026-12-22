import CoreGraphics
import Foundation
import Testing

/// The one rule every reference is held to (`ImageDiff`): a pixel differs when any channel is more than 8 apart, and at most 32 pixels
/// may differ, at any image size. The same numbers are pinned in IterUITests' copy (`ImageDiffRuleTests` there); the last test here reads
/// both files and compares them.
@MainActor @Suite("ImageDiff: one absolute rule") struct ImageDiffRuleTests {
    /// A grey `width` x `height` picture whose first `n` pixels (row by row) are `delta` brighter on one channel.
    static func picture(width: Int, height: Int, changing n: Int = 0, by delta: Int = 40) -> CGImage {
        var buffer = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<(width * height) {
            let o = i * 4
            buffer[o] = UInt8(100 + (i < n ? delta : 0)); buffer[o + 1] = 100; buffer[o + 2] = 100
        }
        return buffer.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        }
    }

    /// From a small card to a 2.25 Mpx render (0.5% of which, the old rule, was 11,250 pixels).
    static let sizes = [(80, 60), (600, 152), (1500, 1500)]

    @Test func theRuleIsEightPerChannelAndThirtyTwoPixels() {
        #expect(ImageDiff.referenceChannelThreshold == 8 && ImageDiff.referenceMaxPixels == 32)
        let rule = ImageDiff()
        #expect(rule.channelThreshold == 8 && rule.maxPixels == 32 && rule.maxFraction == nil, "no fraction: the count decides")
    }

    @Test func thirtyTwoPixelsPassAndThirtyThreeFail() {
        for (w, h) in Self.sizes {
            let base = Self.picture(width: w, height: h)
            let pass = ImageDiff().compare(base, Self.picture(width: w, height: h, changing: 32))
            #expect(pass.differing == 32 && pass.passed, "\(w)x\(h): 32 px differ and pass: \(pass.summary)")
            let fail = ImageDiff().compare(base, Self.picture(width: w, height: h, changing: 33))
            #expect(fail.differing == 33 && !fail.passed, "\(w)x\(h): 33 px differ and fail: \(fail.summary)")
        }
    }

    @Test func aSeventySixPixelChangeFailsAtEveryImageSize() {
        // 76 px is the other team's last digit, "$3.199" against "$3.198" (0.062% of a 123,200-px picture).
        for (w, h) in Self.sizes {
            let r = ImageDiff().compare(Self.picture(width: w, height: h), Self.picture(width: w, height: h, changing: 76))
            #expect(r.differing == 76 && !r.passed, "\(w)x\(h): \(r.summary)")
        }
    }

    @Test func aChangeWithinTheChannelThresholdIsNoDifference() {
        let base = Self.picture(width: 80, height: 60)
        let eight = ImageDiff().compare(base, Self.picture(width: 80, height: 60, changing: 1000, by: 8))
        #expect(eight.differing == 0 && eight.passed && eight.maxChannelDelta == 8)
        let nine = ImageDiff().compare(base, Self.picture(width: 80, height: 60, changing: 1000, by: 9))
        #expect(nine.differing == 1000 && !nine.passed)
    }

    @Test func aSizeMismatchNeverReadsAsZeroDifferingPixels() {
        // A 600x1040 render against a 600x1520 reference read `differing == 0` (and `total == 0`) here, so an assertion on that alone passed.
        let short = Self.picture(width: 60, height: 40), tall = Self.picture(width: 60, height: 70)
        for (a, b) in [(short, tall), (tall, short)] {
            let r = ImageDiff().compare(a, b)
            #expect(r.sizeMismatch && !r.passed)
            #expect(r.differing == 60 * 70 && r.total == 60 * 70 && r.fraction == 1, "differing \(r.differing), total \(r.total), fraction \(r.fraction)")
            #expect(r.summary.contains("size mismatch") && r.summary.contains("60x40") && r.summary.contains("60x70"), "\(r.summary)")
        }
        // An explicit fraction does not rescue it, and neither does a width-only difference.
        #expect(!ImageDiff(channelThreshold: 8, maxFraction: 0.5).compare(short, tall).passed)
        let wide = Self.picture(width: 80, height: 40)
        let r = ImageDiff().compare(short, wide)
        #expect(r.sizeMismatch && !r.passed && r.differing == 80 * 40 && r.summary.contains("60x40 against 80x40"), "\(r.summary)")
    }

    @Test func anExplicitFractionStillMeansAFraction() {
        // The trip-cost references set 0.01% (`CostsSnapshot`): on 1,000,000 px that is 100 pixels.
        let costs = ImageDiff(channelThreshold: 8, maxFraction: 0.0001)
        let base = Self.picture(width: 1000, height: 1000)
        #expect(costs.compare(base, Self.picture(width: 1000, height: 1000, changing: 100)).passed)
        #expect(!costs.compare(base, Self.picture(width: 1000, height: 1000, changing: 101)).passed)
        let exact = ImageDiff(channelThreshold: 0, maxFraction: 0)
        #expect(exact.compare(base, base).passed && !exact.compare(base, Self.picture(width: 1000, height: 1000, changing: 1, by: 1)).passed)
    }

    #if os(macOS)
    @Test func bothCopiesCarryTheSameNumbers() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func numbers(_ path: String) throws -> [String] {
            try String(contentsOf: tests.appendingPathComponent(path), encoding: .utf8).split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix("static let referenceChannelThreshold") || $0.hasPrefix("static let referenceMaxPixels") }
        }
        let here = try numbers("IterScreensTests/Support/ImageDiff.swift"), there = try numbers("IterUITests/Support/ImageDiff.swift")
        #expect(here.count == 2, "found \(here)")
        #expect(here == there, "IterScreensTests: \(here); IterUITests: \(there)")
    }
    #endif
}
