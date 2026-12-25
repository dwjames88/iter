import SwiftUI
import IterFeatures
import IterScreens
import IterShell
import IterUI

/// The sidebar column (DESIGN.md 1.4, REVIEW-12 section C): the Library as the system's sidebar list, each trip opening to its days, and the panel's stack over the part of the navigator's path
/// before the open trip, one Panel level per route. Suggestions and Results replace the Library in the same list (2.2), so they are the root page drawn in place; every other level is a
/// push. A card is the stack's top level only when it is docked: otherwise it floats over the map (`PlaceCardHost`) and is left out here.
/// The trip is not the sidebar's stack: it is the content column's. The Library stays on screen with the open trip, or its day, selected.
struct SidebarPanel: View {
    let shell: Shell2
    let docksCard: Bool

    private var models: PanelModels { shell.models }
    /// The levels the stack draws: the sidebar's, less a card that floats over the map, which stays where it is when the stack writes back.
    private var levels: Binding<[PanelRoute]> {
        let sidebar = shell.levels(\.sidebar)
        return Binding(get: { Window2Layout.stackLevels(of: sidebar.wrappedValue, docked: docksCard) },
                       set: { new in
                           let floating = Window2Layout.floatingCard(in: sidebar.wrappedValue, docked: docksCard)
                           sidebar.wrappedValue = new + (floating.map { [PanelRoute.place($0)] } ?? [])
                       })
    }

    /// The stack's root page: Suggestions or Results when a search is up, else the Library (the Go tray, which the Mac does not run yet, keeps the Panel's own root).
    @ViewBuilder private var rootPage: some View {
        let root = PanelStackPath.rootLevel(levels.wrappedValue)
        if root == nil, models.navigator.root == .home {
            SidebarLibrary(models: models, selection: Binding(get: { shell.sidebarSelection }, set: { shell.select($0) }))
        } else {
            PanelRoot(models: models, level: root, showsSearchRow: false, showsBars: false)
        }
    }

    var body: some View {
        NavigationStack(path: PanelStackPath.pushed(levels)) {
            rootPage
                .modifier(SidebarSearch(shell: shell))
                .navigationDestination(for: PanelRoute.self) { PanelRoot(models: models, level: $0, showsSearchRow: false, showsBars: true).shell2SidebarPage() }
        }
        .environment(\.isOnGlass, true)
        .focusSection()
    }
}

/// The system's search field at the top of the sidebar (1.4), for the whole split view, so it stays while the sidebar's stack pushes (a docked
/// card) and keeps its focus: one field serves Home, Suggestions and Results (2.2). It does what the panel's own search row does: focusing
/// brings Suggestions up, Return shows Results, and clearing Results puts Home back.
struct SidebarSearch: ViewModifier {
    let shell: Shell2

    @Bindable private var find: FindModel
    @FocusState private var focused: Bool
    @Environment(\.locale) private var locale

    init(shell: Shell2) {
        self.shell = shell
        find = shell.models.find
    }

    private var navigator: AppNavigator { shell.navigator }

    func body(content: Content) -> some View {
        content
            .searchable(text: $find.text, placement: .sidebar, prompt: Text(PanelSearchPrompt.text(locale: locale)))
            .searchFocused($focused)
            .onSubmit(of: .search) { navigator.submitSearch(find) }
            // Focusing the field brings Suggestions up over what is showing; leaving it empty-handed puts Home back.
            .onChange(of: focused) { _, isFocused in
                if isFocused { navigator.beginSearch() } else if navigator.isSearching, find.text.isEmpty { navigator.clearSearch(find) }
            }
            // The clear button (and Esc in the field) on Results ends the search.
            .onChange(of: find.text) { old, new in
                if new.isEmpty, !old.isEmpty { navigator.clearSearchField(find) }
            }
            // ⌘F and the Search button: the field takes focus (the user's own, so launch's settling never takes it back).
            .onChange(of: navigator.searchFocusRequest) {
                shell.searchFocus?.focusField()
                focused = true
            }
    }
}
