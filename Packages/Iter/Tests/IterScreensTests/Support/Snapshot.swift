import CoreGraphics
import Darwin
import MapKit
import Foundation
import SwiftUI
import Testing
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - Offscreen snapshot harness (package tests, no host app)
//
// Ported from the old app's test support. Goal: PNGs of SwiftUI views with NO visible window, NO focus change and
// NO Screen Recording permission, so never ScreenCaptureKit or CGWindowList.
//
// macOS (xctest bundle, no app): `NSApplication.shared` is created with the `.prohibited` activation policy (never
// activates, never fronts). The view is hosted in a borderless window at (-30000, -30000) that is ordered back, never
// key or main, ignores the mouse and is closed after the render. The window's frame-view layer is drawn with
// `CALayer.render(in:)` (faithful for SwiftUI; `cacheDisplay` draws dark text black). Layers that sample the window
// server (backdrop, portal, SDF glass) and vibrancy compositing filters do not survive that, so `repair` swaps them
// for flat equivalents on the throw-away window before the render. See the findings in HarnessTests.swift.
//
// iOS: a `UIWindow` that is never made key, hosting a `UIHostingController`, drawn with `drawHierarchy`.

enum SnapshotAppearance: String, CaseIterable, Sendable {
    case light, dark
}

/// How a render treats scroll bars. The references were recorded with overlay scrollers, which macOS draws over the content and gives no
/// room. A Mac that prefers the legacy style (a mouse is connected, or "Show scroll bars" is "Always") gives every scroll view whose
/// content overflows a gutter 17 pt wide, so everything in it lays out narrower and the trailing column sits 17 pt left of its reference:
/// three Panel references failed that way on 2026-12-21 (17,274 pixels each, the count this harness reproduces below). SwiftUI reads
/// `NSScroller.preferredScrollerStyle` itself when it lays a scroll view out, so setting each `NSScrollView` to overlay, switching its
/// scrollers off, or hiding the indicators does not move the layout back (all three tried, in `ScrollerStyleTests`' history); only the
/// preferred style does. So every render is told, for its own length, that the machine prefers overlay scrollers. iOS draws its scroll
/// indicators over the content and has nothing to tell.
struct ScrollerBehaviour: Sendable {
    enum Style: Sendable { case overlay, legacy }
    /// The render's scroll views are told the machine prefers overlay scrollers (the default). Off only in a test that shows what the
    /// machine's own preference does.
    var forcesOverlay = true
    /// Makes the render's scroll views see this as the machine's preferred style, as if the Mac preferred it. Only the test process is
    /// affected and only while the render runs; the system setting is never touched. macOS only.
    var simulatedMachineStyle: Style?

    static let machine = ScrollerBehaviour()
    static func simulating(_ style: Style, forcesOverlay: Bool = true) -> ScrollerBehaviour {
        ScrollerBehaviour(forcesOverlay: forcesOverlay, simulatedMachineStyle: style)
    }
}

/// A FIFO async mutex on the main actor (see `Snapshot.image`), and a process-wide one on top.
///
/// Why the file lock: `swift test` runs every test target in ONE process, and three copies of this harness exist
/// (IterUITests, IterScreensTests `Snapshot`, and `GoSnapshotHarness`). A per-copy lock only serialised renders within
/// its own copy, so a sidebar render from one target interleaved with a builder render from another: several
/// off-screen windows at the same spot, shared first-responder, display and CATransaction state, which moved text by a
/// pixel or two (the `SidebarSnapshotTests.parts` and `TripBuilderSnapshotTests.stopCard` flakes, only under a full run).
/// Every copy now takes the same `flock` on one file in the temp folder, polled with short sleeps so the main actor is
/// never blocked. The file name carries the process id, so two `swift test` runs at once never wait for each other.
@MainActor
final class RenderLock {
    static let shared = RenderLock()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var descriptor: Int32 = -1

    func acquire() async {
        if busy { await withCheckedContinuation { waiters.append($0) } } else { busy = true }
        // This copy's turn. Now the process-wide one.
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("iter-snapshot-render-\(getpid()).lock").path
        let fd = open(path, O_CREAT | O_RDWR, 0o666)
        guard fd >= 0 else { return }
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            try? await Task.sleep(for: .milliseconds(20))
        }
        descriptor = fd
    }

    func release() {
        if descriptor >= 0 { flock(descriptor, LOCK_UN); close(descriptor); descriptor = -1 }
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
    }
}

