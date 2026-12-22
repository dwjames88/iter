import SwiftUI

/// The numbers of the iPhone sheet and the iPad's split view (DESIGN.md 1.2, 1.3) in one place, so the views and the tests read the same ones.
enum Shell2Layout {
    /// Home's small detent is 104 pt at the default text size (grabber 20, row 48, gap 8, home-indicator clearance 28), growing with the
    /// text to at most 148 (1.2): the sheet's whole height. The system adds the home indicator's area below a detent, so the detent is this
    /// less the clearance.
    static let smallHeight: CGFloat = 104
    static let smallMost: CGFloat = 148
    static let homeIndicatorClearance: CGFloat = 28

    /// The sheet's grabber: the inset of a root page with no search field (the Go tray's), and what the shell adds to the tray's published
    /// height (`GoTrayHeightKey`) for its own chrome.
    static let grabber: CGFloat = 12

    /// The search field's air above it.
    static let fieldTop: CGFloat = 10

    /// The iPad's sidebar and inspector columns (1.3).
    static let sidebar = (min: CGFloat(320), ideal: CGFloat(360), max: CGFloat(400))
    static let inspector = (min: CGFloat(380), ideal: CGFloat(400), max: CGFloat(480))

    /// A sidebar of 360 and an inspector of 400 leave under 420 pt of map below this width, so the sidebar steps aside while a trip is open.
    static let sidebarStepsAsideBelow: CGFloat = 1180

    /// How long a measurement settles (the sheet coming to rest, the sidebar's width) before the map is given insets from it.
    static let settle = Duration.milliseconds(150)

    /// How far the inspector reaches over the map. The map is full-bleed to the window's edges under the sidebar and the inspector (1.3),
    /// so everything from the inspector's leading edge to the window's trailing edge is covered. Measured on the 13-inch iPad, 1032 pt
    /// wide: the map view's frame is 0 to 1032 and the inspector's 632 to 1032, so 400, with the sidebar hidden and with it shown.
    static func inspectorOverlap(mapMaxX: CGFloat, inspectorMinX: CGFloat) -> CGFloat { max(0, mapMaxX - inspectorMinX) }
}
