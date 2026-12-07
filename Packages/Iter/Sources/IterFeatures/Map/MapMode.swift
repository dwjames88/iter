import Foundation

/// The three map modes of DESIGN.md 3.1. The host maps each to an `MKMapConfiguration`; this type imports no MapKit.
public enum MapMode: String, CaseIterable, Codable, Hashable, Sendable {
    case explore
    case driving
    case satellite
}

/// What the Location control does to the camera (3.5). Mac has no heading follow.
public enum TrackingMode: String, CaseIterable, Hashable, Sendable {
    case off
    case follow
    case followWithHeading

    /// The next mode when the Location control is tapped: Off → Follow → Follow with Heading → Off (Mac: Off → Follow → Off).
    public func next(supportsHeading: Bool) -> TrackingMode {
        switch self {
        case .off: .follow
        case .follow: supportsHeading ? .followWithHeading : .off
        case .followWithHeading: .off
        }
    }

    /// True on iOS and iPadOS, where MapKit can rotate the map to the heading.
    public static var platformSupportsHeading: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }
}
