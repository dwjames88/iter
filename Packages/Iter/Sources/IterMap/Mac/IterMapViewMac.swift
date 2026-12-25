#if os(macOS)
import AppKit
import IterFeatures
import MapKit
import SwiftUI

/// The map of a window on the Mac: an `NSViewRepresentable` over a `MapHostView`, the view in the map's place, which holds the one `MKMapView` of a
/// `MapSession` once the controller has made it, right after the window's first frame (DESIGN.md 3.1; `MapController.attach(_:)`).
///
/// The shell creates it once per window, under the toolbar, the sidebar and the inspector (`.ignoresSafeArea()`), and never inside
/// a navigation destination or a conditional branch. Even if SwiftUI rebuilds the representable, the session's `MapController` moves the same
/// `MKMapView` into the new host, so a window has one map for its whole life; the representable only puts it on screen.
///
/// **Safe areas (3.7).** The map always fills the window. The shell sets `session.setInsets(_:)` from the surfaces over it (see
/// `MacMapInsets` and `mapSurface(_:)`), and the controller applies `mark` as the map's `additionalSafeAreaInsets`, which is where
/// MapKit places the Apple Maps mark and the Legal link. Nothing here draws over them.
///
/// It has no state of its own. The controller reads the session, applies diffs, runs camera commands, and writes back the visible
/// region, the heading and the user's gestures and taps; `updateNSView` only nudges it, so nothing here creates a value that changes
/// every pass.
public struct IterMapView: NSViewRepresentable {
    public let session: MapSession
    /// Overlay providers and the like, installed once each (see `MapExtension`); `IterMapStandard.extensions()` is the standard set.
    public let extensions: [any MapExtension]

    public init(session: MapSession, extensions: [any MapExtension] = []) {
        self.session = session
        self.extensions = extensions
    }

    public func makeNSView(context: Context) -> MapHostView {
        let host = MapHostView(frame: .zero)
        controller().attach(host)
        return host
    }

    public func updateNSView(_ host: MapHostView, context: Context) {
        controller().sync()
    }

    private func controller() -> MapController {
        let controller = MapController.shared(for: session)
        for e in extensions { controller.install(e) }
        return controller
    }

    /// Nothing to tear down: the map belongs to the session, not to this view.
    public static func dismantleNSView(_ host: MapHostView, coordinator: ()) {}
}
#endif
