import XCTest

/// The performance flow (WAVE-2-PLAN section 4): flows 1, 3 and 7 timed, N runs, each from a freshly launched app. It measures what a person
/// waits for: the launch, Home, opening the Montana Loop, choosing Day 2 and Day 1, searching and opening a place card.
///
/// THIS IS A SIMULATOR ON THIS MAC, NOT A PHONE. Every time here includes XCUITest's own cost (it takes an accessibility snapshot of the app
/// before it acts and after: tens of milliseconds a step, more on a long screen), so the numbers are upper bounds on what a hand would feel and
/// are comparable only with each other. The app's console, its first-frame line and any main-thread stall over the threshold come from the probe
/// (Tests/Input/Probe/InputProbe.c) that `scripts/test-input-ios.sh perf` injects into the app under test with DYLD_INSERT_LIBRARIES; it never
/// changes the app and is never loaded into any app but the one this test launches.
///
/// Environment (set by the script as TEST_RUNNER_*): ITER_PERF_RUNS (default 5), ITER_PERF_DIR (where the per-run files go),
/// ITER_PROBE_DYLIB (the probe; without it the runs are made without a console file or stall log, and say so).
@MainActor
final class InputPerfiOS: XCTestCase {
    private var app: XCUIApplication!
    private var rows: [String] = []
    private var missingSteps: [String] = []

    override func setUp() async throws { continueAfterFailure = false }

    private func ms(_ since: Date) -> Int { Int((Date().timeIntervalSince(since) * 1000).rounded()) }

    /// The device sometimes locks under the app mid-flow (see InputFlowsiOS.ensureForeground): put the app back before a step, and record that it happened.
    private func foreground(_ run: Int, _ before: String) {
        if let said = app.recoverForeground() { rows.append("INPUT-PERF run=\(run) step=recovered-before-\(before) ms=0 \(said)"); print("INPUT-PERF run=\(run) recovered before \(before): \(said)") }
    }

    private func record(_ run: Int, _ step: String, _ since: Date, _ extra: String = "") {
        let line = "INPUT-PERF run=\(run) step=\(step) ms=\(ms(since))\(extra.isEmpty ? "" : " " + extra)"
        rows.append(line)
        print(line)
    }

    /// Waits for `element` and records the time since `since`; fails the run if it never comes.
    private func timed(_ run: Int, _ step: String, since: Date, until element: XCUIElement, timeout: TimeInterval = 60) {
        let found = element.waitForExistence(timeout: timeout)
        record(run, step, since, found ? "" : "MISSING")
        if !found {
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "perf-run\(run)-missing-\(step)"; a.lifetime = .keepAlways; add(a)
            let h = XCTAttachment(string: app.debugDescription); h.name = "perf-run\(run)-missing-\(step)-hierarchy"; h.lifetime = .keepAlways; add(h)
        }
        if !found { missingSteps.append("run \(run): \(step)") }   // a measurement that fails keeps the other numbers; the test fails at the end
    }

    private func dayCellButton(_ index: Int) -> XCUIElement? {
        let strip = app.screenButtons().filter { $0.label.range(of: #"^[A-Z][a-z]{2} [0-9]+, [0-9]+ stops?"#, options: .regularExpression) != nil }.sorted { $0.frame.minX < $1.frame.minX }
        guard strip.count > index else { return nil }
        return app.buttons.matching(NSPredicate(format: "label == %@", strip[index].label)).firstMatch
    }

    /// One launch under the probe: `tag` names its console and stall files.
    private func launch(run: Int, scenario: InputApp.Scenario, probe: String?, dir: String) throws -> Date {
        var env: [String: String] = [:]
        if let probe, !probe.isEmpty {
            env["DYLD_INSERT_LIBRARIES"] = probe
            env["ITER_CONSOLE_LOG"] = "\(dir)/console-run\(run)-\(scenario.name).txt"
            env["ITER_STALL_LOG"] = "\(dir)/stalls-run\(run)-\(scenario.name).txt"
            env["ITER_STALL_THRESHOLD_MS"] = "250"
        }
        let t0 = Date()
        app = try InputApp.launch(bundleID: "com.dwjames.iter.ios", scenario: scenario, environment: env)
        record(run, "\(scenario.name)-launch-returned", t0)
        return t0
    }

    func testPerformanceFlow() throws {
        let env = ProcessInfo.processInfo.environment
        let runs = Int(env["ITER_PERF_RUNS"] ?? "") ?? 5
        let dir = env["ITER_PERF_DIR"] ?? NSTemporaryDirectory()
        let probe = env["ITER_PROBE_DYLIB"]
        print("INPUT-PERF config runs=\(runs) dir=\(dir) probe=\(probe ?? "none")")
        for run in 1...runs {
            // Montana world: launch, Home, open the trip, Day 2, Day 1.
            let t0 = try launch(run: run, scenario: .montana, probe: probe, dir: dir)
            let montana = app.anyElement(labelContaining: "Montana Loop")
            timed(run, "montana-home-row-exists", since: t0, until: montana)
            if montana.exists {
              record(run, "montana-home-row-hittable", t0, "hittable=\(montana.isHittable)")
              foreground(run, "opening the trip")
              let tOpen = Date()
              montana.tap()
              timed(run, "open-trip-to-Day-1-title", since: tOpen, until: app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Day 1")).firstMatch)
              if let day2 = dayCellButton(1), let day1 = dayCellButton(0) {
                record(run, "open-trip-to-day-strip", tOpen)
                foreground(run, "Day 2")
                let tDay2 = Date()
                day2.tap()
                timed(run, "choose-Day-2-to-its-title", since: tDay2, until: app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Day 2")).firstMatch)
                let tDay1 = Date()
                day1.tap()
                timed(run, "choose-Day-1-to-its-title", since: tDay1, until: app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Day 1")).firstMatch)
              } else { record(run, "day-strip", tOpen, "MISSING"); missingSteps.append("run \(run): day strip") }
            }
            let endShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); endShot.name = "perf-run\(run)-montana-end"; endShot.lifetime = .keepAlways; add(endShot)
            app.terminate()
            // Canyon Country world: search, results, a place card.
            _ = try launch(run: run, scenario: .canyon, probe: probe, dir: dir)
            let field = app.searchFields.firstMatch
            timed(run, "canyon-search-field-exists", since: Date(), until: field)
            if field.exists {
                foreground(run, "the search")
                field.tap()
                field.typeText("viewpoints near Canyonlands")
                let tSearch = Date()
                if app.keyboards.buttons["Search"].exists { app.keyboards.buttons["Search"].tap() } else { field.typeText("\n") }
                let places = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ Places?")).firstMatch
                timed(run, "search-to-results-count", since: tSearch, until: places)
                if places.exists, let row = app.firstResultRow().element {
                    let tCard = Date()
                    row.tap()
                    timed(run, "open-place-card-to-Add-to-Trip", since: tCard, until: app.buttons["Add to Trip"])
                } else {
                    record(run, "first-result-row", tSearch, "MISSING"); missingSteps.append("run \(run): first result row")
                }
            }
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "perf-run\(run)-canyon-end"; shot.lifetime = .keepAlways; add(shot)
            app.terminate()
        }
        let table = XCTAttachment(string: rows.joined(separator: "\n"))
        table.name = "perf-rows"
        table.lifetime = .keepAlways
        add(table)
        try? rows.joined(separator: "\n").write(toFile: "\(dir)/perf-rows.txt", atomically: true, encoding: .utf8)
        XCTAssertTrue(missingSteps.isEmpty, "steps that never appeared: \(missingSteps.joined(separator: "; "))")
    }
}