enum SnapshotError: Error { case render, png, noRepoRoot }

/// A finished render: the picture, and where the MapKit views of the view tree sit in it (pixel rectangles of `image`, origin top-left).
struct Rendering {
    var image: CGImage
    var mapKitRects: [CGRect] = []
}

@MainActor
enum Snapshot {
    /// Pixels per point of every PNG.
    static let defaultScale: CGFloat = 2

    // MARK: Public API

    /// Renders `view` in a `size`-point frame. `background` (default: the platform window/system background) fills
    /// behind the view. Resolves in the given appearance. Settles layout before capturing.
    static func image(_ view: some View, appearance: SnapshotAppearance, size: CGSize,
                      scale: CGFloat = defaultScale, background: Color? = nil,
                      settle: Duration = .milliseconds(800), scrollers: ScrollerBehaviour = .machine) async throws -> CGImage {
        try await render(view, appearance: appearance, size: size, scale: scale, background: background, settle: settle, scrollers: scrollers).image
    }

    /// `image`, with what the render found out about itself (where its MapKit views are).
    static func render(_ view: some View, appearance: SnapshotAppearance, size: CGSize,
                       scale: CGFloat = defaultScale, background: Color? = nil,
                       settle: Duration = .milliseconds(800), scrollers: ScrollerBehaviour = .machine) async throws -> Rendering {
        let content = view
            .frame(width: size.width, height: size.height)
            .background { background }
            .environment(\.colorScheme, appearance == .dark ? .dark : .light)
            .environment(\.rendersFieldsAsText, true)
            #if os(macOS)
            // The offscreen window is never key, and an inactive window draws prominent buttons and selection grey. Render controls as
            // they look in the focused window.
            .environment(\.controlActiveState, .key)
            #endif
        // One render at a time. Swift Testing runs the snapshot tests concurrently on the main actor and each render
        // suspends (settle sleeps), so renders interleaved: several off-screen windows at the same spot, shared
        // first-responder, display and CATransaction state. That moved text (the search placeholder) and layout between
        // runs: the cause of the flake. The lock makes each render run alone.
        await RenderLock.shared.acquire()
        defer { RenderLock.shared.release() }
        return try await renderBackend(AnyView(content), appearance: appearance, size: size, scale: scale, settle: settle, scrollers: scrollers)
    }

    /// What the machine prefers, for the failure message of a reference mismatch, so the next drift names its cause: on a Mac the scroller
    /// style (the renders keep it out of their layout either way, so a legacy machine alone no longer moves a reference).
    static var machineNote: String {
        #if canImport(AppKit)
        return "machine scroll bars: \(NSScroller.preferredScrollerStyle == .legacy ? "legacy" : "overlay")"
        #else
        return "machine: iOS, scroll indicators overlay the content"
        #endif
    }

    /// The record switch, `ITER_SNAPSHOT_RECORD=1`: the one switch every snapshot helper reads. It writes every reference the run touches,
    /// over what is there, so look at the pictures first and run only the suite that needs it.
    static var isRecording: Bool { ProcessInfo.processInfo.environment["ITER_SNAPSHOT_RECORD"] == "1" }

