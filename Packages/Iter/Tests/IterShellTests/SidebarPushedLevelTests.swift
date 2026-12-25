#if os(macOS)
import AppKit
import SwiftUI
import Testing
import IterFeatures
import IterModel
import IterScreens
@testable import IterShell

/// A level pushed in the Mac sidebar's navigation stack, drawn in a plain AppKit window (the operator's first look at candidate 4: the Garage level was a blank white panel and the docked
/// place card an empty column). The stack is the real one (`NavigationSplitView` sidebar, `NavigationStack(path:)`, `PanelRoot` pages with their bars) and what is read is AppKit's:
/// the scroll views and tables under the sidebar column, their laid-out frame and a table's rows. A lab of eleven variants found the cause: every `VStack { bar; list }` page under the
/// system's back button was laid out at the foot of the column with no height; with the button hidden (`shell2SidebarPage()`) it gets the column. The real window is the hosted suite's.
@MainActor
@Suite("Pushed level in the Mac sidebar", .serialized, .timeLimit(.minutes(4))) struct SidebarPushedLevelTests {
    private final class HiddenWindow: NSWindow {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    struct Replica: View {
        let shell: Shell2
        let level: PanelRoute
        let fixed: Bool
        @State private var path: [PanelRoute]

        init(shell: Shell2, level: PanelRoute, fixed: Bool) {
            self.shell = shell
            self.level = level
            self.fixed = fixed
            _path = State(initialValue: [level])
        }

        var body: some View {
            NavigationSplitView(columnVisibility: .constant(.all)) {
                NavigationStack(path: $path) {
                    PanelRoot(models: shell.models, level: nil, showsSearchRow: false, showsBars: false)
                        .searchable(text: .constant(""), placement: .sidebar, prompt: Text("Search"))
                        .navigationDestination(for: PanelRoute.self) { route in
                            if fixed {
                                PanelRoot(models: shell.models, level: route, showsSearchRow: false, showsBars: true).shell2SidebarPage()
                            } else {
                                PanelRoot(models: shell.models, level: route, showsSearchRow: false, showsBars: true)
                            }
                        }
                }
                .focusSection()
            } detail: { Color.gray.opacity(0.2) }
        }
    }

    struct Found { var height: CGFloat; var minY: CGFloat; var rows: Int?; var description: String }

    /// The tallest scroll view or table under the sidebar column, once SwiftUI has laid out (counted turns).
    static func measure(level: PanelRoute, fixed: Bool, vehicles: Bool = false) async throws -> [Found] {
        _ = NSApplication.shared
        let shell = try ShellFixture.shell()
        if vehicles, let store = shell.models.container.costsStore {
            for (index, garage) in CostsPreviewData.montana().seed.vehicles.enumerated() { store.saveVehicle(garage.vehicle, makeDefault: index == 0, actionName: "Add Vehicle", undoManager: nil) }
        }
        let window = HiddenWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820), styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Replica(shell: shell, level: level, fixed: fixed))
        window.setFrame(NSRect(x: -30_000, y: -30_000, width: 1280, height: 820), display: false)
        window.orderBack(nil)
        defer { window.orderOut(nil); window.close() }
        let host = window.contentView!
        for _ in 0..<150 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(10)) }
        func firstSplit(_ view: NSView) -> NSSplitView? { (view as? NSSplitView) ?? view.subviews.lazy.compactMap(firstSplit).first }
        guard let column = firstSplit(host)?.arrangedSubviews.first else { return [] }
        var out: [Found] = [], queue: [NSView] = [column]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if view is NSScrollView || view is NSTableView {
                // What is on screen is the scroll view's frame: a table's own frame is its content, which is tall even when its scroll view has no height.
                let shown = (view as? NSTableView)?.enclosingScrollView ?? view
                let frame = host.convert(shown.bounds, from: shown)
                out.append(Found(height: frame.height, minY: frame.minY, rows: (view as? NSTableView)?.numberOfRows,
                                 description: "\(type(of: view)) in a scroll view \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))" + ((view as? NSTableView).map { " rows=\($0.numberOfRows)" } ?? "")))
            }
            queue.append(contentsOf: view.subviews)
        }
        return out
    }

    @Test func theGarageLevelHasTheColumnAndItsVehicleRows() async throws {
        let found = try await Self.measure(level: .garage, fixed: true, vehicles: true)
        #expect(found.contains { $0.height > 100 && ($0.rows ?? 1) >= 1 }, "a list with a laid-out height and a row for the vehicle: \(found.map(\.description))")
    }

    @Test func aListLevelHasTheColumn() async throws {
        let found = try await Self.measure(level: .allTrips, fixed: true)
        #expect(found.contains { $0.height > 100 }, "See All's list has a laid-out height: \(found.map(\.description))")
    }

    @Test func theCauseIsTheSystemBackButton_withoutTheModifierThePageCollapses() async throws {
        let found = try await Self.measure(level: .allTrips, fixed: false)
        // This is the premise of the fix: if a later system lays the page out without the modifier, this fails, and the modifier can go.
        #expect(found.allSatisfy { $0.height < 10 }, "without shell2SidebarPage() the pushed page has no height: \(found.map(\.description))")
    }
}
#endif
