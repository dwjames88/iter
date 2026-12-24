import AppKit
import SwiftUI
import Testing
import IterFeatures
import IterShell
@testable import Iter

/// The Settings window's Garage tab drawn, for a person to open (ITEM 3: the Garage is the Settings window's tab on the Mac). The window server's window cannot be captured without
/// opening the Settings window, which brings the app forward, so this draws the real tab content, the real `SettingsView` and its `GarageSettingsPane`, in an offscreen
/// AppKit window and writes what AppKit draws to `build/c5/` (untracked). The expectations are about what is on screen, as AppKit reads it: a table with a row for the vehicle.
@MainActor
@Suite("Settings ▸ Garage picture (Mac)", .serialized, .timeLimit(.minutes(4))) struct Shell2SettingsPictureTests {
    private final class HiddenWindow: NSWindow {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    static func folder() throws -> URL {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appendingPathComponent("build/c5", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func draw(_ view: AnyView, size: CGSize, name: String, ready: @MainActor (NSView) -> Bool) async throws -> Bool {
        let host = NSHostingView(rootView: view)
        let window = HiddenWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.setFrame(NSRect(x: -30_000, y: -30_000, width: size.width, height: size.height), display: false)
        window.orderBack(nil)
        defer { window.orderOut(nil); window.close() }
        var turns = 0
        while turns < 400, !ready(host) { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(20)); turns += 1 }
        for _ in 0..<25 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(20)) }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        try png.write(to: try folder().appendingPathComponent(name))
        return ready(host)
    }

    static func tables(_ root: NSView) -> [NSTableView] {
        var out: [NSTableView] = [], queue: [NSView] = [root]
        while !queue.isEmpty { let v = queue.removeFirst(); if let t = v as? NSTableView { out.append(t) }; queue.append(contentsOf: v.subviews) }
        return out
    }

    @Test func theGarageTabDrawsTheMontanaVehicle() async throws {
        let (app, shell) = try Window2Harness.make([])
        let store = try #require(shell.models.container.costsStore)
        let vehicles = CostsPreviewData.montana().seed.vehicles
        for (index, garage) in vehicles.enumerated() { store.saveVehicle(garage.vehicle, makeDefault: index == 0, actionName: "Add Vehicle", undoManager: nil) }
        app.settingsTab.tab = .garage
        let drawn = try await Self.draw(AnyView(GarageSettingsPane(container: app.container).frame(width: 560, height: 480)), size: CGSize(width: 600, height: 520),
                                        name: "settings-garage-tab.png") { host in Self.tables(host).contains { $0.numberOfRows >= vehicles.count } }
        #expect(drawn, "the tab's table has a row for each of the Montana seed's vehicles")
    }
}