    /// Compares against the reference PNG. A reference that is missing is a failure and nothing is written: record it with
    /// `ITER_SNAPSHOT_RECORD=1` and a narrow filter (the message says so), then open the picture before committing it.
    /// On a mismatch beyond tolerance: `Issue.record` with the folder holding the actual render and the diff image.
    /// `referencesIn` and `records` are for this harness's own tests (a throw-away folder, the switch without touching the process's
    /// environment); a test of anything else leaves both alone.
    /// `compares: false` renders and records the same way but never fails on a difference. Only for a render that is not the
    /// same twice (the saved-places lists, see `LibrarySnapshotTests`); say why at the call.
    ///
    /// `ignoresMapKit: true` leaves the pixels of MapKit views out of the comparison (the rectangles are painted over in both images; the
    /// files written on a failure are the unpainted ones) and out of a recording (the file holds `recordedMapGrey` there). For a view that shows live imagery, the Find card's satellite picture: MapKit
    /// draws Apple's tiles after a delay no test controls, so a capture sees the tile or MapKit's grid placeholder. Seen on 2026-12-21: about
    /// 1 s after the view appears on a quiet process, and not by the capture (1.3 s) when the whole `IterScreensTests` bundle runs while the
    /// display sleeps; the same picture then changes again about 3.6 s later. The rest of the card is compared as usual.
    static func assertMatches(_ view: some View, name: String, size: CGSize, background: Color? = nil,
                              tolerance: ImageDiff = ImageDiff(), compares: Bool = true, ignoresMapKit: Bool = false,
                              referencesIn folder: URL? = nil, records: Bool = Snapshot.isRecording,
                              announce: (String) -> Void = { print($0) },
                              sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for appearance in SnapshotAppearance.allCases {
            let rendering = try await render(view, appearance: appearance, size: size, background: background)
            let actual = rendering.image
            let ignored = ignoresMapKit ? rendering.mapKitRects : []
            let url = referenceURL(name: name, appearance: appearance, in: folder)
            if records {
                // A view that holds MapKit is written with the map's rectangle one flat grey, never the pixels MapKit drew.
                try write(painted(actual, over: ignored, fill: recordedMapGreyColor), to: url)
                if let line = recordedAnnouncement(url, folder: folder) { announce(line) }
                continue
            }
            guard let reference = PNG.image(at: url) else {
                Issue.record("No reference for \(name)-\(appearance.rawValue) at \(url.path). Record with ITER_SNAPSHOT_RECORD=1.", sourceLocation: sourceLocation)
                continue
            }
            if !compares { continue }
            let result = tolerance.compare(painted(actual, over: ignored), painted(reference, over: ignored))
            result.reportCount("\(name)-\(appearance.rawValue)")
            if result.passed { continue }
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("IterSnapshotFailures/\(name)-\(appearance.rawValue)-\(UUID().uuidString.prefix(8))", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? write(actual, to: dir.appendingPathComponent("actual.png"))
            try? write(reference, to: dir.appendingPathComponent("reference.png"))
            if let diff = result.diffImage { try? write(diff, to: dir.appendingPathComponent("diff.png")) }
            Issue.record("Snapshot \(name)-\(appearance.rawValue) differs from reference: \(result.summary). Files in \(dir.path)",
                         sourceLocation: sourceLocation)
        }
    }

    /// What a recorded reference holds where a MapKit view was: one flat grey, sRGB 128, 128, 128. A reference never holds a map provider's
    /// pixels (Apple's tiles, or MapKit's grid placeholder), and the next person to record does not write them either. The comparison paints
    /// those rectangles magenta in both images (`painted`'s default); this grey is only what the file holds.
    static let recordedMapGrey = (r: 128, g: 128, b: 128)
    static var recordedMapGreyColor: CGColor {
        CGColor(srgbRed: CGFloat(recordedMapGrey.r) / 255, green: CGFloat(recordedMapGrey.g) / 255, blue: CGFloat(recordedMapGrey.b) / 255, alpha: 1)
    }

    /// `image` with `rects` (pixels, origin top-left) filled with one flat colour (`fill`, magenta by default); `image` itself when there are none.
    static func painted(_ image: CGImage, over rects: [CGRect], fill: CGColor = CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)) -> CGImage {
        guard !rects.isEmpty,
              let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        ctx.setFillColor(fill)
        for r in rects { ctx.fill(CGRect(x: r.minX, y: CGFloat(image.height) - r.maxY, width: r.width, height: r.height)) }
        return ctx.makeImage() ?? image
    }

    // MARK: Files

    static var suffix: String {
        #if canImport(UIKit)
        return "-ios"
        #else
        return ""
        #endif
    }

