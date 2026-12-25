import MapKit
import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterScreens
import IterShell
@testable import Iter

/// The road-trip views' hosts on the iPhone (items 2 to 6): Settings' Garage section, and the trip's Summary, vehicle chooser and the Garage as levels of the
/// sheet's stack. A hosted iOS test runs in the xctest process with the app's code loaded, not inside the app; a view is read through UIKit (the list's
/// sections, a scroll view and its content), not through an accessibility tree. How a row looks and what a tap does are the hand-checks listed in the report.
@MainActor
@Suite("Road-trip hosts (iPhone)", .serialized, .timeLimit(.minutes(4))) struct Shell2RoadTripHostTests {
    static func sampleShell() throws -> IOSShell { IOSShell(container: try AppContainer.test(seed: true)) }

    static func liveShell() throws -> IOSShell {
        IOSShell(container: try AppContainer.live(options: LaunchOptions(arguments: ["-IterInMemoryStore", "YES"]), bundleID: "com.dwjames.iter.render", environment: [:]))
    }

    @MainActor final class Settings {
        let window: UIWindow
        init(_ shell: IOSShell) {
            let host = UIHostingController(rootView: NavigationStack { SettingsRoot(model: shell.settings, shell: shell) })
            window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
            window.rootViewController = host
            window.isHidden = false
        }
        deinit { MainActor.assumeIsolated { window.isHidden = true } }

        func descendants<V: UIView>(_ type: V.Type) -> [V] {
            func collect(_ view: UIView) -> [V] { ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap(collect) }
            return collect(window)
        }

        /// The sections of Settings' list once it has laid out.
        func sections() async -> Int? {
            for _ in 0..<1_500 {
                window.layoutIfNeeded()
                if let list = descendants(UICollectionView.self).first, list.numberOfSections > 0 { return list.numberOfSections }
                try? await Task.sleep(for: .milliseconds(10))
            }
            return nil
        }
    }

    // MARK: Settings ▸ Garage

    @Test func theGarageSectionIsOnlyInASettingsWhoseContainerHasAStore() async throws {
        let withStore = try #require(await Settings(try Self.sampleShell()).sections())
        let live = try Self.liveShell()
        #expect(live.container.costsStore is LibraryCostsStore, "a live container has the saved store, and so the Garage's sections")
        let without = try #require(await Settings(IOSShell(container: live.container.replacingCostsStore(with: nil))).sections())
        #expect(withStore > without, "a store adds the Garage's section(s) to the list; a container with none shows none")
    }

    // MARK: Levels of the sheet's stack

    private static func drawsInTheSheet(_ panel: String, minHeight: CGFloat) async throws {
        let h = try Shell2Harness<SheetPanel>(["-IterPanel", panel])
        let store = try #require(h.shell.models.container.costsStore)
        for (index, garage) in CostsPreviewData.montana().seed.vehicles.enumerated() {
            store.saveVehicle(garage.vehicle, makeDefault: index == 0, actionName: "Add Vehicle", undoManager: nil)   // so the chooser and the Garage have rows
        }
        if panel == "summary", let trip = h.navigator.split.trip { h.shell.models.showsCosts(for: trip) }
        #expect(await h.wait { h.shell.isContentReady || panel == "summary" }, "\(panel): ready")
        let drawn = await h.wait { h.descendants(UIScrollView.self).contains { $0.contentSize.height > minHeight && $0.bounds.height > 100 } }
        let found = h.descendants(UIScrollView.self).map { "\(Int($0.bounds.width))x\(Int($0.bounds.height)) content \(Int($0.contentSize.height))" }
        print("probe[\(panel)] scroll views: \(found)")
        #expect(drawn, "\(panel): a scroll view with something in it: \(found)")
        #expect(h.navigator.canGoBack, "\(panel): Back has somewhere to go")
    }

    @Test func summaryIsDrawnInTheSheet() async throws { try await Self.drawsInTheSheet("summary", minHeight: 500) }

    @Test func theChooserIsDrawnInTheSheet() async throws { try await Self.drawsInTheSheet("vehicle", minHeight: 100) }

    @Test func theGarageIsDrawnInTheSheet() async throws { try await Self.drawsInTheSheet("garage", minHeight: 100) }

    /// Summary drawn tall, in both appearances, through the system's own renderer on this simulator: written to `<repo>/build/j2/` (untracked) so a person can open
    /// it. The expectation is only that it is not blank; what the "By Leg" disclosure looks like is read from the picture (hand-check HC-4C-DISC).
    @Test func summaryIsRenderedWholeInLightAndDark() async throws {
        let h = try Shell2Harness<SheetPanel>(["-IterPanel", "summary"])
        let store = try #require(h.shell.models.container.costsStore)
        for (index, garage) in CostsPreviewData.montana().seed.vehicles.enumerated() {
            store.saveVehicle(garage.vehicle, makeDefault: index == 0, actionName: "Add Vehicle", undoManager: nil)
        }
        let trip = try #require(h.navigator.split.trip)
        h.shell.models.showsCosts(for: trip)
        h.shell.models.keepBuildOpenForSummary(trip: trip)   // what Summary's level does when it appears
        #expect(await h.wait(20) { h.shell.isContentReady }, "Summary is ready: its figures and the trip's drives are in")
        let level = IterScreens.PanelRoot(models: h.shell.models, level: .tripSummary(trip), showsSearchRow: false, showsBars: false)
        let root = ProcessInfo.processInfo.environment["ITER_REPO_ROOT"].map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appendingPathComponent("build/j2", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for appearance in SettingsHarnessAppearance.allCases {
            let image = try await SettingsHarness.image(level, appearance: appearance, size: CGSize(width: 402, height: 3600))
            #expect(!SettingsHarness.isBlank(image))
            let data = try #require(UIImage(cgImage: image).pngData())
            try data.write(to: folder.appendingPathComponent("summary-whole-\(appearance.rawValue).png"))
        }
    }
}
