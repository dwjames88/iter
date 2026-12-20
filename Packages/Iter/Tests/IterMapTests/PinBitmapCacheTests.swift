import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import Testing
@testable import IterMap

/// The pin bitmaps of DESIGN.md 3.2: rendered once, cached by content and environment, at most 600.
@MainActor
@Suite struct PinBitmapCacheTests {
    func result(score: Int? = 58, selected: Bool = false, time: String? = nil, low: Bool = false, saved: Bool = false, name: String? = nil,
                above: Bool = false) -> PinContent {
        PinContent(kind: .result(.init(score: score, window: .goldenMorning, timeText: selected ? (time ?? "7:24 AM") : nil, lowConfidence: low, saved: saved)),
                   isSelected: selected, name: selected ? (name ?? "Mesa Arch") : nil, nameAbove: above)
    }

    func key(_ content: PinContent, scheme: PinEnvironment.Scheme = .light, contrast: Bool = false,
             bucket: PinEnvironment.SizeBucket = .standard, scale: CGFloat = 3) -> PinBitmapKey {
        PinBitmapKey(content: content, environment: PinEnvironment(scheme: scheme, increasedContrast: contrast, sizeBucket: bucket, scale: scale))
    }

    @Test func aSecondRequestIsServedFromTheCache() {
        let cache = PinBitmapCache()
        let k = key(result())
        _ = cache.pin(for: k)
        _ = cache.pin(for: k)
        _ = cache.pin(for: key(result()))
        #expect(cache.statistics.renders == 1)
        #expect(cache.statistics.hits == 2)
        #expect(cache.count == 1)
    }

    @Test func everyPartOfTheKeyMakesANewImage() {
        let cache = PinBitmapCache()
        let keys = [
            key(result()), key(result(score: 59)), key(result(score: nil)), key(result(low: true)), key(result(saved: true)),
            key(result(selected: true)), key(result(selected: true, time: "10:40 AM")),
            key(result(), scheme: .dark), key(result(), contrast: true), key(result(), bucket: .large), key(result(), scale: 2),
        ]
        for k in keys { _ = cache.pin(for: k) }
        #expect(cache.count == keys.count)
        #expect(cache.statistics.renders == keys.count)
    }

    @Test func theCacheNeverHoldsMoreThanItsLimit() {
        let cache = PinBitmapCache(limit: 600)
        for score in 0...100 {
            for kind in LightWindowKind.allCases {
                let c = PinContent(kind: .result(.init(score: score, window: kind, timeText: nil, lowConfidence: false, saved: false)))
                _ = cache.pin(for: key(c, scale: 2))
            }
        }
        #expect(cache.count == 505)                 // 101 scores × 5 windows: all fit
        for n in 0..<400 {
            _ = cache.pin(for: key(PinContent(kind: .cluster(.result, count: n + 2, bestScore: n % 100)), scale: 2))
            #expect(cache.count <= 600)
        }
        #expect(cache.count <= 600)
        #expect(cache.statistics.evictions > 0)
    }

    @Test func theLeastRecentlyUsedImageGoesFirst() {
        let cache = PinBitmapCache(limit: 20)
        let first = key(result(score: 1), scale: 1)
        _ = cache.pin(for: first)
        for s in 2...20 { _ = cache.pin(for: key(result(score: s), scale: 1)) }
        _ = cache.pin(for: first)                                     // first is now the most recent
        for s in 21...30 { _ = cache.pin(for: key(result(score: s), scale: 1)) }
        #expect(cache.contains(first))
        #expect(!cache.contains(key(result(score: 2), scale: 1)))
    }

    @Test func aResultPinsTailTipIsOnTheCoordinate() {
        let cache = PinBitmapCache()
        let pin = cache.pin(for: key(result()))
        // 64 × 28 plate and a 6 pt tail, 4 pt of padding all round.
        #expect(abs(pin.image.size.width - 72) < 0.5)
        #expect(abs(pin.image.size.height - 42) < 0.5)
        #expect(abs(pin.anchor.x - 36) < 0.01 && abs(pin.anchor.y - 38) < 0.01)
        // The view is centred on the coordinate and moved up by half its height less the tail's depth below centre.
        #expect(abs(pin.centerOffset.x) < 0.01)
        #expect(abs(pin.centerOffset.y - (21 - 38)) < 0.01)
    }

