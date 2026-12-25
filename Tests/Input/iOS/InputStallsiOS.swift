import XCTest
import UIKit

/// Main-thread stalls by flow ("froze"): five flows, each N times from a freshly launched app, the app under the stall probe at 100 ms.
///
/// The probe (Tests/Input/Probe/InputProbe.c, injected with DYLD_INSERT_LIBRARIES into THIS app only) pings the main queue every 25 ms; when the answer is
/// more than the threshold late it samples the main thread's stack every 50 ms and writes the stall. This class only drives the app and STAMPS EACH STEP with
/// the wall clock (`STEP name start=<unix s> end=<unix s> ok=<0|1>`, one file per run: steps-<flow>-run<N>.txt), so that `Tests/Input/Tools/stall_report.py`
/// can say in which step each stall fell. Every tap, drag, type and query of XCUITest is itself main-thread traffic in the app (an accessibility snapshot of the
/// whole tree before it acts), so some stalls are the test's, not the app's: the report names them as such by the frames on the stack. A step that cannot find its
/// control is recorded as missing with a picture and the tree (nothing is loosened), the rest of that run is skipped, and the test fails at the end.
///
/// The flows (all in the Montana world, the sample the other flows use):
///   flow1      launch, Home, open the trip, Day 1; then 4 s with no input at all (what the app does by itself after opening a trip).
///   days121    open the trip; Day 2; Day 1 (each: the tap, the title, 1 s idle).
///   scrollday2 open the trip; Day 2; the sheet to full height; swipe up through the Day 2 timeline until two screens in a row are the same.
///   stopcard   open the trip; the sheet to full height; tap Logan Pass; its card; Back; the trip again; and once more.
///   search     flow 2: focus the field, type "viewpoints near Canyonlands", Search, Results, Cancel, Home.
///   reopen     open the trip; Back to Home; open the trip a second time (what the first open's cost is when the process has done it once).
///
/// Environment (TEST_RUNNER_*): ITER_STALL_RUNS (5), ITER_STALL_DIR (where the files go), ITER_PROBE_DYLIB (the probe; without it the flows run unwatched and say
/// so), ITER_STALL_THRESHOLD (ms, default 100).
@MainActor
final class InputStallsiOS: XCTestCase {
    static let bundleID = "com.dwjames.iter.ios"
    private var app: XCUIApplication!
    private var steps: [String] = []
    private var missing: [String] = []
    private var tag = ""
    private var flow = ""
    private var run = 0
    private var failedRun = false

    override func setUp() async throws { continueAfterFailure = true }

    // MARK: Configuration, launch, stamps

    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var dir: String { env["ITER_STALL_DIR"] ?? NSTemporaryDirectory() }
    private var runs: Int { Int(env["ITER_STALL_RUNS"] ?? "") ?? 5 }

    private func now() -> Double { Date().timeIntervalSince1970 }

    private func launch() throws {
        var environment: [String: String] = [:]
        if let probe = env["ITER_PROBE_DYLIB"], !probe.isEmpty {
            environment["DYLD_INSERT_LIBRARIES"] = probe
            environment["ITER_CONSOLE_LOG"] = "\(dir)/console-\(tag).txt"
            environment["ITER_STALL_LOG"] = "\(dir)/stalls-\(tag).txt"
            environment["ITER_STALL_THRESHOLD_MS"] = env["ITER_STALL_THRESHOLD"] ?? "100"
        }
        // Experiments: any ITER_EXP_* variable of the test run is handed to the app (never a store path: InputApp's guard refuses those keys).
        for (k, v) in env where k.hasPrefix("ITER_EXP_") { environment[k] = v }
        app = try InputApp.launch(bundleID: Self.bundleID, scenario: .montana, environment: environment)
    }

    /// Runs `body` as one named step and stamps it. `body` returns false when the step's control never came; the run then stops (see `go`).
    @discardableResult
    private func step(_ name: String, _ body: () -> Bool) -> Bool {
        guard !failedRun else { return false }
        let t0 = now()
        let ok = body()
        let t1 = now()
        steps.append(String(format: "STEP %@ start=%.3f end=%.3f ok=%d", name, t0, t1, ok ? 1 : 0))
        print("INPUT-STALLS \(tag) \(name) \(Int((t1 - t0) * 1000)) ms\(ok ? "" : " MISSING")")
        if !ok {
            failedRun = true
            missing.append("\(tag): \(name)")
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "\(tag)-missing-\(name)"; a.lifetime = .keepAlways; add(a)
            let h = XCTAttachment(string: app.debugDescription); h.name = "\(tag)-missing-\(name)-hierarchy"; h.lifetime = .keepAlways; add(h)
        }
        return ok
    }

