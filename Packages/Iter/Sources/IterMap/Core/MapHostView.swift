import CoreFoundation
import Foundation
import MapKit

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// What a window shows where the map will be until the map is there: the first frame's map (DESIGN.md 3.1, "the map is made after the first frame").
///
/// The window's `IterMapView` is this view, not the `MKMapView`: making an `MKMapView` takes 0.65 to 0.99 s of the main thread (25 December, Release,
/// iPhone 17 Pro, measured by the rig), and a map made while the window is built is most of what a person waits for at launch. The controller makes the
/// map right after the first frame is committed and puts it in here, filling it, under everything the host's own subviews will ever be (there are none).
/// **The ground** is what the first frame shows in the map's place: in the light the cream MapKit itself shows before its tiles (249, 245, 237, read off
/// the rig's recording of a launch), so the map arriving is the grid and the tiles and not a change of colour; in the dark a dark grey, never black
/// and never white, so the room does not flash. It is drawn by the host's own background and costs nothing.
#if canImport(UIKit)
public final class MapHostView: UIView {
    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = MapGround.color
        isOpaque = true
        clipsToBounds = true
        accessibilityIdentifier = "map-host"
    }

    @available(*, unavailable) public required init?(coder: NSCoder) { fatalError("MapHostView is made in code") }

    /// The map goes in filling the host, and follows it.
    func show(_ map: MKMapView) {
        guard map.superview !== self else { return }
        map.frame = bounds
        map.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        insertSubview(map, at: 0)
    }

    /// Whether the host paints its own ground.
    var groundIsDrawn: Bool { backgroundColor != nil && isOpaque }
}
#else
public final class MapHostView: NSView {
    public override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        autoresizesSubviews = true
        updateGround()
        setAccessibilityIdentifier("map-host")
    }

    @available(*, unavailable) public required init?(coder: NSCoder) { fatalError("MapHostView is made in code") }

    func show(_ map: MKMapView) {
        guard map.superview !== self else { return }
        map.frame = bounds
        map.autoresizingMask = [.width, .height]
        addSubview(map)
    }

    var groundIsDrawn: Bool { layer?.backgroundColor != nil }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateGround()
    }

    private func updateGround() {
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = MapGround.color.cgColor }
    }
}
#endif

/// The colours of `MapHostView`'s ground.
enum MapGround {
    struct Components: Equatable {
        var red: Double
        var green: Double
        var blue: Double
    }

    /// Light: what MapKit shows before its tiles, measured. Dark: the system's own quiet dark grey (`secondarySystemBackground`, 28, 28, 30), not
    /// MapKit's: MapKit's dark ground was not measured.
    static func components(dark: Bool) -> Components {
        dark ? Components(red: 28.0 / 255, green: 28.0 / 255, blue: 30.0 / 255) : Components(red: 249.0 / 255, green: 245.0 / 255, blue: 237.0 / 255)
    }

    #if canImport(UIKit)
    static var color: UIColor {
        UIColor { traits in
            let c = components(dark: traits.userInterfaceStyle == .dark)
            return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
        }
    }
    #else
    static var color: NSColor {
        NSColor(name: nil) { appearance in
            let c = components(dark: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
            return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
        }
    }
    #endif
}

/// "After the first frame": what `MapController.afterFirstFrame` is in the app.
///
/// Core Animation commits a run-loop turn's layer changes from an observer that runs when the loop is about to wait (order 2,000,000); an observer
/// ordered after it runs just after that commit, and the block goes on the main queue from there, so it runs in the turn after the commit that carried
/// the host to the render server. Once: the observer is not repeating. (The rig's own `first-frame` line is taken from an observer at 3,000,000 in the
/// turn where the window's content appeared; this one, at 4,000,000, runs after it in that turn.)
enum AfterNextCommit {
    private final class Held: @unchecked Sendable {
        let block: @MainActor () -> Void
        init(_ block: @escaping @MainActor () -> Void) { self.block = block }
    }

    @MainActor static func run(_ block: @escaping @MainActor () -> Void) {
        let held = Held(block)
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, 4_000_000) { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { held.block() } }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}
