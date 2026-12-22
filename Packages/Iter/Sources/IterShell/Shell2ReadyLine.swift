import Foundation

/// The two lines the render copy prints for the scripts (`scripts/shot-mac.sh` waits for the first and refuses it when it says it timed
/// out; `scripts/smoke-mac.sh` reads the second). Pure, so a test reads exactly what is printed.
public enum Shell2ReadyLine {
    /// The detail of `iter-launch: content-ready …`: the panel, the trip and result counts, and ` timeout=1` when the deadline passed with the
    /// content not ready (the scripts then report "not ready" instead of shooting whatever is on screen).
    public static func detail(panel: String, trips: Int, results: Int, timedOut: Bool) -> String {
        "panel=\(panel) trips=\(trips) results=\(results)" + (timedOut ? " timeout=1" : "")
    }

    /// Printed (through `SmokeRun.emit`, the `smoke: …` form) just before a smoke run quits the app by itself, so a script can tell a clean
    /// exit from a crash after `smoke: ready`. An absent line is "not verified".
    public static let cleanExit = "smoke: exit clean"
}
