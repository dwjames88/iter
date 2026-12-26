import AppKit
import SwiftUI
import IterShell

@main
struct IterApp: App {
    /// The process's launch (DESIGN 2.11, R19-12): the library opens off the main thread, behind the Opening page after 0.5 s.
    @State private var launch = MacLaunch.gate
    @NSApplicationDelegateAdaptor(IterAppDelegate.self) private var delegate

    init() {
        #if DEBUG || ITER_RIG
        MacRig.appStarting()   // render and timing rig (Rig/): launch timer, render-copy window placement
        #endif
        // Hosted tests (xcodebuild test, scripts/test-mac.sh): never show, activate or take focus. Hook for the test host
        // only; keep it first.
        if IterApp.isUnderTest { NSApplication.shared.setActivationPolicy(.prohibited) }
        // Starts the open and returns: the store opens on a background thread. The smoke watchdog and the updater start with the shell.
        MacLaunch.begin(whenReady: { shell in
            SmokeRun.watchdog(shell)
            shell.updates.start()
        })
    }

    static var isUnderTest: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    /// The shell, once the library is open; nil while it opens and when it would not (no command that needs the store is live then).
    private var shell: AppShell? { launch.ready }

    /// The redesign's window is the default (`LaunchOptions.shell`); `-IterShell old` shows the old window.
    @ViewBuilder private func mainWindow(_ shell: AppShell) -> some View {
        if shell.container.options.shell == .new { MainWindow2(app: shell) } else { MainWindow(shell: shell) }
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            LaunchRoot(gate: launch) { shell in
                #if DEBUG || ITER_RIG
                if MapProbe.isRequested { MapProbeWindow(shell: shell) } else { mainWindow(shell) }   // -IterMapProbe (Rig/)
                #else
                mainWindow(shell)
                #endif
            }
        }
        .defaultSize(width: 1280, height: 820)
        // Under the test runner the host app opens no window, so tests never take over the screen.
        .defaultLaunchBehavior(IterApp.isUnderTest ? .suppressed : .automatic)
        .commands {
            ShellCommands(shell: shell)
            UpdateCommands()
            #if DEBUG
            DebugCommands(shell: shell)
            #endif
        }

        Settings {
            LaunchRoot(gate: launch, width: 520) { shell in SettingsView(shell: shell) }
        }
    }
}

/// Quit while the library opens waits for the open to end (DESIGN 2.11, R19-12): the store opens off the main thread, so the main thread no
/// longer holds a Quit back, and a process ended in the middle of the backup or the upgrade is what the launch gate must not allow. No timeout.
@MainActor
final class IterAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        switch MacLaunch.quitGate.shouldTerminate(reply: { NSApp.reply(toApplicationShouldTerminate: true) }) {
        case .now: .terminateNow
        case .later: .terminateLater
        }
    }
}

/// What a window shows for each phase of the launch: the ground, the Opening page, the shell, or the store failure view for any
/// error. Nothing that needs the library exists in any phase but `ready`.
struct LaunchRoot<Content: View>: View {
    let gate: LaunchGate<AppShell>
    var width: CGFloat?
    @ViewBuilder let content: (AppShell) -> Content

    init(gate: LaunchGate<AppShell>, width: CGFloat? = nil, @ViewBuilder content: @escaping (AppShell) -> Content) {
        self.gate = gate
        self.width = width
        self.content = content
    }

    var body: some View {
        switch gate.phase {
        case .starting: LaunchGround()
        case .opening: LaunchStatePage().frame(width: width)
        case .updating: LaunchStatePage.updating().frame(width: width)
        case .ready(let shell): content(shell)
        case .failed(let error): StoreFailureView(failure: StoreFailure(error: error)).frame(width: width)
        }
    }
}
