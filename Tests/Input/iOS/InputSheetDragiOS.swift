import XCTest

/// Diagnostic experiments, not flows: why a drag of the sheet's grabber sent the app "Home" (TESTING-INPUT.md, "The drag that opened the Lock Screen").
///
/// Seen in five holds on the rig's simulator: after the sheet had been taken to full height, a drag from the "Sheet Grabber" to the screen's top edge
/// (`InputFlowsiOS.dragSheetFull`) deactivated the app (the app's log: "Deactivation reason added: 1" = NotificationCenter, then Suspension) and XCUITest then
/// timed out trying to open it. Whether the day cell tapped before it matters, whether a person's own gesture does the same, and whether the iPhone-shaped
/// 26.5 device does, are what these tests measure. Each test launches the Montana world, reaches one state, makes ONE drag, and writes lines (all with the
/// wall-clock time the app's own log uses, so the two can be laid side by side):
///   GEO   the sheet's detent and where its grabber and top edge are, in points from the top-left of the screen;
///   DRAG  where the finger goes down and where it goes, in screen points, with the press time and the velocity;
///   AFTER what the app and the screen are doing 0.4 s and 2.4 s after the drag.
/// Nothing here asserts the outcome (it is a measurement); a test fails only when the world does not come up.
@MainActor
final class InputSheetDragiOS: XCTestCase {
    static let bundleID = "com.dwjames.iter.ios"
    private var app: XCUIApplication!
    private var ev: InputEvidence!

    override func setUp() async throws {
        continueAfterFailure = false
    }

    // MARK: Helpers

