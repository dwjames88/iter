import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// What a fit centres is the ink: a selected pin's name counts at its own laid-out width, up to its 160 pt cap, and not at the width
/// its bitmap reserves for it (DESIGN.md 3.6 "A fit is solved", R10-8; REVIEW-5 R5-S4: Go's content sat 29 pt right of centre, because
/// Mesa Arch's bitmap is 172 pt wide for a name that is 54).
@MainActor
@Suite(.serialized) struct CameraInkHostTests {
    typealias Host = CameraFramingHostTests.Host
    let base = CameraFramingHostTests()

    /// Where a bitmap has ink, by looking at its pixels: the columns whose alpha is at least a quarter, as points from the image's left
    /// edge. The truth the fit's own arithmetic (`RenderedPin.inkInset`) is held to; it counts the name's halo as ink, which is what the
    /// owner sees.
    static func inkColumns(of pin: RenderedPin) -> ClosedRange<Double>? {
        #if canImport(UIKit)
        guard let cg = pin.image.cgImage else { return nil }
        #else
        var rect = CGRect(origin: .zero, size: pin.image.size)
        guard let cg = pin.image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        #endif
        let (w, h) = (cg.width, cg.height)
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data else { return nil }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var first: Int?, last: Int?
        for x in 0..<w {
            for y in 0..<h where bytes[(y * w + x) * 4 + 3] >= 64 {
                if first == nil { first = x }
                last = x
                break
            }
        }
        guard let first, let last else { return nil }
        let perPoint = Double(w) / Double(pin.image.size.width)
        return (Double(first) / perPoint)...(Double(last + 1) / perPoint)
    }

    /// Go's fit on the phone with the small sheet, the next stop selected and named: the stop's picture and you.
    func goHost(name: String) -> (h: Host, stop: StopPin, you: Coordinate) {
        let h = Host(size: base.phone, insets: base.phoneInsets(), systemSafeArea: CameraFramingHostTests.phoneSafeArea)
        let you = Coordinate(latitude: 38.5733, longitude: -109.5498)
        let next = Coordinate(latitude: 38.4708, longitude: -109.7405)   // about 20 km away
        let tripID = UUID()
        let stop = StopPin(tripID: tripID, stopID: UUID(), coordinate: next, name: name, number: 4, role: .stop, day: 0)
        h.session.layers.trip = TripLayer(tripID: tripID, activeDay: 0, stops: [stop], legs: [])
        h.session.layers.go = GoLayer(you: you, nextStop: next)
        h.session.select(stop.selection, from: .panel)
        h.session.goStarted()
        _ = h.session.goPositionChanged(you: you, nextStop: next, now: Date(timeIntervalSinceReferenceDate: 1000))
        h.run()
        return (h, stop, you)
    }

    /// The union of what is drawn of the selected stop, as ink, and the point `you` stands on, in the view's points.
    func inkUnion(_ h: Host, stop: StopPin, you: Coordinate) -> (union: CGRect, stopInk: CGRect)? {
        guard let frame = h.controller.drawnFrames(requiredOnly: false).first(where: { $0.id == "stop:\(stop.stopID.uuidString)" }),
              let annotation = h.controller.annotations["stop:\(stop.stopID.uuidString)"],
              let columns = Self.inkColumns(of: h.controller.renderedPin(for: annotation.spec.content)) else { return nil }
        let ink = CGRect(x: frame.frame.minX + columns.lowerBound, y: frame.frame.minY, width: columns.upperBound - columns.lowerBound, height: frame.frame.height)
        let p = h.controller.mapView.convert(MapKitBridge.coordinate(you), toPointTo: h.controller.mapView)
        return (ink.union(CGRect(x: p.x, y: p.y, width: 0, height: 0)), ink)
    }

    // MARK: R5-S4

    @Test func goCentresTheInkOfItsFitAndNotTheBlockTheNameIsReservedIn() throws {
        let (h, stop, you) = goHost(name: "Mesa Arch")
        defer { h.close() }
        let measured = try #require(inkUnion(h, stop: stop, you: you))
        let area = h.area
        print("camera-ink: Go, small sheet: the stop's ink \(measured.stopInk), with you \(measured.union), framing area \(area): off centre \(measured.union.midX - area.midX) pt")
        #expect(abs(measured.union.midX - area.midX) <= 2.5, "the ink of the next stop and you are \(measured.union.midX - area.midX) pt off the middle of the framing area")
        // The room is on the ink too: 40 pt from the framing area's left and right edges, whichever the zoom decides.
        let room = h.room.insetBy(dx: -2.5, dy: 0)
        #expect(room.minX <= measured.union.minX && measured.union.maxX <= room.maxX, "the ink \(measured.union) is inside the room \(h.room)")
    }

    @Test func aNameWiderThanTheBlockIsStillCountedAtTheBlock() throws {
        let (h, stop, you) = goHost(name: "Dead Horse Point State Park Overlook and Visitor Centre Trailhead")
        defer { h.close() }
        let measured = try #require(inkUnion(h, stop: stop, you: you))
        #expect(abs(measured.union.midX - h.area.midX) <= 2.5, "\(measured.union.midX - h.area.midX) pt off the middle")
        #expect(measured.stopInk.width >= 120, "the long name fills its block: \(measured.stopInk.width) pt")
    }
}

// MARK: The ink inset, without a map

