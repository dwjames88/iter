#if os(iOS)
import IterFeatures
import MapKit
import SwiftUI
import UIKit

/// The map of a window on iPhone and iPad: a `UIViewRepresentable` over the one `MKMapView` of a `MapSession` (DESIGN.md 3.1).
///
/// The shell creates it once per window and never inside a navigation destination, a `TabView` page or a conditional branch. Even
/// if SwiftUI rebuilds the representable, the session's `MapController` hands back the same `MKMapView`, so a window has one map
/// for its whole life; the representable only puts it on screen.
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

    public func makeUIView(context: Context) -> MKMapView {
        controller().mapView
    }

    public func updateUIView(_ mapView: MKMapView, context: Context) {
        controller().sync()
    }

    private func controller() -> MapController {
        let controller = MapController.shared(for: session)
        for e in extensions { controller.install(e) }
        return controller
    }

    /// Nothing to tear down: the map belongs to the session, not to this view.
    public static func dismantleUIView(_ mapView: MKMapView, coordinator: ()) {}
}
#endif
