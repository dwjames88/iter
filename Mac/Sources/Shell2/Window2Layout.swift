import SwiftUI
import IterFeatures

/// The numbers and rules of the Mac window (DESIGN.md 1.4, REVIEW-12 section C), as values, so the views and the tests read the same ones. A found place's card is the sidebar stack's top level:
/// nothing floats over the map (decided with REVIEW-12 question 5), so there is no card width or docking rule.
enum Window2Layout {
    static let minSize = CGSize(width: 761, height: 600)

    /// Column widths (DESIGN 1.4, REVIEW-12 section C): the sidebar 240 / 260 / 320, and the open trip's content column 380 / 380 / 440. The map is what is left: about 640 pt of a
    /// 1280 window with a trip open. With no trip open the content column is 0 wide and the map has the rest.
    static let sidebar = (min: CGFloat(240), ideal: CGFloat(260), max: CGFloat(320))
    static let content = (min: CGFloat(380), ideal: CGFloat(380), max: CGFloat(440))

    /// Opening a trip in a window narrower than this puts the sidebar away (the content column and the map take the window); closing the trip brings the sidebar back.
    static let contentCollapsesSidebarBelow: CGFloat = 1040

    /// `.doubleColumn` is the system's word for the sidebar away: the content column and the map stay.
    static func sidebarVisibility(hasContent: Bool, windowWidth: CGFloat) -> NavigationSplitViewVisibility {
        hasContent && windowWidth < contentCollapsesSidebarBelow ? .doubleColumn : .all
    }
}
