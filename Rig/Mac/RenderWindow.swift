#if DEBUG || ITER_RIG
import AppKit
import Foundation
import ObjectiveC

/// The render copy's window, placed where `scripts/shot-mac.sh` can capture it and the owner never sees it.
/// Compiled into Debug and `ITER_RIG` builds, and active ONLY when the bundle id is `com.dwjames.iter.render`.
///
/// | Switch | Effect |
/// |---|---|
/// | `-IterRenderWindow behind` | Every titled window the app creates is born at a window level BELOW the desktop picture (`CGWindowLevelForKey(.minimumWindow)`: `NSWindow`'s designated initialisers are wrapped to set it, so no frame is ever drawn at the normal level), on every Space, at a fixed size near the main display's top left. The activation policy becomes `.accessory`: no Dock icon, never frontmost, never key. The window server still composites the window (Liquid Glass, map tiles and annotations draw) but the wallpaper covers it, so nothing appears on the desktop. |
/// | `-IterWindowSize WxH` | Content size in points for `behind` (default 1280x820) |
/// | `-IterAppearance light\|dark` | Forces the app's appearance, whatever the system's |
///
/// It prints one line when the window is placed, which the script reads to find the window:
/// `iter-rig: window id=<CGWindowID> pid=<pid> level=<n> frame=<x,y,w,h>`.
/// A sheet is never placed or resized (see `isAppWindow`), so with a sheet open the app has printed exactly one such line: the main window's.
///
/// Launch it with `open -g -n` and NOT hidden (`-j`): MapKit never loads its tiles in a map view that was created while the
/// app was hidden (measured: an unhide afterwards, a re-order or a resize does not recover it). Menus, popovers and open
/// panels are separate borderless windows that this does not move; none of the launch switches opens one.
@MainActor
enum RenderWindow {
    static let renderBundleID = "com.dwjames.iter.render"

    private static var placed: Set<Int> = []

