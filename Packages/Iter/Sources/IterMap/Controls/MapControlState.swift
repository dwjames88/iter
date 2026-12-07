import Foundation
import IterFeatures

/// What each control shows for the session's state, as plain values: the symbol, the words VoiceOver and tooltips read, and when
/// the compass is there. Kept out of the view so it is tested without one.
public enum MapControlState {
    // MARK: Location

    /// `location`, `location.fill`, `location.north.line.fill` (3.5): the symbol is the state, and stays monochrome (G10).
    public static func locationSymbol(_ tracking: TrackingMode) -> String {
        switch tracking {
        case .off: "location"
        case .follow: "location.fill"
        case .followWithHeading: "location.north.line.fill"
        }
    }

    public static func locationLabel(_ tracking: TrackingMode) -> String {
        switch tracking {
        case .off: "Show My Location"
        case .follow: "Following Your Location"
        case .followWithHeading: "Following Your Location and Heading"
        }
    }

    /// What tapping Location does next, for the tooltip and VoiceOver's hint.
    public static func locationHint(_ tracking: TrackingMode, supportsHeading: Bool) -> String {
        switch tracking.next(supportsHeading: supportsHeading) {
        case .off: "Stops following"
        case .follow: "Follows your location"
        case .followWithHeading: "Follows your location and turns the map to your heading"
        }
    }

    // MARK: 2D and 3D

    public static func is3D(pitch: Double) -> Bool { pitch > 1 }

    /// The cell says what a tap does, as Apple Maps' does: "3D" on the flat map, "2D" on the tilted one.
    public static func pitchCellText(pitch: Double) -> String { is3D(pitch: pitch) ? "2D" : "3D" }

    public static func pitchLabel(pitch: Double) -> String { is3D(pitch: pitch) ? "Switch to 2D Map" : "Switch to 3D Map" }

    // MARK: Compass

    /// The compass is there only while the map is not pointing north (3.5).
    public static func compassIsVisible(heading: Double) -> Bool {
        let h = heading.truncatingRemainder(dividingBy: 360)
        let fromNorth = min(abs(h), abs(h - 360), abs(h + 360))
        return fromNorth > MapControlMetrics.northTolerance
    }

    /// The needle turns against the map: north is `-heading` from the top of the screen.
    public static func needleDegrees(heading: Double) -> Double { -heading }

    public static func compassValue(heading: Double) -> String {
        var h = heading.truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        return "\(Int(h.rounded()) % 360) degrees"
    }
}