    private static let clockFormat: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f   // local time, the zone the app's unified log prints
    }()
    private func say(_ text: String) { ev.note("[\(Self.clockFormat.string(from: Date()))] \(text)") }

    private func stateName(_ s: XCUIApplication.State) -> String {
        switch s {
        case .notRunning: "notRunning"
        case .runningBackgroundSuspended: "runningBackgroundSuspended"
        case .runningBackground: "runningBackground"
        case .runningForeground: "runningForeground"
        case .unknown: "unknown"
        @unknown default: "state \(s.rawValue)"
        }
    }

    /// Leaves the device on a clean Home Screen (a test before this one may have left a Lock Screen or Notification Center up), then launches the Montana world.
    private func start(_ name: String) throws {
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 0.8)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        springboard.swipeUp()   // a Lock Screen unlocks; on the Home Screen it does nothing
        Thread.sleep(forTimeInterval: 0.8)
        app = try InputApp.launch(bundleID: Self.bundleID, scenario: .montana)
        ev = InputEvidence(app: app, flow: name, attach: { [unowned self] in self.add($0) })
        say("launched \(Self.bundleID) with \(InputApp.arguments(.montana).joined(separator: " "))")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "the app is in the foreground")
        XCTAssertTrue(app.anyElement(labelContaining: "Montana Loop").waitForExistence(timeout: 30), "Home lists the Montana Loop")
        geo("home at launch")
        ev.shot("home")
    }

    private struct Geo {
        var screen = CGRect.zero
        var grabber: CGRect?
        var value = ""
        var sheet: CGRect?
        var mapModes: CGRect?
        var day2: CGRect?
        var day2Label = ""
    }

    /// One snapshot: the screen, the grabber and its value (the detent), the sheet's container (the 8 pt-inset floating sheet), and two landmarks.
    @discardableResult
    private func geo(_ label: String) -> Geo? {
        guard app.state == .runningForeground, let snap = try? app.snapshot() else { say("GEO \(label): no snapshot (the app is \(stateName(app.state)))"); return nil }
        var g = Geo(); g.screen = snap.frame
        var others: [CGRect] = []
        func walk(_ s: any XCUIElementSnapshot) {
            if s.elementType == .button, s.label == "Sheet Grabber" { g.grabber = s.frame; g.value = (s.value as? String) ?? "" }
            if s.elementType == .button, s.label == "Map Modes", g.mapModes == nil { g.mapModes = s.frame }
            if s.elementType == .button, s.label.range(of: #"^Sun 13, [0-9]+ stops?"#, options: .regularExpression) != nil, g.day2 == nil { g.day2 = s.frame; g.day2Label = s.label }
            if s.elementType == .other, s.frame.height > 40, s.frame.minX >= 4, s.frame.minX <= 12, abs(s.frame.width - (snap.frame.width - 2 * s.frame.minX)) < 2 { others.append(s.frame) }
            for c in s.children { walk(c) }
        }
        walk(snap)
        g.sheet = others.min { $0.minY < $1.minY }
        func r(_ f: CGRect?) -> String { f.map { "@\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "none" }
        let h = g.screen.height
        var line = "GEO \(label): screen \(Int(g.screen.width))x\(Int(h)) pt; Sheet Grabber \(r(g.grabber)) value '\(g.value)'"
        if let gr = g.grabber { line += " (centre \(Int(gr.midY)) pt below the top edge, \(Int(h - gr.midY)) pt above the bottom edge)" }
        line += "; sheet \(r(g.sheet))"
        if let sh = g.sheet { line += " (top edge y=\(Int(sh.minY)), bottom edge y=\(Int(sh.maxY)), \(Int(h - sh.maxY)) pt above the screen's bottom)" }
        line += "; Map Modes \(r(g.mapModes)); Sun 13 cell \(r(g.day2))"
        say(line)
        return g
    }

    /// The drag the flows use (`InputFlowsiOS.dragSheetFull`): from the middle of the grabber to 4% of the screen's height down from the top edge.
    private func dragGrabber(_ what: String, toFraction: CGFloat = 0.04, pressFor: TimeInterval = 0.1, velocity: XCUIGestureVelocity = .default, hold: TimeInterval = 0) {
        let grabber = app.buttons["Sheet Grabber"]
        guard grabber.waitForExistence(timeout: 10) else { say("DRAG \(what): no Sheet Grabber to drag"); return }
        let from = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: toFraction))
        say("DRAG \(what): finger down at (\(Int(from.screenPoint.x)), \(Int(from.screenPoint.y))) pt, up at (\(Int(to.screenPoint.x)), \(Int(to.screenPoint.y))) pt; press \(pressFor) s, velocity \(velocity.rawValue), then hold \(hold) s")
        from.press(forDuration: pressFor, thenDragTo: to, withVelocity: velocity, thenHoldForDuration: hold)
        say("DRAG \(what): returned")
    }

    /// A drag that starts at a fixed point and ends at another (a finger on the sheet's body, not on its grabber).
    private func dragPoints(_ what: String, fromY: CGFloat, toY: CGFloat, pressFor: TimeInterval = 0.1) {
        let w = app.frame.width
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: w / 2, dy: fromY))
        let to = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: w / 2, dy: toY))
        say("DRAG \(what): finger down at (\(Int(from.screenPoint.x)), \(Int(from.screenPoint.y))) pt, up at (\(Int(to.screenPoint.x)), \(Int(to.screenPoint.y))) pt; press \(pressFor) s, velocity default")
        from.press(forDuration: pressFor, thenDragTo: to)
        say("DRAG \(what): returned")
    }

    /// What the app and the screen do after a drag: the app's state at +0.4 s and +2.4 s, a picture at each, and (when it is still in the foreground) the geometry.
    private func after(_ what: String) {
        Thread.sleep(forTimeInterval: 0.4)
        let s1 = app.state
        ev.shot("\(what)-0.4s")
        Thread.sleep(forTimeInterval: 2.0)
        let s2 = app.state
        ev.shot("\(what)-2.4s")
        say("AFTER \(what): app is \(stateName(s1)) at +0.4 s and \(stateName(s2)) at +2.4 s -> \(s2 == .runningForeground ? "STAYED in the app" : "LEFT the app (device state, not a crash: the process is \(s2 == .notRunning ? "gone" : "alive"))")")
        if s2 == .runningForeground { geo("\(what) +2.4 s") }
        else { say("the device is not showing the app; the test ends here (nothing tries to bring the app back: the next experiment starts on a freshly booted device)") }
        ev.finish()
    }

    /// Home, sheet at its lowest detent -> full height, with the drag the flows use.
    private func homeToFull() {
        dragGrabber("setup: Home sheet to full height")
        Thread.sleep(forTimeInterval: 1.0)
        geo("home after the setup drag")
    }

    private func openTrip() {
        let row = app.anyElement(labelContaining: "Montana Loop")
        guard row.waitForExistence(timeout: 10), row.isHittable else { say("the Montana Loop row is not hittable"); return }
        row.tap()
        _ = app.waitForAny(labelBeginningWith: ["Day 1"], timeout: 15)
        Thread.sleep(forTimeInterval: 1.0)
        geo("trip opened")
        ev.shot("trip-opened")
    }

    private func tapDay2() {
        let deadline = Date().addingTimeInterval(10)
        var label: String?
        repeat {
            label = app.screenButtons().first { $0.label.range(of: #"^Sun 13, [0-9]+ stops?"#, options: .regularExpression) != nil }?.label
            if label == nil { Thread.sleep(forTimeInterval: 0.4) }
        } while label == nil && Date() < deadline
        guard let label else { say("no Sun 13 day cell"); return }
        say("TAP the day cell '\(label)'")
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch.tap()
        Thread.sleep(forTimeInterval: 1.0)
        geo("after the day tap")
        ev.shot("after-day-tap")
    }

    // MARK: Experiments

    /// The three detents and what each puts where. No drag that can leave the app: only the flows' own drag from the lowest detent.
    func testE0_Geometry() throws {
        try start("e0")
        homeToFull()
        ev.shot("home-full")
        openTrip()
        tapDay2()
        ev.finish()
    }

    /// The failing sequence of flow 3: full-height sheet, trip opened, a day cell tapped, then the flows' drag.
    func testE1_DayTapThenDrag() throws {
        try start("e1")
        homeToFull()
        openTrip()
        tapDay2()
        dragGrabber("the flows' drag after a day tap")
        after("e1-drag")
    }

    /// The same without the day tap.
    func testE2_NoDayTapThenDrag() throws {
        try start("e2")
        homeToFull()
        openTrip()
        dragGrabber("the flows' drag with no day tap")
        after("e2-drag")
    }

    /// No trip and no tap at all: the sheet at full height on Home, then the flows' drag again.
    func testE3_FullHeightThenDrag() throws {
        try start("e3")
        homeToFull()
        dragGrabber("the flows' drag on a sheet that is already at full height")
        after("e3-drag")
    }

    /// The same, slowly: 0.5 s on the grabber, slow velocity, 0.5 s held at the end.
    func testE4_FullHeightThenSlowDrag() throws {
        try start("e4")
        homeToFull()
        dragGrabber("a slow drag on a sheet that is already at full height", pressFor: 0.5, velocity: .slow, hold: 0.5)
        after("e4-drag")
    }

    /// A tap on something that is not a day cell (the trip's title), then the flows' drag.
    func testE5_OtherTapThenDrag() throws {
        try start("e5")
        homeToFull()
        openTrip()
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Montana Loop")).firstMatch
        if title.exists && title.isHittable { say("TAP the title '\(title.label)'"); title.tap(); Thread.sleep(forTimeInterval: 1.0) } else { say("no tappable title") }
        geo("after the title tap")
        dragGrabber("the flows' drag after a tap on the title")
        after("e5-drag")
    }

    /// What a person does to bring a full-height sheet down: a finger on the sheet's header (not the grabber) pulled down; then, from the half-height sheet that
    /// leaves, the flows' drag up. Neither starts in the screen's top edge.
    func testE6_BodyDragDownThenGrabberDragUp() throws {
        try start("e6")
        homeToFull()
        openTrip()
        tapDay2()
        let h = app.frame.height
        dragPoints("the sheet's header pulled down", fromY: h * 0.18, toY: h * 0.60)
        Thread.sleep(forTimeInterval: 1.0)
        geo("after the body drag down")
        ev.shot("e6-after-body-drag")
        dragGrabber("the flows' drag from the half-height sheet")
        after("e6-drag-up")
    }

    /// What a person does with the grabber of a full-height sheet: pulls it down. (The finger goes down 16 pt from the top edge and moves down.)
    func testE7_GrabberPulledDown() throws {
        try start("e7")
        homeToFull()
        openTrip()
        tapDay2()
        let grabber = app.buttons["Sheet Grabber"]
        guard grabber.waitForExistence(timeout: 10) else { say("no grabber"); return }
        let from = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.60))
        say("DRAG the grabber pulled down: finger down at (\(Int(from.screenPoint.x)), \(Int(from.screenPoint.y))) pt, up at (\(Int(to.screenPoint.x)), \(Int(to.screenPoint.y))) pt; press 0.1 s, velocity default")
        from.press(forDuration: 0.1, thenDragTo: to)
        say("DRAG the grabber pulled down: returned")
        after("e7-drag")
    }

    /// Does tapping a day cell, by itself, change the sheet's detent? At the half-height detent the day strip is BELOW the screen's bottom edge (the cell is at
    /// y=713 on a 678 pt screen), so XCUITest's tap first scrolls the sheet ("Scroll element to visible"), and a scroll of a half-height sheet's content takes the
    /// sheet to full height. Here the sheet is taken to full height first and the cell is tapped by its own coordinate, so there is nothing to scroll.
    func testE8_DayTapWithTheStripOnScreen() throws {
        try start("e8")
        homeToFull()
        openTrip()
        dragGrabber("setup: the trip's sheet from half to full height")
        Thread.sleep(forTimeInterval: 1.0)
        guard let before = geo("the trip at full height, before the tap"), let cell = before.day2 else { say("no Sun 13 cell"); return }
        let at = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: cell.midX, dy: cell.midY))
        say("TAP by coordinate at (\(Int(at.screenPoint.x)), \(Int(at.screenPoint.y))) pt, the middle of '\(before.day2Label)': nothing for XCUITest to scroll")
        at.tap()
        Thread.sleep(forTimeInterval: 1.0)
        let after = geo("after the coordinate tap")
        say("RESULT e8: the detent was '\(before.value)' before the tap and is '\(after?.value ?? "?")' after it")
        ev.shot("e8-after-tap")
        ev.finish()
    }

    /// Where the LOWEST detent puts the grabber (the lead's other question: is the sheet's only handle near the bottom edge's Home gesture?). The grabber is pulled
    /// down from the half-height sheet to 97% of the screen's height: a downward drag that ends at the bottom, which no system gesture claims.
    func testE9_LowestDetent() throws {
        try start("e9")
        let grabber = app.buttons["Sheet Grabber"]
        guard grabber.waitForExistence(timeout: 10) else { say("no grabber"); return }
        let from = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97))
        say("DRAG the grabber pulled to the bottom: finger down at (\(Int(from.screenPoint.x)), \(Int(from.screenPoint.y))) pt, up at (\(Int(to.screenPoint.x)), \(Int(to.screenPoint.y))) pt; press 0.1 s, velocity default")
        from.press(forDuration: 0.1, thenDragTo: to)
        Thread.sleep(forTimeInterval: 1.5)
        geo("at the lowest detent")
        ev.shot("e9-lowest-detent")
        let s = app.state
        say("RESULT e9: the app is \(stateName(s)) after the drag to the bottom")
        ev.finish()
    }
}
