import Foundation
import Observation

/// Where the app's launch is while the library opens (DESIGN 2.11, R19-12): the one state machine both platforms' hosts share, so the
/// window never freezes on the open and never shows an empty library in its place.
///
/// - `starting`: the open began less than the delay ago. The window shows its ground and nothing else, so an ordinary launch never
///   flashes the Opening page.
/// - `opening`: the open has taken longer than the delay. The window shows "Opening Your Library" (`LaunchStatePage`).
/// - `ready`: the open produced the shell. The only state in which a map, a library view or a command that needs the store exists.
/// - `failed`: the open threw. The host shows its store failure view for any error, never the empty library.
///
/// The gate holds no store. `open` is the host's: it runs the disk half of the open off the main thread (`AppContainer.openLive`) and
/// makes the shell on the main actor, so while it is suspended the main actor is free and a held or slow open never blocks the window.
/// "Updating Your Library" is a follow-on: it needs the opener's older-library signal (`// FOLLOW-ON` in `Phase`).
@MainActor @Observable
public final class LaunchGate<Ready> {
    public enum Phase {
        case starting
        case opening
        // FOLLOW-ON: Updating state, needs StoreOpener's older-library signal (R19-12): a case `updating` here, set from that signal
        // with no delay, shown with "Updating Your Library" and the backup sentence.
        case ready(Ready)
        case failed(any Error)
    }

    /// Which phase, without its payload (for tests and for views that only branch).
    public enum Kind: Equatable, Sendable { case starting, opening, ready, failed }

    public private(set) var phase: Phase = .starting

    public var kind: Kind {
        switch phase {
        case .starting: .starting
        case .opening: .opening
        case .ready: .ready
        case .failed: .failed
        }
    }

    /// The shell, once the open produced it.
    public var ready: Ready? { if case .ready(let value) = phase { value } else { nil } }

    /// The error the open threw.
    public var failure: (any Error)? { if case .failed(let error) = phase { error } else { nil } }

    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var delayTask: Task<Void, Never>?

    public init() {}

    /// The Opening page's delay: 0.5 s (2.11). The app passes this; a test passes a delay it releases itself.
    public static var liveDelay: @MainActor @Sendable () async -> Void {
        { try? await Task.sleep(for: .milliseconds(500)) }
    }

    /// Begins the open, once: a second call does nothing (the app's `init` can run more than once).
    /// - Parameters:
    ///   - delay: returns when the Opening page should appear. A cancelled delay (the open ended first) never shows it.
    ///   - open: makes the shell or throws. Runs on the main actor and is expected to suspend while the disk work runs elsewhere.
    public func start(after delay: @escaping @MainActor @Sendable () async -> Void,
                      open: @escaping @MainActor () async throws -> Ready) {
        guard openTask == nil else { return }
        delayTask = Task { [weak self] in
            await delay()
            guard !Task.isCancelled else { return }
            self?.delayPassed()
        }
        openTask = Task { [weak self] in
            let outcome: Result<Ready, any Error>
            do { outcome = .success(try await open()) } catch { outcome = .failure(error) }
            self?.opened(outcome)
        }
    }

    /// True once the open has ended, ready or failed.
    public var isSettled: Bool {
        switch phase {
        case .ready, .failed: true
        case .starting, .opening: false
        }
    }

    /// The shell once the open has ended, waiting for the open if it is still running; nil when it failed. What an event that arrives while
    /// the library opens (a notification action, a background refresh) asks for: it is handled once, after the open, never dropped for the wait.
    public func readyWhenSettled() async -> Ready? {
        await settled()
        return ready
    }

    /// Returns when the open has ended (ready or failed). For tests and for a caller that must act on the shell.
    public func settled() async { await openTask?.value }

    private func delayPassed() {
        guard case .starting = phase else { return }   // the open already ended: never the page after the shell or the failure
        phase = .opening
    }

    private func opened(_ outcome: Result<Ready, any Error>) {
        delayTask?.cancel()
        switch outcome {
        case .success(let shell): phase = .ready(shell)
        case .failure(let error): phase = .failed(error)
        }
    }
}
