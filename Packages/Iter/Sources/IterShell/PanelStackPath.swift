import SwiftUI
import IterFeatures

/// How a stack of panel levels is drawn by a `NavigationStack(path:)` (DESIGN.md 1.2 to 1.4): the sheet's whole path, the sidebar's part of it.
/// Suggestions and Results replace Home in the same list (2.2), so the ones at the foot of the stack are the root page drawn in place, and
/// every level above them is a push.
public enum PanelStackPath {
    /// How many levels at the foot of `levels` are drawn in place on the root page.
    public static func inPlace(_ levels: [PanelRoute]) -> Int { levels.prefix { $0 == .suggestions || $0 == .results }.count }

    /// The level the root page draws: the last of those, nil for Home (or the Go tray).
    public static func rootLevel(_ levels: [PanelRoute]) -> PanelRoute? { levels.prefix(inPlace(levels)).last }

    /// The levels a `NavigationStack` pushes: `levels` less the ones drawn in place. A push or a pop is written back after them.
    public static func pushed(_ levels: Binding<[PanelRoute]>) -> Binding<[PanelRoute]> {
        Binding(get: { Array(levels.wrappedValue.dropFirst(inPlace(levels.wrappedValue))) },
                set: { new in
                    let all = levels.wrappedValue
                    levels.wrappedValue = Array(all.prefix(inPlace(all))) + new
                })
    }
}
