import SwiftUI
import IterFeatures
import IterUI

/// The Mac's trip inspector, in one place: its host (`TripInspector`) and the offscreen references and look renders all draw it through `PanelRoot.macInspector`, so what the window
/// shows and what a reference shows cannot drift apart (the references once drew a Start Trip the window hides).
public extension View {
    /// What the inspector sets around its page. The trip is content, not navigation: it sits on the window's own opaque background and its boxes are opaque standard fills, so
    /// nothing in it takes its colour from the map running behind the inspector (Apple: glass is for controls and navigation, content takes standard materials); `isOnGlass`
    /// stays set, as the other panels on the Mac set it. The inspector does not offer Start Trip yet: nothing on the Mac starts Go from a trip, and no control that does nothing is
    /// drawn. The toolbar, the sidebar and the map's controls stay the system's glass.
    func panelInspectorSurface() -> some View {
        environment(\.isOnGlass, true)
            .environment(\.usesOpaqueSystemFills, true)
            .environment(\.panelOffersStartTrip, false)
            .background(IterColor.windowGround, ignoresSafeAreaEdges: .all)
    }
}

public extension IterScreens.PanelRoot {
    /// One level of the inspector's stack as the Mac draws it: no search row, the bars with Close where a pushed level has Back, on the inspector's surface.
    @MainActor static func macInspector(models: PanelModels, level: PanelRoute) -> some View {
        PanelRoot(models: models, level: level, showsSearchRow: false, showsBars: true, closesTrip: true).panelInspectorSurface()
    }
}
