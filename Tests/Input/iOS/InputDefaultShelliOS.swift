import XCTest

/// Flow 9 (26 Dec 2026): which interface does the iPhone app come up in? The operator's word made the NEW interface the default (branch flip-default: `LaunchOptions` reads no `-IterShell` argument as new, `-IterShell old` as old).
/// Nothing proved it on the app's own root (`iOS/Sources/App/IterIOSApp.swift`, `IOSLaunchRoot`); every other flow passes `-IterShell new` itself. These two launch the app the way a person's tap on its icon does,
/// and with the old interface named:
///
///  * `testFlow9a_NoShellArgumentComesUpNew`: the launch carries NO `-IterShell` argument at all (`InputApp.ShellSwitch.omitted`; the guard test `testAnOmittedShellSwitchIsReallyOmittedAndTheOldOneIsNamed`
///    pins that the argument list has none, and the hold's watcher records the running app's own command line). The new interface must be up.
///  * `testFlow9b_ShellOldComesUpOld`: the same launch with `-IterShell old`. The old interface must be up.
///
/// The two markers, and why they cannot both be true. The app's root is one `if`/`else` (`IOSLaunchRoot`): `Shell2Root` when the shell option is new, `IOSRoot` otherwise. They are different view trees.
///  * New only: Home's search field with the prompt "Search or plan a trip" (`PanelChrome`, Packages/Iter/Sources/IterScreens/Panel/Support/PanelChrome.swift) and Home's "More" button. Both belong to the Panel
///    that only `Shell2Root` builds, and the old interface has no view that draws either. The new shell has no tab bar and no `TabView`.
///  * Old only: a tab bar with four buttons "Find", "Trips", "Saved", "Go" (`PhoneSheetContent`'s `TabView`, iOS/Sources/Shell/PhoneShell.swift), which only `IOSRoot` builds.
/// So a screen that shows the Panel's search field AND the four-button tab bar would need both branches of one `if`/`else`. (The system's document picker draws a tab bar of its own, `DOC.browsingModeTabBar`,
/// with other buttons: it is not on Home, and the test looks for the four app tabs by name.)
@MainActor
final class InputDefaultShelliOS: XCTestCase {
    static let bundleID = "com.dwjames.iter.ios"
    private var app: XCUIApplication!
    private var ev: InputEvidence!

    override func setUp() async throws { continueAfterFailure = true }

    private func start(_ flow: String, shell: InputApp.ShellSwitch) throws {
        app = try InputApp.launch(bundleID: Self.bundleID, scenario: .canyon, shell: shell)
        ev = InputEvidence(app: app, flow: flow, attach: { [unowned self] in self.add($0) })
        ev.note("launched \(Self.bundleID) with \(app.launchArguments.joined(separator: " "))")
        ev.note("the argument list carries -IterShell: \(app.launchArguments.contains("-IterShell")); value after it: \(app.launchArguments.firstIndex(of: "-IterShell").map { app.launchArguments[$0 + 1] } ?? "none")")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "the app is in the foreground")
    }

    private static let tabNames = ["Find", "Trips", "Saved", "Go"]

    private struct Roots {
        var searchField: Bool, more: Bool, tabBar: Bool, tabs: [String]
        var expectedTabs = 4
        var new: Bool { searchField && more }
        var old: Bool { tabBar && tabs.count == expectedTabs }
        var summary: String { "search field \"Search or plan a trip\": \(searchField); More button: \(more); tab bar: \(tabBar); tab buttons present: \(tabs.isEmpty ? "none" : tabs.joined(separator: ", "))" }
    }

    private func roots() -> Roots {
        let tabBar = app.tabBars.firstMatch
        return Roots(searchField: app.searchFields["Search or plan a trip"].exists,
                     more: app.buttons.matching(NSPredicate(format: "label == %@", "More")).firstMatch.exists,
                     tabBar: tabBar.exists,
                     tabs: Self.tabNames.filter { tabBar.buttons[$0].exists }, expectedTabs: Self.tabNames.count)
    }

    /// Polls until one of the two interfaces shows its marker (so a wrong one fails at once, not after a timeout), then lets the screen settle for a second and reads both again.
    private func waitForARoot(timeout: TimeInterval = 40) -> Roots {
        let t0 = Date()
        var r = roots()
        while !(r.new || r.old), Date().timeIntervalSince(t0) < timeout {
            Thread.sleep(forTimeInterval: 0.5)
            r = roots()
        }
        let first = r
        Thread.sleep(forTimeInterval: 1.0)
        r = roots()
        ev.note("a root showed after \(String(format: "%.1f", Date().timeIntervalSince(t0) - 1.0)) s: first read [\(first.summary)]; settled read [\(r.summary)]")
        return r
    }

    func testFlow9a_NoShellArgumentComesUpNew() throws {
        try start("flow9a", shell: .omitted)
        XCTAssertFalse(app.launchArguments.contains("-IterShell"), "the launch carries no -IterShell argument")
        let r = waitForARoot()
        ev.shot("root"); ev.controls("root"); ev.hierarchy("root")
        XCTAssertTrue(r.new, "with no -IterShell argument the NEW interface comes up: Home's search field \"Search or plan a trip\" and its More button are on screen (\(r.summary))")
        XCTAssertFalse(r.old, "with no -IterShell argument the OLD interface's tab bar (Find, Trips, Saved, Go) is not on screen (\(r.summary))")
        XCTAssertFalse(r.tabBar, "with no -IterShell argument there is no tab bar at all (\(r.summary))")
        ev.finish()
    }

    func testFlow9b_ShellOldComesUpOld() throws {
        try start("flow9b", shell: .old)
        XCTAssertEqual(app.launchArguments.firstIndex(of: "-IterShell").map { app.launchArguments[$0 + 1] }, "old", "the launch carries -IterShell old")
        let r = waitForARoot()
        ev.shot("root"); ev.controls("root"); ev.hierarchy("root")
        XCTAssertTrue(r.old, "with -IterShell old the OLD interface comes up: a tab bar with Find, Trips, Saved and Go (\(r.summary))")
        XCTAssertFalse(r.new, "with -IterShell old the new interface's Home search field and More button are not on screen (\(r.summary))")
        ev.finish()
    }
}
