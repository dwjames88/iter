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

    private var rootLevel: PanelRoute? { PanelStackPath.rootLevel(path) }

    var body: some View {
        NavigationStack(path: PanelStackPath.pushed($path)) {
            rootChrome(IterScreens.PanelRoot(models: shell.models, level: rootLevel, showsSearchRow: false, showsBars: false), rootLevel)
                .navigationDestination(for: PanelRoute.self) { PanelPage(shell: shell, route: $0) }
        }
    }
}

/// A pushed level: its page, with the system's Back at the leading edge (and its edge swipe) and the trailing buttons the panel's own bar
/// carries (Share on a card, Share and More on a trip). There is no Close: it did what Back does (D8). At the small detent the level's name
/// (a card's place, a trip's name) is the title, as the panel's bar shows it (`PanelModels.barTitle`).
struct PanelPage: View {
    let shell: Shell2
    let route: PanelRoute

    private var models: PanelModels { shell.models }
    private var isCard: Bool { if case .place = route { true } else if case .stop = route { true } else { false } }

    var body: some View {
        IterScreens.PanelRoot(models: models, level: route, showsSearchRow: false, showsBars: false)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle(models.levelTitle(for: route) ?? models.barTitle(for: route, detent: models.navigator.detent) ?? "")
            .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { trailing } }
    }

    @ViewBuilder private var trailing: some View {
        if isCard {
            PageBarItems.share(models: models)
        } else if case .trip(let id) = route {
            PageBarItems.trip(models: models, trip: id)
        }
    }
}

/// The trailing buttons of a pushed page as the system's toolbar draws them, once for the phone's page and the iPad's inspector (the
/// Panel's own bar draws circles of its own). Group content, so each button stays its own toolbar item.
enum PageBarItems {
    /// A card's Share: the system's share sheet for the open card's Apple Maps link (nothing of the place is stored). Pressable once the card is read.
    @MainActor @ViewBuilder static func share(models: PanelModels) -> some View {
        if let url = models.shareURL {
            ShareLink(item: url, subject: Text(models.shareSubject)) { Label("Share", systemImage: "square.and.arrow.up") }
        } else {
            Button("Share", systemImage: "square.and.arrow.up") {}.disabled(true)
        }
    }

    /// A trip's More, the menu being the Panel's. There is no Share here until something answers it (the Panel's bar has none either: `panelTripShare`).
    @MainActor @ViewBuilder static func trip(models: PanelModels, trip: UUID) -> some View {
        Menu { PanelTripMenuItems(onTripSettings: PanelTripMenuItems.opener(models: models, trip: trip), models: models, trip: trip) } label: { Label("More", systemImage: "ellipsis") }
    }
}
