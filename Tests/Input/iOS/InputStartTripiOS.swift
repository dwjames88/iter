import XCTest

/// Flow 8 (26 Dec 2026): "Start Trip" on a trip's page, and the way back. On the iPhone in the new shell, the blue Start Trip on a trip that starts today or tomorrow hands the window to Go
/// (`AppNavigator.startGo`: Go becomes the root and the sheet drops to the tray). A reading of the code says Go has no controller hosted there, so the tray reads "No trip running", the search field
/// is hidden and nothing leads back to Home until a relaunch. This flow runs it: open Canyon Country with the clock on the trip's first morning, find Start Trip, tap it, take the picture, and then
/// try every way back a person has (the Back control, a swipe down on the sheet, a tap on the map, the search field, the edge swipe, a swipe up on the tray), in that order, until one
/// of them shows Home.
///
/// The assertion is the behaviour we want, not the one we have: after tapping anything on a trip's page, a person can always get back to Home. So it is red while the screen traps.
/// With no Start Trip on the page the flow still asserts it: the Back control must show Home. Nothing in the app is changed for a failure; the pictures, the screen's words, the tree and the
/// per-attempt lines are the finding.
///
/// Launch: the new shell on the sample store (`InputApp.Scenario.canyonToday`: the clock is Dec 8, 9:00 AM, the trip's first day).
@MainActor
final class InputStartTripiOS: XCTestCase {
    static let bundleID = "com.dwjames.iter.ios"
    static let trip = "Canyon Country"
    private var app: XCUIApplication!
    private var ev: InputEvidence!

    override func setUp() async throws { continueAfterFailure = true }

    private enum Screen: String {
        case home = "Home (the search field and More answer)"
        case trip = "the trip's page (the day strip)"
        case goTray = "the Go tray: \"No trip running\""
        case other = "something else (neither Home, the trip nor the Go tray)"
    }

    // MARK: Helpers

