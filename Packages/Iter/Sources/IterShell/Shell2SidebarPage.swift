import SwiftUI

extension View {
    /// A level pushed in the Mac sidebar's navigation stack. Its own bar (`PanelBar`) draws Back, so the system's back button is hidden. Left on, macOS 26 draws a second
    /// "‹ Garage" bar at the foot of the column, and the level's `VStack { bar; list }` is laid out at the bottom of the column with no height: a Garage with its vehicles
    /// showed as a blank white panel, and a docked place card as an empty column (the operator's first look at candidate 4; the lab in `SidebarPushedLevelTests`
    /// measured every variant: a VStack under the system back button gets 0 pt, with the button hidden it gets the column).
    public func shell2SidebarPage() -> some View { navigationBarBackButtonHidden(true) }
}
