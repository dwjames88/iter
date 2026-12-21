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

    /// The map rect covering a region, for `setVisibleMapRect`.
    static func mapRect(_ r: GeoRegion) -> MKMapRect {
        let north = r.center.latitude + r.latitudeDelta / 2, south = r.center.latitude - r.latitudeDelta / 2
        let west = r.center.longitude - r.longitudeDelta / 2, east = r.center.longitude + r.longitudeDelta / 2
        let a = MKMapPoint(CLLocationCoordinate2D(latitude: min(north, 85), longitude: west))
        let b = MKMapPoint(CLLocationCoordinate2D(latitude: max(south, -85), longitude: east))
        return MKMapRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    static func edgeInsets(_ i: MapEdgeInsets, rightToLeft: Bool = false) -> PlatformEdgeInsets {
        let (left, right) = rightToLeft ? (i.trailing, i.leading) : (i.leading, i.trailing)
        #if canImport(UIKit)
        return UIEdgeInsets(top: i.top, left: left, bottom: i.bottom, right: right)
        #else
        return NSEdgeInsets(top: i.top, left: left, bottom: i.bottom, right: right)
        #endif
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