    /// Time with no input at all: what the app does by itself.
    private func idle(_ name: String, _ seconds: TimeInterval) {
        step(name) { Thread.sleep(forTimeInterval: seconds); return true }
    }

    /// Repeats a flow `runs` times, each from a fresh launch; writes the step stamps of each run.
    private func go(_ name: String, _ body: () throws -> Void) throws {
        flow = name
        print("INPUT-STALLS config flow=\(name) runs=\(runs) dir=\(dir) probe=\(env["ITER_PROBE_DYLIB"] ?? "none") threshold=\(env["ITER_STALL_THRESHOLD"] ?? "100")")
        for r in 1...runs {
            run = r; tag = "\(name)-run\(r)"; steps = []; failedRun = false
            let launched = now()
            do {
                try launch()
                steps.append(String(format: "STEP launch start=%.3f end=%.3f ok=1", launched, now()))
                try body()
            } catch {
                steps.append("STEP error-\(error) start=\(now()) end=\(now()) ok=0"); missing.append("\(tag): \(error)")
            }
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "\(tag)-end"; shot.lifetime = .keepAlways; add(shot)
            try? (steps.joined(separator: "\n") + "\n").write(toFile: "\(dir)/steps-\(tag).txt", atomically: true, encoding: .utf8)
            app.terminate()
            Thread.sleep(forTimeInterval: 2)   // the probe's last lines reach the disk
        }
        XCTAssertTrue(missing.isEmpty, "steps whose control never appeared: \(missing.joined(separator: "; "))")
    }

    // MARK: Controls (adapted from InputFlowsiOS; private there)

    private func label(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    private func titleOfDay(_ n: Int) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Day \(n)")).firstMatch
    }

