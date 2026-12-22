import CoreGraphics
import Foundation
import MapKit
import SwiftUI
import Testing
@testable import IterScreens

#if canImport(AppKit)
private struct EmbeddedMap: NSViewRepresentable {
    func makeNSView(context: Context) -> MKMapView { MKMapView() }
    func updateNSView(_ view: MKMapView, context: Context) {}
}
#else
private struct EmbeddedMap: UIViewRepresentable {
    func makeUIView(context: Context) -> MKMapView { MKMapView() }
    func updateUIView(_ view: MKMapView, context: Context) {}
}
#endif

/// A reference never holds a map provider's pixels. A test that draws a MapKit view says so with `ignoresMapKit: true`: the comparison
/// paints those rectangles over in both images, and recording writes them as ONE flat grey (`Snapshot.recordedMapGrey`), not whatever
/// MapKit had drawn at that moment (Apple's tiles, or its grid placeholder). The comparison's own paint (magenta) is not what is written.
/// Every test points the helper at a throw-away folder and gives it the record switch as an argument, so none touches `Design/snapshots`.
@MainActor @Suite("Snapshot harness: recording a view that holds MapKit", .serialized) struct MapKitRecordingTests {
    private let size = CGSize(width: 80, height: 80)

    private var view: some View {
        VStack(spacing: 0) {
            Color.white.frame(height: 16)
            EmbeddedMap().frame(width: 48, height: 40)
            Color.white.frame(height: 24)
        }
    }

    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("IterMapKitRecording-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func recordingWithIgnoresMapKitWritesOneFlatGreyWhereTheMapIs() async throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await Snapshot.assertMatches(view, name: "with-map", size: size, ignoresMapKit: true, referencesIn: dir, records: true)
        let grey = Snapshot.recordedMapGrey
        #expect(grey.r == grey.g && grey.g == grey.b, "a grey")
        for appearance in SnapshotAppearance.allCases {
            let rects = try await Snapshot.render(view, appearance: appearance, size: size).mapKitRects
            #expect(rects.count == 1, "the render found the map view (\(appearance.rawValue)): \(rects)")
            let file = try #require(PNG.image(at: Snapshot.referenceURL(name: "with-map", appearance: appearance, in: dir)))
            let pixels = try #require(Pixels(file))
            var values = Set<[Int]>(), count = 0
            for rect in rects {
                for y in Int(rect.minY)..<Int(rect.maxY) {
                    for x in Int(rect.minX)..<Int(rect.maxX) { let p = pixels.rgba(x, y); values.insert([p.r, p.g, p.b, p.a]); count += 1 }
                }
            }
            #expect(count > 1000, "\(count) pixels of the map's rectangle were read")
            #expect(values == [[grey.r, grey.g, grey.b, 255]], "every pixel of the map's rectangle is the one grey; found \(values.prefix(5))")
            let corner = pixels.rgba(2, 2)
            #expect((corner.r, corner.g, corner.b) == (255, 255, 255), "outside the map the render is kept as drawn")
        }
    }

    @Test func aLaterPlainComparisonAgainstThatFilePasses() async throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await Snapshot.assertMatches(view, name: "with-map", size: size, ignoresMapKit: true, referencesIn: dir, records: true)
        try await Snapshot.assertMatches(view, name: "with-map", size: size, ignoresMapKit: true, referencesIn: dir, records: false)
    }

    @Test func theComparisonStillPaintsMagentaAndTheRecordingPaintsGrey() throws {
        let rect = CGRect(x: 2, y: 3, width: 4, height: 5)
        let white = try #require(CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue).map { ctx -> CGImage in
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 10)); return ctx.makeImage()!
        })
        let compared = try #require(Pixels(Snapshot.painted(white, over: [rect]))).rgba(3, 4)
        #expect((compared.r, compared.g, compared.b) == (255, 0, 255), "the comparison's paint is unchanged")
        let recorded = try #require(Pixels(Snapshot.painted(white, over: [rect], fill: Snapshot.recordedMapGreyColor))).rgba(3, 4)
        #expect((recorded.r, recorded.g, recorded.b) == (Snapshot.recordedMapGrey.r, Snapshot.recordedMapGrey.g, Snapshot.recordedMapGrey.b))
    }
}
