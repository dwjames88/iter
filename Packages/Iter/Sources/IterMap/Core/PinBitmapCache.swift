import CoreGraphics
import Foundation
import QuartzCore
import SwiftUI

/// A rendered pin: the image, and where on it the coordinate sits.
struct RenderedPin {
    let image: PlatformImage
    /// The point of the image, in points from its top-leading corner, that sits on the coordinate.
    let anchor: CGPoint
    /// How far in from the image's left and right edges its ink begins, in points. Nothing but a selected pin's name block reserves
    /// more room than it draws: the block is 160 pt wide whatever the name's width, so a short name leaves a transparent margin each
    /// side of it. A fit centres the ink, not the bitmap (DESIGN.md 3.6 "A fit is solved", R10-8), so it counts this much less.
    var inkInset: CGFloat = 0

    /// The picture's extent round its anchor, as a fit counts it: the bitmap, less the transparent margins of a name block.
    var inkLeft: CGFloat { anchor.x - inkInset }
    var inkRight: CGFloat { image.size.width - anchor.x - inkInset }

    /// The `centerOffset` that puts `anchor` on the coordinate: the view is centred on the coordinate, then moved by this.
    var centerOffset: CGPoint {
        CGPoint(x: image.size.width / 2 - anchor.x, y: image.size.height / 2 - anchor.y)
    }
}

/// Counters for P9 ("first render of a new pin image ≤ 2 ms on average; the cache holds at most 600 images").
struct PinCacheStatistics: Equatable {
    var renders = 0
    var hits = 0
    var evictions = 0
    var renderSeconds = 0.0
    var count = 0

    var averageRenderMilliseconds: Double { renders == 0 ? 0 : renderSeconds * 1000 / Double(renders) }
}

/// The pin images, rendered once from the SwiftUI artwork with `ImageRenderer` at the screen scale and cached by content and
/// environment (DESIGN.md 3.2). Least recently used images go first when the cache is over its limit.
@MainActor
final class PinBitmapCache {
    static let defaultLimit = 600

    private struct Entry {
        var pin: RenderedPin
        var tick: Int
    }

    private var entries: [PinBitmapKey: Entry] = [:]
    private var tick = 0
    let limit: Int
    private(set) var statistics = PinCacheStatistics()

    init(limit: Int = PinBitmapCache.defaultLimit) {
        self.limit = limit
    }

    var count: Int { entries.count }

    func contains(_ key: PinBitmapKey) -> Bool { entries[key] != nil }

    /// The image for a key: from the cache, or rendered now.
    func pin(for key: PinBitmapKey) -> RenderedPin {
        tick += 1
        if var entry = entries[key] {
            entry.tick = tick
            entries[key] = entry
            statistics.hits += 1
            return entry.pin
        }
        let started = CACurrentMediaTime()
        let rendered = MapSignposts.measure("map.pin.render") { Self.render(key) }
        statistics.renders += 1
        statistics.renderSeconds += CACurrentMediaTime() - started
        entries[key] = Entry(pin: rendered, tick: tick)
        if entries.count > limit { evict() }
        statistics.count = entries.count
        return rendered
    }

    func removeAll() {
        entries.removeAll()
        statistics.count = 0
    }

    private func evict() {
        // Drop the least recently used tenth in one pass, so eviction is not paid on every miss once the cache is full.
        let drop = max(entries.count - limit, limit / 10)
        let oldest = entries.sorted { $0.value.tick < $1.value.tick }.prefix(drop).map(\.key)
        for key in oldest { entries.removeValue(forKey: key) }
        statistics.evictions += oldest.count
    }

    /// Renders one pin. A bitmap is made at `scale × bucket factor` and given the screen scale, so the large size bucket is the same
    /// artwork drawn 1.25 times larger and still sharp.
    static func render(_ key: PinBitmapKey) -> RenderedPin {
        let palette = PinPalette(environment: key.environment)
        let renderer = ImageRenderer(content: PinArtwork(content: key.content, palette: palette))
        let factor = key.environment.sizeBucket.factor
        renderer.scale = key.environment.scale * factor
        renderer.isOpaque = false
        guard let cgImage = renderer.cgImage else {
            return RenderedPin(image: PlatformImage.make(cgImage: Self.emptyImage, scale: 1), anchor: .zero)
        }
        // Points at the screen scale: the pixels over (scale × factor) is the standard size, times the factor.
        let pointScale = key.environment.scale
        let image = PlatformImage.make(cgImage: cgImage, scale: pointScale)
        let size = image.size
        let anchor: CGPoint
        if let a = key.content.anchor {
            anchor = CGPoint(x: a.x * factor, y: a.y * factor)
        } else {
            anchor = CGPoint(x: size.width / 2, y: size.height / 2)
        }
        // Only a pin with a name has ink narrower than its bitmap, and only it needs its name measured.
        let inkInset = key.content.hasName ? key.content.inkInset(nameWidth: PinArtwork.laidOutNameWidth(key.content.name ?? "")) * factor : 0
        return RenderedPin(image: image, anchor: anchor, inkInset: inkInset)
    }

    private static let emptyImage: CGImage = {
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }()
}
