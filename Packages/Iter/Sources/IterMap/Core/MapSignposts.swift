import Foundation
import OSLog

/// The map's `os.signpost` intervals, named as DESIGN.md section 10 names them (`map.annotations.apply`, `map.pin.render`, and the
/// overlay and camera ones). `IterPerf` (E12, worker N) is the app's own signpost home; this is the same subsystem and category
/// so the two read as one in Instruments, and it keeps IterMap free of a dependency on a file that lands in the same phase.
enum MapSignposts {
    static let signposter = OSSignposter(subsystem: "com.dwjames.iter", category: "perf")

    @discardableResult
    static func measure<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        let id = signposter.makeSignpostID()
        let state = signposter.beginInterval(name, id: id)
        defer { signposter.endInterval(name, state) }
        return try body()
    }
}