    /// `<repo>/Design/snapshots/rebuild`, found by walking up from this file until a folder holds `Design` and `Packages`.
    static var referenceDirectory: URL {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<10 {
            let fm = FileManager.default
            if fm.fileExists(atPath: dir.appendingPathComponent("Design").path),
               fm.fileExists(atPath: dir.appendingPathComponent("Packages").path) {
                return dir.appendingPathComponent("Design/snapshots/rebuild/screens", isDirectory: true)
            }
            dir.deleteLastPathComponent()
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("IterSnapshots", isDirectory: true)
    }

    static func referenceURL(name: String, appearance: SnapshotAppearance, in folder: URL? = nil) -> URL {
        (folder ?? referenceDirectory).appendingPathComponent("\(name)\(suffix)-\(appearance.rawValue).png")
    }

    /// The line a recording prints, or nil. Only a recording into the real reference folder (`folder == nil`) says "Snapshot: recorded":
    /// a test of this harness records into a throw-away folder it gives by argument, and `scripts/test-ios-package.sh` fails any run whose
    /// log holds that line while no ITER_*RECORD* variable is 1 (it reads the line as a reference recorded unasked), so a correct run of the
    /// harness's own tests would fail the simulator script.
    static func recordedAnnouncement(_ url: URL, folder: URL?) -> String? {
        folder == nil ? "Snapshot: recorded \(url.path)" : nil
    }

    static func write(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = PNG.data(image) else { throw SnapshotError.png }
        try data.write(to: url)
    }
}

// MARK: - macOS backend

#if canImport(AppKit)

extension Snapshot {
    @MainActor private static var keepAlive: [(NSWindow, NSView)] = []

    fileprivate static func renderBackend(_ view: AnyView, appearance: SnapshotAppearance, size: CGSize,
                                          scale: CGFloat, settle: Duration, scrollers: ScrollerBehaviour) async throws -> Rendering {
        // What the render's scroll views are told the machine prefers holds for this render only; the render lock keeps every other one out.
        ScrollerStyleOverride.set(machine: scrollers.simulatedMachineStyle, forced: scrollers.forcesOverlay ? .overlay : nil)
        defer { ScrollerStyleOverride.set(machine: nil, forced: nil) }
        // An xctest bundle has no app. A prohibited app never shows a Dock icon, never activates, never fronts.
        let app = NSApplication.shared
        if app.activationPolicy() != .prohibited { app.setActivationPolicy(.prohibited) }
        await ScrollerStyleOverride.prime()

        let nsAppearance = NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)!
        let rect = NSRect(origin: .zero, size: size)
        let window = OffscreenWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.appearance = nsAppearance
        let host = NSHostingView(rootView: view)
        host.appearance = nsAppearance
        window.contentView = host
        // MapKit views deadlock in `-[VKMapView dealloc]` (a dispatch_sync to the main loop) when they die inside a test run, so
        // every hosting window and view lives until the process ends. Offscreen renders are small and few.
        keepAlive.append((window, host))
        window.setFrame(NSRect(x: -30_000, y: -30_000, width: size.width, height: size.height), display: false)
        window.orderBack(nil)
        defer { window.orderOut(nil); window.close() }

        try await settleLayout(window: window, host: host, appearance: nsAppearance, settle: settle)
        let frameView: NSView = window.contentView?.superview ?? host
        var image: CGImage?
        nsAppearance.performAsCurrentDrawingAppearance {
            frameView.layoutSubtreeIfNeeded()
            if ProcessInfo.processInfo.environment["ITER_SNAPSHOT_DUMP"] == "1", let layer = frameView.layer { dump(layer, 0) }
            if let layer = frameView.layer, ProcessInfo.processInfo.environment["ITER_SNAPSHOT_NOREPAIR"] != "1" { repair(layer) }
            image = capture(frameView, size: size, scale: scale)
        }
        guard let image else { throw SnapshotError.render }
        return Rendering(image: image, mapKitRects: mapKitRects(in: host, within: frameView, size: size, scale: scale))
    }

    /// The MapKit views of a render as pixel rectangles of the captured image (origin top-left), rounded outwards.
    private static func mapKitRects(in host: NSView, within frameView: NSView, size: CGSize, scale: CGFloat) -> [CGRect] {
        func collect(_ v: NSView) -> [NSView] {
            var out: [NSView] = v is MKMapView ? [v] : []
            for sub in v.subviews { out += collect(sub) }
            return out
        }
        return collect(host).compactMap { map -> CGRect? in
            guard !map.isHidden, map.bounds.width > 0, map.bounds.height > 0 else { return nil }
            let r = frameView.convert(map.bounds, from: map)
            let top = frameView.isFlipped ? r.minY : size.height - r.maxY
            let x0 = (r.minX * scale).rounded(.down), y0 = (top * scale).rounded(.down)
            let x1 = (r.maxX * scale).rounded(.up), y1 = ((top + r.height) * scale).rounded(.up)
            return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }
    }

