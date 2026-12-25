import SwiftUI
import IterFeatures
import IterMap
import IterScreens
import IterShell

/// The Mac window of DESIGN.md 1.4 (REVIEW-12 section C): three columns, the hierarchy as the columns. The sidebar is the Library (trips opening to their days, saved places, recents) and holds the
/// search and a found place's card; the content column is the open trip's own page (its overview, a day, a stop pushed with the system's Back) and is 0 wide while no trip is open; the map is
/// the detail, and what is over it is the toolbar, the controls and, while the free map is wide enough, the floating place card (step 3 moves it into the sidebar). The shell only composes: the models
/// and the map session are `Shell2`'s, the pages are the Panel's, the split view and toolbar are the system's. `-IterShell new` shows it in place of `MainWindow`.
struct MainWindow2: View {
    let app: AppShell
    @State private var box: Lazy<Shell2>
    @State private var visibility = NavigationSplitViewVisibility.all
    @State private var windowWidth: CGFloat = 0
    /// The free map and the safe area around it. The map is the detail column, beside the content column and not under it, so the system holds only the toolbar in its safe area.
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
        let tripOpen = shell.navigator.split.trip != nil
        NavigationSplitView(columnVisibility: $visibility) {
            SidebarPanel(shell: shell, docksCard: docked)
                .navigationSplitViewColumnWidth(min: Window2Layout.sidebar.min, ideal: Window2Layout.sidebar.ideal, max: Window2Layout.sidebar.max)
        } content: {
            // The open trip's column; 0 wide while none is open, so the map has the window (the system keeps the column, it cannot be taken away).
            ContentColumn(shell: shell)
                .navigationSplitViewColumnWidth(min: tripOpen ? Window2Layout.content.min : 0, ideal: tripOpen ? Window2Layout.content.ideal : 0,
                                                max: tripOpen ? Window2Layout.content.max : 0)
        } detail: {
            detail(shell, docked: docked)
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
        .task(id: Window2Layout.sidebarVisibility(hasContent: tripOpen, windowWidth: windowWidth)) {
            if windowWidth > 0 { visibility = Window2Layout.sidebarVisibility(hasContent: tripOpen, windowWidth: windowWidth) }
        }
        // The page the content column's root shows was chosen for one trip: another trip, or none, puts the overview back.
        .onChange(of: shell.navigator.split.trip) { _, trip in shell.column.tripChanged(to: trip) }
        // A card floats while the free map is wide enough for it; it is then one slot (`AppNavigator.cardsFloat`, R5-M3).
        .onChange(of: !docked, initial: true) { _, floats in shell.navigator.setCardsFloat(floats) }
        // With the sidebar hidden, a card that cannot float (the free map is under 620 pt) is pushed in the content column's stack, never in the
        // hidden sidebar's (R11).
        .onChange(of: visibility != .all && docked, initial: true) { _, inColumn in shell.navigator.cardsInInspector = inColumn }
        .task { await shell.announceReady(app: app) }
        // The library has one undo manager at a time: this window's, from its appearance and whenever it becomes key or its manager changes.
        .onAppear { shell.adoptUndoManager(undoManager) }
        .onChange(of: undoManager) { _, manager in shell.adoptUndoManager(manager) }
        .onChange(of: controlActiveState) { _, state in if state == .key { shell.adoptUndoManager(undoManager) } }
        #if DEBUG || ITER_RIG
        .onAppear { LaunchTimer.contentAppeared() }   // the rig's first-frame line (Rig/)
        #endif
    }

    // MARK: Detail: the map, the card over it, and the controls

    private func detail(_ shell: Shell2, docked: Bool) -> some View {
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
        .navigationSubtitle(subtitle(shell, trip: trip))
        .toolbar { toolbar(shell, subject: name ?? shell.models.find.card?.name, inTrip: trip != nil) }
    }

    /// The line under the title while a trip is open: "Jun 12–13 · 2 days · 501.0 mi" (the trip's header said it in the old inspector). Empty with none open.
    private func subtitle(_ shell: Shell2, trip: UUID?) -> String {
        guard let trip else { return "" }
        let build = shell.models.buildModel(for: trip)
        guard let header = build.header else { return "" }
        return TripSubtitle.text(header, isLoadingDrives: build.isLoadingDrives, today: shell.models.library.today, locale: app.container.options.clockLocale)
    }

    /// What the surfaces over the map put on it (3.7), from their real frames: the map is the detail column, so the sidebar and the content column are beside it and not over it; the system holds
    /// the toolbar in its safe area and the card is measured. Nil until the map has a size and the toolbar has been measured, so the first framing is made in the map that will be seen.
    private func mapInsets(card: UUID?) -> MapInsets? {
        guard space.size != .zero, space.safe.top > 0 else { return nil }
        let safe = space.safe
        return MapInsetsPolicy.mac(.init(toolbarHeight: safe.top, sidebarWidth: safe.leading, cardWidth: card == nil ? 0 : cardWidth, inspectorWidth: safe.trailing),
                                   systemSafeArea: MapEdgeInsets(top: safe.top, leading: safe.leading, bottom: safe.bottom, trailing: safe.trailing))
    }

    // MARK: Toolbar (2.10)

    /// Trailing, in groups with no prominent item: Trip Settings while a trip is open (a labelled button, REVIEW-12 section C), Add, and Share (a menu in a trip, which adds Send to iPhone and
    /// Export). The sidebar's button is the system's, and a trip is closed from the sidebar (its triangle) or the Trip menu. The actions are phase 2's.
    @ToolbarContentBuilder
    private func toolbar(_ shell: Shell2, subject: String?, inTrip: Bool) -> some ToolbarContent {
        if inTrip {
            ToolbarItem(placement: .primaryAction) {
                let open = Shell2Commands.tripSettings(for: shell)
                Button { open?() } label: {
                    Label(String(localized: "Trip Settings", comment: "The Mac toolbar's button that opens Trip Settings for the open trip"), systemImage: "slider.horizontal.3")
                        .labelStyle(.titleAndIcon)
                }
                .disabled(open == nil)
                .help(String(localized: "Trip Settings", comment: "Tooltip of the Mac toolbar's Trip Settings button"))
            }
            .highVisibilityPriority()
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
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
    }
}

private extension ToolbarContent {
    /// Trip Settings and Share stay out of the overflow menu where the system lets them (macOS 26.1); on 26.0 the system's own overflow applies.
    @ToolbarContentBuilder
    func highVisibilityPriority() -> some ToolbarContent {
        if #available(macOS 26.1, *) { visibilityPriority(.high) } else { self }
    }
}
