import XCTest

/// Flow 6 of WAVE-2-PLAN section 4 (the iPhone Home's More menu), on the iPhone in the app on the rig's simulator, by real taps (XCUITest): Home, the More button beside the search field,
/// "Settings" (the Settings screen with its Garage), "Done"; "Sources & Credits", "Done"; "Import…" (the system file picker), "Cancel". After each, Home is back and the search field can be tapped.
///
/// Why it is a real-tap flow: the hosted test could not assert that Done closes the sheet (an offscreen window still held the sheet 5 s after the state was cleared), and a person was once trapped
/// in a sheet of this app. So the assertion that matters is the one after the tap on Done: the sheet's Done button is gone and Home's own controls answer, within `closeTimeout`. When it is not, the
/// test fails there and keeps the picture, the accessibility tree and its log: that failure is the finding, and nothing in the app is changed for it.
///
/// Launch: the new shell on the sample store (`InputApp`: -IterShell new -IterInMemoryStore YES -IterSampleDataEnabled YES, the Montana world).
@MainActor
final class InputMoreMenuiOS: XCTestCase {
    static let bundleID = "com.dwjames.iter.ios"
    /// How long a sheet may take to go after a tap on its Done, in seconds. The hosted test saw an offscreen window hold it for 5 s; a person waits for far less.
    static let closeTimeout: TimeInterval = 8
    private var app: XCUIApplication!
    private var ev: InputEvidence!

    override func setUp() async throws { continueAfterFailure = false }

    // MARK: Helpers

