import Foundation
import SwiftUI
import Testing
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// A host whose height changes the way the iPhone's sheet changes it while a finger drags it: the hosting view keeps its width, its height is set to a new
/// value, and the layout that follows is run to its end before the next step (`layoutBelowIfNeeded` in the sheet's pan handler). Nothing is drawn.
///
/// A layout pass that does not end cannot be interrupted from the thread that runs it, so a step runs under a `LayoutWatchdog`: past its limit the watchdog
/// writes the line `LAYOUT-HANG …` to the log and ends the process. A hang is therefore a failure with a name and a place, not a run that has to be
/// killed from outside.
@MainActor
final class GrowingHost {
    let width: CGFloat
    private(set) var height: CGFloat
    /// Seconds the first layout took (the window being made visible), at the height the host was made with.
    private(set) var firstLayout: TimeInterval = 0
    private let watchdog: LayoutWatchdog

    #if canImport(AppKit)
    private let window: NSWindow
    private let host: NSHostingView<AnyView>
    private static var keepAlive: [(NSWindow, NSView)] = []
    #else
    private let window: UIWindow
    private let controller: UIHostingController<AnyView>
    #endif

    init(_ view: some View, width: CGFloat, height: CGFloat, appearance: SnapshotAppearance = .light, watchdog: LayoutWatchdog) {
        self.width = width
        self.height = height
        self.watchdog = watchdog
        // Making the window visible lays the page out at once: that first pass is under the watchdog too.
        watchdog.begin("the first layout at height \(Int(height)) pt, width \(Int(width)) pt")
        defer { watchdog.end() }
        let started = Date()
        let content = AnyView(view.environment(\.colorScheme, appearance == .dark ? .dark : .light))
        #if canImport(AppKit)
        let app = NSApplication.shared
        if app.activationPolicy() != .prohibited { app.setActivationPolicy(.prohibited) }
        let nsAppearance = NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)!
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.appearance = nsAppearance
        let host = NSHostingView(rootView: content)
        host.appearance = nsAppearance
        window.contentView = host
        Self.keepAlive.append((window, host))
        window.setFrame(NSRect(x: -30_000, y: -30_000, width: width, height: height), display: false)
        window.orderBack(nil)
        self.window = window
        self.host = host
        #else
        let controller = UIHostingController(rootView: content)
        controller.safeAreaRegions = []
        controller.view.backgroundColor = .systemBackground
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: height))
        window.overrideUserInterfaceStyle = appearance == .dark ? .dark : .light
        window.rootViewController = controller
        window.isHidden = false
        self.window = window
        self.controller = controller
        #endif
        firstLayout = Date().timeIntervalSince(started)
    }

    /// Lays the page out at the current height, under the watchdog.
    func layout(_ label: String) {
        watchdog.begin("\(label) at height \(Int(height)) pt, width \(Int(width)) pt")
        defer { watchdog.end() }
        #if canImport(AppKit)
        host.layoutSubtreeIfNeeded()
        window.contentView?.superview?.layoutSubtreeIfNeeded()
        CATransaction.flush()
        #else
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        #endif
    }

    /// Sets the height and lays out, under the watchdog; the time it took, in seconds.
    @discardableResult
    func grow(to newHeight: CGFloat, _ label: String) -> TimeInterval {
        height = newHeight
        #if canImport(AppKit)
        window.setFrame(NSRect(x: -30_000, y: -30_000, width: width, height: newHeight), display: false)
        #else
        window.frame = CGRect(x: 0, y: 0, width: width, height: newHeight)
        #endif
        let start = Date()
        layout(label)
        return Date().timeIntervalSince(start)
    }

    func close() {
        #if canImport(AppKit)
        window.orderOut(nil)
        #else
        window.isHidden = true
        #endif
    }
}

/// Ends the process, naming the step, when a step has not ended within `limit` seconds. It runs on a thread of its own, so it still runs when the main thread
/// is inside a layout pass that never ends.
final class LayoutWatchdog: @unchecked Sendable {
    private let lock = NSLock()
    private var current: (label: String, deadline: Date)?
    private let limit: TimeInterval
    private var thread: Thread?

    init(limit: TimeInterval) {
        self.limit = limit
        let thread = Thread { [weak self] in
            while true {
                Thread.sleep(forTimeInterval: 0.05)
                guard let self else { return }
                self.lock.lock()
                let step = self.current
                self.lock.unlock()
                if let step, Date() > step.deadline {
                    let line = "LAYOUT-HANG: \(step.label): the layout pass did not end within \(self.limit) s; ending the process\n"
                    FileHandle.standardError.write(Data(line.utf8))
                    print(line)
                    fflush(stdout)
                    _exit(70)
                }
            }
        }
        thread.name = "LayoutWatchdog"
        thread.start()
        self.thread = thread
    }

    func begin(_ label: String) {
        lock.lock(); current = (label, Date().addingTimeInterval(limit)); lock.unlock()
    }

    func end() {
        lock.lock(); current = nil; lock.unlock()
    }

    /// Stops the thread's work between tests: the thread ends with the process, and an idle watchdog does nothing.
    deinit { thread?.cancel() }
}
