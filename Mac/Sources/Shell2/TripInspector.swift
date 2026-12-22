import SwiftUI
import IterFeatures
import IterScreens
import IterShell
import IterUI

/// SCRATCH (item 8): the inspector's part of the path in a `NavigationStack(path:)` again, to see whether macOS 27.3 still logs
/// "Cycle detected through attribute" and drops the detail view when a level is pushed inside `.inspector`.
struct TripInspector: View {
    let shell: Shell2
    let tripID: UUID

    /// The inspector's levels over the trip, which is the stack's root page.
    private var pushed: Binding<[PanelRoute]> {
        let levels = shell.levels(\.inspector)
        return Binding(get: { Array(levels.wrappedValue.dropFirst()) },
                       set: { new in levels.wrappedValue = Array(levels.wrappedValue.prefix(1)) + new })
    }

    var body: some View {
        NavigationStack(path: pushed) {
            PanelRoot(models: shell.models, level: .trip(tripID), showsSearchRow: false, showsBars: true)
                .navigationDestination(for: PanelRoute.self) { PanelRoot(models: shell.models, level: $0, showsSearchRow: false, showsBars: true) }
        }
        .environment(\.isOnGlass, true)
        .focusSection()
    }
}