    @Test func circlesAreCentredOnTheCoordinate() {
        let cache = PinBitmapCache()
        let pin = cache.pin(for: key(PinContent(kind: .stop(number: 3, role: .stop, otherDay: false))))
        #expect(abs(pin.centerOffset.x) < 0.01 && abs(pin.centerOffset.y) < 0.01)
        #expect(abs(pin.image.size.width - 36) < 0.5)   // 28 + 4 + 4
    }

    @Test func theResultPlateIs64By28SoAScoreOf100Fits() {
        #expect(PinMetrics.resultPlate == CGSize(width: 64, height: 28))
        #expect(result().bodySize == CGSize(width: 64, height: 34))
    }

    @Test func theSelectedPlateIs128WideWithATwelveHourClockAnd106WithATwentyFourHourOne() {
        let cache = PinBitmapCache()
        let twelve = cache.pin(for: key(result(selected: true, time: "7:24 AM", name: "")))
        let twentyFour = cache.pin(for: key(result(selected: true, time: "07:24", name: "")))
        // With no name the canvas is the plate plus 6 pt each side, and the plate is 32 high with its 6 pt tail.
        #expect(abs(twelve.image.size.width - (128 + 12)) < 0.5 && abs(twentyFour.image.size.width - (106 + 12)) < 0.5)
        #expect(abs(twelve.image.size.height - (32 + 6 + 12)) < 0.5)
        #expect(result(selected: true, time: "7:24 AM").bodySize == CGSize(width: 128, height: 38))
        #expect(result(selected: true, time: "07:24").bodySize == CGSize(width: 106, height: 38))
        // The callout point (the tail's tip) is on the bottom of the body, in the middle of the canvas, however wide the plate is.
        for pin in [twelve, twentyFour] {
            #expect(abs(pin.anchor.x - pin.image.size.width / 2) < 0.01)
            #expect(abs(pin.anchor.y - (pin.image.size.height - 6)) < 0.01)
            #expect(abs(pin.centerOffset.x) < 0.01)
            #expect(abs(pin.centerOffset.y - (pin.image.size.height / 2 - pin.anchor.y)) < 0.01)
        }
        #expect(twelve.image.size.width > twentyFour.image.size.width)
    }

    @Test func theLargeSizeBucketIs125TimesTheStandardOne() {
        let cache = PinBitmapCache()
        let standard = cache.pin(for: key(result(), bucket: .standard))
        let large = cache.pin(for: key(result(), bucket: .large))
        #expect(abs(large.image.size.width / standard.image.size.width - 1.25) < 0.02)
        #expect(abs(large.image.size.height / standard.image.size.height - 1.25) < 0.02)
        #expect(abs(large.anchor.y / standard.anchor.y - 1.25) < 0.01)
    }

    @Test func theSchemeChangesThePixels() throws {
        let light = PinBitmapCache.render(key(result(), scheme: .light, scale: 2))
        let dark = PinBitmapCache.render(key(result(), scheme: .dark, scale: 2))
        #expect(Self.pixelDigest(light) != Self.pixelDigest(dark))
        let hc = PinBitmapCache.render(key(result(), contrast: true, scale: 2))
        #expect(Self.pixelDigest(light) != Self.pixelDigest(hc))
    }

    @Test func aNameAboveAndBelowAnchorAtTheSameTailTip() {
        let below = PinBitmapCache.render(key(result(selected: true, above: false)))
        let above = PinBitmapCache.render(key(result(selected: true, above: true)))
        #expect(abs(below.image.size.height - above.image.size.height) < 0.5)
        // Below: the name is under the tail, so the tip is nearer the top; above: the name is over the plate.
        #expect(above.anchor.y > below.anchor.y)
        let blockHeight = PinContent.nameBlock.height
        #expect(abs((above.anchor.y - below.anchor.y) - blockHeight) < 0.01)
    }

