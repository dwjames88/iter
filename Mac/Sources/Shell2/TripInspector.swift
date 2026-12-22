import SwiftUI
import IterFeatures
import IterScreens
import IterShell
import IterUI

/// The open trip in the inspector (DESIGN.md 1.4): the trip is the inspector's page, and a stop's card takes its place while one is open
/// (`PanelPathSplit.inspector`, which also holds a place card while the sidebar is hidden and the card cannot float), with the Panel's
/// Back to return, so the map and the Library stay on screen beside it.
///
/// This is not a `NavigationStack`, as the sidebar's is. A stack inside `.inspector` that pushes a level takes the whole detail column's
/// view graph down on macOS 27.3 ("Cycle detected through attribute", "NSHostingView is being laid out reentrantly"): the map leaves
/// its window until the level is popped, and `Shell2Tests.oneMapStaysUnderEveryPanelState` fails at the stop. The same stack in the sidebar
/// is fine. Without it the only thing lost is the push animation, which `PanelRoot` replaces with its own cross-fade.
struct TripInspector: View {
    let shell: Shell2
    let tripID: UUID

    var body: some View {
        Group {
            if let top = shell.navigator.split.inspector.last {
                PanelRoot(models: shell.models, level: top, showsSearchRow: false, showsBars: true)
            } else {
                TripView(models: shell.models, tripID: tripID)
            }
        }
        .environment(\.isOnGlass, true)
        .focusSection()
    }
}
