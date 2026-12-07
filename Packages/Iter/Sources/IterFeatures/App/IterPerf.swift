import Foundation
import OSLog
import os

/// The app's performance signposts and log lines (DESIGN.md E12), named as section 10 names them. Every budget there is measured
/// from a signpost here, a line here, or a recording of frames:
///
/// | Budget | From | To |
/// |---|---|---|
/// | P3 launch | process start | `launch.ready` |
/// | P4 typing | `search.key` | `search.local.shown` (50 ms); `search.completer.callback` to `search.completions.shown` (100 ms) |
/// | P5 selecting | `select.begin` | `card.header.shown` (100 ms) |
/// | P8 pins handed to the map | interval `map.annotations.apply` | (150 ms) |
/// | P9 a new pin bitmap | interval `map.pin.render` | (2 ms on average) |
/// | P10 changing the trip day | interval `trip.day.change` | (100 ms) |
/// | P14 Go | event `go.snapshot.shown` | |
///
/// Signposts are `os_signpost` events and intervals in subsystem `com.dwjames.iter`, category `perf`, the same as IterMap's own
/// `MapSignposts`, so Instruments and `log stream --signpost --predicate 'subsystem == "com.dwjames.iter"'` read them as one
/// stream. Each one also writes one line to the unified log, and to standard output when `echoesToStandardOutput` is on
/// (the rig turns it on, so the smoke log has them):
///
///     iter-perf: event search.key at-ms=1234.5 [detail]
///     iter-perf: interval trip.day.change ms=12.34 [detail]
///
/// `at-ms` counts from the kernel's start time for the process, as the rig's `iter-launch` lines do. Anything can also listen: a
/// `PerfSink` (a `PerfRecording` in a test) is handed every mark with a monotonic time, so a package test can assert "the model
/// published in under 5 ms" without reading the log.
///
/// Nothing here allocates a formatter or reads a wall clock on the way in (section 10's last rule): marks cost a signpost and one
/// log call.
public enum IterPerf {
    public static let subsystem = "com.dwjames.iter"
    public static let category = "perf"

    private static let signposter = OSSignposter(subsystem: subsystem, category: category)
    private static let logger = Logger(subsystem: subsystem, category: category)

    // MARK: Names

    /// A moment. The raw value is the signpost's name.
    public enum Event: String, CaseIterable, Sendable {
        case launchReady = "launch.ready"
        case searchKey = "search.key"
        case searchLocalShown = "search.local.shown"
        case searchCompleterCallback = "search.completer.callback"
        case searchCompletionsShown = "search.completions.shown"
        case selectBegin = "select.begin"
        case cardHeaderShown = "card.header.shown"
        case goSnapshotShown = "go.snapshot.shown"

        var signpostName: StaticString {
            switch self {
            case .launchReady: "launch.ready"
            case .searchKey: "search.key"
            case .searchLocalShown: "search.local.shown"
            case .searchCompleterCallback: "search.completer.callback"
            case .searchCompletionsShown: "search.completions.shown"
            case .selectBegin: "select.begin"
            case .cardHeaderShown: "card.header.shown"
            case .goSnapshotShown: "go.snapshot.shown"
            }
        }
    }

    /// A stretch of work. The raw value is the signpost's name.
    public enum Interval: String, CaseIterable, Sendable {
        case mapAnnotationsApply = "map.annotations.apply"
        case mapPinRender = "map.pin.render"
        case tripDayChange = "trip.day.change"

        var signpostName: StaticString {
            switch self {
            case .mapAnnotationsApply: "map.annotations.apply"
            case .mapPinRender: "map.pin.render"
            case .tripDayChange: "trip.day.change"
            }
        }
    }

    // MARK: Emitting