    static func installIfRequested(arguments: [String] = ProcessInfo.processInfo.arguments,
                                   bundleID: String? = Bundle.main.bundleIdentifier) {
        guard bundleID == renderBundleID else { return }
        func value(_ key: String) -> String? {
            guard let i = arguments.firstIndex(of: key), i + 1 < arguments.count else { return nil }
            return arguments[i + 1].lowercased()
        }
        switch value("-IterAppearance") {
        case "dark": NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApplication.shared.appearance = NSAppearance(named: .aqua)
        default: break
        }
        guard value("-IterRenderWindow") == "behind" else { return }
        let size = value("-IterWindowSize").flatMap(parseSize) ?? NSSize(width: 1280, height: 820)
        NSApplication.shared.setActivationPolicy(.accessory)
        wrapWindowInitialisers()
        reportLowWindowsVisible()
        Task { @MainActor in
            // Windows come and go while the scene starts: place each one the moment it exists, for the first 30 seconds.
            for _ in 0..<1500 {
                for window in NSApplication.shared.windows where !placed.contains(window.windowNumber) && isAppWindow(window) {
                    place(window, size: size)
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    /// The level every titled window is born with. Set by the wrapped initialisers below, before anything can order it in.
    nonisolated static let lowLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.minimumWindow)))

    /// Wraps `-[NSWindow initWithContentRect:styleMask:backing:defer:]` and its `screen:` variant so a titled, non-panel window
    /// gets the low level straight after it is made. Subclasses (SwiftUI's window class) reach it through `super`.
    private static func wrapWindowInitialisers() {
        guard !wrapped else { return }
        wrapped = true
        typealias Init4 = @convention(c) (AnyObject, Selector, NSRect, NSWindow.StyleMask, NSWindow.BackingStoreType, Bool) -> AnyObject?
        typealias Init5 = @convention(c) (AnyObject, Selector, NSRect, NSWindow.StyleMask, NSWindow.BackingStoreType, Bool, NSScreen?) -> AnyObject?
        let sel4 = NSSelectorFromString("initWithContentRect:styleMask:backing:defer:")
        if let method = class_getInstanceMethod(NSWindow.self, sel4) {
            let original = unsafeBitCast(method_getImplementation(method), to: Init4.self)
            let block: @convention(block) (AnyObject, NSRect, NSWindow.StyleMask, NSWindow.BackingStoreType, Bool) -> AnyObject? = { me, rect, style, backing, flag in
                let made = original(me, sel4, rect, style, backing, flag)
                if let window = made as? NSWindow, style.contains(.titled), !(window is NSPanel) { window.level = lowLevel }
                return made
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
        let sel5 = NSSelectorFromString("initWithContentRect:styleMask:backing:defer:screen:")
        if let method = class_getInstanceMethod(NSWindow.self, sel5) {
            let original = unsafeBitCast(method_getImplementation(method), to: Init5.self)
            let block: @convention(block) (AnyObject, NSRect, NSWindow.StyleMask, NSWindow.BackingStoreType, Bool, NSScreen?) -> AnyObject? = { me, rect, style, backing, flag, screen in
                let made = original(me, sel5, rect, style, backing, flag, screen)
                if let window = made as? NSWindow, style.contains(.titled), !(window is NSPanel) { window.level = lowLevel }
                return made
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
    }

    private static var wrapped = false
    private static var reportsVisible = false

    /// A window below the desktop picture is covered by the wallpaper, so the window server calls it occluded, and MapKit stops
    /// drawing new tiles in an occluded window (measured: a never-seen region stays grey for 40 s; tiles are fetched and cached
    /// but never drawn, and appear only in the next launch). So `-[NSWindow occlusionState]` is made to answer `.visible` for
    /// the windows at the low level, which is the state they would have if the wallpaper were not there.
    private static func reportLowWindowsVisible() {
        guard !reportsVisible else { return }
        reportsVisible = true
        let sel = NSSelectorFromString("occlusionState")
        guard let method = class_getInstanceMethod(NSWindow.self, sel) else { return }
        typealias Getter = @convention(c) (AnyObject, Selector) -> UInt
        let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        let block: @convention(block) (AnyObject) -> UInt = { me in
            if let window = me as? NSWindow, window.level == lowLevel { return NSWindow.OcclusionState.visible.rawValue }
            return original(me, sel)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    /// A window the rig places and sizes: a titled, non-panel window that is not a sheet. A sheet (and any document-modal window) is the SYSTEM's to
    /// place over its parent and to size from its content; the rig sizing it to the window's size and origin drew every sheet window-sized with its
    /// content at the trailing edge, so no `shot-mac.sh` picture of a Mac sheet showed what a visible window shows. One placement per app window.
    private static func isAppWindow(_ window: NSWindow) -> Bool {
        window.styleMask.contains(.titled) && !(window is NSPanel) && window.contentView != nil
            && !(window.isSheet || window.sheetParent != nil || window.styleMask.contains(.docModalWindow))
    }

    private static func place(_ window: NSWindow, size: NSSize) {
        placed.insert(window.windowNumber)
        window.level = lowLevel
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.isRestorable = false
        window.setContentSize(size)
        let screen = NSScreen.main ?? NSScreen.screens[0]
        window.setFrameOrigin(NSPoint(x: screen.frame.minX + 40, y: screen.frame.maxY - window.frame.height - 60))
        window.orderFrontRegardless()   // no activation: orderFrontRegardless never makes the app active or the window key
        let f = window.frame
        print("iter-rig: window id=\(window.windowNumber) pid=\(ProcessInfo.processInfo.processIdentifier) level=\(window.level.rawValue) frame=\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height)) scale=\(window.backingScaleFactor) screen=\(window.screen?.localizedName ?? "none") key=\(window.isKeyWindow) active=\(NSApplication.shared.isActive)")
        fflush(stdout)
    }

    private static func parseSize(_ text: String) -> NSSize? {
        let parts = text.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2, parts[0] >= 400, parts[1] >= 300, parts[0] <= 4000, parts[1] <= 3000 else { return nil }
        return NSSize(width: parts[0], height: parts[1])
    }
}
#endif
