import XCTest

/// Pictures, hierarchies and timings a test keeps. Everything is an XCTest attachment (kept always), which `scripts/test-input-ios.sh`
/// extracts from the .xcresult into build/input/ios/<run>/. A person opens the pictures: a passing step is not proof until one has.
@MainActor
final class InputEvidence {
    let app: XCUIApplication
    let flow: String
    /// The owning test's `add(_:)`: where every attachment goes.
    private let attach: @MainActor (XCTAttachment) -> Void
    private var n = 0
    private(set) var lines: [String] = []
    private let started = Date()

    init(app: XCUIApplication, flow: String, attach: @escaping @MainActor (XCTAttachment) -> Void) {
        self.app = app
        self.flow = flow
        self.attach = attach
    }

    var elapsed: String { String(format: "%.2f", Date().timeIntervalSince(started)) }

    /// The whole screen as the simulator draws it, keyed by step.
    @discardableResult
    func shot(_ name: String) -> XCUIScreenshot {
        n += 1
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = String(format: "%@-%02d-%@", flow, n, name)
        attachment.lifetime = .keepAlways
        attach(attachment)
        return screenshot
    }

    /// The accessibility tree the test sees, as text: how a control that was not found is diagnosed afterwards.
    func hierarchy(_ name: String) {
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = String(format: "%@-%02d-%@-hierarchy", flow, n, name)
        attachment.lifetime = .keepAlways
        attach(attachment)
    }

    /// Every button on screen, with its frame: how a row nobody labelled for the test is found afterwards. One snapshot, so it is fast.
    func controls(_ name: String) {
        guard let snapshot = try? app.snapshot() else { note("controls[\(name)]: no snapshot"); return }
        var found: [String] = []
        func walk(_ s: any XCUIElementSnapshot) {
            if s.elementType == .button, !s.label.isEmpty {
                let f = s.frame
                found.append("\"\(s.label)\" @\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))")
            }
            for c in s.children { walk(c) }
        }
        walk(snapshot)
        note("buttons[\(name)] (\(found.count)): " + found.joined(separator: " | "))
    }

    /// One line of the flow's own log (also printed, so it is in the run's log).
    func note(_ text: String) {
        let line = "INPUT \(flow) t=\(elapsed)s \(text)"
        lines.append(line)
        print(line)
    }

    /// Attaches the flow's lines as one text file.
    func finish() {
        let attachment = XCTAttachment(string: lines.joined(separator: "\n"))
        attachment.name = "\(flow)-log"
        attachment.lifetime = .keepAlways
        attach(attachment)
    }
}

/// Finding controls by what a person sees: the visible label first, never by position. An element is found by its label, its identifier or its
/// title, in any element type, because the same words are a button in one release and static text in the next.
extension XCUIApplication {
    func anyElement(labelContaining text: String) -> XCUIElement {
        let predicate = NSPredicate(format: "label CONTAINS[c] %@ OR identifier CONTAINS[c] %@ OR title CONTAINS[c] %@", text, text, text)
        return descendants(matching: .any).matching(predicate).firstMatch
    }

    func anyElement(labelBeginningWith text: String) -> XCUIElement {
        let predicate = NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier BEGINSWITH[c] %@", text, text)
        return descendants(matching: .any).matching(predicate).firstMatch
    }

    func buttonOrAny(_ label: String) -> XCUIElement {
        let b = buttons[label]
        return b.exists ? b : anyElement(labelContaining: label)
    }
}

/// The Montana Loop's two days as the iPhone's day strip reads them ("Sat 12", "Sun 13": `TripView` builds each cell's title from the weekday and the
/// day number) and as the place card's Add to Trip menu and the Day pane read them ("Day 1", "Day 2"). A test accepts either word for the same day.
enum MontanaDays {
    static func words(_ day: Int) -> [String] { day == 1 ? ["Day 1", "Sat 12"] : ["Day 2", "Sun 13"] }
}

extension XCUIApplication {
    /// The first of `words` that is on screen as a control or label, waiting up to `timeout` for any of them; nil when none appears.
    func waitForAny(labelBeginningWith words: [String], timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for w in words {
                let e = anyElement(labelBeginningWith: w)
                if e.exists { return e }
            }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        return nil
    }

    func waitForAny(labelContaining words: [String], timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for w in words {
                let e = anyElement(labelContaining: w)
                if e.exists { return e }
            }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        return nil
    }
}


/// What a snapshot says about the buttons on screen: used to find a row that carries no label a test could know in advance (a result's name).
struct ScreenButton {
    let label: String
    let frame: CGRect
}

extension XCUIApplication {
    /// All labelled buttons, in tree order, from ONE snapshot of the app.
    func screenButtons() -> [ScreenButton] {
        guard let snapshot = try? snapshot() else { return [] }
        var out: [ScreenButton] = []
        func walk(_ s: any XCUIElementSnapshot) {
            if s.elementType == .button, !s.label.isEmpty { out.append(ScreenButton(label: s.label, frame: s.frame)) }
            for c in s.children { walk(c) }
        }
        walk(snapshot)
        return out
    }
}

extension XCUIApplication {
    /// The first result row of Results: the highest big button below the two chips (Window, Day) that is not one of the screen's own controls.
    func firstResultRow() -> (element: XCUIElement?, candidates: [ScreenButton]) {
        let buttons = screenButtons()
        let chipBottom = buttons.filter { $0.label.hasPrefix("Day, ") || $0.label.hasPrefix("Window, ") }.map { $0.frame.maxY }.max() ?? 0
        let own: Set<String> = ["Sort", "Sources", "More", "Clear text", "Cancel", "Close", "Back", "Search This Area", "Ask Iter", "Sheet Grabber", "Map Modes",
                                "Show My Location", "Switch to 3D Map", "Share", "Show Map"]
        let rows = buttons.filter { $0.frame.minY >= chipBottom && $0.frame.height >= 44 && $0.frame.width > 150 && !own.contains($0.label)
            && !$0.label.hasPrefix("Day, ") && !$0.label.hasPrefix("Window, ") }.sorted { $0.frame.minY < $1.frame.minY }
        guard let first = rows.first else { return (nil, rows) }
        return (self.buttons.matching(NSPredicate(format: "label == %@", first.label)).firstMatch, rows)
    }
}

extension XCUIApplication {
    /// If the app is not in the foreground (the simulator device locked or went Home underneath it: see `InputFlowsiOS.ensureForeground`), wakes the device
    /// (Home), swipes up on a lock screen and activates the app again. Returns a sentence saying what it did, nil when nothing was needed.
    @MainActor
    func recoverForeground() -> String? {
        guard state != .runningForeground else { return nil }
        let before = state.rawValue
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.0)
        XCUIApplication(bundleIdentifier: "com.apple.springboard").swipeUp()
        Thread.sleep(forTimeInterval: 1.0)
        activate()
        let back = wait(for: .runningForeground, timeout: 20)
        return "the app was not in the foreground (state \(before)); after waking the device and activating it again it is \(back ? "in the foreground" : "STILL NOT in the foreground (state \(state.rawValue))")"
    }
}
