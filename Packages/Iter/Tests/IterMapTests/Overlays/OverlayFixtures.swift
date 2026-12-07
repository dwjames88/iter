import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
@testable import IterMap

/// Values the overlay tests share.
enum OverlayFixtures {
    static func environment(dark: Bool = false, contrast: Bool = false) -> PinEnvironment {
        PinEnvironment(scheme: dark ? .dark : .light, increasedContrast: contrast, sizeBucket: .standard, scale: 2)
    }

    static func context(_ layers: MapLayers, dark: Bool = false, contrast: Bool = false, region: GeoRegion? = nil) -> MapDrawContext {
        MapDrawContext(layers: layers, selection: nil, mode: .explore, environment: environment(dark: dark, contrast: contrast), visibleRegion: region)
    }

    /// A straight path of `n + 1` points.
    static func path(_ a: (Double, Double), _ b: (Double, Double), n: Int = 12) -> [Coordinate] {
        (0...n).map { i in
            let t = Double(i) / Double(n)
            return Coordinate(latitude: a.0 + (b.0 - a.0) * t, longitude: a.1 + (b.1 - a.1) * t)
        }
    }

    static let moab = (38.5733, -109.5498)
    static let windows = (38.6877, -109.5360)
    static let arch = (38.7436, -109.5195)

    static func leg(_ id: String, day: Int = 0, path: [Coordinate], estimated: Bool = false) -> LegValue {
        LegValue(id: id, day: day, path: path, isEstimated: estimated, durationText: "20 min")
    }

    static func trip(legs: [LegValue], activeDay: Int? = 0, selected: String? = nil) -> MapLayers {
        MapLayers(trip: TripLayer(tripID: UUID(), activeDay: activeDay, stops: [], legs: legs, selectedLegID: selected))
    }

    /// The line a spec makes.
    @MainActor
    static func line(_ spec: MapOverlaySpec) -> LineOverlay {
        spec.make() as! LineOverlay
    }

    @MainActor
    static func spec(_ id: String, in specs: [MapOverlaySpec]) -> MapOverlaySpec? { specs.first { $0.id == id } }
}
