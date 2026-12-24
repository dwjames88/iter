import SwiftUI
import IterFeatures
import IterMap
import IterScreens
import IterShell

/// The Mac window of DESIGN.md 1.4: one map under everything, the panel in the sidebar column over its leading edge, the open trip in the
/// inspector on its trailing edge, and the place card floating at the map's top-leading corner (docked into the sidebar when the free map
/// would be under 620 pt). The shell only composes: the models and the map session are `Shell2`'s, the levels are the Panel's, the split
/// view, inspector and toolbar are the system's. `-IterShell new` shows it in place of `MainWindow`.
struct MainWindow2: View {
    let app: AppShell
    @State private var box: Lazy<Shell2>
    @State private var visibility = NavigationSplitViewVisibility.all
    @State private var windowWidth: CGFloat = 0
    /// The free map and the safe area around it: the toolbar, the sidebar and the inspector float over the map, and the system holds them
    /// in its safe area.
    @State private var space = MapSpace()
    @State private var cardWidth: CGFloat = 0
    /// This window's undo manager, which the library registers its edits on while this is the key window (section 8, Edit).
    @Environment(\.undoManager) private var undoManager
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.openSettings) private var openSettings

    struct MapSpace: Equatable {
        var size = CGSize.zero
        var safe = EdgeInsets()
    }

    /// `shell` is for a test that drives the models itself; the app lets the window make its own.
    init(app: AppShell, shell: Shell2? = nil) {
        self.app = app
        _box = State(initialValue: Lazy { shell ?? Shell2(container: app.container) })
    }

    var body: some View {
        let shell = box.value
        let docked = Window2Layout.docksCard(freeMapWidth: space.size.width)
        let inspectorOpen = shell.navigator.split.trip != nil && !shell.navigator.inspectorHidden
        NavigationSplitView(columnVisibility: $visibility) {
            SidebarPanel(shell: shell, docksCard: docked)
                .navigationSplitViewColumnWidth(min: Window2Layout.sidebar.min, ideal: Window2Layout.sidebar.ideal, max: Window2Layout.sidebar.max)
        } detail: {
            detail(shell, docked: docked, inspectorOpen: inspectorOpen)
        }
        .shell2Sheets(shell)
        // What opens the Garage on the Mac is the Settings window's Garage tab (REVIEW-12 finding 9): the navigator asks, this window opens it.
        .onChange(of: shell.navigator.settingsGarageRequest, initial: true) { _, request in
            guard request > 0 else { return }
            app.settingsTab.tab = .garage
            app.openSettingsWindow { openSettings() }
        }
        .shell2SearchFocus(shell)   // the sidebar field gives its focus up (Escape, a click outside, a result chosen) and does not hold it at launch
        .focusedSceneValue(\.shell2, shell)   // Edit ▸ Search and Trip ▸ Trip Settings… act on this window
        .frame(minWidth: Window2Layout.minSize.width, minHeight: Window2Layout.minSize.height)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
        .environment(\.locale, app.container.options.clockLocale)
        .task(id: Window2Layout.sidebarVisibility(hasInspector: inspectorOpen, windowWidth: windowWidth)) {
            if windowWidth > 0 { visibility = Window2Layout.sidebarVisibility(hasInspector: inspectorOpen, windowWidth: windowWidth) }
        }
        // A card floats while the free map is wide enough for it; it is then one slot (`AppNavigator.cardsFloat`, R5-M3).
        .onChange(of: !docked, initial: true) { _, floats in shell.navigator.setCardsFloat(floats) }
        // With the sidebar hidden, a card that cannot float (the free map is under 620 pt) is pushed in the inspector's stack, never in the
        // hidden sidebar's (R11).
        .onChange(of: visibility == .detailOnly && docked, initial: true) { _, inInspector in shell.navigator.cardsInInspector = inInspector }
        .task { await shell.announceReady(app: app) }
        // The library has one undo manager at a time: this window's, from its appearance and whenever it becomes key or its manager changes.
        .onAppear { shell.adoptUndoManager(undoManager) }
        .onChange(of: undoManager) { _, manager in shell.adoptUndoManager(manager) }
        .onChange(of: controlActiveState) { _, state in if state == .key { shell.adoptUndoManager(undoManager) } }
        #if DEBUG || ITER_RIG
        .onAppear { LaunchTimer.contentAppeared() }   // the rig's first-frame line (Rig/)
        #endif
    }

    // MARK: Detail: the map, the card over it, the controls, and the inspector

    private func detail(_ shell: Shell2, docked: Bool, inspectorOpen: Bool) -> some View {
        let card = Window2Layout.floatingCard(in: shell.navigator.split.sidebar, docked: docked)
        let trip = shell.navigator.split.trip
        let name = trip.flatMap { id in shell.models.library.trips.first { $0.id == id }?.name }
        return ZStack(alignment: .topLeading) {
            Shell2Map(shell: shell)
            if let card {
                PlaceCardHost(shell: shell, placeID: card)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cardWidth = $0 }
                    .padding(Window2Layout.cardInset)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: MapSpace.self) { MapSpace(size: $0.size, safe: $0.safeAreaInsets) } action: { space = $0 }
        .overlay { MapControlCluster(session: shell.session) }
        .onChange(of: mapInsets(card: card), initial: true) { _, insets in if let insets { shell.session.setInsets(insets) } }
        .navigationTitle(Shell2WindowTitle.text(tripName: name, locale: app.container.options.clockLocale))
        .toolbar { toolbar(shell, subject: name ?? shell.models.find.card?.name, inTrip: trip != nil, inspectorOpen: inspectorOpen) }
        .inspector(isPresented: Binding(get: { inspectorOpen }, set: { shell.navigator.inspectorHidden = !$0 })) {
            if let trip {
                TripInspector(shell: shell, tripID: trip)
                    .inspectorColumnWidth(min: Window2Layout.inspector.min, ideal: Window2Layout.inspector.ideal, max: Window2Layout.inspector.max)
            }
        }
    }

    /// What the surfaces over the map put on it (3.7), from their real frames: the system holds the toolbar, the sidebar and the inspector
    /// in the map's safe area, and the card is measured. Nil until the map has a size.
    private func mapInsets(card: UUID?) -> MapInsets? {
        guard space.size != .zero else { return nil }
        let safe = space.safe
        return MapInsetsPolicy.mac(.init(toolbarHeight: safe.top, sidebarWidth: safe.leading, cardWidth: card == nil ? 0 : cardWidth, inspectorWidth: safe.trailing),
                                   systemSafeArea: MapEdgeInsets(top: safe.top, leading: safe.leading, bottom: safe.bottom, trailing: safe.trailing))
    }

    // MARK: Toolbar (2.10)

    /// Leading: the system's sidebar button. Trailing, in three groups with no prominent item: Add, Share (a menu in a trip, which adds Send
    /// to iPhone and Export), and the inspector's button, which needs an open trip. The actions are phase 2's.
    @ToolbarContentBuilder
    private func toolbar(_ shell: Shell2, subject: String?, inTrip: Bool, inspectorOpen: Bool) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                ForEach(Shell2Commands.add) { command in
                    Button(command.title) { command.perform(on: shell.navigator) }.disabled(!command.isEnabled)
                }
            } label: { Label("Add", systemImage: "plus") }
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            if inTrip {
                Menu {
                    ShareLink(item: subject ?? "")
                    ForEach(Shell2Commands.tripShare) { command in
                        Button(command.title) { command.perform(on: shell.navigator) }.disabled(!command.isEnabled)
                    }
                } label: { Label("Share", systemImage: "square.and.arrow.up") }
            } else {
                ShareLink(item: subject ?? "").disabled(subject == nil)
            }
        }
        .highVisibilityPriority()
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button { shell.navigator.inspectorHidden.toggle() } label: {
                Label(inspectorOpen ? "Hide Trip Inspector" : "Show Trip Inspector", systemImage: "sidebar.trailing")
            }
            .disabled(!inTrip)
        }
        .highVisibilityPriority()
    }
}

private extension ToolbarContent {
    /// Share and the inspector's button stay out of the overflow menu where the system lets them (macOS 26.1); on 26.0 the system's own
    /// overflow applies.
    @ToolbarContentBuilder
    func highVisibilityPriority() -> some ToolbarContent {
        if #available(macOS 26.1, *) { visibilityPriority(.high) } else { self }
    }
}
