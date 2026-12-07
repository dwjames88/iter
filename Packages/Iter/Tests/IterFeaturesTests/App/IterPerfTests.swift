import Foundation
import Testing
@testable import IterFeatures

/// E12: the signposts section 10 names, the sink that sees them, the budgets read from them, and the frame-time arithmetic.
/// Serialised: the sink is process-wide.
@Suite("IterPerf", .serialized) struct IterPerfTests {
    private func withRecording<T>(_ body: (PerfRecording) throws -> T) rethrows -> T {
        let recording = PerfRecording()
        IterPerf.sink = recording
        defer { IterPerf.sink = nil }
        return try body(recording)
    }

    @Test func everySignpostNameIsTheOneSectionTenGives() {
        #expect(IterPerf.Event.allCases.map(\.rawValue) == [
            "launch.ready", "search.key", "search.local.shown", "search.completer.callback", "search.completions.shown",
            "select.begin", "card.header.shown", "go.snapshot.shown"])
        #expect(IterPerf.Interval.allCases.map(\.rawValue) == ["map.annotations.apply", "map.pin.render", "trip.day.change"])
        for event in IterPerf.Event.allCases { #expect("\(event.signpostName)" == event.rawValue) }
        for interval in IterPerf.Interval.allCases { #expect("\(interval.signpostName)" == interval.rawValue) }
        #expect(IterPerf.subsystem == "com.dwjames.iter" && IterPerf.category == "perf")
    }

    @Test func anEventReachesTheSinkWithAMonotonicTime() {
        let marks = withRecording { recording -> [PerfMark] in
            IterPerf.mark(.searchKey, "m")
            IterPerf.mark(.searchLocalShown)
            return recording.marks
        }
        #expect(marks.map(\.name) == ["search.key", "search.local.shown"])
        #expect(marks.allSatisfy { $0.kind == .event && $0.durationNanoseconds == nil })
        #expect(marks[0].detail == "m" && marks[1].detail.isEmpty)
        #expect(marks[1].uptimeNanoseconds >= marks[0].uptimeNanoseconds)
    }

    @Test func anIntervalRecordsBeginAndEndAndItsLength() {
        let marks = withRecording { recording -> [PerfMark] in
            let token = IterPerf.begin(.tripDayChange, "day 3")
            Thread.sleep(forTimeInterval: 0.01)
            IterPerf.end(token)
            return recording.marks
        }
        #expect(marks.map(\.kind) == [.intervalBegin, .intervalEnd])
        #expect(marks.allSatisfy { $0.name == "trip.day.change" && $0.detail == "day 3" })
        #expect((marks[1].durationNanoseconds ?? 0) >= 9_000_000)
    }

    @Test func measureReturnsTheValueAndClosesTheIntervalWhenTheBodyThrows() {
        struct Boom: Error {}
        withRecording { recording in
            let value = IterPerf.measure(.mapPinRender) { 42 }
            #expect(value == 42)
            #expect(throws: Boom.self) { try IterPerf.measure(.mapPinRender) { throw Boom() } }
            #expect(recording.milliseconds(of: .mapPinRender).count == 2, "both closed")
        }
    }

    @Test func withoutASinkMarksStillWork() {
        IterPerf.sink = nil
        IterPerf.mark(.launchReady)
        IterPerf.measure(.mapAnnotationsApply) {}
        #expect(IterPerf.sink == nil)
    }

    @Test func theEchoSwitchIsOffUntilTheRigTurnsItOn() {
        #expect(IterPerf.echoesToStandardOutput == false)
        IterPerf.echoesToStandardOutput = true
        #expect(IterPerf.echoesToStandardOutput)
        IterPerf.echoesToStandardOutput = false
    }

    @Test func processStartIsInThePast() {
        #expect(IterPerf.processStart > 1_700_000_000 && IterPerf.processStart <= Date().timeIntervalSince1970)
    }

    // MARK: Budgets

    private func mark(_ name: IterPerf.Event, atMs ms: Double) -> PerfMark {
        PerfMark(name: name.rawValue, kind: .event, uptimeNanoseconds: UInt64(ms * 1_000_000), durationNanoseconds: nil, detail: "")
    }

    private func closed(_ interval: IterPerf.Interval, ms: Double) -> PerfMark {
        PerfMark(name: interval.rawValue, kind: .intervalEnd, uptimeNanoseconds: 0, durationNanoseconds: UInt64(ms * 1_000_000), detail: "")
    }

    private func budget(_ id: String) -> IterPerf.Budget { IterPerf.budgets.first { $0.id == id }! }

    @Test func theBudgetTableCarriesSectionTensLimits() {
        #expect(IterPerf.budgets.map(\.id) == ["P4a", "P4b", "P5", "P8", "P9", "P10"])
        #expect(IterPerf.budgets.map(\.limitMilliseconds) == [50, 100, 100, 150, 2, 100])
        #expect(budget("P4a").measure == .between(from: .searchKey, to: .searchLocalShown))
        #expect(budget("P4b").measure == .between(from: .searchCompleterCallback, to: .searchCompletionsShown))
        #expect(budget("P5").measure == .between(from: .selectBegin, to: .cardHeaderShown))
    }

    @Test func aPairBudgetUsesTheLastStartAndTheNextEnd() {
        let r = PerfRecording()
        for m in [mark(.searchKey, atMs: 0), mark(.searchKey, atMs: 100), mark(.searchLocalShown, atMs: 130), mark(.searchLocalShown, atMs: 400)] { r.record(m) }
        #expect(budget("P4a").value(in: r) == 30)
        #expect(budget("P4a").isMet(by: r))
        r.record(mark(.searchKey, atMs: 500)); r.record(mark(.searchLocalShown, atMs: 580))
        #expect(budget("P4a").value(in: r) == 80)
        #expect(!budget("P4a").isMet(by: r), "80 ms is over the 50 ms budget")
    }

    @Test func aBudgetNothingMeasuredIsNotMet() {
        let r = PerfRecording()
        #expect(budget("P5").value(in: r) == nil && !budget("P5").isMet(by: r))
        r.record(mark(.cardHeaderShown, atMs: 10))
        #expect(budget("P5").value(in: r) == nil, "an end with no start is nothing")
        #expect(r.milliseconds(from: .selectBegin, to: .cardHeaderShown) == nil)
    }

    @Test func intervalBudgetsTakeTheLongestOrTheAverage() {
        let r = PerfRecording()
        for ms in [1.0, 1.5, 3.5] { r.record(closed(.mapPinRender, ms: ms)) }
        for ms in [40.0, 160.0] { r.record(closed(.mapAnnotationsApply, ms: ms)) }
        #expect(budget("P9").value(in: r) == 2)
        #expect(budget("P9").isMet(by: r), "the average counts, not the worst pin")
        #expect(budget("P8").value(in: r) == 160)
        #expect(!budget("P8").isMet(by: r))
        r.reset()
        #expect(r.marks.isEmpty)
    }

    // MARK: Frame times

    @Test func steadySixtyHertzHasNoHitches() {
        var a = FrameTimeAccumulator(nominalInterval: 1.0 / 60)
        for i in 0...120 { a.frame(at: Double(i) / 60) }
        let s = a.summary()
        #expect(s.frames == 120)
        #expect(abs(s.seconds - 2) < 1e-9 && abs(s.fps - 60) < 0.01)
        #expect(s.hitches == 0 && s.hitchMsPerSecond < 0.001)
        #expect(abs(s.medianMs - 16.667) < 0.01 && abs(s.nominalMs - 16.667) < 0.01)
    }

    @Test func oneLongFrameIsAHitchAndTheMaxAndMovesTheTail() {
        var a = FrameTimeAccumulator(nominalInterval: 1.0 / 60)
        var t = 0.0
        a.frame(at: t)
        for i in 1...99 { t += (i == 50 ? 0.050 : 1.0 / 60); a.frame(at: t) }
        let s = a.summary()
        #expect(s.frames == 99 && s.hitches == 1)
        #expect(abs(s.maxMs - 50) < 1e-6)
        #expect(abs(s.hitchMsPerSecond - (50 - 1000.0 / 60) / s.seconds) < 0.001)
        #expect(s.p95Ms < 17 && s.p99Ms > 16 && s.medianMs < 17)
    }

    @Test func busyTimeIsPerSecondOfTheRun() {
        var a = FrameTimeAccumulator(nominalInterval: 1.0 / 60)
        for i in 0...60 { a.frame(at: Double(i) / 60) }
        a.addBusy(0.25)
        #expect(abs(a.summary().mainBusyMsPerSecond - 250) < 0.001)
    }

    @Test func noFramesGiveAZeroSummaryNotACrash() {
        let s = FrameTimeAccumulator().summary()
        #expect(s.frames == 0 && s.seconds == 0 && s.maxMs == 0 && s.medianMs == 0 && s.fps == 0)
        var one = FrameTimeAccumulator()
        one.frame(at: 5)
        #expect(one.summary().frames == 0)
    }

    @Test func theLineIsTheRigsPanLineSoTheBenchScriptReadsIt() {
        var a = FrameTimeAccumulator(nominalInterval: 1.0 / 60)
        for i in 0...120 { a.frame(at: Double(i) / 60) }
        let line = a.summary().line(pins: 2000)
        #expect(line.hasPrefix("iter-pan: pins=2000 seconds=2.0 frames=120 fps=60.0 nominal-ms=16.7 interval-ms median=16.7 p95="))
        for key in ["p99=", "max=", "hitches=0", "hitch-ms-per-s=", "main-busy-ms-per-s="] { #expect(line.contains(key)) }
    }
}
