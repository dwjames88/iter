import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit

#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
typealias PlatformEdgeInsets = UIEdgeInsets
typealias PlatformFont = UIFont
#elseif canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
typealias PlatformEdgeInsets = NSEdgeInsets
typealias PlatformFont = NSFont
#endif

extension PlatformEdgeInsets {
    /// No padding: the camera is worked out in the view's own points (`MapController.fitTarget`), never from MapKit's edge padding.
    static var none: PlatformEdgeInsets {
        #if canImport(UIKit)
        .zero
        #else
        NSEdgeInsetsZero
        #endif
    }
}

extension PlatformImage {
    /// A platform image from a bitmap rendered at `scale` (pixels per point). The image's point size is the bitmap's size over `scale`.
    static func make(cgImage: CGImage, scale: CGFloat) -> PlatformImage {
        #if canImport(UIKit)
        UIImage(cgImage: cgImage, scale: scale, orientation: .up)
        #else
        NSImage(cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale))
        #endif
    }
}


/// Small conversions between the session's values and MapKit's, in one place.
enum MapKitBridge {
    static func coordinate(_ c: Coordinate) -> CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude) }
    static func coordinate(_ c: CLLocationCoordinate2D) -> Coordinate { Coordinate(latitude: c.latitude, longitude: c.longitude) }

    static func region(_ r: GeoRegion) -> MKCoordinateRegion {
        MKCoordinateRegion(center: coordinate(r.center),
                           span: MKCoordinateSpan(latitudeDelta: max(r.latitudeDelta, 0.0005), longitudeDelta: max(r.longitudeDelta, 0.0005)))
    }

    static func geoRegion(_ r: MKCoordinateRegion) -> GeoRegion {
        GeoRegion(center: coordinate(r.center), latitudeDelta: r.span.latitudeDelta, longitudeDelta: r.span.longitudeDelta)
    }

    static func trackingMode(_ m: TrackingMode) -> MKUserTrackingMode {
        switch m {
        case .off: .none
        case .follow: .follow
        case .followWithHeading:
            #if canImport(UIKit)
            .followWithHeading
            #else
            .follow
            #endif
        }
    }

    static func trackingMode(_ m: MKUserTrackingMode) -> TrackingMode {
        switch m {
        case .none: .off
        case .follow: .follow
        default: .followWithHeading
        }
    }
}
