import IterFeatures
import SwiftUI

/// A surface that floats over the map and so changes where MapKit puts the Apple Maps mark and where the camera frames (3.7).
public enum MapSurface: Hashable, Sendable {
    case toolbar, sidebar, card, inspector
}

/// The real frames of the surfaces, as they report them, in the map container's coordinate space.
struct MapSurfaceFrames: PreferenceKey {
    static let defaultValue: [MapSurface: CGRect] = [:]
    static func reduce(value: inout [MapSurface: CGRect], nextValue: () -> [MapSurface: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

enum MapSurfaceSpace {
    static let name = "iter.map.surfaces"
}

extension View {
    /// The container the map and its surfaces share. Surfaces report their frames in its space.
    public func mapSurfaceSpace() -> some View {
        coordinateSpace(name: MapSurfaceSpace.name)
    }

    /// Reports this view's real frame as one of the surfaces over the map ("a `GeometryReader` on each, not constants", 3.7). A
    /// surface that is not showing is simply not in the tree, and its inset goes back to zero.
    public func mapSurface(_ surface: MapSurface) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: MapSurfaceFrames.self,
                                       value: [surface: proxy.frame(in: .named(MapSurfaceSpace.name))])
            }
        }
    }

    /// On the container: turns the surfaces' reported frames and the container's real safe area into the session's insets, by the Mac
    /// rules of 3.7 (`MapInsetsPolicy.mac`). Put it outside any `ignoresSafeArea()`, so it sees the system's safe area (the toolbar,
    /// and a sidebar that floats over the map) and gives MapKit only what is on top of that. A surface that reports no frame counts
    /// for what the safe area already holds.
    public func publishesMacMapInsets(to session: MapSession) -> some View {
        modifier(MacInsetsPublisher(session: session))
    }
}

private struct MacInsetsPublisher: ViewModifier {
    let session: MapSession
    @State private var frames: [MapSurface: CGRect] = [:]
    @State private var safeArea = EdgeInsets()

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.safeAreaInsets, initial: true) { _, new in
                        safeArea = new
                        publish(frames: frames, safeArea: new)
                    }
                }
            }
            .onPreferenceChange(MapSurfaceFrames.self) { new in
                MainActor.assumeIsolated {
                    frames = new
                    publish(frames: new, safeArea: safeArea)
                }
            }
    }

    @MainActor
    private func publish(frames: [MapSurface: CGRect], safeArea: EdgeInsets) {
        let surfaces = MapInsetsPolicy.MacSurfaces(toolbarHeight: frames[.toolbar].map { Double($0.height) } ?? 0,
                                                   sidebarWidth: frames[.sidebar].map { Double($0.width) } ?? 0,
                                                   cardWidth: frames[.card].map { Double($0.width) } ?? 0,
                                                   inspectorWidth: frames[.inspector].map { Double($0.width) } ?? 0)
        let system = MapEdgeInsets(top: Double(safeArea.top), leading: Double(safeArea.leading), bottom: Double(safeArea.bottom),
                                   trailing: Double(safeArea.trailing))
        session.setInsets(MapInsetsPolicy.mac(surfaces, systemSafeArea: system))
    }
}
