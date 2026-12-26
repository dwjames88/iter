import Foundation
import IterFeatures
import IterScreens

/// A command of the Mac toolbar's menus. A command nobody has wired is disabled, not hidden (section 8), and says who wires it.
public struct Shell2Command: Identifiable, Sendable {
    public let title: String
    public let isEnabled: Bool
    /// Who wires a disabled command (nil when it works).
    public let owner: String?
    private let action: (@MainActor (AppNavigator) -> Void)?

    public var id: String { title }

    init(_ title: String, action: @escaping @MainActor (AppNavigator) -> Void) {
        self.title = title
        isEnabled = true
        owner = nil
        self.action = action
    }

    init(disabled title: String, owner: String) {
        self.title = title
        isEnabled = false
        self.owner = owner
        action = nil
    }

    /// What choosing it does. A disabled command does nothing.
    @MainActor public func perform(on navigator: AppNavigator) {
        guard isEnabled else { return }
        action?(navigator)
    }
}

/// The menus of the Mac window's toolbar (DESIGN 2.10), one table for the toolbar and the tests.
public enum Shell2Commands {
    /// Edit ▸ Search, ⌘F (DESIGN section 8): focuses the sidebar's field. The window's `SidebarSearch` answers the request.
    @MainActor public static func search(on shell: Shell2) { shell.navigator.focusSearch() }

    /// Trip ▸ Trip Settings… (DESIGN 2.13, section 8): opens Trip Settings for the trip open in the window. nil where there is nothing to open: no trip open,
    /// or a container with no costs store (every live library today). The rule is the trip More menu's own (`PanelTripMenuItems.opener`), so the menu bar and
    /// the More menu cannot disagree.
    @MainActor public static func tripSettings(for shell: Shell2) -> (() -> Void)? {
        PanelTripMenuItems.opener(models: shell.models, trip: shell.navigator.split.trip)
    }

    /// File ▸ Close Trip (DESIGN section 8, row "Close Trip"): what the sidebar's triangle on the open trip's row does, `navigator.closeTrip()`: the content column goes to 0 wide and the map takes the
    /// room. nil with no trip open, which is the menu item disabled. It has no keyboard shortcut (⌘W is the window's Close).
    @MainActor public static func closeTrip(for shell: Shell2) -> (() -> Void)? {
        guard shell.navigator.split.trip != nil else { return nil }
        return { shell.navigator.closeTrip() }
    }

    /// Trip ▸ Duplicate, Move to Folder, Delete (DESIGN 2.5 Bar, section 8): the actions of the trip's More menu, on the trip open in the window; the same ones the sidebar row's context menu runs
    /// (`SidebarTripActions`, which are the iPhone's `TripMenuActions`). nil with no trip open, or one the library no longer has: the items are disabled. No keyboard shortcut.
    @MainActor public static func tripActions(for shell: Shell2) -> SidebarTripActions? {
        guard let trip = shell.navigator.split.trip, shell.models.library.tripRow(id: trip) != nil else { return nil }
        return SidebarTripActions(models: shell.models, tripID: trip)
    }

    /// Add: "New Trip…, New Folder, Drop Pin".
    public static let add: [Shell2Command] = [
        Shell2Command("New Trip…") { $0.present(.newTrip(templateID: nil, firstPlace: nil)) },
        Shell2Command(disabled: "New Folder", owner: "phase 2: the new shell's Library"),
        Shell2Command(disabled: "Drop Pin", owner: "phase 3: the Maps functions"),
    ]

    /// Share, in a trip (after the system's share link).
    public static let tripShare: [Shell2Command] = [
        Shell2Command(disabled: "Send to iPhone…", owner: "after V6 (TC7): the send file's host"),
        Shell2Command(disabled: "Export…", owner: "after V6 (TC7): the export's host"),
    ]
}