    private func start(_ flow: String) throws {
        app = try InputApp.launch(bundleID: Self.bundleID, scenario: .montana)
        ev = InputEvidence(app: app, flow: flow, attach: { [unowned self] in self.add($0) })
        ev.note("launched \(Self.bundleID) with \(InputApp.arguments(.montana).joined(separator: " "))")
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

    /// The system search field Home hosts (a UISearchBar: a SearchField, "Search or plan a trip").
    private func searchField() -> XCUIElement {
        let byPrompt = app.searchFields["Search or plan a trip"]
        return byPrompt.exists ? byPrompt : app.searchFields.firstMatch
    }

    /// The More button beside the search field: the circle with the ellipsis, labelled "More".
    private func moreButton() -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@", "More")).firstMatch }

    /// An item of the menu that More opens: whatever element carries exactly these words (a button in one release, a menu item in the next).
    private func menuItem(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// Home is showing: the search field and the More button are on screen and hittable, and no sheet's Done is.
    private func homeIsBack() -> Bool {
        let field = searchField(), more = moreButton()
        return field.exists && field.isHittable && more.exists && more.isHittable && !app.buttons["Done"].exists
    }

    /// Waits up to `closeTimeout` for Home to be back; says how long it took.
    @discardableResult
    private func waitForHome(after what: String) -> Bool {
        let t0 = Date()
        var back = false
        repeat {
            back = homeIsBack()
            if back { break }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date().timeIntervalSince(t0) < Self.closeTimeout
        let took = String(format: "%.2f", Date().timeIntervalSince(t0))
        ev.note("\(back ? "Home is back" : "HOME IS NOT BACK") \(took)s after \(what)")
        ev.shot(back ? "home-after-\(what)" : "NOT-home-after-\(what)")
        if !back { ev.hierarchy("not-home-after-\(what)"); ev.controls("not-home-after-\(what)") }
        return back
    }

    /// Opens the More menu and taps `item`.
    private func chooseFromMore(_ item: String) {
        let more = moreButton()
        guard expect(more, "the More button on Home") else { return }
        XCTAssertTrue(more.isHittable, "the More button is hittable")
        more.tap()
        let entry = menuItem(item)
        ev.shot("more-menu"); ev.hierarchy("more-menu")
        guard expect(entry, "\"\(item)\" in the More menu", timeout: 10) else { return }
        ev.note("the menu's items: " + ["Settings", "Sources & Credits", "Score Legend", "Import…"].map { "\($0)=\(menuItem($0).exists)" }.joined(separator: " "))
        entry.tap()
    }

    /// Home answers a tap: the search field takes focus (the keyboard comes up), and Cancel puts Home back as it was.
    private func tapTheSearchField() {
        let field = searchField()
        field.tap()
        let keyboard = app.keyboards.firstMatch
        let up = keyboard.waitForExistence(timeout: 10)
        ev.note("the search field was tapped: keyboard \(up ? "up" : "NOT up")")
        ev.shot("search-field-tapped")
        XCTAssertTrue(up, "a tap on the search field after the sheet closed brings the keyboard up: Home is live, not covered")
        // The way out of search mode on the iPhone is the circle with the x ("Close"); a Cancel button is accepted too.
        let leave = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Close", "Dismiss"])).firstMatch
        XCTAssertTrue(leave.waitForExistence(timeout: 5) && leave.isHittable, "search mode has a way out (Close or Cancel)")
        leave.tap()
        XCTAssertTrue(waitForHome(after: "leaving-the-search"), "Close puts Home back as it was")
    }

    // MARK: Flow 6a: Settings

    func testFlow6a_MoreSettingsDone() throws {
        try start("flow6a")
        expect(searchField(), "the search field on Home")
        chooseFromMore("Settings")
        // The Settings screen: a stack of its own with Done; its Garage section is on it.
        let done = app.buttons["Done"]
        guard expect(done, "Done on the Settings screen") else { return }
        // The Garage section has a heading, "Garage", above the vehicle card (candidate-7 9d00aa14: GarageSections(header:)). The heading, then the card's Add Vehicle below it.
        let heading = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Garage")).firstMatch
        let addVehicle = app.anyElement(labelContaining: "Add Vehicle")
        expect(heading, "a Garage heading on the Settings screen", timeout: 10)
        expect(addVehicle, "the Garage's Add Vehicle on the Settings screen", timeout: 10)
        if heading.exists, addVehicle.exists { XCTAssertLessThan(heading.frame.minY, addVehicle.frame.minY, "the Garage heading sits above the vehicle card") }
        ev.shot("settings"); ev.hierarchy("settings")
        done.tap()
        XCTAssertTrue(waitForHome(after: "done-on-settings"), "a real tap on Done closes the Settings sheet and Home is back within \(Self.closeTimeout) s")
        tapTheSearchField()
        ev.finish()
    }

    // MARK: Flow 6b: Sources & Credits

    func testFlow6b_MoreSourcesDone() throws {
        try start("flow6b")
        expect(searchField(), "the search field on Home")
        chooseFromMore("Sources & Credits")
        let done = app.buttons["Done"]
        guard expect(done, "Done on Sources & Credits") else { return }
        expect(app.anyElement(labelContaining: "Sources & Credits"), "the title Sources & Credits", timeout: 10)
        ev.shot("sources"); ev.hierarchy("sources")
        done.tap()
        XCTAssertTrue(waitForHome(after: "done-on-sources"), "a real tap on Done closes Sources & Credits and Home is back within \(Self.closeTimeout) s")
        tapTheSearchField()
        ev.finish()
    }

    // MARK: Flow 6c: Import…

    func testFlow6c_MoreImportCancel() throws {
        try start("flow6c")
        expect(searchField(), "the search field on Home")
        chooseFromMore("Import…")
        // The system's file picker (a remote view the app presents): its Cancel is a button in the app's tree.
        let cancel = app.buttons["Cancel"]
        ev.shot("importer-opening")
        guard expect(cancel, "Cancel on the system file picker", timeout: 20) else { return }
        ev.shot("file-picker"); ev.hierarchy("file-picker")
        cancel.tap()
        XCTAssertTrue(waitForHome(after: "cancel-on-the-file-picker"), "Cancel closes the file picker and Home is back within \(Self.closeTimeout) s")
        tapTheSearchField()
        ev.finish()
    }
}
