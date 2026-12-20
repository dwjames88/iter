import SwiftUI
import IterFeatures

/// The numbers and rules of the Mac window (DESIGN.md 1.4), as values, so the views and the tests read the same ones.
enum Window2Layout {
    static let minSize = CGSize(width: 761, height: 600)

    /// Column widths: sidebar 280 / 300 / 360, inspector 380 / 440 / 560.
    static let sidebar = (min: CGFloat(280), ideal: CGFloat(300), max: CGFloat(360))
    static let inspector = (min: CGFloat(380), ideal: CGFloat(440), max: CGFloat(560))

    /// The floating card: 360 wide, 12 pt from the sidebar's trailing edge, from the toolbar's bottom edge and from the window's bottom.
    static let cardWidth: CGFloat = 360
    static let cardInset: CGFloat = 12
    static let cardCorner: CGFloat = 20

    /// The free map a floating card needs: below this the card docks into the sidebar.
    static let freeMapMin: CGFloat = 620

    /// Opening the inspector in a window narrower than this puts the sidebar away; closing it brings the sidebar back.
    static let inspectorCollapsesSidebarBelow: CGFloat = 1040

    /// The map between the sidebar and the inspector, where the card, the controls and the camera's framing area are.
    static func freeMapWidth(width: CGFloat, safe: EdgeInsets) -> CGFloat { max(0, width - safe.leading - safe.trailing) }

    static func docksCard(freeMapWidth: CGFloat) -> Bool { freeMapWidth < freeMapMin }

    /// The place the floating card shows: the sidebar's last level when it is a card, and the card is not docked.
    static func floatingCard(in sidebar: [PanelRoute], docked: Bool) -> UUID? {
        guard !docked, case .place(let id)? = sidebar.last else { return nil }
        return id
    }

    /// The levels the sidebar's stack draws: the sidebar's part of the path, less a card that floats over the map.
    static func stackLevels(of sidebar: [PanelRoute], docked: Bool) -> [PanelRoute] {
        floatingCard(in: sidebar, docked: docked) == nil ? sidebar : Array(sidebar.dropLast())
    }

    static func sidebarVisibility(hasInspector: Bool, windowWidth: CGFloat) -> NavigationSplitViewVisibility {
        hasInspector && windowWidth < inspectorCollapsesSidebarBelow ? .detailOnly : .all
    }

    /// How many levels at the foot of the stack are the root page drawn in place (Suggestions and Results replace Home in the same list, as
    /// 2.2 says), and which level that page is for. Every level above them is a push.
    static func inPlace(_ levels: [PanelRoute]) -> Int { levels.prefix { $0 == .suggestions || $0 == .results }.count }
    static func rootLevel(_ levels: [PanelRoute]) -> PanelRoute? { levels.prefix(inPlace(levels)).last }
}
