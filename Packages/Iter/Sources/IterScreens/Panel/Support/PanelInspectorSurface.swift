import SwiftUI
import IterFeatures
import IterUI

/// The surface of the Mac's trip, in one place: the content column sets it on each of its pages (`ContentColumn`), and the offscreen references and look renders draw on it (the inspector's
/// through `PanelRoot.macInspector`), so what the window shows and what a reference shows cannot drift apart (the references once drew a Start Trip the window hides).
public extension View {
    /// What the inspector sets around its page. The trip is content, not navigation: it sits on the window's own opaque background and its boxes are opaque standard fills, so
    /// nothing in it takes its colour from the map running behind the inspector (Apple: glass is for controls and navigation, content takes standard materials); `isOnGlass`
    /// stays set, as the other panels on the Mac set it. No surface offers Start Trip while no Go is hosted (`panelStartTrip`), the Mac's included. The toolbar, the sidebar and the map's controls stay the system's glass.
    func panelInspectorSurface() -> some View {
        environment(\.isOnGlass, true)
            .environment(\.usesOpaqueSystemFills, true)
            .background(IterColor.windowGround, ignoresSafeAreaEdges: .all)
    }
}

public extension IterScreens.PanelRoot {
    /// One level of the inspector's stack as the Mac draws it: no search row, the bars with Close where a pushed level has Back, on the inspector's surface.
    @MainActor static func macInspector(models: PanelModels, level: PanelRoute) -> some View {
        PanelRoot(models: models, level: level, showsSearchRow: false, showsBars: true, closesTrip: true).panelInspectorSurface()
    }
}
