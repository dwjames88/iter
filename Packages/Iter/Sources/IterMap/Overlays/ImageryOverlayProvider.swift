import Foundation
import IterFeatures
import IterModel
import MapKit

/// Weather imagery (DESIGN.md 3.4): an `MKTileOverlay` fed by the layer's URL template, drawn under the lines and never replacing
/// the map's own content. A tile that fails stays empty: nothing is drawn in its place and the error goes nowhere, so one slow tile
/// never blanks the layer. (The layer turning itself off after three failures in ten seconds belongs to the model that owns the
/// layer, phase 3.)
@MainActor
final class ImageryOverlayProvider: MapOverlayProviding {
    static let order = 0

    private let alphas = NSMapTable<MKTileOverlay, NSNumber>.weakToStrongObjects()

    func overlaySpecs(for context: MapDrawContext) -> [MapOverlaySpec] {
        guard let choice = context.layers.imagery else { return [] }
        let revision = ImageryRevision(id: choice.id, template: choice.urlTemplate, minimumZ: choice.minimumZ, maximumZ: choice.maximumZ,
                                       alpha: choice.alpha)
        return [MapOverlaySpec(id: "imagery:\(choice.id)", level: .aboveRoads, order: Self.order, revision: revision) { [weak self] in
            let overlay = QuietTileOverlay(urlTemplate: choice.urlTemplate)
            overlay.canReplaceMapContent = false
            overlay.minimumZ = choice.minimumZ
            overlay.maximumZ = choice.maximumZ
            self?.alphas.setObject(NSNumber(value: choice.alpha), forKey: overlay)
            return overlay
        }]
    }

    func renderer(for overlay: any MKOverlay) -> MKOverlayRenderer? {
        guard let tiles = overlay as? QuietTileOverlay, let alpha = alphas.object(forKey: tiles) else { return nil }
        let renderer = MKTileOverlayRenderer(tileOverlay: tiles)
        renderer.alpha = CGFloat(alpha.doubleValue)
        return renderer
    }
}

struct ImageryRevision: Hashable {
    var id: String
    var template: String
    var minimumZ: Int
    var maximumZ: Int
    var alpha: Double
}

/// A tile overlay whose failed tiles are empty tiles.
final class QuietTileOverlay: MKTileOverlay, @unchecked Sendable {
    override func loadTile(at path: MKTileOverlayPath, result: @escaping @Sendable (Data?, (any Error)?) -> Void) {
        super.loadTile(at: path) { data, _ in result(data, nil) }
    }
}