    /// Marks a moment: a signpost event, a log line, and the sink.
    public static func mark(_ event: Event, _ detail: String = "") {
        let nanos = DispatchTime.now().uptimeNanoseconds
        signposter.emitEvent(event.signpostName, "\(detail, privacy: .public)")
        emit("event \(event.rawValue) at-ms=\(format(sinceProcessStartMs()))", detail: detail)
        currentSink?.record(PerfMark(name: event.rawValue, kind: .event, uptimeNanoseconds: nanos, durationNanoseconds: nil, detail: detail))
    }

    /// An open interval. Hand it back to `end`.
    public struct Token: Sendable {
        fileprivate let interval: Interval
        fileprivate let state: OSSignpostIntervalState
        fileprivate let startNanos: UInt64
        fileprivate let detail: String
    }

    /// Opens an interval.
    @discardableResult
    public static func begin(_ interval: Interval, _ detail: String = "") -> Token {
        let start = DispatchTime.now().uptimeNanoseconds
        let state = signposter.beginInterval(interval.signpostName, id: signposter.makeSignpostID(), "\(detail, privacy: .public)")
        currentSink?.record(PerfMark(name: interval.rawValue, kind: .intervalBegin, uptimeNanoseconds: start, durationNanoseconds: nil, detail: detail))
        return Token(interval: interval, state: state, startNanos: start, detail: detail)
    }

    /// Closes an interval: a signpost end, a log line with the duration, and the sink.
    public static func end(_ token: Token) {
        let finish = DispatchTime.now().uptimeNanoseconds
        let duration = finish &- token.startNanos
        signposter.endInterval(token.interval.signpostName, token.state)
        emit("interval \(token.interval.rawValue) ms=\(format(Double(duration) / 1_000_000, places: 2))", detail: token.detail)
        currentSink?.record(PerfMark(name: token.interval.rawValue, kind: .intervalEnd, uptimeNanoseconds: finish, durationNanoseconds: duration, detail: token.detail))
    }

    /// Times `body` as an interval.
    @discardableResult
    public static func measure<T>(_ interval: Interval, _ detail: String = "", _ body: () throws -> T) rethrows -> T {
        let token = begin(interval, detail)
        defer { end(token) }
        return try body()
    }

    // MARK: Sink and echo

    private struct Settings: Sendable {
        var sink: (any PerfSink)?
        var echo = false
    }
    private static let settings = OSAllocatedUnfairLock(initialState: Settings())
    private static var currentSink: (any PerfSink)? { settings.withLock { $0.sink } }

    /// Who is handed every mark (nil for none). A test installs a `PerfRecording` and removes it when done.
    public static var sink: (any PerfSink)? {
        get { currentSink }
        set { settings.withLock { $0.sink = newValue } }
    }

    /// Also print each line to standard output, as the rig's `iter-launch` lines are. Off in the shipped app.
    public static var echoesToStandardOutput: Bool {
        get { settings.withLock { $0.echo } }
        set { settings.withLock { $0.echo = newValue } }
    }

    private static func emit(_ body: String, detail: String) {
        let line = "iter-perf: " + body + (detail.isEmpty ? "" : " " + detail)
        logger.notice("\(line, privacy: .public)")
        if settings.withLock({ $0.echo }) {
            print(line)
            fflush(stdout)
        }
    }

    // MARK: Process start

    /// When this process was started by the kernel, in Unix seconds (the same measure as the rig's launch timer).
    public static let processStart: Double = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0 else { return Date().timeIntervalSince1970 }
        let t = info.kp_proc.p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000
    }()

    private static func sinceProcessStartMs() -> Double { (Date().timeIntervalSince1970 - processStart) * 1000 }

    private static func format(_ value: Double, places: Int = 1) -> String { String(format: "%.\(places)f", value) }
}

// MARK: - Marks, sinks and recordings

/// One signpost as the sink saw it.
public struct PerfMark: Sendable, Equatable {
    public enum Kind: String, Sendable { case event, intervalBegin, intervalEnd }
    /// The signpost's name, `search.key`.
    public var name: String
    public var kind: Kind
    /// Monotonic, from `DispatchTime`: only differences mean anything.
    public var uptimeNanoseconds: UInt64
    /// For `.intervalEnd`: the interval's length.
    public var durationNanoseconds: UInt64?
    public var detail: String
}

