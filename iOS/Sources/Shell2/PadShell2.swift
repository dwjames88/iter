import SwiftUI
import IterFeatures
import IterMap
import IterScreens
import IterShell
import IterUI

/// iPad at regular width, as DESIGN.md 1.3 draws it: a split view whose sidebar is the panel and whose detail is the one map, full
/// bleed under the sidebar, with a trip in the trailing inspector. The navigator's path divides once (`PanelPathSplit`): the sidebar's
/// stack takes the levels before the trip, the inspector's takes the stops over it. Where the sidebar and the inspector would leave
/// under 420 pt of map (a window under 1180 pt), opening a trip hides the sidebar.
struct PadShell2: View {
    let shell: Shell2

    @State private var visibility = NavigationSplitViewVisibility.automatic
    @State private var windowWidth: CGFloat = 0
    @State private var sidebarWidth: CGFloat = 0

    private var navigator: AppNavigator { shell.navigator }

    /// A part of the path, written back into the whole.
    private func part(_ keyPath: WritableKeyPath<PanelPathSplit, [PanelRoute]>) -> Binding<[PanelRoute]> {
        Binding(get: { navigator.split[keyPath: keyPath] }, set: { var split = navigator.split; split[keyPath: keyPath] = $0; navigator.path = split.path })
    }

    private var inspectorShows: Binding<Bool> {
        Binding(get: { navigator.split.trip != nil }, set: { if !$0 { var split = navigator.split; split.trip = nil; navigator.path = split.path } })
    }

    /// A sidebar of 360 and an inspector of 400 leave under 420 pt of map below 1180 pt: the sidebar steps aside while a trip is open (1.3).
    static func sidebarVisibility(hasTrip: Bool, windowWidth: CGFloat) -> NavigationSplitViewVisibility {
        hasTrip && windowWidth < 1180 ? .detailOnly : .all
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            sidebar
        } detail: {
            map
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
        .task(id: Self.sidebarVisibility(hasTrip: navigator.split.trip != nil, windowWidth: windowWidth)) {
            visibility = Self.sidebarVisibility(hasTrip: navigator.split.trip != nil, windowWidth: windowWidth)
        }
        .task(id: sidebarWidth) {
            // The inspector is a column that narrows the map, so only the sidebar, which floats over it, is an inset (3.7). The system's
            // safe area already moves the mark and Legal past it, so the mark's inset is nothing; the camera frames between them.
            try? await Task.sleep(for: .milliseconds(150))
            guard visibility == .detailOnly || sidebarWidth > 0 else { return }   // until the sidebar has a width the map is not framed
            shell.session.setInsets(MapInsets(mark: .zero, framing: MapInsetsPolicy.pad(sidebarWidth: sidebarWidth, inspectorWidth: 0).framing))
        }
    }

    // MARK: Sidebar: the panel

    private var sidebar: some View {
        PanelStack(shell: shell, path: part(\.sidebar)) { page, _ in page.modifier(SheetSearchField(models: shell.models, isShown: true)) }
            .environment(\.isOnGlass, true)
            .navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 400)
    }

    // MARK: Detail: the map, and the trip in the inspector

    private var map: some View {
        ZStack { Shell2Map(shell: shell) }
            .overlay { MapControlCluster(session: shell.session) }
            // The sidebar floats over the map, and the system puts its width into the map's safe area.
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.leading } action: { sidebarWidth = $0 }
            .toolbar {
                if visibility == .detailOnly {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("Show Sidebar", systemImage: "sidebar.leading") { visibility = .all }
                        Button { visibility = .all; navigator.focusSearch() } label: { Label("Search", systemImage: "magnifyingglass").labelStyle(.titleAndIcon) }
                            .keyboardShortcut("f")
                    }
                }
            }
            .inspector(isPresented: inspectorShows) { inspector }
    }

    private var inspector: some View {
        NavigationStack(path: part(\.inspector)) {
            if let id = navigator.split.trip {
                TripView(models: shell.models, tripID: id)
                    .toolbar {
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            Button("Share", systemImage: "square.and.arrow.up") {}
                            Menu { PanelTripMenuItems() } label: { Label("More", systemImage: "ellipsis") }
                            Button("Hide Inspector", systemImage: "sidebar.trailing") { inspectorShows.wrappedValue = false }
                        }
                    }
                    .navigationDestination(for: PanelRoute.self) { PanelPage(shell: shell, route: $0) }
            }
        }
        .environment(\.panelPresentation, .inspector)
        .environment(\.isOnGlass, true)
        .inspectorColumnWidth(min: 380, ideal: 400, max: 480)
    }
}