    private func dayCell(_ index: Int) -> XCUIElement? {
        let strip = app.screenButtons().filter { $0.label.range(of: #"^[A-Z][a-z]{2} [0-9]+, [0-9]+ stops?"#, options: .regularExpression) != nil }.sorted { $0.frame.minX < $1.frame.minX }
        guard strip.count > index else { return nil }
        return app.buttons.matching(NSPredicate(format: "label == %@", strip[index].label)).firstMatch
    }

    private func sheetToFull() {
        let grabber = app.buttons["Sheet Grabber"]
        guard grabber.waitForExistence(timeout: 10), (grabber.value as? String) != "Expanded" else { return }
        grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)))
        Thread.sleep(forTimeInterval: 0.8)
    }

    private func swipeUp() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.80))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.35)), withVelocity: 600, thenHoldForDuration: 0.2)
    }

    /// The bytes of the middle of the screen (the scrolling sheet's body), to tell whether a swipe moved anything.
    private func bodyBytes() -> Data? {
        let image = XCUIScreen.main.screenshot().image
        guard let cg = image.cgImage else { return nil }
        let rect = CGRect(x: 0, y: CGFloat(cg.height) * 0.36, width: CGFloat(cg.width), height: CGFloat(cg.height) * 0.52)
        guard let crop = cg.cropping(to: rect), let data = crop.dataProvider?.data else { return nil }
        return data as Data
    }

    /// Launch is done: Home, the trip's row, tap it, the trip's Day 1 title.
    private func openTheTrip() {
        let row = app.anyElement(labelContaining: "Montana Loop")
        step("home-row") { row.waitForExistence(timeout: 30) }
        step("tap-trip") { guard row.isHittable else { return false }; row.tap(); return true }
        step("Day-1-title") { titleOfDay(1).waitForExistence(timeout: 30) }
    }

    // MARK: The flows

    func testStallsFlow1() throws {
        try go("flow1") {
            openTheTrip()
            idle("idle-4s-after-opening", 4)
        }
    }

    func testStallsDays121() throws {
        try go("days121") {
            openTheTrip()
            idle("idle-1s-on-Day-1", 1)
            step("find-Day-2-cell") { dayCell(1) != nil }
            if let cell = dayCell(1) {
                step("tap-Day-2") { cell.tap(); return true }
                step("Day-2-title") { titleOfDay(2).waitForExistence(timeout: 30) }
                idle("idle-1s-on-Day-2", 1)
            }
            if let cell = dayCell(0) {
                step("tap-Day-1") { cell.tap(); return true }
                step("Day-1-title-again") { titleOfDay(1).waitForExistence(timeout: 30) }
                idle("idle-1s-back-on-Day-1", 1)
            }
        }
    }

    func testStallsScrollDay2() throws {
        try go("scrollday2") {
            openTheTrip()
            step("find-Day-2-cell") { dayCell(1) != nil }
            if let cell = dayCell(1) {
                step("tap-Day-2") { cell.tap(); return true }
                step("Day-2-title") { titleOfDay(2).waitForExistence(timeout: 30) }
            }
            step("sheet-to-full-height") { sheetToFull(); return true }
            idle("idle-1s-at-full-height", 1)
            var previous = bodyBytes()
            var reachedEnd = false
            for k in 1...24 where !failedRun {
                step("swipe-\(k)") { swipeUp(); return true }
                idle("settle-\(k)", 0.6)
                let current = bodyBytes()
                if let p = previous, let c = current, p == c { reachedEnd = true; break }
                previous = current
            }
            step("reached-the-end-of-the-timeline") { reachedEnd }
        }
    }

    func testStallsStopCard() throws {
        try go("stopcard") {
            openTheTrip()
            step("sheet-to-full-height") { sheetToFull(); return true }
            for round in 1...2 {
                let stop = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Logan Pass")).firstMatch
                step("find-Logan-Pass-\(round)") {
                    var tries = 0
                    while !(stop.exists && stop.isHittable), tries < 8 { swipeUp(); tries += 1 }
                    return stop.exists && stop.isHittable
                }
                step("tap-Logan-Pass-\(round)") { stop.tap(); return true }
                step("card-\(round)") { label("Skip this stop").waitForExistence(timeout: 30) }
                idle("idle-1s-on-card-\(round)", 1)
                let back = app.buttons["BackButton"]
                step("tap-back-\(round)") { guard back.waitForExistence(timeout: 10), back.isHittable else { return false }; back.tap(); return true }
                step("trip-again-\(round)") { titleOfDay(1).waitForExistence(timeout: 30) }
                idle("idle-1s-back-on-trip-\(round)", 1)
            }
        }
    }

    func testStallsSearch() throws {
        try go("search") {
            let field = app.searchFields.firstMatch
            step("search-field") { field.waitForExistence(timeout: 30) }
            step("tap-field") { field.tap(); return true }
            step("type-query") { field.typeText("viewpoints near Canyonlands"); return true }
            let key = app.keyboards.buttons["Search"]
            step("tap-Search") { if key.exists { key.tap() } else { field.typeText("\n") }; return true }
            let places = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ Places?")).firstMatch
            step("results") { places.waitForExistence(timeout: 30) }
            idle("idle-1s-on-results", 1)
            // As flow 2 leaves Results on the iPhone: the x in the field (Clear text), then Cancel.
            let clear = app.buttons["Clear text"]
            step("tap-Clear-text") { guard clear.waitForExistence(timeout: 10), clear.isHittable else { return false }; clear.tap(); return true }
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier == 'xmark'", ["Cancel", "Close", "Dismiss"])).firstMatch
            step("tap-Cancel") { guard cancel.waitForExistence(timeout: 10), cancel.isHittable else { return false }; cancel.tap(); return true }
            step("home-again") { app.anyElement(labelContaining: "Montana Loop").waitForExistence(timeout: 30) }
            idle("idle-1s-at-Home", 1)
        }
    }

    func testStallsReopen() throws {
        try go("reopen") {
            openTheTrip()
            idle("idle-1s-on-the-trip", 1)
            let back = app.buttons["BackButton"]
            step("tap-back") { guard back.waitForExistence(timeout: 10), back.isHittable else { return false }; back.tap(); return true }
            let row = app.anyElement(labelContaining: "Montana Loop")
            step("home-again") { row.waitForExistence(timeout: 30) }
            idle("idle-1s-at-Home", 1)
            step("reopen-tap") { guard row.isHittable else { return false }; row.tap(); return true }
            step("reopen-title") { titleOfDay(1).waitForExistence(timeout: 30) }
            idle("idle-1s-on-the-trip-again", 1)
        }
    }
}