/// Whoever wants every mark: a test, or the rig.
public protocol PerfSink: Sendable {
    func record(_ mark: PerfMark)
}

/// A sink that keeps what it is given and answers the budgets' questions. Safe from any thread.
public final class PerfRecording: PerfSink, @unchecked Sendable {
    private let storage = OSAllocatedUnfairLock<[PerfMark]>(initialState: [])
    public init() {}

    public func record(_ mark: PerfMark) { storage.withLock { $0.append(mark) } }
    public var marks: [PerfMark] { storage.withLock { $0 } }
    public func reset() { storage.withLock { $0.removeAll() } }

    /// The times between the last `from` and the first `to` after it, in milliseconds. Nil when either is missing.
    public func milliseconds(from: IterPerf.Event, to: IterPerf.Event) -> Double? {
        let all = marks
        guard let start = all.lastIndex(where: { $0.kind == .event && $0.name == from.rawValue }),
              let end = all[start...].first(where: { $0.kind == .event && $0.name == to.rawValue }) else { return nil }
        return Double(end.uptimeNanoseconds &- all[start].uptimeNanoseconds) / 1_000_000
    }

    /// The lengths of every closed interval of this kind, in milliseconds, in the order they closed.
    public func milliseconds(of interval: IterPerf.Interval) -> [Double] {
        marks.compactMap { $0.kind == .intervalEnd && $0.name == interval.rawValue ? $0.durationNanoseconds.map { Double($0) / 1_000_000 } : nil }
    }
}

// MARK: - Budgets

extension IterPerf {
    /// A budget of DESIGN.md section 10 that a recording can answer: how long between two moments, or how long an interval ran.
    public struct Budget: Sendable, Equatable {
        public enum Measure: Sendable, Equatable {
            case between(from: Event, to: Event)
            /// The longest closed interval.
            case longest(Interval)
            /// The average of the closed intervals.
            case average(Interval)
        }
        public var id: String
        public var title: String
        public var measure: Measure
        public var limitMilliseconds: Double

        /// The measured value in `recording`, nil when nothing was measured.
        public func value(in recording: PerfRecording) -> Double? {
            switch measure {
            case .between(let from, let to): return recording.milliseconds(from: from, to: to)
            case .longest(let interval): return recording.milliseconds(of: interval).max()
            case .average(let interval):
                let all = recording.milliseconds(of: interval)
                return all.isEmpty ? nil : all.reduce(0, +) / Double(all.count)
            }
        }

        /// True when it was measured and is within the limit.
        public func isMet(by recording: PerfRecording) -> Bool { value(in: recording).map { $0 <= limitMilliseconds } ?? false }
    }

    /// The budgets that come from signposts. P3 (launch, against process start), P6 (frames) and P11 to P13 (idle, engine, memory)
    /// are measured by their own scripts.
    public static let budgets: [Budget] = [
        Budget(id: "P4a", title: "Local rows after a keystroke", measure: .between(from: .searchKey, to: .searchLocalShown), limitMilliseconds: 50),
        Budget(id: "P4b", title: "Apple's completions after the completer calls back", measure: .between(from: .searchCompleterCallback, to: .searchCompletionsShown), limitMilliseconds: 100),
        Budget(id: "P5", title: "The card's header after a selection", measure: .between(from: .selectBegin, to: .cardHeaderShown), limitMilliseconds: 100),
        Budget(id: "P8", title: "Handing pins to the map", measure: .longest(.mapAnnotationsApply), limitMilliseconds: 150),
        Budget(id: "P9", title: "A new pin bitmap, on average", measure: .average(.mapPinRender), limitMilliseconds: 2),
        Budget(id: "P10", title: "Changing the trip day", measure: .longest(.tripDayChange), limitMilliseconds: 100),
    ]
}

// MARK: - Frame times

