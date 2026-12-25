import AppKit
import SwiftUI
import Testing
import IterFeatures
import IterShell
import IterScreens
@testable import Iter

/// Where the Garage lives on the Mac (ITEM 3, the operator's first look at candidate 4, and REVIEW-12 finding 9). `-IterPanel garage` drew a blank white panel in the sidebar under a back
/// chevron with a second "‹ Garage" bar at the foot of the column: a pushed level was laid out with no height (the cause and its pin are `Shell2DockedCardTests` here and
/// `SidebarPushedLevelTests` in the package). The Garage is now the Settings window's tab on the Mac, and nothing in the sidebar.
@MainActor
@Suite("Pushed levels and the Garage (Mac)", .serialized, .timeLimit(.minutes(5))) struct Shell2GarageLevelTests {
    struct Found { var frame: CGRect; var rows: Int?; var kind: String }

    /// The scroll views and tables under the sidebar column, with their frame in the window.
    static func lists(_ h: Window2Harness) -> [Found] {
        guard let column = h.splits.first?.arrangedSubviews.first else { return [] }
        var out: [Found] = [], queue: [NSView] = [column]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if view is NSScrollView || view is NSTableView {
                out.append(Found(frame: h.frame(of: view), rows: (view as? NSTableView)?.numberOfRows, kind: String(describing: type(of: view))))
            }
            queue.append(contentsOf: view.subviews)
        }
        return out
    }

    static func describe(_ found: [Found]) -> [String] {
        found.map { "\($0.kind) \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))" + ($0.rows.map { " rows=\($0)" } ?? "") }
    }

    // MARK: Where the Garage lives

    @Test func theGarageOnTheMacIsSettingsTabNotALevel() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "garage"])
        #expect(await h.wait { h.sidebarWidth > 0 })
        #expect(h.navigator.path.isEmpty, "no Garage level in the sidebar")
        #expect(await h.wait { h.settingsOpened == 1 }, "the window asked for the Settings window once")
        #expect(h.app.settingsTab.tab == .garage, "on its Garage tab")
    }

    @Test func theGarageTabListsTheVehicleAndCanAddOne() async throws {
        let container = try AppContainer.live(options: LaunchOptions(inMemoryStore: true, sampleData: true), bundleID: Snapshot.renderBundleID, environment: [:])
        let store = try #require(container.costsStore)
        let vehicles = CostsPreviewData.montana().seed.vehicles
        for (index, garage) in vehicles.enumerated() { store.saveVehicle(garage.vehicle, makeDefault: index == 0, actionName: "Add Vehicle", undoManager: nil) }
        #expect(SettingsView.showsGarage(for: container))
        let pane = GarageTabProbe(container: container)
        #expect(await pane.wait { pane.tableRows >= vehicles.count && pane.listHeight > 100 }, "the tab's list has a height and a row for each vehicle: rows \(pane.tableRows), height \(pane.listHeight)")
        // Add Vehicle: the pane with its Add request open shows the EPA picker as a window sheet (a click in the offscreen list cannot be sent, a request is what it makes).
        let adding = GarageTabProbe(container: container, opening: .add)
        #expect(await adding.wait { adding.window.attachedSheet != nil }, "Add Vehicle opens the EPA picker as a window sheet")
    }
}

/// The Garage tab's pane in a window of the size Settings gives a tab.
@MainActor
private final class GarageTabProbe {
    let window: NSWindow
    let host: NSHostingView<AnyView>
    private final class HiddenWindow: NSWindow {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    init(container: AppContainer, opening: VehicleRequest? = nil) {
        host = NSHostingView(rootView: AnyView(GarageSettingsPane(container: container, opening: opening).frame(width: 560, height: 480)))
        window = HiddenWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.setFrame(NSRect(x: -30_000, y: -30_000, width: 600, height: 520), display: false)
        window.orderBack(nil)
    }

    deinit { MainActor.assumeIsolated { window.orderOut(nil); window.close() } }

    private var views: [NSView] {
        var out: [NSView] = [], queue: [NSView] = [host]
        while !queue.isEmpty { let v = queue.removeFirst(); out.append(v); queue.append(contentsOf: v.subviews) }
        return out
    }
    var tableRows: Int { views.compactMap { $0 as? NSTableView }.map(\.numberOfRows).max() ?? 0 }
    var listHeight: CGFloat {
        views.compactMap { $0 as? NSTableView }.map { table -> CGFloat in
            let shown: NSView = table.enclosingScrollView ?? table
            return host.convert(shown.bounds, from: shown).height
        }.max() ?? 0
    }

    func wait(_ condition: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(8)
        while ContinuousClock.now < end, !condition() {
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }
}
