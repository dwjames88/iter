import SwiftUI

import IterShell

extension FocusedValues {
    /// The focused window's new-shell state, for the menu commands that act on it (Edit ▸ Search, Trip ▸ Trip Settings…). nil in an old-shell window.
    @Entry var shell2: Shell2?

    /// The focused window's shell, for the menu commands. A scene value, so commands work with nothing focused in the window.
    @Entry var windowShell: WindowShell?
}
