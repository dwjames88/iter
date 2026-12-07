import Foundation
import MapKit

/// An extension that registers one overlay provider when the host installs it.
@MainActor
final class OverlayProviderExtension: MapExtension {
    let identifier: String
    private let make: @MainActor () -> any MapOverlayProviding

    init(identifier: String, make: @escaping @MainActor () -> any MapOverlayProviding) {
        self.identifier = identifier
        self.make = make
    }

    func install(in controller: MapController) {
        controller.register(overlayProvider: make())
    }
}

/// The standard set of extensions every shell hands to `IterMapView(session:extensions:)`: the weather imagery, the searched area,
/// the route, and the light-direction lines, bottom to top (DESIGN.md 3.4). The host installs each once per identifier, so a shell
/// may build this list in a view body.
///
/// Daylight (the terminator polygon) is not here: the layers carry no daylight value yet (`MapLayers` has none), so there is nothing
/// to draw. It joins the set when the value does.
public enum IterMapStandard {
    @MainActor
    public static func extensions() -> [any MapExtension] {
        [
            OverlayProviderExtension(identifier: "iter.overlays.imagery") { ImageryOverlayProvider() },
            OverlayProviderExtension(identifier: "iter.overlays.area") { AreaOverlayProvider() },
            OverlayProviderExtension(identifier: "iter.overlays.route") { RouteOverlayProvider() },
            OverlayProviderExtension(identifier: "iter.overlays.light") { LightLinesOverlayProvider() },
        ]
    }
}
