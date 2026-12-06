import Foundation
import IterModel

/// What is selected on the map. One value for the whole window: the panel's row and the map's pin are the same selection, so a
/// row chosen in the panel and a pin tapped on the map cannot disagree. DESIGN.md 1.6 E1.
public enum MapSelection: Hashable, Sendable {
    /// A place: the result pin, or the saved place, or the own spot, whichever the map draws for it.
    case place(UUID)
    /// A stop of a trip. A place that is a stop of the open trip draws only as the stop (3.2).
    case stop(tripID: UUID, stopID: UUID)
    /// The pin the user dropped.
    case dropped
    /// One of Apple's own points of interest (iOS only; `MKMapFeatureAnnotation`).
    case appleFeature(MapFeatureRef)
}

/// Apple's own point of interest, as a value: enough to show it in the panel and to resolve it again (E14). The map host fills it
/// from `MKMapFeatureAnnotation`; this type imports no MapKit.
public struct MapFeatureRef: Hashable, Sendable {
    public var title: String?
    public var coordinate: Coordinate
    /// `MKPointOfInterestCategory.rawValue`, when the feature has one.
    public var categoryRawValue: String?
    /// `MKMapItemIdentifier.rawValue`, when MapKit gave one.
    public var identifier: String?

    public init(title: String?, coordinate: Coordinate, categoryRawValue: String? = nil, identifier: String? = nil) {
        self.title = title
        self.coordinate = coordinate
        self.categoryRawValue = categoryRawValue
        self.identifier = identifier
    }
}

/// Where a selection came from. The camera rules differ (3.6 rows 3 and 4): a row chosen in the panel pans the pin into the
/// framing area; a pin tapped on the map moves nothing unless the panel or a control covers it.
public enum SelectionSource: Sendable {
    case panel
    case map
}
