import SwiftUI
import IterFeatures
import IterScreens
import IterShell
import IterUI

/// The place card floating over the map (DESIGN.md 1.4, 2.4; wireframe 09): 360 wide, scrolling inside, on the system's glass, with Share
/// and Close as two 28 pt plain circles at its top-trailing corner (fills, not glass: they sit on the card's glass). The window places it,
/// 12 pt in from the sidebar and under the toolbar; Esc closes it. The Panel's card is one `ScrollView`, so the card takes the whole height
/// the window allows (up to 12 pt above its bottom) rather than its content's; that is about 1,700 pt, always taller than a window.
struct PlaceCardHost: View {
    let shell: Shell2
    let placeID: UUID

    private static let shape = RoundedRectangle(cornerRadius: Window2Layout.cardCorner, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: IterSpace.sm) {
                Spacer(minLength: 0)
                Button { } label: { Image(systemName: "square.and.arrow.up") }
                    .buttonStyle(CardCircleStyle())
                    .accessibilityLabel("Share")
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(CardCircleStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close")
            }
            .padding([.top, .horizontal], Window2Layout.cardInset)
            PanelRoot(models: shell.models, level: .place(placeID), showsSearchRow: false, showsBars: false)
        }
        .frame(width: Window2Layout.cardWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.isOnGlass, true)
        .clipShape(Self.shape)
        .glassEffect(.regular, in: Self.shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Place card")
        .focusSection()
    }

    /// Close steps back exactly one level, to the list the card was opened from (2.4): the card and what is over it in the sidebar's stack,
    /// whatever a trip open in the inspector has pushed after it. A function of its own so a test runs what the button runs.
    static func close(_ shell: Shell2, _ placeID: UUID) {
        shell.models.find.deselect()
        shell.navigator.back(from: .place(placeID))
    }

    private func close() { Self.close(shell, placeID) }
}

/// A symbol in a 28 pt circle on the control fill.
private struct CardCircleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(IterFont.body.weight(.semibold)).foregroundStyle(IterText.primary)
            .frame(width: Window2Layout.cardCircle, height: Window2Layout.cardCircle)
            .background(ModuleFill(), in: .circle)
            .contentShape(.circle)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
