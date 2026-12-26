import Foundation
import SwiftUI
import IterFeatures
import IterScreens
import IterShell

/// The window's title and subtitle (DESIGN 2.10), one answer for every page the window can show: the open trip's name with its dates, days and distance under it, at every depth of the content column's
/// stack (a stop pushed over a day keeps them), and the app's name with no trip open. The system takes the window's title from the page on top of the content column, so each page asks for these.
@MainActor
enum WindowTitles {
    /// The app's name, the title with no trip open.
    static let app = "Iter"

    /// The open trip's name; nil with none open.
    static func tripName(_ shell: Shell2) -> String? {
        shell.navigator.split.trip.flatMap { id in shell.models.library.trips.first { $0.id == id }?.name }
    }

    static func title(_ shell: Shell2) -> String { tripName(shell) ?? app }

    /// "Jun 12–13 · 2 days · 501.0 mi", empty with no trip open or before its header is read.
    static func subtitle(_ shell: Shell2) -> String {
        guard let trip = shell.navigator.split.trip else { return "" }
        let build = shell.models.buildModel(for: trip)
        guard let header = build.header else { return "" }
        return TripSubtitle.text(header, isLoadingDrives: build.isLoadingDrives, today: shell.models.library.today, locale: shell.models.container.options.clockLocale)
    }
}

extension View {
    /// The window's title and subtitle for the page this is. With no trip open the title is the window's for the Window menu and Mission Control and is not drawn: the content column is 0 wide,
    /// so it stood on the map, where the app's name says nothing and could hardly be read.
    func windowTitles(_ shell: Shell2) -> some View {
        navigationTitle(WindowTitles.title(shell)).navigationSubtitle(WindowTitles.subtitle(shell))
            .toolbar(removing: WindowTitles.tripName(shell) == nil ? .title : nil)
    }
}
