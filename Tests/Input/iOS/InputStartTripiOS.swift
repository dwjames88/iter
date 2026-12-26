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

    private func start(_ flow: String) throws {
        app = try InputApp.launch(bundleID: Self.bundleID, scenario: .canyonToday)
        ev = InputEvidence(app: app, flow: flow, attach: { [unowned self] in self.add($0) })
        ev.note("launched \(Self.bundleID) with \(InputApp.arguments(.canyonToday).joined(separator: " "))")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "the app is in the foreground")
        ev.shot("launch")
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

    private func openTheTrip() -> Bool {
        let row = app.anyElement(labelContaining: Self.trip)
        guard expect(row, "the \(Self.trip) row on Home") else { return false }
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

    /// Flow 8b: the first run of flow 8 pressed the trip page's Sheet Grabber and dragged it to the top of the screen, and the app stopped answering from that moment: the app's console fell silent
    /// at the drag, XCUITest got no idle notification for 60 s and no query was answered for four minutes, while the screen kept the picture it had (`20261226T021810Z-test`). This is that drag alone:
    /// open the trip, drag the sheet to full, and expect the app to answer within 15 s.
    func testFlow8b_TripSheetDragToFullStaysAlive() throws {
        try start("flow8b")
        guard openTheTrip() else { ev.finish(); return }
        ev.shot("trip-page")
        let t0 = Date()
        dragSheetFull()
        ev.note("the drag to full returned after \(String(format: "%.1f", Date().timeIntervalSince(t0))) s")
        ev.shot("after-drag-to-full")
        let alive = app.buttons["Start Trip"].waitForExistence(timeout: 10) || backButton().waitForExistence(timeout: 5)
        let seconds = Date().timeIntervalSince(t0)
        ev.note("after the drag to full the app \(alive ? "answered" : "did NOT answer") (\(String(format: "%.1f", seconds)) s after the drag began)")
        ev.hierarchy("after-drag-to-full")
        XCTAssertTrue(alive, "the app answers a query after the trip's sheet is dragged to full")
        XCTAssertLessThan(seconds, 15, "the app answers within 15 s of the sheet drag")
        ev.finish()
    }
}
