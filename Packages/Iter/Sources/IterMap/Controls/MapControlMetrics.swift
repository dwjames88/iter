import CoreGraphics
import Foundation

/// The sizes and gaps of the control cluster (DESIGN.md 3.5).
public enum MapControlMetrics {
    /// A cell of the stack and the zoom capsule on the Mac, and the compass's diameter there.
    public static let macCell = 36.0
    /// A cell on iPhone and iPad, and the compass's diameter there: the 44 pt touch target.
    public static let touchCell = 44.0
    /// The gap between the stack and the compass (iPhone, iPad), and between the compass and the zoom capsule (Mac).
    public static let groupGap = 8.0
    /// From the trailing edge of the visible map.
    public static let trailingGap = 12.0
    /// From the top safe edge on iPhone and iPad.
    public static let touchTopGap = 8.0
    /// From the toolbar on the Mac.
    public static let macTopGap = 12.0
    /// From the bottom safe edge on the Mac, for the zoom capsule.
    public static let macBottomGap = 12.0
    /// The pitch the 3D control sets (3.5).
    public static let pitch3D = 55.0
    /// A heading within this many degrees of north is north: the compass stays away.
    public static let northTolerance = 0.5
}
