import SwiftUI
import IterFeatures
import IterMap
import IterScreens
import IterShell
import IterUI

/// iPhone (and an iPad at compact width), as DESIGN.md 1.2 draws it: the one map full screen, and one system sheet over it that is
/// always up and never dismissed. The panel is the sheet's content; the sheet's detent and the navigator's are kept in step both ways;
/// the map's insets follow the sheet (3.7).
struct PhoneShell2: View {
    let shell: Shell2

    @ScaledMetric(relativeTo: .body) private var smallHeight = Shell2Layout.smallHeight
    /// The Go tray's height as the Panel publishes it (`GoTrayHeightKey`): its content and the air under the facts, rounded up and capped at
    /// 280 (D14), 0 until it has been measured.
    @State private var trayHeight: CGFloat = 0
    @State private var sheetFrame = CGRect.zero
    @State private var resting = SheetResting()

    private var navigator: AppNavigator { shell.navigator }
    /// The sheet's lowest resting height: Home's small detent, or the Go tray's with the shell's grabber over it once the tray has a height.
    private var lowest: CGFloat {
        navigator.root == .go && trayHeight > 0 ? trayHeight + Shell2Layout.grabber : min(smallHeight, Shell2Layout.smallMost)
    }

    var body: some View {
        GeometryReader { proxy in
            let screen = Screen(height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom, safe: proxy.safeAreaInsets)
            ZStack { Shell2Map(shell: shell) }
                .overlay { MapControlCluster(session: shell.session) }
                .sheet(isPresented: .constant(true)) { sheet(screen) }
                .task(id: InsetsInput(screen: screen, sheet: sheetFrame, lowest: lowest, detent: navigator.detent)) { await publishInsets(screen) }
        }
    }

    // MARK: The sheet

    private func sheet(_ screen: Screen) -> some View {
        SheetPanel(shell: shell)
            .shell2Sheets(shell)   // New Trip is presented from inside the panel's sheet (a view cannot present two): NOT yet proven on a simulator
            .environment(\.isOnGlass, true)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { sheetFrame = $0 }
            .onPreferenceChange(GoTrayHeightKey.self) { trayHeight = $0 }
            .presentationDetents([small(screen), .medium, .large], selection: selection(screen))
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            .presentationDragIndicator(.visible)
            .interactiveDismissDisabled()
    }

    /// Home's small is a top row and the clearance under it, so its detent is the height less the clearance. The Go tray's is the room its
    /// content needs, with the system's area on top of it.
    private func small(_ screen: Screen) -> PresentationDetent { .height(navigator.root == .go ? lowest : lowest - min(Shell2Layout.homeIndicatorClearance, screen.safe.bottom)) }

    /// The navigator's detent as the sheet's, and back: a drag writes the navigator, and the navigator moves the sheet.
    private func selection(_ screen: Screen) -> Binding<PresentationDetent> {
        Binding(get: { switch navigator.detent { case .small: small(screen); case .medium: .medium; case .large: .large } },
                set: { navigator.detent = $0 == .large ? .large : $0 == .medium ? .medium : .small })
    }

    // MARK: The map's insets

    private struct Screen: Equatable {
        var height: CGFloat
        var safe: EdgeInsets
    }

    private struct InsetsInput: Equatable {
        var screen: Screen
        var sheet: CGRect
        var lowest: CGFloat
        var detent: PanelDetent
    }

    /// Reads the sheet's real frame once it has come to rest (a drag restarts the wait), then gives the session the insets of 3.7.
    private func publishInsets(_ screen: Screen) async {
        try? await Task.sleep(for: Shell2Layout.settle)
        guard !Task.isCancelled, sheetFrame != .zero else { return }
        let safe = screen.safe
        shell.session.setInsets(resting.insets(top: screen.height - sheetFrame.minY, detent: navigator.detent, lowest: lowest, screenHeight: screen.height,
                                               safe: MapEdgeInsets(top: safe.top, leading: safe.leading, bottom: safe.bottom, trailing: safe.trailing)))
    }
}

/// Where the sheet has come to rest, and the map's insets for it (3.7): the mark 10 pt above the sheet's top at small, the framing area
/// above its current top, and at large the last medium one. Distances are up from the screen's bottom edge, the sheet's gap to the
/// edge included.
struct SheetResting: Equatable {
    /// The sheet's top the last time it rested at small, by the height small had then (home and Go differ).
    private var smallTops: [CGFloat: CGFloat] = [:]
    /// The sheet's top at the last resting detent below large.
    private var mediumTop: CGFloat?

    /// The insets for the sheet at rest at `detent` with its top at `top`. Until the sheet has rested at small the mark is under it, and
    /// small's own height and the system's 8 pt gap stand in for its top.
    mutating func insets(top: CGFloat, detent: PanelDetent, lowest: CGFloat, screenHeight: CGFloat, safe: MapEdgeInsets) -> MapInsets {
        if detent == .small { smallTops[lowest] = top }
        if detent != .large { mediumTop = top }
        let sheet = MapInsetsPolicy.PhoneSheet(lowestRestingDetent: smallTops[lowest] ?? lowest + 8, sheetInset: 0, currentTop: mediumTop ?? screenHeight / 2)
        return MapInsetsPolicy.phone(sheet, systemSafeArea: safe)
    }
}

/// The sheet's content (DESIGN.md 1.2): the whole navigator path in one stack, with the search field on the root page.
struct SheetPanel: View {
    let shell: Shell2

    var body: some View {
        PanelStack(shell: shell, path: Binding(get: { shell.navigator.path }, set: { shell.navigator.path = $0 })) { page, level in
            page.modifier(SheetSearchField(models: shell.models, isShown: PanelScreen(root: shell.navigator.root, top: level) != .goTray))
        }
        .moreMenuSheets()
        .shellUndo()   // the Undo toast over the sheet's foot, and the responder shake and ⌘Z find (ShellUndo.swift)
    }
}