    private func start(_ flow: String, scenario: InputApp.Scenario = .canyonToday) throws {
        app = try InputApp.launch(bundleID: Self.bundleID, scenario: scenario)
        ev = InputEvidence(app: app, flow: flow, attach: { [unowned self] in self.add($0) })
        ev.note("launched \(Self.bundleID) with \(InputApp.arguments(scenario).joined(separator: " "))")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "the app is in the foreground")
        ev.shot("launch")
    }

    // MARK: Watched launch (flow 8b family): the stall probe in the app, and a budget on every drag

    private var testEnv: [String: String] { ProcessInfo.processInfo.environment }
    private var stallDir: String { testEnv["ITER_STALL_DIR"] ?? NSTemporaryDirectory() }
    private var stallLogPath = ""
    private var appPID: Int32 = 0

    /// Launches with the stall probe (Tests/Input/Probe/InputProbe.c, injected into this app only, at 100 ms) when `ITER_PROBE_DYLIB` is set, and reads the app's pid from the probe's own
    /// `probe-loaded pid=` line (the pid of the process that loaded it, so it is ours and nobody else's). Without the probe there is no pid and no budget: the drag then runs unguarded and says so.
    private func startWatched(_ flow: String, scenario: InputApp.Scenario) throws {
        var environment: [String: String] = [:]
        // One log per LAUNCH (the launch's wall clock is in its name): a test run with `-test-iterations N` launches the app N times, and the second must not delete the first's log.
        let stamp = utc().replacingOccurrences(of: ":", with: "")
        stallLogPath = "\(stallDir)/stalls-\(flow)-\(stamp).txt"
        try? FileManager.default.removeItem(atPath: stallLogPath)
        if let probe = testEnv["ITER_PROBE_DYLIB"], !probe.isEmpty {
            environment["DYLD_INSERT_LIBRARIES"] = probe
            environment["ITER_CONSOLE_LOG"] = "\(stallDir)/console-\(flow)-\(stamp).txt"
            environment["ITER_STALL_LOG"] = stallLogPath
            environment["ITER_STALL_THRESHOLD_MS"] = "100"
        }
        app = try InputApp.launch(bundleID: Self.bundleID, scenario: scenario, environment: environment)
        ev = InputEvidence(app: app, flow: flow, attach: { [unowned self] in self.add($0) })
        ev.note("launched \(Self.bundleID) with \(InputApp.arguments(scenario).joined(separator: " ")); probe \(environment.isEmpty ? "NOT attached (no ITER_PROBE_DYLIB)" : "attached, log \(stallLogPath)")")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "the app is in the foreground")
        appPID = 0
        let until = Date().addingTimeInterval(10)
        while appPID == 0, Date() < until, !environment.isEmpty {
            if let text = try? String(contentsOfFile: stallLogPath, encoding: .utf8), let r = text.range(of: "probe-loaded pid=") {
                appPID = Int32(text[r.upperBound...].prefix(while: { $0.isNumber })) ?? 0
            }
            if appPID == 0 { Thread.sleep(forTimeInterval: 0.25) }
        }
        ev.note("the app's pid from the probe's log: \(appPID == 0 ? "none (no budget will be enforced)" : String(appPID))")
        ev.shot("launch")
    }

    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false, fired = false
        func finish() -> Bool { lock.lock(); defer { lock.unlock() }; done = true; return fired }
        func fire() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; fired = true; return true }
    }

    private struct DragResult { var seconds: Double; var killed: Bool; var startUTC: String; var endUTC: String }

    private func utc() -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: Date())
    }

    /// Runs one drag under a budget: a watchdog thread SIGKILLs the app (by the pid the probe logged, nothing else) when the drag call has not returned after `budget` seconds. The drag call blocks the test's
    /// main thread while the app does not answer, so the kill is the only way out short of the run's cap; the call returns once the process is gone.
    private func budgetedDrag(_ name: String, budget: TimeInterval = 30, _ drag: () -> Void) -> DragResult {
        let gate = Gate(), pid = appPID
        if pid != 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + budget) { if gate.fire() { kill(pid, SIGKILL) } }
        }
        let t0 = Date(), start = utc()
        drag()
        let killed = gate.finish()
        let r = DragResult(seconds: Date().timeIntervalSince(t0), killed: killed, startUTC: start, endUTC: utc())
        ev.note("drag[\(name)]: the call took \(String(format: "%.1f", r.seconds)) s; \(killed ? "the app did not answer within the \(Int(budget)) s budget and was killed (SIGKILL, pid \(pid))" : pid == 0 ? "no budget (no pid)" : "it returned inside the budget"); wall clock \(r.startUTC) to \(r.endUTC) UTC")
        return r
    }

    /// Drags the sheet by its grabber from where it is to normalized y `toY`, at `velocity` pt/s, and holds 0.3 s before the release.
    private func dragGrabber(toY: CGFloat, velocity: CGFloat) {
        let grabber = app.buttons["Sheet Grabber"]
        guard grabber.exists else { ev.note("no Sheet Grabber to drag"); return }
        grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: toY)), withVelocity: XCUIGestureVelocity(rawValue: velocity), thenHoldForDuration: 0.3)
    }

    /// After a drag: did the app answer? (a query within 10 s) and where is the grabber now. Not asked of an app that was killed.
    private func answered(after r: DragResult, _ name: String) -> Bool {
        if r.killed { ev.note("RESULT \(name): drag \(String(format: "%.1f", r.seconds)) s, KILLED at the budget, answered: no"); return false }
        let t0 = Date()
        let alive = app.buttons["Sheet Grabber"].waitForExistence(timeout: 10)
        let grabber = app.buttons["Sheet Grabber"]
        ev.note("RESULT \(name): drag \(String(format: "%.1f", r.seconds)) s, answered: \(alive ? "yes (\(String(format: "%.1f", Date().timeIntervalSince(t0))) s)" : "NO"); grabber at y=\(alive ? Int(grabber.frame.minY) : -1) value=\(alive ? String(describing: grabber.value) : "-")")
        return alive
    }

    @discardableResult
    private func expect(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let t0 = Date()
        let found = element.waitForExistence(timeout: timeout)
        ev.note("\(found ? "found" : "MISSING") \(what) after \(String(format: "%.2f", Date().timeIntervalSince(t0)))s")
        if !found { ev.shot("missing-\(what)"); ev.hierarchy("missing-\(what)") }
        XCTAssertTrue(found, "expected \(what) on screen", file: file, line: line)
        return found
    }

    private func searchField() -> XCUIElement {
        let byPrompt = app.searchFields["Search or plan a trip"]
        return byPrompt.exists ? byPrompt : app.searchFields.firstMatch
    }

    private func moreButton() -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@", "More")).firstMatch }

    private func dayStripCell() -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label MATCHES %@", #"^[A-Z][a-z]{2} [0-9]+, [0-9]+ stops?.*"#)).firstMatch
    }

    private func backButton() -> XCUIElement {
        let byID = app.buttons["BackButton"]
        return byID.exists ? byID : app.buttons.matching(NSPredicate(format: "label == %@", "Back")).firstMatch
    }

    /// Where the person is, from what answers on screen.
    private func screen() -> Screen {
        if app.staticTexts["No trip running"].exists { return .goTray }
        if dayStripCell().exists { return .trip }
        let field = searchField(), more = moreButton()
        if field.exists && field.isHittable && more.exists && more.isHittable { return .home }
        return .other
    }

    /// The words and buttons on screen, from one snapshot: what the screen "showed", in text.
    private func describeScreen(_ name: String) {
        guard let snapshot = try? app.snapshot() else { ev.note("screen[\(name)]: no snapshot"); return }
        var texts: [String] = [], buttons: [String] = [], fields = 0
        func walk(_ s: any XCUIElementSnapshot) {
            if s.elementType == .staticText, !s.label.isEmpty { texts.append(s.label) }
            if s.elementType == .button, !s.label.isEmpty { buttons.append("\(s.label)@\(Int(s.frame.minX)),\(Int(s.frame.minY))") }
            if s.elementType == .searchField { fields += 1 }
            for c in s.children { walk(c) }
        }
        walk(snapshot)
        ev.note("screen[\(name)]: \(screen().rawValue); search fields: \(fields); words: \(texts.prefix(12).joined(separator: " | ")); buttons (\(buttons.count)): \(buttons.prefix(16).joined(separator: " | "))")
    }

    private func dragSheetFull() {
        let grabber = app.buttons["Sheet Grabber"]
        guard grabber.waitForExistence(timeout: 10) else { ev.note("no Sheet Grabber to drag"); return }
        if (grabber.value as? String) == "Expanded" { return }
        grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)))
        Thread.sleep(forTimeInterval: 0.8)
    }

    private func openTheTrip(named name: String = InputStartTripiOS.trip) -> Bool {
        let row = app.anyElement(labelContaining: name)
        guard expect(row, "the \(name) row on Home") else { return false }
        if !row.isHittable { dragSheetFull() }
        row.tap()
        return expect(dayStripCell(), "the day strip")
    }

    /// Scrolls the trip's page to its top until `element` is hittable (the header with Start Trip scrolls away).
    private func scrollToTop(until element: XCUIElement) {
        var steps = 0
        while !(element.exists && element.isHittable), steps < 14 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.35)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.80)), withVelocity: 600, thenHoldForDuration: 0.2)
            steps += 1
        }
    }

    // MARK: Flow 8

    func testFlow8_StartTripThenBackToHome() throws {
        try start("flow8")
        guard openTheTrip() else { ev.finish(); return }
        // No drag of the sheet to full here: the header with Start Trip is on screen at the sheet's own height. (The first run of this flow dragged it, and the app stopped answering: flow 8b.)
        let startTrip = app.buttons["Start Trip"]
        let there = startTrip.waitForExistence(timeout: 5)
        scrollToTop(until: there ? startTrip : backButton())
        ev.shot("trip-page"); ev.controls("trip-page"); ev.hierarchy("trip-page")
        ev.note("Start Trip is \(there ? "ON the trip's page (frame \(startTrip.frame), hittable \(startTrip.isHittable))" : "NOT on the trip's page")")
        describeScreen("trip-page")

        if there {
            if startTrip.isHittable {
                startTrip.tap()
            } else {
                ev.note("Start Trip is not hittable; tapping its coordinate")
                startTrip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            Thread.sleep(forTimeInterval: 2.0)
            ev.shot("after-start-trip"); ev.hierarchy("after-start-trip"); ev.controls("after-start-trip")
            describeScreen("after-start-trip")
        }

        // The ways back, in order. Each is tried from whatever the screen shows; the first that shows Home ends the search. A way that shows the trip's page goes on with that page's Back control.
        var tried: [String] = []
        var reachedHome = screen() == .home
        func attempt(_ name: String, _ act: () -> Void) {
            guard !reachedHome else { return }
            act()
            Thread.sleep(forTimeInterval: 1.5)
            ev.shot("way-\(name)")
            let now = screen()
            tried.append("\(name): \(now.rawValue)")
            ev.note("way back \"\(name)\": the screen now shows \(now.rawValue)")
            describeScreen("way-\(name)")
            if now == .home { reachedHome = true; return }
            if now == .trip {
                if backButton().exists, backButton().isHittable { backButton().tap(); Thread.sleep(forTimeInterval: 1.5) }
                ev.shot("way-\(name)-then-back")
                let after = screen()
                tried.append("\(name), then Back: \(after.rawValue)")
                ev.note("way back \"\(name)\", then the Back control: the screen now shows \(after.rawValue)")
                if after == .home { reachedHome = true }
            }
        }

        attempt("Back control") {
            let back = backButton()
            if back.exists && back.isHittable { ev.note("Back control found at \(back.frame)"); back.tap() } else { ev.note("no hittable Back control on screen (exists: \(back.exists))") }
        }
        attempt("swipe down on the sheet") {
            let grabber = app.buttons["Sheet Grabber"]
            if grabber.exists && grabber.isHittable {
                grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
            } else {
                ev.note("no Sheet Grabber; swiping down from the middle of the lower screen")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.70)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)), withVelocity: 600, thenHoldForDuration: 0.1)
            }
        }
        attempt("tap on the map") { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap() }
        attempt("search field") {
            let field = searchField()
            if field.exists && field.isHittable { ev.note("search field found at \(field.frame)"); field.tap() } else { ev.note("no hittable search field on screen (exists: \(field.exists))") }
        }
        attempt("edge swipe from the left edge") {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)), withVelocity: 400, thenHoldForDuration: 0.1)
        }
        attempt("swipe up on the tray") {
            let grabber = app.buttons["Sheet Grabber"]
            if grabber.exists && grabber.isHittable {
                grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)))
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.90)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.20)), withVelocity: 600, thenHoldForDuration: 0.1)
            }
        }
        ev.hierarchy("end")
        ev.note("ways tried: \(tried.isEmpty ? "none needed" : tried.joined(separator: "; ")); Home reached: \(reachedHome)")
        XCTAssertTrue(reachedHome, "after \(there ? "tapping Start Trip" : "opening the trip") a person can get back to Home (the Back control, a swipe down, a tap on the map, the search field, the edge swipe, a swipe up on the tray); the screen ended on \(screen().rawValue); tried: \(tried.joined(separator: "; "))")
        ev.finish()
    }

    // MARK: Flow 8b family: the trip's sheet dragged (the freeze), one launch per variant, each drag under a 30 s budget

    /// Flow 8b: the first runs of flow 8 pressed the trip page's Sheet Grabber and dragged it to the top of the screen, and the app stopped answering from that moment: the console fell silent at the drag,
    /// XCUITest got no idle notification for 60 s and no query was answered for four minutes (`20261226T021810Z-test`, `20261226T022737Z-test`; the drag call returned after 99.5 s). This is that drag alone, as the
    /// control of the family, now under a 30 s budget: variant a, Canyon Country with the clock on Dec 8. Expected today: red (the app is killed at the budget).
    func testFlow8b_TripSheetDragToFullStaysAlive() throws {
        try startWatched("flow8b", scenario: .canyonToday)
        guard openTheTrip() else { ev.finish(); return }
        ev.shot("trip-page")
        let r = budgetedDrag("a: Canyon Country, medium to the top") { dragGrabber(toY: 0.04, velocity: 500) }
        if !r.killed { ev.shot("after-drag") }
        let alive = answered(after: r, "a")
        XCTAssertTrue(alive, "the app answers a query after the trip's sheet is dragged to full")
        XCTAssertLessThan(r.seconds, 15, "the drag returns within 15 s")
        ev.finish()
    }

    /// Variant b: the Montana sample trip at the default clock (Jun 12, 7:30 AM), the same drag to the top.
    func testFlow8c_MontanaTripSheetDragToFull() throws {
        try startWatched("flow8c", scenario: .montana)
        guard openTheTrip(named: "Montana Loop") else { ev.finish(); return }
        ev.shot("trip-page")
        let r = budgetedDrag("b: Montana Loop, medium to the top") { dragGrabber(toY: 0.04, velocity: 500) }
        if !r.killed { ev.shot("after-drag") }
        let alive = answered(after: r, "b")
        XCTAssertTrue(alive, "the app answers a query after the Montana trip's sheet is dragged to full")
        XCTAssertLessThan(r.seconds, 15, "the drag returns within 15 s")
        ev.finish()
    }

    /// Variant c1: Canyon Country, the sheet at its medium height dragged up a short way (about a fifth of the screen) slowly, 120 pt/s.
    func testFlow8d_TripSheetMediumToLargeShortSlow() throws {
        try startWatched("flow8d", scenario: .canyonToday)
        guard openTheTrip() else { ev.finish(); return }
        ev.shot("trip-page")
        let g = app.buttons["Sheet Grabber"]
        ev.note("grabber before: y=\(Int(g.frame.minY)) value=\(String(describing: g.value))")
        let r = budgetedDrag("c1: Canyon Country, medium up 0.20 of the screen at 120 pt/s") { dragGrabber(toY: max(0.04, (g.frame.midY / app.frame.height) - 0.20), velocity: 120) }
        if !r.killed { ev.shot("after-drag") }
        let alive = answered(after: r, "c1")
        XCTAssertTrue(alive, "the app answers a query after the sheet is dragged a short way up, slowly")
        XCTAssertLessThan(r.seconds, 15, "the drag returns within 15 s")
        ev.finish()
    }

    // MARK: Flow 8b family, second round: which part of the trip page matters (all on the Canyon trip unless the name says Montana)

    /// One variant: launch watched, open the trip, `prepare`, then one budgeted drag of the grabber to `toY` (normalized) at `velocity`, and the answer.
    private func sheetVariant(_ flow: String, _ label: String, _ scenario: InputApp.Scenario, trip: String = InputStartTripiOS.trip, prepare: () -> Void = {}, up: CGFloat?, toY: CGFloat? = nil, velocity: CGFloat) throws {
        try startWatched(flow, scenario: scenario)
        guard openTheTrip(named: trip) else { ev.finish(); return }
        prepare()
        ev.shot("trip-page"); ev.hierarchy("trip-page")
        let g = app.buttons["Sheet Grabber"]
        let r = budgetedDrag(label) { dragGrabber(toY: toY ?? max(0.04, (g.frame.midY / app.frame.height) - (up ?? 0)), velocity: velocity) }
        if !r.killed { ev.shot("after-drag") }
        let alive = answered(after: r, label)
        XCTAssertTrue(alive, "the app answers a query after the sheet drag (\(label))")
        XCTAssertLessThan(r.seconds, 15, "the drag returns within 15 s (\(label))")
        ev.finish()
    }

    /// d: the same trip with the clock on Dec 7, 6:20 PM (the trip starts in two days), medium to the top.
    func testFlow8f_CanyonClockTwoDaysOut_DragToFull() throws {
        try sheetVariant("flow8f", "d: Canyon Country, clock Dec 7 6:20 PM, medium to the top at 500 pt/s", .canyon, up: nil, toY: 0.04, velocity: 500)
    }

    /// e: the trip with Day 4 (Sat 12) selected before the drag, medium to the top.
    func testFlow8g_CanyonDay4_DragToFull() throws {
        try sheetVariant("flow8g", "e: Canyon Country, Day 4 selected, medium to the top at 500 pt/s", .canyonToday, prepare: {
            let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sat 12")).firstMatch
            if chip.waitForExistence(timeout: 5), chip.isHittable { chip.tap(); Thread.sleep(forTimeInterval: 1.5); ev.note("Day 4 (Sat 12) selected") } else { ev.note("no hittable Sat 12 chip") }
        }, up: nil, toY: 0.04, velocity: 500)
    }

    /// f: the smallest drag: up 0.03 of the screen (about 26 pt) at 120 pt/s.
    func testFlow8h_CanyonTinyDrag() throws {
        try sheetVariant("flow8h", "f: Canyon Country, medium up 0.03 of the screen at 120 pt/s", .canyonToday, up: 0.03, velocity: 120)
    }

    /// g: Montana, the short slow drag of variant c1 (up 0.20 of the screen at 120 pt/s).
    func testFlow8i_MontanaShortSlowDrag() throws {
        try sheetVariant("flow8i", "g: Montana Loop, medium up 0.20 of the screen at 120 pt/s", .montana, trip: "Montana Loop", up: 0.20, velocity: 120)
    }

    /// h: small to medium done properly: down to small first, then up 0.34 of the screen at 120 pt/s, enough to land on medium.
    func testFlow8j_CanyonSmallToMedium() throws {
        try startWatched("flow8j", scenario: .canyonToday)
        guard openTheTrip() else { ev.finish(); return }
        let down = budgetedDrag("h1: Canyon Country, medium down to small at 300 pt/s") { dragGrabber(toY: 0.97, velocity: 300) }
        guard answered(after: down, "h1") else { XCTFail("the app does not answer after the drag down"); ev.finish(); return }
        let g = app.buttons["Sheet Grabber"]
        let r = budgetedDrag("h2: Canyon Country, small up 0.34 of the screen at 120 pt/s") { dragGrabber(toY: max(0.04, (g.frame.midY / app.frame.height) - 0.34), velocity: 120) }
        if !r.killed { ev.shot("after-drag") }
        let alive = answered(after: r, "h2")
        XCTAssertTrue(alive, "the app answers a query after the sheet is dragged from small up to medium")
        XCTAssertLessThan(r.seconds, 15, "the drag returns within 15 s")
        ev.finish()
    }

    // MARK: Flow 8b family, third round: the growth steps (Canyon Country, Day 1, from medium, 120 pt/s, no page scroll)

    func testFlow8l_Growth010() throws {
        try sheetVariant("flow8l", "growth 0.10 of the screen (87 pt) at 120 pt/s", .canyonToday, up: 0.10, velocity: 120)
    }
    func testFlow8m_Growth006() throws {
        try sheetVariant("flow8m", "growth 0.06 of the screen (52 pt) at 120 pt/s", .canyonToday, up: 0.06, velocity: 120)
    }
    func testFlow8n_Growth014() throws {
        try sheetVariant("flow8n", "growth 0.14 of the screen (122 pt) at 120 pt/s", .canyonToday, up: 0.14, velocity: 120)
    }
    func testFlow8o_Growth017() throws {
        try sheetVariant("flow8o", "growth 0.17 of the screen (149 pt) at 120 pt/s", .canyonToday, up: 0.17, velocity: 120)
    }

    // MARK: Flow 8 family, fourth round (26 Dec, the freeze fix's acceptance): Day 4 with the short slow drag, and the shrink-from-large route

    /// e2: Canyon Country with Day 4 selected, the short slow drag of variant 8d (up 0.20 of the screen at 120 pt/s).
    func testFlow8p_CanyonDay4_ShortSlowDrag() throws {
        try sheetVariant("flow8p", "e2: Canyon Country, Day 4 selected, medium up 0.20 of the screen at 120 pt/s", .canyonToday, prepare: {
            let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sat 12")).firstMatch
            if chip.waitForExistence(timeout: 5), chip.isHittable { chip.tap(); Thread.sleep(forTimeInterval: 1.5); ev.note("Day 4 (Sat 12) selected") } else { ev.note("no hittable Sat 12 chip") }
        }, up: 0.20, velocity: 120)
    }

    private func swipePage(from y0: CGFloat, to y1: CGFloat, velocity: CGFloat, hold: TimeInterval) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y0)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y1)), withVelocity: XCUIGestureVelocity(rawValue: velocity), thenHoldForDuration: hold)
    }

    /// The second route into the freeze, with no drag of the grabber (the third hold of 26 Dec, `20261226T031307Z-test`, scratch `testFlow8k`): on Canyon Country's Day 1 the trip opens at medium; swipes up on the page (0.80 to 0.28 at 350 pt/s)
    /// grow the sheet to large and scroll the page; swipes down from the top of the page (0.30 to 0.85 at 900 pt/s) scroll it back and SHRINK the sheet to medium, and on the unfixed tree the app stopped answering as the sheet arrived there.
    /// Three swipes up, then four swipes down, each under the 30 s budget with the probe; asserts that every swipe returned and the app answered, and that the sheet left large (it rests at medium after a swipe or goes through medium to small, which varies from launch to launch), so the test cannot pass without taking the route.
    func testFlow8q_ScrollUpThenShrinkFromLargeToMedium() throws {
        try startWatched("flow8q", scenario: .canyonToday)
        dragSheetFull()   // Home's sheet to full first, as the run that froze did
        guard openTheTrip() else { ev.finish(); return }
        let g = app.buttons["Sheet Grabber"]
        func level() -> String { g.exists ? (g.value as? String ?? "?") : "no grabber" }
        ev.note("trip opened; the sheet is at \(level())")
        ev.shot("trip-page")
        var allAnswered = true
        for i in 1...3 where allAnswered {
            let r = budgetedDrag("up swipe \(i): page 0.80 to 0.28 at 350 pt/s") { swipePage(from: 0.80, to: 0.28, velocity: 350, hold: 0.3) }
            allAnswered = answered(after: r, "up\(i)")
            if allAnswered { ev.note("after up swipe \(i) the sheet is at \(level())") }
        }
        ev.shot("scrolled-large")
        var shrank = false, restedAtMedium = false
        for i in 1...4 where allAnswered {
            let r = budgetedDrag("down swipe \(i): page 0.30 to 0.85 at 900 pt/s") { swipePage(from: 0.30, to: 0.85, velocity: 900, hold: 0.1) }
            allAnswered = answered(after: r, "down\(i)")
            if allAnswered {
                let l = level()
                ev.note("after down swipe \(i) the sheet is at \(l)")
                if l != "Expanded" { shrank = true }   // the sheet left large: medium ("Half screen") or small (no value)
                if l.contains("Half") { restedAtMedium = true }
            }
        }
        if allAnswered { ev.shot("after-swipes") }
        XCTAssertTrue(allAnswered, "every swipe returned and the app answered after it (a swipe that did not return in 30 s ended the app)")
        ev.note("the sheet left large: \(shrank); it rested at medium after a swipe: \(restedAtMedium) (a fast swipe can carry it through medium to small)")
        XCTAssertTrue(shrank, "the swipes down took the sheet down from large (to medium or on to small), so the shrink route was taken")
        ev.finish()
    }
}
