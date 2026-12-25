#if os(iOS)
import IterFeatures
import MapKit
import SwiftUI
import UIKit

/// The map of a window on iPhone and iPad: a `UIViewRepresentable` over a `MapHostView`, the view in the map's place, which holds the one `MKMapView`
/// of a `MapSession` once the controller has made it, right after the window's first frame (DESIGN.md 3.1; `MapController.attach(_:)`).
///
/// The shell creates it once per window and never inside a navigation destination, a `TabView` page or a conditional branch. Even
/// if SwiftUI rebuilds the representable, the session's `MapController` moves the same `MKMapView` into the new host, so a window has one map
/// for its whole life; the representable only puts it on screen. Until the map is made the host shows its quiet ground (`MapGround`).
///
/// It has no state of its own. The controller reads the session, applies diffs, runs camera commands, and writes back the visible
/// region, the heading and the user's taps. `updateUIView` only nudges it, so nothing here creates a value that changes every
/// pass (the "fresh `Date()`" loop of MAPS-PARITY 4.1 cannot return).
public struct IterMapView: UIViewRepresentable {
    public let session: MapSession
    /// Overlay providers and the like, installed once each (see `MapExtension`). Empty until the overlays land.
    public let extensions: [any MapExtension]

    public init(session: MapSession, extensions: [any MapExtension] = []) {
        self.session = session
        self.extensions = extensions
    }

    public func makeUIView(context: Context) -> MapHostView {
        let host = MapHostView(frame: .zero)
        controller().attach(host)
        return host
    }

    public func updateUIView(_ host: MapHostView, context: Context) {
        controller().sync()
    }

    private func controller() -> MapController {
        let controller = MapController.shared(for: session)
        for e in extensions { controller.install(e) }
        return controller
    }

    /// Nothing to tear down: the map belongs to the session, not to this view.
    public static func dismantleUIView(_ host: MapHostView, coordinator: ()) {}
}
#endif