@MainActor
@Suite struct PinInkTests {
    func stop(name: String?, selected: Bool = true, above: Bool = false) -> PinContent {
        PinContent(kind: .stop(number: 4, role: .stop, otherDay: false), isSelected: selected, name: name, nameAbove: above)
    }

    func render(_ content: PinContent, bucket: PinEnvironment.SizeBucket = .standard) -> RenderedPin {
        PinBitmapCache.render(PinBitmapKey(content: content, environment: PinEnvironment(scheme: .light, increasedContrast: false, sizeBucket: bucket, scale: 3)))
    }

    /// The rule, as arithmetic: the bitmap is as wide as the wider of the body and the 160 pt block, with 6 pt of padding each side
    /// when selected; the ink as wide as the wider of the body with its padding and the name as it is laid out, up to the block, with
    /// its 1 pt halo each side. What is left over is split between the two sides.
    @Test func theInsetIsHalfWhatTheBlockReservesBeyondTheNamesOwnInk() {
        let content = stop(name: "Mesa Arch")                      // a circle 36 wide, 48 with its padding, in a block 160 wide: a bitmap 172 wide
        #expect(content.inkInset(nameWidth: 54) == 58, "(172 - (54 + 2)) / 2")
        #expect(content.inkInset(nameWidth: 160) == 5, "a name that fills the block: (172 - 162) / 2, the padding less its halo")
        #expect(content.inkInset(nameWidth: 400) == 5, "and a name past the block is the block")
        #expect(content.inkInset(nameWidth: 10) == 62, "a name narrower than the body counts as the body with its padding: (172 - 48) / 2")
        #expect(content.inkInset(nameWidth: nil) == 0)
        #expect(stop(name: nil, selected: false).inkInset(nameWidth: 54) == 0, "an unselected pin has no name block")
        let plate = PinContent(kind: .result(.init(score: 55, window: .goldenMorning, timeText: "7:23 AM", lowConfidence: false, saved: false)),
                               isSelected: true, name: "Dead Horse Point")
        #expect(plate.inkInset(nameWidth: 90) == 16, "a selected plate is 128 wide, 140 with its padding: (172 - 140) / 2 for a name narrower than it")
        #expect(plate.inkInset(nameWidth: 140) == 15, "(172 - 142) / 2: the name with its halo is just wider than the plate")
        #expect(plate.inkInset(nameWidth: 150) == 10)
    }

    @Test func aNamesLaidOutWidthIsItsOwnAndNeverMoreThanTheBlock() {
        let short = PinArtwork.laidOutNameWidth("Mesa Arch"), longer = PinArtwork.laidOutNameWidth("Dead Horse Point")
        print("camera-ink: laid-out widths: Mesa Arch \(short), Dead Horse Point \(longer), a wrapped name \(PinArtwork.laidOutNameWidth("Dead Horse Point State Park Overlook")), a very long one \(PinArtwork.laidOutNameWidth(String(repeating: "Canyonlands ", count: 12)))")
        #expect(short > 30 && short < 80 && longer > short)
        let truncated = PinArtwork.laidOutNameWidth(String(repeating: "Canyonlands ", count: 12))
        #expect(truncated > 150 && truncated <= PinContent.nameBlock.width, "truncated at the block, with its ellipsis: \(truncated)")
        let wrapped = PinArtwork.laidOutNameWidth("Dead Horse Point State Park Overlook")
        #expect(wrapped <= PinContent.nameBlock.width && wrapped > longer, "two lines: the wider one")
    }

    /// The truth for the arithmetic: the pixels. The bitmap's ink, columns with a quarter alpha or more, starts where the inset says,
    /// within a point (the glyphs' side bearings are the difference).
    @Test func theInsetMatchesWhereTheBitmapActuallyHasInk() throws {
        for name in ["Mesa Arch", "Dead Horse Point", "Delicate Arch Viewpoint"] {
            for (bucket, factor) in [(PinEnvironment.SizeBucket.standard, 1.0), (.large, 1.25)] {
                let pin = render(stop(name: name), bucket: bucket)
                let columns = try #require(CameraInkHostTests.inkColumns(of: pin))
                let width = Double(pin.image.size.width)
                print("camera-ink: \(name), \(bucket): bitmap \(width) pt, inset \(pin.inkInset), ink \(columns.lowerBound) to \(columns.upperBound)")
                #expect(abs(columns.lowerBound - Double(pin.inkInset)) <= 1.0 * factor, "\(name): ink starts at \(columns.lowerBound), the inset says \(pin.inkInset)")
                #expect(abs((width - columns.upperBound) - Double(pin.inkInset)) <= 1.0 * factor, "\(name): ink ends \(width - columns.upperBound) from the edge, the inset says \(pin.inkInset)")
                #expect(pin.inkLeft == pin.anchor.x - pin.inkInset && pin.inkRight == pin.image.size.width - pin.anchor.x - pin.inkInset)
            }
        }
    }

    @Test func anUnselectedPinAndAFullWidthNameHaveNoInset() {
        #expect(render(stop(name: nil, selected: false)).inkInset == 0)
        let full = render(stop(name: String(repeating: "Canyonlands ", count: 12)))
        #expect(full.inkInset > 3 && full.inkInset < 12, "a name that fills the block (the ellipsis ends it a little short, by 3 pt on the Mac and 8 on iOS) leaves little: \(full.inkInset)")
        let cluster = PinContent(kind: .cluster(.result, count: 3, bestScore: 58))
        #expect(render(cluster).inkInset == 0)
    }
}
