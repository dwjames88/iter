import SwiftUI
import IterFeatures
import IterScreens
import IterShell
import IterUI

/// The sidebar column (DESIGN.md 1.4): the panel's stack over the part of the navigator's path before the open trip, one Panel level per
/// route. Suggestions and Results replace Home in the same list (2.2), so they are the root page drawn in place; every other level is a
/// push. A card is the stack's top level only when it is docked: otherwise it floats over the map (`PlaceCardHost`) and is left out here.
/// The trip is not the sidebar's: the Library stays on screen with the open trip selected.
struct SidebarPanel: View {
    let shell: Shell2
    let docksCard: Bool

    private var models: PanelModels { shell.models }
    private var navigator: AppNavigator { shell.navigator }
    private var levels: [PanelRoute] { Window2Layout.stackLevels(of: navigator.split.sidebar, docked: docksCard) }

    /// The pushed levels; a push or a pop is written back into the navigator's whole path, with a card that floats staying where it is.
    private var pushed: Binding<[PanelRoute]> {
        Binding(get: { Array(levels.dropFirst(Window2Layout.inPlace(levels))) },
                set: { new in
                    var split = navigator.split
                    let floating = Window2Layout.floatingCard(in: split.sidebar, docked: docksCard)
                    split.sidebar = Array(levels.prefix(Window2Layout.inPlace(levels))) + new + (floating.map { [PanelRoute.place($0)] } ?? [])
                    if split.path != navigator.path { navigator.path = split.path }
                })
    }

    var body: some View {
        NavigationStack(path: pushed) {
            PanelRoot(models: models, level: Window2Layout.rootLevel(levels), showsSearchRow: false, showsBars: false)
                .modifier(SidebarSearch(shell: shell))
                .navigationDestination(for: PanelRoute.self) { PanelRoot(models: models, level: $0, showsSearchRow: false, showsBars: true) }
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

    init(shell: Shell2) {
        self.shell = shell
        find = shell.models.find
    }

    private var navigator: AppNavigator { shell.navigator }

    func body(content: Content) -> some View {
        content
            .searchable(text: $find.text, placement: .sidebar, prompt: "Places, spots or a request")
            .searchFocused($focused)
            .onSubmit(of: .search) { find.submit(); navigator.showResults() }
            // Focusing the field brings Suggestions up over what is showing; leaving it empty-handed puts Home back.
            .onChange(of: focused) { _, isFocused in
                if isFocused { navigator.beginSearch() } else if navigator.top == .suggestions, find.text.isEmpty { navigator.clearSearch() }
            }
            // The clear button (and Esc in the field) on Results ends the search.
            .onChange(of: find.text) { old, new in
                if new.isEmpty, !old.isEmpty, navigator.top == .results { find.clear(); navigator.clearSearch() }
            }
            .onChange(of: navigator.searchFocusRequest) { focused = true }
    }
}
