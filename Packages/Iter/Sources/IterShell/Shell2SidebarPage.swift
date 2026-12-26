import SwiftUI
import IterUI

extension View {
    /// A level pushed in the Mac sidebar's navigation stack. Its own bar (`PanelBar`) draws Back, so the system's back button is hidden. Left on, macOS 26 draws a second
    /// "‹ Garage" bar at the foot of the column, and the level's `VStack { bar; list }` is laid out at the bottom of the column with no height: a Garage with its vehicles
    /// showed as a blank white panel, and a docked place card as an empty column (the operator's first look at candidate 4; the lab in `SidebarPushedLevelTests`
    /// measured every variant: a VStack under the system back button gets 0 pt, with the button hidden it gets the column).
    ///
    /// The sidebar is glass, so its boxes take the translucent system fills (`isOnGlass`). That is set here too: what the sidebar sets around its stack reaches the root page and not a pushed
    /// one, whose boxes drew First Light's module colour (a found place's card was beige beside the root page's grey chips).
    public func shell2SidebarPage() -> some View { navigationBarBackButtonHidden(true).environment(\.isOnGlass, true) }
}
