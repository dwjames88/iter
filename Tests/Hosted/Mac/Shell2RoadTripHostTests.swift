import AppKit
import MapKit
import SwiftUI
import Testing
import IterFeatures
import IterModel
import IterShell
@testable import Iter

/// The road-trip views' hosts on the Mac (items 2 to 6): Settings' Garage pane, and the trip's Summary and vehicle chooser, which the Mac has no pages for any more (Summary is the overview's, the vehicle row a pop-up): the launch states that
/// ask for them show the overview.
/// An offscreen window builds no accessibility tree and SwiftUI draws its text itself, so what a test reads is AppKit's: the table of a list, the scroll view
/// of a level and its document, the sheets attached to a window, the one map. How a row looks and what a click does are the hand-checks listed in the report.
@MainActor
@Suite("Road-trip hosts (Mac)", .serialized, .timeLimit(.minutes(4))) struct Shell2RoadTripHostTests {
    private final class HiddenWindow: NSWindow {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    /// A SwiftUI view in a window far outside every display, never key.
    @MainActor private final class Hosted {
        let window: NSWindow
        init<V: View>(_ view: V, size: CGSize = CGSize(width: 600, height: 480)) {
            window = HiddenWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: view)
            window.setFrame(NSRect(x: -30_000, y: -30_000, width: size.width, height: size.height), display: false)
            window.orderBack(nil)
        }
        deinit { MainActor.assumeIsolated { window.orderOut(nil); window.close() } }

        func views<V: NSView>(_ type: V.Type) -> [V] {
            var out: [V] = [], queue: [NSView] = [window.contentView!.superview ?? window.contentView!]
            while !queue.isEmpty {
                let view = queue.removeFirst()
                if let match = view as? V { out.append(match) }
                queue += view.subviews
            }
            return out
        }

        func wait(_ budget: Int = 1_500, until condition: @MainActor () -> Bool) async -> Bool {
            for _ in 0..<budget {
                if condition() { return true }
                window.contentView?.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(10))
            }
            return condition()
        }
    }

    static func sampleContainer() throws -> AppContainer {
        try AppContainer.live(options: LaunchOptions(inMemoryStore: true, sampleData: true), bundleID: Snapshot.renderBundleID, environment: [:])
    }

    static func liveContainer() throws -> AppContainer {
        try AppContainer.live(options: LaunchOptions(inMemoryStore: true), bundleID: Snapshot.renderBundleID, environment: [:])
    }

    // MARK: Settings ▸ Garage

    @Test func theGaragePaneListsTheStoresVehicles() async throws {
        let container = try Self.sampleContainer()
        let store = try #require(container.costsStore)
        let vehicles = CostsPreviewData.montana().seed.vehicles
        for (index, garage) in vehicles.enumerated() { store.saveVehicle(garage.vehicle, makeDefault: index == 0, actionName: "Add Vehicle", undoManager: nil) }
        let pane = Hosted(GarageSettingsPane(container: container))
        #expect(await pane.wait { pane.views(NSTableView.self).contains { $0.numberOfRows >= vehicles.count } }, "one row for each vehicle in the one store")
    }

    @Test func theGaragePaneOpensOneSheetForOneVehicleHoweverOftenItIsAsked() async throws {
        let container = try Self.sampleContainer()
        let store = try #require(container.costsStore)
        let vehicle = try #require(CostsPreviewData.montana().seed.vehicles.first).vehicle
        store.saveVehicle(vehicle, makeDefault: true, actionName: "Add Vehicle", undoManager: nil)
        let pane = Hosted(GarageSettingsPane(container: container, opening: .edit(vehicle.id)))
        #expect(await pane.wait { pane.window.attachedSheet != nil }, "the vehicle's form is a window sheet")
        #expect(pane.window.sheets.count == 1, "one sheet")
    }

    @Test func theGaragePaneIsForEveryContainerAndNotForOneWithNoStore() throws {
        #expect(SettingsView.showsGarage(for: try Self.sampleContainer()), "a sample in-memory container has the one store")
        #expect(SettingsView.showsGarage(for: try Self.liveContainer()), "a live container has the saved store: the Garage pane shows")
        #expect(!SettingsView.showsGarage(for: try Self.liveContainer().replacingCostsStore(with: nil)), "a container with no store has no Garage pane")
    }

    // MARK: Levels of the trip's content column

    /// What the content column draws: the scroll views between the sidebar and the map, each with the height of its frame and of what it scrolls. Printed on a failure.
    private static func contentScrollViews(_ h: Window2Harness) -> [(frame: CGRect, document: CGFloat)] {
        let right = h.detailFrame.minX, left = h.sidebarWidth + 100
        return h.views.compactMap { view -> (CGRect, CGFloat)? in
            guard let scroll = view as? NSScrollView, let doc = scroll.documentView else { return nil }
            let frame = h.frame(of: scroll)
            return frame.maxX > left && frame.maxX <= right + 1 ? (frame, doc.frame.height) : nil
        }
    }

    private static func drawsInTheContentColumn(_ panel: String) async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", panel])
        let trip = try #require(h.navigator.split.trip)
        let store = try #require(h.shell.models.container.costsStore)
        for (index, garage) in CostsPreviewData.montana().seed.vehicles.enumerated() {
            store.saveVehicle(garage.vehicle, makeDefault: index == 0, actionName: "Add Vehicle", undoManager: nil)   // so the chooser has rows and Summary a vehicle
        }
        #expect(h.shell.models.costsModel(for: trip) != nil, "\(panel): the trip has its cost model")
        #expect(await h.wait { h.contentWidth > 0 }, "\(panel): the content column opened")
        let drawn = await h.wait { contentScrollViews(h).contains { $0.frame.height > 100 && $0.document > 100 } }
        let found = contentScrollViews(h).map { "\(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height)) document \(Int($0.document))" }
        print("probe[\(panel)] content column scroll views: \(found)")
        #expect(drawn, "\(panel): the content column draws a scroll view with something in it: \(found)")
        #expect(h.views.compactMap { $0 as? MKMapView }.count == 1, "\(panel): one map stays")
        #expect(h.navigator.split.inspector.isEmpty && h.navigator.split.trip == trip, "\(panel): the overview, nothing over it: \(h.navigator.split.inspector)")
        #expect(h.shell.tripPage == .overview)
        if panel == "vehicle" { #expect(await h.wait { !h.shell.column.wantsVehicle }, "the overview took the request for the Vehicle row's pop-up") }
    }

    @Test func summaryIsTheOverviewDrawnInTheContentColumnWithTheOneMap() async throws { try await Self.drawsInTheContentColumn("summary") }

    @Test func theChooserIsTheOverviewWithItsPopupDrawnInTheContentColumnWithTheOneMap() async throws { try await Self.drawsInTheContentColumn("vehicle") }

    @Test func theChooserOnTheMacAsksForTheVehicleSheetNotAPush() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "trip"])
        #expect(!h.shell.models.pushesGaragePages, "the Mac's Add Vehicle asks for the sheet, not a push")
        let trip = try #require(h.navigator.split.trip)
        h.navigator.openVehicleSheet(editing: nil, chooseFor: trip)
        #expect(await h.wait { h.window.attachedSheet != nil }, "Add Vehicle is a window sheet over the main window")
        h.shell.closePanelSheet()
        #expect(await h.wait { h.window.attachedSheet == nil })
    }

    @Test func tripSettingsIsAWindowSheetThatClosesWhenItsTripIsDeletedElsewhere() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        h.navigator.openTripSettings(trip: trip)
        #expect(await h.wait { h.window.attachedSheet != nil }, "Trip Settings is a window sheet")
        h.shell.models.library.deleteTrip(trip)   // deleted from another window while the sheet is up
        #expect(await h.wait { h.window.attachedSheet == nil }, "it closes, without asking")
        #expect(await h.wait { h.navigator.panelSheet == nil }, "and nothing is left asked for")
    }
}
