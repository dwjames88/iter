import AppKit
import SwiftUI
import IterFeatures
import IterScreens
import IterShell

/// The middle column (DESIGN.md 1.4, REVIEW-12 section C): the open trip's own page. Its root is the trip's overview or the day chosen in the sidebar (`Shell2.tripPage`); a stop, or the Add Stop
/// page, is pushed over it inside this column's own stack with the system's Back, and what the stack holds is the trip's part of the navigator's path (`PanelPathSplit.inspector`).
/// The column is opaque, on the window's ordinary background: content is not drawn on glass. With no trip open it is empty and 0 wide (`MainWindow2`).
///
/// A stack inside `.inspector` took the whole detail column down on macOS 27.3 (`TripInspector`); a stack in a split view's content column does not (measured in `SidebarPushedLevelTests`' neighbour,
/// the columns laboratory of this change: columns and map unchanged after a push).
struct ContentColumn: View {
    let shell: Shell2

    var body: some View {
        if let trip = shell.navigator.split.trip {
            NavigationStack(path: shell.levels(\.inspector)) {
                rootPage(trip)
                    .navigationDestination(for: PanelRoute.self) { route in pushed(route) }
            }
            .id(trip)   // another trip is another stack
            .background(Color(nsColor: .windowBackgroundColor))
            .focusSection()
        } else {
            Color.clear
        }
    }

    /// The trip's overview or the day's page. Step 1: both are the trip's page as the inspector drew it, in this column; the overview and the day page replace them next.
    @ViewBuilder private func rootPage(_ trip: UUID) -> some View {
        PanelRoot(models: shell.models, level: .trip(trip), showsSearchRow: false, showsBars: false)
    }

    /// A level over the root page: a stop's card, the Add Stop page, and the road-trip levels while they exist. The system draws Back; the Panel's own bar is off.
    @ViewBuilder private func pushed(_ route: PanelRoute) -> some View {
        PanelRoot(models: shell.models, level: route, showsSearchRow: false, showsBars: false)
    }
}
