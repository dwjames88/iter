import SwiftUI
import IterFeatures

/// The numbers and rules of the Mac window (DESIGN.md 1.4), as values, so the views and the tests read the same ones.
enum Window2Layout {
    static let minSize = CGSize(width: 761, height: 600)

    /// Column widths (DESIGN 1.4, REVIEW-12 section C): the sidebar 240 / 260 / 320, and the open trip's content column 380 / 380 / 440. The map is what is left: about 640 pt of a
    /// 1280 window with a trip open. With no trip open the content column is 0 wide and the map has the rest.
    static let sidebar = (min: CGFloat(240), ideal: CGFloat(260), max: CGFloat(320))
    static let content = (min: CGFloat(380), ideal: CGFloat(380), max: CGFloat(440))

    /// The floating card: 360 wide, 12 pt from the sidebar's trailing edge, from the toolbar's bottom edge and from the window's bottom.
    static let cardWidth: CGFloat = 360
    static let cardInset: CGFloat = 12
    /// The wireframe's 18 pt, which is also the sidebar panel's.
    static let cardCorner: CGFloat = 18
    /// The card's Share and Close: a symbol in a circle this wide.
    static let cardCircle: CGFloat = 28

    /// The free map a floating card needs: below this the card docks into the sidebar.
    static let freeMapMin: CGFloat = 620

    /// Opening a trip in a window narrower than this puts the sidebar away (the content column and the map take the window); closing the trip brings the sidebar back.
    static let contentCollapsesSidebarBelow: CGFloat = 1040

    /// The map, the detail column, is under `freeMapMin`. Zero is a map not measured yet, which docks nothing.
    static func docksCard(freeMapWidth: CGFloat) -> Bool { freeMapWidth > 0 && freeMapWidth < freeMapMin }

    /// The place the floating card shows: the sidebar's last level when it is a card, and the card is not docked.
    static func floatingCard(in sidebar: [PanelRoute], docked: Bool) -> UUID? {
        guard !docked, case .place(let id)? = sidebar.last else { return nil }
        return id
    }

    /// The levels the sidebar's stack draws: the sidebar's part of the path, less a card that floats over the map.
    static func stackLevels(of sidebar: [PanelRoute], docked: Bool) -> [PanelRoute] {
        floatingCard(in: sidebar, docked: docked) == nil ? sidebar : Array(sidebar.dropLast())
    }

    /// `.doubleColumn` is the system's word for the sidebar away: the content column and the map stay.
    static func sidebarVisibility(hasContent: Bool, windowWidth: CGFloat) -> NavigationSplitViewVisibility {
        hasContent && windowWidth < contentCollapsesSidebarBelow ? .doubleColumn : .all
    }
}
