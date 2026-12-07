import SwiftUI

/// Collects the frames of named parts of a component, for tests that measure what was built against what the spec says (cell sizes,
/// label offsets, row heights). Nothing in the app sets one: `iterProbe` is nil there and `.iterProbe(_:)` adds nothing.
///
/// A test puts `.coordinateSpace(name: LayoutProbe.space)` on the root of the view it renders and `\.iterProbe` in the environment;
/// after the render, `frames` holds each part's frame in that space.
@MainActor
public final class LayoutProbe {
    public static let space = "iterProbeRoot"

    public private(set) var frames: [String: CGRect] = [:]

    public init() {}

    func record(_ name: String, _ frame: CGRect) { frames[name] = frame }

    public func frame(_ name: String) -> CGRect? { frames[name] }

    /// The names that start with `prefix`, in a stable order.
    public func names(withPrefix prefix: String) -> [String] { frames.keys.filter { $0.hasPrefix(prefix) }.sorted() }
}

public extension EnvironmentValues {
    @Entry var iterProbe: LayoutProbe?
    /// A prefix for the names a component reports, so a test can tell one row's parts from another's ("r3." gives "r3.node").
    @Entry var iterProbePrefix: String = ""
}

public extension View {
    /// Reports this view's frame to the environment's `LayoutProbe`, if there is one.
    func iterProbe(_ name: String) -> some View { modifier(ProbeModifier(name: name)) }
}

private struct ProbeModifier: ViewModifier {
    let name: String
    @Environment(\.iterProbe) private var probe
    @Environment(\.iterProbePrefix) private var prefix

    func body(content: Content) -> some View {
        if let probe {
            content.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(LayoutProbe.space)) } action: { [prefix, name] in probe.record(prefix + name, $0) }
        } else {
            content
        }
    }
}