/// What a recording of frames came to: the figures `scripts/bench-pins.sh` reads from the `iter-pan:` line.
public struct FrameTimeSummary: Sendable, Equatable {
    public var seconds: Double
    public var frames: Int
    /// The display's frame interval, in ms (16.7 at 60 Hz).
    public var nominalMs: Double
    public var medianMs: Double
    public var p95Ms: Double
    public var p99Ms: Double
    public var maxMs: Double
    /// Frames later than 1.5 times the nominal interval.
    public var hitches: Int
    /// The sum of every frame's excess over the nominal interval, per second (Apple's hitch time ratio: under 5 is good, over 10 bad).
    public var hitchMsPerSecond: Double
    /// Time spent in the shell's own per-frame work, per second; 0 when not measured.
    public var mainBusyMsPerSecond: Double

    public var fps: Double { Double(frames) / max(seconds, 0.001) }

    /// The `iter-pan:` line the rig prints, so `bench-pins.sh` reads a new-shell run as it reads the old one's.
    public func line(pins: Int) -> String {
        func f(_ x: Double) -> String { String(format: "%.1f", x) }
        return "iter-pan: pins=\(pins) seconds=\(f(seconds)) frames=\(frames) fps=\(f(fps)) nominal-ms=\(f(nominalMs)) "
            + "interval-ms median=\(f(medianMs)) p95=\(f(p95Ms)) p99=\(f(p99Ms)) max=\(f(maxMs)) "
            + "hitches=\(hitches) hitch-ms-per-s=\(f(hitchMsPerSecond)) main-busy-ms-per-s=\(f(mainBusyMsPerSecond))"
    }
}

/// Collects display-link timestamps into a `FrameTimeSummary`, with the same arithmetic as the rig's pan bench (percentile =
/// the sorted interval at index `Int(count * p)`; the first frame only starts the clock).
public struct FrameTimeAccumulator: Sendable {
    public let nominalInterval: Double
    private var start: Double?
    private var last: Double = 0
    private var intervals: [Double] = []
    private var busy: Double = 0

    /// - Parameter nominalInterval: seconds per frame at the display's refresh rate (1/60).
    public init(nominalInterval: Double = 1.0 / 60) { self.nominalInterval = max(nominalInterval, 0.000_001) }

    /// A frame at the display link's `timestamp` (seconds).
    public mutating func frame(at timestamp: Double) {
        if let _ = start { intervals.append(timestamp - last) } else { start = timestamp }
        last = timestamp
    }

    /// Time the shell spent in its own per-frame work, in seconds.
    public mutating func addBusy(_ seconds: Double) { busy += seconds }

    public var frameCount: Int { intervals.count }

    public func summary() -> FrameTimeSummary {
        let total = start.map { last - $0 } ?? 0
        let sorted = intervals.sorted()
        func percentile(_ p: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] * 1000 }
        let excess = intervals.reduce(0.0) { $0 + max(0, $1 - nominalInterval) } * 1000
        let perSecond = max(total, 0.001)
        return FrameTimeSummary(
            seconds: total, frames: intervals.count, nominalMs: nominalInterval * 1000, medianMs: percentile(0.5), p95Ms: percentile(0.95),
            p99Ms: percentile(0.99), maxMs: (sorted.last ?? 0) * 1000, hitches: intervals.filter { $0 > nominalInterval * 1.5 }.count,
            hitchMsPerSecond: excess / perSecond, mainBusyMsPerSecond: busy * 1000 / perSecond)
    }
}

/// What a shell implements so the rig can ask it for a frame-time recording of the map moving: the iOS host with a `CADisplayLink`,
/// the Mac host with the map view's display link. The shell owns the display link and feeds a `FrameTimeAccumulator`.
@MainActor
public protocol FrameTimeRecording: AnyObject {
    /// True while a recording runs.
    var isRecordingFrames: Bool { get }
    /// Starts recording: every display frame from now on counts.
    func startRecordingFrames()
    /// Ends the recording and returns its figures; nil when none was running.
    func stopRecordingFrames() -> FrameTimeSummary?
}