    private static func settleLayout(window: NSWindow, host: NSView, appearance: NSAppearance, settle: Duration) async throws {
        func pass() {
            appearance.performAsCurrentDrawingAppearance {
                host.layoutSubtreeIfNeeded()
                window.contentView?.superview?.layoutSubtreeIfNeeded()
                window.display()
                CATransaction.flush()
            }
        }
        pass()
        try await Task.sleep(for: settle)
        pass()
        // Stable pixels, not a stable layer tree: AppKit text fields (the search field's placeholder) and lists move
        // their text after the layer frames stop changing, and under load (a full parallel run) that happens late, so a
        // capture taken on an unchanged layer tree can still catch the earlier position. Wait until three consecutive
        // renders of the (unrepaired) layer tree are byte-identical, for at most about 6 seconds.
        var last = -1, stableRuns = 0
        for _ in 0..<120 {
            try await Task.sleep(for: .milliseconds(50))
            pass()
            let signature = layerSignature(host.layer) &* 31 &+ pixelSignature(of: window.contentView?.superview ?? host, appearance: appearance)
            if signature == last { stableRuns += 1; if stableRuns >= 6 { break } } else { stableRuns = 0 }
            last = signature
        }
    }

    /// A hash of what the layer tree draws right now (before `repair`, so it is only compared with itself).
    private static func pixelSignature(of view: NSView, appearance: NSAppearance) -> Int {
        let scale: CGFloat = 1
        let pw = Int(view.bounds.width * scale), ph = Int(view.bounds.height * scale)
        guard pw > 0, ph > 0, let layer = view.layer,
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return 0 }
        appearance.performAsCurrentDrawingAppearance { layer.render(in: ctx) }
        var h = Hasher()
        h.combine(bytes: UnsafeRawBufferPointer(start: data, count: pw * 4 * ph))
        return h.finalize()
    }

    private static func layerSignature(_ layer: CALayer?) -> Int {
        guard let layer else { return 0 }
        var h = Hasher()
        h.combine(NSStringFromRect(layer.frame))
        h.combine(layer.contents != nil)
        h.combine(layer.isHidden)
        for s in layer.sublayers ?? [] { h.combine(layerSignature(s)) }
        return h.finalize()
    }

    /// Debug aid: `ITER_SNAPSHOT_DUMP=1` prints the layer tree before the repair.
    private static func dump(_ l: CALayer, _ depth: Int) {
        let cf = l.compositingFilter.map { " cf=\($0)" } ?? ""
        print(String(repeating: "  ", count: depth) + "\(type(of: l)) \(l.frame) hidden=\(l.isHidden) contents=\(l.contents != nil)\(cf)")
        for c in l.sublayers ?? [] { dump(c, depth + 1) }
    }

    private static func capture(_ frameView: NSView, size: CGSize, scale: CGFloat) -> CGImage? {
        let pw = Int(size.width * scale), ph = Int(size.height * scale)
        guard let layer = frameView.layer,
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Opaque base: a bare window has no background of its own and the PNG must never be transparent.
        ctx.setFillColor(NSColor.windowBackgroundColor.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        ctx.scaleBy(x: scale, y: scale)
        layer.render(in: ctx)
        return ctx.makeImage()
    }

    // Layer-tree repair, trimmed from the app harness to what component-sized views need.
    private static func repair(_ l: CALayer) {
        if l.isHidden { return }
        let className = String(describing: type(of: l))
        // Layers that sample the window server's backdrop render opaque white offscreen and would cover content.
        if className == "CABackdropLayer" || className == "CAPortalLayer" || className == "PortalLayer" {
            l.isHidden = true
            return
        }
        let compositing = l.compositingFilter.map { String(describing: $0) }
        l.filters = nil
        l.backgroundFilters = nil
        l.compositingFilter = nil
        if l.delegate is NSVisualEffectView {
            l.isHidden = true
            insertFill(below: l, color: NSColor.labelColor.withAlphaComponent(0.12).cgColor, radius: 8)
            return
        }
        if let compositing, l.bounds.width > 0, l.bounds.height > 0 {
            if compositing == "plusL" || compositing == "plusD", let mask = alphaMask(of: l) {
                insertFill(below: l, color: NSColor.labelColor.cgColor, mask: mask)
                l.isHidden = true
                return
            }
            if className == "ImageLayer", let contents = l.contents {
                let mask = CALayer()
                mask.frame = l.bounds
                mask.contents = contents
                mask.contentsScale = l.contentsScale
                mask.contentsGravity = l.contentsGravity
                l.contents = nil
                l.backgroundColor = NSColor.secondaryLabelColor.cgColor
                l.mask = mask
                return
            }
        }
        for c in l.sublayers ?? [] { repair(c) }
    }

    private static func insertFill(below l: CALayer, color: CGColor, radius: CGFloat = 0, mask: CALayer? = nil) {
        guard let parent = l.superlayer else { return }
        let fill = CALayer()
        fill.frame = l.frame
        fill.cornerRadius = radius
        fill.backgroundColor = color
        fill.mask = mask
        parent.insertSublayer(fill, below: l)
    }

    private static func alphaMask(of l: CALayer) -> CALayer? {
        let scale = defaultScale
        let w = Int(ceil(l.bounds.width * scale)), h = Int(ceil(l.bounds.height * scale))
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: scale, y: -scale)
        let savedMask = l.mask
        l.mask = nil
        l.render(in: ctx)
        l.mask = savedMask
        guard let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let bpr = ctx.bytesPerRow
        var best: (alpha: Int, grey: Double) = (0, 0)
        for y in 0..<h {
            for x in 0..<w {
                let o = y * bpr + x * 4, a = Int(data[o + 3])
                if a > best.alpha { best = (a, (Double(data[o]) + Double(data[o + 1]) + Double(data[o + 2])) / 3 / Double(max(a, 1))) }
            }
        }
        let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let factor = min(1, (dark ? best.grey : 1 - best.grey) / 0.6)
        for y in 0..<h {
            for x in 0..<w {
                let o = y * bpr + x * 4
                data[o + 3] = UInt8(Double(data[o + 3]) * factor)
                data[o] = 0; data[o + 1] = 0; data[o + 2] = 0
            }
        }
        guard let image = ctx.makeImage() else { return nil }
        let mask = CALayer()
        mask.frame = l.bounds
        mask.contents = image
        mask.contentsScale = scale
        return mask
    }
}

