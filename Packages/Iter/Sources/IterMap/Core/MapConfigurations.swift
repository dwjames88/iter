import Foundation
import IterFeatures
import IterModel
import MapKit

/// The `MKMapConfiguration` of each mode (DESIGN.md 3.1). The colour scheme is not part of it: the map follows the system's, and the
/// pins, which are bitmaps, are keyed by scheme instead.
enum MapConfigurations {
    static func configuration(for mode: MapMode, satelliteLabels: Bool) -> MKMapConfiguration {
        switch mode {
        case .explore:
            let c = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
            c.pointOfInterestFilter = MKPointOfInterestFilter(including: exploreCategories)
            return c
        case .driving:
            let c = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .default)
            // On the configuration: the `MKMapView` property is deprecated.
            c.showsTraffic = true
            c.pointOfInterestFilter = MKPointOfInterestFilter(including: drivingCategories)
            return c
        case .satellite:
            if satelliteLabels { return MKHybridMapConfiguration(elevationStyle: .realistic) }
            return MKImageryMapConfiguration(elevationStyle: .realistic)
        }
    }

    /// Explore: the places a photographer wants on the map. The 27 categories are added only where they exist.
    static var exploreCategories: [MKPointOfInterestCategory] {
        var all: [MKPointOfInterestCategory] = [.nationalPark, .park, .beach, .campground, .hiking, .nationalMonument, .landmark,
                                                 .castle, .fortress]
        if #available(iOS 27.0, macOS 27.0, *) {
            all += [.scenicView, .visitorCenter, .rangerStation, .restArea, .picnicArea]
        }
        return all
    }

    /// Driving: fuel, EV charging, food, lodging and parking, and rest areas on 27.
    static var drivingCategories: [MKPointOfInterestCategory] {
        var all: [MKPointOfInterestCategory] = [.gasStation, .evCharger, .restaurant, .cafe, .bakery, .hotel, .parking]
        if #available(iOS 27.0, macOS 27.0, *) { all.append(.restArea) }
        return all
    }

    /// A short name for a configuration, for tests and the debug handle.
    static func name(of configuration: MKMapConfiguration) -> String {
        switch configuration {
        case is MKHybridMapConfiguration: "hybrid"
        case is MKImageryMapConfiguration: "imagery"
        case let s as MKStandardMapConfiguration: s.elevationStyle == .flat ? "standard-flat" : "standard-realistic"
        default: "other"
        }
    }
}
