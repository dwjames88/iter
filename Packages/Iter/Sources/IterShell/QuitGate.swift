import Foundation

/// What a Quit does while the library opens (DESIGN 2.11, R19-12): the store opens off the main thread, so the main thread no longer holds a
/// Quit back, and a process ended in the middle of an open (the backup, the upgrade) is what the launch gate must not allow. The Mac's application
/// delegate asks `shouldTerminate`: now once the open has ended, and "later" until it ends, success or failure, with the reply sent exactly once.
/// No timeout: a timed kill is the thing being prevented.
@MainActor
public final class QuitGate {
    public enum Answer: Equatable, Sendable { case now, later }

    private let isSettled: @MainActor () -> Bool
    private let whenSettled: @MainActor (@escaping @MainActor () -> Void) -> Void
    private var replyScheduled = false

    public init<Ready>(_ gate: LaunchGate<Ready>) {
        isSettled = { gate.isSettled }
        whenSettled = { block in
            Task { @MainActor in
                await gate.settled()
                block()
            }
        }
    }

    /// - Parameter reply: sends the application's answer once the open has ended (`NSApp.reply(toApplicationShouldTerminate: true)`). It is
    ///   called at most once, however many times Quit is asked while the open runs, and never when the answer is `.now`.
    public func shouldTerminate(reply: @escaping @MainActor () -> Void) -> Answer {
        guard !isSettled() else { return .now }
        if !replyScheduled {
            replyScheduled = true
            whenSettled(reply)
        }
        return .later
    }
}