/// `NSScroller.preferredScrollerStyle` as the render's scroll views see it. The machine's own, unless a test simulates the other one
/// (`machine`) or the render is told to say overlay whatever the machine prefers (`forced`). The class getter is replaced once, in this
/// process only; the system setting is never touched. Both are set while a render holds the render lock, so no other render sees them.
private enum ScrollerStyleOverride {
    nonisolated(unsafe) private static var machine: NSScroller.Style?
    nonisolated(unsafe) private static var forced: NSScroller.Style?
    nonisolated(unsafe) private static var installed = false

    static func set(machine simulated: ScrollerBehaviour.Style?, forced force: NSScroller.Style?) {
        machine = simulated.map { $0 == .legacy ? NSScroller.Style.legacy : NSScroller.Style.overlay }
        forced = force
        if (machine != nil || forced != nil), !installed { install() }
    }

    /// Why this exists (measured 2026-12-22 with probes that are not kept): the first `NSScrollView` a process creates makes AppKit post
    /// `NSScroller.preferredScrollerStyleDidChangeNotification` (0.8 ms later in the probe), and AppKit's handler gives every scroll view
    /// that exists at that moment the machine's REAL style through a path that does not call the getter replaced below. On a Mac that
    /// prefers legacy scrollers the first scroll view a render hosts was created overlay and was flipped to legacy within 25 ms, so the
    /// first render of every process, and only that one, got the 17 pt gutter: `builder-panel-light` (544,778 px) and the first call of
    /// `ScrollerStyleTests` (283 pt against 300). Any scroll view created before that notification absorbs it, so before a process's first
    /// render a throw-away scroll view is created and the notification awaited (it came 3 ms later on every run; the wait ends after one
    /// second if it never does). The first render then hosts its scroll views after the style update has been applied elsewhere. The marker is a
    /// process-local environment variable, so the two copies of this harness (IterScreensTests, IterUITests) in one `swift test` process
    /// prime once between them. The system setting is never touched.
    @MainActor static func prime() async {
        guard getenv("ITER_SNAPSHOT_SCROLLERS_PRIMED") == nil else { return }
        setenv("ITER_SNAPSHOT_SCROLLERS_PRIMED", "1", 1)
        let notified = Flag()
        let token = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, queue: .main) { _ in notified.seen = true }
        defer { NotificationCenter.default.removeObserver(token) }
        let primer = NSScrollView()
        let end = ContinuousClock.now + .seconds(1)
        while !notified.seen, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(2)) }
        try? await Task.sleep(for: .milliseconds(5))
        withExtendedLifetime(primer) {}
    }

    private final class Flag: @unchecked Sendable { var seen = false }

    private static func install() {
        let selector = NSSelectorFromString("preferredScrollerStyle")
        guard let method = class_getClassMethod(NSScroller.self, selector) else { return }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Int
        let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        let replacement: @convention(block) (AnyObject) -> Int = { object in
            ScrollerStyleOverride.forced?.rawValue ?? ScrollerStyleOverride.machine?.rawValue ?? original(object, selector)
        }
        _ = method_setImplementation(method, imp_implementationWithBlock(unsafeBitCast(replacement, to: AnyObject.self)))
        installed = true
    }
}

