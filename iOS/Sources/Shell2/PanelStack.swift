import SwiftUI
import IterFeatures
import IterScreens
import IterShell

/// A `NavigationStack(path:)` of panel pages (DESIGN.md 1.2, 1.3): one `PanelRoot` per level, with the system's bar, back button and edge
/// swipe on every pushed page. `path` is the part of the navigator's path this stack draws (all of it on the phone, the sidebar's part on
/// the iPad), and a push or a pop is written back through it. The search levels at the foot of the path (Suggestions, Results) are the root
/// page drawn in place, as 2.2 says (the list replaces Home with a cross-fade), so the field is one view across Home, Suggestions and
/// Results and keeps its focus; every level above them is a push. `rootChrome` dresses the root page, and is told which level it draws.
struct PanelStack<Root: View>: View {
    let shell: Shell2
    @Binding var path: [PanelRoute]
    @ViewBuilder var rootChrome: (IterScreens.PanelRoot, PanelRoute?) -> Root

    /// How many levels at the foot of `path` are drawn in place on the root page, and which one the root page draws (nil: Home, or the Go tray).
    static func inPlace(_ path: [PanelRoute]) -> Int { path.prefix { $0 == .suggestions || $0 == .results }.count }
    static func rootLevel(_ path: [PanelRoute]) -> PanelRoute? { path.prefix(inPlace(path)).last }

    private var rootLevel: PanelRoute? { Self.rootLevel(path) }
    private var pushed: Binding<[PanelRoute]> {
        Binding(get: { Array(path.dropFirst(Self.inPlace(path))) }, set: { path = Array(path.prefix(Self.inPlace(path))) + $0 })
    }

    var body: some View {
        NavigationStack(path: pushed) {
            rootChrome(IterScreens.PanelRoot(models: shell.models, level: rootLevel, showsSearchRow: false, showsBars: false), rootLevel)
                .navigationDestination(for: PanelRoute.self) { PanelPage(shell: shell, route: $0) }
        }
    }
}

/// A pushed level: its page, with the system's Back at the leading edge (and its edge swipe) and the trailing buttons the panel's own bar
/// carries (Share on a card, Share and More on a trip). There is no Close: it did what Back does (D8). At the small detent a card's name
/// is the title, as the panel's bar shows it.
struct PanelPage: View {
    let shell: Shell2
    let route: PanelRoute

    private var models: PanelModels { shell.models }
    private var isCard: Bool { if case .place = route { true } else if case .stop = route { true } else { false } }

    var body: some View {
        IterScreens.PanelRoot(models: models, level: route, showsSearchRow: false, showsBars: false)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle(isCard && models.navigator.detent == .small ? models.find.card?.name ?? "" : "")
            .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { trailing } }
    }

    @ViewBuilder private var trailing: some View {
        if isCard {
            Button("Share", systemImage: "square.and.arrow.up") {}
        } else if case .trip = route {
            Button("Share", systemImage: "square.and.arrow.up") {}
            Menu { PanelTripMenuItems() } label: { Label("More", systemImage: "ellipsis") }
        }
    }
}
