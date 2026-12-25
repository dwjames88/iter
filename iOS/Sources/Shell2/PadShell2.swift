import SwiftUI
import IterFeatures
import IterMap
import IterScreens
import IterShell
import IterUI

/// iPad at regular width, as DESIGN.md 1.3 draws it: a split view whose sidebar is the panel and whose detail is the one map, full
/// bleed under the sidebar, with a trip in the trailing inspector. The navigator's path divides by kind (`PanelPathSplit`, R11): the
/// sidebar's stack takes Suggestions, Results and the place cards, the inspector's takes the trip and its stops. Where the sidebar and
/// the inspector would leave under 420 pt of map (a window under 1180 pt), opening a trip hides the sidebar, and a place card is then
/// pushed in the inspector's stack.
struct PadShell2: View {
    let shell: Shell2

    @State private var visibility = NavigationSplitViewVisibility.automatic
    @State private var windowWidth: CGFloat = 0
    @State private var sidebarWidth: CGFloat = 0
    /// The open inspector's frame in the window: its overlap with the full-bleed map is the map's trailing inset (3.7).
    @State private var inspectorFrame = CGRect.zero

    private var navigator: AppNavigator { shell.navigator }

    /// The inspector shows while a trip is open and its toggle has not hidden it. Hiding is not closing: the trip stays on the path, the map
    /// and the bar (`AppNavigator.inspectorHidden`); Close, on the trip's page, is what closes it.
    private var inspectorShows: Binding<Bool> {
        Binding(get: { navigator.split.trip != nil && !navigator.inspectorHidden }, set: { navigator.inspectorHidden = !$0 })
    }

    /// A sidebar of 360 and an inspector of 400 leave under 420 pt of map below 1180 pt: the sidebar steps aside while a trip is open (1.3).
    static func sidebarVisibility(hasTrip: Bool, windowWidth: CGFloat) -> NavigationSplitViewVisibility {
        hasTrip && windowWidth < Shell2Layout.sidebarStepsAsideBelow ? .detailOnly : .all
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            sidebar
        } detail: {
            map
        }
        .shell2Sheets(shell)
        .shellUndo()   // the Undo toast over the window's foot, and the responder shake and ⌘Z find (ShellUndo.swift)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
        // With the sidebar hidden a place card is pushed in the inspector's stack, never in the sidebar's (R11).
        .onChange(of: visibility == .detailOnly, initial: true) { _, hidden in navigator.cardsInInspector = hidden }
        .task(id: Self.sidebarVisibility(hasTrip: navigator.split.trip != nil, windowWidth: windowWidth)) {
            visibility = Self.sidebarVisibility(hasTrip: navigator.split.trip != nil, windowWidth: windowWidth)
        }
        .task(id: MapCover(sidebar: sidebarWidth, inspector: inspectorOverlap)) {
            // The sidebar and the inspector both float over the full-bleed map (measured on the 13-inch iPad: the map's frame is the
            // window's, the inspector's frame overlaps its trailing 400 pt, with the sidebar hidden or shown). The system's safe area moves
            // the mark and Legal past them, so the mark's inset is nothing; the camera frames between them.
            try? await Task.sleep(for: Shell2Layout.settle)
            guard !Task.isCancelled else { return }   // a cancelled wait is a superseded cover: the latest one sets the insets (3.6: one move)
            guard visibility == .detailOnly || sidebarWidth > 0 else { return }   // until the sidebar has a width the map is not framed
            shell.session.setInsets(MapInsets(mark: .zero, framing: MapInsetsPolicy.pad(sidebarWidth: sidebarWidth, inspectorWidth: inspectorOverlap).framing))
        }
    }

    private struct MapCover: Equatable {
        var sidebar: CGFloat
        var inspector: CGFloat
    }

    /// How far the open inspector reaches over the map; nothing while it is closed.
    private var inspectorOverlap: CGFloat {
        inspectorFrame == .zero ? 0 : Shell2Layout.inspectorOverlap(mapMaxX: windowWidth, inspectorMinX: inspectorFrame.minX)
    }

    // MARK: Sidebar: the panel

    private var sidebar: some View {
        PanelStack(shell: shell, path: shell.levels(\.sidebar)) { page, _ in page.modifier(SheetSearchField(models: shell.models, isShown: true)) }
            .moreMenuSheets()
            .environment(\.isOnGlass, true)
            .navigationSplitViewColumnWidth(min: Shell2Layout.sidebar.min, ideal: Shell2Layout.sidebar.ideal, max: Shell2Layout.sidebar.max)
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
                        // The word beside the glyph (1.3, frame 11): a toolbar draws a `Label` as its glyph alone, so the two are drawn here.
                        Button { visibility = .all; navigator.focusSearch() } label: {
                            HStack(spacing: 4) { Image(systemName: "magnifyingglass"); Text("Search") }
                        }
                        .keyboardShortcut("f")
                    }
                }
                // With the inspector hidden and a trip open, the toggle is not in the inspector any more: it is here, where it reads as the
                // same control (hide is not close).
                if navigator.split.trip != nil, navigator.inspectorHidden {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Show Trip Inspector", systemImage: "sidebar.trailing") { navigator.inspectorHidden = false }
                    }
                }
            }
            .inspector(isPresented: inspectorShows) { inspector }
            .onChange(of: inspectorShows.wrappedValue) { _, shows in if !shows { inspectorFrame = .zero } }
    }

    private var inspector: some View {
        NavigationStack(path: shell.levels(\.inspector)) {
            if let id = navigator.split.trip {
                TripView(models: shell.models, tripID: id)
                    .toolbar {
                        // The trip is the inspector's root page: no stack to go back in, so Close stands where a pushed level has Back.
                        ToolbarItem(placement: .topBarLeading) { Button("Close", systemImage: "xmark") { navigator.closeTrip() } }
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            PageBarItems.trip(models: shell.models, trip: id)
                            Button("Hide Trip Inspector", systemImage: "sidebar.trailing") { inspectorShows.wrappedValue = false }
                        }
                    }
                    .navigationDestination(for: PanelRoute.self) { PanelPage(shell: shell, route: $0) }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { inspectorFrame = $0 }
        .environment(\.panelPresentation, .sidebar)
        .environment(\.isOnGlass, true)
        .inspectorColumnWidth(min: Shell2Layout.inspector.min, ideal: Shell2Layout.inspector.ideal, max: Shell2Layout.inspector.max)
    }
}