    @Test func everyKindRendersSomethingAndCentresOnItsAnchor() {
        let cache = PinBitmapCache()
        let kinds: [PinContent] = [
            PinContent(kind: .saved(symbol: "mountain.2", ownSpot: false)), PinContent(kind: .saved(symbol: "mappin", ownSpot: true)),
            PinContent(kind: .dropped, isSelected: true, name: "Dropped pin"),
            PinContent(kind: .stop(number: 7, role: .stop, otherDay: false), isSelected: true, name: "Delicate Arch"),
            PinContent(kind: .stop(number: 4, role: .stop, otherDay: true)), PinContent(kind: .stop(number: 1, role: .lodging, otherDay: false)),
            PinContent(kind: .stop(number: 1, role: .start, otherDay: false)),
            PinContent(kind: .cluster(.result, count: 12, bestScore: 80)), PinContent(kind: .cluster(.saved, count: 3, bestScore: nil)),
            PinContent(kind: .stopCluster(StopClusterLabel(numbers: [3, 4, 5], hasLodging: false, hasStart: false), otherDay: false)),
            PinContent(kind: .stopCluster(StopClusterLabel(numbers: [2, 5, 7, 9], hasLodging: true, hasStart: false), otherDay: true)),
            PinContent(kind: .stopCluster(StopClusterLabel(numbers: [], hasLodging: true, hasStart: true), otherDay: false)),
            PinContent(kind: .legLabel(text: "1 h 28 min", flag: .tight, flagText: "Tight")), PinContent(kind: .legLabel(text: "28 min", flag: nil, flagText: nil)),
            PinContent(kind: .legDirection(bearing: 45)), PinContent(kind: .lightLabel(text: "7:24 AM · 119° ESE", window: .goldenMorning)),
        ]
        for content in kinds {
            let pin = cache.pin(for: key(content))
            #expect(pin.image.size.width >= 16 && pin.image.size.height >= 16, "\(content.reuseIdentifier)")
            #expect(pin.anchor.x > 0 && pin.anchor.y > 0)
        }
        #expect(cache.count == kinds.count)
    }

    @Test func aWideLabelsWidthComesFromItsText() {
        let cache = PinBitmapCache()
        let short = cache.pin(for: key(PinContent(kind: .legLabel(text: "9 min", flag: nil, flagText: nil))))
        let long = cache.pin(for: key(PinContent(kind: .legLabel(text: "1 h 28 min", flag: .doesNotFit, flagText: "Does not fit"))))
        #expect(long.image.size.width > short.image.size.width)
        #expect(abs(short.image.size.height - (PinMetrics.labelHeight + 8)) < 1)
    }

    /// P9, labelled for what it is: the mean time to render a new pin image in this process. `ImageRenderer` on this Mac, a
    /// test build (the line says which); the budget is for Release on a device.
    @Test func measureTheFirstRenderOfNewPinImages() {
        let cache = PinBitmapCache()
        for score in 0...100 { _ = cache.pin(for: key(result(score: score), scale: 3)) }
        let s = cache.statistics
        print("map-measure: P9 pin first render (\(BuildKind.name) test build, \(Self.platform), 101 distinct images, scale 3): mean \(String(format: "%.2f", s.averageRenderMilliseconds)) ms; budget 2 ms is for Release on a device")
        #expect(s.renders == 101)
        #expect(s.averageRenderMilliseconds < 25)   // a loose guard against a pathological render, not the budget
    }

    static var platform: String {
        #if canImport(UIKit)
        "iOS simulator"
        #else
        "macOS"
        #endif
    }

    static func pixelDigest(_ pin: RenderedPin) -> Int {
        #if canImport(UIKit)
        guard let cg = pin.image.cgImage else { return 0 }
        #else
        var rect = CGRect(origin: .zero, size: pin.image.size)
        guard let cg = pin.image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return 0 }
        #endif
        guard let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return 0 }
        var hash = 1469598103934665603
        for i in stride(from: 0, to: CFDataGetLength(data), by: 7) { hash = (hash ^ Int(bytes[i])) &* 1099511628211 }
        return hash
    }
}
