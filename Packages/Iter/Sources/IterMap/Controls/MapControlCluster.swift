import IterFeatures
import SwiftUI

/// The map's controls (DESIGN.md 3.5): custom glass cluster 1 of 2. **One `GlassEffectContainer` holds every control on the
/// platform**, so they render in one pass and sample the same backdrop (G6).
///
/// | | iPhone, iPad | Mac |
/// |---|---|---|
/// | Stack: Map Modes, Location, 2D/3D | one capsule, 44 wide, three 44 pt cells with hairline dividers, top-trailing | the same at 36 pt cells |
/// | Compass | 44 circle, 8 under the stack, only while the heading is not north | 36 circle above the zoom capsule |
/// | Zoom | none (pinch) | one capsule, two 36 pt cells, bottom-trailing |
///
/// Each control is a `Button` in a glass capsule or circle made by `.glassEffect(.regular.interactive(), ...)`. Regular glass, never
/// clear, over the map (G8); symbols are monochrome (G10: no coral glyph over a coral route). The cells inside a capsule are plain
/// buttons: there is no glass on glass (G5). They act through `MapSession` and never reach the map view; the compass needle turns by
/// `session.heading`.
///
/// Place it over the map, filling it, **inside the safe area** (do not `ignoresSafeArea()` on it, though the map under it does):
/// `.overlay { MapControlCluster(session: session) }`. It measures from the safe area, so it sits 12 under the toolbar and 8 under
/// the status bar, and it adds the session's `insets.mark`, which is what the shell's surfaces put on top of the safe area (the
/// sidebar, the card, the inspector), so the "visible map" of 3.5 is what it measures from. The controls are the only part that
/// takes clicks; the rest of the view is clear and the map beneath keeps its gestures.
///
/// Reduce Transparency and Increase Contrast are the system glass's own: it goes frosted and gains its high-contrast edge by itself,
/// and the only custom drawing here (the dividers and the needle) strengthens with Increase Contrast. Under Reduce Motion the
/// compass appears without the materialise transition (G33).
public struct MapControlCluster: View {
    let session: MapSession
    @Namespace private var glass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var displayScale

    public init(session: MapSession) {
        self.session = session
    }

    private var cell: Double { MapInsetsPolicy.platformCell }
    private var compassIsVisible: Bool { MapControlState.compassIsVisible(heading: session.heading) }

    public var body: some View {
        let mark = session.insets.mark
        GlassEffectContainer(spacing: MapControlMetrics.groupGap) {
            ZStack {
                #if os(macOS)
                VStack(alignment: .trailing, spacing: MapControlMetrics.groupGap) {
                    stack
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, mark.top + MapControlMetrics.macTopGap)
                .padding(.trailing, mark.trailing + MapControlMetrics.trailingGap)

                VStack(alignment: .trailing, spacing: MapControlMetrics.groupGap) {
                    if compassIsVisible { compass }
                    zoom
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.bottom, mark.bottom + MapControlMetrics.macBottomGap)
                .padding(.trailing, mark.trailing + MapControlMetrics.trailingGap)
                #else
                VStack(alignment: .trailing, spacing: MapControlMetrics.groupGap) {
                    stack
                    if compassIsVisible { compass }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, mark.top + MapControlMetrics.touchTopGap)
                .padding(.trailing, mark.trailing + MapControlMetrics.trailingGap)
                #endif
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: compassIsVisible)
        .environment(\.mapControlCell, cell)
    }

    // MARK: The stack

    /// Map Modes, Location, 2D/3D in one capsule.
    private var stack: some View {
        VStack(spacing: 0) {
            MapModesMenu(session: session, cell: cell)
            divider
            cellButton(label: MapControlState.locationLabel(session.tracking),
                       hint: MapControlState.locationHint(session.tracking, supportsHeading: TrackingMode.platformSupportsHeading),
                       selected: session.tracking != .off) {
                session.locationButtonTapped()
            } content: {
                Image(systemName: MapControlState.locationSymbol(session.tracking))
            }
            divider
            cellButton(label: MapControlState.pitchLabel(pitch: session.pitch), hint: nil, selected: false) {
                session.toggle3D()
            } content: {
                Text(MapControlState.pitchCellText(pitch: session.pitch))
                    .font(.footnote.weight(.semibold))
            }
        }
        .foregroundStyle(.primary)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("stack", in: glass)
    }

    // MARK: The compass

    private var compass: some View {
        Button {
            session.resetNorth()
        } label: {
            CompassNeedle(degrees: MapControlState.needleDegrees(heading: session.heading), strong: contrast == .increased)
                .frame(width: cell, height: cell)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID("compass", in: glass)
        .glassEffectTransition(reduceMotion ? .identity : .materialize)
        .accessibilityLabel("Compass")
        .accessibilityValue(MapControlState.compassValue(heading: session.heading))
        .accessibilityHint("Turns the map to face north")
        .help("Face North")
    }

    // MARK: The zoom capsule (Mac)

    #if os(macOS)
    private var zoom: some View {
        VStack(spacing: 0) {
            cellButton(label: "Zoom In", hint: nil, selected: false) { session.zoomIn() } content: { Image(systemName: "plus") }
            divider
            cellButton(label: "Zoom Out", hint: nil, selected: false) { session.zoomOut() } content: { Image(systemName: "minus") }
        }
        .foregroundStyle(.primary)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("zoom", in: glass)
    }
    #endif

    // MARK: Pieces

    private func cellButton<Content: View>(label: String, hint: String?, selected: Bool, action: @escaping () -> Void,
                                           @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(width: cell, height: cell)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityHint(hint ?? "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// A hairline between two cells: one device pixel, and stronger under Increase Contrast.
    private var divider: some View {
        Rectangle()
            .fill(.primary.opacity(contrast == .increased ? 0.55 : 0.22))
            .frame(width: cell * 0.62, height: 1 / max(displayScale, 1))
    }
}

/// The compass needle: a kite, the north half in the primary colour and the south half faint, turned by `degrees`. Monochrome (G10).
struct CompassNeedle: View {
    var degrees: Double
    var strong: Bool

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let length = min(size.width, size.height) * 0.30
            let half = length * 0.34
            var north = Path()
            north.move(to: CGPoint(x: c.x, y: c.y - length))
            north.addLine(to: CGPoint(x: c.x - half, y: c.y))
            north.addLine(to: CGPoint(x: c.x + half, y: c.y))
            north.closeSubpath()
            var south = Path()
            south.move(to: CGPoint(x: c.x, y: c.y + length))
            south.addLine(to: CGPoint(x: c.x - half, y: c.y))
            south.addLine(to: CGPoint(x: c.x + half, y: c.y))
            south.closeSubpath()
            context.fill(south, with: .style(.primary.opacity(strong ? 0.6 : 0.32)))
            context.fill(north, with: .style(.primary))
        }
        .rotationEffect(.degrees(degrees))
        .accessibilityHidden(true)
    }
}

private struct MapControlCellKey: EnvironmentKey {
    static let defaultValue = MapInsetsPolicy.platformCell
}

extension EnvironmentValues {
    /// The cell size the cluster uses, for the views inside it.
    var mapControlCell: Double {
        get { self[MapControlCellKey.self] }
        set { self[MapControlCellKey.self] = newValue }
    }
}
