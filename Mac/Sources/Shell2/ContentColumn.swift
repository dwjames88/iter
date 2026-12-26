import SwiftUI
import IterFeatures
import IterScreens
import IterShell

/// The middle column (DESIGN.md 1.4, REVIEW-12 section C): the open trip's own page. Its root is the trip's overview or the day chosen in the sidebar (`Shell2.tripPage`); a stop, or the Add Stop
/// page, is pushed over it inside this column's own stack with the system's Back, and what the stack holds is the trip's part of the navigator's path (`PanelPathSplit.inspector`).
/// The column is opaque, on the window's ordinary background, and its boxes are opaque system fills (`panelInspectorSurface`): content is not drawn on glass. With no trip open it is empty and
/// 0 wide (`MainWindow2`).
///
/// A stack inside `.inspector` took the whole detail column down on macOS 27.3 (the old trip inspector, removed with this change); a stack in a split view's content column does not (measured in the
/// columns laboratory of this change: columns and map unchanged after a push).
struct ContentColumn: View {
    let shell: Shell2

    var body: some View {
        if let trip = shell.navigator.split.trip {
            NavigationStack(path: shell.levels(\.inspector)) {
                onTheSurface(rootPage(trip))
                    .navigationDestination(for: PanelRoute.self) { route in onTheSurface(pushed(route)) }
            }
            .id(trip)   // another trip is another stack
            .onChange(of: shell.navigator.addPriceRequest) {   // a day's Add Price: the overview, at its Fuel box
                if let asked = shell.navigator.addPriceTrip { shell.showPrice(trip: asked) }
            }
            // The Mac has no vehicle-chooser page: whatever pushes it (a stop's road section) gets the overview with the Vehicle row's pop-up open.
            .onChange(of: shell.navigator.split.inspector.last) { _, top in shell.columnTopChanged(to: top) }
            .focusSection()
        } else {
            Color.clear
        }
    }

    /// A page of the column on its surface, which is set on each page: what is set around the stack does not reach a pushed one. The window's toolbar draws no background (`MainWindow2`), so what
    /// scrolls is clipped to the safe area: it ends under the window's title and does not run through it, and behind the title is the surface's own ground.
    private func onTheSurface(_ page: some View) -> some View { page.clipped().panelInspectorSurface() }

    /// The trip's overview, or the page of the day chosen in the sidebar (`Shell2.tripPage`). A day row on the overview chooses the day as the sidebar's day row does.
    @ViewBuilder private func rootPage(_ trip: UUID) -> some View {
        switch shell.tripPage {
        case .overview:
            TripOverviewPage(models: shell.models, tripID: trip, wantsPrice: shell.column.wantsPrice, priceShown: { shell.column.priceShown() },
                             wantsVehicle: shell.column.wantsVehicle, vehicleShown: { shell.column.vehicleShown() }) { day in
                shell.select(.day(trip: trip, day: day))
            }
        case .day:
            DayPage(models: shell.models, tripID: trip)
        }
    }

    /// A level over the root page: a stop's card, the Add Stop page, and the road-trip levels while they exist. The system draws Back; the Panel's own bar is off.
    @ViewBuilder private func pushed(_ route: PanelRoute) -> some View {
        if case .tripVehicle = route {
            Color.clear   // the Mac has no such page: the column pops it at once for the overview's pop-up (`Shell2.columnTopChanged`)
        } else {
            // The window's title is taken from the page on top: a stop's page says the trip's name and subtitle like the pages under it (it read "Iter" with none).
            PanelRoot(models: shell.models, level: route, showsSearchRow: false, showsBars: false).windowTitles(shell)
        }
    }
}
