import Foundation

/// Tells the map's own camera moves (a `CameraCommand` the host ran) from the user's. A command registers itself before it calls
/// MapKit; the first `regionWillChange` after that belongs to it. Anything else, while no tracking mode is on, is the user's
/// gesture. No private API and no gesture recognizers are needed: the host knows what it asked for.
///
/// A command that changes nothing (the map is already there) produces no delegate call, so a registration expires after
/// `lifetime` seconds instead of waiting for one.
struct ProgrammaticMoveTracker: Equatable {
    static let lifetime: TimeInterval = 1.5

    private var pending = 0
    private var expires: TimeInterval = 0
    private(set) var current: Int?

    /// Call just before running a command.
    mutating func began(serial: Int, now: TimeInterval) {
        pending += 1
        expires = now + Self.lifetime
        current = serial
    }

    /// Call from `regionWillChange`. True when this change is a command's.
    mutating func willChange(now: TimeInterval) -> Bool {
        if pending > 0, now <= expires { return true }
        pending = 0
        current = nil
        return false
    }

    /// Call from `regionDidChange`, with whether the matching `willChange` was a command's. Returns the serial it ran.
    mutating func didChange(wasProgrammatic: Bool) -> Int? {
        guard wasProgrammatic else { return nil }
        let serial = current
        if pending > 0 { pending -= 1 }
        if pending == 0 { current = nil }
        return serial
    }
}