/// A window that is never constrained to a display, never key and never main.
private final class OffscreenWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

// MARK: - iOS backend

#elseif canImport(UIKit)

extension Snapshot {
    fileprivate static func renderBackend(_ view: AnyView, appearance: SnapshotAppearance, size: CGSize,
                                          scale: CGFloat, settle: Duration, scrollers: ScrollerBehaviour) async throws -> Rendering {
        let style: UIUserInterfaceStyle = appearance == .dark ? .dark : .light
        let controller = UIHostingController(rootView: view)
        controller.safeAreaRegions = []   // a scene-less window still reports a status-bar inset
        controller.view.backgroundColor = .systemBackground
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.overrideUserInterfaceStyle = style
        window.rootViewController = controller
        window.isHidden = false   // visible to UIKit only; never made key, so nothing is brought to front
        defer { window.isHidden = true }
        for _ in 0..<4 {
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
            try await Task.sleep(for: settle / 4)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let mode = ProcessInfo.processInfo.environment["ITER_SNAPSHOT_IOS_MODE"] ?? "layer"
        let ui = renderer.image { ctx in
            let bounds = CGRect(origin: .zero, size: size)
            // Trait collection of the window so dynamic colours resolve in the requested appearance.
            window.traitCollection.performAsCurrent {
                UIColor.systemBackground.setFill()
                ctx.fill(bounds)
                if mode == "hierarchy" {
                    controller.view.drawHierarchy(in: bounds, afterScreenUpdates: true)
                } else {
                    controller.view.layer.render(in: ctx.cgContext)
                }
            }
        }
        guard let cg = ui.cgImage else { throw SnapshotError.render }
        return Rendering(image: cg, mapKitRects: mapKitRects(in: controller.view, scale: scale))
    }

    /// The MapKit views of a render as pixel rectangles of the captured image (origin top-left), rounded outwards.
    private static func mapKitRects(in root: UIView, scale: CGFloat) -> [CGRect] {
        func collect(_ v: UIView) -> [UIView] {
            var out: [UIView] = v is MKMapView ? [v] : []
            for sub in v.subviews { out += collect(sub) }
            return out
        }
        return collect(root).compactMap { map -> CGRect? in
            guard !map.isHidden, map.bounds.width > 0, map.bounds.height > 0 else { return nil }
            let r = root.convert(map.bounds, from: map)
            let x0 = (r.minX * scale).rounded(.down), y0 = (r.minY * scale).rounded(.down)
            let x1 = (r.maxX * scale).rounded(.up), y1 = (r.maxY * scale).rounded(.up)
            return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }
    }
}

#endif
