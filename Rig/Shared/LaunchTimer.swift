#if DEBUG || ITER_RIG
import Foundation
import OSLog
import QuartzCore
import Darwin

/// The launch timer (the render and timing rig; see docs/redesign/RIG.md). Compiled into Debug builds and into builds made
/// with `ITER_RIG_FLAGS=ITER_RIG` (scripts/render.sh does that, Release included). A Release build of the real app has none of it.
///
/// Three moments, each one log line on stdout and in the unified log (the last two also a signpost):
///
///     iter-launch: window-appeared ms=<since process start> t=<unix seconds>
///     iter-launch: first-frame ms=<since process start> t=<unix seconds>
///     iter-launch: content-ready ms=<since process start> t=<unix seconds> <detail>
///
/// - **window-appeared**: the first window's content `onAppear` ran. This is what the older `-IterSmokeQuitAfter` ready line
///   waits for (it adds up to 100 ms of polling), so it is the number to compare with the audit's.
/// - **first-frame**: the first Core Animation commit that completes after the first window's content appeared (its `onAppear`).
///   The frame has been handed to the render server; the display may not have shown it yet.
/// - **content-ready**: what `-IterSmokeQuitAfter` calls ready (the window has appeared; for a seeded trip opened with
///   `-IterSection trip`, its Build rows are loaded), found by polling every 10 ms instead of the smoke run's 100 ms.
///
/// `ms` counts from the kernel's start time for this process (`p_starttime`), so it includes dyld, static initialisers and
/// everything before `main`. `t` lets a script that noted its own clock before `open` work out the time from `open` too.
/// Signposts: subsystem `com.dwjames.iter`, category `launch`, an interval "launch" (process code start to content-ready) with
/// events "first frame drawn" and "content ready". View them with `log stream --signpost` or the Points of Interest-style
/// instruments template "os_signpost".
@MainActor
enum LaunchTimer {
    private static let logger = Logger(subsystem: "com.dwjames.iter", category: "launch")
    private static let signposter = OSSignposter(subsystem: "com.dwjames.iter", category: "launch")
    private static var interval: OSSignpostIntervalState?
    private static var firstFrameEmitted = false
    private static var appearedEmitted = false
    private static var readyEmitted = false
    private static var pendingReady: String?

    /// When this process was started by the kernel, in Unix seconds.
    static let processStart: Double = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0 else { return Date().timeIntervalSince1970 }
        let t = info.kp_proc.p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000
    }()

    /// Opens the "launch" signpost interval. Call first thing in the app's init (idempotent).
    static func begin() {
        guard interval == nil else { return }
        interval = signposter.beginInterval("launch", id: signposter.makeSignpostID())
    }

    /// The first window's content appeared (its `onAppear`): the next completed commit is the first frame. Core Animation commits
    /// from a run-loop observer that runs when the loop is about to wait (order 2,000,000); an observer ordered after it that
    /// fires once, on the first such turn after the appearance, runs just after that commit.
    static func contentAppeared() {
        guard !firstFrameEmitted, !appearedEmitted else { return }
        appearedEmitted = true
        line("window-appeared", detail: "")
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, 3_000_000) { _, _ in
            MainActor.assumeIsolated { LaunchTimer.firstFrame() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private static func firstFrame() {
        guard !firstFrameEmitted else { return }
        firstFrameEmitted = true
        signposter.emitEvent("first frame drawn")
        line("first-frame", detail: "")
        if let pending = pendingReady { pendingReady = nil; contentReady(detail: pending) }
    }

    /// The screens' content is loaded. `detail` is a few `key=value` words (route, counts). Content cannot be ready before the
    /// first frame: if it is found ready earlier, the line waits for the first frame.
    static func contentReady(detail: String) {
        guard !readyEmitted else { return }
        guard firstFrameEmitted else { pendingReady = detail; return }
        readyEmitted = true
        signposter.emitEvent("content ready")
        if let interval { signposter.endInterval("launch", interval) }
        line("content-ready", detail: detail)
    }

    private static func line(_ name: String, detail: String) {
        let now = Date().timeIntervalSince1970
        let text = "iter-launch: \(name) ms=\(String(format: "%.0f", (now - processStart) * 1000)) t=\(String(format: "%.3f", now))"
            + (detail.isEmpty ? "" : " " + detail)
        print(text)
        fflush(stdout)
        logger.notice("\(text, privacy: .public)")
    }
}
#endif
