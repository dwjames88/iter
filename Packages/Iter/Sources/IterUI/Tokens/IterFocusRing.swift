import SwiftUI

public extension EnvironmentValues {
    /// Draws every `iterFocusRing` as if its control had keyboard focus: for previews and snapshot tests, which cannot focus
    /// anything. Off in the app.
    @Entry var iterShowsFocusRing: Bool = false

    /// Outlines the hit area of the controls that draw one (the week grid's cells), so a render shows what a finger or a pointer can
    /// hit. For previews and snapshot tests. Off in the app.
    @Entry var iterShowsHitAreas: Bool = false
}

/// The keyboard focus ring of a custom control (DESIGN 9, `stroke/focusRingWidth` and `stroke/focusRingOffset`): 3 pt, 2 pt clear
/// of the control, in `focus/ring`, which holds 3:1 against the window. System controls draw their own; this is for the timeline
/// rows and the week grid's cells, which are buttons the system draws nothing around.
///
/// Apply it **inside** the button's label, so the environment's `isFocused` is the button's. Pass the control's own corner radius;
/// the ring is concentric with it. Pair it with `.focusEffectDisabled()` on the button so the system draws no second ring.
public struct IterFocusRing: ViewModifier {
    public var cornerRadius: CGFloat

    @Environment(\.isFocused) private var isFocused
    @Environment(\.iterShowsFocusRing) private var forced
    @Environment(\.self) private var env

    public init(cornerRadius: CGFloat) { self.cornerRadius = cornerRadius }

    public func body(content: Content) -> some View {
        content.overlay {
            if isFocused || forced {
                let reach = IterStroke.focusRingOffset + IterStroke.focusRingWidth / 2
                RoundedRectangle(cornerRadius: cornerRadius + reach, style: .continuous)
                    .stroke(IterColor.resolve("focus/ring", in: env), lineWidth: IterStroke.focusRingWidth)
                    .padding(-reach)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

public extension View {
    /// The focus ring of a custom control, concentric with `cornerRadius` (see `IterFocusRing`).
    func iterFocusRing(cornerRadius: CGFloat) -> some View { modifier(IterFocusRing(cornerRadius: cornerRadius)) }
}
