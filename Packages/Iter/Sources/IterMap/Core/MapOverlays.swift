import Foundation
import IterFeatures
import IterModel
import MapKit

/// Something another folder of IterMap plugs into the map: overlay providers, extra annotation providers, anything that needs the
/// controller. A host installs the extensions it is given, once each, whenever it is built or updated, so the Mac host, the
/// overlays and the controls are added without Core knowing them:
///
///     IterMapView(session: session, extensions: IterMapStandard.extensions())   // `IterMapStandard` is M2's
///
/// `identifier` is what makes an install once-only: a host that builds its extension list in every update pass installs nothing
/// twice.
@MainActor
public protocol MapExtension: AnyObject {
    var identifier: String { get }
    func install(in controller: MapController)
}

/// What an overlay provider is told when the map asks it for its overlays.
struct MapDrawContext {
    var layers: MapLayers
    var selection: MapSelection?
    var mode: MapMode
    var environment: PinEnvironment
    /// The camera as it last settled. Light lines and imagery timestamps are worked out from it when it settles, never during a
    /// gesture (DESIGN.md section 10, "rules that keep the numbers").
    var visibleRegion: GeoRegion?
    /// The clusters of trip stops at the camera's zoom, by the stop in them: a leg ends under the cluster's picture, and a leg whose
    /// two ends are in one cluster is not drawn (DESIGN.md 3.3).
    var stopClusters: [UUID: ClusterEngine.StopCluster] = [:]
}

/// One overlay, as a value: its identity, where it sits, and a revision that changes exactly when its drawing must.
struct MapOverlaySpec {
    var id: String
    var level: MKOverlayLevel
    /// Bottom to top within a level: lower draws first. The order of DESIGN.md 3.4 is the order of this number.
    var order: Int
    /// Equal revisions mean the same overlay. A provider puts into it everything its overlay is made from.
    var revision: AnyHashable
    /// Makes the overlay. Called only for a new or changed id.
    var make: @MainActor () -> any MKOverlay
}

/// A source of extra annotations (beyond the ones `AnnotationFlattener` makes from the layers). The extension point for map
/// furniture a later phase adds, such as the What's Here pin or the Move crosshair's label. The controller diffs them by id
/// together with the rest.
@MainActor
protocol MapAnnotationProviding: AnyObject {
    func annotationSpecs(for context: MapDrawContext) -> [AnnotationSpec]
    var dependsOnSettledCamera: Bool { get }
}

extension MapAnnotationProviding {
    var dependsOnSettledCamera: Bool { false }
}

/// A source of overlays and of the renderers that draw them: the extension point for the route, the search area, the daylight
/// terminator, the weather imagery and the light-direction lines (`IterMap/Overlays/**`, worker M2 and later). Register one with
/// `MapController.register(overlayProvider:)`; the controller diffs what it returns by `id` and touches only what changed.
@MainActor
protocol MapOverlayProviding: AnyObject {
    /// The overlays for these layers, in any order.
    func overlaySpecs(for context: MapDrawContext) -> [MapOverlaySpec]
    /// The renderer for an overlay this provider made, or nil if it is not one of its overlays.
    func renderer(for overlay: any MKOverlay) -> MKOverlayRenderer?
    /// True when the specs depend on the settled camera, so the controller asks again after every settle.
    var dependsOnSettledCamera: Bool { get }
}

extension MapOverlayProviding {
    var dependsOnSettledCamera: Bool { false }
}

struct OverlayChanges: Equatable {
    var removed: [String] = []
    var added: [String] = []
    var isEmpty: Bool { removed.isEmpty && added.isEmpty }
}

/// The overlays on the map, by id. Changing one removes it and every overlay that must draw above it in its level and puts them
/// back in order, so the stacking of 3.4 holds after any update.
@MainActor
final class OverlayRegistry {
    private struct Entry {
        var spec: MapOverlaySpec
        var overlay: any MKOverlay
    }

    private var entries: [String: Entry] = [:]
    private(set) var applyCount = 0

    var ids: Set<String> { Set(entries.keys) }

    /// The ids and revisions, for tests.
    var revisions: [String: AnyHashable] { entries.mapValues { $0.spec.revision } }

    func overlay(forID id: String) -> (any MKOverlay)? { entries[id]?.overlay }

    func ownerID(of overlay: any MKOverlay) -> String? {
        entries.first { $0.value.overlay === overlay }?.key
    }

    /// Makes the map's overlays equal to `specs`. Returns what it removed and added.
    ///
    /// Removing an overlay leaves the others where they are. Adding or changing one puts it on top of its level, so it and every
    /// overlay that must draw above it are taken off and put back in order: the stacking of 3.4 holds after any update.
    @discardableResult
    func apply(_ specs: [MapOverlaySpec], to mapView: MKMapView) -> OverlayChanges {
        var changes = OverlayChanges()
        let new = Dictionary(specs.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        func key(_ s: MapOverlaySpec) -> (Int, Int, String) { (s.level.rawValue, s.order, s.id) }
        let ordered = new.values.sorted { key($0) < key($1) }

        let gone = entries.keys.filter { new[$0] == nil }
        // A spec is changed when it is new, or its revision, level or position differs.
        func isChanged(_ spec: MapOverlaySpec) -> Bool {
            guard let old = entries[spec.id]?.spec else { return true }
            return old.revision != spec.revision || old.level != spec.level || old.order != spec.order
        }
        // Per level, the lowest changed position: from there up everything is put back.
        var rebuildFrom: [Int: (order: Int, id: String)] = [:]
        for spec in ordered where isChanged(spec) {
            let level = spec.level.rawValue
            if let current = rebuildFrom[level], (current.order, current.id) <= (spec.order, spec.id) { continue }
            rebuildFrom[level] = (spec.order, spec.id)
        }
        func mustRebuild(_ spec: MapOverlaySpec) -> Bool {
            guard let from = rebuildFrom[spec.level.rawValue] else { return false }
            return (spec.order, spec.id) >= (from.order, from.id)
        }
        guard !gone.isEmpty || !rebuildFrom.isEmpty else { return changes }

        var remove: [String] = gone
        for spec in ordered where mustRebuild(spec) && entries[spec.id] != nil { remove.append(spec.id) }
        if !remove.isEmpty {
            mapView.removeOverlays(remove.compactMap { entries[$0]?.overlay })
            for id in remove { entries[id] = nil }
            changes.removed = remove
        }
        for spec in ordered where mustRebuild(spec) {
            let overlay = spec.make()
            entries[spec.id] = Entry(spec: spec, overlay: overlay)
            mapView.addOverlay(overlay, level: spec.level)
            changes.added.append(spec.id)
        }
        applyCount += 1
        return changes
    }
}
