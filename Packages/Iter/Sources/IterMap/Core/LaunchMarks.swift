import Foundation
import QuartzCore
import Darwin

/// `-IterMapLaunchTrace YES` (a launch switch the rig passes, read once): the map's own moments of the launch, as lines in the format the rig's launch
/// timer prints (`Rig/Shared/LaunchTimer.swift`: `iter-launch: <name> ms=<since the kernel started the process> t=<unix seconds> <detail>`), so
/// `scripts/test-input-launch-ios.sh`'s tools read them with the rig's own: when the host view got its window (`map-host-attached`), when the
/// `MKMapView` was made and how long that took (`map-view-created`), and when MapKit said it had loaded and drawn its tiles (`map-loaded`,
/// `map-rendered`). Off, it costs a boolean test.
enum LaunchMarks {
    static let isOn = UserDefaults.standard.bool(forKey: "IterMapLaunchTrace")

    /// When this process was started by the kernel, in Unix seconds (dyld and everything before `main` included).
    private static let processStart: Double = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0 else { return Date().timeIntervalSince1970 }
        let t = info.kp_proc.p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000
    }()

    static func mark(_ name: String, _ detail: @autoclosure () -> String = "") {
        guard isOn else { return }
        let now = Date().timeIntervalSince1970
        let text = detail()
        print("iter-launch: \(name) ms=\(String(format: "%.0f", (now - processStart) * 1000)) t=\(String(format: "%.3f", now))" + (text.isEmpty ? "" : " " + text))
        fflush(stdout)
    }
}
